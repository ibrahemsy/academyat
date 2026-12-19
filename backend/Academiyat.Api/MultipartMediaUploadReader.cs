using Microsoft.AspNetCore.WebUtilities;
using Microsoft.Net.Http.Headers;
using System.Text;

namespace Academiyat.Api;

public sealed record MultipartMediaUpload(
    string Kind,
    int ExpectedVersion,
    string? LessonId,
    string? UnitId,
    string OriginalFileName,
    string Extension,
    StoredMediaFile Stored);

public static class MultipartMediaUploadReader
{
    private const int MaximumFieldCharacters = 4096;
    private static readonly HashSet<string> AllowedFields =
        new(StringComparer.Ordinal) { "kind", "expectedVersion", "lessonId", "unitId" };

    // The Flutter client sends form fields before the file. Enforce that order so
    // the server can validate metadata and stream the file without buffering it.
    public static async Task<MultipartMediaUpload> ReadAndStoreAsync(
        HttpRequest request,
        PrivateMediaStore media,
        string academyId,
        Guid assetId,
        CancellationToken cancellationToken)
    {
        if (!IsValidContentIdentifier(academyId) || assetId == Guid.Empty)
            throw new InvalidDataException("Invalid media storage identity.");
        if (request.ContentLength is <= 0 or > 2_157_969_408L)
            throw new InvalidDataException("Media request size is outside the permitted range.");

        if (!MediaTypeHeaderValue.TryParse(request.ContentType, out var mediaType)
            || !string.Equals(mediaType.MediaType.Value, "multipart/form-data", StringComparison.OrdinalIgnoreCase))
            throw new InvalidDataException("Expected multipart/form-data.");

        var boundary = HeaderUtilities.RemoveQuotes(mediaType.Boundary).Value;
        if (string.IsNullOrWhiteSpace(boundary) || boundary.Length > 128)
            throw new InvalidDataException("Invalid multipart boundary.");

        var reader = new MultipartReader(boundary, request.Body)
        {
            HeadersCountLimit = 16,
            HeadersLengthLimit = 16 * 1024,
            BodyLengthLimit = 2L * 1024 * 1024 * 1024
        };

        var fields = new Dictionary<string, string>(StringComparer.Ordinal);
        MultipartSection? section;
        while ((section = await reader.ReadNextSectionAsync(cancellationToken)) is not null)
        {
            if (!ContentDispositionHeaderValue.TryParse(section.ContentDisposition, out var disposition)
                || !string.Equals(disposition.DispositionType.Value, "form-data", StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("Invalid multipart section.");

            var name = HeaderUtilities.RemoveQuotes(disposition.Name).Value;
            if (string.IsNullOrWhiteSpace(name))
                throw new InvalidDataException("Multipart field name is required.");

            var hasFileName = disposition.FileName.HasValue || disposition.FileNameStar.HasValue;
            if (!hasFileName)
            {
                if (!AllowedFields.Contains(name) || fields.ContainsKey(name))
                    throw new InvalidDataException("Unknown or duplicate multipart field.");
                fields[name] = await ReadBoundedFieldAsync(section.Body, cancellationToken);
                continue;
            }

            if (!string.Equals(name, "file", StringComparison.Ordinal)
                || !fields.TryGetValue("kind", out var kind)
                || !fields.TryGetValue("expectedVersion", out var versionText)
                || !int.TryParse(versionText, out var expectedVersion)
                || expectedVersion < 1)
                throw new InvalidDataException("File must follow valid kind and expectedVersion fields.");

            kind = kind.Trim().ToLowerInvariant();
            var suppliedName = HeaderUtilities.RemoveQuotes(
                disposition.FileNameStar.HasValue ? disposition.FileNameStar : disposition.FileName).Value ?? "";
            var originalFileName = Path.GetFileName(suppliedName.Replace('\\', '/'));
            if (!IsValidOriginalFileName(originalFileName))
                throw new InvalidDataException("Invalid original file name.");
            var extension = Path.GetExtension(originalFileName).ToLowerInvariant();
            var contentType = section.ContentType ?? "";
            var validVideo = kind == "video"
                && ((extension == ".mp4" && contentType.Equals("video/mp4", StringComparison.OrdinalIgnoreCase))
                    || (extension == ".webm" && contentType.Equals("video/webm", StringComparison.OrdinalIgnoreCase)));
            var validPdf = kind == "pdf" && extension == ".pdf"
                && contentType.Equals("application/pdf", StringComparison.OrdinalIgnoreCase);
            if (!validVideo && !validPdf)
                throw new InvalidDataException("Unsupported media type.");

            long? declaredLength = null;
            var sectionHeaders = section.Headers;
            if (sectionHeaders is not null && sectionHeaders.TryGetValue("Content-Length", out var rawLength))
            {
                if (!long.TryParse(rawLength.ToString(), out var parsedLength) || parsedLength <= 0)
                    throw new InvalidDataException("Invalid file length.");
                declaredLength = parsedLength;
            }

            var lessonId = fields.TryGetValue("lessonId", out var lesson) && !string.IsNullOrWhiteSpace(lesson)
                ? lesson.Trim() : null;
            var unitId = fields.TryGetValue("unitId", out var unit) && !string.IsNullOrWhiteSpace(unit)
                ? unit.Trim() : null;
            if ((lessonId is not null && !IsValidContentIdentifier(lessonId))
                || (unitId is not null && !IsValidContentIdentifier(unitId))
                || (lessonId is not null && unitId is not null))
            {
                throw new InvalidDataException("Invalid or conflicting media target.");
            }

            var stored = await media.SaveAsync(
                section.Body, contentType, declaredLength,
                academyId, assetId, extension, cancellationToken);
            try
            {
                // Reject trailing fields/files rather than silently accepting ambiguous requests.
                if (await reader.ReadNextSectionAsync(cancellationToken) is not null)
                    throw new InvalidDataException("The file must be the final multipart section.");

                return new MultipartMediaUpload(
                    kind, expectedVersion, lessonId, unitId, originalFileName, extension, stored);
            }
            catch
            {
                await media.DeleteAsync(stored.StorageKey);
                throw;
            }
        }

        throw new InvalidDataException("Media file is required.");
    }

    public static bool IsValidContentIdentifier(string? value) =>
        !string.IsNullOrWhiteSpace(value)
        && value.Length <= 80
        && value[0] is >= 'A' and <= 'Z' or >= 'a' and <= 'z' or >= '0' and <= '9'
        && value.All(character =>
            character is >= 'A' and <= 'Z'
                or >= 'a' and <= 'z'
                or >= '0' and <= '9'
                or '_' or '-');

    public static bool IsValidOriginalFileName(string? fileName) =>
        !string.IsNullOrWhiteSpace(fileName)
        && fileName.Length <= 255
        && fileName is not "." and not ".."
        && !fileName.Contains('/')
        && !fileName.Contains('\\')
        && !fileName.Any(char.IsControl);

    private static async Task<string> ReadBoundedFieldAsync(
        Stream input, CancellationToken cancellationToken)
    {
        using var reader = new StreamReader(input, Encoding.UTF8, detectEncodingFromByteOrderMarks: true,
            bufferSize: 1024, leaveOpen: true);
        var buffer = new char[1024];
        var result = new StringBuilder();
        while (true)
        {
            var read = await reader.ReadAsync(buffer.AsMemory(), cancellationToken);
            if (read == 0) break;
            if (result.Length + read > MaximumFieldCharacters)
                throw new InvalidDataException("Multipart field is too large.");
            result.Append(buffer, 0, read);
        }
        return result.ToString();
    }
}
