using System.Text.Json;
using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Npgsql;
using Xunit;

namespace Academiyat.Api.Tests;

[Collection(PostgreSqlIntegrationCollection.Name)]
public sealed class SqlMigrationIntegrationTests
{
    [PostgresFact]
    public async Task Refresh_sessions_rotate_once_revoke_family_on_replay_and_logout()
    {
        var connectionString = Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING")
            ?? throw new InvalidOperationException(
                "PostgreSQL integration tests require ACADEMIYAT_TEST_CONNECTION_STRING.");

        var configuration = new ConfigurationManager();
        configuration["ConnectionStrings:Academiyat"] = connectionString;
        await using var store = new IdentityStore(configuration, NullLogger<IdentityStore>.Instance);
        await store.InitializeAsync(configuration);

        var userId = Guid.NewGuid();
        var email = $"refresh-test-{userId:N}@example.invalid";
        await using var dataSource = NpgsqlDataSource.Create(connectionString);
        await using (var connection = await dataSource.OpenConnectionAsync())
        await using (var createUser = new NpgsqlCommand("""
            INSERT INTO academy_users
                (id, email, normalized_email, password_hash, global_role, email_confirmed, is_active)
            VALUES (@id, @email, @normalized, 'integration-test-only', 'student', true, true);
            """, connection))
        {
            createUser.Parameters.AddWithValue("id", userId);
            createUser.Parameters.AddWithValue("email", email);
            createUser.Parameters.AddWithValue("normalized", email.ToUpperInvariant());
            await createUser.ExecuteNonQueryAsync();
        }

        try
        {
            var originalToken = await store.CreateRefreshSessionAsync(userId, CancellationToken.None);
            Assert.False(string.IsNullOrWhiteSpace(originalToken));

            var rotated = await store.RotateRefreshSessionAsync(originalToken!, CancellationToken.None);
            Assert.Equal(userId, rotated.User?.Id);
            Assert.False(string.IsNullOrWhiteSpace(rotated.RefreshToken));

            var replay = await store.RotateRefreshSessionAsync(originalToken!, CancellationToken.None);
            Assert.Equal("refresh_token_reuse_detected", replay.Error);

            var afterReplay = await store.RotateRefreshSessionAsync(
                rotated.RefreshToken!, CancellationToken.None);
            Assert.Equal("invalid_refresh_token", afterReplay.Error);

            var logoutToken = await store.CreateRefreshSessionAsync(userId, CancellationToken.None);
            Assert.False(string.IsNullOrWhiteSpace(logoutToken));
            await store.RevokeRefreshSessionAsync(logoutToken, CancellationToken.None);
            var afterLogout = await store.RotateRefreshSessionAsync(
                logoutToken!, CancellationToken.None);
            Assert.Equal("invalid_refresh_token", afterLogout.Error);

            var concurrentToken = await store.CreateRefreshSessionAsync(userId, CancellationToken.None);
            Assert.False(string.IsNullOrWhiteSpace(concurrentToken));
            var concurrentResults = await Task.WhenAll(
                store.RotateRefreshSessionAsync(concurrentToken!, CancellationToken.None),
                store.RotateRefreshSessionAsync(concurrentToken!, CancellationToken.None));
            Assert.Single(concurrentResults, result => result.RefreshToken is not null);
            Assert.Single(concurrentResults, result => result.Error == "refresh_token_reuse_detected");
            var concurrentReplacement = concurrentResults.Single(result => result.RefreshToken is not null);
            var afterConcurrentReplay = await store.RotateRefreshSessionAsync(
                concurrentReplacement.RefreshToken!, CancellationToken.None);
            Assert.Equal("invalid_refresh_token", afterConcurrentReplay.Error);

            var accountDisableToken = await store.CreateRefreshSessionAsync(userId, CancellationToken.None);
            Assert.False(string.IsNullOrWhiteSpace(accountDisableToken));
            await using (var disableConnection = await dataSource.OpenConnectionAsync())
            await using (var disableAccount = new NpgsqlCommand(
                "UPDATE academy_users SET is_active = false WHERE id = @id;", disableConnection))
            {
                disableAccount.Parameters.AddWithValue("id", userId);
                Assert.Equal(1, await disableAccount.ExecuteNonQueryAsync());
            }

            var afterAccountDisable = await store.RotateRefreshSessionAsync(
                accountDisableToken!, CancellationToken.None);
            Assert.Equal("invalid_refresh_token", afterAccountDisable.Error);
            Assert.Null(await store.CreateRefreshSessionAsync(userId, CancellationToken.None));
        }
        finally
        {
            await using var connection = await dataSource.OpenConnectionAsync();
            await using var deleteUser = new NpgsqlCommand(
                "DELETE FROM academy_users WHERE id = @id;", connection);
            deleteUser.Parameters.AddWithValue("id", userId);
            await deleteUser.ExecuteNonQueryAsync();
        }
    }

    [PostgresFact]
    public async Task Password_change_revokes_all_existing_refresh_sessions()
    {
        var connectionString = Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING")
            ?? throw new InvalidOperationException(
                "PostgreSQL integration tests require ACADEMIYAT_TEST_CONNECTION_STRING.");

        var configuration = new ConfigurationManager();
        configuration["ConnectionStrings:Academiyat"] = connectionString;
        await using var store = new IdentityStore(configuration, NullLogger<IdentityStore>.Instance);
        await store.InitializeAsync(configuration);

        var userId = Guid.NewGuid();
        var email = $"password-change-{userId:N}@example.invalid";
        var user = new AcademyUser(userId, email, "student", true, DateTimeOffset.UtcNow);
        var passwordHasher = new Microsoft.AspNetCore.Identity.PasswordHasher<AcademyUser>();
        var passwordHash = passwordHasher.HashPassword(user, "CurrentStrongPassword123!");

        await using var dataSource = NpgsqlDataSource.Create(connectionString);
        await using (var connection = await dataSource.OpenConnectionAsync())
        await using (var createUser = new NpgsqlCommand("""
            INSERT INTO academy_users
                (id, email, normalized_email, password_hash, global_role, email_confirmed, is_active)
            VALUES (@id, @email, @normalized, @hash, 'student', true, true);
            """, connection))
        {
            createUser.Parameters.AddWithValue("id", userId);
            createUser.Parameters.AddWithValue("email", email);
            createUser.Parameters.AddWithValue("normalized", email.ToUpperInvariant());
            createUser.Parameters.AddWithValue("hash", passwordHash);
            await createUser.ExecuteNonQueryAsync();
        }

        try
        {
            var refreshToken = await store.CreateRefreshSessionAsync(userId, CancellationToken.None);
            Assert.False(string.IsNullOrWhiteSpace(refreshToken));

            var changed = await store.ChangePasswordAsync(
                userId, "CurrentStrongPassword123!", "ReplacementStrongPassword456!",
                CancellationToken.None);
            Assert.Null(changed);

            var replay = await store.RotateRefreshSessionAsync(refreshToken!, CancellationToken.None);
            Assert.Equal("invalid_refresh_token", replay.Error);

            var login = await store.ValidateCredentialsAsync(
                email, "ReplacementStrongPassword456!", CancellationToken.None);
            Assert.NotNull(login.User);
            Assert.Null(login.Error);
        }
        finally
        {
            await using var connection = await dataSource.OpenConnectionAsync();
            await using var deleteUser = new NpgsqlCommand(
                "DELETE FROM academy_users WHERE id = @id;", connection);
            deleteUser.Parameters.AddWithValue("id", userId);
            await deleteUser.ExecuteNonQueryAsync();
        }
    }

    [PostgresFact]
    public async Task Password_reset_token_is_single_use_and_revokes_all_sessions()
    {
        var connectionString = Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING")
            ?? throw new InvalidOperationException(
                "PostgreSQL integration tests require ACADEMIYAT_TEST_CONNECTION_STRING.");

        var configuration = new ConfigurationManager();
        configuration["ConnectionStrings:Academiyat"] = connectionString;
        await using var store = new IdentityStore(configuration, NullLogger<IdentityStore>.Instance);
        await store.InitializeAsync(configuration);

        var userId = Guid.NewGuid();
        var email = $"password-reset-{userId:N}@example.invalid";
        var user = new AcademyUser(userId, email, "student", true, DateTimeOffset.UtcNow);
        var hasher = new Microsoft.AspNetCore.Identity.PasswordHasher<AcademyUser>();
        var passwordHash = hasher.HashPassword(user, "CurrentStrongPassword123!");

        await using var dataSource = NpgsqlDataSource.Create(connectionString);
        await using (var connection = await dataSource.OpenConnectionAsync())
        await using (var createUser = new NpgsqlCommand("""
            INSERT INTO academy_users
                (id, email, normalized_email, password_hash, global_role, email_confirmed, is_active)
            VALUES (@id, @email, @normalized, @hash, 'student', true, true);
            """, connection))
        {
            createUser.Parameters.AddWithValue("id", userId);
            createUser.Parameters.AddWithValue("email", email);
            createUser.Parameters.AddWithValue("normalized", email.ToUpperInvariant());
            createUser.Parameters.AddWithValue("hash", passwordHash);
            await createUser.ExecuteNonQueryAsync();
        }

        try
        {
            var refreshToken = await store.CreateRefreshSessionAsync(userId, CancellationToken.None);
            Assert.False(string.IsNullOrWhiteSpace(refreshToken));

            var (rawResetToken, recipient, createError) =
                await store.CreatePasswordResetTokenAsync(email, CancellationToken.None);
            Assert.Null(createError);
            Assert.Equal(email, recipient);
            Assert.False(string.IsNullOrWhiteSpace(rawResetToken));

            var (throttledToken, throttledEmail, throttleError) =
                await store.CreatePasswordResetTokenAsync(email, CancellationToken.None);
            Assert.Null(throttleError);
            Assert.Null(throttledToken);
            Assert.Null(throttledEmail);

            await using (var ageConnection = await dataSource.OpenConnectionAsync())
            await using (var ageToken = new NpgsqlCommand("""
                UPDATE public.auth_password_reset_tokens
                SET created_at = now() - interval '2 minutes'
                WHERE user_id = @user;
                """, ageConnection))
            {
                ageToken.Parameters.AddWithValue("user", userId);
                await ageToken.ExecuteNonQueryAsync();
            }

            var (rotatedToken, rotatedEmail, rotatedError) =
                await store.CreatePasswordResetTokenAsync(email, CancellationToken.None);
            Assert.Null(rotatedError);
            Assert.Equal(email, rotatedEmail);
            Assert.False(string.IsNullOrWhiteSpace(rotatedToken));

            var activeResetToken = rotatedToken!;
            for (var issuance = 0; issuance < 3; issuance++)
            {
                await using (var ageConnection = await dataSource.OpenConnectionAsync())
                await using (var ageToken = new NpgsqlCommand("""
                    UPDATE public.auth_password_reset_tokens
                    SET created_at = now() - interval '2 minutes'
                    WHERE user_id = @user;
                    """, ageConnection))
                {
                    ageToken.Parameters.AddWithValue("user", userId);
                    await ageToken.ExecuteNonQueryAsync();
                }

                var (nextToken, nextEmail, nextError) =
                    await store.CreatePasswordResetTokenAsync(email, CancellationToken.None);
                Assert.Null(nextError);
                Assert.Equal(email, nextEmail);
                Assert.False(string.IsNullOrWhiteSpace(nextToken));
                activeResetToken = nextToken!;
            }

            await using (var ageConnection = await dataSource.OpenConnectionAsync())
            await using (var ageToken = new NpgsqlCommand("""
                UPDATE public.auth_password_reset_tokens
                SET created_at = now() - interval '2 minutes'
                WHERE user_id = @user;
                """, ageConnection))
            {
                ageToken.Parameters.AddWithValue("user", userId);
                await ageToken.ExecuteNonQueryAsync();
            }
            var (hourlyBlockedToken, hourlyBlockedEmail, hourlyBlockedError) =
                await store.CreatePasswordResetTokenAsync(email, CancellationToken.None);
            Assert.Null(hourlyBlockedError);
            Assert.Null(hourlyBlockedToken);
            Assert.Null(hourlyBlockedEmail);

            var revokedReplay = await store.ResetPasswordAsync(
                rawResetToken!, "AnotherStrongPassword789!", CancellationToken.None);
            Assert.Equal("invalid_reset_token", revokedReplay);

            var resetError = await store.ResetPasswordAsync(
                activeResetToken, "ReplacementStrongPassword456!", CancellationToken.None);
            Assert.Null(resetError);

            var replayError = await store.ResetPasswordAsync(
                activeResetToken, "AnotherStrongPassword789!", CancellationToken.None);
            Assert.Equal("invalid_reset_token", replayError);

            var oldSession = await store.RotateRefreshSessionAsync(
                refreshToken!, CancellationToken.None);
            Assert.Equal("invalid_refresh_token", oldSession.Error);

            var login = await store.ValidateCredentialsAsync(
                email, "ReplacementStrongPassword456!", CancellationToken.None);
            Assert.NotNull(login.User);
            Assert.Null(login.Error);
        }
        finally
        {
            await using var connection = await dataSource.OpenConnectionAsync();
            await using var deleteUser = new NpgsqlCommand(
                "DELETE FROM academy_users WHERE id = @id;", connection);
            deleteUser.Parameters.AddWithValue("id", userId);
            await deleteUser.ExecuteNonQueryAsync();
        }
    }

