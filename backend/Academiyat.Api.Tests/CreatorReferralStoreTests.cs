using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CreatorReferralStoreTests
{
    [Theory]
    [InlineData("0123456789abcdef0123456789abcdef", true)]
    [InlineData("ABCDEF0123456789ABCDEF0123456789", true)]
    [InlineData("short", false)]
    [InlineData("0123456789abcdef0123456789abcdeg", false)]
    [InlineData("../0123456789abcdef0123456789abcd", false)]
    [InlineData("", false)]
    public void IsValidReferralCode_RequiresThirtyTwoHexCharacters(string code, bool expected)
    {
        Assert.Equal(expected, CreatorReferralStore.IsValidReferralCode(code));
    }

    [Fact]
    public void TryNormalizeLandingPath_UsesCreatorProfileByDefault()
    {
        Assert.True(CreatorReferralStore.TryNormalizeLandingPath(
            null, "teacher-one", out var path));
        Assert.Equal("/creator/teacher-one", path);
    }

    [Theory]
    [InlineData("/creator/teacher-one")]
    [InlineData("/creator/teacher-one/courses")]
    public void TryNormalizeLandingPath_AcceptsOnlyOwnProfileAndCoursesRoutes(string input)
    {
        Assert.True(CreatorReferralStore.TryNormalizeLandingPath(
            input, "teacher-one", out var path));
        Assert.Equal(input, path);
    }

    [Theory]
    [InlineData("https://evil.example/")]
    [InlineData("//evil.example/path")]
    [InlineData("/creator/../admin")]
    [InlineData("/creator/%2e%2e/admin")]
    [InlineData("/creator/%252e%252e/admin")]
    [InlineData("/creator/teacher%5cone")]
    [InlineData("/creator/teacher-one?next=https://evil.example")]
    [InlineData("/creator/teacher-one#fragment")]
    [InlineData("/creator\\teacher-one")]
    [InlineData("javascript:alert(1)")]
    [InlineData("/creator/another-teacher")]
    [InlineData("/creator/teacher-one/admin")]
    [InlineData("/creator/teacher-one//courses")]
    [InlineData("/creator/teacher-one/")]
    public void TryNormalizeLandingPath_RejectsExternalEncodedOrUnrelatedPaths(string input)
    {
        Assert.False(CreatorReferralStore.TryNormalizeLandingPath(
            input, "teacher-one", out _));
    }

    [Fact]
    public async Task ReferralOperationsFailClosedWithoutDatabaseConfiguration()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new CreatorReferralStore(configuration);

        Assert.False(store.IsAvailable);
        Assert.Empty(await store.ListAsync(Guid.NewGuid(), CancellationToken.None));

        var (_, createError) = await store.CreateAsync(
            Guid.NewGuid(), null, CancellationToken.None);
        Assert.Equal("database_unavailable", createError);

        Assert.Equal("database_unavailable", await store.UpdateStatusAsync(
            Guid.NewGuid(), Guid.NewGuid(), "paused", CancellationToken.None));
        Assert.Equal("database_unavailable", await store.AttributeFirstTouchAsync(
            Guid.NewGuid(), "0123456789abcdef0123456789abcdef", CancellationToken.None));
    }
}
