using Academiyat.Api;
using Microsoft.AspNetCore.Http;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class MultipartMediaUploadReaderTests
{
    [Theory]
    [InlineData("lecture.mp4")]
    [InlineData("notes.pdf")]
    [InlineData("video.webm")]
    public void Original_file_name_accepts_plain_supported_names(string fileName)
    {
        Assert.True(MultipartMediaUploadReader.IsValidOriginalFileName(fileName));
    }

    [Theory]
    [InlineData("lesson-01")]
    [InlineData("Level_2")]
    [InlineData("123")]
    public void Content_identifiers_accept_bounded_ascii_keys(string value)
    {
        Assert.True(MultipartMediaUploadReader.IsValidContentIdentifier(value));
    }

    [Theory]
    [InlineData("")]
    [InlineData(" ")]
    [InlineData("../lesson")]
    [InlineData("lesson/one")]
    [InlineData("lesson\\\\one")]
    [InlineData("lesson one")]
    [InlineData("lesson.one")]
    [InlineData("lesson?x=1")]
    public void Content_identifiers_reject_path_and_delimiter_characters(string value)
    {
        Assert.False(MultipartMediaUploadReader.IsValidContentIdentifier(value));
    }

    [Fact]
    public void Content_identifiers_reject_values_longer_than_eighty_characters()
    {
        Assert.False(MultipartMediaUploadReader.IsValidContentIdentifier(new string('a', 81)));
    }

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    [InlineData(".")]
    [InlineData("..")]
    [InlineData("../secret.pdf")]
    [InlineData("folder\\\\secret.pdf")]
    [InlineData("bad\u0000name.pdf")]
    public void Original_file_name_rejects_empty_traversal_and_control_names(string fileName)
    {
        Assert.False(MultipartMediaUploadReader.IsValidOriginalFileName(fileName));
    }

    [Theory]
    [InlineData("../academy", false)]
    [InlineData("academy-one", true)]
    public async Task Reader_rejects_invalid_storage_identity_before_parsing_request(
        string academyId, bool emptyAsset)
    {
        var context = new DefaultHttpContext();
        context.Request.ContentType = "application/json";
        context.Request.Body = new MemoryStream();

        await Assert.ThrowsAsync<InvalidDataException>(() =>
            MultipartMediaUploadReader.ReadAndStoreAsync(
                context.Request, null!, academyId,
                emptyAsset ? Guid.Empty : Guid.NewGuid(), CancellationToken.None));
    }

    [Theory]
    [InlineData(0L)]
    [InlineData(-1L)]
    [InlineData(2_157_969_409L)]
    public async Task Reader_rejects_invalid_declared_request_size_before_parsing(long contentLength)
    {
        var context = new DefaultHttpContext();
        context.Request.ContentType = "application/json";
        context.Request.ContentLength = contentLength;
        context.Request.Body = new MemoryStream();

        await Assert.ThrowsAsync<InvalidDataException>(() =>
            MultipartMediaUploadReader.ReadAndStoreAsync(
                context.Request, null!, "academy-one", Guid.NewGuid(), CancellationToken.None));
    }

    [Fact]
    public async Task Reader_rejects_non_multipart_content_before_storage()
    {
        var context = new DefaultHttpContext();
        context.Request.ContentType = "application/json";
        context.Request.Body = new MemoryStream();

        await Assert.ThrowsAsync<InvalidDataException>(() =>
            MultipartMediaUploadReader.ReadAndStoreAsync(
                context.Request, null!, "academy", Guid.NewGuid(), CancellationToken.None));
    }

    [Fact]
    public async Task Reader_rejects_missing_or_oversized_boundary_before_storage()
    {
        foreach (var contentType in new[]
        {
            "multipart/form-data",
            "multipart/form-data; boundary=" + new string('x', 129)
        })
        {
            var context = new DefaultHttpContext();
            context.Request.ContentType = contentType;
            context.Request.Body = new MemoryStream();

            await Assert.ThrowsAsync<InvalidDataException>(() =>
                MultipartMediaUploadReader.ReadAndStoreAsync(
                    context.Request, null!, "academy", Guid.NewGuid(), CancellationToken.None));
        }
    }

    [Theory]
    [InlineData("lessonId", "../outside", null)]
    [InlineData("unitId", "unit/escape", null)]
    [InlineData("lessonId", "lesson-one", "unitId")]
    public async Task Reader_rejects_invalid_or_conflicting_media_target_before_storage(
        string targetField, string targetValue, string? conflictingField)
    {
        const string boundary = "academiyat-target-boundary";
        var body = "--academiyat-target-boundary\r\n"
            + "Content-Disposition: form-data; name=\\"kind\\"\r\n\r\nvideo\r\n"
            + "--academiyat-target-boundary\r\n"
            + "Content-Disposition: form-data; name=\\"expectedVersion\\"\r\n\r\n1\r\n"
            + $"--academiyat-target-boundary\r\nContent-Disposition: form-data; name=\\"{targetField}\\"\r\n\r\n{targetValue}\r\n";
        if (conflictingField is not null)
            body += $"--academiyat-target-boundary\r\nContent-Disposition: form-data; name=\\"{conflictingField}\\"\r\n\r\nunit-one\r\n";
        body += "--academiyat-target-boundary\r\n"
            + "Content-Disposition: form-data; name=\\"file\\"; filename=\\"lecture.mp4\\"\r\n"
            + "Content-Type: video/mp4\r\n\r\nvideo-data\r\n"
            + "--academiyat-target-boundary--\r\n";
        var context = new DefaultHttpContext();
        context.Request.ContentType = $"multipart/form-data; boundary={boundary}";
        context.Request.Body = new MemoryStream(System.Text.Encoding.UTF8.GetBytes(body));

        await Assert.ThrowsAsync<InvalidDataException>(() =>
            MultipartMediaUploadReader.ReadAndStoreAsync(
                context.Request, null!, "academy", Guid.NewGuid(), CancellationToken.None));
    }

    [Theory]
    [InlineData("kind", "video", "")]
    [InlineData("kind", "archive", "1")]
    [InlineData("kind", "pdf", "0")]
    [InlineData("kind", "video", "-1")]
    public async Task Reader_rejects_file_when_required_metadata_is_missing_or_invalid(
        string kindField, string kind, string version)
    {
        const string boundary = "academiyat-required-metadata-boundary";
        var body = "--academiyat-required-metadata-boundary\\r\\n"
            + $"Content-Disposition: form-data; name=\\"{kindField}\\"\\r\\n\\r\\n{kind}\\r\\n";
        if (version.Length > 0)
        {
            body += "--academiyat-required-metadata-boundary\\r\\n"
                + "Content-Disposition: form-data; name=\\"expectedVersion\\"\\r\\n\\r\\n"
                + version + "\\r\\n";
        }
        body += "--academiyat-required-metadata-boundary\\r\\n"
            + "Content-Disposition: form-data; name=\\"file\\"; filename=\\"lecture.mp4\\"\\r\\n"
            + "Content-Type: video/mp4\\r\\n\\r\\nvideo-data\\r\\n"
            + "--academiyat-required-metadata-boundary--\\r\\n";
        var context = new DefaultHttpContext();
        context.Request.ContentType = $"multipart/form-data; boundary={boundary}";
        context.Request.Body = new MemoryStream(System.Text.Encoding.UTF8.GetBytes(body));

        await Assert.ThrowsAsync<InvalidDataException>(() =>
            MultipartMediaUploadReader.ReadAndStoreAsync(
                context.Request, null!, "academy", Guid.NewGuid(), CancellationToken.None));
    }

    [Fact]
    public async Task Reader_rejects_file_before_required_metadata_without_opening_storage()
    {
        const string boundary = "academiyat-order-boundary";
        var body = "--academiyat-order-boundary\r\n"
            + "Content-Disposition: form-data; name=\"file\"; filename=\"lecture.pdf\"\r\n"
            + "Content-Type: application/pdf\r\n\r\n%PDF-1.7\r\n"
            + "--academiyat-order-boundary--\r\n";
        var context = new DefaultHttpContext();
        context.Request.ContentType = $"multipart/form-data; boundary={boundary}";
        context.Request.Body = new MemoryStream(System.Text.Encoding.UTF8.GetBytes(body));

        await Assert.ThrowsAsync<InvalidDataException>(() =>
            MultipartMediaUploadReader.ReadAndStoreAsync(
                context.Request, null!, "academy", Guid.NewGuid(), CancellationToken.None));
    }

    [Fact]
    public async Task Reader_rejects_metadata_fields_over_the_character_limit()
    {
        const string boundary = "academiyat-size-boundary";
        var body = "--academiyat-size-boundary\r\n"
            + "Content-Disposition: form-data; name=\\"kind\\"\r\n\r\n"
            + new string('x', 4097) + "\r\n"
            + "--academiyat-size-boundary--\r\n";
        var context = new DefaultHttpContext();
        context.Request.ContentType = $"multipart/form-data; boundary={boundary}";
        context.Request.Body = new MemoryStream(System.Text.Encoding.UTF8.GetBytes(body));

        await Assert.ThrowsAsync<InvalidDataException>(() =>
            MultipartMediaUploadReader.ReadAndStoreAsync(
                context.Request, null!, "academy", Guid.NewGuid(), CancellationToken.None));
    }

    [Fact]
    public async Task Reader_rejects_unknown_and_duplicate_metadata_fields_before_storage()
    {
        const string boundary = "academiyat-test-boundary";
        foreach (var body in new[]
        {
            "--academiyat-test-boundary\r\nContent-Disposition: form-data; name=\"unexpected\"\r\n\r\nvalue\r\n--academiyat-test-boundary--\r\n",
            "--academiyat-test-boundary\r\nContent-Disposition: form-data; name=\"kind\"\r\n\r\nvideo\r\n--academiyat-test-boundary\r\nContent-Disposition: form-data; name=\"kind\"\r\n\r\nvideo\r\n--academiyat-test-boundary--\r\n"
        })
        {
            var context = new DefaultHttpContext();
            context.Request.ContentType = $"multipart/form-data; boundary={boundary}";
            context.Request.Body = new MemoryStream(System.Text.Encoding.UTF8.GetBytes(body));

            await Assert.ThrowsAsync<InvalidDataException>(() =>
                MultipartMediaUploadReader.ReadAndStoreAsync(
                    context.Request, null!, "academy", Guid.NewGuid(), CancellationToken.None));
        }
    }
}
