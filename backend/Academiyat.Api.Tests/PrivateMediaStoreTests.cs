using System.Text;
using Academiyat.Api;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.FileProviders;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class PrivateMediaStoreTests : IDisposable
{
    private readonly string _root;
    private readonly string _mediaRoot;
    private readonly TestEnvironment _environment;
    private readonly IConfiguration _configuration;

    public PrivateMediaStoreTests()
    {
        _root = Path.Combine(Path.GetTempPath(), "academiyat-media-tests", Guid.NewGuid().ToString("N"));
        _mediaRoot = Path.Combine(_root, "private");
        Directory.CreateDirectory(_root);
        _environment = new TestEnvironment(_root);
        _configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Media:Root"] = _mediaRoot
            })
            .Build();
    }

    [Fact]
    public async Task Pdf_is_saved_outside_web_root_with_random_key_and_hash()
    {
        var bytes = Encoding.ASCII.GetBytes("%PDF-1.7\nAcademiyat private test");
        await using var source = new MemoryStream(bytes);
        var formFile = new FormFile(source, 0, bytes.Length, "file", "student-private.pdf")
        {
            Headers = new HeaderDictionary(),
            ContentType = "application/pdf"
        };
        var store = new PrivateMediaStore(_environment, _configuration);
        var id = Guid.NewGuid();

        var saved = await store.SaveAsync(
            formFile, "programming", id, ".pdf", CancellationToken.None);

        Assert.DoesNotContain("student-private.pdf", saved.StorageKey);
        Assert.Matches("^[a-zA-Z0-9_-]+/[a-fA-F0-9]{32}[.]pdf$", saved.StorageKey);
        Assert.Equal(bytes.Length, saved.SizeBytes);
        Assert.Equal(64, saved.Sha256.Length);
        Assert.True(await store.HasValidSignatureAsync(saved.StorageKey, ".pdf", CancellationToken.None));
        var storedPath = Path.GetFullPath(Path.Combine(
            _mediaRoot, saved.StorageKey.Replace('/', Path.DirectorySeparatorChar)));
        Assert.StartsWith(Path.GetFullPath(_mediaRoot), storedPath);
        Assert.False(storedPath.StartsWith(
            Path.GetFullPath(_environment.WebRootPath) + Path.DirectorySeparatorChar,
            StringComparison.Ordinal));
        await store.DeleteAsync(saved.StorageKey);
        Assert.Null(store.OpenRead(saved.StorageKey));
    }


    [Theory]
    [InlineData(".mp4", "video/mp4", new byte[] { 0, 0, 0, 24, 102, 116, 121, 112, 105, 115, 111, 109 })]
    [InlineData(".webm", "video/webm", new byte[] { 26, 69, 223, 163, 147, 66, 134, 129 })]
    public async Task Supported_video_containers_are_signature_checked(
        string extension, string contentType, byte[] bytes)
    {
        await using var source = new MemoryStream(bytes);
        var formFile = new FormFile(source, 0, bytes.Length, "file", "lesson" + extension)
        {
            Headers = new HeaderDictionary(),
            ContentType = contentType
        };
        var store = new PrivateMediaStore(_environment, _configuration);
        var saved = await store.SaveAsync(
            formFile, "programming", Guid.NewGuid(), extension, CancellationToken.None);

        Assert.True(await store.HasValidSignatureAsync(
            saved.StorageKey, extension, CancellationToken.None));
        await store.DeleteAsync(saved.StorageKey);
    }

    [Fact]
    public async Task Duplicate_asset_write_does_not_delete_the_existing_media_file()
    {
        var store = new PrivateMediaStore(_environment, _configuration);
        var assetId = Guid.NewGuid();
        var originalBytes = Encoding.ASCII.GetBytes("%PDF-1.7\\noriginal");
        await using (var original = new MemoryStream(originalBytes))
        {
            await store.SaveAsync(original, "application/pdf", originalBytes.Length,
                "programming", assetId, ".pdf", CancellationToken.None);
        }

        var replacementBytes = Encoding.ASCII.GetBytes("%PDF-1.7\\nreplacement");
        await using var replacement = new MemoryStream(replacementBytes);
        await Assert.ThrowsAsync<IOException>(() => store.SaveAsync(
            replacement, "application/pdf", replacementBytes.Length,
            "programming", assetId, ".pdf", CancellationToken.None));

        var stored = store.OpenRead($"programming/{assetId:N}.pdf");
        Assert.NotNull(stored);
        await using (stored)
        {
            using var result = new MemoryStream();
            await stored!.CopyToAsync(result);
            Assert.Equal(originalBytes, result.ToArray());
        }
    }

    [Fact]
    public async Task File_extension_does_not_override_invalid_content_signature()
    {
        var bytes = Encoding.ASCII.GetBytes("not a real PDF document");
        await using var source = new MemoryStream(bytes);
        var formFile = new FormFile(source, 0, bytes.Length, "file", "fake.pdf")
        {
            Headers = new HeaderDictionary(),
            ContentType = "application/pdf"
        };
        var store = new PrivateMediaStore(_environment, _configuration);
        var saved = await store.SaveAsync(
            formFile, "programming", Guid.NewGuid(), ".pdf", CancellationToken.None);

        Assert.False(await store.HasValidSignatureAsync(
            saved.StorageKey, ".pdf", CancellationToken.None));
        await store.DeleteAsync(saved.StorageKey);
    }


    [Fact]
    public async Task Storage_inside_web_root_is_rejected()
    {
        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Media:Root"] = _environment.WebRootPath
            })
            .Build();
        var store = new PrivateMediaStore(_environment, configuration);
        var bytes = Encoding.ASCII.GetBytes("%PDF-1.7");
        await using var source = new MemoryStream(bytes);
        var formFile = new FormFile(source, 0, bytes.Length, "file", "file.pdf")
        {
            Headers = new HeaderDictionary(),
            ContentType = "application/pdf"
        };

        await Assert.ThrowsAsync<InvalidOperationException>(() =>
            store.SaveAsync(formFile, "programming", Guid.NewGuid(), ".pdf", CancellationToken.None));
    }

    [Fact]
    public async Task Save_rejects_empty_asset_identifier_before_creating_storage_file()
    {
        var store = new PrivateMediaStore(_environment, _configuration);
        var bytes = Encoding.ASCII.GetBytes("%PDF-1.7");
        await using var source = new MemoryStream(bytes);

        await Assert.ThrowsAsync<InvalidOperationException>(() => store.SaveAsync(
            source, "application/pdf", bytes.Length,
            "programming", Guid.Empty, ".pdf", CancellationToken.None));

        Assert.False(Directory.Exists(_mediaRoot));
    }

    [Theory]
    [InlineData(".pdf", "video/mp4")]
    [InlineData(".mp4", "application/pdf")]
    [InlineData(".webm", "video/mp4")]
    public async Task Save_rejects_content_type_that_does_not_match_extension(
        string extension, string contentType)
    {
        var store = new PrivateMediaStore(_environment, _configuration);
        var bytes = Encoding.ASCII.GetBytes("media");
        await using var source = new MemoryStream(bytes);

        await Assert.ThrowsAsync<InvalidOperationException>(() => store.SaveAsync(
            source, contentType, bytes.Length,
            "programming", Guid.NewGuid(), extension, CancellationToken.None));

        Assert.False(Directory.Exists(_mediaRoot));
    }

    [Fact]
    public async Task Save_accepts_matching_content_type_with_parameters()
    {
        var store = new PrivateMediaStore(_environment, _configuration);
        var bytes = Encoding.ASCII.GetBytes("%PDF-1.7\\ncontent type parameters");
        await using var source = new MemoryStream(bytes);
        var saved = await store.SaveAsync(source, "Application/PDF; charset=binary", bytes.Length,
            "programming", Guid.NewGuid(), ".PDF", CancellationToken.None);

        Assert.Equal("application/pdf", saved.ContentType);
        await store.DeleteAsync(saved.StorageKey);
    }

    [Fact]
    public async Task Unsupported_media_extension_is_rejected_before_storage()
    {
        var bytes = Encoding.ASCII.GetBytes("not allowed");
        await using var source = new MemoryStream(bytes);
        var formFile = new FormFile(source, 0, bytes.Length, "file", "payload.exe")
        {
            Headers = new HeaderDictionary(),
            ContentType = "application/octet-stream"
        };
        var store = new PrivateMediaStore(_environment, _configuration);

        await Assert.ThrowsAsync<InvalidOperationException>(() =>
            store.SaveAsync(formFile, "programming", Guid.NewGuid(), ".exe", CancellationToken.None));
        if (Directory.Exists(_mediaRoot))
            Assert.Empty(Directory.EnumerateFiles(_mediaRoot, "*", SearchOption.AllDirectories));
    }

    [Fact]
    public async Task Save_rejects_symlinked_academy_storage_directory()
    {
        var outside = Path.Combine(_root, "outside");
        Directory.CreateDirectory(outside);
        Directory.CreateDirectory(_mediaRoot);
        var linkedDirectory = Path.Combine(_mediaRoot, "programming");
        try
        {
            Directory.CreateSymbolicLink(linkedDirectory, outside);
        }
        catch (Exception exception) when (
            exception is UnauthorizedAccessException
            or PlatformNotSupportedException
            or IOException)
        {
            // Some Windows and restricted CI environments do not permit symlink creation.
            return;
        }

        var bytes = Encoding.ASCII.GetBytes("%PDF-1.7\\nsymlink test");
        await using var source = new MemoryStream(bytes);
        var store = new PrivateMediaStore(_environment, _configuration);

        await Assert.ThrowsAsync<InvalidOperationException>(() => store.SaveAsync(
            source, "application/pdf", bytes.Length,
            "programming", Guid.NewGuid(), ".pdf", CancellationToken.None));

        Assert.Empty(Directory.EnumerateFiles(outside));
    }

    [Fact]
    public async Task Save_rejects_a_symlinked_parent_of_the_private_storage_root()
    {
        var outside = Path.Combine(_root, "outside-parent");
        var linkedParent = Path.Combine(_root, "linked-parent");
        Directory.CreateDirectory(outside);
        try
        {
            Directory.CreateSymbolicLink(linkedParent, outside);
        }
        catch (Exception exception) when (
            exception is UnauthorizedAccessException
            or PlatformNotSupportedException
            or IOException)
        {
            return;
        }

        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Media:Root"] = Path.Combine(linkedParent, "private")
            })
            .Build();
        var store = new PrivateMediaStore(_environment, configuration);
        var bytes = Encoding.ASCII.GetBytes("%PDF-1.7\\nancestor symlink test");
        await using var source = new MemoryStream(bytes);

        await Assert.ThrowsAsync<InvalidOperationException>(() => store.SaveAsync(
            source, "application/pdf", bytes.Length,
            "programming", Guid.NewGuid(), ".pdf", CancellationToken.None));

        Assert.False(Directory.Exists(Path.Combine(outside, "private")));
        Assert.Empty(Directory.EnumerateFiles(outside, "*", SearchOption.AllDirectories));
    }

    [Fact]
    public async Task Open_and_delete_reject_a_symlinked_parent_of_the_private_storage_root()
    {
        var outside = Path.Combine(_root, "outside-parent");
        var linkedParent = Path.Combine(_root, "linked-parent");
        var assetId = Guid.NewGuid();
        Directory.CreateDirectory(Path.Combine(outside, "private", "programming"));
        var outsideFile = Path.Combine(outside, "private", "programming", $"{assetId:N}.pdf");
        var bytes = Encoding.ASCII.GetBytes("%PDF-1.7\\nancestor symlink read test");
        await File.WriteAllBytesAsync(outsideFile, bytes);
        try
        {
            Directory.CreateSymbolicLink(linkedParent, outside);
        }
        catch (Exception exception) when (
            exception is UnauthorizedAccessException
            or PlatformNotSupportedException
            or IOException)
        {
            return;
        }

        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Media:Root"] = Path.Combine(linkedParent, "private")
            })
            .Build();
        var store = new PrivateMediaStore(_environment, configuration);
        var key = $"programming/{assetId:N}.pdf";

        Assert.Null(store.OpenRead(key));
        await store.DeleteAsync(key);
        Assert.True(File.Exists(outsideFile));
    }

    [Fact]
    public async Task Open_read_rejects_a_media_file_replaced_with_a_symbolic_link()
    {
        var store = new PrivateMediaStore(_environment, _configuration);
        var assetId = Guid.NewGuid();
        var bytes = Encoding.ASCII.GetBytes("%PDF-1.7\\nsymlink target test");
        await using var source = new MemoryStream(bytes);
        var saved = await store.SaveAsync(
            source, "application/pdf", bytes.Length,
            "programming", assetId, ".pdf", CancellationToken.None);
        var storedPath = Path.Combine(_mediaRoot, saved.StorageKey.Replace('/', Path.DirectorySeparatorChar));
        var outsidePath = Path.Combine(_root, "outside.pdf");
        await File.WriteAllBytesAsync(outsidePath, bytes);
        File.Delete(storedPath);

        try
        {
            File.CreateSymbolicLink(storedPath, outsidePath);
        }
        catch (Exception exception) when (
            exception is UnauthorizedAccessException
            or PlatformNotSupportedException
            or IOException)
        {
            return;
        }

        Assert.Null(store.OpenRead(saved.StorageKey));
        Assert.True(File.Exists(outsidePath));
    }

    [Fact]
    public async Task Delete_unlinks_a_replaced_media_symlink_without_deleting_its_target()
    {
        var store = new PrivateMediaStore(_environment, _configuration);
        var bytes = Encoding.ASCII.GetBytes("%PDF-1.7\\nsymlink delete test");
        await using var source = new MemoryStream(bytes);
        var saved = await store.SaveAsync(
            source, "application/pdf", bytes.Length,
            "programming", Guid.NewGuid(), ".pdf", CancellationToken.None);
        var storedPath = Path.Combine(_mediaRoot, saved.StorageKey.Replace('/', Path.DirectorySeparatorChar));
        var outsidePath = Path.Combine(_root, "outside-delete.pdf");
        await File.WriteAllBytesAsync(outsidePath, bytes);
        File.Delete(storedPath);

        try
        {
            File.CreateSymbolicLink(storedPath, outsidePath);
        }
        catch (Exception exception) when (
            exception is UnauthorizedAccessException
            or PlatformNotSupportedException
            or IOException)
        {
            return;
        }

        await store.DeleteAsync(saved.StorageKey);

        Assert.True(File.Exists(outsidePath));
        Assert.False(File.Exists(storedPath));
    }

    [Fact]
    public void Storage_key_cannot_escape_private_root()
    {
        var store = new PrivateMediaStore(_environment, _configuration);
        Assert.Null(store.OpenRead("../outside.pdf"));
        Assert.Null(store.OpenRead("programming/../../outside.pdf"));
        Assert.Null(store.OpenRead("programming/not-a-random-name.pdf"));
    }

    [Theory]
    [InlineData(".pdf", 52428801L)]
    [InlineData(".mp4", 2147483649L)]
    [InlineData(".webm", 2147483649L)]
    public async Task Direct_stream_save_rejects_declared_size_above_format_limit(
        string extension, long declaredLength)
    {
        await using var source = new MemoryStream(Encoding.ASCII.GetBytes("small input"));
        var store = new PrivateMediaStore(_environment, _configuration);

        await Assert.ThrowsAsync<InvalidOperationException>(() => store.SaveAsync(
            source,
            extension == ".pdf" ? "application/pdf" : "video/" + extension[1..],
            declaredLength,
            "programming",
            Guid.NewGuid(),
            extension,
            CancellationToken.None));

        if (Directory.Exists(_mediaRoot))
            Assert.Empty(Directory.EnumerateFiles(_mediaRoot, "*", SearchOption.AllDirectories));
    }

    [Fact]
    public async Task Direct_stream_save_verifies_declared_length_and_hash()
    {
        var bytes = Encoding.ASCII.GetBytes("%PDF-1.7\nstreamed content");
        await using var source = new MemoryStream(bytes);
        var store = new PrivateMediaStore(_environment, _configuration);

        var saved = await store.SaveAsync(
            source, "application/pdf", bytes.Length,
            "programming", Guid.NewGuid(), ".pdf", CancellationToken.None);

        Assert.Equal(bytes.Length, saved.SizeBytes);
        Assert.Equal(Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(bytes)).ToLowerInvariant(), saved.Sha256);
        Assert.True(await store.HasValidSignatureAsync(saved.StorageKey, ".pdf", CancellationToken.None));
        await store.DeleteAsync(saved.StorageKey);
    }

    [Fact]
    public async Task Direct_stream_save_rejects_length_mismatch_and_removes_partial_file()
    {
        var bytes = Encoding.ASCII.GetBytes("%PDF-1.7\nshort");
        await using var source = new MemoryStream(bytes);
        var store = new PrivateMediaStore(_environment, _configuration);

        await Assert.ThrowsAsync<InvalidOperationException>(() => store.SaveAsync(
            source, "application/pdf", bytes.Length + 3L,
            "programming", Guid.NewGuid(), ".pdf", CancellationToken.None));

        if (Directory.Exists(_mediaRoot))
            Assert.Empty(Directory.EnumerateFiles(_mediaRoot, "*", SearchOption.AllDirectories));
    }

    [Fact]
    public async Task Create_new_collision_does_not_delete_existing_media()
    {
        var assetId = Guid.NewGuid();
        var directory = Path.Combine(_mediaRoot, "programming");
        Directory.CreateDirectory(directory);
        var existingPath = Path.Combine(directory, $"{assetId:N}.pdf");
        var existingBytes = Encoding.ASCII.GetBytes("%PDF-1.7\nexisting asset");
        await File.WriteAllBytesAsync(existingPath, existingBytes);

        var incomingBytes = Encoding.ASCII.GetBytes("%PDF-1.7\nincoming asset");
        await using var source = new MemoryStream(incomingBytes);
        var store = new PrivateMediaStore(_environment, _configuration);

        await Assert.ThrowsAsync<IOException>(() => store.SaveAsync(
            source, "application/pdf", incomingBytes.Length,
            "programming", assetId, ".pdf", CancellationToken.None));

        Assert.Equal(existingBytes, await File.ReadAllBytesAsync(existingPath));
    }

    [Fact]
    public async Task Multipart_reader_streams_pdf_after_bounded_metadata_fields()
    {
        const string boundary = "academiyat-test-boundary";
        var payload = "%PDF-1.7\nstreamed multipart pdf";
        var body = $"--{boundary}\r\n" +
            "Content-Disposition: form-data; name=\"kind\"\r\n\r\n" +
            "pdf\r\n" +
            $"--{boundary}\r\n" +
            "Content-Disposition: form-data; name=\"expectedVersion\"\r\n\r\n" +
            "1\r\n" +
            $"--{boundary}\r\n" +
            "Content-Disposition: form-data; name=\"file\"; filename=\"lesson.pdf\"\r\n" +
            "Content-Type: application/pdf\r\n\r\n" +
            payload + "\r\n" +
            $"--{boundary}--\r\n";
        var context = new DefaultHttpContext();
        context.Request.ContentType = $"multipart/form-data; boundary={boundary}";
        context.Request.Body = new MemoryStream(Encoding.UTF8.GetBytes(body));
        context.Request.ContentLength = context.Request.Body.Length;
        var store = new PrivateMediaStore(_environment, _configuration);

        var upload = await MultipartMediaUploadReader.ReadAndStoreAsync(
            context.Request, store, "programming", Guid.NewGuid(), CancellationToken.None);

        Assert.Equal("pdf", upload.Kind);
        Assert.Equal(1, upload.ExpectedVersion);
        Assert.Equal("lesson.pdf", upload.OriginalFileName);
        Assert.Equal(Encoding.UTF8.GetByteCount(payload), upload.Stored.SizeBytes);
        Assert.True(await store.HasValidSignatureAsync(
            upload.Stored.StorageKey, ".pdf", CancellationToken.None));
        await store.DeleteAsync(upload.Stored.StorageKey);
    }

    [Fact]
    public async Task Multipart_reader_deletes_stored_file_when_trailing_section_is_present()
    {
        const string boundary = "academiyat-trailing-section";
        var payload = "%PDF-1.7\ntrailing field test";
        var body = $"--{boundary}\r\n" +
            "Content-Disposition: form-data; name=\"kind\"\r\n\r\n" +
            "pdf\r\n" +
            $"--{boundary}\r\n" +
            "Content-Disposition: form-data; name=\"expectedVersion\"\r\n\r\n" +
            "1\r\n" +
            $"--{boundary}\r\n" +
            "Content-Disposition: form-data; name=\"file\"; filename=\"lesson.pdf\"\r\n" +
            "Content-Type: application/pdf\r\n\r\n" +
            payload + "\r\n" +
            $"--{boundary}\r\n" +
            "Content-Disposition: form-data; name=\"unexpected\"\r\n\r\n" +
            "no\r\n" +
            $"--{boundary}--\r\n";
        var context = new DefaultHttpContext();
        context.Request.ContentType = $"multipart/form-data; boundary={boundary}";
        context.Request.Body = new MemoryStream(Encoding.UTF8.GetBytes(body));
        var store = new PrivateMediaStore(_environment, _configuration);

        await Assert.ThrowsAsync<InvalidDataException>(() =>
            MultipartMediaUploadReader.ReadAndStoreAsync(
                context.Request, store, "programming", Guid.NewGuid(), CancellationToken.None));

        if (Directory.Exists(_mediaRoot))
            Assert.Empty(Directory.EnumerateFiles(_mediaRoot, "*", SearchOption.AllDirectories));
    }

    [Fact]
    public async Task Multipart_reader_rejects_file_before_required_metadata()
    {
        const string boundary = "academiyat-invalid-order";
        var body = $"--{boundary}\r\n" +
            "Content-Disposition: form-data; name=\"file\"; filename=\"lesson.pdf\"\r\n" +
            "Content-Type: application/pdf\r\n\r\n" +
            "%PDF-1.7\r\n" +
            $"--{boundary}--\r\n";
        var context = new DefaultHttpContext();
        context.Request.ContentType = $"multipart/form-data; boundary={boundary}";
        context.Request.Body = new MemoryStream(Encoding.UTF8.GetBytes(body));
        var store = new PrivateMediaStore(_environment, _configuration);

        await Assert.ThrowsAsync<InvalidDataException>(() =>
            MultipartMediaUploadReader.ReadAndStoreAsync(
                context.Request, store, "programming", Guid.NewGuid(), CancellationToken.None));

        if (Directory.Exists(_mediaRoot))
            Assert.Empty(Directory.EnumerateFiles(_mediaRoot, "*", SearchOption.AllDirectories));
    }

    public void Dispose()
    {
        if (Directory.Exists(_root)) Directory.Delete(_root, recursive: true);
    }

    private sealed class TestEnvironment(string contentRoot) : IWebHostEnvironment
    {
        public string ApplicationName { get; set; } = "Academiyat.Api.Tests";
        public IFileProvider WebRootFileProvider { get; set; } = new NullFileProvider();
        public string WebRootPath { get; set; } = Path.Combine(contentRoot, "wwwroot");
        public string EnvironmentName { get; set; } = "Development";
        public string ContentRootPath { get; set; } = contentRoot;
        public IFileProvider ContentRootFileProvider { get; set; } = new NullFileProvider();
    }
}
