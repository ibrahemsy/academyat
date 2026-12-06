using Xunit;
using Academiyat.Api;

namespace Academiyat.Api.Tests;

public sealed class SqlMigrationCatalogTests
{
    [Fact]
    public void Discover_ReturnsMigrationsInOrdinalOrder_AndSkipsVerificationScripts()
    {
        using var directory = new TemporaryDirectory();
        File.WriteAllText(Path.Combine(directory.Path, "20261207_second.sql"), "BEGIN;\nSELECT 2;\nCOMMIT;");
        File.WriteAllText(Path.Combine(directory.Path, "verify_educator_lifecycle.sql"), "SELECT 3;");
        File.WriteAllText(Path.Combine(directory.Path, "20261206_first.sql"), "BEGIN;\nSELECT 1;\nCOMMIT;");

        var migrations = SqlMigrationCatalog.Discover(directory.Path);

        Assert.Collection(
            migrations,
            first => Assert.Equal("20261206_first", first.Version),
            second => Assert.Equal("20261207_second", second.Version));
    }

    [Fact]
    public void Discover_CalculatesStableSha256Checksum()
    {
        using var directory = new TemporaryDirectory();
        const string sql = "BEGIN;\nSELECT 1;\nCOMMIT;";
        File.WriteAllText(Path.Combine(directory.Path, "20261206_initial.sql"), sql);

        var first = Assert.Single(SqlMigrationCatalog.Discover(directory.Path));
        var second = Assert.Single(SqlMigrationCatalog.Discover(directory.Path));

        Assert.Equal(first.ChecksumSha256, second.ChecksumSha256);
        Assert.Equal(64, first.ChecksumSha256.Length);
    }

    [Fact]
    public void Discover_RejectsSqlFilesThatDoNotFollowMigrationNamingConvention()
    {
        using var directory = new TemporaryDirectory();
        File.WriteAllText(Path.Combine(directory.Path, "one-off.sql"), "SELECT 1;");

        Assert.Throws<InvalidOperationException>(
            () => SqlMigrationCatalog.Discover(directory.Path));
    }

    [Fact]
    public void Discover_RejectsMigrationsWithoutExplicitTransactionBoundaries()
    {
        using var directory = new TemporaryDirectory();
        File.WriteAllText(Path.Combine(directory.Path, "20261206_nontransactional.sql"), "CREATE TABLE unsafe_table(id int);");

        Assert.Throws<InvalidOperationException>(
            () => SqlMigrationCatalog.Discover(directory.Path));
    }

    [Fact]
    public void RepositoryMigrations_AreDiscoverableAndIncludeCreatorLearningCollections()
    {
        var directory = Path.Combine(AppContext.BaseDirectory, "Migrations");
        var migrations = SqlMigrationCatalog.Discover(directory);

        Assert.NotEmpty(migrations);
        Assert.Contains(migrations, migration =>
            migration.Version == "20261206_z_creator_learning_collections");
        Assert.Contains(migrations, migration =>
            migration.Version == "20261206_zz_creator_drive_connections");
        Assert.Contains(migrations, migration =>
            migration.Version == "20261206_zzzz_creator_payout_reservation_indexes");
        Assert.Contains(migrations, migration =>
            migration.Version == "20261207_educator_profile_review_queue");
        Assert.Contains(migrations, migration =>
            migration.Version == "20261207_creator_course_market_prices");
        Assert.Contains(migrations, migration =>
            migration.Version == "20261207_creator_course_enrollments");
        Assert.Contains(migrations, migration =>
            migration.Version == "20261208_creator_course_lesson_progress");
        Assert.Contains(migrations, migration =>
            migration.Version == "20261209_creator_course_assessment_attempts");
        Assert.Contains(migrations, migration =>
            migration.Version == "20261210_creator_referral_attribution_indexes");
        var driveIndex = migrations.ToList().FindIndex(migration =>
            migration.Version == "20261206_zz_creator_drive_connections");
        var payoutIndex = migrations.ToList().FindIndex(migration =>
            migration.Version == "20261206_zzzz_creator_payout_reservation_indexes");
        Assert.True(payoutIndex > driveIndex);
        var referralIndex = migrations.ToList().FindIndex(migration =>
            migration.Version == "20261210_creator_referral_attribution_indexes");
        var assessmentIndex = migrations.ToList().FindIndex(migration =>
            migration.Version == "20261209_creator_course_assessment_attempts");
        Assert.True(referralIndex > assessmentIndex);
        Assert.Equal(
            migrations.Count,
            migrations.Select(migration => migration.Version).Distinct(StringComparer.Ordinal).Count());
    }

    [Fact]
    public void Discover_RejectsEmptyMigrationFiles()
    {
        using var directory = new TemporaryDirectory();
        File.WriteAllText(Path.Combine(directory.Path, "20261206_empty.sql"), "  ");

        Assert.Throws<InvalidOperationException>(
            () => SqlMigrationCatalog.Discover(directory.Path));
    }

    private sealed class TemporaryDirectory : IDisposable
    {
        public TemporaryDirectory()
        {
            Path = System.IO.Directory.CreateTempSubdirectory("academiyat-migrations-").FullName;
        }

        public string Path { get; }

        public void Dispose()
        {
            System.IO.Directory.Delete(Path, recursive: true);
        }
    }
}
