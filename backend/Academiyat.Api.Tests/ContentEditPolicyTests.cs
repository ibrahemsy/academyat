using System.Text.Json.Nodes;
using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class ContentEditPolicyTests
{
    [Theory]
    [InlineData("draft", null, true)]
    [InlineData("review", "needs_review", true)]
    [InlineData("draft", "in_review", true)]
    [InlineData("published", "approved", false)]
    [InlineData("draft", "approved", false)]
    public void Instructor_edit_policy_allows_only_unpublished_unapproved_content(
        string status, string? reviewStatus, bool expected)
    {
        var document = new JsonObject { ["status"] = status };
        if (reviewStatus is not null) document["reviewStatus"] = reviewStatus;

        Assert.Equal(expected, ContentEditPolicy.IsEditableWithoutPublishing(document));
    }

    [Fact]
    public void Malformed_status_values_are_rejected_without_throwing()
    {
        var document = new JsonObject
        {
            ["status"] = 42,
            ["reviewStatus"] = new JsonObject { ["unexpected"] = true },
            ["provenance"] = new JsonObject { ["reviewStatus"] = new JsonArray(1, 2) }
        };

        Assert.False(ContentEditPolicy.IsEditableWithoutPublishing(document));
    }

    [Fact]
    public void Nested_review_status_is_read_when_top_level_value_is_absent()
    {
        var document = new JsonObject
        {
            ["status"] = "draft",
            ["provenance"] = new JsonObject { ["reviewStatus"] = "needs_review" }
        };

        Assert.True(ContentEditPolicy.IsEditableWithoutPublishing(document));
    }
}
