using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class LessonProgressValidationTests
{
    [Theory]
    [InlineData("paused")]
    [InlineData("")]
    public async Task Unknown_progress_states_are_rejected(string state)
    {
        await using var store = CreateStore();
        var error = await store.SaveLessonProgressAsync(
            Guid.NewGuid(), Guid.NewGuid(), "academy", "course", "level", "lesson",
            state, 25m, 10, CancellationToken.None);

        Assert.Equal("invalid_progress_state", error);
    }

    [Theory]
    [InlineData(-1, 0)]
    [InlineData(101, 0)]
    [InlineData(20, -1)]
    public async Task Out_of_range_progress_and_position_values_are_rejected(
        int progressPercent, int lastPositionSeconds)
    {
        await using var store = CreateStore();
        var error = await store.SaveLessonProgressAsync(
            Guid.NewGuid(), Guid.NewGuid(), "academy", "course", "level", "lesson",
            "in_progress", progressPercent, lastPositionSeconds, CancellationToken.None);

        Assert.Equal("invalid_progress_value", error);
    }

    [Fact]
    public async Task Completed_progress_requires_one_hundred_percent()
    {
        await using var store = CreateStore();
        var error = await store.SaveLessonProgressAsync(
            Guid.NewGuid(), Guid.NewGuid(), "academy", "course", "level", "lesson",
            "completed", 99m, 10, CancellationToken.None);

        Assert.Equal("invalid_progress_value", error);
    }

    [Theory]
    [InlineData("in_progress", 100, 10)]
    [InlineData("not_started", 1, 0)]
    [InlineData("not_started", 0, 5)]
    [InlineData("completed", 99, 10)]
    public async Task Progress_state_must_match_percentage_and_position(
        string state, int progressPercent, int lastPositionSeconds)
    {
        await using var store = CreateStore();
        var error = await store.SaveLessonProgressAsync(
            Guid.NewGuid(), Guid.NewGuid(), "academy", "course", "level", "lesson",
            state, progressPercent, lastPositionSeconds, CancellationToken.None);

        Assert.Equal("invalid_progress_value", error);
    }

    [Fact]
    public async Task Database_availability_is_false_without_a_connection_string()
    {
        await using var store = CreateStore();

        Assert.False(store.IsAvailable);
    }

    [Fact]
    public async Task Valid_progress_reports_database_unavailable_when_not_configured()
    {
        await using var store = CreateStore();
        var error = await store.SaveLessonProgressAsync(
            Guid.NewGuid(), Guid.NewGuid(), "academy", "course", "level", "lesson",
            "in_progress", 25m, 10, CancellationToken.None);

        Assert.Equal("database_unavailable", error);
    }

    private static IdentityStore CreateStore() =>
        new(new ConfigurationBuilder().Build(), NullLogger<IdentityStore>.Instance);
}
