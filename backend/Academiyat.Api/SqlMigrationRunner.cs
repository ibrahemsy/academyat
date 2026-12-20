using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using Npgsql;

namespace Academiyat.Api;

public sealed record SqlMigration(
    string Version,
    string FilePath,
    string ChecksumSha256,
    string Sql);

public static partial class SqlMigrationCatalog
{
    private static readonly Regex MigrationName = new(
        @"^\d{8}_[a-z0-9][a-z0-9_-]*$",
        RegexOptions.CultureInvariant | RegexOptions.Compiled);

    public static IReadOnlyList<SqlMigration> Discover(string directory)
    {
        if (!Directory.Exists(directory))
            throw new DirectoryNotFoundException(
                $"SQL migrations directory was not found: {directory}");

        var migrations = new List<SqlMigration>();
        // The checkout foundation creates marketplace_course_orders and its
        // dependent tables. Its filename sorts after checkout_* on the same
        // date, so enforce this prerequisite without renaming an applied
        // migration (migration versions are immutable once deployed).
        var migrationFiles = Directory.EnumerateFiles(directory, "*.sql")
            .OrderBy(path => Path.GetFileName(path), Comparer<string>.Create((left, right) =>
            {
                var leftIsFoundation = string.Equals(
                    Path.GetFileNameWithoutExtension(left),
                    "20261212_course_checkout_foundation",
                    StringComparison.Ordinal);
                var rightIsFoundation = string.Equals(
                    Path.GetFileNameWithoutExtension(right),
                    "20261212_course_checkout_foundation",
                    StringComparison.Ordinal);
                if (leftIsFoundation != rightIsFoundation)
                    return leftIsFoundation ? -1 : 1;
                return StringComparer.Ordinal.Compare(left, right);
            }));

        foreach (var filePath in migrationFiles)
        {
            var fileName = Path.GetFileNameWithoutExtension(filePath);
            if (fileName.StartsWith("verify_", StringComparison.OrdinalIgnoreCase))
                continue;

            if (!MigrationName.IsMatch(fileName))
                throw new InvalidOperationException(
                    $"SQL file '{Path.GetFileName(filePath)}' does not follow the migration naming convention yyyyMMdd_description.sql.");

            var sql = File.ReadAllText(filePath, Encoding.UTF8)
                .Replace("\r\n", "\n", StringComparison.Ordinal)
                .Replace("\r", "\n", StringComparison.Ordinal);
            if (string.IsNullOrWhiteSpace(sql))
                throw new InvalidOperationException(
                    $"SQL migration '{Path.GetFileName(filePath)}' is empty.");

            var transactionBoundaries = Regex.Matches(
                sql, @"(?im)^\s*(?:BEGIN|COMMIT)\s*;");
            // Require the transaction to wrap the entire file. In multiline
            // mode, a line-anchored COMMIT check alone would also accept SQL
            // statements appended after COMMIT on later lines.
            if (!Regex.IsMatch(
                    sql,
                    @"\A(?:(?:\s+)|(?:--[^\r\n]*(?:\r?\n|\z))|(?:/\*[\s\S]*?\*/))*BEGIN\s*;",
                    RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)
                || !Regex.IsMatch(sql, @"COMMIT\s*;\s*\z", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)
                || transactionBoundaries.Count != 2)
            {
                throw new InvalidOperationException(
                    $"SQL migration '{Path.GetFileName(filePath)}' must contain exactly one BEGIN; and one final COMMIT;.");
            }

            var checksum = Convert.ToHexString(
                SHA256.HashData(Encoding.UTF8.GetBytes(sql)));

            migrations.Add(new SqlMigration(fileName, filePath, checksum, sql));
        }

        return migrations;
    }
}

public static class SqlMigrationRunner
{
    // A stable, application-specific PostgreSQL advisory-lock key.
    internal const long AdvisoryLockKey = 6_541_903_817_221_045_117L;

