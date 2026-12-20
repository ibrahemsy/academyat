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
    public void Discover_AppliesCourseCheckoutFoundationBeforeSameDayDependentMigrations()
    {
        using var directory = new TemporaryDirectory();
        File.WriteAllText(
            Path.Combine(directory.Path, "20261212_checkout_cross_record_integrity.sql"),
            "BEGIN;\\nSELECT 2;\\nCOMMIT;");
        File.WriteAllText(
            Path.Combine(directory.Path, "20261212_course_checkout_foundation.sql"),
            "BEGIN;\\nSELECT 1;\\nCOMMIT;");

        var migrations = SqlMigrationCatalog.Discover(directory.Path);

        Assert.Collection(
            migrations,
            first => Assert.Equal("20261212_course_checkout_foundation", first.Version),
            second => Assert.Equal("20261212_checkout_cross_record_integrity", second.Version));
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
    public void Discover_AllowsLeadingLineAndBlockCommentsBeforeTransaction()
    {
        using var directory = new TemporaryDirectory();
        File.WriteAllText(
            Path.Combine(directory.Path, "20261206_leading_comments.sql"),
            "-- migration purpose\n/* tracked transaction */\nBEGIN;\nSELECT 1;\nCOMMIT;\n");

        var migration = Assert.Single(SqlMigrationCatalog.Discover(directory.Path));

        Assert.Equal("20261206_leading_comments", migration.Version);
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
    public void Discover_RejectsEmptyMigrationFiles()
    {
        using var directory = new TemporaryDirectory();
        File.WriteAllText(Path.Combine(directory.Path, "20261206_empty.sql"), "  ");

        Assert.Throws<InvalidOperationException>(
            () => SqlMigrationCatalog.Discover(directory.Path));
    }


    [Fact]
    public void Discover_NormalizesLineEndingsBeforeCalculatingChecksum()
    {
        using var directory = new TemporaryDirectory();
        var path = Path.Combine(directory.Path, "20261206_line_endings.sql");
        File.WriteAllText(path, "BEGIN;\r\nSELECT 1;\r\nCOMMIT;\r\n");

        var migration = Assert.Single(SqlMigrationCatalog.Discover(directory.Path));

        Assert.Equal("BEGIN;\nSELECT 1;\nCOMMIT;\n", migration.Sql);
        Assert.Equal(
            Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(
                System.Text.Encoding.UTF8.GetBytes(migration.Sql))),
            migration.ChecksumSha256);
    }

    [Fact]
    public void Discover_RejectsStatementsAfterCommit()
    {
        using var directory = new TemporaryDirectory();
        File.WriteAllText(
            Path.Combine(directory.Path, "20261206_after_commit.sql"),
            "BEGIN;\nSELECT 1;\nCOMMIT;\nSELECT 2;\n");

        Assert.Throws<InvalidOperationException>(
            () => SqlMigrationCatalog.Discover(directory.Path));
    }

    [Fact]
    public void Discover_RejectsMultipleTransactionBlocks()
    {
        using var directory = new TemporaryDirectory();
        File.WriteAllText(
            Path.Combine(directory.Path, "20261206_multiple_transactions.sql"),
            "BEGIN;\nSELECT 1;\nCOMMIT;\nBEGIN;\nSELECT 2;\nCOMMIT;\n");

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
