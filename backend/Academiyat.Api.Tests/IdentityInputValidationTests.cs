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

    [Fact]
    public async Task Password_change_requires_current_password_before_database_access()
    {
        await using var store = CreateStore();
        var result = await store.ChangePasswordAsync(Guid.NewGuid(), "", "A-new-long-password!", CancellationToken.None);

        Assert.Equal("current_password_required", result);
    }

    [Fact]
    public async Task Course_instructor_assignment_reports_database_unavailable_without_configuration()
    {
        await using var store = CreateStore();
        var result = await store.AssignCourseInstructorAsync(
            "academy", "course", "instructor@example.org", Guid.NewGuid(), CancellationToken.None);

        Assert.Equal("database_unavailable", result);
    }

    [Fact]
    public async Task Academy_membership_update_reports_database_unavailable_without_configuration()
    {
        await using var store = CreateStore();
        var result = await store.AddMembershipAsync(
            "academy", "member@example.org", "student", "active",
            CancellationToken.None, Guid.NewGuid());

        Assert.Equal("database_unavailable", result);
    }

    [Fact]
    public async Task Academy_registration_validates_academy_identifier_before_database_access()
    {
        await using var store = CreateStore();
        var result = await store.RegisterForAcademyAsync(
            "student@example.org", "A-long-enough-password!", " ", CancellationToken.None);

        Assert.Null(result.User);
        Assert.Equal("invalid_academy", result.Error);
    }

    [Theory]
    [InlineData("student")]
    [InlineData("instructor")]
    [InlineData("academy_admin")]
    public void Membership_directory_accepts_only_supported_roles(string role)
    {
        var error = IdentityStore.ValidateMembershipDirectoryQuery(
            search: null, role, status: null, page: 1, pageSize: 25);

        Assert.Null(error);
    }

    [Theory]
    [InlineData("super_admin")]
    [InlineData("owner")]
    public void Membership_directory_rejects_unsupported_roles(string role)
    {
        var error = IdentityStore.ValidateMembershipDirectoryQuery(
            search: null, role, status: null, page: 1, pageSize: 25);

        Assert.Equal("invalid_role", error);
    }

    [Theory]
    [InlineData("pending")]
    [InlineData("active")]
    [InlineData("suspended")]
    [InlineData("revoked")]
    public void Membership_directory_accepts_supported_statuses(string status)
    {
        var error = IdentityStore.ValidateMembershipDirectoryQuery(
            search: null, role: null, status, page: 1, pageSize: 25);

        Assert.Null(error);
    }

    [Fact]
    public void Membership_directory_rejects_invalid_role_before_database_access()
    {
        var error = IdentityStore.ValidateMembershipDirectoryQuery(
            search: "person@example.org", role: "super_admin", status: "active", page: 1, pageSize: 25);

        Assert.Equal("invalid_role", error);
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
}
