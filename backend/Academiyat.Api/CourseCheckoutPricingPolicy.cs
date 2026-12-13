using System.Text.Json;

namespace Academiyat.Api;

public sealed record CourseCheckoutPrice(
    string CurrencyCode,
    long AmountMinor,
    long DiscountMinor,
    long TotalMinor,
    string TitleJson,
    string SnapshotJson);

public static class CourseCheckoutPricingPolicy
{
    public const long MaximumSafeMinorUnitAmount = 9_007_199_254_740_991L;

    public static bool TryResolve(
        string courseJson, string courseId,
        out CourseCheckoutPrice? price, out string error,
        IReadOnlySet<string>? allowedCurrencies = null)
    {
        price = null;
        error = "course_pricing_invalid";
        if (string.IsNullOrWhiteSpace(courseId) || courseId.Length > 128)
            return false;
        if (string.IsNullOrWhiteSpace(courseJson))
        {
            error = "course_content_invalid";
            return false;
        }

        try
        {
            using var document = JsonDocument.Parse(courseJson);
            var root = document.RootElement;
            if (root.ValueKind != JsonValueKind.Object
                || !root.TryGetProperty("pricing", out var pricing)
                || pricing.ValueKind != JsonValueKind.Object
                || !pricing.TryGetProperty("isFree", out var isFree)
                || isFree.ValueKind != JsonValueKind.False
                || !pricing.TryGetProperty("amountMinor", out var amount)
                || amount.ValueKind != JsonValueKind.Number
                || !amount.TryGetInt64(out var amountMinor)
                || amountMinor <= 0
                // Keep values exactly representable by Flutter Web's JavaScript numbers.
                || amountMinor > MaximumSafeMinorUnitAmount
                || !pricing.TryGetProperty("currencyCode", out var currency)
                || currency.ValueKind != JsonValueKind.String
                || currency.GetString() is not { Length: 3 } currencyCode
                || currencyCode.Any(character => character is < 'A' or > 'Z'))
                return false;

            // A syntactically valid three-letter code is not proof that the currency
            // is supported by the academy's finance operations or payment methods.
            if (allowedCurrencies is not null && !allowedCurrencies.Contains(currencyCode))
            {
                error = "course_currency_not_allowed";
                return false;
            }

            var discountMinor = 0L;
            if (pricing.TryGetProperty("discountMinor", out var discount)
                && (discount.ValueKind != JsonValueKind.Number
                    || !discount.TryGetInt64(out discountMinor)))
                return false;
            if (discountMinor < 0 || discountMinor >= amountMinor)
                return false;

            var title = root.TryGetProperty("title", out var titleElement)
                && titleElement.ValueKind == JsonValueKind.Object
                    ? titleElement.Clone()
                    : JsonSerializer.SerializeToElement(new { });
            var totalMinor = amountMinor - discountMinor;
            var titleJson = title.GetRawText();
            var snapshotJson = JsonSerializer.Serialize(new
            {
                courseId,
                title,
                pricing = new { currencyCode, amountMinor, discountMinor, totalMinor }
            });
            price = new CourseCheckoutPrice(
                currencyCode, amountMinor, discountMinor, totalMinor, titleJson, snapshotJson);
            error = string.Empty;
            return true;
        }
        catch (JsonException)
        {
            error = "course_content_invalid";
            return false;
        }
    }
}
