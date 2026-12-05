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

    [Theory]
    [InlineData(".jpg", "image/jpeg", new byte[] { 255, 216, 255, 224, 0, 16, 74, 70, 73, 70, 0, 1 })]
    [InlineData(".png", "image/png", new byte[] { 137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 0 })]
    [InlineData(".webp", "image/webp", new byte[] { 82, 73, 70, 70, 4, 0, 0, 0, 87, 69, 66, 80 })]
    public async Task Supported_image_formats_are_signature_checked(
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
        using (var opened = store.OpenRead(saved.StorageKey))
            Assert.NotNull(opened);
        await store.DeleteAsync(saved.StorageKey);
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
    public void Storage_key_cannot_escape_private_root()
    {
        var store = new PrivateMediaStore(_environment, _configuration);
        Assert.Null(store.OpenRead("../outside.pdf"));
        Assert.Null(store.OpenRead("programming/../../outside.pdf"));
        Assert.Null(store.OpenRead("programming/not-a-random-name.pdf"));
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
