using Npgsql;

namespace Academiyat.Api;

public sealed class EmailVerificationStore : IAsyncDisposable
{
    private readonly NpgsqlDataSource? _dataSource;

    public EmailVerificationStore(IConfiguration configuration)
    {
        var connectionString = configuration.GetConnectionString("Academiyat");
        if (!string.IsNullOrWhiteSpace(connectionString))
            _dataSource = NpgsqlDataSource.Create(connectionString);
    }

    public bool IsAvailable => _dataSource is not null;

    public async Task<(string? RawToken, string? Email, string? Error)> CreateTokenAsync(
        string email, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, null, "database_unavailable");
        if (string.IsNullOrWhiteSpace(email) || email.Length > 254 || !email.Contains('@'))
            return (null, null, null);

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        Guid userId;
        string storedEmail;
        await using (var find = new NpgsqlCommand("""
            SELECT id, email
            FROM public.academy_users
            WHERE normalized_email = @email AND is_active = true
              AND email_confirmed = false
            FOR UPDATE;
            """, connection, transaction))
        {
            find.Parameters.AddWithValue("email", email.Trim().ToUpperInvariant());
            await using var reader = await find.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken))
            {
                await reader.CloseAsync();
                await transaction.CommitAsync(cancellationToken);
                return (null, null, null);
            }
            userId = reader.GetGuid(0);
            storedEmail = reader.GetString(1);
        }

        // Serialize issuance per user (the user row is already locked above), then
        // enforce a one-minute cooldown and a rolling five-per-hour resend budget.
        await using (var throttle = new NpgsqlCommand("""
            SELECT COUNT(*)::int,
                   COALESCE(bool_or(created_at > now() - interval '1 minute'), false)
            FROM public.auth_email_verification_tokens
            WHERE user_id = @user
              AND created_at > now() - interval '1 hour';
            """, connection, transaction))
        {
            throttle.Parameters.AddWithValue("user", userId);
            await using var throttleReader = await throttle.ExecuteReaderAsync(cancellationToken);
            await throttleReader.ReadAsync(cancellationToken);
            var issuedInLastHour = throttleReader.GetInt32(0);
            var issuedInLastMinute = throttleReader.GetBoolean(1);
            await throttleReader.CloseAsync();
            if (issuedInLastMinute || issuedInLastHour >= 5)
            {
                await transaction.CommitAsync(cancellationToken);
                return (null, null, null);
            }
        }

        await using (var revoke = new NpgsqlCommand("""
            UPDATE public.auth_email_verification_tokens
            SET revoked_at = COALESCE(revoked_at, now())
            WHERE user_id = @user AND used_at IS NULL AND revoked_at IS NULL;
            """, connection, transaction))
        {
            revoke.Parameters.AddWithValue("user", userId);
            await revoke.ExecuteNonQueryAsync(cancellationToken);
        }

        var credential = AuthRefreshToken.Create();
        await using (var insert = new NpgsqlCommand("""
            INSERT INTO public.auth_email_verification_tokens
                (id, user_id, token_hash, expires_at)
            VALUES (@id, @user, @hash, @expires);
            """, connection, transaction))
        {
            insert.Parameters.AddWithValue("id", Guid.NewGuid());
            insert.Parameters.AddWithValue("user", userId);
            insert.Parameters.AddWithValue("hash", credential.Sha256Hash);
            insert.Parameters.AddWithValue("expires", DateTimeOffset.UtcNow.AddHours(24));
            await insert.ExecuteNonQueryAsync(cancellationToken);
        }

        await transaction.CommitAsync(cancellationToken);
        return (credential.RawToken, storedEmail, null);
    }

    public async Task<string?> ConfirmTokenAsync(
        string rawToken, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        if (string.IsNullOrWhiteSpace(rawToken) || rawToken.Length > 256)
            return "invalid_verification_token";

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        Guid tokenId;
        Guid userId;
        await using (var find = new NpgsqlCommand("""
            SELECT t.id, u.id
            FROM public.auth_email_verification_tokens t
            JOIN public.academy_users u ON u.id = t.user_id
            WHERE t.token_hash = @hash
              AND t.used_at IS NULL
              AND t.revoked_at IS NULL
              AND t.expires_at > now()
              AND u.is_active = true
              AND u.email_confirmed = false
            FOR UPDATE OF t, u;
            """, connection, transaction))
        {
            find.Parameters.AddWithValue("hash", AuthRefreshToken.Hash(rawToken));
            await using var reader = await find.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken))
            {
                await reader.CloseAsync();
                await transaction.RollbackAsync(cancellationToken);
                return "invalid_verification_token";
            }
            tokenId = reader.GetGuid(0);
            userId = reader.GetGuid(1);
        }

        await using (var confirm = new NpgsqlCommand("""
            UPDATE public.academy_users
            SET email_confirmed = true
            WHERE id = @user AND is_active = true AND email_confirmed = false;
            """, connection, transaction))
        {
            confirm.Parameters.AddWithValue("user", userId);
            if (await confirm.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "email_already_confirmed";
            }
        }

        await using (var consume = new NpgsqlCommand("""
            UPDATE public.auth_email_verification_tokens
            SET used_at = now()
            WHERE id = @id AND used_at IS NULL AND revoked_at IS NULL;
            """, connection, transaction))
        {
            consume.Parameters.AddWithValue("id", tokenId);
            if (await consume.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "invalid_verification_token";
            }
        }

        await using (var revoke = new NpgsqlCommand("""
            UPDATE public.auth_email_verification_tokens
            SET revoked_at = COALESCE(revoked_at, now())
            WHERE user_id = @user AND id <> @id
              AND used_at IS NULL AND revoked_at IS NULL;
            """, connection, transaction))
        {
            revoke.Parameters.AddWithValue("user", userId);
            revoke.Parameters.AddWithValue("id", tokenId);
            await revoke.ExecuteNonQueryAsync(cancellationToken);
        }

        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    public async Task RevokeTokenAsync(string rawToken, CancellationToken cancellationToken)
    {
        if (_dataSource is null || string.IsNullOrWhiteSpace(rawToken) || rawToken.Length > 256)
            return;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            UPDATE public.auth_email_verification_tokens
            SET revoked_at = COALESCE(revoked_at, now())
            WHERE token_hash = @hash AND used_at IS NULL;
            """, connection);
        command.Parameters.AddWithValue("hash", AuthRefreshToken.Hash(rawToken));
        await command.ExecuteNonQueryAsync(cancellationToken);
    }

    public ValueTask DisposeAsync() =>
        _dataSource?.DisposeAsync() ?? ValueTask.CompletedTask;
}
