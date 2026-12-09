using Npgsql;

namespace Academiyat.Api;

public sealed record PaymentEvidenceRecord(
    Guid Id, Guid OrderId, string AcademyId, string StorageKey,
    string OriginalFileName, string ContentType, long SizeBytes, string Sha256);

public sealed partial class MarketplaceCheckoutStore
{
    public async Task<(PaymentEvidenceRecord? Evidence, string? Error)> StorePaymentEvidenceAsync(
        Guid orderId, Guid learnerUserId, IFormFile file, PrivateMediaStore media,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (file.Length <= 0 || file.Length > 10L * 1024 * 1024)
            return (null, "evidence_file_size_invalid");

        // Browser-supplied filenames are untrusted. Normalize both path separators
        // before extracting a basename, then remove control characters and cap length.
        var safeFileName = Path.GetFileName(file.FileName.Replace('\\\\', '/'));
        safeFileName = new string(safeFileName.Where(character => !char.IsControl(character)).Take(180).ToArray());
        if (string.IsNullOrWhiteSpace(safeFileName)) safeFileName = "payment-evidence";

        var extension = Path.GetExtension(safeFileName).ToLowerInvariant();
        var valid = (extension is ".pdf" && file.ContentType == "application/pdf")
            || (extension is ".jpg" or ".jpeg" && file.ContentType == "image/jpeg")
            || (extension == ".png" && file.ContentType == "image/png");
        if (!valid) return (null, "unsupported_evidence_type");

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        string academyId;
        const string orderSql = """
            SELECT academy_id, status, expires_at
            FROM marketplace_course_orders
            WHERE id=@order AND learner_user_id=@learner
            FOR UPDATE;
            """;
        await using (var order = new NpgsqlCommand(orderSql, connection, transaction))
        {
            order.Parameters.AddWithValue("order", orderId);
            order.Parameters.AddWithValue("learner", learnerUserId);
            await using var reader = await order.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken)) return (null, "order_not_found");
            academyId = reader.GetString(0);
            var status = reader.GetString(1);
            var expiresAt = reader.IsDBNull(2) ? (DateTimeOffset?)null : reader.GetFieldValue<DateTimeOffset>(2);
            if (status != "pending_payment") return (null, "order_not_payable");
            if (expiresAt is not null && expiresAt <= DateTimeOffset.UtcNow)
                return (null, "order_expired");
        }

        var evidenceId = Guid.NewGuid();
        StoredMediaFile stored;
        try
        {
            stored = await media.SaveAsync(file, academyId, evidenceId, extension, cancellationToken);
            if (!await media.HasValidSignatureAsync(stored.StorageKey, extension, cancellationToken))
            {
                await media.DeleteAsync(stored.StorageKey);
                return (null, "evidence_signature_mismatch");
            }

            await using var insert = new NpgsqlCommand("""
                INSERT INTO marketplace_payment_evidence
                    (id, order_id, learner_user_id, academy_id, storage_key,
                     original_file_name, content_type, size_bytes, sha256)
                VALUES (@id, @order, @learner, @academy, @storage,
                        @name, @type, @size, @sha);
                """, connection, transaction);
            insert.Parameters.AddWithValue("id", evidenceId);
            insert.Parameters.AddWithValue("order", orderId);
            insert.Parameters.AddWithValue("learner", learnerUserId);
            insert.Parameters.AddWithValue("academy", academyId);
            insert.Parameters.AddWithValue("storage", stored.StorageKey);
            insert.Parameters.AddWithValue("name", safeFileName);
            insert.Parameters.AddWithValue("type", file.ContentType);
            insert.Parameters.AddWithValue("size", stored.SizeBytes);
            insert.Parameters.AddWithValue("sha", stored.Sha256);
            await insert.ExecuteNonQueryAsync(cancellationToken);
            await transaction.CommitAsync(cancellationToken);
            return (new PaymentEvidenceRecord(
                evidenceId, orderId, academyId, stored.StorageKey,
                safeFileName, file.ContentType, stored.SizeBytes, stored.Sha256), null);
        }
        catch
        {
            await transaction.RollbackAsync(CancellationToken.None);
            await media.DeleteAsync($"{academyId}/{evidenceId:N}{extension}");
            throw;
        }
    }

    public async Task<PaymentEvidenceRecord?> GetPendingPaymentEvidenceAsync(
        Guid evidenceId, string academyId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        const string sql = """
            SELECT e.id, e.order_id, e.academy_id, e.storage_key,
                   e.original_file_name, e.content_type, e.size_bytes, e.sha256
            FROM marketplace_payment_evidence e
            JOIN marketplace_manual_payment_submissions s
              ON s.order_id=e.order_id
             AND s.learner_user_id=e.learner_user_id
             AND s.evidence_reference='payment-evidence:' || e.id::text
            WHERE e.id=@id AND e.academy_id=@academy AND s.status='pending_review';
            """;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(sql, connection);
        command.Parameters.AddWithValue("id", evidenceId);
        command.Parameters.AddWithValue("academy", academyId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return null;
        return new PaymentEvidenceRecord(
            reader.GetGuid(0), reader.GetGuid(1), reader.GetString(2), reader.GetString(3),
            reader.GetString(4), reader.GetString(5), reader.GetInt64(6), reader.GetString(7));
    }
}
