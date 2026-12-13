using System.Text.Json;

namespace Academiyat.Api;

public static class ManualCourseOrderPersistencePolicy
{
    public static bool IsValid(
        Guid learnerId,
        string? academyId,
        string? courseId,
        string? paymentMethod,
        string? idempotencyKey,
        string? currencyCode,
        long subtotalMinor,
        long discountMinor,
        string? courseTitleJson,
        string? courseSnapshotJson,
        string? evidenceReference)
    {
        if (learnerId == Guid.Empty
            || string.IsNullOrWhiteSpace(academyId) || academyId.Length > 128
            || string.IsNullOrWhiteSpace(courseId) || courseId.Length > 128
            || string.IsNullOrWhiteSpace(idempotencyKey) || idempotencyKey.Length > 128
            || string.IsNullOrWhiteSpace(currencyCode) || currencyCode.Length != 3
            || currencyCode.Any(c => c is < 'A' or > 'Z')
            || subtotalMinor <= 0 || discountMinor < 0 || discountMinor >= subtotalMinor
            || !ManualCheckoutEvidencePolicy.IsValid(paymentMethod, evidenceReference))
            return false;

        try
        {
            using var title = JsonDocument.Parse(courseTitleJson ?? string.Empty);
            using var snapshot = JsonDocument.Parse(courseSnapshotJson ?? string.Empty);
            if (title.RootElement.ValueKind != JsonValueKind.Object
                || snapshot.RootElement.ValueKind != JsonValueKind.Object
                || !snapshot.RootElement.TryGetProperty("courseId", out var snapshotCourseId)
                || snapshotCourseId.ValueKind != JsonValueKind.String
                || snapshotCourseId.GetString() != courseId
                || !snapshot.RootElement.TryGetProperty("pricing", out var pricing)
                || pricing.ValueKind != JsonValueKind.Object
                || !pricing.TryGetProperty("currencyCode", out var snapshotCurrency)
                || snapshotCurrency.ValueKind != JsonValueKind.String
                || snapshotCurrency.GetString() != currencyCode
                || !pricing.TryGetProperty("amountMinor", out var amount)
                || !amount.TryGetInt64(out var amountMinor)
                || amountMinor != subtotalMinor
                || !pricing.TryGetProperty("discountMinor", out var discount)
                || !discount.TryGetInt64(out var discountMinorSnapshot)
                || discountMinorSnapshot != discountMinor
                || !pricing.TryGetProperty("totalMinor", out var total)
                || !total.TryGetInt64(out var totalMinor)
                || totalMinor != subtotalMinor - discountMinor
                || !snapshot.RootElement.TryGetProperty("title", out var snapshotTitle)
                || snapshotTitle.ValueKind != JsonValueKind.Object
                || !JsonElement.DeepEquals(title.RootElement, snapshotTitle))
                return false;

            return true;
        }
        catch (JsonException)
        {
            return false;
        }
    }
}
