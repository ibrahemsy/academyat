using System.Text.Json.Nodes;
using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CourseReviewQueueProjectionTests
{
    [Fact]
    public void Queue_includes_only_courses_waiting_for_review_and_omits_content_paths()
    {
        var catalog = JsonNode.Parse("""
        {
          "courses": [
            { "id": "submitted", "academyId": "a", "status": "review", "reviewStatus": "in_review", "path": "private/course.json", "title": { "ar": "قيد المراجعة" } },
            { "id": "draft", "academyId": "a", "status": "draft", "reviewStatus": "needs_review", "path": "draft.json" },
            { "id": "rejected", "academyId": "a", "status": "draft", "reviewStatus": "rejected" },
            { "id": "published", "academyId": "a", "status": "published", "reviewStatus": "approved" }
          ]
        }
        """)!.AsObject();

        var result = CourseReviewQueueProjection.Build(catalog, null, 50, 0);
        var items = result["items"]!.AsArray();

        Assert.Equal(1, result["total"]!.GetValue<int>());
        Assert.Equal("submitted", items[0]!["id"]!.GetValue<string>());
        Assert.Null(items[0]!["path"]);
        Assert.Equal("in_review", items[0]!["reviewStatus"]!.GetValue<string>());
    }

    [Fact]
    public void Queue_can_be_scoped_to_one_academy_and_paginated()
    {
        var catalog = JsonNode.Parse("""
        {
          "courses": [
            { "id": "a2", "academyId": "academy-a", "status": "review", "reviewStatus": "in_review" },
            { "id": "b1", "academyId": "academy-b", "status": "review", "reviewStatus": "in_review" },
            { "id": "a1", "academyId": "academy-a", "status": "review", "reviewStatus": "in_review" }
          ]
        }
        """)!.AsObject();

        var result = CourseReviewQueueProjection.Build(catalog, "academy-a", 1, 1);
        var items = result["items"]!.AsArray();

        Assert.Equal(2, result["total"]!.GetValue<int>());
        Assert.Single(items);
        Assert.Equal("a2", items[0]!["id"]!.GetValue<string>());
    }

    [Fact]
    public void Pagination_defaults_and_bounds_are_enforced()
    {
        Assert.True(CourseReviewQueueProjection.TryResolvePage(null, null, out var limit, out var offset));
        Assert.Equal(50, limit);
        Assert.Equal(0, offset);
        Assert.True(CourseReviewQueueProjection.TryResolvePage(100, 1000000, out _, out _));
        Assert.False(CourseReviewQueueProjection.TryResolvePage(0, 0, out _, out _));
        Assert.False(CourseReviewQueueProjection.TryResolvePage(101, 0, out _, out _));
        Assert.False(CourseReviewQueueProjection.TryResolvePage(50, -1, out _, out _));
        Assert.False(CourseReviewQueueProjection.TryResolvePage(50, 1000001, out _, out _));
    }
}
