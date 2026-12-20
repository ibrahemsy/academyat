using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class IdentityInputValidationTests
{
    private static IdentityStore CreateStore() =>
        new(new ConfigurationBuilder().Build(), NullLogger<IdentityStore>.Instance);

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    public async Task Registration_rejects_blank_email_before_database_access(string email)
    {
        await using var store = CreateStore();
        var result = await store.RegisterAsync(email, "A-long-enough-password!", CancellationToken.None);

        Assert.Null(result.User);
        Assert.Equal("invalid_email", result.Error);
    }

    [Theory]
    [InlineData("student @example.org")]
    [InlineData("student@@example.org")]
    [InlineData("student@example")]
    public async Task Registration_rejects_malformed_email_before_database_access(string email)
    {
        await using var store = CreateStore();
        var result = await store.RegisterAsync(email, "A-long-enough-password!", CancellationToken.None);

        Assert.Null(result.User);
        Assert.Equal("invalid_email", result.Error);
    }

    [Theory]
    [InlineData("student @example.org")]
    [InlineData("student@@example.org")]
    [InlineData("student@example")]
    public async Task Academy_registration_rejects_malformed_email_before_database_access(string email)
    {
        await using var store = CreateStore();
        var result = await store.RegisterForAcademyAsync(
            email, "A-long-enough-password!", "academy", "Test Student", CancellationToken.None);

        Assert.Null(result.User);
        Assert.Equal("invalid_email", result.Error);
    }

    [Theory]
    [InlineData("student @example.org")]
    [InlineData("student@@example.org")]
    [InlineData("student@example")]
    public async Task Administrative_user_creation_rejects_malformed_email_before_database_access(string email)
    {
        await using var store = CreateStore();
        var result = await store.CreateUserForAcademyAsync(
            email, "A-long-enough-password!", "academy", "student", "active", CancellationToken.None);

        Assert.Null(result.User);
        Assert.Equal("invalid_email", result.Error);
    }

    [Fact]
    public async Task Registration_rejects_null_password_without_throwing()
    {
        await using var store = CreateStore();
        var result = await store.RegisterAsync("student@example.org", null!, CancellationToken.None);

        Assert.Null(result.User);
        Assert.Equal("password_policy", result.Error);
    }

    [Fact]
    public async Task Login_rejects_missing_credentials_without_database_access()
    {
        await using var store = CreateStore();
        var result = await store.ValidateCredentialsAsync("", null!, CancellationToken.None);

        Assert.Null(result.User);
        Assert.Equal("invalid_credentials", result.Error);
    }

    [Theory]
    [InlineData("student @example.org")]
    [InlineData("student@@example.org")]
    [InlineData("student@example")]
    public async Task Login_rejects_malformed_email_before_database_access(string email)
    {
        await using var store = CreateStore();
        var result = await store.ValidateCredentialsAsync(
            email, "A-long-enough-password!", CancellationToken.None);

        Assert.Null(result.User);
        Assert.Equal("invalid_credentials", result.Error);
    }

    [Fact]
    public async Task Login_rejects_oversized_password_before_database_access()
    {
        await using var store = CreateStore();
        var result = await store.ValidateCredentialsAsync(
            "student@example.org", new string('x', 257), CancellationToken.None);

        Assert.Null(result.User);
        Assert.Equal("invalid_credentials", result.Error);
    }

    [Fact]
    public async Task Academy_registration_rejects_oversized_password_before_database_access()
    {
        await using var store = CreateStore();
        var result = await store.RegisterForAcademyAsync(
            "student@example.org", new string('x', 257), "academy", "Test Student", CancellationToken.None);

        Assert.Null(result.User);
        Assert.Null(result.MembershipStatus);
        Assert.Equal("password_policy", result.Error);
    }

    [Fact]
    public async Task Password_change_requires_current_password_before_database_access()
    {
        await using var store = CreateStore();
        var result = await store.ChangePasswordAsync(Guid.NewGuid(), "", "A-new-long-password!", CancellationToken.None);

        Assert.Equal("current_password_required", result);
    }

    [Fact]
    public async Task Academy_registration_validates_academy_identifier_before_database_access()
    {
        await using var store = CreateStore();
        var result = await store.RegisterForAcademyAsync(
            "student@example.org", "A-long-enough-password!", " ", "Test Student", CancellationToken.None);

        Assert.Null(result.User);
        Assert.Equal("invalid_academy", result.Error);
    }

    [Fact]
    public async Task Administrative_user_creation_validates_role_and_identity_input_safely()
    {
        await using var store = CreateStore();
        var result = await store.CreateUserForAcademyAsync(
            "student@example.org", null!, "academy", "student", "active", CancellationToken.None);

        Assert.Null(result.User);
        Assert.Equal("password_policy", result.Error);
    }
    [Theory]
    [InlineData("student@example.org")]
    [InlineData("teacher.name+academy@example.co.uk")]
    [InlineData("  student@example.org  ")]
    public void Membership_email_policy_accepts_valid_addresses(string email)
    {
        Assert.True(MembershipEmailPolicy.IsValid(email));
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("   ")]
    [InlineData("student")]
    [InlineData("student@@example.org")]
    [InlineData("student @example.org")]
    [InlineData("student@example")]
    public void Membership_email_policy_rejects_invalid_addresses(string? email)
    {
        Assert.False(MembershipEmailPolicy.IsValid(email));
    }

    [Fact]
    public void Membership_email_policy_rejects_addresses_over_254_characters()
    {
        var email = new string('a', 243) + "@example.org";
        Assert.False(MembershipEmailPolicy.IsValid(email));
    }

    [Theory]
    [InlineData("")]
    [InlineData("not-an-email")]
    [InlineData("instructor @example.org")]
    public async Task Instructor_assignment_rejects_invalid_email_before_database_access(string email)
    {
        await using var store = CreateStore();
        var result = await store.AssignCourseInstructorAsync(
            "academy", "course", email, Guid.NewGuid(), CancellationToken.None);

        Assert.Equal("invalid_instructor_email", result);
    }

    [Fact]
    public async Task Certificate_issuance_rejects_missing_identity_before_database_access()
    {
        await using var store = CreateStore();
        var result = await store.IssueCertificateAsync(
            Guid.Empty, Guid.NewGuid(), "academy", "course",
            new[] { ("level-1", "lesson-1") }, CancellationToken.None);

        Assert.Null(result.Certificate);
        Assert.Equal("invalid_certificate_identity", result.Error);
    }

    [Theory]
    [InlineData(0, 0, 1, 50, "{}")]
    [InlineData(1, -1, 1, 50, "{}")]
    [InlineData(1, 2, 1, 50, "{}")]
    [InlineData(1, 1, 1, 101, "{}")]
    [InlineData(1, 1, 1, 50, "[]")]
    [InlineData(1, 1, 1, 50, "not-json")]
    public async Task Assessment_submission_rejects_invalid_grade_before_database_access(
        int version, decimal score, decimal maxScore, decimal threshold, string answers)
    {
        await using var store = CreateStore();
        var grade = new AssessmentGrade(version, score, maxScore, false, threshold, answers);

        await Assert.ThrowsAsync<ArgumentException>(() => store.RecordAssessmentAttemptAsync(
            Guid.NewGuid(), Guid.NewGuid(), "academy", "course", "assessment", grade,
            CancellationToken.None));
    }

    [Fact]
    public async Task Assessment_submission_rejects_missing_identity_before_database_access()
    {
        await using var store = CreateStore();
        var grade = new AssessmentGrade(1, 0m, 1m, false, 50m, "{}");
        await Assert.ThrowsAsync<ArgumentException>(() => store.RecordAssessmentAttemptAsync(
            Guid.Empty, Guid.NewGuid(), "academy", "course", "assessment", grade,
            CancellationToken.None));
    }

    [Theory]
    [InlineData("", "course", "instructor@example.org")]
    [InlineData("academy", " ", "instructor@example.org")]
    [InlineData("academy", "course", "invalid-email")]
    public async Task Instructor_assignment_rejects_invalid_identity_before_database_access(
        string academyId, string courseId, string email)
    {
        await using var store = CreateStore();
        var result = await store.AssignCourseInstructorAsync(
            academyId, courseId, email, Guid.NewGuid(), CancellationToken.None);

        Assert.Equal(
            MembershipEmailPolicy.IsValid(email) ? "invalid_assignment_identity" : "invalid_instructor_email",
            result);
    }

    [Fact]
    public async Task Instructor_assignment_rejects_empty_actor_identity_before_database_access()
    {
        await using var store = CreateStore();
        var result = await store.AssignCourseInstructorAsync(
            "academy", "course", "instructor@example.org", Guid.Empty, CancellationToken.None);

        Assert.Equal("invalid_assignment_identity", result);
    }

    [Fact]
    public async Task Instructor_unassignment_rejects_invalid_identity_before_database_access()
    {
        await using var store = CreateStore();
        var result = await store.UnassignCourseInstructorAsync(
            "academy", "course", "bad email", CancellationToken.None);

        Assert.Equal("invalid_instructor_email", result);
    }

    [Theory]
    [InlineData(" ", "lesson-1")]
    [InlineData("level-1", "")]
    public async Task Certificate_issuance_rejects_blank_required_lesson_identity_before_database_access(
        string levelId, string lessonId)
    {
        await using var store = CreateStore();
        var result = await store.IssueCertificateAsync(
            Guid.NewGuid(), Guid.NewGuid(), "academy", "course",
            new[] { (LevelId: levelId, LessonId: lessonId) }, CancellationToken.None);

        Assert.Null(result.Certificate);
        Assert.Equal("course_has_invalid_published_lessons", result.Error);
    }

    [Fact]
    public async Task Certificate_issuance_rejects_duplicate_required_lessons_before_database_access()
    {
        await using var store = CreateStore();
        var requiredLessons = new[]
        {
            (LevelId: "level-1", LessonId: "lesson-1"),
            (LevelId: "level-1", LessonId: "lesson-1")
        };

        var result = await store.IssueCertificateAsync(
            Guid.NewGuid(), Guid.NewGuid(), "academy", "course",
            requiredLessons, CancellationToken.None);

        Assert.Null(result.Certificate);
        Assert.Equal("course_has_duplicate_published_lessons", result.Error);
    }

    [Theory]
    [InlineData("../academy", "course")]
    [InlineData(" ", "course")]
    [InlineData("academy", "")]
    public async Task Enrollment_rejects_invalid_identity_before_database_access(
        string academyId, string courseId)
    {
        await using var store = CreateStore();
        var result = await store.CreateEnrollmentAsync(
            Guid.NewGuid(), academyId, courseId, CancellationToken.None);

        Assert.Null(result.EnrollmentId);
        Assert.Equal("invalid_enrollment_identity", result.Error);
    }

    [Fact]
    public async Task Enrollment_rejects_empty_user_identity_before_database_access()
    {
        await using var store = CreateStore();
        var result = await store.CreateEnrollmentAsync(
            Guid.Empty, "academy", "course", CancellationToken.None);

        Assert.Null(result.EnrollmentId);
        Assert.Equal("invalid_enrollment_identity", result.Error);
    }

    [Fact]
    public async Task Lesson_progress_rejects_missing_identity_before_database_access()
    {
        await using var store = CreateStore();
        var result = await store.SaveLessonProgressAsync(
            Guid.Empty, Guid.NewGuid(), "academy", "course", "level", "lesson",
            "in_progress", 25m, 30, CancellationToken.None);

        Assert.Equal("invalid_progress_identity", result);
    }

}
