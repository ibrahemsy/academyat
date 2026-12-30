using System.IO.Compression;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

namespace Academiyat.Api;

public sealed record StoredContentAsset(
    string StorageKey,
    string Kind,
    string ContentType,
    string Extension,
    long SizeBytes,
    string Sha256);

/// <summary>
/// Stores imported learning assets outside the web root using generated opaque names.
/// Only explicitly supported, signature-checked formats are accepted.
/// </summary>
public sealed class PrivateContentAssetStore(IWebHostEnvironment environment, IConfiguration configuration)
{
    private const long MaximumAssetBytes = 128L * 1024 * 1024;

    private static readonly Dictionary<string, (string Kind, HashSet<string> Extensions)> AllowedTypes =
        new(StringComparer.OrdinalIgnoreCase)
        {
            ["image/png"] = ("image", new(StringComparer.OrdinalIgnoreCase) { ".png" }),
            ["image/jpeg"] = ("image", new(StringComparer.OrdinalIgnoreCase) { ".jpg", ".jpeg" }),
            ["image/webp"] = ("image", new(StringComparer.OrdinalIgnoreCase) { ".webp" }),
            ["image/gif"] = ("image", new(StringComparer.OrdinalIgnoreCase) { ".gif" }),
            ["image/bmp"] = ("image", new(StringComparer.OrdinalIgnoreCase) { ".bmp" }),
            ["image/tiff"] = ("image", new(StringComparer.OrdinalIgnoreCase) { ".tif", ".tiff" }),
            ["image/avif"] = ("image", new(StringComparer.OrdinalIgnoreCase) { ".avif" }),
            ["audio/mpeg"] = ("audio", new(StringComparer.OrdinalIgnoreCase) { ".mp3" }),
            ["audio/wav"] = ("audio", new(StringComparer.OrdinalIgnoreCase) { ".wav" }),
            ["audio/x-wav"] = ("audio", new(StringComparer.OrdinalIgnoreCase) { ".wav" }),
            ["audio/ogg"] = ("audio", new(StringComparer.OrdinalIgnoreCase) { ".ogg", ".opus" }),
            ["audio/flac"] = ("audio", new(StringComparer.OrdinalIgnoreCase) { ".flac" }),
            ["audio/aac"] = ("audio", new(StringComparer.OrdinalIgnoreCase) { ".aac" }),
            ["audio/mp4"] = ("audio", new(StringComparer.OrdinalIgnoreCase) { ".m4a" }),
            ["video/mp4"] = ("video", new(StringComparer.OrdinalIgnoreCase) { ".mp4" }),
            ["video/webm"] = ("video", new(StringComparer.OrdinalIgnoreCase) { ".webm" }),
            ["video/quicktime"] = ("video", new(StringComparer.OrdinalIgnoreCase) { ".mov" }),
            ["video/x-matroska"] = ("video", new(StringComparer.OrdinalIgnoreCase) { ".mkv" }),
            ["application/pdf"] = ("pdf", new(StringComparer.OrdinalIgnoreCase) { ".pdf" }),
            ["text/plain"] = ("transcript", new(StringComparer.OrdinalIgnoreCase) { ".txt", ".srt" }),
            ["text/markdown"] = ("document", new(StringComparer.OrdinalIgnoreCase) { ".md" }),
            ["text/vtt"] = ("subtitle", new(StringComparer.OrdinalIgnoreCase) { ".vtt" }),
            ["text/csv"] = ("spreadsheet", new(StringComparer.OrdinalIgnoreCase) { ".csv" }),
            ["application/rtf"] = ("document", new(StringComparer.OrdinalIgnoreCase) { ".rtf" }),
            ["application/vnd.oasis.opendocument.text"] = ("document", new(StringComparer.OrdinalIgnoreCase) { ".odt" }),
            ["application/vnd.oasis.opendocument.spreadsheet"] = ("spreadsheet", new(StringComparer.OrdinalIgnoreCase) { ".ods" }),
            ["application/vnd.oasis.opendocument.presentation"] = ("document", new(StringComparer.OrdinalIgnoreCase) { ".odp" }),
            ["application/vnd.openxmlformats-officedocument.wordprocessingml.document"] =
                ("document", new(StringComparer.OrdinalIgnoreCase) { ".docx" }),
            ["application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"] =
                ("spreadsheet", new(StringComparer.OrdinalIgnoreCase) { ".xlsx" }),
            ["application/vnd.openxmlformats-officedocument.presentationml.presentation"] =
                ("document", new(StringComparer.OrdinalIgnoreCase) { ".pptx" })
        };

