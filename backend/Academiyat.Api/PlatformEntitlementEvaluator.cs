namespace Academiyat.Api;

public sealed record PlatformEntitlementDecision(
    bool Allowed,
    string Code,
    long? ConfiguredQuota);

/// <summary>
/// Evaluates whether a currently loaded subscription grants one feature access.
/// This is a pure policy decision: callers must still enforce it at the protected
/// feature endpoint. Quota consumption requires a separate atomic usage ledger.
/// </summary>
public static class PlatformEntitlementEvaluator
{
    public static PlatformEntitlementDecision Evaluate(
        CurrentPlatformSubscriptionRecord? subscription,
        string? entitlementKey,
        long requestedUnits,
        DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(entitlementKey) || entitlementKey.Trim().Length > 96)
            return new(false, "invalid_entitlement_key", null);

        var key = entitlementKey.Trim().ToLowerInvariant();
        if (!IsValidKey(key))
            return new(false, "invalid_entitlement_key", null);

        if (requestedUnits <= 0)
            return new(false, "invalid_requested_units", null);

        if (subscription is null)
            return new(false, "subscription_required", null);

        // Past-due subscriptions are intentionally denied until a documented
        // grace-period policy is introduced.
        if (subscription.Status is not ("active" or "trialing"))
            return new(false, "subscription_not_active", null);

        if (subscription.CurrentPeriodEnd is { } periodEnd && periodEnd <= now)
            return new(false, "subscription_expired", null);

        var entitlement = subscription.Entitlements.FirstOrDefault(item =>
            string.Equals(item.Key, key, StringComparison.OrdinalIgnoreCase));

        if (entitlement is null)
            return new(false, "entitlement_not_included", null);

        if (!entitlement.Enabled)
            return new(false, "entitlement_disabled", entitlement.Quota);

        if (entitlement.Quota is { } quota && requestedUnits > quota)
            return new(false, "entitlement_quota_exceeded", quota);

        return new(true, "allowed", entitlement.Quota);
    }

    private static bool IsValidKey(string value)
    {
        if (value.Length is < 2 or > 96 || value[0] is < 'a' or > 'z')
            return false;

        return value.All(character =>
            character is >= 'a' and <= 'z'
                or >= '0' and <= '9'
                or '.' or '_' or '-');
    }
}
