using System.Text.Json.Nodes;
using Academiyat.Api;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.FileProviders;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class ContentAuthoringStoreTests : IDisposable
{
    private readonly string _root;
    private readonly ContentAuthoringStore _store;

    public ContentAuthoringStoreTests()
    {
        _root = Path.Combine(Path.GetTempPath(), "academiyat-content-tests", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(Path.Combine(_root, "catalog"));
        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Content:Root"] = _root
            })
            .Build();
        _store = new ContentAuthoringStore(new TestEnvironment(_root), configuration);
    }

    [Fact]
    public async Task Learner_media_publication_check_requires_approved_public_course()
    {
        var courseDirectory = Path.Combine(_root, "academies", "academy-one", "courses", "course-one");
        Directory.CreateDirectory(courseDirectory);
        var coursePath = Path.Combine(courseDirectory, "course.json");
        await File.WriteAllTextAsync(coursePath, """
        {
          "documentType": "course",
          "id": "course-one",
          "status": "published",
          "visibility": "public",
          "provenance": { "reviewStatus": "approved" }
        }
        """);
        Assert.True(await _store.IsCoursePublishedForLearnersAsync("academy-one", "course-one", CancellationToken.None));

        await File.WriteAllTextAsync(coursePath, """
        {
          "documentType": "course",
          "id": "course-one",
          "status": "published",
          "visibility": "unlisted",
          "provenance": { "reviewStatus": "approved" }
        }
        """);
        Assert.True(await _store.IsCoursePublishedForLearnersAsync("academy-one", "course-one", CancellationToken.None));

        await File.WriteAllTextAsync(coursePath, """
        {
          "documentType": "course",
          "id": "course-one",
          "status": "draft",
          "visibility": "private",
          "provenance": { "reviewStatus": "approved" }
        }
        """);
        Assert.False(await _store.IsCoursePublishedForLearnersAsync("academy-one", "course-one", CancellationToken.None));

        await File.WriteAllTextAsync(coursePath, """
        {
          "documentType": "course",
          "id": "course-one",
          "status": "published",
          "visibility": "public",
          "provenance": { "reviewStatus": "needs_review" }
        }
        """);
        Assert.False(await _store.IsCoursePublishedForLearnersAsync("academy-one", "course-one", CancellationToken.None));

        await File.WriteAllTextAsync(coursePath, "{ invalid json");
        Assert.False(await _store.IsCoursePublishedForLearnersAsync("academy-one", "course-one", CancellationToken.None));
    }

    [Fact]
    public async Task Create_academy_rejects_content_root_with_symlinked_parent()
    {
        var outside = Path.Combine(Path.GetTempPath(), "academiyat-content-root-outside", Guid.NewGuid().ToString("N"));
        var linkParent = Path.Combine(Path.GetTempPath(), "academiyat-content-root-link");
        Directory.CreateDirectory(linkParent);
        var link = Path.Combine(linkParent, Guid.NewGuid().ToString("N"));
        var physicalRoot = Path.Combine(outside, "content");
        Directory.CreateDirectory(Path.Combine(physicalRoot, "catalog"));
        await File.WriteAllTextAsync(
            Path.Combine(physicalRoot, "catalog", "courses-index.json"),
            new JsonObject
            {
                ["academies"] = new JsonArray(),
                ["courses"] = new JsonArray()
            }.ToJsonString());

        try
        {
            Directory.CreateSymbolicLink(link, outside);
            var configuredRoot = Path.Combine(link, "content");
            var configuration = new ConfigurationBuilder()
                .AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["Content:Root"] = configuredRoot
                })
                .Build();
            var store = new ContentAuthoringStore(new TestEnvironment(configuredRoot), configuration);

            var result = await store.CreateAcademyAsync(
                "academy-one",
                new JsonObject { ["ar"] = "أكاديمية الاختبار" },
                "university",
                "open",
                CancellationToken.None);

            Assert.False(result.Success);
            Assert.Equal("catalog_not_found", result.Error);
            var saved = JsonNode.Parse(await File.ReadAllTextAsync(
                Path.Combine(physicalRoot, "catalog", "courses-index.json")))!.AsObject();
            Assert.Empty(saved["academies"]!.AsArray());
        }
        finally
        {
            try { Directory.Delete(link); }
            catch (IOException) { }
            if (Directory.Exists(outside)) Directory.Delete(outside, recursive: true);
        }
    }

    [Fact]
    public async Task Create_course_rejects_stage_mismatch_without_creating_orphan_file()
    {
        var catalog = new JsonObject
        {
            ["academies"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "academy-one",
                    ["title"] = new JsonObject { ["ar"] = "أكاديمية الاختبار" },
                    ["stage"] = "university"
                }
            },
            ["courses"] = new JsonArray()
        };
        await File.WriteAllTextAsync(CatalogPath(), catalog.ToJsonString());

        var result = await _store.CreateCourseAsync(
            "academy-one",
            new JsonObject
            {
                ["documentType"] = "course",
                ["id"] = "wrong-stage-course",
                ["title"] = new JsonObject { ["ar"] = "دورة بمرحلة خاطئة" },
                ["academic"] = new JsonObject { ["stage"] = "secondary" }
            },
            CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("academy_stage_mismatch", result.Error);
        Assert.False(File.Exists(Path.Combine(_root, "academies", "academy-one", "courses",
            "wrong-stage-course", "course.json")));
        var savedCatalog = JsonNode.Parse(await File.ReadAllTextAsync(CatalogPath()))!.AsObject();
        Assert.Empty(savedCatalog["courses"]!.AsArray());
    }


    [Fact]
    public async Task Create_course_copies_learning_profile_into_academy_catalog()
    {
        var catalog = new JsonObject
        {
            ["academies"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "academy-one",
                    ["title"] = new JsonObject { ["ar"] = "أكاديمية الاختبار" },
                    ["stage"] = "professional"
                }
            },
            ["courses"] = new JsonArray()
        };
        await File.WriteAllTextAsync(CatalogPath(), catalog.ToJsonString());

        var result = await _store.CreateCourseAsync(
            "academy-one",
            new JsonObject
            {
                ["documentType"] = "course",
                ["id"] = "turkish-a1",
                ["title"] = new JsonObject { ["ar"] = "تعلم التركية", ["tr"] = "Türkçe Öğren" },
                ["academic"] = new JsonObject { ["stage"] = "professional" },
                ["contentDomain"] = "language_learning",
                ["learningProfile"] = new JsonObject
                {
                    ["kind"] = "language",
                    ["instructionLocales"] = new JsonArray("ar"),
                    ["targetLocales"] = new JsonArray("tr"),
                    ["bridgeLocales"] = new JsonArray("en"),
                    ["visibleLanguages"] = new JsonArray("ar", "tr", "en"),
                    ["showBridgeLanguage"] = true
                }
            },
            CancellationToken.None);

        Assert.True(result.Success);
        var savedCatalog = JsonNode.Parse(await File.ReadAllTextAsync(CatalogPath()))!.AsObject();
        var entry = savedCatalog["courses"]![0]!;
        Assert.Equal("language_learning", entry["contentDomain"]!.GetValue<string>());
        Assert.Equal("language", entry["learningProfile"]!["kind"]!.GetValue<string>());
        Assert.Equal("tr", entry["learningProfile"]!["targetLocales"]![0]!.GetValue<string>());
        Assert.Equal("en", entry["learningProfile"]!["bridgeLocales"]![0]!.GetValue<string>());
    }

    [Fact]
    public async Task Read_course_rejects_content_directory_symbolic_link()
    {
        var outside = Path.Combine(Path.GetTempPath(), "academiyat-content-outside", Guid.NewGuid().ToString("N"));
        var outsideCourse = Path.Combine(outside, "academy-one", "courses", "course-one");
        Directory.CreateDirectory(outsideCourse);
        await File.WriteAllTextAsync(
            Path.Combine(outsideCourse, "course.json"),
            new JsonObject
            {
                ["documentType"] = "course",
                ["id"] = "course-one"
            }.ToJsonString());

        try
        {
            var academiesPath = Path.Combine(_root, "academies");
            Directory.CreateSymbolicLink(academiesPath, outside);
            var result = await _store.ReadCourseForEditingAsync(
                "academy-one", "course-one", CancellationToken.None);
            Assert.Null(result);
        }
        finally
        {
            if (Directory.Exists(Path.Combine(_root, "academies")))
                Directory.Delete(Path.Combine(_root, "academies"));
            if (Directory.Exists(outside))
                Directory.Delete(outside, recursive: true);
        }
    }

    [Fact]
    public async Task Create_level_rejects_symbolic_linked_levels_directory()
    {
        await SeedAcademyAndCourseAsync();
        var outside = Path.Combine(Path.GetTempPath(), "academiyat-level-write-outside", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(outside);
        var levelsPath = Path.Combine(_root, "academies", "academy-one", "courses", "course-one", "levels");

        try
        {
            Directory.CreateSymbolicLink(levelsPath, outside);
            var result = await _store.CreateLevelAsync(
                "academy-one", "course-one", NewLevel("level-one"), 1, CancellationToken.None);

            Assert.False(result.Success);
            Assert.Equal("unsafe_content_path", result.Error);
            Assert.Empty(Directory.EnumerateFileSystemEntries(outside));
        }
        finally
        {
            if (Directory.Exists(levelsPath)) Directory.Delete(levelsPath);
            if (Directory.Exists(outside)) Directory.Delete(outside, recursive: true);
        }
    }

    [Fact]
    public async Task Create_level_rejects_dangling_symbolic_linked_levels_directory()
    {
        await SeedAcademyAndCourseAsync();
        var missingTarget = Path.Combine(Path.GetTempPath(), "academiyat-missing-level-target",
            Guid.NewGuid().ToString("N"));
        var levelsPath = Path.Combine(_root, "academies", "academy-one", "courses", "course-one", "levels");

        try
        {
            Directory.CreateSymbolicLink(levelsPath, missingTarget);
            var result = await _store.CreateLevelAsync(
                "academy-one", "course-one", NewLevel("level-one"), 1, CancellationToken.None);

            Assert.False(result.Success);
            Assert.Equal("unsafe_content_path", result.Error);
            Assert.False(Directory.Exists(missingTarget));
        }
        finally
        {
            try
            {
                Directory.Delete(levelsPath);
            }
            catch (DirectoryNotFoundException)
            {
                // The link was not created or was already removed.
            }
            catch (IOException)
            {
                // A dangling link may not be reported by Exists on every platform.
                try { File.Delete(levelsPath); }
                catch (IOException) { }
            }
        }
    }

    [Fact]
    public async Task Read_level_rejects_level_file_symbolic_link()
    {
        await SeedAcademyAndCourseAsync();
        var created = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("level-one"), 1, CancellationToken.None);
        Assert.True(created.Success);

        var outside = Path.Combine(Path.GetTempPath(), "academiyat-level-outside", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(outside);
        var outsideLevel = Path.Combine(outside, "level.json");
        var levelPath = LevelPath("level-one");
        File.Move(levelPath, outsideLevel);

        try
        {
            File.CreateSymbolicLink(levelPath, outsideLevel);
            var result = await _store.ReadLevelForEditingAsync(
                "academy-one", "course-one", "level-one", CancellationToken.None);
            Assert.Null(result);
            Assert.True(File.Exists(outsideLevel));
        }
        finally
        {
            if (File.Exists(levelPath)) File.Delete(levelPath);
            if (File.Exists(outsideLevel)) File.Delete(outsideLevel);
            if (Directory.Exists(outside)) Directory.Delete(outside);
        }
    }

    [Fact]
    public async Task Submit_course_for_review_moves_owned_draft_into_review_queue()
    {
        await SeedAcademyAndCourseAsync();
        var creatorId = Guid.NewGuid();
        var course = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        course["provenance"]!["createdByUserId"] = creatorId.ToString("D");
        await File.WriteAllTextAsync(CoursePath(), course.ToJsonString());

        var result = await _store.SubmitCourseForReviewAsync(
            "academy-one", "course-one", creatorId.ToString("D"), 1, CancellationToken.None);

        Assert.True(result.Success);
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        Assert.Equal("review", saved["status"]!.GetValue<string>());
        Assert.Equal("private", saved["visibility"]!.GetValue<string>());
        Assert.Equal("in_review", saved["provenance"]!["reviewStatus"]!.GetValue<string>());
        Assert.Equal(2, saved["contentVersion"]!.GetValue<int>());
        var catalog = JsonNode.Parse(await File.ReadAllTextAsync(CatalogPath()))!.AsObject();
        Assert.Equal("review", catalog["courses"]![0]!["status"]!.GetValue<string>());
        Assert.Equal("in_review", catalog["courses"]![0]!["reviewStatus"]!.GetValue<string>());
    }

    [Fact]
    public async Task Rejected_course_can_be_resubmitted_and_old_review_notes_are_cleared()
    {
        await SeedAcademyAndCourseAsync();
        var course = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        course["provenance"]!["reviewStatus"] = "rejected";
        course["provenance"]!["reviewNotes"] = "يرجى إضافة مراجع";
        await File.WriteAllTextAsync(CoursePath(), course.ToJsonString());

        var result = await _store.SubmitCourseForReviewAsync(
            "academy-one", "course-one", Guid.NewGuid().ToString("D"), 1, CancellationToken.None);

        Assert.True(result.Success);
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        Assert.Equal("in_review", saved["provenance"]!["reviewStatus"]!.GetValue<string>());
        Assert.Null(saved["provenance"]!["reviewNotes"]);
        Assert.Equal("review", saved["status"]!.GetValue<string>());
    }

    [Fact]
    public async Task Submit_course_for_review_rejects_stale_version_without_changing_course()
    {
        await SeedAcademyAndCourseAsync();
        var result = await _store.SubmitCourseForReviewAsync(
            "academy-one", "course-one", Guid.NewGuid().ToString("D"), 8, CancellationToken.None);
        Assert.False(result.Success);
        Assert.Equal("version_conflict", result.Error);
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        Assert.Equal("draft", saved["status"]!.GetValue<string>());
        Assert.Equal(1, saved["contentVersion"]!.GetValue<int>());
    }

    [Fact]
    public async Task Review_course_approval_publishes_and_updates_catalog()
    {
        await SeedAcademyAndCourseAsync();
        var course = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        course["status"] = "review";
        course["visibility"] = "private";
        course["provenance"] = new JsonObject { ["reviewStatus"] = "needs_review" };
        await File.WriteAllTextAsync(CoursePath(), course.ToJsonString());

        var result = await _store.ReviewCourseAsync(
            "academy-one", "course-one", "approve",
            Guid.NewGuid().ToString("D"), "تم التحقق من المحتوى", 1, CancellationToken.None);

        Assert.True(result.Success);
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        Assert.Equal("published", saved["status"]!.GetValue<string>());
        Assert.Equal("public", saved["visibility"]!.GetValue<string>());
        Assert.Equal("approved", saved["provenance"]!["reviewStatus"]!.GetValue<string>());
        Assert.Equal(2, saved["contentVersion"]!.GetValue<int>());
        var catalog = JsonNode.Parse(await File.ReadAllTextAsync(CatalogPath()))!.AsObject();
        Assert.Equal("published", catalog["courses"]![0]!["status"]!.GetValue<string>());
        Assert.Equal("approved", catalog["courses"]![0]!["reviewStatus"]!.GetValue<string>());
    }

    [Fact]
    public async Task Review_course_rejection_keeps_course_private_and_records_reason()
    {
        await SeedAcademyAndCourseAsync();
        var course = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        course["status"] = "review";
        course["visibility"] = "private";
        course["provenance"] = new JsonObject { ["reviewStatus"] = "in_review" };
        await File.WriteAllTextAsync(CoursePath(), course.ToJsonString());

        var result = await _store.ReviewCourseAsync(
            "academy-one", "course-one", "reject",
            Guid.NewGuid().ToString("D"), "يلزم استكمال المصادر", 1, CancellationToken.None);

        Assert.True(result.Success);
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        Assert.Equal("draft", saved["status"]!.GetValue<string>());
        Assert.Equal("private", saved["visibility"]!.GetValue<string>());
        Assert.Equal("rejected", saved["provenance"]!["reviewStatus"]!.GetValue<string>());
        Assert.Equal("يلزم استكمال المصادر", saved["provenance"]!["reviewNotes"]!.GetValue<string>());
        var catalog = JsonNode.Parse(await File.ReadAllTextAsync(CatalogPath()))!.AsObject();
        Assert.Equal("draft", catalog["courses"]![0]!["status"]!.GetValue<string>());
        Assert.Equal("rejected", catalog["courses"]![0]!["reviewStatus"]!.GetValue<string>());
        Assert.Equal("يلزم استكمال المصادر", catalog["courses"]![0]!["reviewNotes"]!.GetValue<string>());
    }

    [Fact]
    public async Task Review_course_rejects_blank_rejection_reason_without_mutating_course()
    {
        await SeedAcademyAndCourseAsync();
        var course = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        course["status"] = "review";
        course["visibility"] = "private";
        course["provenance"] = new JsonObject { ["reviewStatus"] = "in_review" };
        await File.WriteAllTextAsync(CoursePath(), course.ToJsonString());

        var result = await _store.ReviewCourseAsync(
            "academy-one", "course-one", "reject",
            Guid.NewGuid().ToString("D"), "   ", 1, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("review_rejection_reason_required", result.Error);
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        Assert.Equal("review", saved["status"]!.GetValue<string>());
        Assert.Equal("in_review", saved["provenance"]!["reviewStatus"]!.GetValue<string>());
        Assert.Equal(1, saved["contentVersion"]!.GetValue<int>());
    }

    [Fact]
    public async Task Review_course_rejects_stale_version_and_does_not_publish()
    {
        await SeedAcademyAndCourseAsync();
        var course = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        course["status"] = "review";
        course["provenance"] = new JsonObject { ["reviewStatus"] = "needs_review" };
        await File.WriteAllTextAsync(CoursePath(), course.ToJsonString());

        var result = await _store.ReviewCourseAsync(
            "academy-one", "course-one", "approve",
            Guid.NewGuid().ToString("D"), null, 9, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("version_conflict", result.Error);
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        Assert.Equal("review", saved["status"]!.GetValue<string>());
        Assert.Equal("needs_review", saved["provenance"]!["reviewStatus"]!.GetValue<string>());
    }

    [Fact]
    public async Task Review_course_prevents_creator_self_approval()
    {
        await SeedAcademyAndCourseAsync();
        var creatorId = Guid.NewGuid();
        var course = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        course["status"] = "review";
        course["provenance"] = new JsonObject
        {
            ["reviewStatus"] = "needs_review",
            ["createdByUserId"] = creatorId.ToString("D")
        };
        await File.WriteAllTextAsync(CoursePath(), course.ToJsonString());

        var result = await _store.ReviewCourseAsync(
            "academy-one", "course-one", "approve",
            creatorId.ToString("D"), null, 1, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("creator_cannot_review_own_course", result.Error);
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        Assert.Equal("review", saved["status"]!.GetValue<string>());
    }

    [Fact]
    public async Task Update_course_preserves_persisted_publication_and_review_state()
    {
        await SeedAcademyAndCourseAsync();
        var persisted = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        persisted["status"] = "published";
        persisted["visibility"] = "public";
        persisted["provenance"]!["reviewStatus"] = "approved";
        persisted["provenance"]!["createdByUserId"] = Guid.NewGuid().ToString("D");
        persisted["provenance"]!["reviewedByUserId"] = Guid.NewGuid().ToString("D");
        persisted["provenance"]!["reviewedAt"] = "2026-12-12T10:00:00Z";
        persisted["contentDomain"] = "language_learning";
        persisted["learningProfile"] = new JsonObject
        {
            ["kind"] = "language",
            ["instructionLocales"] = new JsonArray("ar"),
            ["targetLocales"] = new JsonArray("tr"),
            ["bridgeLocales"] = new JsonArray("en"),
            ["visibleLanguages"] = new JsonArray("ar", "tr", "en"),
            ["showBridgeLanguage"] = true
        };
        await File.WriteAllTextAsync(CoursePath(), persisted.ToJsonString());

        var replacement = (JsonObject)persisted.DeepClone();
        replacement["title"] = new JsonObject { ["ar"] = "عنوان محدث" };
        replacement["status"] = "draft";
        replacement["visibility"] = "private";
        replacement["provenance"]!["reviewStatus"] = "needs_review";
        replacement["learningProfile"]!["targetLocales"] = new JsonArray("de");
        replacement["learningProfile"]!["visibleLanguages"] = new JsonArray("ar", "de", "en");

        var result = await _store.UpdateCourseAsync(
            "academy-one", "course-one", replacement, 1, CancellationToken.None);

        Assert.True(result.Success);
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        Assert.Equal("published", saved["status"]!.GetValue<string>());
        Assert.Equal("public", saved["visibility"]!.GetValue<string>());
        Assert.Equal("approved", saved["provenance"]!["reviewStatus"]!.GetValue<string>());
        Assert.Equal(persisted["provenance"]!["createdByUserId"]!.GetValue<string>(),
            saved["provenance"]!["createdByUserId"]!.GetValue<string>());
        Assert.Equal(persisted["provenance"]!["reviewedByUserId"]!.GetValue<string>(),
            saved["provenance"]!["reviewedByUserId"]!.GetValue<string>());
        Assert.Equal("عنوان محدث", saved["title"]!["ar"]!.GetValue<string>());

        var catalog = JsonNode.Parse(await File.ReadAllTextAsync(CatalogPath()))!.AsObject();
        Assert.Equal("published", catalog["courses"]![0]!["status"]!.GetValue<string>());
        Assert.Equal("public", catalog["courses"]![0]!["visibility"]!.GetValue<string>());
        Assert.Equal("approved", catalog["courses"]![0]!["reviewStatus"]!.GetValue<string>());
        Assert.Equal("language_learning", catalog["courses"]![0]!["contentDomain"]!.GetValue<string>());
        Assert.Equal("de", catalog["courses"]![0]!["learningProfile"]!["targetLocales"]![0]!.GetValue<string>());
    }

    [Fact]
    public async Task Update_course_rejects_oversized_replacement_without_mutating_persisted_document()
    {
        await SeedAcademyAndCourseAsync();
        var replacement = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        replacement["largeField"] = new string('x', 32 * 1024 * 1024);

        var result = await _store.UpdateCourseAsync(
            "academy-one", "course-one", replacement, 1, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("document_too_large", result.Error);
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        Assert.Equal(1, saved["contentVersion"]!.GetValue<int>());
        Assert.Null(saved["largeField"]);
    }

    [Fact]
    public async Task Oversized_course_and_level_documents_are_rejected_before_reading()
    {
        await SeedAcademyAndCourseAsync();
        var created = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("level-one"), 1, CancellationToken.None);
        Assert.True(created.Success);
        await using (var level = new FileStream(LevelPath("level-one"), FileMode.Open, FileAccess.Write, FileShare.None))
            level.SetLength(32L * 1024 * 1024 + 1);

        Assert.Null(await _store.ReadLevelForEditingAsync(
            "academy-one", "course-one", "level-one", CancellationToken.None));
        var levelWrite = await _store.AttachMediaAssetAsync(
            "academy-one", "course-one", "level-one", null, null,
            Guid.NewGuid(), "video", 1, CancellationToken.None);
        Assert.False(levelWrite.Success);
        Assert.Equal("level_not_found", levelWrite.Error);

        await using (var course = new FileStream(CoursePath(), FileMode.Open, FileAccess.Write, FileShare.None))
            course.SetLength(32L * 1024 * 1024 + 1);
        Assert.Null(await _store.ReadCourseForEditingAsync(
            "academy-one", "course-one", CancellationToken.None));
        var courseWrite = await _store.AttachCourseMediaAssetAsync(
            "academy-one", "course-one", Guid.NewGuid(), "video", 2, CancellationToken.None);
        Assert.False(courseWrite.Success);
        Assert.Equal("course_not_found", courseWrite.Error);
    }

    [Fact]
    public async Task Level_media_is_available_only_after_level_publication_is_approved()
    {
        await SeedAcademyAndCourseAsync();
        var created = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("level-one"), 1, CancellationToken.None);
        Assert.True(created.Success);

        Assert.False(await _store.IsLevelPublishedForLearnersAsync(
            "academy-one", "course-one", "level-one", CancellationToken.None));

        var level = JsonNode.Parse(await File.ReadAllTextAsync(LevelPath("level-one")))!.AsObject();
        level["units"] = new JsonArray(new JsonObject
        {
            ["id"] = "unit-one",
            ["title"] = new JsonObject { ["ar"] = "الوحدة الأولى" },
            ["order"] = 1000,
            ["lessons"] = new JsonArray(new JsonObject
            {
                ["id"] = "lesson-one",
                ["title"] = new JsonObject { ["ar"] = "الدرس الأول" },
                ["order"] = 1000,
                ["status"] = "draft",
                ["reviewStatus"] = "needs_review",
                ["contentVersion"] = 1,
                ["content"] = new JsonObject { ["blocks"] = new JsonArray() }
            })
        });
        level["status"] = "published";
        level["provenance"]!["reviewStatus"] = "approved";
        await File.WriteAllTextAsync(LevelPath("level-one"), level.ToJsonString());

        Assert.True(await _store.IsLevelPublishedForLearnersAsync(
            "academy-one", "course-one", "level-one", CancellationToken.None));
        Assert.False(await _store.IsLessonPublishedForLearnersAsync(
            "academy-one", "course-one", "level-one", "lesson-one", CancellationToken.None));

        level["units"]![0]!["lessons"]![0]!["status"] = "published";
        level["units"]![0]!["lessons"]![0]!["reviewStatus"] = "approved";
        await File.WriteAllTextAsync(LevelPath("level-one"), level.ToJsonString());
        Assert.True(await _store.IsLessonPublishedForLearnersAsync(
            "academy-one", "course-one", "level-one", "lesson-one", CancellationToken.None));

        level["units"]![0]!["lessons"]![0]!["status"] = "draft";
        level["units"]![0]!["lessons"]![0]!["reviewStatus"] = "rejected";
        await File.WriteAllTextAsync(LevelPath("level-one"), level.ToJsonString());
        Assert.False(await _store.IsLessonPublishedForLearnersAsync(
            "academy-one", "course-one", "level-one", "lesson-one", CancellationToken.None));

        level["status"] = "draft";
        level["provenance"]!["reviewStatus"] = "rejected";
        await File.WriteAllTextAsync(LevelPath("level-one"), level.ToJsonString());

        Assert.False(await _store.IsLevelPublishedForLearnersAsync(
            "academy-one", "course-one", "level-one", CancellationToken.None));
        Assert.True(await _store.IsLevelPublishedForLearnersAsync(
            "academy-one", "course-one", null, CancellationToken.None),
            "Course-level media without a level association keeps its course-only gate.");
    }

    [Fact]
    public async Task Create_level_updates_course_and_catalog_together()
    {
        await SeedAcademyAndCourseAsync();
        var result = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("level-one"), 1, CancellationToken.None);

        Assert.True(result.Success);
        var course = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        var catalog = JsonNode.Parse(await File.ReadAllTextAsync(CatalogPath()))!.AsObject();
        Assert.Equal(2, course["contentVersion"]!.GetValue<int>());
        Assert.Contains(course["levelRefs"]!.AsArray(),
            item => item?["id"]?.GetValue<string>() == "level-one");
        Assert.Equal(1, catalog["courses"]![0]!["levelCount"]!.GetValue<int>());
        Assert.True(File.Exists(LevelPath("level-one")));
    }

    [Theory]
    [InlineData(false, 0)]
    [InlineData(true, 1)]
    public async Task Attach_course_media_rejects_empty_asset_or_invalid_version(bool emptyAsset, int expectedVersion)
    {
        await SeedAcademyAndCourseAsync();

        var result = await _store.AttachCourseMediaAssetAsync(
            "academy-one", "course-one", emptyAsset ? Guid.Empty : Guid.NewGuid(),
            "video", expectedVersion, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("invalid_media_target", result.Error);
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        Assert.Equal(1, saved["contentVersion"]!.GetValue<int>());
        Assert.Null(saved["media"]);
    }

    [Theory]
    [InlineData("../outside", null, "video", false, 1)]
    [InlineData(null, "lesson/escape", "pdf", false, 1)]
    [InlineData("unit-one", "lesson-one", "video", false, 1)]
    [InlineData(null, null, "image", false, 1)]
    [InlineData(null, null, "pdf", true, 1)]
    public async Task Attach_media_rejects_invalid_target_identity_before_mutating_level(
        string? unitId, string? lessonId, string kind, bool emptyAsset, int expectedVersion)
    {
        await SeedAcademyAndCourseAsync();
        var created = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("level-one"), 1, CancellationToken.None);
        Assert.True(created.Success);

        var result = await _store.AttachMediaAssetAsync(
            "academy-one", "course-one", "level-one", unitId, lessonId,
            emptyAsset ? Guid.Empty : Guid.NewGuid(), kind, expectedVersion, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("invalid_media_target", result.Error);
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(LevelPath("level-one")))!.AsObject();
        Assert.Equal(1, saved["version"]!.GetValue<int>());
        Assert.Null(saved["media"]);
    }

    [Fact]
    public async Task Create_level_rolls_back_course_and_level_when_catalog_entry_is_missing()
    {
        await SeedAcademyAndCourseAsync();
        var catalog = JsonNode.Parse(await File.ReadAllTextAsync(CatalogPath()))!.AsObject();
        catalog["courses"]!.AsArray().Clear();
        await File.WriteAllTextAsync(CatalogPath(), catalog.ToJsonString());

        var result = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("orphan-level"), 1, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("catalog_course_missing", result.Error);
        var course = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        Assert.Equal(1, course["contentVersion"]!.GetValue<int>());
        Assert.Empty(course["levelRefs"]!.AsArray());
        Assert.False(File.Exists(LevelPath("orphan-level")));
    }

    [Fact]
    public async Task Create_level_rejects_stale_course_version_without_writing_files()
    {
        await SeedAcademyAndCourseAsync();

        var result = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("stale-level"), 9, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("version_conflict", result.Error);
        Assert.False(File.Exists(LevelPath("stale-level")));
        var course = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        Assert.Equal(1, course["contentVersion"]!.GetValue<int>());
    }

    [Fact]
    public async Task Update_course_updates_catalog_without_losing_level_count()
    {
        await SeedAcademyAndCourseAsync();
        var course = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        course["levelRefs"]!.AsArray().Add(new JsonObject
        {
            ["id"] = "existing-level",
            ["path"] = "levels/existing-level.json",
            ["title"] = new JsonObject { ["ar"] = "مستوى قائم" },
            ["order"] = 1000,
            ["version"] = 1
        });
        await File.WriteAllTextAsync(CoursePath(), course.ToJsonString());
        var catalog = JsonNode.Parse(await File.ReadAllTextAsync(CatalogPath()))!.AsObject();
        catalog["courses"]![0]!["levelCount"] = 1;
        await File.WriteAllTextAsync(CatalogPath(), catalog.ToJsonString());

        course["title"] = new JsonObject { ["ar"] = "عنوان محدث" };
        // A client must not be able to erase server-managed level references.
        course["levelRefs"] = new JsonArray();
        var result = await _store.UpdateCourseAsync(
            "academy-one", "course-one", course, 1, CancellationToken.None);

        Assert.True(result.Success);
        var savedCourse = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        var savedCatalog = JsonNode.Parse(await File.ReadAllTextAsync(CatalogPath()))!.AsObject();
        Assert.Equal(2, savedCourse["contentVersion"]!.GetValue<int>());
        Assert.Equal("عنوان محدث", savedCatalog["courses"]![0]!["title"]!["ar"]!.GetValue<string>());
        Assert.Equal(1, savedCatalog["courses"]![0]!["levelCount"]!.GetValue<int>());
    }

    [Fact]
    public async Task Update_course_rolls_back_when_catalog_entry_is_missing()
    {
        await SeedAcademyAndCourseAsync();
        var original = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        var catalog = JsonNode.Parse(await File.ReadAllTextAsync(CatalogPath()))!.AsObject();
        catalog["courses"]!.AsArray().Clear();
        await File.WriteAllTextAsync(CatalogPath(), catalog.ToJsonString());
        original["title"] = new JsonObject { ["ar"] = "يجب ألا يُحفظ" };

        var result = await _store.UpdateCourseAsync(
            "academy-one", "course-one", original, 1, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("catalog_course_missing", result.Error);
        var savedCourse = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        Assert.Equal(1, savedCourse["contentVersion"]!.GetValue<int>());
        Assert.Equal("دورة اختبار", savedCourse["title"]!["ar"]!.GetValue<string>());
    }


    [Fact]
    public async Task Review_level_approval_can_be_retried_after_publication_sync_failure()
    {
        await SeedAcademyAndCourseAsync();
        var created = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("level-one"), 1, CancellationToken.None);
        Assert.True(created.Success);

        var level = JsonNode.Parse(await File.ReadAllTextAsync(LevelPath("level-one")))!.AsObject();
        level["status"] = "review";
        level["provenance"] = new JsonObject
        {
            ["license"] = "unknown",
            ["reviewStatus"] = "needs_review",
            ["createdByUserId"] = Guid.NewGuid().ToString("D")
        };
        await File.WriteAllTextAsync(LevelPath("level-one"), level.ToJsonString());
        var reviewerId = Guid.NewGuid().ToString("D");

        var firstReview = await _store.ReviewLevelContentAsync(
            "academy-one", "course-one", "level-one", "level", "level-one",
            "approve", reviewerId, null, 1, CancellationToken.None);

        Assert.True(firstReview.Success);
        Assert.Equal("published", firstReview.Document!["status"]!.GetValue<string>());
        Assert.Equal("approved", firstReview.Document["provenance"]!["reviewStatus"]!.GetValue<string>());
        Assert.Equal(2, firstReview.Document["version"]!.GetValue<int>());

        // The API may need to retry the PostgreSQL publication projection after
        // the file review already committed. A retry with the client's prior
        // version must succeed without mutating the published level again.
        var retry = await _store.ReviewLevelContentAsync(
            "academy-one", "course-one", "level-one", "level", "level-one",
            "approve", reviewerId, null, 1, CancellationToken.None);

        Assert.True(retry.Success);
        Assert.Equal(2, retry.Document!["version"]!.GetValue<int>());
        var persisted = JsonNode.Parse(await File.ReadAllTextAsync(LevelPath("level-one")))!.AsObject();
        Assert.Equal("published", persisted["status"]!.GetValue<string>());
        Assert.Equal("approved", persisted["provenance"]!["reviewStatus"]!.GetValue<string>());
        Assert.Equal(2, persisted["version"]!.GetValue<int>());
    }

    [Fact]
    public async Task Update_level_rejects_replacement_with_wrong_document_type()
    {
        await SeedAcademyAndCourseAsync();
        var created = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("level-one"), 1, CancellationToken.None);
        Assert.True(created.Success);

        var replacement = (JsonObject)created.Document!.DeepClone();
        replacement["documentType"] = "course";
        replacement["title"] = new JsonObject { ["ar"] = "عنوان غير مسموح" };

        var result = await _store.UpdateLevelAsync(
            "academy-one", "course-one", "level-one", replacement, 1, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("document_identity_mismatch", result.Error);
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(LevelPath("level-one")))!.AsObject();
        Assert.Equal("level", saved["documentType"]!.GetValue<string>());
        Assert.Equal("المستوى الأول", saved["title"]!["ar"]!.GetValue<string>());
    }

    [Fact]
    public async Task Add_assessment_creates_private_draft_and_increments_level_version()
    {
        await SeedAcademyAndCourseAsync();
        var created = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("level-one"), 1, CancellationToken.None);
        Assert.True(created.Success);

        var result = await _store.AddAssessmentAsync(
            "academy-one", "course-one", "level-one",
            new JsonObject
            {
                ["id"] = "assessment-one",
                ["title"] = new JsonObject { ["ar"] = "اختبار الوحدة", ["en"] = "Unit assessment" },
                ["questions"] = new JsonArray()
            },
            1,
            CancellationToken.None);

        Assert.True(result.Success);
        Assert.Equal("assessment-one", result.Document!["assessments"]![0]!["id"]!.GetValue<string>());
        Assert.Equal("draft", result.Document["assessments"]![0]!["status"]!.GetValue<string>());
        Assert.Equal("needs_review", result.Document["assessments"]![0]!["reviewStatus"]!.GetValue<string>());
        Assert.Equal(2, result.Document["version"]!.GetValue<int>());
    }

    [Fact]
    public async Task Add_assessment_rejects_duplicate_ids_and_invalid_question_ids()
    {
        await SeedAcademyAndCourseAsync();
        var created = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("level-one"), 1, CancellationToken.None);
        Assert.True(created.Success);

        var first = new JsonObject
        {
            ["id"] = "assessment-one",
            ["questions"] = new JsonArray()
        };
        var createdAssessment = await _store.AddAssessmentAsync(
            "academy-one", "course-one", "level-one", first, 1, CancellationToken.None);
        Assert.True(createdAssessment.Success);

        var duplicate = await _store.AddAssessmentAsync(
            "academy-one", "course-one", "level-one",
            (JsonObject)first.DeepClone(), 2, CancellationToken.None);
        Assert.False(duplicate.Success);
        Assert.Equal("assessment_already_exists", duplicate.Error);

        var invalidQuestion = await _store.AddAssessmentAsync(
            "academy-one", "course-one", "level-one",
            new JsonObject
            {
                ["id"] = "assessment-two",
                ["questions"] = new JsonArray
                {
                    new JsonObject { ["id"] = "../bad-question" }
                }
            },
            2,
            CancellationToken.None);
        Assert.False(invalidQuestion.Success);
        Assert.Equal("invalid_assessment_question_id", invalidQuestion.Error);
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(LevelPath("level-one")))!.AsObject();
        Assert.Single(saved["assessments"]!.AsArray());
        Assert.Equal(2, saved["version"]!.GetValue<int>());

        var tooManyQuestions = new JsonArray();
        for (var index = 0; index < 5001; index++)
            tooManyQuestions.Add(new JsonObject { ["id"] = $"question-{index}" });
        var excessive = await _store.AddAssessmentAsync(
            "academy-one", "course-one", "level-one",
            new JsonObject { ["id"] = "assessment-three", ["questions"] = tooManyQuestions },
            2,
            CancellationToken.None);
        Assert.False(excessive.Success);
        Assert.Equal("too_many_assessment_questions", excessive.Error);
        var unchanged = JsonNode.Parse(await File.ReadAllTextAsync(LevelPath("level-one")))!.AsObject();
        Assert.Single(unchanged["assessments"]!.AsArray());
        Assert.Equal(2, unchanged["version"]!.GetValue<int>());
    }

    [Theory]
    [InlineData("../outside")]
    [InlineData("question/id")]
    [InlineData("")]
    public async Task Update_assessment_rejects_invalid_question_identity_without_mutating_level(string questionId)
    {
        await SeedAcademyAndCourseAsync();
        var created = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("level-one"), 1, CancellationToken.None);
        Assert.True(created.Success);

        var levelPath = LevelPath("level-one");
        var level = JsonNode.Parse(await File.ReadAllTextAsync(levelPath))!.AsObject();
        level["assessments"]!.AsArray().Add(new JsonObject
        {
            ["id"] = "assessment-one",
            ["questions"] = new JsonArray
            {
                new JsonObject { ["id"] = "question-one", ["type"] = "multiple_choice" }
            }
        });
        await File.WriteAllTextAsync(levelPath, level.ToJsonString());

        var replacement = (JsonObject)level["assessments"]![0]!.DeepClone();
        replacement["questions"] = new JsonArray
        {
            new JsonObject { ["id"] = questionId, ["type"] = "multiple_choice" }
        };
        var result = await _store.UpdateAssessmentAsync(
            "academy-one", "course-one", "level-one", "assessment-one",
            replacement, 1, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("invalid_assessment_question_id", result.Error);
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(levelPath))!.AsObject();
        Assert.Equal(1, saved["version"]!.GetValue<int>());
        Assert.Equal("question-one",
            saved["assessments"]![0]!["questions"]![0]!["id"]!.GetValue<string>());
    }

    [Fact]
    public async Task Update_assessment_rejects_excessive_question_count()
    {
        await SeedAcademyAndCourseAsync();
        var created = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("level-one"), 1, CancellationToken.None);
        Assert.True(created.Success);

        var levelPath = LevelPath("level-one");
        var level = JsonNode.Parse(await File.ReadAllTextAsync(levelPath))!.AsObject();
        level["assessments"]!.AsArray().Add(new JsonObject
        {
            ["id"] = "assessment-one",
            ["questions"] = new JsonArray
            {
                new JsonObject { ["id"] = "question-one", ["type"] = "multiple_choice" }
            }
        });
        await File.WriteAllTextAsync(levelPath, level.ToJsonString());

        var questions = new JsonArray();
        for (var index = 0; index < 5001; index++)
            questions.Add(new JsonObject { ["id"] = $"question-{index}", ["type"] = "multiple_choice" });
        var replacement = (JsonObject)level["assessments"]![0]!.DeepClone();
        replacement["questions"] = questions;

        var result = await _store.UpdateAssessmentAsync(
            "academy-one", "course-one", "level-one", "assessment-one",
            replacement, 1, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("too_many_assessment_questions", result.Error);
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(levelPath))!.AsObject();
        Assert.Equal(1, saved["version"]!.GetValue<int>());
        Assert.Single(saved["assessments"]![0]!["questions"]!.AsArray());
    }

    [Fact]
    public async Task Content_update_methods_reject_non_string_identity_fields_without_throwing()
    {
        await SeedAcademyAndCourseAsync();
        var created = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("level-one"), 1, CancellationToken.None);
        Assert.True(created.Success);

        var courseResult = await _store.UpdateCourseAsync(
            "academy-one", "course-one",
            new JsonObject { ["documentType"] = 7, ["id"] = "course-one" },
            1, CancellationToken.None);
        var levelResult = await _store.UpdateLevelAsync(
            "academy-one", "course-one", "level-one",
            new JsonObject { ["documentType"] = 7, ["id"] = "level-one", ["courseId"] = "course-one" },
            1, CancellationToken.None);
        var lessonResult = await _store.UpdateLessonAsync(
            "academy-one", "course-one", "level-one", "lesson-one",
            new JsonObject { ["id"] = 7 }, 1, CancellationToken.None);
        var assessmentResult = await _store.UpdateAssessmentAsync(
            "academy-one", "course-one", "level-one", "assessment-one",
            new JsonObject { ["id"] = 7, ["questions"] = new JsonArray() },
            1, CancellationToken.None);

        Assert.Equal("document_identity_mismatch", courseResult.Error);
        Assert.Equal("document_identity_mismatch", levelResult.Error);
        Assert.Equal("lesson_id_mismatch", lessonResult.Error);
        Assert.Equal("assessment_id_mismatch", assessmentResult.Error);
        var savedCourse = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        Assert.Equal(2, savedCourse["contentVersion"]!.GetValue<int>());
        var savedLevel = JsonNode.Parse(await File.ReadAllTextAsync(LevelPath("level-one")))!.AsObject();
        Assert.Equal(1, savedLevel["version"]!.GetValue<int>());
    }

    [Fact]
    public async Task Content_update_methods_reject_null_documents_without_throwing()
    {
        await SeedAcademyAndCourseAsync();
        var created = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("level-one"), 1, CancellationToken.None);
        Assert.True(created.Success);

        var courseResult = await _store.UpdateCourseAsync(
            "academy-one", "course-one", null!, 1, CancellationToken.None);
        var levelResult = await _store.UpdateLevelAsync(
            "academy-one", "course-one", "level-one", null!, 1, CancellationToken.None);
        var lessonResult = await _store.UpdateLessonAsync(
            "academy-one", "course-one", "level-one", "lesson-one", null!, 1, CancellationToken.None);
        var assessmentResult = await _store.UpdateAssessmentAsync(
            "academy-one", "course-one", "level-one", "assessment-one", null!, 1, CancellationToken.None);

        Assert.Equal("invalid_document", courseResult.Error);
        Assert.Equal("invalid_document", levelResult.Error);
        Assert.Equal("invalid_document", lessonResult.Error);
        Assert.Equal("invalid_document", assessmentResult.Error);
        var savedCourse = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        Assert.Equal(2, savedCourse["contentVersion"]!.GetValue<int>());
        var savedLevel = JsonNode.Parse(await File.ReadAllTextAsync(LevelPath("level-one")))!.AsObject();
        Assert.Equal(1, savedLevel["version"]!.GetValue<int>());
    }

    [Fact]
    public async Task Add_lesson_rejects_null_lesson_document_without_mutating_level()
    {
        await SeedAcademyAndCourseAsync();
        var created = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("level-one"), 1, CancellationToken.None);
        Assert.True(created.Success);

        var levelPath = LevelPath("level-one");
        var level = JsonNode.Parse(await File.ReadAllTextAsync(levelPath))!.AsObject();
        level["units"] = new JsonArray
        {
            new JsonObject
            {
                ["id"] = "unit-one",
                ["lessons"] = new JsonArray()
            }
        };
        await File.WriteAllTextAsync(levelPath, level.ToJsonString());

        var result = await _store.AddLessonAsync(
            "academy-one", "course-one", "level-one",
            new AddLessonRequest("unit-one", "end", null, null!, 1),
            CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("invalid_lesson_request", result.Error);
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(levelPath))!.AsObject();
        Assert.Equal(1, saved["version"]!.GetValue<int>());
        Assert.Empty(saved["units"]![0]!["lessons"]!.AsArray());
    }

    [Fact]
    public async Task Add_lesson_rejects_non_string_lesson_identity_without_throwing()
    {
        await SeedAcademyAndCourseAsync();
        var created = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("level-one"), 1, CancellationToken.None);
        Assert.True(created.Success);

        var levelPath = LevelPath("level-one");
        var level = JsonNode.Parse(await File.ReadAllTextAsync(levelPath))!.AsObject();
        level["units"] = new JsonArray
        {
            new JsonObject
            {
                ["id"] = "unit-one",
                ["lessons"] = new JsonArray()
            }
        };
        await File.WriteAllTextAsync(levelPath, level.ToJsonString());

        var result = await _store.AddLessonAsync(
            "academy-one", "course-one", "level-one",
            new AddLessonRequest(
                "unit-one", "end", null,
                new JsonObject { ["id"] = 123, ["title"] = new JsonObject { ["ar"] = "درس" } },
                1),
            CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("invalid_identifier", result.Error);
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(levelPath))!.AsObject();
        Assert.Equal(1, saved["version"]!.GetValue<int>());
        Assert.Empty(saved["units"]![0]!["lessons"]!.AsArray());
    }

    [Fact]
    public async Task Content_writes_reject_malformed_persisted_version_values_without_throwing()
    {
        await SeedAcademyAndCourseAsync();

        var course = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        course["contentVersion"] = "not-a-number";
        await File.WriteAllTextAsync(CoursePath(), course.ToJsonString());

        var courseUpdate = await _store.UpdateCourseAsync(
            "academy-one", "course-one", course, 1, CancellationToken.None);
        var levelCreate = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("blocked-level"), 1, CancellationToken.None);

        Assert.Equal("version_conflict", courseUpdate.Error);
        Assert.Equal("version_conflict", levelCreate.Error);
        Assert.False(File.Exists(LevelPath("blocked-level")));

        course["contentVersion"] = 1;
        await File.WriteAllTextAsync(CoursePath(), course.ToJsonString());
        var created = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("level-one"), 1, CancellationToken.None);
        Assert.True(created.Success);

        var levelPath = LevelPath("level-one");
        var level = JsonNode.Parse(await File.ReadAllTextAsync(levelPath))!.AsObject();
        level["version"] = "not-a-number";
        await File.WriteAllTextAsync(levelPath, level.ToJsonString());
        var levelUpdate = await _store.UpdateLevelAsync(
            "academy-one", "course-one", "level-one", level, 1, CancellationToken.None);

        Assert.Equal("version_conflict", levelUpdate.Error);
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(levelPath))!.AsObject();
        Assert.Equal("not-a-number", saved["version"]!.GetValue<string>());
    }

    [Fact]
    public async Task Content_writes_reject_exhausted_version_counters_without_mutating_documents()
    {
        await SeedAcademyAndCourseAsync();

        var course = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        course["contentVersion"] = int.MaxValue;
        await File.WriteAllTextAsync(CoursePath(), course.ToJsonString());

        var courseUpdate = await _store.UpdateCourseAsync(
            "academy-one", "course-one", course, int.MaxValue, CancellationToken.None);
        var levelCreate = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("blocked-level"), int.MaxValue, CancellationToken.None);

        Assert.Equal("version_exhausted", courseUpdate.Error);
        Assert.Equal("version_exhausted", levelCreate.Error);
        Assert.False(File.Exists(LevelPath("blocked-level")));

        course["contentVersion"] = 1;
        await File.WriteAllTextAsync(CoursePath(), course.ToJsonString());
        var created = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("level-one"), 1, CancellationToken.None);
        Assert.True(created.Success);

        var levelPath = LevelPath("level-one");
        var level = JsonNode.Parse(await File.ReadAllTextAsync(levelPath))!.AsObject();
        level["version"] = int.MaxValue;
        await File.WriteAllTextAsync(levelPath, level.ToJsonString());

        var levelUpdate = await _store.UpdateLevelAsync(
            "academy-one", "course-one", "level-one", level, int.MaxValue, CancellationToken.None);

        Assert.Equal("version_exhausted", levelUpdate.Error);
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(levelPath))!.AsObject();
        Assert.Equal(int.MaxValue, saved["version"]!.GetValue<int>());
    }

    [Fact]
    public async Task Create_level_rejects_duplicate_existing_orders_without_writing_files()
    {
        await SeedAcademyAndCourseAsync();
        var course = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        course["levelRefs"]!.AsArray().Add(new JsonObject
        {
            ["id"] = "existing-one",
            ["order"] = 1000
        });
        course["levelRefs"]!.AsArray().Add(new JsonObject
        {
            ["id"] = "existing-two",
            ["order"] = 1000
        });
        await File.WriteAllTextAsync(CoursePath(), course.ToJsonString());

        var result = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("new-level"), 1, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("invalid_level_order", result.Error);
        Assert.False(File.Exists(LevelPath("new-level")));
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        Assert.Equal(1, saved["contentVersion"]!.GetValue<int>());
        Assert.Equal(2, saved["levelRefs"]!.AsArray().Count);
    }

    [Fact]
    public async Task Create_level_rejects_duplicate_persisted_level_ids_without_writing_files()
    {
        await SeedAcademyAndCourseAsync();
        var course = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        course["levelRefs"]!.AsArray().Add(new JsonObject
        {
            ["id"] = "existing-level",
            ["order"] = 1000
        });
        course["levelRefs"]!.AsArray().Add(new JsonObject
        {
            ["id"] = "existing-level",
            ["order"] = 2000
        });
        await File.WriteAllTextAsync(CoursePath(), course.ToJsonString());

        var result = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("new-level"), 1, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("invalid_level_reference", result.Error);
        Assert.False(File.Exists(LevelPath("new-level")));
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        Assert.Equal(1, saved["contentVersion"]!.GetValue<int>());
        Assert.Equal(2, saved["levelRefs"]!.AsArray().Count);
    }

    [Fact]
    public async Task Create_level_rejects_malformed_existing_order_without_writing_files()
    {
        await SeedAcademyAndCourseAsync();
        var course = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        course["levelRefs"]!.AsArray().Add(new JsonObject
        {
            ["id"] = "existing-level",
            ["order"] = "not-a-number"
        });
        await File.WriteAllTextAsync(CoursePath(), course.ToJsonString());

        var result = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("new-level"), 1, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("invalid_level_order", result.Error);
        Assert.False(File.Exists(LevelPath("new-level")));
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        Assert.Equal(1, saved["contentVersion"]!.GetValue<int>());
    }

    [Fact]
    public async Task Create_level_rejects_order_counter_overflow_without_writing_files()
    {
        await SeedAcademyAndCourseAsync();
        var course = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        course["levelRefs"]!.AsArray().Add(new JsonObject
        {
            ["id"] = "existing-level",
            ["order"] = int.MaxValue - 500
        });
        await File.WriteAllTextAsync(CoursePath(), course.ToJsonString());

        var result = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("new-level"), 1, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("level_order_exhausted", result.Error);
        Assert.False(File.Exists(LevelPath("new-level")));
        var saved = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        Assert.Equal(1, saved["contentVersion"]!.GetValue<int>());
    }

    [Fact]
    public async Task Create_level_rolls_back_when_catalog_level_count_is_exhausted()
    {
        await SeedAcademyAndCourseAsync();
        var catalog = JsonNode.Parse(await File.ReadAllTextAsync(CatalogPath()))!.AsObject();
        catalog["courses"]![0]!["levelCount"] = int.MaxValue;
        await File.WriteAllTextAsync(CatalogPath(), catalog.ToJsonString());

        var result = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("new-level"), 1, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("catalog_level_count_exhausted", result.Error);
        Assert.False(File.Exists(LevelPath("new-level")));
        var savedCourse = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        Assert.Equal(1, savedCourse["contentVersion"]!.GetValue<int>());
        Assert.Empty(savedCourse["levelRefs"]!.AsArray());
        var savedCatalog = JsonNode.Parse(await File.ReadAllTextAsync(CatalogPath()))!.AsObject();
        Assert.Equal(int.MaxValue, savedCatalog["courses"]![0]!["levelCount"]!.GetValue<int>());
    }

    [Fact]
    public async Task Create_level_rolls_back_when_catalog_level_count_is_malformed()
    {
        await SeedAcademyAndCourseAsync();
        var catalog = JsonNode.Parse(await File.ReadAllTextAsync(CatalogPath()))!.AsObject();
        catalog["courses"]![0]!["levelCount"] = "invalid-count";
        await File.WriteAllTextAsync(CatalogPath(), catalog.ToJsonString());

        var result = await _store.CreateLevelAsync(
            "academy-one", "course-one", NewLevel("new-level"), 1, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("invalid_catalog_level_count", result.Error);
        Assert.False(File.Exists(LevelPath("new-level")));
        var savedCourse = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        Assert.Equal(1, savedCourse["contentVersion"]!.GetValue<int>());
        Assert.Empty(savedCourse["levelRefs"]!.AsArray());
        var savedCatalog = JsonNode.Parse(await File.ReadAllTextAsync(CatalogPath()))!.AsObject();
        Assert.Equal("invalid-count", savedCatalog["courses"]![0]!["levelCount"]!.GetValue<string>());
    }

    private async Task SeedAcademyAndCourseAsync()
    {
        var catalog = new JsonObject
        {
            ["academies"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "academy-one",
                    ["title"] = new JsonObject { ["ar"] = "أكاديمية الاختبار" },
                    ["stage"] = "university",
                    ["registrationMode"] = "approval"
                }
            },
            ["courses"] = new JsonArray()
        };
        await File.WriteAllTextAsync(CatalogPath(), catalog.ToJsonString());

        var result = await _store.CreateCourseAsync(
            "academy-one",
            new JsonObject
            {
                ["documentType"] = "course",
                ["id"] = "course-one",
                ["title"] = new JsonObject { ["ar"] = "دورة اختبار" },
                ["description"] = new JsonObject { ["ar"] = "وصف" },
                ["academic"] = new JsonObject { ["stage"] = "university" }
            },
            CancellationToken.None);
        Assert.True(result.Success);
    }

    private static JsonObject NewLevel(string id) => new()
    {
        ["documentType"] = "level",
        ["id"] = id,
        ["courseId"] = "course-one",
        ["title"] = new JsonObject { ["ar"] = "المستوى الأول" }
    };

    private string CatalogPath() => Path.Combine(_root, "catalog", "courses-index.json");
    private string CoursePath() => Path.Combine(_root, "academies", "academy-one", "courses", "course-one", "course.json");
    private string LevelPath(string id) => Path.Combine(_root, "academies", "academy-one", "courses", "course-one", "levels", id + ".json");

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
