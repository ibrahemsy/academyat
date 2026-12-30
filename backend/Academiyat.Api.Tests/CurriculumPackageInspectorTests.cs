using System.IO.Compression;
using System.Security.Cryptography;
using System.Text;
using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CurriculumPackageInspectorTests
{
    private readonly CurriculumPackageInspector _inspector = new();

    [Fact]
    public async Task Valid_package_is_previewed_without_extracting_files()
    {
        var archive = BuildPackage();

        using var input = new MemoryStream(archive);
        var result = await _inspector.InspectAsync(input, CancellationToken.None);

        Assert.True(result.IsValid);
        Assert.Equal("package-001", result.PackageId);
        Assert.Equal("course-1", result.CourseId);
        Assert.Equal("منهج تجريبي", result.CourseTitle);
        Assert.Equal(1, result.LevelCount);
        Assert.Equal(1, result.UnitCount);
        Assert.Equal(1, result.LessonCount);
        Assert.Equal(1, result.AssetCount);
        Assert.Empty(result.Errors);
    }

    [Fact]
    public async Task Package_with_zip_slip_path_is_rejected()
    {
        var archive = BuildPackage(extraEntries:
        [
            ("../outside.json", "{}")
        ]);

        using var input = new MemoryStream(archive);
        var result = await _inspector.InspectAsync(input, CancellationToken.None);

        Assert.False(result.IsValid);
        Assert.Contains(result.Errors, error => error == "unsafe_archive_path");
    }

    [Fact]
    public async Task Package_with_asset_hash_mismatch_is_rejected()
    {
        var archive = BuildPackage(overrideAssetHash: new string('0', 64));

        using var input = new MemoryStream(archive);
        var result = await _inspector.InspectAsync(input, CancellationToken.None);

        Assert.False(result.IsValid);
        Assert.Contains(result.Errors, error => error.StartsWith("asset_sha256_mismatch:", StringComparison.Ordinal));
    }

    [Fact]
    public async Task Package_with_undeclared_lesson_asset_reference_is_rejected()
    {
        var archive = BuildPackage(lessonAssetId: "asset-not-in-manifest");

        using var input = new MemoryStream(archive);
        var result = await _inspector.InspectAsync(input, CancellationToken.None);

        Assert.False(result.IsValid);
        Assert.Contains(result.Errors, error => error.StartsWith(
            "lesson_references_undeclared_asset:", StringComparison.Ordinal));
    }

    [Fact]
    public async Task Package_with_unsupported_mime_or_mismatched_extension_is_rejected()
    {
        var archive = BuildPackage(
            overrideAssetMimeType: "application/octet-stream",
            overrideAssetFileName: "intro.bin",
            overrideAssetKind: "other");

        using var input = new MemoryStream(archive);
        var result = await _inspector.InspectAsync(input, CancellationToken.None);

        Assert.False(result.IsValid);
        Assert.Contains(result.Errors, error =>
            error.StartsWith("asset_type_unsupported_or_mismatched:", StringComparison.Ordinal));
    }

    [Fact]
    public async Task Package_with_supported_open_document_asset_is_previewed()
    {
        var odtBytes = BuildOpenDocumentArchive("application/vnd.oasis.opendocument.text");
        var archive = BuildPackage(
            overrideAssetMimeType: "application/vnd.oasis.opendocument.text",
            overrideAssetFileName: "lesson-notes.odt",
            overrideAssetKind: "document",
            overrideAssetBytes: odtBytes);

        using var input = new MemoryStream(archive);
        var result = await _inspector.InspectAsync(input, CancellationToken.None);

        Assert.True(result.IsValid, string.Join("; ", result.Errors));
        Assert.Equal(1, result.AssetCount);
    }

    [Fact]
    public async Task Package_with_missing_level_file_is_rejected()
    {
        var archive = BuildPackage(omitLevelFile: true);

        using var input = new MemoryStream(archive);
        var result = await _inspector.InspectAsync(input, CancellationToken.None);

        Assert.False(result.IsValid);
        Assert.Contains(result.Errors, error => error.StartsWith("level_file_missing:", StringComparison.Ordinal));
    }

    private static byte[] BuildPackage(
        string? overrideAssetHash = null,
        string lessonAssetId = "asset-image-0001",
        bool omitLevelFile = false,
        (string Path, string Content)[]? extraEntries = null,
        string overrideAssetMimeType = "image/png",
        string overrideAssetFileName = "intro.png",
        string overrideAssetKind = "image",
        byte[]? overrideAssetBytes = null)
    {
        var assetBytes = overrideAssetBytes ?? new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A };
        var hash = overrideAssetHash ?? Convert.ToHexString(SHA256.HashData(assetBytes)).ToLowerInvariant();

        var package = """
        {
          "schemaVersion": "1.0.0",
          "format": "academiyat-content-package",
          "packageId": "package-001",
          "coursePath": "courses/course-1/course.json",
          "levelPaths": ["courses/course-1/levels/level-1.json"],
          "mediaManifestPath": "media/manifest.json",
          "assetsRoot": "assets"
        }
        """;

        var course = """
        {
          "schemaVersion": "1.0.0",
          "documentType": "course",
          "id": "course-1",
          "slug": "course-1",
          "title": { "ar": "منهج تجريبي" },
          "academic": { "stage": "professional", "subjectId": "general" },
          "delivery": { "mode": "self_paced" },
          "status": "draft",
          "visibility": "private",
          "language": "ar",
          "levelRefs": [
            {
              "id": "level-1",
              "path": "levels/level-1.json",
              "title": { "ar": "المستوى الأول" },
              "order": 1,
              "status": "draft",
              "version": 1
            }
          ],
          "contentVersion": 1,
          "provenance": { "license": "owned", "reviewStatus": "needs_review" }
        }
        """;

        var level = $$"""
        {
          "schemaVersion": "1.0.0",
          "documentType": "level",
          "id": "level-1",
          "courseId": "course-1",
          "title": { "ar": "المستوى الأول" },
          "status": "draft",
          "version": 1,
          "units": [
            {
              "id": "unit-1",
              "order": 1,
              "lessons": [
                {
                  "id": "lesson-1",
                  "title": { "ar": "الدرس الأول" },
                  "order": 1,
                  "status": "draft",
                  "contentVersion": 1,
                  "content": {
                    "blocks": [
                      { "id": "block-1", "type": "image", "assetId": "{{lessonAssetId}}" }
                    ]
                  }
                }
              ]
            }
          ],
          "assessments": []
        }
        """;

        var manifest = $$"""
        {
          "schemaVersion": "1.0.0",
          "importId": "import-001",
          "format": "academiyat-media-bundle",
          "assets": [
            {
              "assetId": "asset-image-0001",
              "kind": "{{overrideAssetKind}}",
              "relativePath": "assets/images/{{overrideAssetFileName}}",
              "fileName": "{{overrideAssetFileName}}",
              "mimeType": "{{overrideAssetMimeType}}",
              "sizeBytes": {{assetBytes.Length}},
              "sha256": "{{hash}}",
              "source": { "provider": "direct_upload" },
              "rights": { "status": "owned" }
            }
          ]
        }
        """;

        using var output = new MemoryStream();
        using (var zip = new ZipArchive(output, ZipArchiveMode.Create, leaveOpen: true))
        {
            AddEntry(zip, "package.json", package);
            AddEntry(zip, "courses/course-1/course.json", course);
            if (!omitLevelFile)
                AddEntry(zip, "courses/course-1/levels/level-1.json", level);
            AddEntry(zip, "media/manifest.json", manifest);
            var asset = zip.CreateEntry($"assets/images/{overrideAssetFileName}");
            using (var stream = asset.Open()) stream.Write(assetBytes);

            foreach (var (path, content) in extraEntries ?? [])
                AddEntry(zip, path, content);
        }
        return output.ToArray();
    }

    private static byte[] BuildOpenDocumentArchive(string mimeType)
    {
        using var output = new MemoryStream();
        using (var archive = new ZipArchive(output, ZipArchiveMode.Create, leaveOpen: true))
        {
            var mime = archive.CreateEntry("mimetype", CompressionLevel.NoCompression);
            using (var writer = new StreamWriter(mime.Open(), Encoding.ASCII))
                writer.Write(mimeType);
            foreach (var name in new[] { "content.xml", "meta.xml" })
            {
                var entry = archive.CreateEntry(name, CompressionLevel.Optimal);
                using var writer = new StreamWriter(entry.Open(), new UTF8Encoding(false));
                writer.Write("<document/>");
            }
        }
        return output.ToArray();
    }

    private static void AddEntry(ZipArchive zip, string path, string content)
    {
        var entry = zip.CreateEntry(path, CompressionLevel.Optimal);
        using var writer = new StreamWriter(entry.Open(), new UTF8Encoding(false));
        writer.Write(content);
    }
}
