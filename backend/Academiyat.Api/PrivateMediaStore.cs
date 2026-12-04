using System.Security.Cryptography;

namespace Academiyat.Api;

public sealed record StoredMediaFile(
    string StorageKey,
    string ContentType,
    long SizeBytes,
    string Sha256);

public sealed class PrivateMediaStore(IWebHostEnvironment environment, IConfiguration configuration)
{
    private string Root
    {
        get
        {
            var configured = configuration["Media:Root"];
            if (!string.IsNullOrWhiteSpace(configured)) return Path.GetFullPath(configured);
            return Path.GetFullPath(Path.Combine(environment.ContentRootPath, "private-media"));
        }
    }

    public async Task<StoredMediaFile> SaveAsync(
        IFormFile file, string academyId, Guid assetId, string extension,
        CancellationToken cancellationToken)
    {
        if (!System.Text.RegularExpressions.Regex.IsMatch(
            academyId, "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$"))
            throw new InvalidOperationException("Invalid academy identifier.");

        var directory = Path.Combine(Root, academyId);
        Directory.CreateDirectory(directory);
        var fileName = $"{assetId:N}{extension}";
        var fullPath = Path.Combine(directory, fileName);
        await using (var output = new FileStream(
            fullPath, FileMode.CreateNew, FileAccess.Write, FileShare.None,
            1024 * 1024, FileOptions.Asynchronous | FileOptions.SequentialScan))
        {
            await file.CopyToAsync(output, cancellationToken);
            await output.FlushAsync(cancellationToken);
        }

        await using var input = new FileStream(
            fullPath, FileMode.Open, FileAccess.Read, FileShare.Read,
            1024 * 1024, FileOptions.Asynchronous | FileOptions.SequentialScan);
        var hash = await SHA256.HashDataAsync(input, cancellationToken);
        return new StoredMediaFile(
            $"{academyId}/{fileName}",
            file.ContentType,
            file.Length,
            Convert.ToHexString(hash).ToLowerInvariant());
    }

    public FileStream? OpenRead(string storageKey)
    {
        var parts = storageKey.Split('/', StringSplitOptions.RemoveEmptyEntries);
        if (parts.Length != 2
            || !System.Text.RegularExpressions.Regex.IsMatch(parts[0], "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$")
            || !System.Text.RegularExpressions.Regex.IsMatch(parts[1], "^[a-fA-F0-9]{32}[.](mp4|webm|pdf)$"))
            return null;

        var path = Path.GetFullPath(Path.Combine(Root, parts[0], parts[1]));
        if (!path.StartsWith(Path.GetFullPath(Root) + Path.DirectorySeparatorChar, StringComparison.Ordinal))
            return null;
        return File.Exists(path)
            ? new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read,
                1024 * 1024, FileOptions.Asynchronous | FileOptions.SequentialScan)
            : null;
    }

    public Task DeleteAsync(string storageKey)
    {
        var stream = OpenRead(storageKey);
        if (stream is null) return Task.CompletedTask;
        var path = stream.Name;
        stream.Dispose();
        File.Delete(path);
        return Task.CompletedTask;
    }
}
