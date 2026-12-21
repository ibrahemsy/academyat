using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Npgsql;
using Xunit;

namespace Academiyat.Api.Tests;

[Collection(PostgreSqlIntegrationCollection.Name)]
public sealed class StudentWalletStoreIntegrationTests
{
    [PostgresFact]
    public async Task Admin_credit_and_wallet_checkout_are_atomic_and_idempotent()
    {
        var connectionString = Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING")
            ?? throw new InvalidOperationException(
                "PostgreSQL integration tests require ACADEMIYAT_TEST_CONNECTION_STRING.");

        var configuration = new ConfigurationManager();
        configuration["ConnectionStrings:Academiyat"] = connectionString;
        await using var identity = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);
        await identity.InitializeAsync(configuration);

        await using var dataSource = NpgsqlDataSource.Create(connectionString);
        var actorId = Guid.NewGuid();
        var learnerId = Guid.NewGuid();
        var academyId = "wallet-test-" + Guid.NewGuid().ToString("N");
        var actorEmail = $"wallet-admin-{actorId:N}@example.invalid";
        var learnerEmail = $"wallet-student-{learnerId:N}@example.invalid";

        await using (var connection = await dataSource.OpenConnectionAsync())
        {
            await using (var createUsers = new NpgsqlCommand("""
                INSERT INTO public.academy_users
                    (id, email, normalized_email, password_hash, global_role, email_confirmed, is_active)
                VALUES
                    (@actor, @actor_email, @actor_normalized, 'integration-test-only',
                     'super_admin', true, true),
                    (@learner, @learner_email, @learner_normalized, 'integration-test-only',
                     'student', true, true);
                """, connection))
            {
                createUsers.Parameters.AddWithValue("actor", actorId);
                createUsers.Parameters.AddWithValue("actor_email", actorEmail);
                createUsers.Parameters.AddWithValue("actor_normalized", actorEmail.ToUpperInvariant());
                createUsers.Parameters.AddWithValue("learner", learnerId);
                createUsers.Parameters.AddWithValue("learner_email", learnerEmail);
                createUsers.Parameters.AddWithValue("learner_normalized", learnerEmail.ToUpperInvariant());
                await createUsers.ExecuteNonQueryAsync();
            }

            await using (var createAcademy = new NpgsqlCommand("""
                INSERT INTO public.academies (id, display_name, stage, registration_mode, status)
                VALUES (@academy, '{}'::jsonb, 'professional', 'open', 'active');
                """, connection))
            {
                createAcademy.Parameters.AddWithValue("academy", academyId);
                await createAcademy.ExecuteNonQueryAsync();
            }

            await using (var createMembership = new NpgsqlCommand("""
                INSERT INTO public.academy_memberships (academy_id, user_id, role, status)
                VALUES (@academy, @learner, 'student', 'active');
                """, connection))
            {
                createMembership.Parameters.AddWithValue("academy", academyId);
                createMembership.Parameters.AddWithValue("learner", learnerId);
                await createMembership.ExecuteNonQueryAsync();
            }
        }

        await using var wallet = new StudentWalletStore(configuration);
        var credit = await wallet.CreditAsync(
            actorId, learnerId, "USD", 15_000,
            "wallet-credit-test-0001",
            "رصيد اختباري معتمد",
            "wallet-receipt-test-001",
            CancellationToken.None);

        Assert.Null(credit.Error);
        Assert.NotNull(credit.TransactionId);
        Assert.Equal(15_000L, credit.BalanceMinor);
        Assert.False(credit.Replayed);

        var replayedCredit = await wallet.CreditAsync(
            actorId, learnerId, "USD", 15_000,
            "wallet-credit-test-0001",
            "رصيد اختباري معتمد",
            "wallet-receipt-test-001",
            CancellationToken.None);

        Assert.Null(replayedCredit.Error);
        Assert.Equal(credit.TransactionId, replayedCredit.TransactionId);
        Assert.Equal(15_000L, replayedCredit.BalanceMinor);
        Assert.True(replayedCredit.Replayed);

