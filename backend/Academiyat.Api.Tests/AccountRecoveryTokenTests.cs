using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class AccountRecoveryTokenTests
{
    [Fact]
    public async Task Token_issuance_fails_closed_without_a_database()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);

        var result = await store.CreateAccountActionTokenAsync(
            "learner@example.com", "password_reset", CancellationToken.None);

        Assert.Null(result.Email);
        Assert.Null(result.Token);
    }

    [Fact]
    public async Task Email_confirmation_fails_closed_without_a_database()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);

        Assert.False(await store.ConfirmEmailAsync("not-a-real-token", CancellationToken.None));
    }

    [Fact]
    public async Task Password_reset_reports_unavailable_database_without_accepting_a_token()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);

        var result = await store.ResetPasswordWithTokenAsync(
            "not-a-real-token", "A-long-password-123", CancellationToken.None);

        Assert.Equal("database_unavailable", result);
    }

    [Theory]
    [InlineData("short", "password_policy")]
    [InlineData("", "password_policy")]
    public async Task Password_reset_enforces_password_policy_before_database_access(
        string password, string expectedError)
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);

        var result = await store.ResetPasswordWithTokenAsync(
            "not-a-real-token", password, CancellationToken.None);

        Assert.Equal(expectedError, result);
    }
}
