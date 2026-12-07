using System.Text;
using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class MarketplaceWebhookBodyTests
{
    [Fact]
    public async Task ReadBoundedWebhookBody_AcceptsBodyAtExactByteLimit()
    {
        await using var body = new MemoryStream(Encoding.UTF8.GetBytes("hello"));

        var result = await MarketplaceBillingEndpoints.ReadBoundedWebhookBodyAsync(
            body, contentLength: 5, maxBytes: 5, CancellationToken.None);

        Assert.Equal("hello", result);
    }

    [Fact]
    public async Task ReadBoundedWebhookBody_RejectsDeclaredLengthAboveLimitWithoutReading()
    {
        await using var body = new TrackingReadStream(Encoding.UTF8.GetBytes("hello"));

        var result = await MarketplaceBillingEndpoints.ReadBoundedWebhookBodyAsync(
            body, contentLength: 6, maxBytes: 5, CancellationToken.None);

        Assert.Null(result);
        Assert.Equal(0, body.ReadCalls);
    }

    [Fact]
    public async Task ReadBoundedWebhookBody_RejectsChunkedBodyThatExceedsLimit()
    {
        await using var body = new MemoryStream(Encoding.UTF8.GetBytes("hello!"));

        var result = await MarketplaceBillingEndpoints.ReadBoundedWebhookBodyAsync(
            body, contentLength: null, maxBytes: 5, CancellationToken.None);

        Assert.Null(result);
    }

    [Fact]
    public async Task ReadBoundedWebhookBody_RejectsInvalidUtf8()
    {
        await using var body = new MemoryStream(new byte[] { 0xC3, 0x28 });

        var result = await MarketplaceBillingEndpoints.ReadBoundedWebhookBodyAsync(
            body, contentLength: 2, maxBytes: 5, CancellationToken.None);

        Assert.Null(result);
    }

    [Fact]
    public async Task ReadBoundedWebhookBody_AcceptsMultiByteUtf8WithinByteLimit()
    {
        const string payload = "مرحبا";
        var bytes = Encoding.UTF8.GetBytes(payload);
        await using var body = new MemoryStream(bytes);

        var result = await MarketplaceBillingEndpoints.ReadBoundedWebhookBodyAsync(
            body, contentLength: bytes.Length, maxBytes: bytes.Length, CancellationToken.None);

        Assert.Equal(payload, result);
    }

    [Fact]
    public async Task ReadBoundedWebhookBody_AcceptsLargeConfiguredLimitWithoutIntegerOverflow()
    {
        await using var body = new MemoryStream(Encoding.UTF8.GetBytes("small"));

        var result = await MarketplaceBillingEndpoints.ReadBoundedWebhookBodyAsync(
            body, contentLength: 5, maxBytes: int.MaxValue, CancellationToken.None);

        Assert.Equal("small", result);
    }

    private sealed class TrackingReadStream(byte[] bytes) : MemoryStream(bytes)
    {
        public int ReadCalls { get; private set; }

        public override ValueTask<int> ReadAsync(
            Memory<byte> buffer, CancellationToken cancellationToken = default)
        {
            ReadCalls++;
            return base.ReadAsync(buffer, cancellationToken);
        }
    }
}
