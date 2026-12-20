using System.Text.Json;

namespace Academiyat.Api;

public static class StudentWalletPolicy
{
    public const int MaximumIdempotencyKeyLength = 128;
    public const int MaximumNoteLength = 500;
    public const int MaximumExternalReferenceLength = 200;

    public static bool IsValidAdminCredit(
        Guid actorUserId,
        Guid targetUserId,
        string? currencyCode,
        long amountMinor,
        string? idempotencyKey,
        string? note,
        string? externalReference)
    {
        return actorUserId != Guid.Empty
            && targetUserId != Guid.Empty
            && IsCurrencyCode(currencyCode)
            && IsValidAmount(amountMinor)
            && IsValidIdempotencyKey(idempotencyKey)
            && IsValidNote(note)
            && IsValidOptionalReference(externalReference);
    }

    public static bool IsValidWalletCheckout(
        Guid learnerId,
        string? academyId,
        string? courseId,
        string? idempotencyKey,
        CourseCheckoutPrice? price)
    {
        if (learnerId == Guid.Empty
            || !IsSafeIdentifier(academyId)
            || !IsSafeIdentifier(courseId)
            || !IsValidIdempotencyKey(idempotencyKey)
            || price is null
            || !IsCurrencyCode(price.CurrencyCode)
            || !IsValidAmount(price.AmountMinor)
            || price.DiscountMinor < 0
            || price.DiscountMinor >= price.AmountMinor
            || price.TotalMinor != price.AmountMinor - price.DiscountMinor)
            return false;

        try
        {
            using var title = JsonDocument.Parse(price.TitleJson);
            using var snapshot = JsonDocument.Parse(price.SnapshotJson);
            if (title.RootElement.ValueKind != JsonValueKind.Object
                || snapshot.RootElement.ValueKind != JsonValueKind.Object
                || !snapshot.RootElement.TryGetProperty("courseId", out var snapshotCourseId)
                || snapshotCourseId.ValueKind != JsonValueKind.String
                || snapshotCourseId.GetString() != courseId
                || !snapshot.RootElement.TryGetProperty("title", out var snapshotTitle)
                || snapshotTitle.ValueKind != JsonValueKind.Object
                || !JsonElement.DeepEquals(title.RootElement, snapshotTitle)
                || !snapshot.RootElement.TryGetProperty("pricing", out var pricing)
                || pricing.ValueKind != JsonValueKind.Object
                || !pricing.TryGetProperty("currencyCode", out var currency)
                || currency.ValueKind != JsonValueKind.String
                || currency.GetString() != price.CurrencyCode
                || !pricing.TryGetProperty("amountMinor", out var amount)
                || !amount.TryGetInt64(out var amountMinor)
                || amountMinor != price.AmountMinor
                || !pricing.TryGetProperty("discountMinor", out var discount)
                || !discount.TryGetInt64(out var discountMinor)
                || discountMinor != price.DiscountMinor
                || !pricing.TryGetProperty("totalMinor", out var total)
                || !total.TryGetInt64(out var totalMinor)
                || totalMinor != price.TotalMinor)
                return false;

            return true;
        }
        catch (JsonException)
        {
            return false;
        }
    }

    public static bool IsValidAmount(long amountMinor) =>
        amountMinor > 0 &&
        amountMinor <= CourseCheckoutPricingPolicy.MaximumSafeMinorUnitAmount;

    public static bool IsCurrencyCode(string? value) =>
        value is { Length: 3 } &&
        value.All(character => character is >= 'A' and <= 'Z');

    public static bool IsValidIdempotencyKey(string? value) =>
        value is { Length: >= 8 and <= MaximumIdempotencyKeyLength } &&
        value == value.Trim() &&
        !value.Any(char.IsControl);

    public static bool IsValidNote(string? value) =>
        value is not null &&
        value.Trim().Length is >= 2 and <= MaximumNoteLength &&
        !value.Any(char.IsControl);

    public static bool IsValidOptionalReference(string? value) =>
        value is null ||
        (value.Trim().Length <= MaximumExternalReferenceLength &&
         !value.Any(char.IsControl));

    private static bool IsSafeIdentifier(string? value) =>
        !string.IsNullOrEmpty(value) &&
        value.Length <= 128 &&
        value.All(character =>
            char.IsAsciiLetterOrDigit(character) || character is '_' or '-' or '.');
}
