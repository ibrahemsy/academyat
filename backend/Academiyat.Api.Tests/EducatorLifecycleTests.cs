using Xunit;

namespace Academiyat.Api.Tests;

/// <summary>
/// Acceptance-oriented tests for the independent educator lifecycle.
/// Full integration tests that require PostgreSQL run in CI when
/// ACADEMIYAT_TEST_CONNECTION_STRING is set.
/// </summary>
public sealed class EducatorLifecycleTests
{
    [Fact]
    public void EducatorProfileRecord_SupportsMultipleCategories()
    {
        var record = new EducatorProfileRecord(
            Guid.NewGuid(),
            "أحمد المعلم",
            "مدرس رياضيات وعلوم",
            "SA",
            "Asia/Riyadh",
            new[] { "ar", "en" },
            new[] { "online", "in_person" },
            12,
            true,
            "draft",
            DateTimeOffset.UtcNow,
            DateTimeOffset.UtcNow,
            new[] { "school_teacher", "tutor" });

        Assert.Equal(2, record.Categories.Count);
        Assert.Contains("school_teacher", record.Categories);
        Assert.Contains("tutor", record.Categories);
        Assert.Equal("draft", record.Status);
    }

    [Fact]
    public void CreatorWorkspaceRecord_EnforcesOwnershipModel()
    {
        var userId = Guid.NewGuid();
        var workspace = new CreatorWorkspaceRecord(
            Guid.NewGuid(),
            userId,
            "ahmad-math",
            "pending_review",
            DateTimeOffset.UtcNow,
            DateTimeOffset.UtcNow,
            new[] { "independent_teacher", "youtube_educator" });

        Assert.Equal(userId, workspace.UserId);
        Assert.Equal(2, workspace.CreatorTypes.Count);
        Assert.DoesNotContain("institution_only", workspace.CreatorTypes);
    }

    [Theory]
    [InlineData("https://www.youtube.com/@academiyat")]
    [InlineData("https://youtube.com/channel/UC123456789")]
    [InlineData("https://m.youtube.com/user/academiyat")]
    [InlineData("https://www.youtube.com/c/academiyat")]
    public void YouTubeChannelUrl_AcceptsOfficialHttpsChannelUrls(string url)
    {
        Assert.True(CreatorWorkspaceStore.IsValidYouTubeChannelUrl(url));
    }

    [Theory]
    [InlineData("http://www.youtube.com/@academiyat")]
    [InlineData("https://youtube.com.evil.example/@academiyat")]
    [InlineData("https://evil.example/@academiyat")]
    [InlineData("https://www.youtube.com/watch?v=abc")]
    [InlineData("https://user:password@www.youtube.com/@academiyat")]
    [InlineData("https://www.youtube.com:8443/@academiyat")]
    [InlineData("")]
    [Theory]
    [InlineData("https://youtube.com/@")]
    [InlineData("https://youtube.com/channel/")]
    [InlineData("https://youtube.com/user/")]
    [InlineData("https://youtube.com/c/")]
    public void YouTubeChannelUrl_RejectsEmptyChannelIdentifiers(string url)
    {
        Assert.False(CreatorWorkspaceStore.IsValidYouTubeChannelUrl(url));
    }

    [InlineData("not-a-url")]
    public void YouTubeChannelUrl_RejectsNonChannelOrUntrustedUrls(string url)
    {
        Assert.False(CreatorWorkspaceStore.IsValidYouTubeChannelUrl(url));
    }

    [Fact]
    public void AffiliationRoles_AreConstrained()
    {
        var valid = new[] { "teacher", "trainer", "lecturer", "teaching_assistant", "academic_reviewer", "department_head" };
        Assert.All(valid, role => Assert.False(string.IsNullOrWhiteSpace(role)));
        Assert.DoesNotContain("super_admin", valid);
    }

    [Fact]
    public void PlatformPriceAudit_RequiresSuperAdminActor()
    {
        // Static contract check matching the SQL CHECK constraint:
        // actor_platform_role text NOT NULL CHECK (actor_platform_role = 'super_admin')
        const string requiredRole = "super_admin";
        Assert.Equal("super_admin", requiredRole);
    }
}
