using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class StudentWalletPolicyTests
{
    private static CourseCheckoutPrice ValidPrice() => new(
        "USD",
        12500,
        2500,
        10000,
        """{"ar":"أساسيات بايثون","en":"Python Basics"}""",
        """{"courseId":"python-basics","title":{"ar":"أساسيات بايثون","en":"Python Basics"},"pricing":{"currencyCode":"USD","amountMinor":12500,"discountMinor":2500,"totalMinor":10000}}""");

    [Fact]
    public void Accepts_valid_admin_credit_request()
    {
        Assert.True(StudentWalletPolicy.IsValidAdminCredit(
            Guid.NewGuid(), Guid.NewGuid(), "USD", 12500,
            "credit-request-0001", "رصيد تعويضي معتمد", "finance-voucher-001"));
    }

    [Fact]
    public void Rejects_invalid_credit_identity_amount_currency_and_idempotency()
    {
        var actor = Guid.NewGuid();
        var target = Guid.NewGuid();

        Assert.False(StudentWalletPolicy.IsValidAdminCredit(
            Guid.Empty, target, "USD", 100, "credit-request-0001", "سبب", null));
        Assert.False(StudentWalletPolicy.IsValidAdminCredit(
            actor, Guid.Empty, "USD", 100, "credit-request-0001", "سبب", null));
        Assert.False(StudentWalletPolicy.IsValidAdminCredit(
            actor, target, "usd", 100, "credit-request-0001", "سبب", null));
        Assert.False(StudentWalletPolicy.IsValidAdminCredit(
            actor, target, "US", 100, "credit-request-0001", "سبب", null));
        Assert.False(StudentWalletPolicy.IsValidAdminCredit(
            actor, target, "USD", 0, "credit-request-0001", "سبب", null));
        Assert.False(StudentWalletPolicy.IsValidAdminCredit(
            actor, target, "USD", CourseCheckoutPricingPolicy.MaximumSafeMinorUnitAmount + 1,
            "credit-request-0001", "سبب", null));
        Assert.False(StudentWalletPolicy.IsValidAdminCredit(
            actor, target, "USD", 100, "short", "سبب", null));
    }

    [Theory]
    [InlineData("")]
    [InlineData(" ")]
    [InlineData("x")]
    [InlineData("bad\nvalue")]
    public void Rejects_invalid_credit_notes(string note)
    {
        Assert.False(StudentWalletPolicy.IsValidAdminCredit(
            Guid.NewGuid(), Guid.NewGuid(), "USD", 100,
            "credit-request-0001", note, null));
    }

    [Fact]
    public void Rejects_oversized_external_reference()
    {
        Assert.False(StudentWalletPolicy.IsValidAdminCredit(
            Guid.NewGuid(), Guid.NewGuid(), "USD", 100,
            "credit-request-0001", "تعويض مالي", new string('x', 201)));
    }

    [Fact]
    public void Accepts_valid_wallet_checkout_snapshot()
    {
        Assert.True(StudentWalletPolicy.IsValidWalletCheckout(
            Guid.NewGuid(), "academy-1", "python-basics",
            "wallet-order-0001", ValidPrice()));
    }

    [Fact]
    public void Rejects_wallet_checkout_when_snapshot_identity_or_price_does_not_match()
    {
        var price = ValidPrice();
        Assert.False(StudentWalletPolicy.IsValidWalletCheckout(
            Guid.NewGuid(), "academy-1", "another-course",
            "wallet-order-0001", price));

        Assert.False(StudentWalletPolicy.IsValidWalletCheckout(
            Guid.NewGuid(), "academy-1", "python-basics",
            "wallet-order-0001",
            price with { TotalMinor = 9999 }));

        Assert.False(StudentWalletPolicy.IsValidWalletCheckout(
            Guid.NewGuid(), "academy-1", "python-basics",
            "wallet-order-0001",
            price with { SnapshotJson = """{"courseId":"other","title":{},"pricing":{}}""" }));
    }

    [Fact]
    public void Rejects_invalid_wallet_checkout_inputs()
    {
        var price = ValidPrice();
        Assert.False(StudentWalletPolicy.IsValidWalletCheckout(
            Guid.Empty, "academy-1", "python-basics", "wallet-order-0001", price));
        Assert.False(StudentWalletPolicy.IsValidWalletCheckout(
            Guid.NewGuid(), "academy-1", "python-basics", "short", price));
        Assert.False(StudentWalletPolicy.IsValidWalletCheckout(
            Guid.NewGuid(), "academy/one", "python-basics", "wallet-order-0001", price));
        Assert.False(StudentWalletPolicy.IsValidWalletCheckout(
            Guid.NewGuid(), "academy-1", "python-basics", "wallet-order-0001", null));
    }
}