    [PostgresFact]
    public async Task InitializeAsync_AppliesVersionedMigrationsExactlyOnce()
    {
        var connectionString = Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING")
            ?? throw new InvalidOperationException(
                "PostgreSQL integration tests require ACADEMIYAT_TEST_CONNECTION_STRING.");

        var configuration = new ConfigurationManager();
        configuration["ConnectionStrings:Academiyat"] = connectionString;

        await using (var store = new IdentityStore(configuration, NullLogger<IdentityStore>.Instance))
        {
            await store.InitializeAsync(configuration);
            await store.InitializeAsync(configuration);
        }

        await using var dataSource = NpgsqlDataSource.Create(connectionString);
        await using var connection = await dataSource.OpenConnectionAsync();

        await using (var history = new NpgsqlCommand("""
            SELECT count(*)
            FROM public.academiyat_schema_migrations
            WHERE version IN (
                '20261206_educator_lifecycle',
                '20261206_z_creator_marketplace_billing',
                '20261212_creator_workspace_review',
                '20261212_educator_profile_review',
                '20261212_course_checkout_foundation',
                '20261212_checkout_cross_record_integrity',
                '20261212_checkout_order_item_integrity',
                '20261212_checkout_enrollment_link_integrity',
                '20261212_checkout_event_immutability',
                '20261213_checkout_order_list_index',
                '20261213_checkout_idempotency_scope',
                '20261213_checkout_manual_evidence_integrity',
                '20261213_checkout_review_note_integrity',
                '20261213_checkout_snapshot_line_integrity',
                '20261213_checkout_snapshot_order_totals',
                '20261213_academy_invitations',
                '20261213_auth_refresh_sessions',
                '20261214_educator_evidence_assets',
                '20261216_institution_tenant_foundation',
                '20261216_z_institution_invitation_lifecycle',
                '20261216_zz_institution_reporting_indexes',
                '20261218_auth_email_verification_tokens',
                '20261218_auth_password_reset_tokens',
                '20261218_institution_finance_ledger'
            );
            """, connection))
        {
            var appliedCount = Convert.ToInt64(await history.ExecuteScalarAsync());
            Assert.Equal(24L, appliedCount);
        }

        await using (var institutionFinanceLedger = new NpgsqlCommand("""
            SELECT to_regclass('public.institution_finance_ledger_entries') IS NOT NULL
               AND to_regclass('public.ux_institution_finance_course_revenue_order') IS NOT NULL
               AND to_regclass('public.ix_institution_finance_ledger_scope_date') IS NOT NULL
               AND to_regclass('public.ux_institution_finance_single_reversal') IS NOT NULL
               AND to_regclass('public.institution_finance_ledger_entries_with_status') IS NOT NULL
               AND EXISTS (
                   SELECT 1 FROM pg_trigger
                   WHERE tgname = 'trg_institution_finance_ledger_immutable'
                     AND NOT tgisinternal
               )
               AND EXISTS (
                   SELECT 1 FROM pg_trigger
                   WHERE tgname = 'trg_marketplace_order_institution_revenue'
                     AND NOT tgisinternal
               );
            """, connection))
        {
            Assert.True((bool)(await institutionFinanceLedger.ExecuteScalarAsync() ?? false));
        }

        await using (var passwordResetTokens = new NpgsqlCommand("""
            SELECT to_regclass('public.auth_email_verification_tokens') IS NOT NULL
               AND EXISTS (
                   SELECT 1 FROM pg_indexes
                   WHERE schemaname = 'public'
                     AND indexname = 'ix_auth_email_verification_tokens_user'
               )
               AND to_regclass('public.auth_password_reset_tokens') IS NOT NULL
               AND EXISTS (
                   SELECT 1 FROM pg_indexes
                   WHERE schemaname = 'public'
                     AND indexname = 'ix_auth_password_reset_tokens_user'
               );
            """, connection))
        {
            Assert.True((bool)(await passwordResetTokens.ExecuteScalarAsync() ?? false));
        }

        await using (var workspace = new NpgsqlCommand("""
            SELECT to_regclass('public.creator_workspaces') IS NOT NULL
               AND to_regclass('public.educator_profiles') IS NOT NULL;
            """, connection))
        {
            Assert.True((bool)(await workspace.ExecuteScalarAsync() ?? false));
        }

        await using (var institutionReportingIndexes = new NpgsqlCommand("""
            SELECT to_regclass('public.ix_course_enrollments_academy_course_status') IS NOT NULL
               AND to_regclass('public.ix_course_enrollments_academy_enrolled_at') IS NOT NULL
               AND to_regclass('public.ix_lesson_progress_enrollment_state') IS NOT NULL;
            """, connection))
        {
            Assert.True((bool)(await institutionReportingIndexes.ExecuteScalarAsync() ?? false));
        }

        await using (var institutionFoundation = new NpgsqlCommand("""
            SELECT to_regclass('public.institutions') IS NOT NULL
               AND to_regclass('public.institution_memberships') IS NOT NULL
               AND to_regclass('public.institution_academies') IS NOT NULL
               AND to_regclass('public.institution_audit_events') IS NOT NULL
               AND to_regclass('public.ix_institution_memberships_user_status') IS NOT NULL
               AND to_regclass('public.ux_institution_memberships_single_active_owner') IS NOT NULL
               AND EXISTS (
                   SELECT 1 FROM pg_constraint
                   WHERE conrelid = 'public.institution_memberships'::regclass
                     AND conname = 'institution_memberships_role_check'
                     AND contype = 'c'
               )
               AND EXISTS (
                   SELECT 1 FROM pg_constraint
                   WHERE conrelid = 'public.institution_academies'::regclass
                     AND contype = 'p'
                     AND pg_get_constraintdef(oid) LIKE 'PRIMARY KEY (academy_id)%'
               );
            """, connection))
        {
            Assert.True((bool)(await institutionFoundation.ExecuteScalarAsync() ?? false));
        }

        await using (var educatorEvidence = new NpgsqlCommand("""
            SELECT to_regclass('public.educator_evidence_assets') IS NOT NULL
               AND to_regclass('public.ix_educator_evidence_owner_status') IS NOT NULL
               AND EXISTS (
                   SELECT 1 FROM pg_trigger
                   WHERE tgrelid = 'public.educator_credentials'::regclass
                     AND tgname = 'educator_credential_evidence_owner_guard'
                     AND NOT tgisinternal
               );
            """, connection))
        {
            Assert.True((bool)(await educatorEvidence.ExecuteScalarAsync() ?? false));
        }

        await using (var refreshSessions = new NpgsqlCommand("""
            SELECT to_regclass('public.auth_refresh_sessions') IS NOT NULL
               AND EXISTS (
                   SELECT 1 FROM pg_indexes
                   WHERE schemaname = 'public'
                     AND tablename = 'auth_refresh_sessions'
                     AND indexname = 'ix_auth_refresh_sessions_family'
               );
            """, connection))
        {
            Assert.True((bool)(await refreshSessions.ExecuteScalarAsync() ?? false));
        }

        await using (var learnerIdempotencyIndex = new NpgsqlCommand("""
            SELECT to_regclass('public.ux_marketplace_course_orders_learner_idempotency') IS NOT NULL
               AND NOT EXISTS (
                   SELECT 1 FROM pg_constraint
                   WHERE conrelid = 'public.marketplace_course_orders'::regclass
                     AND conname = 'marketplace_course_orders_idempotency_key_key'
               );
            """, connection))
        {
            Assert.True((bool)(await learnerIdempotencyIndex.ExecuteScalarAsync() ?? false));
        }

        await using (var orderListIndex = new NpgsqlCommand("""
            SELECT to_regclass('public.ix_marketplace_course_orders_academy_created') IS NOT NULL;
            """, connection))
        {
            Assert.True((bool)(await orderListIndex.ExecuteScalarAsync() ?? false));
        }

        await using (var manualEvidenceConstraints = new NpgsqlCommand("""
            SELECT
                EXISTS (
                    SELECT 1 FROM pg_constraint
                    WHERE conrelid = 'public.marketplace_course_manual_reviews'::regclass
                      AND conname = 'ck_course_manual_reviews_evidence_length'
                      AND contype = 'c'
                )
                AND EXISTS (
                    SELECT 1 FROM pg_constraint
                    WHERE conrelid = 'public.marketplace_course_manual_reviews'::regclass
                      AND conname = 'ck_course_manual_reviews_evidence_no_controls'
                      AND contype = 'c'
                )
                AND EXISTS (
                    SELECT 1 FROM pg_constraint
                    WHERE conrelid = 'public.marketplace_course_manual_reviews'::regclass
                      AND conname = 'ck_course_manual_reviews_sham_cash_reference'
                      AND contype = 'c'
                )
                AND EXISTS (
                    SELECT 1 FROM pg_constraint
                    WHERE conrelid = 'public.marketplace_course_manual_reviews'::regclass
                      AND conname = 'ck_course_manual_reviews_reviewer_note_length'
                      AND contype = 'c'
                );
            """, connection))
        {
            Assert.True((bool)(await manualEvidenceConstraints.ExecuteScalarAsync() ?? false));
        }

        await using (var checkoutConstraints = new NpgsqlCommand("""
            SELECT
                EXISTS (
                    SELECT 1 FROM pg_constraint
                    WHERE conrelid = 'public.marketplace_course_orders'::regclass
                      AND contype = 'f'
                      AND pg_get_constraintdef(oid) LIKE '%(academy_id, learner_user_id)%'
                )
                AND EXISTS (
                    SELECT 1 FROM pg_constraint
                    WHERE conrelid = 'public.marketplace_course_payment_attempts'::regclass
                      AND contype = 'f'
                      AND pg_get_constraintdef(oid) LIKE '%(order_id, amount_minor, currency_code)%'
                )
                AND EXISTS (
                    SELECT 1 FROM pg_constraint
                    WHERE conrelid = 'public.marketplace_course_manual_reviews'::regclass
                      AND contype = 'f'
                      AND pg_get_constraintdef(oid) LIKE '%(order_id, submitted_by)%'
                )
                AND EXISTS (
                    SELECT 1 FROM pg_constraint
                    WHERE conrelid = 'public.marketplace_course_manual_reviews'::regclass
                      AND conname = 'fk_marketplace_course_manual_reviews_order_method'
                      AND contype = 'f'
                )
                AND EXISTS (
                    SELECT 1 FROM pg_constraint
                    WHERE conrelid = 'public.marketplace_course_payment_events'::regclass
                      AND conname = 'fk_marketplace_course_payment_events_attempt_order'
                      AND contype = 'f'
                )
                AND EXISTS (
                    SELECT 1 FROM pg_trigger
                    WHERE tgrelid = 'public.marketplace_course_orders'::regclass
                      AND tgname = 'trg_marketplace_course_order_totals'
                      AND tgconstraint <> 0
                )
                AND EXISTS (
                    SELECT 1 FROM pg_trigger
                    WHERE tgrelid = 'public.marketplace_course_orders'::regclass
                      AND tgname = 'trg_marketplace_course_order_snapshot_line'
                      AND tgconstraint <> 0
                )
                AND EXISTS (
                    SELECT 1 FROM pg_trigger
                    WHERE tgrelid = 'public.marketplace_course_order_items'::regclass
                      AND tgname = 'trg_marketplace_course_order_item_snapshot_line'
                      AND tgconstraint <> 0
                )
                AND EXISTS (
                    SELECT 1 FROM pg_proc
                    WHERE proname = 'enforce_marketplace_course_order_snapshot_line'
                      AND pg_get_functiondef(oid) LIKE '%snapshot_currency IS DISTINCT FROM order_currency%'
                      AND pg_get_functiondef(oid) LIKE '%snapshot_total IS DISTINCT FROM order_total%'
                )
                AND EXISTS (
                    SELECT 1 FROM pg_trigger
                    WHERE tgrelid = 'public.marketplace_course_order_items'::regclass
                      AND tgname = 'trg_marketplace_course_order_item_totals'
                      AND tgconstraint <> 0
                )
                AND EXISTS (
                    SELECT 1 FROM pg_trigger
                    WHERE tgrelid = 'public.marketplace_course_order_items'::regclass
                      AND tgname = 'trg_marketplace_course_order_items_immutable'
                      AND NOT tgisinternal
                )
                AND EXISTS (
                    SELECT 1 FROM pg_trigger
                    WHERE tgrelid = 'public.course_enrollment_payment_links'::regclass
                      AND tgname = 'trg_course_enrollment_payment_link_scope'
                      AND NOT tgisinternal
                )
                AND EXISTS (
                    SELECT 1 FROM pg_trigger
                    WHERE tgrelid = 'public.course_enrollment_payment_links'::regclass
                      AND tgname = 'trg_course_enrollment_payment_link_immutable'
                      AND NOT tgisinternal
                )
                AND EXISTS (
                    SELECT 1 FROM pg_trigger
                    WHERE tgrelid = 'public.marketplace_course_payment_events'::regclass
                      AND tgname = 'trg_marketplace_course_payment_events_immutable'
                      AND NOT tgisinternal
                )
                AND EXISTS (
                    SELECT 1 FROM pg_trigger
                    WHERE tgrelid = 'public.marketplace_course_payment_events'::regclass
                      AND tgname = 'trg_marketplace_course_payment_events_no_truncate'
                      AND NOT tgisinternal
                );
            """, connection))
        {
            Assert.True((bool)(await checkoutConstraints.ExecuteScalarAsync() ?? false));
        }
    }

