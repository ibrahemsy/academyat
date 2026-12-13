using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CourseCheckoutPricingPolicyTests
{
    [Fact]
    public void Resolves_server_owned_paid_course_price_and_snapshot()
    {
        const string course = """
            {
              "id": "python-basics",
              "title": { "ar": "أساسيات بايثون", "en": "Python Basics" },
              "pricing": {
                "isFree": false,
                "currencyCode": "USD",
                "amountMinor": 12500,
                "discountMinor": 2500
              }
            }
            """;

        var valid = CourseCheckoutPricingPolicy.TryResolve(
            course, "python-basics", out var price, out var error);

        Assert.True(valid);
        Assert.Equal(string.Empty, error);
        Assert.NotNull(price);
        Assert.Equal("USD", price.CurrencyCode);
        Assert.Equal(12500L, price.AmountMinor);
        Assert.Equal(2500L, price.DiscountMinor);
        Assert.Equal(10000L, price.TotalMinor);
        Assert.Contains("أساسيات بايثون", price.TitleJson);
        Assert.Contains("\"totalMinor\":10000", price.SnapshotJson);
    }

    [Theory]
    [InlineData("{\"pricing\":{\"isFree\":true,\"currencyCode\":\"USD\",\"amountMinor\":0}}")]
    [InlineData("{\"pricing\":{\"isFree\":false,\"currencyCode\":\"USD\",\"amountMinor\":0}}")]
    [InlineData("{\"pricing\":{\"isFree\":false,\"currencyCode\":\"usd\",\"amountMinor\":100}}")]
    [InlineData("{\"pricing\":{\"isFree\":false,\"currencyCode\":\"USD\",\"amountMinor\":100,\"discountMinor\":100}}")]
    [InlineData("{\"pricing\":{\"isFree\":false,\"currencyCode\":\"USD\",\"amountMinor\":100,\"discountMinor\":-1}}")]
    [InlineData("{\"pricing\":{\"isFree\":false,\"currencyCode\":\"USD\",\"amountMinor\":100.5}}")]
    [InlineData("{\\"pricing\\":{\\"isFree\\":false,\\"currencyCode\\":\\"USD\\",\\"amountMinor\\":9007199254740992}}")]
    public void Rejects_invalid_or_free_pricing_for_paid_checkout(string course)
    {
        var valid = CourseCheckoutPricingPolicy.TryResolve(
            course, "course-1", out var price, out var error);

        Assert.False(valid);
        Assert.Null(price);
        Assert.Equal("course_pricing_invalid", error);
    }

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    [InlineData("xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx")]
    public void Rejects_invalid_course_identity(string courseId)
    {
        const string course = """{"pricing":{"isFree":false,"currencyCode":"USD","amountMinor":100}}""";
        var valid = CourseCheckoutPricingPolicy.TryResolve(
            course, courseId, out var price, out var error);

        Assert.False(valid);
        Assert.Null(price);
        Assert.Equal("course_pricing_invalid", error);
    }

    [Fact]
    public void Rejects_malformed_course_json()
    {
        var valid = CourseCheckoutPricingPolicy.TryResolve(
            "{not-json", "course-1", out var price, out var error);

        Assert.False(valid);
        Assert.Null(price);
        Assert.Equal("course_content_invalid", error);
    }

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    public void Rejects_missing_course_content(string courseJson)
    {
        var valid = CourseCheckoutPricingPolicy.TryResolve(
            courseJson, "course-1", out var price, out var error);

        Assert.False(valid);
        Assert.Null(price);
        Assert.Equal("course_content_invalid", error);
    }

    [Fact]
    public void Rejects_non_object_course_content()
    {
        var valid = CourseCheckoutPricingPolicy.TryResolve(
            "[]", "course-1", out var price, out var error);

        Assert.False(valid);
        Assert.Null(price);
        Assert.Equal("course_pricing_invalid", error);
    }

    [Fact]
    public void Defaults_missing_discount_to_zero()
    {
        const string course = """
            {
              "title": { "en": "Networking" },
              "pricing": {
                "isFree": false,
                "currencyCode": "EUR",
                "amountMinor": 4999
              }
            }
            """;

        var valid = CourseCheckoutPricingPolicy.TryResolve(
            course, "networking", out var price, out var error);

        Assert.True(valid);
        Assert.Equal(string.Empty, error);
        Assert.NotNull(price);
        Assert.Equal(0, price.DiscountMinor);
        Assert.Equal(4999L, price.TotalMinor);
    }
    [Fact]
    public void Rejects_currency_not_in_the_configured_allowlist()
    {
        const string course = """
            {
              "pricing": {
                "isFree": false,
                "currencyCode": "USD",
                "amountMinor": 1000
              }
            }
            """;

        var allowedCurrencies = new HashSet<string>(["EUR", "GBP"], StringComparer.Ordinal);
        var valid = CourseCheckoutPricingPolicy.TryResolve(
            course, "course-1", out var price, out var error, allowedCurrencies);

        Assert.False(valid);
        Assert.Null(price);
        Assert.Equal("course_currency_not_allowed", error);
    }

    [Fact]
    public void Accepts_currency_present_in_the_configured_allowlist()
    {
        const string course = """
            {
              "pricing": {
                "isFree": false,
                "currencyCode": "USD",
                "amountMinor": 1000
              }
            }
            """;

        var allowedCurrencies = new HashSet<string>(["USD", "EUR"], StringComparer.Ordinal);
        var valid = CourseCheckoutPricingPolicy.TryResolve(
            course, "course-1", out var price, out var error, allowedCurrencies);

        Assert.True(valid);
        Assert.Equal(string.Empty, error);
        Assert.NotNull(price);
        Assert.Equal("USD", price.CurrencyCode);
    }

}
