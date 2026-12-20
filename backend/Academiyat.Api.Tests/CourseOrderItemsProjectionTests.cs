using System.Text.Json;
using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CourseOrderItemsProjectionTests
{
    [Fact]
    public void Preserves_every_item_and_legacy_first_item_fields()
    {
        const string json = """
            [
              { "courseId": "python", "courseTitle": { "ar": "بايثون" } },
              { "courseId": "networking", "courseTitle": { "en": "Networking" } }
            ]
            """;

        var projection = CourseOrderItemsProjection.Parse(json);

        Assert.Equal(2, projection.Items.GetArrayLength());
        Assert.Equal("python", projection.FirstCourseId);
        Assert.Equal("بايثون", projection.FirstCourseTitle.GetProperty("ar").GetString());
        Assert.Equal("networking", projection.Items[1].GetProperty("courseId").GetString());
    }

    [Theory]
    [InlineData("null")]
    [InlineData("[]")]
    [InlineData("[{}]")]
    [InlineData("[{\"courseId\": 7, \"courseTitle\": {}}]")]
    public void Rejects_invalid_or_empty_order_item_projection(string json)
    {
        Assert.Throws<JsonException>(() => CourseOrderItemsProjection.Parse(json));
    }
    [Fact]
    public void Rejects_invalid_later_item_even_when_first_item_is_valid()
    {
        const string json = """
            [
              { "courseId": "valid", "courseTitle": { "en": "Valid" } },
              { "courseId": "invalid", "courseTitle": "not-an-object" }
            ]
            """;

        Assert.Throws<JsonException>(() => CourseOrderItemsProjection.Parse(json));
    }

}
