using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CertificateIssuanceTests
{
    [Fact]
    public async Task Certificate_is_not_issued_for_a_course_without_published_lessons()
    {
        await using var store = CreateStore();

        var (certificate, error) = await store.IssueCertificateAsync(
            Guid.NewGuid(), Guid.NewGuid(), "academy", "course",
            Array.Empty<(string LevelId, string LessonId)>(), CancellationToken.None);

        Assert.Null(certificate);
        Assert.Equal("course_has_no_published_lessons", error);
    }

    [Fact]
    public async Task Certificate_issuance_requires_the_identity_database()
    {
        await using var store = CreateStore();

        var (certificate, error) = await store.IssueCertificateAsync(
            Guid.NewGuid(), Guid.NewGuid(), "academy", "course",
            new[] { (LevelId: "level-1", LessonId: "lesson-1") }, CancellationToken.None);

        Assert.Null(certificate);
        Assert.Equal("database_unavailable", error);
    }

    private static IdentityStore CreateStore() =>
        new(new ConfigurationBuilder().Build(), NullLogger<IdentityStore>.Instance);
}