        const string titleJson = """{"ar":"أساسيات بايثون","en":"Python Basics"}""";
        const string courseId = "wallet-course-test";
        const string snapshotJson = """
            {
              "courseId": "wallet-course-test",
              "title": {"ar":"أساسيات بايثون","en":"Python Basics"},
              "pricing": {
                "currencyCode": "USD",
                "amountMinor": 12500,
                "discountMinor": 2500,
                "totalMinor": 10000
              }
            }
            """;
        var price = new CourseCheckoutPrice(
            "USD", 12_500, 2_500, 10_000, titleJson, snapshotJson);

        var checkout = await wallet.CheckoutCourseAsync(
            learnerId, academyId, courseId,
            "wallet-checkout-test-0001", price, CancellationToken.None);

        Assert.Null(checkout.Error);
        Assert.NotNull(checkout.OrderId);
        Assert.NotNull(checkout.EnrollmentId);
        Assert.Equal("paid", checkout.Status);
        Assert.Equal(5_000L, checkout.BalanceMinor);
        Assert.False(checkout.Replayed);

        var replayedCheckout = await wallet.CheckoutCourseAsync(
            learnerId, academyId, courseId,
            "wallet-checkout-test-0001", price, CancellationToken.None);

        Assert.Null(replayedCheckout.Error);
        Assert.Equal(checkout.OrderId, replayedCheckout.OrderId);
        Assert.Equal(checkout.EnrollmentId, replayedCheckout.EnrollmentId);
        Assert.Equal(5_000L, replayedCheckout.BalanceMinor);
        Assert.True(replayedCheckout.Replayed);

        const string expensiveCourseId = "wallet-course-insufficient";
        var expensiveTitle = """{"en":"Expensive course"}""";
        var expensiveSnapshot = """
            {
              "courseId": "wallet-course-insufficient",
              "title": {"en":"Expensive course"},
              "pricing": {
                "currencyCode": "USD",
                "amountMinor": 6000,
                "discountMinor": 0,
                "totalMinor": 6000
              }
            }
            """;
        var expensivePrice = new CourseCheckoutPrice(
            "USD", 6_000, 0, 6_000, expensiveTitle, expensiveSnapshot);

        var insufficient = await wallet.CheckoutCourseAsync(
            learnerId, academyId, expensiveCourseId,
            "wallet-checkout-test-0002", expensivePrice, CancellationToken.None);

        Assert.Equal("insufficient_wallet_balance", insufficient.Error);
        Assert.Equal(5_000L, insufficient.BalanceMinor);
        Assert.Null(insufficient.OrderId);
        Assert.Null(insufficient.EnrollmentId);

        await using (var connection = await dataSource.OpenConnectionAsync())
        {
            await using (var balance = new NpgsqlCommand("""
                SELECT balance_minor
                FROM public.student_wallet_accounts
                WHERE user_id = @learner AND currency_code = 'USD';
                """, connection))
            {
                balance.Parameters.AddWithValue("learner", learnerId);
                Assert.Equal(5_000L, Convert.ToInt64(await balance.ExecuteScalarAsync()));
            }

            await using (var counts = new NpgsqlCommand("""
                SELECT
                    (SELECT count(*) FROM public.student_wallet_transactions
                     WHERE user_id = @learner) AS wallet_transactions,
                    (SELECT count(*) FROM public.marketplace_course_orders
                     WHERE learner_user_id = @learner) AS course_orders,
                    (SELECT count(*) FROM public.course_enrollments
                     WHERE user_id = @learner AND academy_id = @academy) AS enrollments,
                    (SELECT status FROM public.marketplace_course_orders
                     WHERE id = @order) AS order_status;
                """, connection))
            {
                counts.Parameters.AddWithValue("learner", learnerId);
                counts.Parameters.AddWithValue("academy", academyId);
                counts.Parameters.AddWithValue("order", checkout.OrderId!.Value);
                await using var reader = await counts.ExecuteReaderAsync();
                Assert.True(await reader.ReadAsync());
                Assert.Equal(2L, reader.GetInt64(0)); // one credit and one debit
                Assert.Equal(1L, reader.GetInt64(1)); // one order after retry
                Assert.Equal(1L, reader.GetInt64(2)); // one enrollment after retry
                Assert.Equal("paid", reader.GetString(3));
            }
        }

        // Integration databases are disposable CI services. The immutable order
        // and ledger history is intentionally retained for the duration of the job.
    }
}
