using System.Text.Json;
using Academiyat.Api;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.FileProviders;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CourseContentStoreCatalogTests : IDisposable
{
    private readonly string _root = Path.Combine(
        Path.GetTempPath(), "academiyat-catalog-tests-" + Guid.NewGuid().ToString("N"));

    public CourseContentStoreCatalogTests()
    {
        Directory.CreateDirectory(Path.Combine(_root, "catalog"));
    }

    [Fact]
    public async Task Public_catalog_contains_only_approved_published_public_courses()
    {
        WriteCatalog("""
        {
          "academies": [{"id":"programming","title":{"ar":"البرمجة"}}],
          "courses": [
            {"id":"public-course","status":"published","visibility":"public","reviewStatus":"approved"},
            {"id":"draft-course","status":"draft","visibility":"private","reviewStatus":"needs_review"},
            {"id":"pending-course","status":"published","visibility":"public","reviewStatus":"pending"}
          ]
        }
        """);

        var store = CreateStore();
        var publicJson = await store.ReadCatalogAsync(CancellationToken.None);
        var adminJson = await store.ReadCatalogAsync(CancellationToken.None, includeDrafts: true);

        Assert.NotNull(publicJson);
        using var publicDocument = JsonDocument.Parse(publicJson);
        var publicCourses = publicDocument.RootElement.GetProperty("courses");
        Assert.Single(publicCourses.EnumerateArray());
        Assert.Equal("public-course", publicCourses[0].GetProperty("id").GetString());

        Assert.NotNull(adminJson);
        using var adminDocument = JsonDocument.Parse(adminJson);
        Assert.Equal(3, adminDocument.RootElement.GetProperty("courses").GetArrayLength());
    }

    [Fact]
    public async Task Malformed_course_entry_is_rejected_instead_of_silently_dropped()
    {
        WriteCatalog("""
        {
          "academies": [],
          "courses": [
            {"id":"valid-course","status":"published","visibility":"public","reviewStatus":"approved"},
            null
          ]
        }
        """);

        var store = CreateStore();
        await Assert.ThrowsAsync<JsonException>(
            () => store.ReadCatalogAsync(CancellationToken.None));
    }

    [Fact]
    public async Task Non_array_courses_field_is_rejected()
    {
        WriteCatalog("""{"academies":[],"courses":{}}""");

        var store = CreateStore();
        await Assert.ThrowsAsync<JsonException>(
            () => store.ReadCatalogAsync(CancellationToken.None));
    }


    [Fact]
    public async Task Empty_course_identifier_is_rejected()
    {
        WriteCatalog("""{"academies":[],"courses":[{"id":"  " }]}""");

        var store = CreateStore();
        await Assert.ThrowsAsync<JsonException>(
            () => store.ReadCatalogAsync(CancellationToken.None));
    }

    [Fact]
    public async Task Malformed_academy_entry_is_rejected()
    {
        WriteCatalog("""{"academies":[{"id":""}],"courses":[]}""");

        var store = CreateStore();
        await Assert.ThrowsAsync<JsonException>(
            () => store.ReadCatalogAsync(CancellationToken.None));
    }

    [Fact]
    public async Task Legacy_catalogue_without_academies_remains_supported()
    {
        WriteCatalog("""{"courses":[{"id":"legacy-course"}]}""");

        var store = CreateStore();
        var json = await store.ReadCatalogAsync(CancellationToken.None, includeDrafts: true);

        Assert.NotNull(json);
        using var document = JsonDocument.Parse(json);
        Assert.Empty(document.RootElement.GetProperty("academies").EnumerateArray());
        Assert.Equal("legacy-course",
            document.RootElement.GetProperty("courses")[0].GetProperty("id").GetString());
    }


    [Fact]
    public async Task Same_course_identifier_is_allowed_across_different_academies()
    {
        WriteCatalog("""
        {
          "academies": [{"id":"academy-a"},{"id":"academy-b"}],
          "courses": [
            {"id":"intro","academyId":"academy-a"},
            {"id":"intro","academyId":"academy-b"}
          ]
        }
        """);

        var json = await CreateStore().ReadCatalogAsync(
            CancellationToken.None, includeDrafts: true);

        using var document = JsonDocument.Parse(json!);
        Assert.Equal(2, document.RootElement.GetProperty("courses").GetArrayLength());
    }

    [Fact]
    public async Task Duplicate_course_identifiers_inside_same_academy_are_rejected()
    {
        WriteCatalog("""
        {
          "academies": [{"id":"academy-a"}],
          "courses": [
            {"id":"intro","academyId":"academy-a"},
            {"id":"intro","academyId":"academy-a"}
          ]
        }
        """);

        await Assert.ThrowsAsync<JsonException>(() =>
            CreateStore().ReadCatalogAsync(CancellationToken.None, includeDrafts: true));
    }

    [Fact]
    public async Task Duplicate_legacy_course_identifiers_without_academy_are_rejected()
    {
        WriteCatalog("""{"academies":[],"courses":[{"id":"same"},{"id":"same"}]}""");

        await Assert.ThrowsAsync<JsonException>(() =>
            CreateStore().ReadCatalogAsync(CancellationToken.None, includeDrafts: true));
    }

    [Fact]
    public async Task Duplicate_academy_identifiers_are_rejected()
    {
        WriteCatalog("""{"academies":[{"id":"programming"},{"id":"programming"}],"courses":[]}""");

        var store = CreateStore();
        await Assert.ThrowsAsync<JsonException>(
            () => store.ReadCatalogAsync(CancellationToken.None, includeDrafts: true));
    }

    [Fact]
    public async Task Course_with_unknown_academy_reference_is_rejected()
    {
        WriteCatalog("""{"academies":[{"id":"programming"}],"courses":[{"id":"course","academyId":"unknown"}]}""");

        var store = CreateStore();
        await Assert.ThrowsAsync<JsonException>(
            () => store.ReadCatalogAsync(CancellationToken.None, includeDrafts: true));
    }

    private void WriteCatalog(string json) =>
        File.WriteAllText(Path.Combine(_root, "catalog", "courses-index.json"), json);

    private CourseContentStore CreateStore()
    {
        var environment = new TestEnvironment(_root);
        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Content:Root"] = _root
            })
            .Build();
        return new CourseContentStore(environment, configuration);
    }

    public void Dispose()
    {
        if (Directory.Exists(_root)) Directory.Delete(_root, recursive: true);
    }

    private sealed class TestEnvironment(string contentRoot) : IWebHostEnvironment
    {
        public string ApplicationName { get; set; } = "Academiyat.Api.Tests";
        public IFileProvider WebRootFileProvider { get; set; } = new NullFileProvider();
        public string WebRootPath { get; set; } = contentRoot;
        public string EnvironmentName { get; set; } = "Development";
        public string ContentRootPath { get; set; } = contentRoot;
        public IFileProvider ContentRootFileProvider { get; set; } = new NullFileProvider();
    }
}
