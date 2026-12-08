using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CourseEnrollmentPolicyTests
{
    [Fact]
    public void Allows_only_explicitly_free_published_course_documents()
    {
        Assert.True(CourseEnrollmentPolicy.IsExplicitlyFree(
            """{"status":"published","isFree":true}"""));
    }

    [Theory]
    [InlineData("""{"status":"published"}""")]
    [InlineData("""{"status":"published","isFree":false}""")]
    [InlineData("""{"status":"published","isFree":"true"}""")]
    [InlineData("""{"status":"draft","isFree":true}""")]
    [InlineData("""{"status":"published","price":{"amountMinor":0}}""")]
    [InlineData("""not-json""")]
    [InlineData("")]
    public void Fails_closed_when_free_status_is_not_explicit_boolean_true(string courseJson)
    {
        Assert.False(CourseEnrollmentPolicy.IsExplicitlyFree(courseJson));
    }
}
