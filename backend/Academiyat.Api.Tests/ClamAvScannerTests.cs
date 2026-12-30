using System.Buffers.Binary;
using System.Net;
using System.Net.Sockets;
using System.Text;
using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class ClamAvScannerTests
{
    [Theory]
    [InlineData("stream: OK\n", true)]
    [InlineData("stream: Eicar-Test-Signature FOUND\n", false)]
    public async Task Scanner_uses_clamd_instream_protocol_and_returns_detection(
        string serverResponse,
        bool expectedClean)
    {
        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        var port = ((IPEndPoint)listener.LocalEndpoint).Port;
        var expectedPayload = Encoding.UTF8.GetBytes("curriculum scan integration payload");

        var server = Task.Run(async () =>
        {
            using var client = await listener.AcceptTcpClientAsync();
            await using var stream = client.GetStream();
            var command = new byte[10];
            await stream.ReadExactlyAsync(command);
            Assert.Equal("zINSTREAM\0", Encoding.ASCII.GetString(command));

            using var received = new MemoryStream();
            var lengthBytes = new byte[4];
            while (true)
            {
                await stream.ReadExactlyAsync(lengthBytes);
                var length = BinaryPrimitives.ReadInt32BigEndian(lengthBytes);
                if (length == 0) break;
                Assert.InRange(length, 1, 64 * 1024);
                var chunk = new byte[length];
                await stream.ReadExactlyAsync(chunk);
                await received.WriteAsync(chunk);
            }

            Assert.Equal(expectedPayload, received.ToArray());
            var response = Encoding.ASCII.GetBytes(serverResponse);
            await stream.WriteAsync(response);
        });

        var settings = new Dictionary<string, string?>
        {
            ["ContentImport:Scanner:Host"] = "127.0.0.1",
            ["ContentImport:Scanner:Port"] = port.ToString(),
            ["ContentImport:Scanner:TimeoutSeconds"] = "10"
        };
        var configuration = new ConfigurationBuilder().AddInMemoryCollection(settings).Build();
        var scanner = new ClamAvScanner(configuration);

        using var input = new MemoryStream(expectedPayload, writable: false);
        var result = await scanner.ScanAsync(input, CancellationToken.None);
        await server;

        Assert.Equal(expectedClean, result.IsClean);
        Assert.Contains(expectedClean ? "OK" : "FOUND", result.Response);
    }

    [Fact]
    public async Task Scanner_fails_closed_when_not_configured()
    {
        var configuration = new ConfigurationBuilder().Build();
        var scanner = new ClamAvScanner(configuration);
        using var input = new MemoryStream([1, 2, 3]);

        var exception = await Assert.ThrowsAsync<InvalidOperationException>(
            () => scanner.ScanAsync(input, CancellationToken.None));

        Assert.Equal("malware_scanner_not_configured", exception.Message);
    }
}