    [PostgresFact]
    public async Task Institution_store_keeps_academy_links_and_permissions_tenant_scoped()
    {
        var connectionString = Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING")
            ?? throw new InvalidOperationException(
                "PostgreSQL integration tests require ACADEMIYAT_TEST_CONNECTION_STRING.");

        var configuration = new ConfigurationManager();
        configuration["ConnectionStrings:Academiyat"] = connectionString;
        await using var identity = new IdentityStore(configuration, NullLogger<IdentityStore>.Instance);
        await identity.InitializeAsync(configuration);
        await using var institutions = new InstitutionStore(configuration);
        await using var dataSource = NpgsqlDataSource.Create(connectionString);
        var actorId = Guid.NewGuid();
        var ownerId = Guid.NewGuid();
        var otherOwnerId = Guid.NewGuid();
        var academicManagerId = Guid.NewGuid();
        var financeId = Guid.NewGuid();
        var invitationObserverId = Guid.NewGuid();
        var academyId = $"institution-test-{Guid.NewGuid():N}";
        var managerAcademyId = $"institution-manager-test-{Guid.NewGuid():N}";
        var slug = $"institution-test-{Guid.NewGuid():N}";
        var otherSlug = $"institution-test-{Guid.NewGuid():N}";
        var emails = new[]
        {
            $"institution-actor-{actorId:N}@example.invalid",
            $"institution-owner-{ownerId:N}@example.invalid",
            $"institution-owner-{otherOwnerId:N}@example.invalid",
            $"institution-manager-{academicManagerId:N}@example.invalid",
            $"institution-finance-{financeId:N}@example.invalid",
            $"institution-invitation-observer-{invitationObserverId:N}@example.invalid"
        };

        try
        {
            await using (var connection = await dataSource.OpenConnectionAsync())
            {
                for (var index = 0; index < emails.Length; index++)
                {
                    var userId = index switch
                    {
                        0 => actorId,
                        1 => ownerId,
                        2 => otherOwnerId,
                        3 => academicManagerId,
                        4 => financeId,
                        _ => invitationObserverId
                    };
                    await using var createUser = new NpgsqlCommand("""
                        INSERT INTO public.academy_users
                            (id, email, normalized_email, password_hash, global_role, email_confirmed, is_active)
                        VALUES (@id, @email, @normalized, 'integration-test-only',
                                @role, true, true);
                        """, connection);
                    createUser.Parameters.AddWithValue("id", userId);
                    createUser.Parameters.AddWithValue("email", emails[index]);
                    createUser.Parameters.AddWithValue("normalized", emails[index].ToUpperInvariant());
                    createUser.Parameters.AddWithValue("role", index == 0 ? "super_admin" : "student");
                    await createUser.ExecuteNonQueryAsync();
                }

                await using var createAcademy = new NpgsqlCommand("""
                    INSERT INTO public.academies (id, display_name, stage, registration_mode, status)
                    VALUES (@id, '{"ar":"اختبار المؤسسة","en":"Institution test"}'::jsonb,
                            'professional', 'approval', 'active');
                    """, connection);
                createAcademy.Parameters.AddWithValue("id", academyId);
                await createAcademy.ExecuteNonQueryAsync();

                await using var createManagerAcademy = new NpgsqlCommand("""
                    INSERT INTO public.academies (id, display_name, stage, registration_mode, status)
                    VALUES (@id, '{"ar":"أكاديمية المدير الأكاديمي","en":"Manager academy"}'::jsonb,
                            'professional', 'approval', 'active');
                    """, connection);
                createManagerAcademy.Parameters.AddWithValue("id", managerAcademyId);
                await createManagerAcademy.ExecuteNonQueryAsync();
            }

            var first = await institutions.CreateAsync(
                slug, "Institution Test One", """{"ar":"المؤسسة الأولى","en":"Institution One"}""",
                "GB", emails[1], actorId, CancellationToken.None);
            Assert.Null(first.Error);
            Assert.NotNull(first.Id);

            var second = await institutions.CreateAsync(
                otherSlug, "Institution Test Two", """{"ar":"المؤسسة الثانية","en":"Institution Two"}""",
                "US", emails[2], actorId, CancellationToken.None);
            Assert.Null(second.Error);
            Assert.NotNull(second.Id);

            var ownerInstitutions = await institutions.ListForUserAsync(ownerId, CancellationToken.None);
            Assert.Contains(ownerInstitutions, item => item.InstitutionId == first.Id);
            Assert.DoesNotContain(ownerInstitutions, item => item.InstitutionId == second.Id);
            await using (var disableMembershipActorConnection = await dataSource.OpenConnectionAsync())
            await using (var disableMembershipActor = new NpgsqlCommand(
                "UPDATE public.academy_users SET is_active = false WHERE id = @user_id;",
                disableMembershipActorConnection))
            {
                disableMembershipActor.Parameters.AddWithValue("user_id", ownerId);
                Assert.Equal(1, await disableMembershipActor.ExecuteNonQueryAsync());
            }
            Assert.Empty(await institutions.ListForUserAsync(ownerId, CancellationToken.None));
            Assert.Null(await institutions.ListMembersAsync(
                ownerId, first.Id!.Value, CancellationToken.None));
            Assert.Null(await institutions.ListAcademiesAsync(
                ownerId, first.Id.Value, CancellationToken.None));
            Assert.Equal("institution_forbidden", await institutions.UpdateProfileAsync(
                ownerId, first.Id.Value, "Disabled owner edit",
                """{"ar":"محاولة حساب معطل"}""", "GB", CancellationToken.None));
            Assert.Equal("institution_forbidden", await institutions.LinkAcademyAsync(
                ownerId, first.Id.Value, "disabled-owner-academy", CancellationToken.None));
            Assert.Equal("institution_forbidden", await institutions.UnlinkAcademyAsync(
                ownerId, first.Id.Value, "disabled-owner-academy", CancellationToken.None));
            Assert.Equal("institution_forbidden", await institutions.AddMemberAsync(
                ownerId, first.Id.Value, emails[0], "institution_admin", CancellationToken.None));
            await using (var enableMembershipActorConnection = await dataSource.OpenConnectionAsync())
            await using (var enableMembershipActor = new NpgsqlCommand(
                "UPDATE public.academy_users SET is_active = true WHERE id = @user_id;",
                enableMembershipActorConnection))
            {
                enableMembershipActor.Parameters.AddWithValue("user_id", ownerId);
                Assert.Equal(1, await enableMembershipActor.ExecuteNonQueryAsync());
            }

            Assert.Equal("institution_forbidden", await institutions.UpdateProfileAsync(
                actorId, first.Id!.Value, "Unauthorized edit",
                """{"ar":"تعديل غير مصرح"}""", "GB", CancellationToken.None));
            Assert.Null(await institutions.UpdateProfileAsync(
                ownerId, first.Id.Value, "North Academy Group Ltd",
                """{"ar":"مجموعة أكاديميات الشمال","en":"North Academies Group"}""",
                "GB", CancellationToken.None));
            var renamedInstitution = await institutions.ListForUserAsync(ownerId, CancellationToken.None);
            Assert.Contains(renamedInstitution, item =>
                item.InstitutionId == first.Id.Value &&
                item.LegalName == "North Academy Group Ltd" &&
                item.DisplayName.GetProperty("ar").GetString() == "مجموعة أكاديميات الشمال");

            // A suspended institution must immediately disappear from member
            // workspaces and reject tenant-scoped profile changes.
            Assert.Null(await institutions.SetStatusAsync(
                actorId, first.Id.Value, "suspended", CancellationToken.None));
            Assert.DoesNotContain(
                await institutions.ListForUserAsync(ownerId, CancellationToken.None),
                item => item.InstitutionId == first.Id.Value);
            Assert.Equal("institution_forbidden", await institutions.UpdateProfileAsync(
                ownerId, first.Id.Value, "Suspended edit",
                """{"ar":"تعديل أثناء التعليق"}""", "GB", CancellationToken.None));
            Assert.Null(await institutions.SetStatusAsync(
                actorId, first.Id.Value, "active", CancellationToken.None));
            Assert.Contains(
                await institutions.ListForUserAsync(ownerId, CancellationToken.None),
                item => item.InstitutionId == first.Id.Value);

            Assert.Equal("invalid_institution_role", await institutions.AddMemberAsync(
                ownerId, first.Id!.Value, emails[0], "institution_owner", CancellationToken.None));
            Assert.Null(await institutions.AddMemberAsync(
                ownerId, first.Id.Value, emails[0], "institution_admin", CancellationToken.None));
            Assert.Single(await institutions.ListInvitationsForUserAsync(actorId, CancellationToken.None));
            Assert.DoesNotContain(
                await institutions.ListForUserAsync(actorId, CancellationToken.None),
                item => item.InstitutionId == first.Id.Value);
            Assert.Equal("invitation_already_pending", await institutions.AddMemberAsync(
                ownerId, first.Id.Value, emails[0], "institution_admin", CancellationToken.None));
            Assert.Equal("institution_forbidden", await institutions.ResendInvitationAsync(
                otherOwnerId, first.Id.Value, actorId, CancellationToken.None));
            DateTime beforeResend;
            await using (var expiryConnection = await dataSource.OpenConnectionAsync())
            await using (var expiryQuery = new NpgsqlCommand("""
                SELECT invitation_expires_at
                FROM public.institution_memberships
                WHERE institution_id = @institution_id AND user_id = @user_id;
                """, expiryConnection))
            {
                expiryQuery.Parameters.AddWithValue("institution_id", first.Id.Value);
                expiryQuery.Parameters.AddWithValue("user_id", actorId);
                beforeResend = (DateTime)(await expiryQuery.ExecuteScalarAsync())!;
            }
            Assert.Null(await institutions.ResendInvitationAsync(
                ownerId, first.Id.Value, actorId, CancellationToken.None));
            await using (var expiryConnection = await dataSource.OpenConnectionAsync())
            await using (var expiryQuery = new NpgsqlCommand("""
                SELECT invitation_expires_at > @previous_expiry
                   AND invitation_expires_at > now() + interval '29 days'
                FROM public.institution_memberships
                WHERE institution_id = @institution_id AND user_id = @user_id
                  AND status = 'pending';
                """, expiryConnection))
            {
                expiryQuery.Parameters.AddWithValue("previous_expiry", beforeResend);
                expiryQuery.Parameters.AddWithValue("institution_id", first.Id.Value);
                expiryQuery.Parameters.AddWithValue("user_id", actorId);
                Assert.True((bool)(await expiryQuery.ExecuteScalarAsync() ?? false));
            }
            Assert.Null(await institutions.AcceptInvitationAsync(
                actorId, first.Id.Value, CancellationToken.None));
            Assert.Contains(
                await institutions.ListForUserAsync(actorId, CancellationToken.None),
                item => item.InstitutionId == first.Id.Value && item.Role == "institution_admin");
            Assert.Equal("institution_owner_protected", await institutions.RevokeMemberAsync(
                actorId, first.Id.Value, ownerId, CancellationToken.None));
            Assert.Null(await institutions.RevokeMemberAsync(
                ownerId, first.Id.Value, actorId, CancellationToken.None));

            // Re-invitation resets the expiry window. Expired invitations cannot
            // be accepted and are transitioned to the terminal expired state.
            Assert.Null(await institutions.AddMemberAsync(
                ownerId, first.Id.Value, emails[0], "institution_admin", CancellationToken.None));
            await using (var expireConnection = await dataSource.OpenConnectionAsync())
            await using (var expireInvitation = new NpgsqlCommand("""
                UPDATE public.institution_memberships
                SET invitation_expires_at = now() - interval '1 minute'
                WHERE institution_id = @institution_id AND user_id = @user_id;
                """, expireConnection))
            {
                expireInvitation.Parameters.AddWithValue("institution_id", first.Id.Value);
                expireInvitation.Parameters.AddWithValue("user_id", actorId);
                Assert.Equal(1, await expireInvitation.ExecuteNonQueryAsync());
            }
            Assert.Equal("invitation_expired", await institutions.AcceptInvitationAsync(
                actorId, first.Id.Value, CancellationToken.None));
            Assert.Empty(await institutions.ListInvitationsForUserAsync(
                actorId, CancellationToken.None));

            // Reading one user's invitation inbox must not expire another
            // user's pending invitations as a side effect.
            Assert.Null(await institutions.AddMemberAsync(
                ownerId, first.Id.Value, emails[5], "institution_viewer", CancellationToken.None));
            await using (var expireOtherConnection = await dataSource.OpenConnectionAsync())
            await using (var expireOtherInvitation = new NpgsqlCommand("""
                UPDATE public.institution_memberships
                SET invitation_expires_at = now() - interval '1 minute'
                WHERE institution_id = @institution_id AND user_id = @user_id;
                """, expireOtherConnection))
            {
                expireOtherInvitation.Parameters.AddWithValue("institution_id", first.Id.Value);
                expireOtherInvitation.Parameters.AddWithValue("user_id", invitationObserverId);
                Assert.Equal(1, await expireOtherInvitation.ExecuteNonQueryAsync());
            }
            Assert.Empty(await institutions.ListInvitationsForUserAsync(actorId, CancellationToken.None));
            await using (var verifyOtherConnection = await dataSource.OpenConnectionAsync())
            await using (var verifyOtherInvitation = new NpgsqlCommand("""
                SELECT status FROM public.institution_memberships
                WHERE institution_id = @institution_id AND user_id = @user_id;
                """, verifyOtherConnection))
            {
                verifyOtherInvitation.Parameters.AddWithValue("institution_id", first.Id.Value);
                verifyOtherInvitation.Parameters.AddWithValue("user_id", invitationObserverId);
                Assert.Equal("pending", (string?)await verifyOtherInvitation.ExecuteScalarAsync());
            }
            Assert.Empty(await institutions.ListInvitationsForUserAsync(
                invitationObserverId, CancellationToken.None));
            await using (var verifyExpiredConnection = await dataSource.OpenConnectionAsync())
            await using (var verifyExpiredInvitation = new NpgsqlCommand("""
                SELECT status FROM public.institution_memberships
                WHERE institution_id = @institution_id AND user_id = @user_id;
                """, verifyExpiredConnection))
            {
                verifyExpiredInvitation.Parameters.AddWithValue("institution_id", first.Id.Value);
                verifyExpiredInvitation.Parameters.AddWithValue("user_id", invitationObserverId);
                Assert.Equal("expired", (string?)await verifyExpiredInvitation.ExecuteScalarAsync());
            }

            // A fresh invitation can be explicitly declined by its recipient.
            Assert.Null(await institutions.AddMemberAsync(
                ownerId, first.Id.Value, emails[0], "institution_admin", CancellationToken.None));
            Assert.Null(await institutions.DeclineInvitationAsync(
                actorId, first.Id.Value, CancellationToken.None));
            Assert.Empty(await institutions.ListInvitationsForUserAsync(
                actorId, CancellationToken.None));
            Assert.Equal("invitation_not_found", await institutions.AcceptInvitationAsync(
                actorId, first.Id.Value, CancellationToken.None));

            // Institution administrators can cancel a pending invitation before
            // it is accepted; the revoked invitation cannot subsequently be used.
            Assert.Null(await institutions.AddMemberAsync(
                ownerId, first.Id.Value, emails[0], "institution_admin", CancellationToken.None));
            Assert.Null(await institutions.RevokeMemberAsync(
                ownerId, first.Id.Value, actorId, CancellationToken.None));
            Assert.Equal("invitation_not_found", await institutions.AcceptInvitationAsync(
                actorId, first.Id.Value, CancellationToken.None));

            Assert.Null(await institutions.AddMemberAsync(
                ownerId, first.Id.Value, emails[2], "institution_viewer", CancellationToken.None));
            Assert.Null(await institutions.AcceptInvitationAsync(
                otherOwnerId, first.Id.Value, CancellationToken.None));
            Assert.Equal("institution_forbidden", await institutions.LinkAcademyAsync(
                otherOwnerId, first.Id.Value, academyId, CancellationToken.None));

            // Viewers can inspect the same tenant-scoped directory and reports
            // as the workspace UI exposes, but every setup mutation is denied.
            Assert.NotNull(await institutions.ListMembersAsync(
                otherOwnerId, first.Id.Value, CancellationToken.None));
            Assert.NotNull(await institutions.ListAcademiesAsync(
                otherOwnerId, first.Id.Value, CancellationToken.None));
            Assert.NotNull(await institutions.GetOverviewReportAsync(
                otherOwnerId, first.Id.Value, CancellationToken.None));
            Assert.Equal("institution_forbidden", await institutions.UpdateProfileAsync(
                otherOwnerId, first.Id.Value, "Viewer must not edit profile",
                """{"ar":"صلاحية مطّلع للقراءة فقط"}""", "GB", CancellationToken.None));
            Assert.Equal("institution_forbidden", await institutions.AddMemberAsync(
                otherOwnerId, first.Id.Value, emails[5], "institution_viewer", CancellationToken.None));
            Assert.Equal("institution_forbidden", await institutions.UnlinkAcademyAsync(
                otherOwnerId, first.Id.Value, academyId, CancellationToken.None));

            Assert.Null(await institutions.RevokeMemberAsync(
                ownerId, first.Id.Value, otherOwnerId, CancellationToken.None));

            // Academic managers may link academies, while finance members are
            // read-only: they can inspect scoped reports but cannot mutate setup.
            Assert.Null(await institutions.AddMemberAsync(
                ownerId, first.Id.Value, emails[3], "institution_academic_manager", CancellationToken.None));
            Assert.Null(await institutions.AcceptInvitationAsync(
                academicManagerId, first.Id.Value, CancellationToken.None));
            Assert.Null(await institutions.AddMemberAsync(
                ownerId, first.Id.Value, emails[4], "institution_finance", CancellationToken.None));
            Assert.Null(await institutions.AcceptInvitationAsync(
                financeId, first.Id.Value, CancellationToken.None));
            Assert.Null(await institutions.LinkAcademyAsync(
                academicManagerId, first.Id.Value, managerAcademyId, CancellationToken.None));
            Assert.Equal("institution_forbidden", await institutions.LinkAcademyAsync(
                financeId, first.Id.Value, managerAcademyId, CancellationToken.None));
            Assert.Equal("institution_forbidden", await institutions.UpdateProfileAsync(
                financeId, first.Id.Value, "Finance must not edit profile",
                """{"ar":"صلاحية مالية للقراءة فقط"}""", "GB", CancellationToken.None));
            Assert.Equal("institution_forbidden", await institutions.AddMemberAsync(
                financeId, first.Id.Value, emails[2], "institution_viewer", CancellationToken.None));
            Assert.Equal("institution_forbidden", await institutions.UnlinkAcademyAsync(
                financeId, first.Id.Value, managerAcademyId, CancellationToken.None));
            Assert.NotNull(await institutions.GetOverviewReportAsync(
                financeId, first.Id.Value, CancellationToken.None));
            await using (var disableReportActor = await dataSource.OpenConnectionAsync())
            await using (var disableAccount = new NpgsqlCommand(
                "UPDATE public.academy_users SET is_active = false WHERE id = @user_id;",
                disableReportActor))
            {
                disableAccount.Parameters.AddWithValue("user_id", financeId);
                Assert.Equal(1, await disableAccount.ExecuteNonQueryAsync());
            }
            Assert.Null(await institutions.GetOverviewReportAsync(
                financeId, first.Id.Value, CancellationToken.None));
            await using (var enableReportActor = await dataSource.OpenConnectionAsync())
            await using (var enableAccount = new NpgsqlCommand(
                "UPDATE public.academy_users SET is_active = true WHERE id = @user_id;",
                enableReportActor))
            {
                enableAccount.Parameters.AddWithValue("user_id", financeId);
                Assert.Equal(1, await enableAccount.ExecuteNonQueryAsync());
            }
            Assert.NotNull(await institutions.GetOverviewReportAsync(
                academicManagerId, first.Id.Value, CancellationToken.None));
            Assert.Equal("institution_forbidden", await institutions.AddMemberAsync(
                academicManagerId, first.Id.Value, emails[2], "institution_viewer", CancellationToken.None));
            Assert.Equal("institution_forbidden", await institutions.UpdateProfileAsync(
                academicManagerId, first.Id.Value, "Manager must not edit profile",
                """{"ar":"مدير أكاديمي"}""", "GB", CancellationToken.None));

            Assert.Null(await institutions.LinkAcademyAsync(
                ownerId, first.Id!.Value, academyId, CancellationToken.None));
            var linkedAcademies = await institutions.ListAcademiesAsync(
                ownerId, first.Id.Value, CancellationToken.None);
            Assert.NotNull(linkedAcademies);
            Assert.Contains(linkedAcademies, item => item.AcademyId == academyId);

            // Institution reports aggregate only academies explicitly linked to
            // this institution and require an active institution membership.
            Assert.Null(await institutions.GetOverviewReportAsync(
                ownerId, second.Id!.Value, CancellationToken.None));
            Assert.Null(await institutions.GetOverviewReportAsync(
                otherOwnerId, first.Id.Value, CancellationToken.None));
            await using (var reportConnection = await dataSource.OpenConnectionAsync())
            {
                await using (var academyMembership = new NpgsqlCommand("""
                    INSERT INTO public.academy_memberships (academy_id, user_id, role, status)
                    VALUES (@academy_id, @user_id, 'student', 'active');
                    """, reportConnection))
                {
                    academyMembership.Parameters.AddWithValue("academy_id", academyId);
                    academyMembership.Parameters.AddWithValue("user_id", actorId);
                    await academyMembership.ExecuteNonQueryAsync();
                }
                var reportEnrollmentId = Guid.NewGuid();
                await using (var enrollment = new NpgsqlCommand("""
                    INSERT INTO public.course_enrollments
                        (id, academy_id, course_id, user_id, status)
                    VALUES (@id, @academy_id, 'institution-report-course', @user_id, 'active');
                    """, reportConnection))
                {
                    enrollment.Parameters.AddWithValue("id", reportEnrollmentId);
                    enrollment.Parameters.AddWithValue("academy_id", academyId);
                    enrollment.Parameters.AddWithValue("user_id", actorId);
                    await enrollment.ExecuteNonQueryAsync();
                }
                await using (var progress = new NpgsqlCommand("""
                    INSERT INTO public.lesson_progress
                        (id, enrollment_id, level_id, lesson_id, state, progress_percent)
                    VALUES
                        (@completed_id, @enrollment_id, 'level-1', 'lesson-1', 'completed', 100),
                        (@active_id, @enrollment_id, 'level-1', 'lesson-2', 'in_progress', 50);
                    """, reportConnection))
                {
                    progress.Parameters.AddWithValue("completed_id", Guid.NewGuid());
                    progress.Parameters.AddWithValue("active_id", Guid.NewGuid());
                    progress.Parameters.AddWithValue("enrollment_id", reportEnrollmentId);
                    await progress.ExecuteNonQueryAsync();
                }
                await using (var attempt = new NpgsqlCommand("""
                    INSERT INTO public.assessment_attempts
                        (id, enrollment_id, assessment_id, assessment_version, answers,
                         score, max_score, passed, submitted_at)
                    VALUES
                        (@id, @enrollment_id, 'final-quiz', 1, '{}'::jsonb,
                         8, 10, true, now());
                    """, reportConnection))
                {
                    attempt.Parameters.AddWithValue("id", Guid.NewGuid());
                    attempt.Parameters.AddWithValue("enrollment_id", reportEnrollmentId);
                    await attempt.ExecuteNonQueryAsync();
                }
            }
            var overview = await institutions.GetOverviewReportAsync(
                ownerId, first.Id.Value, CancellationToken.None);
            Assert.NotNull(overview);
            Assert.Equal(2, (int)overview!.GetType().GetProperty("academyCount")!.GetValue(overview)!);
            Assert.Equal(1, (int)overview.GetType().GetProperty("activeLearnerCount")!.GetValue(overview)!);
            Assert.Equal(1, (int)overview.GetType().GetProperty("activeEnrollmentCount")!.GetValue(overview)!);
            var courseReport = await institutions.GetCourseEnrollmentReportAsync(
                ownerId, first.Id.Value, CancellationToken.None);
            Assert.NotNull(courseReport);
            Assert.Single(courseReport!);
            var courseMetrics = courseReport[0];
            Assert.Equal(academyId, (string)courseMetrics.GetType()
                .GetProperty("academyId")!.GetValue(courseMetrics)!);
            Assert.Equal("institution-report-course", (string)courseMetrics.GetType()
                .GetProperty("courseId")!.GetValue(courseMetrics)!);
            Assert.Equal(1, (int)courseMetrics.GetType()
                .GetProperty("activeEnrollmentCount")!.GetValue(courseMetrics)!);
            Assert.Equal(1, (int)courseMetrics.GetType()
                .GetProperty("enrolledLearnerCount")!.GetValue(courseMetrics)!);
            var progressReport = await institutions.GetCourseProgressReportAsync(
                ownerId, first.Id.Value, CancellationToken.None);
            Assert.NotNull(progressReport);
            var progressMetrics = Assert.Single(progressReport!);
            Assert.Equal(2, (int)progressMetrics.GetType()
                .GetProperty("trackedLessonRecords")!.GetValue(progressMetrics)!);
            Assert.Equal(1, (int)progressMetrics.GetType()
                .GetProperty("completedLessonRecords")!.GetValue(progressMetrics)!);
            Assert.Equal(1, (int)progressMetrics.GetType()
                .GetProperty("inProgressLessonRecords")!.GetValue(progressMetrics)!);
            Assert.Equal(75m, (decimal)progressMetrics.GetType()
                .GetProperty("averageRecordedProgress")!.GetValue(progressMetrics)!);
            Assert.Null(await institutions.GetCourseProgressReportAsync(
                otherOwnerId, first.Id.Value, CancellationToken.None));
            var assessmentReport = await institutions.GetAssessmentPerformanceReportAsync(
                ownerId, first.Id.Value, CancellationToken.None);
            var assessmentMetrics = Assert.Single(assessmentReport!);
            Assert.Equal(1, (int)assessmentMetrics.GetType()
                .GetProperty("totalAttempts")!.GetValue(assessmentMetrics)!);
            Assert.Equal(1, (int)assessmentMetrics.GetType()
                .GetProperty("passedAttempts")!.GetValue(assessmentMetrics)!);
            Assert.Equal(100m, (decimal)assessmentMetrics.GetType()
                .GetProperty("passRatePercent")!.GetValue(assessmentMetrics)!);
            Assert.Equal(80m, (decimal)assessmentMetrics.GetType()
                .GetProperty("averageScorePercent")!.GetValue(assessmentMetrics)!);
            Assert.Null(await institutions.GetAssessmentPerformanceReportAsync(
                otherOwnerId, first.Id.Value, CancellationToken.None));
            var trendReport = await institutions.GetEnrollmentTrendReportAsync(
                ownerId, first.Id.Value, CancellationToken.None);
            Assert.NotNull(trendReport);
            Assert.Equal(12, trendReport!.Count);
            Assert.Equal(1, trendReport.Sum(month =>
                (int)month.GetType().GetProperty("enrollmentCount")!.GetValue(month)!));
            Assert.Null(await institutions.GetCourseEnrollmentReportAsync(
                otherOwnerId, first.Id.Value, CancellationToken.None));
            Assert.Null(await institutions.GetEnrollmentTrendReportAsync(
                otherOwnerId, first.Id.Value, CancellationToken.None));
            await using (var completeConnection = await dataSource.OpenConnectionAsync())
            await using (var completeEnrollment = new NpgsqlCommand("""
                UPDATE public.course_enrollments
                SET status = 'completed', completed_at = now()
                WHERE academy_id = @academy_id AND user_id = @user_id
                  AND course_id = 'institution-report-course';
                """, completeConnection))
            {
                completeEnrollment.Parameters.AddWithValue("academy_id", academyId);
                completeEnrollment.Parameters.AddWithValue("user_id", actorId);
                Assert.Equal(1, await completeEnrollment.ExecuteNonQueryAsync());
            }
            var completedOverview = await institutions.GetOverviewReportAsync(
                ownerId, first.Id.Value, CancellationToken.None);
            Assert.Equal(1, (int)completedOverview!.GetType()
                .GetProperty("completedEnrollmentCount")!.GetValue(completedOverview)!);
            var completedCourseReport = await institutions.GetCourseEnrollmentReportAsync(
                ownerId, first.Id.Value, CancellationToken.None);
            Assert.Equal(1, (int)completedCourseReport![0].GetType()
                .GetProperty("completedEnrollmentCount")!.GetValue(completedCourseReport[0])!);
            Assert.Equal(0, (int)completedCourseReport[0].GetType()
                .GetProperty("activeEnrollmentCount")!.GetValue(completedCourseReport[0])!);

            Assert.Equal("academy_already_linked", await institutions.LinkAcademyAsync(
                otherOwnerId, second.Id!.Value, academyId, CancellationToken.None));
            Assert.Equal("institution_forbidden", await institutions.UnlinkAcademyAsync(
                otherOwnerId, first.Id.Value, academyId, CancellationToken.None));

            Assert.Null(await institutions.UnlinkAcademyAsync(
                ownerId, first.Id.Value, academyId, CancellationToken.None));
            var remainingAcademies = await institutions.ListAcademiesAsync(
                ownerId, first.Id.Value, CancellationToken.None);
            Assert.NotNull(remainingAcademies);
            Assert.Single(remainingAcademies!);
            Assert.Equal(managerAcademyId, remainingAcademies![0].AcademyId);

            Assert.Equal("same_owner", await institutions.TransferOwnershipAsync(
                ownerId, first.Id.Value, ownerId, CancellationToken.None));
            Assert.Equal("new_owner_must_be_active_member",
                await institutions.TransferOwnershipAsync(
                    ownerId, first.Id.Value, otherOwnerId, CancellationToken.None));
            Assert.Null(await institutions.AddMemberAsync(
                ownerId, first.Id.Value, emails[2], "institution_viewer", CancellationToken.None));
            Assert.Null(await institutions.AcceptInvitationAsync(
                otherOwnerId, first.Id.Value, CancellationToken.None));
            Assert.Equal("institution_owner_required", await institutions.TransferOwnershipAsync(
                actorId, first.Id.Value, otherOwnerId, CancellationToken.None));
            Assert.Equal("institution_forbidden", await institutions.AddMemberAsync(
                otherOwnerId, first.Id.Value, emails[1], "institution_admin", CancellationToken.None));
            Assert.NotNull(await institutions.GetOverviewReportAsync(
                otherOwnerId, first.Id.Value, CancellationToken.None));

            // An active viewer is still ineligible to become owner. The owner
            // must explicitly promote that member to institution_admin first.
            Assert.Equal("new_owner_must_be_active_member",
                await institutions.TransferOwnershipAsync(
                    ownerId, first.Id.Value, otherOwnerId, CancellationToken.None));
            Assert.Null(await institutions.RevokeMemberAsync(
                ownerId, first.Id.Value, otherOwnerId, CancellationToken.None));
            Assert.Null(await institutions.AddMemberAsync(
                ownerId, first.Id.Value, emails[2], "institution_admin", CancellationToken.None));
            Assert.Null(await institutions.AcceptInvitationAsync(
                otherOwnerId, first.Id.Value, CancellationToken.None));
            Assert.Null(await institutions.TransferOwnershipAsync(
                ownerId, first.Id.Value, otherOwnerId, CancellationToken.None));
            var newOwnerInstitutions = await institutions.ListForUserAsync(
                otherOwnerId, CancellationToken.None);
            Assert.Contains(newOwnerInstitutions,
                item => item.InstitutionId == first.Id.Value && item.Role == "institution_owner");
            var previousOwnerInstitutions = await institutions.ListForUserAsync(
                ownerId, CancellationToken.None);
            Assert.Contains(previousOwnerInstitutions,
                item => item.InstitutionId == first.Id.Value && item.Role == "institution_admin");
            var recoveryCandidates = await institutions.ListRecoveryCandidatesAsync(
                first.Id.Value, CancellationToken.None);
            Assert.Contains(recoveryCandidates!,
                item => item.UserId == ownerId && item.Role == "institution_admin");
            Assert.DoesNotContain(recoveryCandidates!,
                item => item.UserId == otherOwnerId);

            Assert.Equal("invalid_recovery_reason", await institutions.RecoverOwnershipAsync(
                actorId, first.Id.Value, ownerId, "lost access", CancellationToken.None));
            Assert.Equal("recovery_target_must_be_active_member", await institutions.RecoverOwnershipAsync(
                actorId, first.Id.Value, Guid.NewGuid(),
                "Verified owner recovery after account access failure", CancellationToken.None));
            Assert.Equal("owner_recovery_not_eligible", await institutions.RecoverOwnershipAsync(
                actorId, first.Id.Value, ownerId,
                "Verified by platform support after documented owner access loss.",
                CancellationToken.None));
            await using (var disableOwnerConnection = await dataSource.OpenConnectionAsync())
            await using (var disableOwner = new NpgsqlCommand("""
                UPDATE public.academy_users SET is_active = false WHERE id = @owner_id;
                """, disableOwnerConnection))
            {
                disableOwner.Parameters.AddWithValue("owner_id", otherOwnerId);
                Assert.Equal(1, await disableOwner.ExecuteNonQueryAsync());
            }
            Assert.Null(await institutions.RecoverOwnershipAsync(
                actorId, first.Id.Value, ownerId,
                "Verified by platform support after documented owner access loss.",
                CancellationToken.None));
            var recoveredOwnerInstitutions = await institutions.ListForUserAsync(
                ownerId, CancellationToken.None);
            Assert.Contains(recoveredOwnerInstitutions,
                item => item.InstitutionId == first.Id.Value && item.Role == "institution_owner");
            await using (var demotedOwnerConnection = await dataSource.OpenConnectionAsync())
            await using (var demotedOwner = new NpgsqlCommand("""
                SELECT role, status
                FROM public.institution_memberships
                WHERE institution_id = @institution_id AND user_id = @owner_id;
                """, demotedOwnerConnection))
            {
                demotedOwner.Parameters.AddWithValue("institution_id", first.Id.Value);
                demotedOwner.Parameters.AddWithValue("owner_id", otherOwnerId);
                await using var reader = await demotedOwner.ExecuteReaderAsync();
                Assert.True(await reader.ReadAsync());
                Assert.Equal("institution_admin", reader.GetString(0));
                Assert.Equal("active", reader.GetString(1));
            }
            await using (var recoveryAuditConnection = await dataSource.OpenConnectionAsync())
            await using (var recoveryAudit = new NpgsqlCommand("""
                SELECT action, metadata->>'reason'
                FROM public.institution_audit_events
                WHERE institution_id = @institution_id
                  AND action = 'institution.ownership_recovered'
                ORDER BY created_at DESC
                LIMIT 1;
                """, recoveryAuditConnection))
            {
                recoveryAudit.Parameters.AddWithValue("institution_id", first.Id.Value);
                await using var reader = await recoveryAudit.ExecuteReaderAsync();
                Assert.True(await reader.ReadAsync());
                Assert.Equal("institution.ownership_recovered", reader.GetString(0));
                Assert.Equal(
                    "Verified by platform support after documented owner access loss.",
                    reader.GetString(1));
            }

            Assert.Equal("invalid_institution_status", await institutions.SetStatusAsync(
                actorId, first.Id.Value, "deleted", CancellationToken.None));
            Assert.Null(await institutions.SetStatusAsync(
                actorId, first.Id.Value, "suspended", CancellationToken.None));
            Assert.Empty(await institutions.ListForUserAsync(ownerId, CancellationToken.None));
            Assert.Null(await institutions.SetStatusAsync(
                actorId, first.Id.Value, "active", CancellationToken.None));
            Assert.Contains(await institutions.ListForUserAsync(ownerId, CancellationToken.None),
                item => item.InstitutionId == first.Id.Value);

            Assert.Null(await institutions.SetStatusAsync(
                actorId, second.Id!.Value, "archived", CancellationToken.None));
            Assert.Equal("institution_not_found_or_archived", await institutions.SetStatusAsync(
                actorId, second.Id.Value, "active", CancellationToken.None));
        }
        finally
        {
            await using var connection = await dataSource.OpenConnectionAsync();
            await using (var deleteInstitutions = new NpgsqlCommand(
                "DELETE FROM public.institutions WHERE slug = @slug OR slug = @other_slug;", connection))
            {
                deleteInstitutions.Parameters.AddWithValue("slug", slug);
                deleteInstitutions.Parameters.AddWithValue("other_slug", otherSlug);
                await deleteInstitutions.ExecuteNonQueryAsync();
            }
            await using (var deleteAcademy = new NpgsqlCommand(
                "DELETE FROM public.academies WHERE id = ANY(@academy_ids);", connection))
            {
                deleteAcademy.Parameters.AddWithValue("academy_ids", new[] { academyId, managerAcademyId });
                await deleteAcademy.ExecuteNonQueryAsync();
            }
            await using var deleteUsers = new NpgsqlCommand(
                "DELETE FROM public.academy_users WHERE id = ANY(@user_ids);", connection);
            deleteUsers.Parameters.AddWithValue("user_ids", new[]
                { actorId, ownerId, otherOwnerId, academicManagerId, financeId, invitationObserverId });
            await deleteUsers.ExecuteNonQueryAsync();
        }
    }
    [PostgresFact]
    public async Task Registration_backfills_display_name_for_legacy_account_without_overwriting_existing_name()
    {
        var connectionString = Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING")
            ?? throw new InvalidOperationException(
                "PostgreSQL integration tests require ACADEMIYAT_TEST_CONNECTION_STRING.");

        var configuration = new ConfigurationManager();
        configuration["ConnectionStrings:Academiyat"] = connectionString;
        await using var store = new IdentityStore(configuration, NullLogger<IdentityStore>.Instance);
        await store.InitializeAsync(configuration);

        var userId = Guid.NewGuid();
        var academyId = $"legacy-name-{userId:N}";
        var email = $"legacy-name-{userId:N}@example.invalid";
        var originalPassword = "CurrentStrongPassword123!";
        var legacyUser = new AcademyUser(userId, email, "student", false, DateTimeOffset.UtcNow);
        var hasher = new Microsoft.AspNetCore.Identity.PasswordHasher<AcademyUser>();
        var passwordHash = hasher.HashPassword(legacyUser, originalPassword);

        await using var dataSource = NpgsqlDataSource.Create(connectionString);
        await using (var connection = await dataSource.OpenConnectionAsync())
        {
            await using var createAcademy = new NpgsqlCommand("""
                INSERT INTO academies (id, display_name, stage, registration_mode, status)
                VALUES (@id, '"Legacy academy"'::jsonb, 'professional', 'open', 'active');
                """, connection);
            createAcademy.Parameters.AddWithValue("id", academyId);
            await createAcademy.ExecuteNonQueryAsync();

            await using var createUser = new NpgsqlCommand("""
                INSERT INTO academy_users
                    (id, email, display_name, normalized_email, password_hash, global_role)
                VALUES (@id, @email, '', @normalized, @hash, 'student');
                """, connection);
            createUser.Parameters.AddWithValue("id", userId);
            createUser.Parameters.AddWithValue("email", email);
            createUser.Parameters.AddWithValue("normalized", email.ToUpperInvariant());
            createUser.Parameters.AddWithValue("hash", passwordHash);
            await createUser.ExecuteNonQueryAsync();
        }

        try
        {
            var (updatedUser, _, error) = await store.RegisterForAcademyAsync(
                email, originalPassword, academyId, "Legacy learner", CancellationToken.None);
            Assert.Null(error);
            Assert.NotNull(updatedUser);
            Assert.Equal("Legacy learner", updatedUser.DisplayName);

            var secondAcademyId = $"{academyId}-second";
            await using (var connection = await dataSource.OpenConnectionAsync())
            await using (var createAcademy = new NpgsqlCommand("""
                INSERT INTO academies (id, display_name, stage, registration_mode, status)
                VALUES (@id, '"Second academy"'::jsonb, 'professional', 'open', 'active');
                """, connection))
            {
                createAcademy.Parameters.AddWithValue("id", secondAcademyId);
                await createAcademy.ExecuteNonQueryAsync();
            }

            var (sameUser, _, secondError) = await store.RegisterForAcademyAsync(
                email, originalPassword, secondAcademyId, "A different submitted name", CancellationToken.None);
            Assert.Null(secondError);
            Assert.NotNull(sameUser);
            Assert.Equal("Legacy learner", sameUser.DisplayName);
        }
        finally
        {
            await using var connection = await dataSource.OpenConnectionAsync();
            await using var deleteAcademies = new NpgsqlCommand(
                "DELETE FROM academies WHERE id = @id OR id = @second_id;", connection);
            deleteAcademies.Parameters.AddWithValue("id", academyId);
            deleteAcademies.Parameters.AddWithValue("second_id", $"{academyId}-second");
            await deleteAcademies.ExecuteNonQueryAsync();

            await using var deleteUser = new NpgsqlCommand(
                "DELETE FROM academy_users WHERE id = @id;", connection);
            deleteUser.Parameters.AddWithValue("id", userId);
            await deleteUser.ExecuteNonQueryAsync();
        }
    }
}