    private readonly string _root = Path.GetFullPath(
        Path.Combine(configuration["Media:Root"] ?? Path.Combine(environment.ContentRootPath, "private-media"),
            "content-assets"));
    private readonly string? _webRoot = string.IsNullOrWhiteSpace(environment.WebRootPath)
        ? null
        : Path.GetFullPath(environment.WebRootPath);

    public async Task<StoredContentAsset> SaveAsync(
        Stream input,
        string academyId,
        Guid assetId,
        string originalFileName,
        string declaredContentType,
        long declaredLength,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(input);
        if (!input.CanRead) throw new ArgumentException("Asset stream must be readable.", nameof(input));
        if (!Regex.IsMatch(academyId, "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$", RegexOptions.CultureInvariant))
            throw new InvalidOperationException("invalid_academy_id");
        if (assetId == Guid.Empty) throw new InvalidOperationException("invalid_asset_id");
        if (declaredLength <= 0 || declaredLength > MaximumAssetBytes)
            throw new InvalidOperationException("asset_size_out_of_range");

        var fileName = Path.GetFileName(originalFileName ?? "");
        var extension = Path.GetExtension(fileName).ToLowerInvariant();
        var contentType = (declaredContentType ?? "").Split(';', 2)[0].Trim().ToLowerInvariant();
        if (fileName.Length is < 1 or > 255
            || !AllowedTypes.TryGetValue(contentType, out var type)
            || !type.Extensions.Contains(extension))
            throw new InvalidOperationException("unsupported_asset_type_or_extension");

        EnsureSafeRoot();
        var directory = Path.Combine(_root, academyId);
        Directory.CreateDirectory(directory);
        EnsureSafePath(directory);

        var generatedName = $"{assetId:N}{extension}";
        var destination = Path.Combine(directory, generatedName);
        EnsureSafePath(destination);
        var created = false;
        try
        {
            using var hasher = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
            var header = new byte[Math.Min(32, checked((int)declaredLength))];
            var headerLength = 0;
            while (headerLength < header.Length)
            {
                var read = await input.ReadAsync(header.AsMemory(headerLength), cancellationToken);
                if (read == 0) break;
                headerLength += read;
            }
            if (headerLength != header.Length || !HasValidSignature(contentType, extension, header.AsSpan(0, headerLength)))
                throw new InvalidDataException("asset_signature_mismatch");

            long written = 0;
            await using (var output = new FileStream(
                destination, FileMode.CreateNew, FileAccess.Write, FileShare.None,
                128 * 1024, FileOptions.Asynchronous | FileOptions.SequentialScan))
            {
                created = true;
                await output.WriteAsync(header.AsMemory(0, headerLength), cancellationToken);
                hasher.AppendData(header, 0, headerLength);
                written += headerLength;

                var buffer = new byte[128 * 1024];
                while (true)
                {
                    var read = await input.ReadAsync(buffer.AsMemory(), cancellationToken);
                    if (read == 0) break;
                    written = checked(written + read);
                    if (written > declaredLength || written > MaximumAssetBytes)
                        throw new InvalidDataException("asset_expanded_size_exceeded");
                    hasher.AppendData(buffer, 0, read);
                    await output.WriteAsync(buffer.AsMemory(0, read), cancellationToken);
                }
                await output.FlushAsync(cancellationToken);
            }

            if (written != declaredLength)
                throw new InvalidDataException("asset_size_mismatch");
            if (extension is ".docx" or ".xlsx" or ".pptx")
                ValidateOpenXmlPackage(destination, extension);
            else if (extension is ".odt" or ".ods" or ".odp")
                ValidateOpenDocumentPackage(destination, extension);

            return new StoredContentAsset(
                $"{academyId}/{generatedName}",
                type.Kind,
                contentType,
                extension,
                written,
                Convert.ToHexString(hasher.GetHashAndReset()).ToLowerInvariant());
        }
        catch
        {
            if (created && File.Exists(destination) && IsSafePath(destination))
                File.Delete(destination);
            throw;
        }
    }

