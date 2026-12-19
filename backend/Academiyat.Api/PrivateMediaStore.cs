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
            var root = Path.GetFullPath(string.IsNullOrWhiteSpace(configured)
                ? Path.Combine(environment.ContentRootPath, "private-media")
                : configured);
            var webRootPath = environment.WebRootPath;
            if (!string.IsNullOrWhiteSpace(webRootPath))
            {
                var webRoot = Path.GetFullPath(webRootPath);
                var comparison = OperatingSystem.IsWindows()
                    ? StringComparison.OrdinalIgnoreCase
                    : StringComparison.Ordinal;
                if (root.Equals(webRoot, comparison)
                    || root.StartsWith(webRoot + Path.DirectorySeparatorChar, comparison))
                    throw new InvalidOperationException("Private media storage must be outside the web root.");
            }
            return root;
        }
    }

    public async Task<StoredMediaFile> SaveAsync(
        IFormFile file, string academyId, Guid assetId, string extension,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(file);
        if (file.Length <= 0)
            throw new InvalidOperationException("Media file must not be empty.");
        await using var input = file.OpenReadStream();
        return await SaveAsync(input, file.ContentType, file.Length,
            academyId, assetId, extension, cancellationToken);
    }

    // Stream overload is used by multipart streaming endpoints so request bodies
    // can be written directly to private storage without buffering the full file.
    // The caller owns the input stream; this method only owns the destination file.
    public async Task<StoredMediaFile> SaveAsync(
        Stream input, string contentType, long? declaredLength,
        string academyId, Guid assetId, string extension,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(input);
        if (!input.CanRead)
            throw new ArgumentException("Media input stream must be readable.", nameof(input));
        if (!System.Text.RegularExpressions.Regex.IsMatch(
            academyId, "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$"))
            throw new InvalidOperationException("Invalid academy identifier.");
        if (assetId == Guid.Empty)
            throw new InvalidOperationException("Invalid media asset identifier.");
        extension = extension?.Trim().ToLowerInvariant() ?? "";
        contentType = contentType?.Split(';', 2)[0].Trim().ToLowerInvariant() ?? "";

        var expectedContentType = extension switch
        {
            ".pdf" => "application/pdf",
            ".mp4" => "video/mp4",
            ".webm" => "video/webm",
            _ => throw new InvalidOperationException("Unsupported media extension.")
        };
        if (!string.Equals(contentType, expectedContentType, StringComparison.Ordinal))
            throw new InvalidOperationException("Media content type does not match its file extension.");

        var maximumBytes = extension switch
        {
            ".pdf" => 50L * 1024 * 1024,
            ".mp4" or ".webm" => 2L * 1024 * 1024 * 1024,
            _ => throw new InvalidOperationException("Unsupported media extension.")
        };
        if (declaredLength is <= 0 || declaredLength > maximumBytes)
            throw new InvalidOperationException("Media file size is outside the permitted limit.");

        var root = Root;
        // Inspect every existing ancestor before Directory.CreateDirectory:
        // creating first and checking afterwards could create directories outside
        // the intended storage tree when an ancestor is already a symlink.
        EnsureSafeStoragePath(root);
        Directory.CreateDirectory(root);
        EnsureSafeStoragePath(root);
        var directory = Path.Combine(root, academyId);
        Directory.CreateDirectory(directory);
        EnsureSafeStoragePath(directory);
        var fileName = $"{assetId:N}{extension}";
        var fullPath = Path.Combine(directory, fileName);
        var ownsPartialFile = false;
        try
        {
            long written = 0;
            using var hasher = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
            var buffer = new byte[128 * 1024];
            await using (var output = new FileStream(
                fullPath, FileMode.CreateNew, FileAccess.Write, FileShare.None,
                buffer.Length, FileOptions.Asynchronous | FileOptions.SequentialScan))
            {
                // Only remove the destination on failure if this invocation created it.
                // A CreateNew collision must never delete another upload's existing file.
                ownsPartialFile = true;
                while (true)
                {
                    var read = await input.ReadAsync(buffer.AsMemory(), cancellationToken);
                    if (read == 0) break;
                    written += read;
                    if (written > maximumBytes || (declaredLength.HasValue && written > declaredLength.Value))
                        throw new InvalidOperationException("Media file exceeded its declared or permitted size.");
                    hasher.AppendData(buffer, 0, read);
                    await output.WriteAsync(buffer.AsMemory(0, read), cancellationToken);
                }
                await output.FlushAsync(cancellationToken);
            }

            if (written <= 0 || (declaredLength.HasValue && written != declaredLength.Value))
                throw new InvalidOperationException("Media stream length did not match its declared length.");

            return new StoredMediaFile(
                $"{academyId}/{fileName}",
                contentType,
                written,
                Convert.ToHexString(hasher.GetHashAndReset()).ToLowerInvariant());
        }
        catch
        {
            if (ownsPartialFile && File.Exists(fullPath)) File.Delete(fullPath);
            throw;
        }
    }

    public async Task<bool> HasValidSignatureAsync(
        string storageKey, string extension, CancellationToken cancellationToken)
    {
        var stream = OpenRead(storageKey);
        if (stream is null) return false;
        await using (stream)
        {
            var header = new byte[12];
            var read = await stream.ReadAsync(header.AsMemory(0, header.Length), cancellationToken);
            return extension switch
            {
                ".pdf" => read >= 5 && header.AsSpan(0, 5).SequenceEqual("%PDF-"u8),
                ".mp4" => read >= 8 && header.AsSpan(4, 4).SequenceEqual("ftyp"u8),
                ".webm" => read >= 4 && header.AsSpan(0, 4).SequenceEqual(new byte[] { 0x1A, 0x45, 0xDF, 0xA3 }),
                _ => false
            };
        }
    }

    public FileStream? OpenRead(string storageKey)
    {
        var parts = storageKey.Split('/', StringSplitOptions.RemoveEmptyEntries);
        if (parts.Length != 2
            || !System.Text.RegularExpressions.Regex.IsMatch(parts[0], "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$")
            || !System.Text.RegularExpressions.Regex.IsMatch(parts[1], "^[a-fA-F0-9]{32}[.](mp4|webm|pdf)$"))
            return null;

        var root = Path.GetFullPath(Root);
        var directory = Path.Combine(root, parts[0]);
        var path = Path.GetFullPath(Path.Combine(directory, parts[1]));
        var comparison = OperatingSystem.IsWindows()
            ? StringComparison.OrdinalIgnoreCase
            : StringComparison.Ordinal;
        if (!path.StartsWith(root + Path.DirectorySeparatorChar, comparison)
            || !IsSafeStoragePath(path)
            || !File.Exists(path))
            return null;
        return new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read,
            1024 * 1024, FileOptions.Asynchronous | FileOptions.SequentialScan);
    }

    private static bool IsSafeStoragePath(string path)
    {
        var fullPath = Path.GetFullPath(path);
        var filesystemRoot = Path.GetPathRoot(fullPath);
        if (string.IsNullOrEmpty(filesystemRoot)) return false;

        var current = filesystemRoot;
        var relative = Path.GetRelativePath(filesystemRoot, fullPath);
        foreach (var segment in relative.Split(
            [Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar],
            StringSplitOptions.RemoveEmptyEntries))
        {
            current = Path.Combine(current, segment);
            if (HasReparsePointOrCannotInspect(current)) return false;
        }
        return true;
    }

    private static bool HasReparsePointOrCannotInspect(string path)
    {
        try
        {
            return (File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0;
        }
        catch (FileNotFoundException)
        {
            return false;
        }
        catch (DirectoryNotFoundException)
        {
            return false;
        }
        catch (IOException)
        {
            return true;
        }
        catch (UnauthorizedAccessException)
        {
            return true;
        }
    }

    private static void EnsureSafeStoragePath(string path)
    {
        if (!IsSafeStoragePath(path))
            throw new InvalidOperationException("Private media storage cannot traverse symbolic links or reparse points.");
    }

    public Task DeleteAsync(string storageKey)
    {
        // Validate the opaque key and storage boundaries without opening the file
        // for reading. DeleteFile itself operates on the directory entry, so a
        // symlink swapped into place is unlinked rather than followed.
        var parts = storageKey.Split('/', StringSplitOptions.RemoveEmptyEntries);
        if (parts.Length != 2
            || !System.Text.RegularExpressions.Regex.IsMatch(
                parts[0], "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$")
            || !System.Text.RegularExpressions.Regex.IsMatch(
                parts[1], "^[a-fA-F0-9]{32}[.](mp4|webm|pdf)$"))
            return Task.CompletedTask;

        var root = Path.GetFullPath(Root);
        var directory = Path.Combine(root, parts[0]);
        var path = Path.GetFullPath(Path.Combine(directory, parts[1]));
        var comparison = OperatingSystem.IsWindows()
            ? StringComparison.OrdinalIgnoreCase
            : StringComparison.Ordinal;
        if (!path.StartsWith(root + Path.DirectorySeparatorChar, comparison)
            || !IsSafeStoragePath(directory))
            return Task.CompletedTask;

        // Inspect the parent directory only. The leaf may deliberately be a
        // symlink swapped into place; File.Delete unlinks that entry without
        // following it or deleting its target.
        File.Delete(path);
        return Task.CompletedTask;
    }
}
