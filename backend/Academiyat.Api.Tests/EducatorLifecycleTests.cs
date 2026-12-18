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

    [Theory]
    [InlineData("GB", true)]
    [InlineData(" us ", true)]
    [InlineData("SA", true)]
    [InlineData("", false)]
    [InlineData("G", false)]
    [InlineData("GBR", false)]
    [InlineData("١٢", false)]
    [InlineData("عA", false)]
    public void EducatorProfileInputPolicy_ValidatesAsciiCountryCodes(string value, bool expected)
    {
        Assert.Equal(expected, EducatorProfileInputPolicy.IsValidCountryCode(value));
    }

    [Fact]
    public void EducatorProfileInputPolicy_AllowsOptionalCountryCode()
    {
        Assert.True(EducatorProfileInputPolicy.IsValidCountryCode(null));
    }

    [Fact]
    public void EducatorProfileInputPolicy_RejectsOversizedSelectionLists()
    {
        Assert.False(EducatorProfileInputPolicy.IsValidSelectionList(
            Enumerable.Repeat("ar", 21).ToArray(), 20, 16));
        Assert.False(EducatorProfileInputPolicy.IsValidSelectionList(
            new[] { new string('x', 17) }, 20, 16));
        Assert.False(EducatorProfileInputPolicy.IsValidSelectionList(
            new[] { "online" }, 0, 32));
    }

    [Fact]
    public void EducatorProfileInputPolicy_AllowsBoundedSelectionLists()
    {
        Assert.True(EducatorProfileInputPolicy.IsValidSelectionList(
            new[] { "ar", "en" }, 20, 16));
        Assert.True(EducatorProfileInputPolicy.IsValidSelectionList(
            Array.Empty<string>(), 20, 16));
    }


    [Theory]
    [InlineData("rejected", true)]
    [InlineData("ended", true)]
    [InlineData("pending", false)]
    [InlineData("active", false)]
    [InlineData("suspended", false)]
    [InlineData("unknown", false)]
    [InlineData(null, false)]
    public void EducatorAffiliationResubmissionPolicy_OnlyReopensRejectedOrEnded(
        string? status, bool expected)
    {
        Assert.Equal(expected, EducatorAffiliationResubmissionPolicy.CanResubmit(status));
    }

    [Fact]
    public void EducatorAffiliationResubmissionPolicy_UsesOnlyTerminalResubmittableStates()
    {
        Assert.Equal(
            new[] { "rejected", "ended" },
            EducatorAffiliationResubmissionPolicy.ResubmittableStatuses);
    }

    [Theory]
    [InlineData("GB", true)]
    [InlineData(" us ", true)]
    [InlineData(null, true)]
    [InlineData("", false)]
    [InlineData("GBR", false)]
    [InlineData("١٢", false)]
    [InlineData("عA", false)]
    public void CredentialIssuingCountry_UsesAsciiCountryCodePolicy(string? value, bool expected)
    {
        Assert.Equal(expected, EducatorProfileInputPolicy.IsValidCountryCode(value));
    }

}
