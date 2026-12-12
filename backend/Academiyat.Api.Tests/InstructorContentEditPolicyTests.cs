using System.Text.Json.Nodes;
using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class InstructorContentEditPolicyTests
{
    [Theory]
    [InlineData("published", "needs_review")]
    [InlineData("draft", "approved")]
    [InlineData("approved", "approved")]
    public void Rejects_persisted_published_or_approved_content_even_if_request_downgrades_it(
        string persistedStatus, string persistedReviewStatus)
    {
        var level = SeedLevel("lesson", persistedStatus, persistedReviewStatus);
        var request = Lesson("lesson", "draft", "needs_review");

        Assert.False(InstructorContentEditPolicy.CanEditWithoutPublishing(level, "lesson", request));
    }

    [Fact]
    public void Allows_draft_lesson_to_remain_in_draft_review_flow()
    {
        var level = SeedLevel("lesson", "draft", "needs_review");
        var request = Lesson("lesson", "review", "in_review");

        Assert.True(InstructorContentEditPolicy.CanEditWithoutPublishing(level, "lesson", request));
    }

    [Fact]
    public void Rejects_instructor_removing_existing_review_tracking_state()
    {
        var level = SeedLevel("lesson-one", "draft", "needs_review");
        var request = new JsonObject
        {
            ["id"] = "lesson-one",
            ["status"] = "draft"
        };

        Assert.False(InstructorContentEditPolicy.CanEditWithoutPublishing(level, "lesson", request));
    }

    [Fact]
    public void Applies_same_persisted_state_check_to_assessments()
    {
        var level = new JsonObject
        {
            ["id"] = "level-one",
            ["assessments"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "assessment-one",
                    ["status"] = "published",
                    ["reviewStatus"] = "approved"
                }
            }
        };
        var request = new JsonObject
        {
            ["id"] = "assessment-one",
            ["status"] = "draft",
            ["reviewStatus"] = "needs_review"
        };

        Assert.False(InstructorContentEditPolicy.CanEditWithoutPublishing(level, "assessment", request));
    }

    [Fact]
    public void Rejects_unknown_resource_or_missing_identifier()
    {
        var level = SeedLevel("lesson", "draft", "needs_review");
        Assert.False(InstructorContentEditPolicy.CanEditWithoutPublishing(level, "unknown", Lesson("lesson", "draft", "needs_review")));
        Assert.False(InstructorContentEditPolicy.CanEditWithoutPublishing(level, "lesson", new JsonObject()));
    }


    [Fact]
    public void Rejects_published_level_even_when_request_downgrades_it()
    {
        var level = new JsonObject
        {
            ["id"] = "level-one",
            ["status"] = "published",
            ["provenance"] = new JsonObject { ["reviewStatus"] = "approved" }
        };
        var request = new JsonObject
        {
            ["id"] = "level-one",
            ["status"] = "draft",
            ["provenance"] = new JsonObject { ["reviewStatus"] = "needs_review" }
        };

        Assert.False(InstructorContentEditPolicy.CanEditWithoutPublishing(level, "level", request));
    }

    [Fact]
    public void Reads_review_state_from_nested_provenance_for_lessons()
    {
        var level = new JsonObject
        {
            ["id"] = "level-one",
            ["units"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "unit-one",
                    ["lessons"] = new JsonArray
                    {
                        new JsonObject
                        {
                            ["id"] = "lesson-one",
                            ["status"] = "draft",
                            ["provenance"] = new JsonObject { ["reviewStatus"] = "approved" }
                        }
                    }
                }
            }
        };
        var request = new JsonObject
        {
            ["id"] = "lesson-one",
            ["status"] = "draft",
            ["provenance"] = new JsonObject { ["reviewStatus"] = "needs_review" }
        };

        Assert.False(InstructorContentEditPolicy.CanEditWithoutPublishing(level, "lesson", request));
    }

    [Fact]
    public void Rejects_request_for_a_different_resource_identifier()
    {
        var level = SeedLevel("lesson-one", "draft", "needs_review");
        var request = Lesson("lesson-two", "draft", "needs_review");

        Assert.False(InstructorContentEditPolicy.CanEditWithoutPublishing(level, "lesson", request));
    }

    [Fact]
    public void Allows_media_on_draft_level_but_rejects_published_level()
    {
        var draft = new JsonObject
        {
            ["id"] = "level-one",
            ["status"] = "draft",
            ["reviewStatus"] = "needs_review"
        };
        var published = new JsonObject
        {
            ["id"] = "level-one",
            ["status"] = "published",
            ["reviewStatus"] = "approved"
        };

        Assert.True(InstructorContentEditPolicy.CanAttachMedia(draft, "level-one", null, null));
        Assert.False(InstructorContentEditPolicy.CanAttachMedia(published, "level-one", null, null));
    }

    [Fact]
    public void Allows_media_on_draft_lesson_but_rejects_published_lesson()
    {
        var draft = SeedLevel("lesson-one", "draft", "needs_review");
        var published = SeedLevel("lesson-one", "published", "approved");

        Assert.True(InstructorContentEditPolicy.CanAttachMedia(draft, "level-one", "lesson-one", null));
        Assert.False(InstructorContentEditPolicy.CanAttachMedia(published, "level-one", "lesson-one", null));
    }

    [Fact]
    public void Allows_media_attachment_without_erasing_nested_review_tracking()
    {
        var level = new JsonObject
        {
            ["id"] = "level-one",
            ["units"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "unit-one",
                    ["lessons"] = new JsonArray
                    {
                        new JsonObject
                        {
                            ["id"] = "lesson-one",
                            ["status"] = "draft",
                            ["provenance"] = new JsonObject { ["reviewStatus"] = "in_review" }
                        }
                    }
                }
            }
        };

        Assert.True(InstructorContentEditPolicy.CanAttachMedia(level, "level-one", "lesson-one", null));
    }

    [Fact]
    public void Rejects_instructor_media_attachment_to_units()
    {
        var level = SeedLevel("lesson-one", "draft", "needs_review");

        Assert.False(InstructorContentEditPolicy.CanAttachMedia(level, "level-one", null, "unit-one"));
    }

    [Fact]
    public void Allows_instructor_to_add_lesson_to_draft_level()
    {
        var level = new JsonObject
        {
            ["id"] = "level-one",
            ["status"] = "draft",
            ["provenance"] = new JsonObject { ["reviewStatus"] = "needs_review" }
        };

        Assert.True(InstructorContentEditPolicy.CanAddLesson(level, "level-one"));
    }

    [Theory]
    [InlineData("published", "approved")]
    [InlineData("review", "approved")]
    [InlineData("draft", "approved")]
    public void Rejects_instructor_lesson_creation_in_published_or_approved_levels(
        string status, string reviewStatus)
    {
        var level = new JsonObject
        {
            ["id"] = "level-one",
            ["status"] = status,
            ["provenance"] = new JsonObject { ["reviewStatus"] = reviewStatus }
        };

        Assert.False(InstructorContentEditPolicy.CanAddLesson(level, "level-one"));
    }

    [Fact]
    public void Rejects_instructor_lesson_creation_for_a_different_level()
    {
        var level = new JsonObject
        {
            ["id"] = "level-one",
            ["status"] = "draft",
            ["provenance"] = new JsonObject { ["reviewStatus"] = "needs_review" }
        };

        Assert.False(InstructorContentEditPolicy.CanAddLesson(level, "level-two"));
    }

    [Fact]
    public void Rejects_malformed_persisted_identity_and_status_values_without_throwing()
    {
        var malformedIdentity = new JsonObject
        {
            ["id"] = "level-one",
            ["status"] = "draft",
            ["units"] = new JsonArray
            {
                new JsonObject
                {
                    ["lessons"] = new JsonArray
                    {
                        new JsonObject { ["id"] = 42, ["status"] = "draft" }
                    }
                }
            }
        };
        var malformedStatus = new JsonObject
        {
            ["id"] = "level-one",
            ["status"] = 42,
            ["reviewStatus"] = "needs_review"
        };

        Assert.False(InstructorContentEditPolicy.CanAttachMedia(
            malformedIdentity, "level-one", "lesson-one", null));
        Assert.False(InstructorContentEditPolicy.CanEditWithoutPublishing(
            malformedStatus, "level", new JsonObject
            {
                ["id"] = "level-one",
                ["status"] = "draft",
                ["reviewStatus"] = "needs_review"
            }));
    }

    private static JsonObject SeedLevel(string lessonId, string status, string reviewStatus) => new()
    {
        ["id"] = "level-one",
        ["units"] = new JsonArray
        {
            new JsonObject
            {
                ["id"] = "unit-one",
                ["lessons"] = new JsonArray
                {
                    Lesson(lessonId, status, reviewStatus)
                }
            }
        }
    };

    private static JsonObject Lesson(string id, string status, string reviewStatus) => new()
    {
        ["id"] = id,
        ["status"] = status,
        ["reviewStatus"] = reviewStatus
    };
}
