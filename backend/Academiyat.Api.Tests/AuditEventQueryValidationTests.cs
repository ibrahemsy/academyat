using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class AuditEventQueryValidationTests
{
    [Theory]
    [InlineData(0, 50)]
    [InlineData(-1, 50)]
    [InlineData(1_000_001, 50)]
    [InlineData(1, 0)]
    [InlineData(1, 101)]
    public async Task Audit_query_rejects_out_of_range_pagination_before_database_access(
        int page, int pageSize)
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);

        await Assert.ThrowsAsync<ArgumentOutOfRangeException>(
            () => store.ListAuditEventsAsync(null, null, null, null, null, null, page, pageSize, CancellationToken.None));
    }
    [Theory]
    [InlineData("")]
    [InlineData("                                                                                                                                                                     ")]
    public async Task Audit_query_rejects_invalid_action_filters_before_database_access(string action)
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);

        await Assert.ThrowsAsync<ArgumentException>(
            () => store.ListAuditEventsAsync(null, action, null, null, null, null, 1, 50, CancellationToken.None));
    }

    [Fact]
    public async Task Audit_query_rejects_oversized_resource_type_before_database_access()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);

        await Assert.ThrowsAsync<ArgumentException>(
            () => store.ListAuditEventsAsync(null, null, new string('x', 81), null, null, null, 1, 50, CancellationToken.None));
    }

    [Fact]
    public async Task Audit_query_rejects_reversed_time_window_before_database_access()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);

        var from = DateTimeOffset.Parse("2026-01-02T00:00:00Z");
        var to = DateTimeOffset.Parse("2026-01-01T00:00:00Z");
        await Assert.ThrowsAsync<ArgumentException>(
            () => store.ListAuditEventsAsync(null, null, null, null, from, to, 1, 50, CancellationToken.None));
    }

    [Fact]
    public async Task Audit_query_rejects_time_windows_longer_than_one_year_before_database_access()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);

        var from = DateTimeOffset.Parse("2024-01-01T00:00:00Z");
        var to = from.AddDays(367);
        await Assert.ThrowsAsync<ArgumentException>(
            () => store.ListAuditEventsAsync(null, null, null, null, from, to, 1, 50, CancellationToken.None));
    }
    [Theory]
    [InlineData("")]
    [InlineData("                                                                                                                                                                                                                                                                                                                                                                   ")]
    public async Task Audit_query_rejects_invalid_actor_email_filter_before_database_access(string actorEmail)
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);

        await Assert.ThrowsAsync<ArgumentException>(
            () => store.ListAuditEventsAsync(null, null, null, actorEmail, null, null, 1, 50, CancellationToken.None));
    }

    [Fact]
    public async Task Audit_query_rejects_oversized_actor_email_filter_before_database_access()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);

        await Assert.ThrowsAsync<ArgumentException>(
            () => store.ListAuditEventsAsync(null, null, null, new string('a', 255), null, null, 1, 50, CancellationToken.None));
    }
}