    public FileStream? OpenRead(string storageKey)
    {
        if (!TryResolve(storageKey, out var path)) return null;
        return new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read,
            128 * 1024, FileOptions.Asynchronous | FileOptions.SequentialScan);
    }

    public void Delete(string storageKey)
    {
        if (!TryResolve(storageKey, out var path, requireExisting: false)) return;
        if (File.Exists(path)) File.Delete(path);
    }

    private bool TryResolve(string storageKey, out string path, bool requireExisting = true)
    {
        path = "";
        var parts = storageKey.Split('/', StringSplitOptions.RemoveEmptyEntries);
        if (parts.Length != 2
            || !Regex.IsMatch(parts[0], "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$", RegexOptions.CultureInvariant)
            || !Regex.IsMatch(parts[1],
                "^[a-fA-F0-9]{32}[.](png|jpg|jpeg|webp|gif|bmp|tif|tiff|avif|mp3|wav|ogg|opus|flac|aac|m4a|mp4|webm|mov|mkv|pdf|txt|srt|vtt|csv|md|rtf|odt|ods|odp|docx|xlsx|pptx)$",
                RegexOptions.CultureInvariant))
            return false;

        path = Path.GetFullPath(Path.Combine(_root, parts[0], parts[1]));
        var prefix = Path.EndsInDirectorySeparator(_root) ? _root : _root + Path.DirectorySeparatorChar;
        var comparison = OperatingSystem.IsWindows()
            ? StringComparison.OrdinalIgnoreCase
            : StringComparison.Ordinal;
        if (!path.StartsWith(prefix, comparison) || !IsSafePath(path))
            return false;
        return !requireExisting || File.Exists(path);
    }

    private void EnsureSafeRoot()
    {
        if (_webRoot is not null)
        {
            var comparison = OperatingSystem.IsWindows()
                ? StringComparison.OrdinalIgnoreCase
                : StringComparison.Ordinal;
            var prefix = Path.EndsInDirectorySeparator(_webRoot)
                ? _webRoot
                : _webRoot + Path.DirectorySeparatorChar;
            if (_root.Equals(_webRoot, comparison) || _root.StartsWith(prefix, comparison))
                throw new InvalidOperationException("content_asset_root_must_be_outside_web_root");
        }
        EnsureSafePath(_root);
        Directory.CreateDirectory(_root);
        EnsureSafePath(_root);
    }

    private static bool HasValidSignature(string mime, string extension, ReadOnlySpan<byte> header)
    {
        return mime switch
        {
            "image/png" => header.Length >= 8 && header[..8].SequenceEqual(new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A }),
            "image/jpeg" => header.Length >= 3 && header[..3].SequenceEqual(new byte[] { 0xFF, 0xD8, 0xFF }),
            "image/webp" => header.Length >= 12 && header[..4].SequenceEqual("RIFF"u8) && header.Slice(8, 4).SequenceEqual("WEBP"u8),
            "image/gif" => header.Length >= 6 && (header[..6].SequenceEqual("GIF87a"u8) || header[..6].SequenceEqual("GIF89a"u8)),
            "image/bmp" => header.Length >= 2 && header[..2].SequenceEqual("BM"u8),
            "image/tiff" => header.Length >= 4 &&
                (header[..4].SequenceEqual(new byte[] { 0x49, 0x49, 0x2A, 0x00 }) ||
                 header[..4].SequenceEqual(new byte[] { 0x4D, 0x4D, 0x00, 0x2A })),
            "image/avif" => HasIsoBmffBrand(header, "avif", "avis"),
            "audio/wav" or "audio/x-wav" => header.Length >= 12 && header[..4].SequenceEqual("RIFF"u8) && header.Slice(8, 4).SequenceEqual("WAVE"u8),
            "audio/ogg" => header.Length >= 4 && header[..4].SequenceEqual("OggS"u8),
            "audio/flac" => header.Length >= 4 && header[..4].SequenceEqual("fLaC"u8),
            "audio/aac" => header.Length >= 2 && header[0] == 0xFF && (header[1] & 0xF6) == 0xF0,
            "audio/mp4" => HasIsoBmffBrand(header, "M4A ", "M4B ", "mp42", "isom"),
            "audio/mpeg" => header.Length >= 3 && (header[..3].SequenceEqual("ID3"u8) || (header[0] == 0xFF && (header[1] & 0xE0) == 0xE0)),
            "video/mp4" => HasIsoBmffBrand(header, "isom", "iso2", "mp41", "mp42", "avc1", "M4V "),
            "video/quicktime" => HasIsoBmffBrand(header, "qt  "),
            "video/x-matroska" or "video/webm" => header.Length >= 4 && header[..4].SequenceEqual(new byte[] { 0x1A, 0x45, 0xDF, 0xA3 }),
            "application/pdf" => header.Length >= 5 && header[..5].SequenceEqual("%PDF-"u8),
            "application/rtf" => header.Length >= 5 && header[..5].SequenceEqual("{\\rtf"u8),
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
                or "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
                or "application/vnd.openxmlformats-officedocument.presentationml.presentation"
                or "application/vnd.oasis.opendocument.text"
                or "application/vnd.oasis.opendocument.spreadsheet"
                or "application/vnd.oasis.opendocument.presentation"
                => header.Length >= 4 && header[..4].SequenceEqual(new byte[] { 0x50, 0x4B, 0x03, 0x04 }),
            "text/plain" or "text/markdown" or "text/vtt" or "text/csv" =>
                header.IndexOf((byte)0) < 0 && IsUtf8(header),
            _ => false
        };
    }

    private static bool HasIsoBmffBrand(
        ReadOnlySpan<byte> header, params string[] brands)
    {
        if (header.Length < 12 || !header.Slice(4, 4).SequenceEqual("ftyp"u8))
            return false;
        var majorBrand = Encoding.ASCII.GetString(header.Slice(8, 4));
        return brands.Contains(majorBrand, StringComparer.Ordinal);
    }

    private static void ValidateOpenDocumentPackage(string path, string extension)
    {
        using var archive = ZipFile.OpenRead(path);
        if (archive.Entries.Count is < 3 or > 1000)
            throw new InvalidDataException("opendocument_entry_count_out_of_range");
        long expanded = 0;
        var names = new HashSet<string>(StringComparer.Ordinal);
        foreach (var entry in archive.Entries)
        {
            var name = entry.FullName;
            if (string.IsNullOrWhiteSpace(name) || name.Contains('\\')
                || name.StartsWith("/", StringComparison.Ordinal)
                || name.Split('/').Any(part => part is "." or ".."))
                throw new InvalidDataException("opendocument_unsafe_entry_path");
            if (!names.Add(name))
                throw new InvalidDataException("opendocument_duplicate_entry");
            expanded = checked(expanded + entry.Length);
            if (expanded > MaximumAssetBytes * 4)
                throw new InvalidDataException("opendocument_expanded_size_exceeded");
        }
        var expected = extension switch
        {
            ".odt" => "application/vnd.oasis.opendocument.text",
            ".ods" => "application/vnd.oasis.opendocument.spreadsheet",
            ".odp" => "application/vnd.oasis.opendocument.presentation",
            _ => ""
        };
        var mimeEntry = archive.GetEntry("mimetype");
        if (mimeEntry is null || mimeEntry.Length > 128)
            throw new InvalidDataException("opendocument_mimetype_missing");
        using var reader = new StreamReader(mimeEntry.Open(), Encoding.ASCII);
        if (reader.ReadToEnd() != expected)
            throw new InvalidDataException("opendocument_mimetype_mismatch");
        if (!names.Contains("content.xml"))
            throw new InvalidDataException("opendocument_content_missing");
    }

    private static bool IsUtf8(ReadOnlySpan<byte> bytes)
    {
        try
        {
            _ = new UTF8Encoding(false, true).GetString(bytes);
            return true;
        }
        catch (DecoderFallbackException)
        {
            return false;
        }
    }

    private static void ValidateOpenXmlPackage(string path, string extension)
    {
        using var archive = ZipFile.OpenRead(path);
        if (archive.Entries.Count is < 1 or > 500)
            throw new InvalidDataException("openxml_entry_count_out_of_range");
        long expanded = 0;
        var names = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var entry in archive.Entries)
        {
            var name = entry.FullName;
            if (string.IsNullOrWhiteSpace(name) || name.Contains('\\')
                || name.StartsWith("/", StringComparison.Ordinal)
                || name.Split('/').Any(part => part is "." or ".."))
                throw new InvalidDataException("openxml_unsafe_entry_path");
            if (!names.Add(name)) throw new InvalidDataException("openxml_duplicate_entry");
            if (name.EndsWith("vbaProject.bin", StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("macro_enabled_openxml_not_allowed");
            expanded = checked(expanded + entry.Length);
            if (expanded > MaximumAssetBytes * 4)
                throw new InvalidDataException("openxml_expanded_size_exceeded");
        }

        var requiredEntry = extension switch
        {
            ".docx" => "word/document.xml",
            ".xlsx" => "xl/workbook.xml",
            ".pptx" => "ppt/presentation.xml",
            _ => ""
        };
        if (!names.Contains("[Content_Types].xml") || !names.Contains(requiredEntry))
            throw new InvalidDataException("openxml_package_structure_invalid");
    }

    private static void EnsureSafePath(string path)
    {
        if (!IsSafePath(path))
            throw new InvalidOperationException("content_asset_path_is_unsafe");
    }

    private static bool IsSafePath(string path)
    {
        var fullPath = Path.GetFullPath(path);
        var root = Path.GetPathRoot(fullPath);
        if (string.IsNullOrWhiteSpace(root)) return false;
        var current = root;
        foreach (var segment in Path.GetRelativePath(root, fullPath).Split(
            [Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar],
            StringSplitOptions.RemoveEmptyEntries))
        {
            current = Path.Combine(current, segment);
            try
            {
                if ((File.GetAttributes(current) & FileAttributes.ReparsePoint) != 0)
                    return false;
            }
            catch (FileNotFoundException) { }
            catch (DirectoryNotFoundException) { }
            catch (IOException) { return false; }
            catch (UnauthorizedAccessException) { return false; }
        }
        return true;
    }
}
