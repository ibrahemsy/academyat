using Npgsql;

namespace Academiyat.Api;

public sealed record ManualPaymentSubmissionRecord(
    Guid Id, Guid OrderId, Guid LearnerUserId, string ProviderKey,
    string? PayerReference, string? EvidenceReference, string LearnerNote,
    string Status, string AcademyId, string CourseId, string CurrencyCode, long TotalAmountMinor);

public sealed partial class MarketplaceCheckoutStore
{
    public async Task<(ManualPaymentSubmissionRecord? Submission, string? Error)> SubmitManualPaymentAsync(
        Guid orderId, Guid learnerUserId, string providerKey, string? payerReference,
        string? evidenceReference, string learnerNote, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        const string selectSql = """
            SELECT academy_id, course_id, status, expires_at, currency_code, total_amount_minor
            FROM marketplace_course_orders
            WHERE id = @order AND learner_user_id = @learner
            FOR UPDATE;
            """;
        string academyId, courseId, status;
        DateTimeOffset? expiresAt;
        string currencyCode;
        long totalAmountMinor;
        await using (var select = new NpgsqlCommand(selectSql, connection, transaction))
        {
            select.Parameters.AddWithValue("order", orderId);
            select.Parameters.AddWithValue("learner", learnerUserId);
            await using var reader = await select.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken)) return (null, "order_not_found");
            academyId = reader.GetString(0);
            courseId = reader.GetString(1);
            status = reader.GetString(2);
            expiresAt = reader.IsDBNull(3) ? null : reader.GetFieldValue<DateTimeOffset>(3);
            currencyCode = reader.GetString(4).Trim();
            totalAmountMinor = reader.GetInt64(5);
        }
        if (status != "pending_payment") return (null, "order_not_payable");
        if (expiresAt is not null && expiresAt <= DateTimeOffset.UtcNow)
        {
            await using var expire = new NpgsqlCommand(
                "UPDATE marketplace_course_orders SET status='expired', updated_at=now() WHERE id=@order;",
                connection, transaction);
            expire.Parameters.AddWithValue("order", orderId);
            await expire.ExecuteNonQueryAsync(cancellationToken);
            await transaction.CommitAsync(cancellationToken);
            return (null, "order_expired");
        }

        if (!string.IsNullOrWhiteSpace(evidenceReference))
        {
            const string evidencePrefix = "payment-evidence:";
            if (!evidenceReference.StartsWith(evidencePrefix, StringComparison.Ordinal)
                || !Guid.TryParseExact(evidenceReference[evidencePrefix.Length..], "D", out var evidenceId))
                return (null, "evidence_reference_invalid");
            await using var evidenceCheck = new NpgsqlCommand("""
                SELECT EXISTS (
                    SELECT 1 FROM marketplace_payment_evidence
                    WHERE id=@evidence AND order_id=@order
                      AND learner_user_id=@learner AND academy_id=@academy
                );
                """, connection, transaction);
            evidenceCheck.Parameters.AddWithValue("evidence", evidenceId);
            evidenceCheck.Parameters.AddWithValue("order", orderId);
            evidenceCheck.Parameters.AddWithValue("learner", learnerUserId);
            evidenceCheck.Parameters.AddWithValue("academy", academyId);
            if (await evidenceCheck.ExecuteScalarAsync(cancellationToken) is not true)
                return (null, "evidence_reference_not_found");
        }

        var submissionId = Guid.NewGuid();
        const string insertSql = """
            INSERT INTO marketplace_manual_payment_submissions
                (id, order_id, learner_user_id, provider_key, payer_reference,
                 evidence_reference, learner_note, status)
            VALUES (@id, @order, @learner, @provider, @payer, @evidence, @note, 'pending_review')
            RETURNING id, order_id, learner_user_id, provider_key, payer_reference,
                      evidence_reference, learner_note, status;
            """;
        ManualPaymentSubmissionRecord submission;
        await using (var insert = new NpgsqlCommand(insertSql, connection, transaction))
        {
            insert.Parameters.AddWithValue("id", submissionId);
            insert.Parameters.AddWithValue("order", orderId);
            insert.Parameters.AddWithValue("learner", learnerUserId);
            insert.Parameters.AddWithValue("provider", providerKey);
            insert.Parameters.AddWithValue("payer", (object?)payerReference ?? DBNull.Value);
            insert.Parameters.AddWithValue("evidence", (object?)evidenceReference ?? DBNull.Value);
            insert.Parameters.AddWithValue("note", learnerNote);
            await using var reader = await insert.ExecuteReaderAsync(cancellationToken);
            await reader.ReadAsync(cancellationToken);
            submission = new ManualPaymentSubmissionRecord(
                reader.GetGuid(0), reader.GetGuid(1), reader.GetGuid(2), reader.GetString(3),
                reader.IsDBNull(4) ? null : reader.GetString(4),
                reader.IsDBNull(5) ? null : reader.GetString(5),
                reader.GetString(6), reader.GetString(7), academyId, courseId, currencyCode, totalAmountMinor);
        }

        await using (var update = new NpgsqlCommand("""
            UPDATE marketplace_course_orders
            SET status='payment_review', updated_at=now()
            WHERE id=@order AND status='pending_payment';
            """, connection, transaction))
        {
            update.Parameters.AddWithValue("order", orderId);
            if (await update.ExecuteNonQueryAsync(cancellationToken) != 1)
                return (null, "order_state_conflict");
        }

        // Persist the audit event in the same transaction as the submission and order
        // transition, so callers never receive a failed response after a committed payment request.
        await using (var audit = new NpgsqlCommand("""
            INSERT INTO academy_audit_events
                (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
            VALUES (@id, @actor, @academy, 'manual_payment.submitted',
                    'manual_payment', @resource, @metadata);
            """, connection, transaction))
        {
            audit.Parameters.AddWithValue("id", Guid.NewGuid());
            audit.Parameters.AddWithValue("actor", learnerUserId);
            audit.Parameters.AddWithValue("academy", academyId);
            audit.Parameters.AddWithValue("resource", submission.Id.ToString());
            audit.Parameters.Add("metadata", NpgsqlDbType.Jsonb).Value =
                System.Text.Json.JsonSerializer.Serialize(new
                {
                    orderId = orderId.ToString(),
                    providerKey,
                    hasPayerReference = !string.IsNullOrWhiteSpace(payerReference),
                    hasEvidenceReference = !string.IsNullOrWhiteSpace(evidenceReference)
                });
            await audit.ExecuteNonQueryAsync(cancellationToken);
        }

        await transaction.CommitAsync(cancellationToken);
        return (submission, null);
    }

    public async Task<IReadOnlyList<ManualPaymentSubmissionRecord>> ListPendingManualPaymentsAsync(
        string academyId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<ManualPaymentSubmissionRecord>();
        const string sql = """
            SELECT s.id, s.order_id, s.learner_user_id, s.provider_key,
                   s.payer_reference, s.evidence_reference, s.learner_note, s.status,
                   o.academy_id, o.course_id, o.currency_code, o.total_amount_minor
            FROM marketplace_manual_payment_submissions s
            JOIN marketplace_course_orders o ON o.id=s.order_id
            WHERE o.academy_id=@academy AND s.status='pending_review'
            ORDER BY s.submitted_at ASC;
            """;
        var results = new List<ManualPaymentSubmissionRecord>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(sql, connection);
        command.Parameters.AddWithValue("academy", academyId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
            results.Add(new ManualPaymentSubmissionRecord(
                reader.GetGuid(0), reader.GetGuid(1), reader.GetGuid(2), reader.GetString(3),
                reader.IsDBNull(4) ? null : reader.GetString(4),
                reader.IsDBNull(5) ? null : reader.GetString(5),
                reader.GetString(6), reader.GetString(7), reader.GetString(8), reader.GetString(9),
                reader.GetString(10).Trim(), reader.GetInt64(11)));
        return results;
    }

    public async Task<(ManualPaymentSubmissionRecord? Submission, string? Error)> ReviewManualPaymentAsync(
        Guid submissionId, string academyId, Guid reviewerUserId, bool approve, string reviewNote,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        const string selectSql = """
            SELECT s.order_id, s.learner_user_id, s.provider_key, s.payer_reference,
                   s.evidence_reference, s.learner_note, s.status,
                   o.academy_id, o.course_id, o.currency_code, o.total_amount_minor, o.status
            FROM marketplace_manual_payment_submissions s
            JOIN marketplace_course_orders o ON o.id=s.order_id
            WHERE s.id=@submission AND o.academy_id=@academy
            FOR UPDATE OF s, o;
            """;
        Guid orderId, learnerId;
        string provider, learnerNote, submissionStatus, academyId, courseId, currency, orderStatus;
        string? payer, evidence;
        long totalAmount;
        await using (var select = new NpgsqlCommand(selectSql, connection, transaction))
        {
            select.Parameters.AddWithValue("submission", submissionId);
            select.Parameters.AddWithValue("academy", academyId);
            await using var reader = await select.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken)) return (null, "submission_not_found");
            orderId = reader.GetGuid(0); learnerId = reader.GetGuid(1);
            provider = reader.GetString(2);
            payer = reader.IsDBNull(3) ? null : reader.GetString(3);
            evidence = reader.IsDBNull(4) ? null : reader.GetString(4);
            learnerNote = reader.GetString(5); submissionStatus = reader.GetString(6);
            academyId = reader.GetString(7); courseId = reader.GetString(8);
            currency = reader.GetString(9).Trim(); totalAmount = reader.GetInt64(10);
            orderStatus = reader.GetString(11);
        }
        if (submissionStatus != "pending_review" || orderStatus != "payment_review")
            return (null, "submission_already_reviewed");

        if (approve)
        {
            Guid paymentId;
            Guid? creatorProfileId;
            const string paymentSql = """
                INSERT INTO marketplace_payment_transactions
                    (id, learner_user_id, creator_profile_id, provider_key, provider_transaction_id,
                     idempotency_key, currency_code, gross_amount_minor,
                     refunded_amount_minor, status, metadata, course_order_id)
                SELECT @id, @learner, o.creator_profile_id, @provider, @providerRef, @key,
                       @currency, @amount, 0, 'captured', @metadata::jsonb, @order
                FROM marketplace_course_orders o
                WHERE o.id=@order
                RETURNING id, creator_profile_id;
                """;
            await using (var payment = new NpgsqlCommand(paymentSql, connection, transaction))
            {
                payment.Parameters.AddWithValue("id", Guid.NewGuid());
                payment.Parameters.AddWithValue("learner", learnerId);
                payment.Parameters.AddWithValue("provider", provider);
                payment.Parameters.AddWithValue("providerRef", $"manual-submission-{submissionId:D}");
                payment.Parameters.AddWithValue("key", $"manual-course-order-{orderId}");
                payment.Parameters.AddWithValue("currency", currency);
                payment.Parameters.AddWithValue("amount", totalAmount);
                payment.Parameters.AddWithValue("metadata",
                    System.Text.Json.JsonSerializer.Serialize(new { submissionId, evidence, reviewerUserId, payerReference = payer }));
                payment.Parameters.AddWithValue("order", orderId);
                await using var paymentReader = await payment.ExecuteReaderAsync(cancellationToken);
                if (!await paymentReader.ReadAsync(cancellationToken))
                    return (null, "order_not_found");
                paymentId = paymentReader.GetGuid(0);
                creatorProfileId = paymentReader.IsDBNull(1) ? null : paymentReader.GetGuid(1);
            }

            if (creatorProfileId is not null)
            {
                Guid? commissionRuleId = null;
                var commissionBasisPoints = 0;
                await using (var rule = new NpgsqlCommand("""
                    SELECT id, commission_basis_points
                    FROM marketplace_commission_rules
                    WHERE product_type='course'
                      AND (creator_profile_id=@creator OR creator_profile_id IS NULL)
                      AND (country_code IS NULL)
                      AND effective_from <= now()
                      AND (effective_until IS NULL OR effective_until > now())
                    ORDER BY (creator_profile_id=@creator) DESC, effective_from DESC, created_at DESC, id
                    LIMIT 1;
                    """, connection, transaction))
                {
                    rule.Parameters.AddWithValue("creator", creatorProfileId.Value);
                    await using var ruleReader = await rule.ExecuteReaderAsync(cancellationToken);
                    if (await ruleReader.ReadAsync(cancellationToken))
                    {
                        commissionRuleId = ruleReader.GetGuid(0);
                        commissionBasisPoints = ruleReader.GetInt32(1);
                    }
                }

                // Never silently pay 100% to a creator because an administrator forgot
                // to configure the platform commission policy for this creator/course.
                if (commissionRuleId is null)
                    return (null, "commission_rule_not_configured");

                var split = MarketplaceCommissionMath.Calculate(totalAmount, commissionBasisPoints);
                await using var commission = new NpgsqlCommand("""
                    INSERT INTO marketplace_commission_entries
                        (id, transaction_id, creator_profile_id, rule_id, currency_code,
                         gross_amount_minor, platform_amount_minor, creator_amount_minor, status, available_at)
                    VALUES (@id, @transaction, @creator, @rule, @currency,
                            @gross, @platform, @creatorAmount, 'pending', now() + interval '14 days');
                    """, connection, transaction);
                commission.Parameters.AddWithValue("id", Guid.NewGuid());
                commission.Parameters.AddWithValue("transaction", paymentId);
                commission.Parameters.AddWithValue("creator", creatorProfileId.Value);
                commission.Parameters.AddWithValue("rule", (object?)commissionRuleId ?? DBNull.Value);
                commission.Parameters.AddWithValue("currency", currency);
                commission.Parameters.AddWithValue("gross", split.GrossAmountMinor);
                commission.Parameters.AddWithValue("platform", split.PlatformAmountMinor);
                commission.Parameters.AddWithValue("creatorAmount", split.CreatorAmountMinor);
                await commission.ExecuteNonQueryAsync(cancellationToken);
            }

            const string enrollmentSql = """
                INSERT INTO course_enrollments (id, academy_id, course_id, user_id, status)
                SELECT @id, @academy, @course, m.user_id, 'active'
                FROM academy_memberships m
                JOIN academy_users u ON u.id=m.user_id AND u.is_active=true
                WHERE m.academy_id=@academy AND m.user_id=@learner
                  AND m.status='active' AND m.role='student'
                ON CONFLICT (academy_id, course_id, user_id)
                DO UPDATE SET status=CASE
                    WHEN course_enrollments.status='completed' THEN 'completed'
                    ELSE 'active' END
                RETURNING id;
                """;
            await using (var enrollment = new NpgsqlCommand(enrollmentSql, connection, transaction))
            {
                enrollment.Parameters.AddWithValue("id", Guid.NewGuid());
                enrollment.Parameters.AddWithValue("academy", academyId);
                enrollment.Parameters.AddWithValue("course", courseId);
                enrollment.Parameters.AddWithValue("learner", learnerId);
                if (await enrollment.ExecuteScalarAsync(cancellationToken) is not Guid)
                    return (null, "active_student_membership_required");
            }

            await using var paid = new NpgsqlCommand("""
                UPDATE marketplace_course_orders
                SET status='paid', paid_at=now(), updated_at=now()
                WHERE id=@order AND status='payment_review';
                """, connection, transaction);
            paid.Parameters.AddWithValue("order", orderId);
            if (await paid.ExecuteNonQueryAsync(cancellationToken) != 1)
                return (null, "order_state_conflict");
        }
        else
        {
            await using var reset = new NpgsqlCommand("""
                UPDATE marketplace_course_orders
                SET status='pending_payment', updated_at=now()
                WHERE id=@order AND status='payment_review';
                """, connection, transaction);
            reset.Parameters.AddWithValue("order", orderId);
            if (await reset.ExecuteNonQueryAsync(cancellationToken) != 1)
                return (null, "order_state_conflict");
        }

        await using (var review = new NpgsqlCommand("""
            UPDATE marketplace_manual_payment_submissions
            SET status=@status, reviewed_by=@reviewer, reviewed_at=now(), review_note=@note
            WHERE id=@submission AND status='pending_review';
            """, connection, transaction))
        {
            review.Parameters.AddWithValue("status", approve ? "approved" : "rejected");
            review.Parameters.AddWithValue("reviewer", reviewerUserId);
            review.Parameters.AddWithValue("note", reviewNote);
            review.Parameters.AddWithValue("submission", submissionId);
            if (await review.ExecuteNonQueryAsync(cancellationToken) != 1)
                return (null, "submission_state_conflict");
        }


        // Keep the review decision, payment capture, enrollment activation and audit
        // event in one transaction. A failed audit insert must not leave a paid order
        // or active enrollment behind while the API reports an error.
        await using (var audit = new NpgsqlCommand("""
            INSERT INTO academy_audit_events
                (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
            VALUES (@id, @actor, @academy, @action,
                    'manual_payment', @resource, @metadata);
            """, connection, transaction))
        {
            audit.Parameters.AddWithValue("id", Guid.NewGuid());
            audit.Parameters.AddWithValue("actor", reviewerUserId);
            audit.Parameters.AddWithValue("academy", academyId);
            audit.Parameters.AddWithValue("action",
                approve ? "manual_payment.approved" : "manual_payment.rejected");
            audit.Parameters.AddWithValue("resource", submissionId.ToString("D"));
            audit.Parameters.Add("metadata", NpgsqlTypes.NpgsqlDbType.Jsonb).Value =
                System.Text.Json.JsonSerializer.Serialize(new
                {
                    orderId = orderId.ToString("D"),
                    providerKey = provider,
                    approved = approve,
                    hasPayerReference = !string.IsNullOrWhiteSpace(payer),
                    hasEvidenceReference = !string.IsNullOrWhiteSpace(evidence)
                });
            await audit.ExecuteNonQueryAsync(cancellationToken);
        }

        await transaction.CommitAsync(cancellationToken);
        return (new ManualPaymentSubmissionRecord(
            submissionId, orderId, learnerId, provider, payer, evidence,
            learnerNote, approve ? "approved" : "rejected", academyId, courseId, currency, totalAmount), null);
    }
}
