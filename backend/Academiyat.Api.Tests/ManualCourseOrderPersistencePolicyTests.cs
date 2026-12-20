using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class ManualCourseOrderPersistencePolicyTests
{
    private static bool IsValid(
        string? academyId = "academy-1",
        string? courseId = "course-1",
        string? currencyCode = "USD",
        string? title = """{"en":"Course"}""",
        string? snapshot = """{"courseId":"course-1","title":{"en":"Course"},"pricing":{"currencyCode":"USD","amountMinor":1000,"discountMinor":100,"totalMinor":900}}""")
        => ManualCourseOrderPersistencePolicy.IsValid(
            Guid.NewGuid(), academyId, courseId, "sham_cash", "request-key",
            currencyCode, 1000, 100, title, snapshot, "transfer-123");

    private static bool IsValidWithAmounts(long subtotalMinor, long discountMinor)
    {
        var title = """{"en":"Course"}""";
        var snapshot = System.Text.Json.JsonSerializer.Serialize(new
        {
            courseId = "course-1",
            title = new { en = "Course" },
            pricing = new
            {
                currencyCode = "USD",
                amountMinor = subtotalMinor,
                discountMinor,
                totalMinor = subtotalMinor - discountMinor
            }
        });
        return ManualCourseOrderPersistencePolicy.IsValid(
            Guid.NewGuid(), "academy-1", "course-1", "sham_cash", "request-key",
            "USD", subtotalMinor, discountMinor, title, snapshot, "transfer-123");
    }

    [Fact]
    public void Accepts_exact_javascript_safe_integer_limit_at_persistence_boundary()
        => Assert.True(IsValidWithAmounts(CourseCheckoutPricingPolicy.MaximumSafeMinorUnitAmount, 0));

    [Fact]
    public void Rejects_amount_above_javascript_safe_integer_limit_at_persistence_boundary()
        => Assert.False(IsValidWithAmounts(CourseCheckoutPricingPolicy.MaximumSafeMinorUnitAmount + 1, 0));

    [Fact]
    public void Accepts_matching_persistence_snapshot()
        => Assert.True(IsValid());

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("   ")]
    public void Rejects_missing_currency(string? currencyCode)
        => Assert.False(IsValid(currencyCode: currencyCode));

    [Theory]
    [InlineData("{")]
    [InlineData("[]")]
    [InlineData("null")]
    public void Rejects_invalid_or_non_object_title(string title)
        => Assert.False(IsValid(title: title));

    [Theory]
    [InlineData("{")]
    [InlineData("[]")]
    [InlineData("null")]
    public void Rejects_invalid_or_non_object_snapshot(string snapshot)
        => Assert.False(IsValid(snapshot: snapshot));

    [Fact]
    public void Rejects_snapshot_for_another_course()
        => Assert.False(IsValid(snapshot:
            """{"courseId":"different-course","title":{"en":"Course"},"pricing":{"currencyCode":"USD","amountMinor":1000,"discountMinor":100,"totalMinor":900}}"""));

    [Fact]
    public void Rejects_snapshot_amount_currency_or_discount_mismatch()
    {
        Assert.False(IsValid(snapshot:
            """{"courseId":"course-1","title":{"en":"Course"},"pricing":{"currencyCode":"EUR","amountMinor":1000,"discountMinor":100,"totalMinor":900}}"""));
        Assert.False(IsValid(snapshot:
            """{"courseId":"course-1","title":{"en":"Course"},"pricing":{"currencyCode":"USD","amountMinor":999,"discountMinor":100,"totalMinor":899}}"""));
        Assert.False(IsValid(snapshot:
            """{"courseId":"course-1","title":{"en":"Course"},"pricing":{"currencyCode":"USD","amountMinor":1000,"discountMinor":99,"totalMinor":901}}"""));
    }

    [Fact]
    public void Rejects_snapshot_total_or_title_that_does_not_match_order_item()
    {
        Assert.False(IsValid(snapshot:
            """{"courseId":"course-1","title":{"en":"Course"},"pricing":{"currencyCode":"USD","amountMinor":1000,"discountMinor":100,"totalMinor":899}}"""));
        Assert.False(IsValid(snapshot:
            """{"courseId":"course-1","title":{"en":"Different title"},"pricing":{"currencyCode":"USD","amountMinor":1000,"discountMinor":100,"totalMinor":900}}"""));
    }

    [Fact]
    public void Rejects_null_or_oversized_course_identity()
    {
        Assert.False(IsValid(courseId: null));
        Assert.False(IsValid(courseId: new string('x', 129)));
    }

    [Fact]
    public void Accepts_idempotent_replay_only_when_full_snapshot_and_title_match()
    {
        const string snapshot = """{"courseId":"course-1","title":{"en":"Course"},"pricing":{"currencyCode":"USD","amountMinor":1000,"discountMinor":100,"totalMinor":900}}""";
        const string title = """{"en":"Course"}""";

        Assert.True(ManualCourseOrderPersistencePolicy.AreReplayPayloadsEquivalent(
            snapshot, title, snapshot, title));
        Assert.True(ManualCourseOrderPersistencePolicy.AreReplayPayloadsEquivalent(
            """{ "title": {"en":"Course"}, "courseId":"course-1", "pricing":{"totalMinor":900,"discountMinor":100,"amountMinor":1000,"currencyCode":"USD"} }""",
            """{ "en":"Course" }""",
            snapshot,
            title));
    }

    [Fact]
    public void Rejects_idempotent_replay_when_title_or_snapshot_changes()
    {
        const string snapshot = """{"courseId":"course-1","title":{"en":"Course"},"pricing":{"currencyCode":"USD","amountMinor":1000,"discountMinor":100,"totalMinor":900}}""";
        const string title = """{"en":"Course"}""";

        Assert.False(ManualCourseOrderPersistencePolicy.AreReplayPayloadsEquivalent(
            snapshot, title, snapshot, """{"en":"Different course title"}"""));
        Assert.False(ManualCourseOrderPersistencePolicy.AreReplayPayloadsEquivalent(
            snapshot, title,
            """{"courseId":"course-1","title":{"en":"Course"},"pricing":{"currencyCode":"USD","amountMinor":1100,"discountMinor":100,"totalMinor":1000}}""",
            title));
        Assert.False(ManualCourseOrderPersistencePolicy.AreReplayPayloadsEquivalent(
            "{", title, snapshot, title));
    }

    [Theory]
    [InlineData("[]", "{\"en\":\"Course\"}", "{\"courseId\":\"course-1\",\"title\":{\"en\":\"Course\"},\"pricing\":{\"currencyCode\":\"USD\",\"amountMinor\":1000,\"discountMinor\":100,\"totalMinor\":900}}", "{\"en\":\"Course\"}")]
    [InlineData("{\"courseId\":\"course-1\",\"title\":{\"en\":\"Course\"},\"pricing\":{\"currencyCode\":\"USD\",\"amountMinor\":1000,\"discountMinor\":100,\"totalMinor\":900}}", "null", "{\"courseId\":\"course-1\",\"title\":{\"en\":\"Course\"},\"pricing\":{\"currencyCode\":\"USD\",\"amountMinor\":1000,\"discountMinor\":100,\"totalMinor\":900}}", "{\"en\":\"Course\"}")]
    [InlineData("{\"courseId\":\"course-1\",\"title\":{\"en\":\"Course\"},\"pricing\":{\"currencyCode\":\"USD\",\"amountMinor\":1000,\"discountMinor\":100,\"totalMinor\":900}}", "{\"en\":\"Course\"}", "[]", "{\"en\":\"Course\"}")]
    [InlineData("{\"courseId\":\"course-1\",\"title\":{\"en\":\"Course\"},\"pricing\":{\"currencyCode\":\"USD\",\"amountMinor\":1000,\"discountMinor\":100,\"totalMinor\":900}}", "{\"en\":\"Course\"}", "{\"courseId\":\"course-1\",\"title\":{\"en\":\"Course\"},\"pricing\":{\"currencyCode\":\"USD\",\"amountMinor\":1000,\"discountMinor\":100,\"totalMinor\":900}}", "[]")]
    public void Rejects_replay_payloads_that_are_not_json_objects(
        string storedSnapshot, string storedTitle, string requestedSnapshot, string requestedTitle)
        => Assert.False(ManualCourseOrderPersistencePolicy.AreReplayPayloadsEquivalent(
            storedSnapshot, storedTitle, requestedSnapshot, requestedTitle));

    [Theory]
    [InlineData(null, "{\"en\":\"Course\"}", "{\"courseId\":\"course-1\"}", "{\"en\":\"Course\"}")]
    [InlineData("{\"courseId\":\"course-1\"}", null, "{\"courseId\":\"course-1\"}", "{\"en\":\"Course\"}")]
    [InlineData("{", "{\"en\":\"Course\"}", "{\"courseId\":\"course-1\"}", "{\"en\":\"Course\"}")]
    [InlineData("{\"courseId\":\"course-1\"}", "{", "{\"courseId\":\"course-1\"}", "{\"en\":\"Course\"}")]
    public void Rejects_replay_payloads_with_missing_or_malformed_documents(
        string? storedSnapshot, string? storedTitle, string? requestedSnapshot, string? requestedTitle)
        => Assert.False(ManualCourseOrderPersistencePolicy.AreReplayPayloadsEquivalent(
            storedSnapshot, storedTitle, requestedSnapshot, requestedTitle));

}
