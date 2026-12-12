using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Npgsql;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class ManualCourseCheckoutIntegrationTests
{
    [Fact]
    public async Task Manual_checkout_is_idempotent_and_approval_grants_enrollment_atomically()
    {
        var connectionString = Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING");
        if (string.IsNullOrWhiteSpace(connectionString))
            return; // Enabled when CI provides the isolated PostgreSQL test database.

        var academyId = $"checkout-test-{Guid.NewGuid():N}";
        var learnerId = Guid.NewGuid();
        var adminId = Guid.NewGuid();
        var courseId = $"course-{Guid.NewGuid():N}";
        var rejectedCourseId = $"course-{Guid.NewGuid():N}";
        var idempotencyKey = Guid.NewGuid().ToString("N");
        var configuration = new ConfigurationManager();
        configuration["ConnectionStrings:Academiyat"] = connectionString;

        await using var store = new IdentityStore(configuration, NullLogger<IdentityStore>.Instance);
        await store.InitializeAsync(configuration);

        await using var dataSource = NpgsqlDataSource.Create(connectionString);
        await using var connection = await dataSource.OpenConnectionAsync();
        try
        {
            await using (var seedUsers = new NpgsqlCommand("""
                INSERT INTO academy_users (id, email, normalized_email, password_hash)
                VALUES
                    (@learner, @learner_email, @learner_normalized, 'test-only-hash'),
                    (@admin, @admin_email, @admin_normalized, 'test-only-hash');
                """, connection))
            {
                seedUsers.Parameters.AddWithValue("learner", learnerId);
                seedUsers.Parameters.AddWithValue("learner_email", $"{learnerId:N}@checkout.test");
                seedUsers.Parameters.AddWithValue("learner_normalized", $"{learnerId:N}@CHECKOUT.TEST");
                seedUsers.Parameters.AddWithValue("admin", adminId);
                seedUsers.Parameters.AddWithValue("admin_email", $"{adminId:N}@checkout.test");
                seedUsers.Parameters.AddWithValue("admin_normalized", $"{adminId:N}@CHECKOUT.TEST");
                await seedUsers.ExecuteNonQueryAsync();
            }
            await using (var seedAcademy = new NpgsqlCommand("""
                INSERT INTO academies (id, display_name, status)
                VALUES (@academy, '{"en":"Checkout Integration Test"}'::jsonb, 'active');
                """, connection))
            {
                seedAcademy.Parameters.AddWithValue("academy", academyId);
                await seedAcademy.ExecuteNonQueryAsync();
            }
            await using (var seedMemberships = new NpgsqlCommand("""
                INSERT INTO academy_memberships (academy_id, user_id, role, status)
                VALUES
                    (@academy, @learner, 'student', 'active'),
                    (@academy, @admin, 'academy_admin', 'active');
                """, connection))
            {
                seedMemberships.Parameters.AddWithValue("academy", academyId);
                seedMemberships.Parameters.AddWithValue("learner", learnerId);
                seedMemberships.Parameters.AddWithValue("admin", adminId);
                await seedMemberships.ExecuteNonQueryAsync();
            }

            const string title = "{}";
            var snapshot = System.Text.Json.JsonSerializer.Serialize(new
            {
                courseId,
                title = new { en = "Integration course" },
                pricing = new { currencyCode = "USD", amountMinor = 2500, discountMinor = 500, totalMinor = 2000 }
            });

            var created = await store.CreateManualCourseOrderAsync(
                learnerId, academyId, courseId, "sham_cash", idempotencyKey,
                "USD", 2500, 500, title, snapshot, "transfer-reference-1", CancellationToken.None);
            Assert.Null(created.Error);
            Assert.NotNull(created.OrderId);
            Assert.Equal("pending_manual_review", created.Status);
            Assert.False(created.Replayed);

            var replay = await store.CreateManualCourseOrderAsync(
                learnerId, academyId, courseId, "sham_cash", idempotencyKey,
                "USD", 2500, 500, title, snapshot, "transfer-reference-1", CancellationToken.None);
            Assert.Null(replay.Error);
            Assert.Equal(created.OrderId, replay.OrderId);
            Assert.True(replay.Replayed);

            var conflictingReplay = await store.CreateManualCourseOrderAsync(
                learnerId, academyId, courseId, "sham_cash", idempotencyKey,
                "USD", 2600, 500, title, snapshot, "transfer-reference-1", CancellationToken.None);
            Assert.Equal("idempotency_key_conflict", conflictingReplay.Error);

            var approval = await store.ReviewManualCourseOrderAsync(
                created.OrderId!.Value, academyId, adminId, "approve", "Transfer independently verified.",
                CancellationToken.None);
            Assert.Null(approval);

            await using (var settled = new NpgsqlCommand("""
                SELECT o.status,
                       (SELECT count(*) FROM course_enrollments e
                        WHERE e.academy_id = o.academy_id AND e.course_id = @course
                          AND e.user_id = o.learner_user_id AND e.status = 'active'),
                       (SELECT count(*) FROM course_enrollment_payment_links l
                        JOIN marketplace_course_order_items i ON i.id = l.order_item_id
                        WHERE i.order_id = o.id)
                FROM marketplace_course_orders o WHERE o.id = @order;
                """, connection))
            {
                settled.Parameters.AddWithValue("course", courseId);
                settled.Parameters.AddWithValue("order", created.OrderId.Value);
                await using var reader = await settled.ExecuteReaderAsync();
                Assert.True(await reader.ReadAsync());
                Assert.Equal("paid", reader.GetString(0));
                Assert.Equal(1L, reader.GetInt64(1));
                Assert.Equal(1L, reader.GetInt64(2));
            }

            var rejectedSnapshot = System.Text.Json.JsonSerializer.Serialize(new
            {
                courseId = rejectedCourseId,
                title = new { en = "Rejected course" },
                pricing = new { currencyCode = "USD", amountMinor = 1000, discountMinor = 0, totalMinor = 1000 }
            });
            var rejected = await store.CreateManualCourseOrderAsync(
                learnerId, academyId, rejectedCourseId, "in_person", Guid.NewGuid().ToString("N"),
                "USD", 1000, 0, title, rejectedSnapshot, null, CancellationToken.None);
            Assert.Null(rejected.Error);
            var rejection = await store.ReviewManualCourseOrderAsync(
                rejected.OrderId!.Value, academyId, adminId, "reject", "Payment not received.",
                CancellationToken.None);
            Assert.Null(rejection);

            await using var rejectedStatus = new NpgsqlCommand(
                "SELECT status FROM marketplace_course_orders WHERE id = @order;", connection);
            rejectedStatus.Parameters.AddWithValue("order", rejected.OrderId.Value);
            Assert.Equal("failed", await rejectedStatus.ExecuteScalarAsync());
        }
        finally
        {
            await ExecuteCleanupAsync(connection,
                "DELETE FROM course_enrollment_payment_links WHERE enrollment_id IN (SELECT id FROM course_enrollments WHERE academy_id = @academy);",
                academyId, learnerId, adminId);
            await ExecuteCleanupAsync(connection,
                "DELETE FROM course_enrollments WHERE academy_id = @academy;",
                academyId, learnerId, adminId);
            await ExecuteCleanupAsync(connection,
                "DELETE FROM marketplace_course_payment_events WHERE order_id IN (SELECT id FROM marketplace_course_orders WHERE academy_id = @academy);",
                academyId, learnerId, adminId);
            await ExecuteCleanupAsync(connection,
                "DELETE FROM marketplace_course_manual_reviews WHERE order_id IN (SELECT id FROM marketplace_course_orders WHERE academy_id = @academy);",
                academyId, learnerId, adminId);
            await ExecuteCleanupAsync(connection,
                "DELETE FROM marketplace_course_order_items WHERE order_id IN (SELECT id FROM marketplace_course_orders WHERE academy_id = @academy);",
                academyId, learnerId, adminId);
            await ExecuteCleanupAsync(connection,
                "DELETE FROM marketplace_course_payment_attempts WHERE order_id IN (SELECT id FROM marketplace_course_orders WHERE academy_id = @academy);",
                academyId, learnerId, adminId);
            await ExecuteCleanupAsync(connection,
                "DELETE FROM marketplace_course_orders WHERE academy_id = @academy;",
                academyId, learnerId, adminId);
            await ExecuteCleanupAsync(connection,
                "DELETE FROM academy_audit_events WHERE academy_id = @academy;",
                academyId, learnerId, adminId);
            await ExecuteCleanupAsync(connection,
                "DELETE FROM academy_memberships WHERE academy_id = @academy;",
                academyId, learnerId, adminId);
            await ExecuteCleanupAsync(connection,
                "DELETE FROM academies WHERE id = @academy;",
                academyId, learnerId, adminId);
            await ExecuteCleanupAsync(connection,
                "DELETE FROM academy_users WHERE id IN (@learner, @admin);",
                academyId, learnerId, adminId);
        }
    }

    private static async Task ExecuteCleanupAsync(
        NpgsqlConnection connection, string sql, string academyId, Guid learnerId, Guid adminId)
    {
        await using var command = new NpgsqlCommand(sql, connection);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("learner", learnerId);
        command.Parameters.AddWithValue("admin", adminId);
        await command.ExecuteNonQueryAsync();
    }
}
