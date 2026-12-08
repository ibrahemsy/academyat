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
    private readonly TestEnvironment _environment;
    private readonly IConfiguration _configuration;

    public ContentAuthoringStoreTests()
    {
        _root = Path.Combine(Path.GetTempPath(), "academiyat-authoring-tests", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(_root);
        _environment = new TestEnvironment(_root);
        _configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?> { ["Content:Root"] = _root })
            .Build();
        WriteFixture();
    }

    [Fact]
    public async Task Add_assessment_creates_a_draft_and_increments_level_version()
    {
        var store = new ContentAuthoringStore(_environment, _configuration);
        var assessment = new JsonObject
        {
            ["id"] = "quiz-2",
            ["questions"] = new JsonArray
            {
                new JsonObject { ["id"] = "question-1" }
            }
        };

        var result = await store.AddAssessmentAsync(
            "programming", "sample-course", "level-1",
            assessment, 1, CancellationToken.None);

        Assert.True(result.Success, result.Error);
        var level = JsonNode.Parse(await File.ReadAllTextAsync(LevelPath()))!.AsObject();
        Assert.Equal(2, level["version"]!.GetValue<int>());
        var created = level["assessments"]![1]!.AsObject();
        Assert.Equal("draft", created["status"]!.GetValue<string>());
        Assert.Equal("needs_review", created["reviewStatus"]!.GetValue<string>());
        Assert.Equal(1, created["version"]!.GetValue<int>());
    }

    [Fact]
    public async Task Add_assessment_rejects_an_existing_assessment_id()
    {
        var store = new ContentAuthoringStore(_environment, _configuration);
        var assessment = new JsonObject
        {
            ["id"] = "quiz-1",
            ["questions"] = new JsonArray
            {
                new JsonObject { ["id"] = "question-2" }
            }
        };

        var result = await store.AddAssessmentAsync(
            "programming", "sample-course", "level-1",
            assessment, 1, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("assessment_already_exists", result.Error);
        var level = JsonNode.Parse(await File.ReadAllTextAsync(LevelPath()))!.AsObject();
        Assert.Single(level["assessments"]!.AsArray());
        Assert.Equal(1, level["version"]!.GetValue<int>());
    }

    [Fact]
    public async Task Update_assessment_rejects_invalid_maximum_attempts()
    {
        var store = new ContentAuthoringStore(_environment, _configuration);
        var replacement = new JsonObject
        {
            ["id"] = "quiz-1",
            ["maxAttempts"] = 0,
            ["questions"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "question-2",
                    ["type"] = "single_choice",
                    ["options"] = new JsonArray
                    {
                        new JsonObject { ["id"] = "option-a" },
                        new JsonObject { ["id"] = "option-b" }
                    },
                    ["correctOptionId"] = "option-a"
                }
            }
        };

        var result = await store.UpdateAssessmentAsync(
            "programming", "sample-course", "level-1", "quiz-1",
            replacement, 1, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("invalid_max_attempts", result.Error);
    }

    [Fact]
    public async Task Update_assessment_mutates_the_requested_level_and_increments_versions()
    {
        var store = new ContentAuthoringStore(_environment, _configuration);
        var replacement = new JsonObject
        {
            ["id"] = "quiz-1",
            ["title"] = new JsonObject { ["ar"] = "اختبار محدث", ["en"] = "Updated quiz" },
            ["questions"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "question-2",
                    ["type"] = "single_choice",
                    ["options"] = new JsonArray
                    {
                        new JsonObject { ["id"] = "option-a" },
                        new JsonObject { ["id"] = "option-b" }
                    },
                    ["correctOptionId"] = "option-a"
                }
            }
        };

        var result = await store.UpdateAssessmentAsync(
            "programming", "sample-course", "level-1", "quiz-1",
            replacement, 1, CancellationToken.None);

        Assert.True(result.Success, result.Error);
        Assert.Equal(2, result.Document?["version"]?.GetValue<int>());
        var level = JsonNode.Parse(await File.ReadAllTextAsync(LevelPath()))!.AsObject();
        Assert.Equal(2, level["version"]!.GetValue<int>());
        Assert.Equal("question-2",
            level["assessments"]![0]!["questions"]![0]!["id"]!.GetValue<string>());
    }

    [Fact]
    public async Task Update_assessment_rejects_an_empty_question_bank()
    {
        var store = new ContentAuthoringStore(_environment, _configuration);
        var replacement = new JsonObject
        {
            ["id"] = "quiz-1",
            ["questions"] = new JsonArray()
        };

        var result = await store.UpdateAssessmentAsync(
            "programming", "sample-course", "level-1", "quiz-1",
            replacement, 1, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("questions_required", result.Error);
        var level = JsonNode.Parse(await File.ReadAllTextAsync(LevelPath()))!.AsObject();
        Assert.Equal(1, level["version"]!.GetValue<int>());
        Assert.Equal("question-1",
            level["assessments"]![0]!["questions"]![0]!["id"]!.GetValue<string>());
    }

    [Fact]
    public async Task Update_assessment_rejects_duplicate_question_ids()
    {
        var store = new ContentAuthoringStore(_environment, _configuration);
        var replacement = new JsonObject
        {
            ["id"] = "quiz-1",
            ["questions"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "question-2",
                    ["type"] = "single_choice",
                    ["options"] = new JsonArray
                    {
                        new JsonObject { ["id"] = "option-a" },
                        new JsonObject { ["id"] = "option-b" }
                    },
                    ["correctOptionId"] = "option-a"
                },
                new JsonObject
                {
                    ["id"] = "question-2",
                    ["type"] = "single_choice",
                    ["options"] = new JsonArray
                    {
                        new JsonObject { ["id"] = "option-a" },
                        new JsonObject { ["id"] = "option-b" }
                    },
                    ["correctOptionId"] = "option-a"
                }
            }
        };

        var result = await store.UpdateAssessmentAsync(
            "programming", "sample-course", "level-1", "quiz-1",
            replacement, 1, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("question_ids_must_be_unique", result.Error);
        var level = JsonNode.Parse(await File.ReadAllTextAsync(LevelPath()))!.AsObject();
        Assert.Equal(1, level["version"]!.GetValue<int>());
    }

    [Fact]
    public async Task Update_assessment_rejects_a_missing_answer_key()
    {
        var store = new ContentAuthoringStore(_environment, _configuration);
        var replacement = new JsonObject
        {
            ["id"] = "quiz-1",
            ["questions"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "question-2",
                    ["type"] = "single_choice",
                    ["options"] = new JsonArray
                    {
                        new JsonObject { ["id"] = "option-a" },
                        new JsonObject { ["id"] = "option-b" }
                    }
                }
            }
        };

        var result = await store.UpdateAssessmentAsync(
            "programming", "sample-course", "level-1", "quiz-1",
            replacement, 1, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("invalid_assessment_answer_key", result.Error);
        var level = JsonNode.Parse(await File.ReadAllTextAsync(LevelPath()))!.AsObject();
        Assert.Equal(1, level["version"]!.GetValue<int>());
    }

    [Fact]
    public async Task Editing_assessment_resets_its_review_state()
    {
        var level = JsonNode.Parse(await File.ReadAllTextAsync(LevelPath()))!.AsObject();
        level["assessments"]![0]!["status"] = "published";
        level["assessments"]![0]!["reviewStatus"] = "approved";
        File.WriteAllText(LevelPath(), level.ToJsonString());

        var store = new ContentAuthoringStore(_environment, _configuration);
        var replacement = new JsonObject
        {
            ["id"] = "quiz-1",
            ["status"] = "published",
            ["reviewStatus"] = "approved",
            ["questions"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "question-2",
                    ["type"] = "single_choice",
                    ["options"] = new JsonArray
                    {
                        new JsonObject { ["id"] = "option-a" },
                        new JsonObject { ["id"] = "option-b" }
                    },
                    ["correctOptionId"] = "option-a"
                }
            }
        };

        var result = await store.UpdateAssessmentAsync(
            "programming", "sample-course", "level-1", "quiz-1",
            replacement, 1, CancellationToken.None);

        Assert.True(result.Success, result.Error);
        var updated = JsonNode.Parse(await File.ReadAllTextAsync(LevelPath()))!.AsObject();
        Assert.Equal("draft", updated["assessments"]![0]!["status"]!.GetValue<string>());
        Assert.Equal("needs_review", updated["assessments"]![0]!["reviewStatus"]!.GetValue<string>());
    }

    [Fact]
    public async Task Level_mutation_does_not_write_when_course_reference_is_missing()
    {
        var store = new ContentAuthoringStore(_environment, _configuration);
        File.Delete(CoursePath());
        var replacement = new JsonObject
        {
            ["id"] = "quiz-1",
            ["questions"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "question-2",
                    ["type"] = "single_choice",
                    ["options"] = new JsonArray
                    {
                        new JsonObject { ["id"] = "option-a" },
                        new JsonObject { ["id"] = "option-b" }
                    },
                    ["correctOptionId"] = "option-a"
                }
            }
        };

        var result = await store.UpdateAssessmentAsync(
            "programming", "sample-course", "level-1", "quiz-1",
            replacement, 1, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("course_not_found", result.Error);
        var level = JsonNode.Parse(await File.ReadAllTextAsync(LevelPath()))!.AsObject();
        Assert.Equal(1, level["version"]!.GetValue<int>());
        Assert.Equal("question-1",
            level["assessments"]![0]!["questions"]![0]!["id"]!.GetValue<string>());
    }

    [Fact]
    public async Task Editing_a_published_level_returns_course_to_private_review()
    {
        var level = JsonNode.Parse(await File.ReadAllTextAsync(LevelPath()))!.AsObject();
        level["status"] = "published";
        level["provenance"]!["reviewStatus"] = "approved";
        File.WriteAllText(LevelPath(), level.ToJsonString());

        var course = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        course["status"] = "published";
        course["visibility"] = "public";
        course["provenance"]!["reviewStatus"] = "approved";
        course["levelRefs"]![0]!["status"] = "published";
        course["levelRefs"]![0]!["reviewStatus"] = "approved";
        File.WriteAllText(CoursePath(), course.ToJsonString());

        var cataloguePath = Path.Combine(_root, "catalog", "courses-index.json");
        var catalogue = JsonNode.Parse(await File.ReadAllTextAsync(cataloguePath))!.AsObject();
        catalogue["courses"]![0]!["status"] = "published";
        catalogue["courses"]![0]!["visibility"] = "public";
        catalogue["courses"]![0]!["reviewStatus"] = "approved";
        File.WriteAllText(cataloguePath, catalogue.ToJsonString());

        var store = new ContentAuthoringStore(_environment, _configuration);
        var replacement = new JsonObject
        {
            ["id"] = "quiz-1",
            ["questions"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "question-2",
                    ["type"] = "single_choice",
                    ["options"] = new JsonArray
                    {
                        new JsonObject { ["id"] = "option-a" },
                        new JsonObject { ["id"] = "option-b" }
                    },
                    ["correctOptionId"] = "option-a"
                }
            }
        };

        var result = await store.UpdateAssessmentAsync(
            "programming", "sample-course", "level-1", "quiz-1",
            replacement, 1, CancellationToken.None);

        Assert.True(result.Success, result.Error);
        var updatedLevel = JsonNode.Parse(await File.ReadAllTextAsync(LevelPath()))!.AsObject();
        var updatedCourse = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        var updatedCatalogue = JsonNode.Parse(await File.ReadAllTextAsync(cataloguePath))!.AsObject();

        Assert.Equal("draft", updatedLevel["status"]!.GetValue<string>());
        Assert.Equal("needs_review", updatedLevel["provenance"]!["reviewStatus"]!.GetValue<string>());
        Assert.Equal("draft", updatedCourse["status"]!.GetValue<string>());
        Assert.Equal("private", updatedCourse["visibility"]!.GetValue<string>());
        Assert.Equal("needs_review", updatedCourse["provenance"]!["reviewStatus"]!.GetValue<string>());
        Assert.Equal("draft", updatedCourse["levelRefs"]![0]!["status"]!.GetValue<string>());
        Assert.Equal("draft", updatedCatalogue["courses"]![0]!["status"]!.GetValue<string>());
        Assert.Equal("private", updatedCatalogue["courses"]![0]!["visibility"]!.GetValue<string>());
        Assert.Equal("needs_review", updatedCatalogue["courses"]![0]!["reviewStatus"]!.GetValue<string>());
    }

    [Fact]
    public async Task Level_approval_rejects_assessments_without_a_valid_answer_key()
    {
        var level = JsonNode.Parse(await File.ReadAllTextAsync(LevelPath()))!.AsObject();
        level["assessments"]![0]!["questions"]![0]!.AsObject().Remove("correctOptionId");
        File.WriteAllText(LevelPath(), level.ToJsonString());

        var store = new ContentAuthoringStore(_environment, _configuration);
        var result = await store.ApproveLevelAsync(
            "programming", "sample-course", "level-1", CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("invalid_assessment_answer_key", result.Error);
        var unchanged = JsonNode.Parse(await File.ReadAllTextAsync(LevelPath()))!.AsObject();
        Assert.Equal("draft", unchanged["status"]!.GetValue<string>());
        Assert.Equal("draft", unchanged["assessments"]![0]!["status"]?.GetValue<string>() ?? "draft");
    }

    [Fact]
    public async Task Course_publication_is_rejected_until_every_level_is_approved()
    {
        var store = new ContentAuthoringStore(_environment, _configuration);

        var result = await store.PublishCourseAsync(
            "programming", "sample-course", CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("course_contains_unapproved_levels", result.Error);
    }

    [Fact]
    public async Task Approved_level_can_be_published_and_catalogue_is_synchronized()
    {
        var store = new ContentAuthoringStore(_environment, _configuration);

        var approval = await store.ApproveLevelAsync(
            "programming", "sample-course", "level-1", CancellationToken.None);
        Assert.True(approval.Success, approval.Error);

        var publication = await store.PublishCourseAsync(
            "programming", "sample-course", CancellationToken.None);

        Assert.True(publication.Success, publication.Error);
        var course = JsonNode.Parse(await File.ReadAllTextAsync(CoursePath()))!.AsObject();
        var catalogue = JsonNode.Parse(await File.ReadAllTextAsync(
            Path.Combine(_root, "catalog", "courses-index.json")))!.AsObject();
        Assert.Equal("published", course["status"]!.GetValue<string>());
        Assert.Equal("published", JsonNode.Parse(await File.ReadAllTextAsync(LevelPath()))!["assessments"]![0]!["status"]!.GetValue<string>());
        Assert.Equal("public", course["visibility"]!.GetValue<string>());
        Assert.Equal("published", catalogue["courses"]![0]!["status"]!.GetValue<string>());
        Assert.Equal("approved", catalogue["courses"]![0]!["reviewStatus"]!.GetValue<string>());
    }

    private void WriteFixture()
    {
        var levelDirectory = Path.GetDirectoryName(LevelPath())!;
        Directory.CreateDirectory(levelDirectory);
        Directory.CreateDirectory(Path.Combine(_root, "catalog"));

        var level = new JsonObject
        {
            ["schemaVersion"] = "1.0.0",
            ["documentType"] = "level",
            ["id"] = "level-1",
            ["courseId"] = "sample-course",
            ["status"] = "draft",
            ["version"] = 1,
            ["title"] = new JsonObject { ["ar"] = "المستوى الأول", ["en"] = "Level one" },
            ["units"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "unit-1",
                    ["lessons"] = new JsonArray
                    {
                        new JsonObject
                        {
                            ["id"] = "lesson-1",
                            ["title"] = new JsonObject { ["ar"] = "الدرس الأول", ["en"] = "Lesson one" },
                            ["status"] = "draft",
                            ["reviewStatus"] = "needs_review"
                        }
                    }
                }
            },
            ["assessments"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "quiz-1",
                    ["version"] = 1,
                    ["questions"] = new JsonArray
                    {
                        new JsonObject
                        {
                            ["id"] = "question-1",
                            ["type"] = "single_choice",
                            ["options"] = new JsonArray
                            {
                                new JsonObject { ["id"] = "option-a" },
                                new JsonObject { ["id"] = "option-b" }
                            },
                            ["correctOptionId"] = "option-a"
                        }
                    }
                }
            },
            ["provenance"] = new JsonObject { ["reviewStatus"] = "needs_review" }
        };
        File.WriteAllText(LevelPath(), level.ToJsonString());

        var course = new JsonObject
        {
            ["documentType"] = "course",
            ["id"] = "sample-course",
            ["status"] = "draft",
            ["visibility"] = "private",
            ["contentVersion"] = 1,
            ["title"] = new JsonObject { ["ar"] = "دورة تجريبية", ["en"] = "Sample course" },
            ["description"] = new JsonObject { ["ar"] = "وصف", ["en"] = "Description" },
            ["levelRefs"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "level-1",
                    ["path"] = "levels/level-1.json",
                    ["status"] = "draft",
                    ["reviewStatus"] = "needs_review",
                    ["version"] = 1
                }
            },
            ["provenance"] = new JsonObject { ["reviewStatus"] = "needs_review" }
        };
        File.WriteAllText(CoursePath(), course.ToJsonString());

        var catalogue = new JsonObject
        {
            ["documentType"] = "course_catalog",
            ["courses"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "sample-course",
                    ["academyId"] = "programming",
                    ["status"] = "draft",
                    ["visibility"] = "private",
                    ["reviewStatus"] = "needs_review"
                }
            }
        };
        File.WriteAllText(Path.Combine(_root, "catalog", "courses-index.json"), catalogue.ToJsonString());
    }

    private string CoursePath() =>
        Path.Combine(_root, "academies", "programming", "courses", "sample-course", "course.json");

    private string LevelPath() =>
        Path.Combine(_root, "academies", "programming", "courses", "sample-course", "levels", "level-1.json");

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
