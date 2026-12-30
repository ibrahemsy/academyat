using System.Buffers.Binary;
using System.Net.Sockets;
using System.Text;

namespace Academiyat.Api;

public sealed record MalwareScanResult(bool IsClean, string Response);

/// <summary>
/// Scans a stream through the ClamAV clamd INSTREAM protocol.
/// If no scanner is configured or clamd cannot be reached, scanning fails closed.
/// </summary>
public sealed class ClamAvScanner(IConfiguration configuration)
{
    public async Task<MalwareScanResult> ScanAsync(
        Stream input,
        CancellationToken cancellationToken)
    {
        var host = configuration["ContentImport:Scanner:Host"];
        if (string.IsNullOrWhiteSpace(host))
            throw new InvalidOperationException("malware_scanner_not_configured");
        if (!int.TryParse(configuration["ContentImport:Scanner:Port"], out var port)
            || port is < 1 or > 65535)
            port = 3310;

        var timeoutSeconds = int.TryParse(configuration["ContentImport:Scanner:TimeoutSeconds"], out var timeout)
            ? Math.Clamp(timeout, 5, 300)
            : 120;
        using var timeoutSource = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeoutSource.CancelAfter(TimeSpan.FromSeconds(timeoutSeconds));
        var token = timeoutSource.Token;

        using var client = new TcpClient();
        await client.ConnectAsync(host.Trim(), port, token);
        await using var network = client.GetStream();
        await network.WriteAsync("zINSTREAM\0"u8.ToArray(), token);

        var data = new byte[64 * 1024];
        var length = new byte[4];
        while (true)
        {
            var read = await input.ReadAsync(data.AsMemory(), token);
            if (read == 0) break;
            BinaryPrimitives.WriteInt32BigEndian(length, read);
            await network.WriteAsync(length, token);
            await network.WriteAsync(data.AsMemory(0, read), token);
        }

        BinaryPrimitives.WriteInt32BigEndian(length, 0);
        await network.WriteAsync(length, token);
        await network.FlushAsync(token);

        using var responseBuffer = new MemoryStream();
        var responseChunk = new byte[256];
        while (responseBuffer.Length <= 4096)
        {
            var read = await network.ReadAsync(responseChunk.AsMemory(), token);
            if (read == 0) break;
            var newline = Array.IndexOf(responseChunk, (byte)'\n', 0, read);
            var count = newline >= 0 ? newline + 1 : read;
            await responseBuffer.WriteAsync(responseChunk.AsMemory(0, count), token);
            if (newline >= 0) break;
        }

        if (responseBuffer.Length == 0 || responseBuffer.Length > 4096)
            throw new InvalidDataException("clamav_invalid_response");

        var response = Encoding.ASCII.GetString(responseBuffer.ToArray()).Trim();
        if (response.EndsWith(" OK", StringComparison.Ordinal))
            return new MalwareScanResult(true, response);
        if (response.EndsWith(" FOUND", StringComparison.Ordinal))
            return new MalwareScanResult(false, response);
        throw new InvalidDataException("clamav_scan_failed:" + response);
    }
}
