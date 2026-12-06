using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CourseInstructorResponsibilityTests
{
    [Theory]
    [InlineData("lead_instructor", true)]
    [InlineData("co_instructor", true)]
    [InlineData("teaching_assistant", true)]
    [InlineData("academic_reviewer", false)]
    [InlineData("department_head", false)]
    [InlineData("student", false)]
    public void ResponsibilityAllowlistRejectsUnsupportedValues(string responsibility, bool expected) =>
        Assert.Equal(expected, IdentityStore.IsAllowedInstructorResponsibility(responsibility));

    [Theory]
    [InlineData("teaching_assistant", "teaching_assistant", true)]
    [InlineData("teaching_assistant", "lead_instructor", false)]
    [InlineData("teaching_assistant", "co_instructor", false)]
    [InlineData("teacher", "lead_instructor", true)]
    [InlineData("teacher", "co_instructor", true)]
    [InlineData("trainer", "lead_instructor", true)]
    [InlineData("lecturer", "co_instructor", true)]
    [InlineData("lecturer", "teaching_assistant", false)]
    [InlineData("academic_reviewer", "academic_reviewer", false)]
    [InlineData("department_head", "lead_instructor", false)]
    public void EducatorRoleMustMatchCourseResponsibility(
        string educatorRole, string responsibility, bool expected) =>
        Assert.Equal(expected,
            IdentityStore.IsEducatorRoleCompatibleWithResponsibility(educatorRole, responsibility));
}
