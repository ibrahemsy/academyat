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
            () => store.ListAuditEventsAsync(null, null, null, page, pageSize, CancellationToken.None));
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
            () => store.ListAuditEventsAsync(null, action, null, 1, 50, CancellationToken.None));
    }

    [Fact]
    public async Task Audit_query_rejects_oversized_resource_type_before_database_access()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);

        await Assert.ThrowsAsync<ArgumentException>(
            () => store.ListAuditEventsAsync(null, null, new string('x', 81), 1, 50, CancellationToken.None));
    }

}