/// <summary>
/// Marks database integration tests as skipped when no PostgreSQL test database is configured.
/// This prevents an unexecuted integration test from being reported as a passing test.
/// </summary>
public sealed class PostgresFactAttribute : FactAttribute
{
    public PostgresFactAttribute()
    {
        if (string.IsNullOrWhiteSpace(
            Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING")))
        {
            Skip = "Set ACADEMIYAT_TEST_CONNECTION_STRING to run PostgreSQL integration tests.";
        }
    }
    [PostgresFact]
    public async Task Institution_finance_ledger_is_scoped_idempotent_immutable_and_records_refunds()
    {
        var connectionString = Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING")
            ?? throw new InvalidOperationException(
                "PostgreSQL integration tests require ACADEMIYAT_TEST_CONNECTION_STRING.");

        var configuration = new ConfigurationManager();
        configuration["ConnectionStrings:Academiyat"] = connectionString;
        await using var identity = new IdentityStore(configuration, NullLogger<IdentityStore>.Instance);
        await identity.InitializeAsync(configuration);
        await using var finance = new InstitutionFinanceStore(configuration);
        await using var dataSource = NpgsqlDataSource.Create(connectionString);

        var ownerId = Guid.NewGuid();
        var adminId = Guid.NewGuid();
        var financeId = Guid.NewGuid();
        var managerId = Guid.NewGuid();
        var viewerId = Guid.NewGuid();
        var otherFinanceId = Guid.NewGuid();
        var learnerId = Guid.NewGuid();
        var institutionId = Guid.NewGuid();
        var otherInstitutionId = Guid.NewGuid();
        var academyId = $"finance-academy-{Guid.NewGuid():N}";
        var otherAcademyId = $"finance-academy-{Guid.NewGuid():N}";
        var orderId = Guid.NewGuid();
        var historicalOrderId = Guid.NewGuid();
        var emails = new[]
        {
            $"finance-owner-{ownerId:N}@example.invalid",
            $"finance-admin-{adminId:N}@example.invalid",
            $"finance-role-{financeId:N}@example.invalid",
            $"finance-manager-{managerId:N}@example.invalid",
            $"finance-viewer-{viewerId:N}@example.invalid",
            $"finance-other-{otherFinanceId:N}@example.invalid",
            $"finance-learner-{learnerId:N}@example.invalid"
        };

        try
        {
            await using (var connection = await dataSource.OpenConnectionAsync())
            {
                var ids = new[] { ownerId, adminId, financeId, managerId, viewerId, otherFinanceId, learnerId };
                for (var index = 0; index < ids.Length; index++)
                {
                    await using var createUser = new NpgsqlCommand("""
                        INSERT INTO public.academy_users
                            (id, email, normalized_email, password_hash, global_role, email_confirmed, is_active)
                        VALUES (@id, @email, @normalized, 'integration-test-only', 'student', true, true);
                        """, connection);
                    createUser.Parameters.AddWithValue("id", ids[index]);
                    createUser.Parameters.AddWithValue("email", emails[index]);
                    createUser.Parameters.AddWithValue("normalized", emails[index].ToUpperInvariant());
                    await createUser.ExecuteNonQueryAsync();
                }

                foreach (var tuple in new[] { (institutionId, "finance-one"), (otherInstitutionId, "finance-two") })
                {
                    await using var createInstitution = new NpgsqlCommand("""
                        INSERT INTO public.institutions (id, slug, legal_name, status, created_by)
                        VALUES (@id, @slug, 'Finance integration test', 'active', @actor);
                        """, connection);
                    createInstitution.Parameters.AddWithValue("id", tuple.Item1);
                    createInstitution.Parameters.AddWithValue("slug", $"{tuple.Item2}-{tuple.Item1:N}");
                    createInstitution.Parameters.AddWithValue("actor", ownerId);
                    await createInstitution.ExecuteNonQueryAsync();
                }

                foreach (var membership in new[]
                {
                    (institutionId, ownerId, "institution_owner"),
                    (institutionId, adminId, "institution_admin"),
                    (institutionId, financeId, "institution_finance"),
                    (institutionId, managerId, "institution_academic_manager"),
                    (institutionId, viewerId, "institution_viewer"),
                    (otherInstitutionId, otherFinanceId, "institution_finance")
                })
                {
                    await using var addMember = new NpgsqlCommand("""
                        INSERT INTO public.institution_memberships
                            (institution_id, user_id, role, status, joined_at)
                        VALUES (@institution, @user, @role, 'active', now());
                        """, connection);
                    addMember.Parameters.AddWithValue("institution", membership.Item1);
                    addMember.Parameters.AddWithValue("user", membership.Item2);
                    addMember.Parameters.AddWithValue("role", membership.Item3);
                    await addMember.ExecuteNonQueryAsync();
                }

                foreach (var id in new[] { academyId, otherAcademyId })
                {
                    await using var createAcademy = new NpgsqlCommand("""
                        INSERT INTO public.academies (id, display_name, stage, registration_mode, status)
                        VALUES (@id, '{"en":"Finance test academy"}'::jsonb,
                                'professional', 'approval', 'active');
                        """, connection);
                    createAcademy.Parameters.AddWithValue("id", id);
                    await createAcademy.ExecuteNonQueryAsync();
                }

                await using (var linkAcademy = new NpgsqlCommand("""
                    INSERT INTO public.institution_academies (academy_id, institution_id)
                    VALUES (@academy, @institution);
                    """, connection))
                {
                    linkAcademy.Parameters.AddWithValue("academy", academyId);
                    linkAcademy.Parameters.AddWithValue("institution", institutionId);
                    await linkAcademy.ExecuteNonQueryAsync();
                }

                await using (var learnerMembership = new NpgsqlCommand("""
                    INSERT INTO public.academy_memberships (academy_id, user_id, role, status)
                    VALUES (@academy, @learner, 'student', 'active');
                    """, connection))
                {
                    learnerMembership.Parameters.AddWithValue("academy", academyId);
                    learnerMembership.Parameters.AddWithValue("learner", learnerId);
                    await learnerMembership.ExecuteNonQueryAsync();
                }

                await using (var orderTransaction = await connection.BeginTransactionAsync())
                {
                    await using var createOrder = new NpgsqlCommand("""
                    INSERT INTO public.marketplace_course_orders
                        (id, learner_user_id, academy_id, idempotency_key, currency_code,
                         subtotal_minor, discount_minor, total_minor, status, payment_method,
                         course_snapshot)
                    VALUES (@id, @learner, @academy, @key, 'USD',
                            10000, 0, 10000, 'pending_manual_review', 'in_person',
                            '{"courseId":"finance-test-course","title":{"en":"Finance test course"},"pricing":{"currencyCode":"USD","amountMinor":10000,"discountMinor":0,"totalMinor":10000}}'::jsonb);
                    """, connection, orderTransaction);
                createOrder.Parameters.AddWithValue("id", orderId);
                createOrder.Parameters.AddWithValue("learner", learnerId);
                createOrder.Parameters.AddWithValue("academy", academyId);
                createOrder.Parameters.AddWithValue("key", $"finance-order-{orderId:N}");
                    await createOrder.ExecuteNonQueryAsync();

                    await using (var createOrderItem = new NpgsqlCommand("""
                    INSERT INTO public.marketplace_course_order_items
                        (id, order_id, course_id, course_title, unit_amount_minor,
                         discount_amount_minor, line_total_minor)
                    VALUES (@id, @order, 'finance-test-course',
                            '{"en":"Finance test course"}'::jsonb, 10000, 0, 10000);
                    """, connection, orderTransaction))
                {
                        createOrderItem.Parameters.AddWithValue("id", Guid.NewGuid());
                    createOrderItem.Parameters.AddWithValue("order", orderId);
                        await createOrderItem.ExecuteNonQueryAsync();
                }

                    await orderTransaction.CommitAsync();
                }

                await using var settleOrder = new NpgsqlCommand("""
                    UPDATE public.marketplace_course_orders
                    SET status = 'paid', paid_at = now(), updated_at = now()
                    WHERE id = @id;
                    """, connection);
                settleOrder.Parameters.AddWithValue("id", orderId);
                Assert.Equal(1, await settleOrder.ExecuteNonQueryAsync());

                await using (var oldAcademyMembership = new NpgsqlCommand("""
                    INSERT INTO public.academy_memberships (academy_id, user_id, role, status)
                    VALUES (@academy, @learner, 'student', 'active');
                    """, connection))
                {
                    oldAcademyMembership.Parameters.AddWithValue("academy", otherAcademyId);
                    oldAcademyMembership.Parameters.AddWithValue("learner", learnerId);
                    await oldAcademyMembership.ExecuteNonQueryAsync();
                }

                await using (var historicalTransaction = await connection.BeginTransactionAsync())
                {
                    await using (var oldOrder = new NpgsqlCommand("""
                    INSERT INTO public.marketplace_course_orders
                        (id, learner_user_id, academy_id, idempotency_key, currency_code,
                         subtotal_minor, discount_minor, total_minor, status, payment_method,
                         course_snapshot)
                    VALUES (@id, @learner, @academy, @key, 'USD',
                            2000, 0, 2000, 'pending_manual_review', 'in_person',
                            '{"courseId":"historic-finance-test-course","title":{"en":"Historic finance course"},"pricing":{"currencyCode":"USD","amountMinor":2000,"discountMinor":0,"totalMinor":2000}}'::jsonb);
                    """, connection, historicalTransaction))
                {
                    oldOrder.Parameters.AddWithValue("id", historicalOrderId);
                    oldOrder.Parameters.AddWithValue("learner", learnerId);
                    oldOrder.Parameters.AddWithValue("academy", otherAcademyId);
                    oldOrder.Parameters.AddWithValue("key", $"finance-historic-order-{historicalOrderId:N}");
                        await oldOrder.ExecuteNonQueryAsync();
                }

                    await using (var createHistoricalOrderItem = new NpgsqlCommand("""
                    INSERT INTO public.marketplace_course_order_items
                        (id, order_id, course_id, course_title, unit_amount_minor,
                         discount_amount_minor, line_total_minor)
                    VALUES (@id, @order, 'historic-finance-test-course',
                            '{"en":"Historic finance course"}'::jsonb, 2000, 0, 2000);
                    """, connection, historicalTransaction))
                {
                        createHistoricalOrderItem.Parameters.AddWithValue("id", Guid.NewGuid());
                    createHistoricalOrderItem.Parameters.AddWithValue("order", historicalOrderId);
                        await createHistoricalOrderItem.ExecuteNonQueryAsync();
                }

                    await historicalTransaction.CommitAsync();
                }

                await using (var settleHistoricalOrder = new NpgsqlCommand("""
                    UPDATE public.marketplace_course_orders
                    SET status = 'paid', paid_at = now(), updated_at = now()
                    WHERE id = @id;
                    """, connection))
                {
                    settleHistoricalOrder.Parameters.AddWithValue("id", historicalOrderId);
                    await settleHistoricalOrder.ExecuteNonQueryAsync();
                }

                // Linking after settlement must not backfill or reassign historical revenue.
                await using (var lateLink = new NpgsqlCommand("""
                    INSERT INTO public.institution_academies (academy_id, institution_id)
                    VALUES (@academy, @institution);
                    """, connection))
                {
                    lateLink.Parameters.AddWithValue("academy", otherAcademyId);
                    lateLink.Parameters.AddWithValue("institution", institutionId);
                    await lateLink.ExecuteNonQueryAsync();
                }
            }

            var ledger = await finance.GetLedgerAsync(
                financeId, institutionId, "usd", null, null, 1, 25, CancellationToken.None);
            Assert.NotNull(ledger);
            Assert.Equal(1L, ledger.TotalEntries);
            Assert.Single(ledger.Entries);
            Assert.Equal("course_revenue", ledger.Entries[0].EntryType);
            Assert.Equal("course_revenue", ledger.Entries[0].AccountKey);
            Assert.Equal("Course revenue", ledger.Entries[0].AccountName);
            Assert.Equal(10000L, ledger.Entries[0].AmountMinor);

            var adminLedger = await finance.GetLedgerAsync(
                adminId, institutionId, null, null, null, 1, 25, CancellationToken.None);
            Assert.NotNull(adminLedger);
            Assert.Equal(1L, adminLedger.TotalEntries);

            var eurExpense = await finance.CreateManualEntryAsync(
                financeId, institutionId, "expense", "debit", "EUR", 300,
                $"finance-eur-{Guid.NewGuid():N}", "Separate EUR currency balance",
                "expense-eur-001", academyId, CancellationToken.None);
            Assert.Null(eurExpense.Error);
            Assert.NotNull(eurExpense.EntryId);

            // Currency filtering narrows ledger rows but balances remain separated
            // by currency rather than converting or combining unlike currencies.
            var filteredLedger = await finance.GetLedgerAsync(
                financeId, institutionId, "USD", null, null, 1, 25, CancellationToken.None);
            Assert.NotNull(filteredLedger);
            Assert.All(filteredLedger.Entries, entry => Assert.Equal("USD", entry.CurrencyCode));
            using (var balancesJson = JsonDocument.Parse(JsonSerializer.Serialize(filteredLedger.CurrencyBalances)))
            {
                var currencies = balancesJson.RootElement.EnumerateArray()
                    .Select(item => item.GetProperty("currencyCode").GetString())
                    .ToHashSet(StringComparer.Ordinal);
                Assert.Contains("USD", currencies);
                Assert.Contains("EUR", currencies);
            }

            Assert.Null(await finance.GetLedgerAsync(
                managerId, institutionId, null, null, null, 1, 25, CancellationToken.None));
            Assert.Null(await finance.GetLedgerAsync(
                viewerId, institutionId, null, null, null, 1, 25, CancellationToken.None));
            Assert.Null(await finance.GetLedgerAsync(
                otherFinanceId, institutionId, null, null, null, 1, 25, CancellationToken.None));

            var expense = await finance.CreateManualEntryAsync(
                financeId, institutionId, "expense", "debit", "USD", 500,
                $"finance-exp-{Guid.NewGuid():N}", "Institution operating expense",
                "expense-invoice-001", academyId, CancellationToken.None);
            Assert.Null(expense.Error);
            Assert.NotNull(expense.EntryId);

            var idempotencyKey = $"finance-idem-{Guid.NewGuid():N}";
            var firstPost = await finance.CreateManualEntryAsync(
                financeId, institutionId, "expense", "debit", "USD", 250,
                idempotencyKey, "Duplicate-safe finance expense",
                "expense-invoice-002", academyId, CancellationToken.None);
            var replayPost = await finance.CreateManualEntryAsync(
                financeId, institutionId, "expense", "debit", "USD", 250,
                idempotencyKey, "Duplicate-safe finance expense",
                "expense-invoice-002", academyId, CancellationToken.None);
            Assert.Null(firstPost.Error);
            Assert.Equal(firstPost.EntryId, replayPost.EntryId);

            // Concurrent first-use requests with the same tenant-scoped key must
            // serialize and return the same immutable ledger entry.
            var concurrentKey = $"finance-concurrent-{Guid.NewGuid():N}";
            var concurrentPosts = await Task.WhenAll(
                finance.CreateManualEntryAsync(
                    financeId, institutionId, "expense", "debit", "USD", 175,
                    concurrentKey, "Concurrent idempotency verification",
                    "expense-invoice-concurrent", academyId, CancellationToken.None),
                finance.CreateManualEntryAsync(
                    financeId, institutionId, "expense", "debit", "USD", 175,
                    concurrentKey, "Concurrent idempotency verification",
                    "expense-invoice-concurrent", academyId, CancellationToken.None));
            Assert.All(concurrentPosts, result => Assert.Null(result.Error));
            Assert.NotNull(concurrentPosts[0].EntryId);
            Assert.Equal(concurrentPosts[0].EntryId, concurrentPosts[1].EntryId);

            var conflictingReplay = await finance.CreateManualEntryAsync(
                financeId, institutionId, "expense", "debit", "USD", 251,
                idempotencyKey, "Duplicate-safe finance expense",
                "expense-invoice-002", academyId, CancellationToken.None);
            Assert.Equal("idempotency_key_conflict", conflictingReplay.Error);

            var deniedPost = await finance.CreateManualEntryAsync(
                managerId, institutionId, "expense", "debit", "USD", 100,
                $"finance-denied-{Guid.NewGuid():N}", "Unauthorized manager expense",
                null, academyId, CancellationToken.None);
            Assert.Equal("institution_finance_forbidden", deniedPost.Error);

            var crossTenantRefund = await finance.RecordRefundAsync(
                otherFinanceId, otherInstitutionId, orderId, "USD", 100,
                $"finance-refund-cross-{Guid.NewGuid():N}", "Cross-tenant refund attempt",
                "external-refund-cross", CancellationToken.None);
            Assert.Equal("paid_institution_order_not_found", crossTenantRefund.Error);

            var firstRefundKey = $"finance-refund-{Guid.NewGuid():N}";
            var firstRefund = await finance.RecordRefundAsync(
                financeId, institutionId, orderId, "USD", 3000,
                firstRefundKey, "First approved refund",
                "external-refund-001", CancellationToken.None);
            Assert.Null(firstRefund.Error);

            var refundReplay = await finance.RecordRefundAsync(
                financeId, institutionId, orderId, "USD", 3000,
                firstRefundKey, "First approved refund",
                "external-refund-001", CancellationToken.None);
            Assert.Null(refundReplay.Error);
            Assert.Equal(firstRefund.EntryId, refundReplay.EntryId);

            var conflictingRefundReplay = await finance.RecordRefundAsync(
                financeId, institutionId, orderId, "USD", 3100,
                firstRefundKey, "First approved refund",
                "external-refund-001", CancellationToken.None);
            Assert.Equal("idempotency_key_conflict", conflictingRefundReplay.Error);

            var excessiveRefund = await finance.RecordRefundAsync(
                financeId, institutionId, orderId, "USD", 7001,
                $"finance-refund-{Guid.NewGuid():N}", "Refund above remaining captured amount",
                "external-refund-excess", CancellationToken.None);
            Assert.Equal("refund_exceeds_paid_amount", excessiveRefund.Error);

            var finalRefund = await finance.RecordRefundAsync(
                financeId, institutionId, orderId, "USD", 7000,
                $"finance-refund-{Guid.NewGuid():N}", "Final approved refund",
                "external-refund-002", CancellationToken.None);
            Assert.Null(finalRefund.Error);

            var reversalKey = $"finance-reversal-{Guid.NewGuid():N}";
            var reversal = await finance.ReverseEntryAsync(
                financeId, institutionId, expense.EntryId!.Value, reversalKey,
                "Reverse the posted operating expense", "reversal-ref-001", CancellationToken.None);
            var reversalReplay = await finance.ReverseEntryAsync(
                financeId, institutionId, expense.EntryId.Value, reversalKey,
                "Reverse the posted operating expense", "reversal-ref-001", CancellationToken.None);
            Assert.Null(reversal.Error);
            Assert.Equal(reversal.EntryId, reversalReplay.EntryId);

            var secondReversal = await finance.ReverseEntryAsync(
                financeId, institutionId, expense.EntryId.Value,
                $"finance-reversal-{Guid.NewGuid():N}", "Attempt a second reversal",
                "reversal-ref-002", CancellationToken.None);
            Assert.Equal("ledger_entry_already_reversed", secondReversal.Error);

            var revenueEntryId = ledger.Entries.Single().Id;
            var revenueReversal = await finance.ReverseEntryAsync(
                financeId, institutionId, revenueEntryId,
                $"finance-reversal-{Guid.NewGuid():N}", "Attempt to reverse captured revenue",
                "reversal-ref-revenue", CancellationToken.None);
            Assert.Equal("ledger_entry_not_reversible", revenueReversal.Error);

            var adjustment = await finance.CreateManualEntryAsync(
                financeId, institutionId, "adjustment", "credit", "GBP", 1000,
                $"finance-adjustment-{Guid.NewGuid():N}", "Opening reconciliation adjustment",
                "reconciliation-GBP-001", null, CancellationToken.None);
            Assert.Null(adjustment.Error);

            var finalLedger = await finance.GetLedgerAsync(
                ownerId, institutionId, null, null, null, 1, 25, CancellationToken.None);
            Assert.NotNull(finalLedger);
            Assert.Equal(9L, finalLedger.TotalEntries);
            Assert.Equal(3, finalLedger.CurrencyBalances.Count);
            var balances = finalLedger.CurrencyBalances.ToDictionary(
                item => (string)item.GetType().GetProperty("currencyCode")!.GetValue(item)!,
                item => (long)item.GetType().GetProperty("balanceMinor")!.GetValue(item)!);
            Assert.Equal(-425L, balances["USD"]);
            Assert.Equal(1000L, balances["GBP"]);
            Assert.Equal("reversed", finalLedger.Entries.Single(
                entry => entry.Id == expense.EntryId!.Value).Status);
            Assert.Equal(expense.EntryId, finalLedger.Entries.Single(
                entry => entry.Id == reversal.EntryId!.Value).ReversalOfEntryId);

            var gbpLedger = await finance.GetLedgerAsync(
                ownerId, institutionId, "GBP", null, null, 1, 25, CancellationToken.None);
            Assert.NotNull(gbpLedger);
            Assert.Equal(1L, gbpLedger.TotalEntries);
            Assert.Equal("GBP", gbpLedger.Entries.Single().CurrencyCode);
            Assert.Equal(3, gbpLedger.CurrencyBalances.Count);

            var exportedStatement = await finance.ExportLedgerAsync(
                ownerId, institutionId, "USD", null, null, CancellationToken.None);
            Assert.Null(exportedStatement.Error);
            Assert.Equal(7, exportedStatement.Entries!.Count);
            var deniedExport = await finance.ExportLedgerAsync(
                managerId, institutionId, null, null, null, CancellationToken.None);
            Assert.Equal("institution_finance_forbidden", deniedExport.Error);

            var futureLedger = await finance.GetLedgerAsync(
                ownerId, institutionId, null, DateTimeOffset.UtcNow.AddDays(1), null,
                1, 25, CancellationToken.None);
            Assert.NotNull(futureLedger);
            Assert.Equal(0L, futureLedger.TotalEntries);
            Assert.Empty(futureLedger.Entries);

            await using (var connection = await dataSource.OpenConnectionAsync())
            {
                await using var orderStatus = new NpgsqlCommand(
                    "SELECT status FROM public.marketplace_course_orders WHERE id = @id;", connection);
                orderStatus.Parameters.AddWithValue("id", orderId);
                Assert.Equal("refunded", (string?)await orderStatus.ExecuteScalarAsync());

                Assert.NotNull(firstPost.EntryId);
                await using var mutate = new NpgsqlCommand("""
                    UPDATE public.institution_finance_ledger_entries
                    SET amount_minor = amount_minor + 1
                    WHERE id = @id;
                    """, connection);
                mutate.Parameters.AddWithValue("id", firstPost.EntryId.Value);
                var exception = await Assert.ThrowsAsync<PostgresException>(
                    () => mutate.ExecuteNonQueryAsync());
                Assert.Equal("55000", exception.SqlState);
            }
        }
        finally
        {
            await using var connection = await dataSource.OpenConnectionAsync();
            await using (var disableImmutability = new NpgsqlCommand("""
                ALTER TABLE public.institution_finance_ledger_entries
                    DISABLE TRIGGER trg_institution_finance_ledger_immutable;
                ALTER TABLE public.marketplace_course_order_items
                    DISABLE TRIGGER trg_marketplace_course_order_items_immutable;
                ALTER TABLE public.marketplace_course_payment_events
                    DISABLE TRIGGER trg_marketplace_course_payment_events_immutable;
                """, connection))
                await disableImmutability.ExecuteNonQueryAsync();

            try
            {
                await using (var deleteLedger = new NpgsqlCommand("""
                    DELETE FROM public.institution_finance_ledger_entries
                    WHERE institution_id IN (@institution, @other_institution);
                    """, connection))
                {
                    deleteLedger.Parameters.AddWithValue("institution", institutionId);
                    deleteLedger.Parameters.AddWithValue("other_institution", otherInstitutionId);
                    await deleteLedger.ExecuteNonQueryAsync();
                }
                await using (var deleteInstitutions = new NpgsqlCommand("""
                    DELETE FROM public.institutions WHERE id IN (@institution, @other_institution);
                    """, connection))
                {
                    deleteInstitutions.Parameters.AddWithValue("institution", institutionId);
                    deleteInstitutions.Parameters.AddWithValue("other_institution", otherInstitutionId);
                    await deleteInstitutions.ExecuteNonQueryAsync();
                }
                await using (var deletePaymentEvents = new NpgsqlCommand(
                    "DELETE FROM public.marketplace_course_payment_events WHERE order_id = ANY(@ids);", connection))
                {
                    deletePaymentEvents.Parameters.AddWithValue("ids", new[] { orderId, historicalOrderId });
                    await deletePaymentEvents.ExecuteNonQueryAsync();
                }
                await using (var deleteOrderItems = new NpgsqlCommand(
                    "DELETE FROM public.marketplace_course_order_items WHERE order_id = ANY(@ids);", connection))
                {
                    deleteOrderItems.Parameters.AddWithValue("ids", new[] { orderId, historicalOrderId });
                    await deleteOrderItems.ExecuteNonQueryAsync();
                }
                await using (var deleteOrder = new NpgsqlCommand(
                    "DELETE FROM public.marketplace_course_orders WHERE id = ANY(@ids);", connection))
                {
                    deleteOrder.Parameters.AddWithValue("ids", new[] { orderId, historicalOrderId });
                    await deleteOrder.ExecuteNonQueryAsync();
                }
                await using (var deleteAcademies = new NpgsqlCommand(
                    "DELETE FROM public.academies WHERE id IN (@academy, @other_academy);", connection))
                {
                    deleteAcademies.Parameters.AddWithValue("academy", academyId);
                    deleteAcademies.Parameters.AddWithValue("other_academy", otherAcademyId);
                    await deleteAcademies.ExecuteNonQueryAsync();
                }
            }
            finally
            {
                await using (var enableImmutability = new NpgsqlCommand("""
                    ALTER TABLE public.institution_finance_ledger_entries
                        ENABLE TRIGGER trg_institution_finance_ledger_immutable;
                    ALTER TABLE public.marketplace_course_order_items
                        ENABLE TRIGGER trg_marketplace_course_order_items_immutable;
                    ALTER TABLE public.marketplace_course_payment_events
                        ENABLE TRIGGER trg_marketplace_course_payment_events_immutable;
                    """, connection))
                    await enableImmutability.ExecuteNonQueryAsync();
            }

            await using var deleteUsers = new NpgsqlCommand(
                "DELETE FROM public.academy_users WHERE id = ANY(@ids);", connection);
            deleteUsers.Parameters.AddWithValue("ids", new[]
            {
                ownerId, adminId, financeId, managerId, viewerId, otherFinanceId, learnerId
            });
            await deleteUsers.ExecuteNonQueryAsync();
        }
    }

    [PostgresFact]
    public async Task Email_verification_tokens_are_rotated_single_use_and_confirm_the_account()
    {
        var connectionString = Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING")
            ?? throw new InvalidOperationException(
                "PostgreSQL integration tests require ACADEMIYAT_TEST_CONNECTION_STRING.");

        var configuration = new ConfigurationManager();
        configuration["ConnectionStrings:Academiyat"] = connectionString;
        await using var identity = new IdentityStore(configuration, NullLogger<IdentityStore>.Instance);
        await identity.InitializeAsync(configuration);
        await using var verification = new EmailVerificationStore(configuration);
        await using var dataSource = NpgsqlDataSource.Create(connectionString);

        var userId = Guid.NewGuid();
        var email = $"email-verification-{userId:N}@example.invalid";
        var user = new AcademyUser(userId, email, "student", false, DateTimeOffset.UtcNow);
        var hasher = new Microsoft.AspNetCore.Identity.PasswordHasher<AcademyUser>();
        var passwordHash = hasher.HashPassword(user, "CurrentStrongPassword123!");

        await using (var connection = await dataSource.OpenConnectionAsync())
        await using (var createUser = new NpgsqlCommand("""
            INSERT INTO public.academy_users
                (id, email, normalized_email, password_hash, global_role, email_confirmed, is_active)
            VALUES (@id, @email, @normalized, @hash, 'student', false, true);
            """, connection))
        {
            createUser.Parameters.AddWithValue("id", userId);
            createUser.Parameters.AddWithValue("email", email);
            createUser.Parameters.AddWithValue("normalized", email.ToUpperInvariant());
            createUser.Parameters.AddWithValue("hash", passwordHash);
            await createUser.ExecuteNonQueryAsync();
        }

        try
        {
            var (firstToken, firstEmail, firstError) =
                await verification.CreateTokenAsync(email, CancellationToken.None);
            Assert.Null(firstError);
            Assert.Equal(email, firstEmail);
            Assert.False(string.IsNullOrWhiteSpace(firstToken));

            var (throttledToken, throttledEmail, throttleError) =
                await verification.CreateTokenAsync(email, CancellationToken.None);
            Assert.Null(throttleError);
            Assert.Null(throttledToken);
            Assert.Null(throttledEmail);

            await using (var ageConnection = await dataSource.OpenConnectionAsync())
            await using (var ageToken = new NpgsqlCommand("""
                UPDATE public.auth_email_verification_tokens
                SET created_at = now() - interval '2 minutes'
                WHERE user_id = @user;
                """, ageConnection))
            {
                ageToken.Parameters.AddWithValue("user", userId);
                await ageToken.ExecuteNonQueryAsync();
            }

            var (secondToken, secondEmail, secondError) =
                await verification.CreateTokenAsync(email, CancellationToken.None);
            Assert.Null(secondError);
            Assert.Equal(email, secondEmail);
            Assert.False(string.IsNullOrWhiteSpace(secondToken));

            var activeVerificationToken = secondToken!;
            for (var issuance = 0; issuance < 3; issuance++)
            {
                await using (var ageConnection = await dataSource.OpenConnectionAsync())
                await using (var ageToken = new NpgsqlCommand("""
                    UPDATE public.auth_email_verification_tokens
                    SET created_at = now() - interval '2 minutes'
                    WHERE user_id = @user;
                    """, ageConnection))
                {
                    ageToken.Parameters.AddWithValue("user", userId);
                    await ageToken.ExecuteNonQueryAsync();
                }

                var (nextToken, nextEmail, nextError) =
                    await verification.CreateTokenAsync(email, CancellationToken.None);
                Assert.Null(nextError);
                Assert.Equal(email, nextEmail);
                Assert.False(string.IsNullOrWhiteSpace(nextToken));
                activeVerificationToken = nextToken!;
            }

            await using (var ageConnection = await dataSource.OpenConnectionAsync())
            await using (var ageToken = new NpgsqlCommand("""
                UPDATE public.auth_email_verification_tokens
                SET created_at = now() - interval '2 minutes'
                WHERE user_id = @user;
                """, ageConnection))
            {
                ageToken.Parameters.AddWithValue("user", userId);
                await ageToken.ExecuteNonQueryAsync();
            }
            var (hourlyBlockedToken, hourlyBlockedEmail, hourlyBlockedError) =
                await verification.CreateTokenAsync(email, CancellationToken.None);
            Assert.Null(hourlyBlockedError);
            Assert.Null(hourlyBlockedToken);
            Assert.Null(hourlyBlockedEmail);

            var revokedReplay = await verification.ConfirmTokenAsync(
                firstToken!, CancellationToken.None);
            Assert.Equal("invalid_verification_token", revokedReplay);

            var confirmed = await verification.ConfirmTokenAsync(
                activeVerificationToken, CancellationToken.None);
            Assert.Null(confirmed);

            var singleUseReplay = await verification.ConfirmTokenAsync(
                activeVerificationToken, CancellationToken.None);
            Assert.Equal("invalid_verification_token", singleUseReplay);

            var login = await identity.ValidateCredentialsAsync(
                email, "CurrentStrongPassword123!", CancellationToken.None);
            Assert.NotNull(login.User);
            Assert.True(login.User!.EmailConfirmed);
            Assert.Null(login.Error);
        }
        finally
        {
            await using var connection = await dataSource.OpenConnectionAsync();
            await using var deleteUser = new NpgsqlCommand(
                "DELETE FROM public.academy_users WHERE id = @id;", connection);
            deleteUser.Parameters.AddWithValue("id", userId);
            await deleteUser.ExecuteNonQueryAsync();
        }
    }

}