    public static async Task ApplyAsync(
        NpgsqlConnection connection,
        string migrationsDirectory,
        ILogger logger,
        CancellationToken cancellationToken = default)
    {
        ArgumentNullException.ThrowIfNull(connection);
        ArgumentNullException.ThrowIfNull(logger);

        await using (var acquireLock = new NpgsqlCommand(
            "SELECT pg_advisory_lock(@lock_key);", connection))
        {
            acquireLock.Parameters.AddWithValue("lock_key", AdvisoryLockKey);
            await acquireLock.ExecuteNonQueryAsync(cancellationToken);
        }

        try
        {
            await using (var createHistory = new NpgsqlCommand("""
                CREATE TABLE IF NOT EXISTS public.academiyat_schema_migrations (
                    version text PRIMARY KEY,
                    checksum_sha256 varchar(64) NOT NULL,
                    applied_at timestamptz NOT NULL DEFAULT now()
                );
                """, connection))
            {
                await createHistory.ExecuteNonQueryAsync(cancellationToken);
            }

            var migrations = SqlMigrationCatalog.Discover(migrationsDirectory);
            foreach (var migration in migrations)
            {
                cancellationToken.ThrowIfCancellationRequested();

                string? appliedChecksum;
                await using (var check = new NpgsqlCommand("""
                    SELECT checksum_sha256
                    FROM public.academiyat_schema_migrations
                    WHERE version = @version;
                    """, connection))
                {
                    check.Parameters.AddWithValue("version", migration.Version);
                    var result = await check.ExecuteScalarAsync(cancellationToken);
                    appliedChecksum = result is null || result is DBNull ? null : (string)result;
                }

                if (appliedChecksum is not null)
                {
                    if (!string.Equals(
                        appliedChecksum.Trim(),
                        migration.ChecksumSha256,
                        StringComparison.Ordinal))
                    {
                        throw new InvalidOperationException(
                            $"Applied migration '{migration.Version}' has changed. Add a new migration instead of editing an applied SQL file.");
                    }

                    continue;
                }

                logger.LogInformation("Applying database migration {MigrationVersion}", migration.Version);
                try
                {
                    // Migration scripts own their BEGIN/COMMIT boundaries. The advisory
                    // lock serializes runners, and the history row is written only after
                    // the script has completed successfully.
                    await using (var apply = new NpgsqlCommand(migration.Sql, connection))
                    {
                        apply.CommandTimeout = 180;
                        await apply.ExecuteNonQueryAsync(cancellationToken);
                    }

                    await using var record = new NpgsqlCommand("""
                        INSERT INTO public.academiyat_schema_migrations
                            (version, checksum_sha256)
                        VALUES (@version, @checksum);
                        """, connection);
                    record.Parameters.AddWithValue("version", migration.Version);
                    record.Parameters.AddWithValue("checksum", migration.ChecksumSha256);
                    await record.ExecuteNonQueryAsync(cancellationToken);

                    logger.LogInformation("Applied database migration {MigrationVersion}", migration.Version);
                }
                catch (Exception exception)
                {
                    // If the script failed before COMMIT, clear PostgreSQL's failed
                    // transaction state. If it committed but recording failed, the
                    // migration's idempotent DDL allows a safe retry on next startup.
                    try
                    {
                        await using var rollback = new NpgsqlCommand("ROLLBACK;", connection);
                        await rollback.ExecuteNonQueryAsync(CancellationToken.None);
                    }
                    catch (NpgsqlException)
                    {
                        // Preserve the original migration exception.
                    }

                    logger.LogError(exception, "Database migration {MigrationVersion} failed", migration.Version);
                    throw;
                }
            }
        }
        finally
        {
            try
            {
                await using var releaseLock = new NpgsqlCommand(
                    "SELECT pg_advisory_unlock(@lock_key);", connection);
                releaseLock.Parameters.AddWithValue("lock_key", AdvisoryLockKey);
                await releaseLock.ExecuteNonQueryAsync(CancellationToken.None);
            }
            catch (NpgsqlException exception)
            {
                // Disposing a broken PostgreSQL connection releases session locks.
                logger.LogWarning(exception, "Could not explicitly release the SQL migration lock");
            }
        }
    }
}
