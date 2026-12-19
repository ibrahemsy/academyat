using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class InstructorLearnerProgressTests
{
    [Fact]
    public async Task Learner_roster_returns_empty_when_identity_database_is_not_configured()
    {
        await using var store = CreateStore();

        var learners = await store.ListCourseLearnerProgressAsync(
            Guid.NewGuid(), "academy", "course", CancellationToken.None);

        Assert.Empty(learners);
    }

    [Fact]
    public void Learner_progress_record_keeps_assessment_and_certificate_metrics_together()
    {
        var learner = new CourseLearnerProgressRecord(
            Guid.NewGuid(),
            Guid.NewGuid(),
            "student@example.test",
            "active",
            DateTimeOffset.Parse("2026-12-01T10:00:00Z"),
            8,
            3,
            37.5m,
            DateTimeOffset.Parse("2026-12-04T10:00:00Z"),
            2,
            82.5m,
            false);

        Assert.Equal(8L, learner.TrackedLessons);
        Assert.Equal(3L, learner.CompletedLessons);
        Assert.Equal(37.5m, learner.AverageProgressPercent);
        Assert.Equal(2L, learner.AssessmentAttempts);
        Assert.Equal(82.5m, learner.AverageAssessmentScore);
        Assert.False(learner.HasIssuedCertificate);
    }

    private static IdentityStore CreateStore() =>
        new(new ConfigurationBuilder().Build(), NullLogger<IdentityStore>.Instance);
}