using System.Text.Json.Nodes;
using Npgsql;
using NpgsqlTypes;

namespace Academiyat.Api;

public sealed record CreatorCourseRecord(
    Guid Id, Guid CreatorWorkspaceId, string Title, string Description,
    string LanguageCode, JsonObject CourseDocument, string Status, int Version,
    DateTimeOffset CreatedAt, DateTimeOffset UpdatedAt);

public sealed record CreatorCourseCatalogItem(
    Guid Id, string PublicSlug, string CreatorDisplayName, string Title, string Description,
    string LanguageCode, int LevelCount, DateTimeOffset UpdatedAt);

public sealed class CreatorCourseStore : IAsyncDisposable
{
    private readonly NpgsqlDataSource? _dataSource;

    public bool IsAvailable => _dataSource is not null;

    public CreatorCourseStore(IConfiguration configuration)
    {
        var connectionString = configuration.GetConnectionString("Academiyat")
            ?? configuration["Database:ConnectionString"];
        if (!string.IsNullOrWhiteSpace(connectionString))
            _dataSource = NpgsqlDataSource.Create(connectionString);
    }

    public async ValueTask DisposeAsync()
    {
        if (_dataSource is not null) await _dataSource.DisposeAsync();
    }

    public async Task<string?> SetCoursePriceAsync(
        Guid userId, Guid courseId, string countryCode, string currencyCode,
        long amountMinor, CancellationToken ct)
    {
        if (_dataSource is null) return "database_unavailable";
        var country = countryCode.Trim().ToUpperInvariant();
        var currency = currencyCode.Trim().ToUpperInvariant();
        if (country.Length != 2 || !country.All(char.IsAsciiLetter))
            return "invalid_country_code";
        if (currency.Length != 3 || !currency.All(char.IsAsciiLetter))
            return "invalid_currency_code";
        if (amountMinor <= 0) return "invalid_amount";

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        await using var command = new NpgsqlCommand("""
            INSERT INTO creator_course_prices (
                id, course_id, creator_workspace_id, country_code, currency_code,
                amount_minor, is_active, created_at, updated_at)
            SELECT @id, c.id, w.id, @country, @currency, @amount, true, now(), now()
            FROM creator_courses c
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            WHERE c.id = @course_id AND w.user_id = @user_id AND w.status = 'active'
            ON CONFLICT (course_id, country_code, currency_code)
            DO UPDATE SET amount_minor = EXCLUDED.amount_minor,
                          creator_workspace_id = EXCLUDED.creator_workspace_id,
                          is_active = true,
                          updated_at = now()
            RETURNING id;
            """, connection, transaction);
        command.Parameters.AddWithValue("id", Guid.NewGuid());
        command.Parameters.AddWithValue("course_id", courseId);
        command.Parameters.AddWithValue("user_id", userId);
        command.Parameters.AddWithValue("country", country);
        command.Parameters.AddWithValue("currency", currency);
        command.Parameters.AddWithValue("amount", amountMinor);
        var result = await command.ExecuteScalarAsync(ct);
        if (result is not Guid) return "owned_course_not_found";
        await RecordAuditAsync(connection, transaction, userId,
            "creator.course_price_updated", "creator_course", courseId.ToString(),
            new JsonObject
            {
                ["countryCode"] = country,
                ["currencyCode"] = currency,
                ["amountMinor"] = amountMinor
            }, ct);
        await transaction.CommitAsync(ct);
        return null;
    }

    public async Task<(Guid CreatorWorkspaceId, long AmountMinor)?> GetPublishedCoursePriceAsync(
        Guid courseId, string countryCode, string currencyCode, CancellationToken ct)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            SELECT w.id, p.amount_minor
            FROM creator_course_prices p
            JOIN creator_courses c ON c.id = p.course_id
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            JOIN educator_profiles ep ON ep.user_id = w.user_id
            JOIN academy_users u ON u.id = w.user_id
            WHERE p.course_id = @course_id
              AND p.country_code = @country
              AND p.currency_code = @currency
              AND p.is_active = true
              AND c.status = 'published'
              AND c.course_document->>'visibility' = 'public'
              AND c.course_document#>>'{provenance,reviewStatus}' = 'approved'
              AND w.status = 'active'
              AND u.is_active = true
              AND ep.status = 'published'
              AND ep.public_profile = true
            LIMIT 1;
            """, connection);
        command.Parameters.AddWithValue("course_id", courseId);
        command.Parameters.AddWithValue("country", countryCode.Trim().ToUpperInvariant());
        command.Parameters.AddWithValue("currency", currencyCode.Trim().ToUpperInvariant());
        await using var reader = await command.ExecuteReaderAsync(ct);
        return await reader.ReadAsync(ct)
            ? (reader.GetGuid(0), reader.GetInt64(1))
            : null;
    }

    public async Task<(CreatorCourseRecord? Course, string? Error)> CreateAsync(
        Guid userId, JsonObject document, CancellationToken ct)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (!TryReadMetadata(document, out var title, out var description, out var language))
            return (null, "invalid_course_document");
        document["status"] = "draft";
        document["visibility"] = "private";
        document["contentVersion"] = 1;
        if (document["provenance"] is JsonObject createProvenance)
            createProvenance["reviewStatus"] = "needs_review";

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        Guid workspaceId;
        await using (var workspace = new NpgsqlCommand("""
            SELECT id FROM creator_workspaces
            WHERE user_id = @user_id AND status = 'active';
            """, connection, transaction))
        {
            workspace.Parameters.AddWithValue("user_id", userId);
            var result = await workspace.ExecuteScalarAsync(ct);
            if (result is null) return (null, "active_creator_workspace_required");
            workspaceId = (Guid)result;
        }

        var id = Guid.NewGuid();
        await using var insert = new NpgsqlCommand("""
            INSERT INTO creator_courses
                (id, creator_workspace_id, title, description, language_code, course_document)
            VALUES (@id, @workspace_id, @title, @description, @language, @document::jsonb)
            RETURNING status, version, created_at, updated_at;
            """, connection, transaction);
        insert.Parameters.AddWithValue("id", id);
        insert.Parameters.AddWithValue("workspace_id", workspaceId);
        insert.Parameters.AddWithValue("title", title);
        insert.Parameters.AddWithValue("description", description);
        insert.Parameters.AddWithValue("language", language);
        insert.Parameters.Add(new NpgsqlParameter("document", NpgsqlDbType.Text)
            { Value = document.ToJsonString() });
        CreatorCourseRecord course;
        await using (var reader = await insert.ExecuteReaderAsync(ct))
        {
            if (!await reader.ReadAsync(ct)) return (null, "course_create_failed");
            course = new CreatorCourseRecord(id, workspaceId, title, description, language,
                (JsonObject)document.DeepClone(), reader.GetString(0), reader.GetInt32(1),
                Utc(reader.GetDateTime(2)), Utc(reader.GetDateTime(3)));
        }
        await RecordAuditAsync(connection, transaction, userId,
            "creator.course_created", "creator_course", id.ToString(),
            new JsonObject { ["version"] = course.Version }, ct);
        await transaction.CommitAsync(ct);
        return (course, null);
    }

    public async Task<(CreatorCourseRecord? Course, string? Error)> UpdateAsync(
        Guid userId, Guid courseId, int expectedVersion, JsonObject document, CancellationToken ct)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (expectedVersion < 1 || !TryReadMetadata(document, out var title, out var description, out var language))
            return (null, "invalid_course_document");
        document["status"] = "draft";
        document["visibility"] = "private";
        document["contentVersion"] = expectedVersion + 1;
        if (document["provenance"] is JsonObject updateProvenance)
            updateProvenance["reviewStatus"] = "needs_review";

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        await using var command = new NpgsqlCommand("""
            UPDATE creator_courses c
            SET title = @title, description = @description, language_code = @language,
                course_document = @document::jsonb, version = version + 1, updated_at = now()
            FROM creator_workspaces w
            WHERE c.creator_workspace_id = w.id AND w.user_id = @user_id
              AND w.status = 'active' AND c.id = @course_id
              AND c.status = 'draft' AND c.version = @expected_version
            RETURNING c.creator_workspace_id, c.status, c.version, c.created_at, c.updated_at;
            """, connection, transaction);
        command.Parameters.AddWithValue("title", title);
        command.Parameters.AddWithValue("description", description);
        command.Parameters.AddWithValue("language", language);
        command.Parameters.Add(new NpgsqlParameter("document", NpgsqlDbType.Text)
            { Value = document.ToJsonString() });
        command.Parameters.AddWithValue("user_id", userId);
        command.Parameters.AddWithValue("course_id", courseId);
        command.Parameters.AddWithValue("expected_version", expectedVersion);
        CreatorCourseRecord course;
        await using (var reader = await command.ExecuteReaderAsync(ct))
        {
            if (!await reader.ReadAsync(ct))
                return (null, "course_not_found_locked_or_version_conflict");
            course = new CreatorCourseRecord(courseId, reader.GetGuid(0), title, description, language,
                (JsonObject)document.DeepClone(), reader.GetString(1), reader.GetInt32(2),
                Utc(reader.GetDateTime(3)), Utc(reader.GetDateTime(4)));
        }
        await RecordAuditAsync(connection, transaction, userId,
            "creator.course_updated", "creator_course", courseId.ToString(),
            new JsonObject { ["version"] = course.Version }, ct);
        await transaction.CommitAsync(ct);
        return (course, null);
    }

    public async Task<(IReadOnlyList<CreatorCourseRecord> Courses, string? Error)> ListOwnedWithStatusAsync(
        Guid userId, CancellationToken ct)
    {
        if (_dataSource is null)
            return (Array.Empty<CreatorCourseRecord>(), "database_unavailable");
        if (userId == Guid.Empty)
            return (Array.Empty<CreatorCourseRecord>(), "invalid_user_id");

        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            await using var command = new NpgsqlCommand("""
                SELECT c.id, c.creator_workspace_id, c.title, c.description, c.language_code,
                       c.course_document::text, c.status, c.version, c.created_at, c.updated_at
                FROM creator_courses c JOIN creator_workspaces w ON w.id = c.creator_workspace_id
                WHERE w.user_id = @user_id ORDER BY c.updated_at DESC, c.id LIMIT 500;
                """, connection);
            command.Parameters.AddWithValue("user_id", userId);
            return (await ReadManyAsync(command, ct), null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return (Array.Empty<CreatorCourseRecord>(), "database_unavailable");
        }
    }

    public async Task<(IReadOnlyList<CreatorCourseRecord> Courses, string? Error)> ListSubmittedWithStatusAsync(
        CancellationToken ct)
    {
        if (_dataSource is null)
            return (Array.Empty<CreatorCourseRecord>(), "database_unavailable");

        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            await using var command = new NpgsqlCommand("""
                SELECT id, creator_workspace_id, title, description, language_code,
                       course_document::text, status, version, created_at, updated_at
                FROM creator_courses WHERE status = 'submitted'
                ORDER BY submitted_at, id LIMIT 200;
                """, connection);
            return (await ReadManyAsync(command, ct), null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return (Array.Empty<CreatorCourseRecord>(), "database_unavailable");
        }
    }

    public async Task<string?> SubmitAsync(Guid userId, Guid courseId, CancellationToken ct)
    {
        if (_dataSource is null) return "database_unavailable";
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);

        // Lock the draft course first so lesson creation cannot race the publication check.
        await using (var courseLock = new NpgsqlCommand("""
            SELECT c.id
            FROM creator_courses c
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            WHERE w.user_id = @user_id AND w.status = 'active'
              AND c.id = @course_id AND c.status = 'draft'
            FOR UPDATE OF c;
            """, connection, transaction))
        {
            courseLock.Parameters.AddWithValue("user_id", userId);
            courseLock.Parameters.AddWithValue("course_id", courseId);
            if (await courseLock.ExecuteScalarAsync(ct) is null)
            {
                await transaction.RollbackAsync(ct);
                return "draft_course_not_found";
            }
        }

        var levels = new List<JsonObject>();
        await using (var levelQuery = new NpgsqlCommand("""
            SELECT level_document::text
            FROM creator_course_levels
            WHERE creator_course_id = @course_id
            ORDER BY sort_order, id
            FOR UPDATE;
            """, connection, transaction))
        {
            levelQuery.Parameters.AddWithValue("course_id", courseId);
            await using var reader = await levelQuery.ExecuteReaderAsync(ct);
            while (await reader.ReadAsync(ct))
            {
                if (JsonNode.Parse(reader.GetString(0)) is JsonObject level)
                    levels.Add(level);
            }
        }

        if (!levels.Any(HasAtLeastOneAuthoredLesson))
        {
            await transaction.RollbackAsync(ct);
            return "course_requires_at_least_one_lesson";
        }

        await using (var command = new NpgsqlCommand("""
            UPDATE creator_courses
            SET status = 'submitted', submitted_at = now(), updated_at = now(),
                course_document = jsonb_set(
                    jsonb_set(course_document, '{status}', to_jsonb('review'::text), true),
                    '{provenance,reviewStatus}', to_jsonb('in_review'::text), true)
            WHERE id = @course_id AND status = 'draft';
            """, connection, transaction))
        {
            command.Parameters.AddWithValue("course_id", courseId);
            if (await command.ExecuteNonQueryAsync(ct) != 1)
            {
                await transaction.RollbackAsync(ct);
                return "draft_course_not_found";
            }
        }

        await RecordAuditAsync(connection, transaction, userId,
            "creator.course_submitted", "creator_course", courseId.ToString(),
            new JsonObject { ["status"] = "submitted" }, ct);
        await transaction.CommitAsync(ct);
        return null;
    }

    public static bool HasAtLeastOneAuthoredLesson(JsonObject levelDocument)
    {
        if (levelDocument["units"] is not JsonArray units)
            return false;

        return units.OfType<JsonObject>().Any(unit =>
            unit["lessons"] is JsonArray lessons
            && lessons.OfType<JsonObject>().Any(lesson =>
                lesson["content"] is JsonObject content
                && content["blocks"] is JsonArray blocks
                && blocks.Count > 0
                && blocks.Count == blocks.OfType<JsonObject>().Count()));
    }

    public async Task<string?> ReviewAsync(Guid reviewerId, Guid courseId, string status, CancellationToken ct)
    {
        if (_dataSource is null) return "database_unavailable";
        if (status is not ("published" or "suspended")) return "invalid_review_status";
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        await using var command = new NpgsqlCommand("""
            UPDATE creator_courses SET status = @status, reviewed_at = now(),
                reviewed_by = @reviewer_id, updated_at = now(),
                course_document = jsonb_set(
                    jsonb_set(
                        jsonb_set(
                            jsonb_set(course_document, '{status}', to_jsonb(@document_status::text), true),
                            '{visibility}', to_jsonb(@visibility::text), true),
                        '{provenance,reviewStatus}', to_jsonb(@review_status::text), true),
                    '{assessments}',
                    COALESCE((
                        SELECT jsonb_agg(jsonb_set(item, '{status}',
                            to_jsonb(@assessment_status::text), true))
                        FROM jsonb_array_elements(
                            COALESCE(course_document->'assessments', '[]'::jsonb)) item
                    ), '[]'::jsonb), true)
            WHERE id = @course_id AND status = 'submitted';
            """, connection, transaction);
        command.Parameters.AddWithValue("status", status);
        command.Parameters.AddWithValue("document_status", status == "published" ? "published" : "archived");
        command.Parameters.AddWithValue("visibility", status == "published" ? "public" : "private");
        command.Parameters.AddWithValue("review_status", status == "published" ? "approved" : "rejected");
        command.Parameters.AddWithValue("assessment_status", status == "published" ? "published" : "archived");
        command.Parameters.AddWithValue("reviewer_id", reviewerId);
        command.Parameters.AddWithValue("course_id", courseId);
        if (await command.ExecuteNonQueryAsync(ct) != 1) return "submitted_course_not_found";

        await using var levels = new NpgsqlCommand("""
            UPDATE creator_course_levels
            SET status = @level_status, updated_at = now(),
                level_document = jsonb_set(
                    jsonb_set(
                        jsonb_set(level_document, '{status}', to_jsonb(@document_status::text), true),
                        '{provenance,reviewStatus}', to_jsonb(@review_status::text), true),
                    '{assessments}',
                    COALESCE((
                        SELECT jsonb_agg(jsonb_set(item, '{status}',
                            to_jsonb(@assessment_status::text), true))
                        FROM jsonb_array_elements(
                            COALESCE(level_document->'assessments', '[]'::jsonb)) item
                    ), '[]'::jsonb), true)
            WHERE creator_course_id = @course_id;
            """, connection, transaction);
        levels.Parameters.AddWithValue("level_status", status == "published" ? "published" : "archived");
        levels.Parameters.AddWithValue("document_status", status == "published" ? "published" : "archived");
        levels.Parameters.AddWithValue("review_status", status == "published" ? "approved" : "rejected");
        levels.Parameters.AddWithValue("assessment_status", status == "published" ? "published" : "archived");
        levels.Parameters.AddWithValue("course_id", courseId);
        await levels.ExecuteNonQueryAsync(ct);

        await using var audit = new NpgsqlCommand("""
            INSERT INTO academy_audit_events
                (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
            VALUES
                (@id, @actor, NULL, 'creator.course_reviewed',
                 'creator_course', @course, @metadata);
            """, connection, transaction);
        audit.Parameters.AddWithValue("id", Guid.NewGuid());
        audit.Parameters.AddWithValue("actor", reviewerId);
        audit.Parameters.AddWithValue("course", courseId.ToString());
        audit.Parameters.Add("metadata", NpgsqlTypes.NpgsqlDbType.Jsonb).Value =
            new JsonObject
            {
                ["status"] = status,
                ["reviewedAt"] = DateTimeOffset.UtcNow.ToString("O")
            }.ToJsonString();
        await audit.ExecuteNonQueryAsync(ct);
        await transaction.CommitAsync(ct);
        return null;
    }

    public async Task EnrollFromCapturedPaymentAsync(
        Guid learnerUserId, Guid courseId, Guid paymentTransactionId,
        CancellationToken ct)
    {
        if (_dataSource is null) throw new InvalidOperationException("database_unavailable");
        if (learnerUserId == Guid.Empty || courseId == Guid.Empty || paymentTransactionId == Guid.Empty)
            throw new ArgumentException("invalid_creator_course_enrollment_identity");
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            INSERT INTO creator_course_enrollments (
                id, learner_user_id, course_id, payment_transaction_id,
                status, enrolled_at, updated_at)
            SELECT @id, @learner, c.id, @payment, 'active', now(), now()
            FROM creator_courses c
            JOIN marketplace_payment_transactions t
              ON t.id = @payment
             AND t.learner_user_id = @learner
             AND t.creator_profile_id = c.creator_workspace_id
             AND t.status = 'captured'
             AND t.metadata->>'product_type' = 'course'
             AND t.metadata->>'course_id' = c.id::text
            WHERE c.id = @course_id AND c.status = 'published'
              AND c.course_document->>'visibility' = 'public'
              AND c.course_document#>>'{provenance,reviewStatus}' = 'approved'
            ON CONFLICT (learner_user_id, course_id)
            DO UPDATE SET payment_transaction_id = EXCLUDED.payment_transaction_id,
                          status = 'active',
                          enrolled_at = CASE
                              WHEN creator_course_enrollments.status = 'revoked'
                              THEN now()
                              ELSE creator_course_enrollments.enrolled_at
                          END,
                          updated_at = now()
            RETURNING id;
            """, connection);
        command.Parameters.AddWithValue("id", Guid.NewGuid());
        command.Parameters.AddWithValue("learner", learnerUserId);
        command.Parameters.AddWithValue("course_id", courseId);
        command.Parameters.AddWithValue("payment", paymentTransactionId);
        var result = await command.ExecuteScalarAsync(ct);
        if (result is not Guid)
            throw new InvalidOperationException("published_creator_course_not_found_for_enrollment");
    }

    public async Task RevokeEnrollmentForRefundAsync(
        Guid paymentTransactionId, CancellationToken ct)
    {
        if (_dataSource is null) throw new InvalidOperationException("database_unavailable");
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            UPDATE creator_course_enrollments
            SET status = 'revoked', updated_at = now()
            WHERE payment_transaction_id = @payment
              AND status = 'active';
            """, connection);
        command.Parameters.AddWithValue("payment", paymentTransactionId);
        await command.ExecuteNonQueryAsync(ct);
    }

    public async Task<bool> HasActiveEnrollmentAsync(
        Guid learnerUserId, Guid enrollmentId, Guid courseId, CancellationToken ct)
    {
        if (_dataSource is null) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1 FROM creator_course_enrollments
                WHERE id = @enrollment_id
                  AND learner_user_id = @learner
                  AND course_id = @course
                  AND status = 'active'
            );
            """, connection);
        command.Parameters.AddWithValue("enrollment_id", enrollmentId);
        command.Parameters.AddWithValue("learner", learnerUserId);
        command.Parameters.AddWithValue("course", courseId);
        return (bool)(await command.ExecuteScalarAsync(ct) ?? false);
    }

    public async Task<(IReadOnlyList<JsonObject> Enrollments, string? Error)> ListLearnerEnrollmentsWithStatusAsync(
        Guid learnerUserId, CancellationToken ct)
    {
        if (_dataSource is null)
            return (Array.Empty<JsonObject>(), "database_unavailable");
        if (learnerUserId == Guid.Empty)
            return (Array.Empty<JsonObject>(), "invalid_user_id");

        try
        {
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            SELECT e.id, e.course_id, c.title, c.description, c.language_code,
                   w.public_slug, ep.display_name, e.status, e.enrolled_at,
                   (COUNT(DISTINCT lesson_rows.lesson->>'id')
                       FILTER (WHERE lesson_rows.lesson->>'id' IS NOT NULL))::int
                       AS tracked_lessons,
                   (COUNT(DISTINCT p.lesson_id))::int AS completed_lessons
            FROM creator_course_enrollments e
            JOIN creator_courses c ON c.id = e.course_id
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            JOIN educator_profiles ep ON ep.user_id = w.user_id
            LEFT JOIN creator_course_levels l
              ON l.creator_course_id = c.id
             AND l.status = 'published'
             AND c.status = 'published'
            LEFT JOIN LATERAL jsonb_array_elements(
                CASE WHEN jsonb_typeof(l.level_document->'units') = 'array'
                     THEN l.level_document->'units' ELSE '[]'::jsonb END
            ) AS unit_rows(unit) ON TRUE
            LEFT JOIN LATERAL jsonb_array_elements(
                CASE WHEN jsonb_typeof(unit_rows.unit->'lessons') = 'array'
                     THEN unit_rows.unit->'lessons' ELSE '[]'::jsonb END
            ) AS lesson_rows(lesson) ON TRUE
            LEFT JOIN creator_course_lesson_progress p
              ON p.enrollment_id = e.id
             AND p.lesson_id = lesson_rows.lesson->>'id'
             AND p.content_version = CASE
                 WHEN jsonb_typeof(lesson_rows.lesson->'contentVersion') = 'number'
                 THEN (lesson_rows.lesson->>'contentVersion')::integer
                 ELSE 1
             END
            WHERE e.learner_user_id = @learner
            GROUP BY e.id, e.course_id, c.title, c.description, c.language_code,
                     w.public_slug, ep.display_name, e.status, e.enrolled_at
            ORDER BY e.enrolled_at DESC, e.id LIMIT 500;
            """, connection);
        command.Parameters.AddWithValue("learner", learnerUserId);
        await using var reader = await command.ExecuteReaderAsync(ct);
        var rows = new List<JsonObject>();
        while (await reader.ReadAsync(ct))
        {
            var enrolledAt = reader.GetDateTime(8);
            var trackedLessons = reader.GetInt32(9);
            var completedLessons = reader.GetInt32(10);
            var progressPercent = trackedLessons == 0
                ? 0d
                : Math.Round(completedLessons * 100d / trackedLessons, 1);
            rows.Add(new JsonObject
            {
                ["enrollmentId"] = reader.GetGuid(0).ToString(),
                ["courseId"] = reader.GetGuid(1).ToString(),
                ["title"] = reader.GetString(2),
                ["description"] = reader.GetString(3),
                ["languageCode"] = reader.GetString(4),
                ["publicSlug"] = reader.GetString(5),
                ["creatorDisplayName"] = reader.GetString(6),
                ["status"] = reader.GetString(7),
                ["enrolledAt"] = new DateTimeOffset(DateTime.SpecifyKind(
                    enrolledAt, DateTimeKind.Utc)).ToString("O"),
                ["trackedLessons"] = trackedLessons,
                ["completedLessons"] = completedLessons,
                ["averageProgressPercent"] = progressPercent
            });
        }
        return (rows, null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return (Array.Empty<JsonObject>(), "database_unavailable");
        }
    }

    public async Task<(IReadOnlyList<JsonObject>? Progress, string? Error)> ListLearnerLessonProgressWithStatusAsync(
        Guid learnerUserId, Guid enrollmentId, CancellationToken ct)
    {
        if (_dataSource is null)
            return (null, "database_unavailable");
        if (learnerUserId == Guid.Empty || enrollmentId == Guid.Empty)
            return (null, "invalid_identifier");

        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            await using var command = new NpgsqlCommand("""
                SELECT p.lesson_id, p.content_version, p.completed_at
                FROM creator_course_enrollments e
                LEFT JOIN creator_course_lesson_progress p ON p.enrollment_id = e.id
                WHERE e.id = @enrollment_id
                  AND e.learner_user_id = @learner
                  AND e.status = 'active'
                ORDER BY p.completed_at, p.lesson_id;
                """, connection);
            command.Parameters.AddWithValue("enrollment_id", enrollmentId);
            command.Parameters.AddWithValue("learner", learnerUserId);
            await using var reader = await command.ExecuteReaderAsync(ct);
            var rows = new List<JsonObject>();
            var foundEnrollment = false;
            while (await reader.ReadAsync(ct))
            {
                foundEnrollment = true;
                if (reader.IsDBNull(0)) continue;
                var completedAt = reader.GetDateTime(2);
                rows.Add(new JsonObject
                {
                    ["lessonId"] = reader.GetString(0),
                    ["contentVersion"] = reader.GetInt32(1),
                    ["completedAt"] = new DateTimeOffset(DateTime.SpecifyKind(
                        completedAt, DateTimeKind.Utc)).ToString("O")
                });
            }
            return foundEnrollment ? (rows, null) : (null, null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return (null, "database_unavailable");
        }
    }

    public async Task<(JsonObject? Progress, string? Error)> MarkLearnerLessonCompletedWithStatusAsync(
        Guid learnerUserId, Guid enrollmentId, string lessonId, CancellationToken ct)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (learnerUserId == Guid.Empty || enrollmentId == Guid.Empty
            || string.IsNullOrWhiteSpace(lessonId) || lessonId.Length > 160)
            return (null, "invalid_input");

        try
        {
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        string completedLessonId;
        int contentVersion;
        DateTime completedAt;
        var changed = false;
        await using (var command = new NpgsqlCommand("""
            INSERT INTO creator_course_lesson_progress (
                id, enrollment_id, lesson_id, content_version, completed_at, updated_at)
            SELECT @id, e.id, @lesson_id,
                   CASE WHEN jsonb_typeof(lesson->'contentVersion') = 'number'
                        THEN (lesson->>'contentVersion')::integer ELSE 1 END,
                   now(), now()
            FROM creator_course_enrollments e
            JOIN creator_courses c ON c.id = e.course_id
            JOIN creator_course_levels l ON l.creator_course_id = c.id
            CROSS JOIN LATERAL jsonb_array_elements(
                CASE WHEN jsonb_typeof(l.level_document->'units') = 'array'
                     THEN l.level_document->'units' ELSE '[]'::jsonb END) AS unit_rows(unit)
            CROSS JOIN LATERAL jsonb_array_elements(
                CASE WHEN jsonb_typeof(unit->'lessons') = 'array'
                     THEN unit->'lessons' ELSE '[]'::jsonb END) AS lesson_rows(lesson)
            WHERE e.id = @enrollment_id
              AND e.learner_user_id = @learner
              AND e.status = 'active'
              AND c.status = 'published'
              AND l.status = 'published'
              AND lesson->>'id' = @lesson_id
            ON CONFLICT (enrollment_id, lesson_id)
            DO UPDATE SET
                content_version = EXCLUDED.content_version,
                completed_at = COALESCE(
                    creator_course_lesson_progress.completed_at, now()),
                updated_at = now()
            WHERE creator_course_lesson_progress.content_version IS DISTINCT FROM EXCLUDED.content_version
               OR creator_course_lesson_progress.completed_at IS NULL
            RETURNING lesson_id, content_version, completed_at;
            """, connection, transaction))
        {
            command.Parameters.AddWithValue("id", Guid.NewGuid());
            command.Parameters.AddWithValue("enrollment_id", enrollmentId);
            command.Parameters.AddWithValue("learner", learnerUserId);
            command.Parameters.AddWithValue("lesson_id", lessonId.Trim());
            await using var reader = await command.ExecuteReaderAsync(ct);
            if (await reader.ReadAsync(ct))
            {
                changed = true;
                completedLessonId = reader.GetString(0);
                contentVersion = reader.GetInt32(1);
                completedAt = reader.GetDateTime(2);
            }
            else
            {
                await reader.DisposeAsync();
                await using var existing = new NpgsqlCommand("""
                    SELECT p.lesson_id, p.content_version, p.completed_at
                    FROM creator_course_lesson_progress p
                    JOIN creator_course_enrollments e ON e.id = p.enrollment_id
                    JOIN creator_courses c ON c.id = e.course_id
                    JOIN creator_course_levels l ON l.creator_course_id = c.id
                    CROSS JOIN LATERAL jsonb_array_elements(
                        CASE WHEN jsonb_typeof(l.level_document->'units') = 'array'
                             THEN l.level_document->'units' ELSE '[]'::jsonb END) AS unit_rows(unit)
                    CROSS JOIN LATERAL jsonb_array_elements(
                        CASE WHEN jsonb_typeof(unit->'lessons') = 'array'
                             THEN unit->'lessons' ELSE '[]'::jsonb END) AS lesson_rows(lesson)
                    WHERE p.enrollment_id = @enrollment_id
                      AND e.learner_user_id = @learner
                      AND e.status = 'active' AND c.status = 'published' AND l.status = 'published'
                      AND p.lesson_id = @lesson_id AND lesson->>'id' = @lesson_id;
                    """, connection, transaction);
                existing.Parameters.AddWithValue("enrollment_id", enrollmentId);
                existing.Parameters.AddWithValue("learner", learnerUserId);
                existing.Parameters.AddWithValue("lesson_id", lessonId.Trim());
                await using var existingReader = await existing.ExecuteReaderAsync(ct);
                if (!await existingReader.ReadAsync(ct)) return null;
                completedLessonId = existingReader.GetString(0);
                contentVersion = existingReader.GetInt32(1);
                completedAt = existingReader.GetDateTime(2);
            }
        }

        if (changed)
        {
            await using var audit = new NpgsqlCommand("""
                INSERT INTO academy_audit_events
                    (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
                VALUES
                    (@id, @actor, NULL, 'creator_course.lesson_completed',
                     'creator_course_enrollment', @enrollment, @metadata);
                """, connection, transaction);
            audit.Parameters.AddWithValue("id", Guid.NewGuid());
            audit.Parameters.AddWithValue("actor", learnerUserId);
            audit.Parameters.AddWithValue("enrollment", enrollmentId.ToString());
            audit.Parameters.Add("metadata", NpgsqlTypes.NpgsqlDbType.Jsonb).Value =
                new JsonObject
                {
                    ["lessonId"] = completedLessonId,
                    ["contentVersion"] = contentVersion
                }.ToJsonString();
            await audit.ExecuteNonQueryAsync(ct);
        }

        await transaction.CommitAsync(ct);
        return (new JsonObject
        {
            ["lessonId"] = completedLessonId,
            ["contentVersion"] = contentVersion,
            ["completedAt"] = new DateTimeOffset(DateTime.SpecifyKind(
                completedAt, DateTimeKind.Utc)).ToString("O")
        }, null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return (null, "database_unavailable");
        }
    }

    public async Task<(IReadOnlyList<JsonObject>? Attempts, string? Error)> ListLearnerAssessmentAttemptsWithStatusAsync(
        Guid learnerUserId, Guid enrollmentId, Guid courseId, string assessmentId,
        CancellationToken ct)
    {
        if (_dataSource is null)
            return (null, "database_unavailable");
        if (learnerUserId == Guid.Empty || enrollmentId == Guid.Empty || courseId == Guid.Empty
            || string.IsNullOrWhiteSpace(assessmentId))
            return (null, "invalid_identifier");

        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            await using var command = new NpgsqlCommand("""
                SELECT a.id, a.assessment_version, a.score, a.max_score,
                       a.passed, a.submitted_at
                FROM creator_course_enrollments e
                LEFT JOIN creator_course_assessment_attempts a
                  ON a.enrollment_id = e.id
                 AND a.learner_user_id = e.learner_user_id
                 AND a.course_id = e.course_id
                 AND a.assessment_id = @assessment_id
                WHERE e.id = @enrollment_id
                  AND e.learner_user_id = @learner
                  AND e.course_id = @course_id
                  AND e.status = 'active'
                ORDER BY a.submitted_at DESC NULLS LAST, a.id
                LIMIT 100;
                """, connection);
            command.Parameters.AddWithValue("enrollment_id", enrollmentId);
            command.Parameters.AddWithValue("learner", learnerUserId);
            command.Parameters.AddWithValue("course_id", courseId);
            command.Parameters.AddWithValue("assessment_id", assessmentId);
            await using var reader = await command.ExecuteReaderAsync(ct);
            var rows = new List<JsonObject>();
            var foundEnrollment = false;
            while (await reader.ReadAsync(ct))
            {
                foundEnrollment = true;
                if (reader.IsDBNull(0)) continue;
                var submittedAt = reader.GetDateTime(5);
                rows.Add(new JsonObject
                {
                    ["attemptId"] = reader.GetGuid(0).ToString(),
                    ["assessmentVersion"] = reader.GetInt32(1),
                    ["score"] = reader.GetDecimal(2),
                    ["maxScore"] = reader.GetDecimal(3),
                    ["passed"] = reader.GetBoolean(4),
                    ["submittedAt"] = new DateTimeOffset(DateTime.SpecifyKind(
                        submittedAt, DateTimeKind.Utc)).ToString("O")
                });
            }
            return foundEnrollment ? (rows, null) : (null, null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return (null, "database_unavailable");
        }
    }
    public async Task<Guid?> RecordLearnerAssessmentAttemptAsync(
        Guid learnerUserId, Guid enrollmentId, Guid courseId, string assessmentId,
        AssessmentGrade grade, CancellationToken ct)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        var attemptId = Guid.NewGuid();
        await using (var command = new NpgsqlCommand("""
            INSERT INTO creator_course_assessment_attempts (
                id, enrollment_id, learner_user_id, course_id, assessment_id,
                assessment_version, answers, score, max_score, passed, submitted_at)
            SELECT @id, e.id, e.learner_user_id, c.id, @assessment_id,
                   @assessment_version, @answers::jsonb, @score, @max_score,
                   @passed, now()
            FROM creator_course_enrollments e
            JOIN creator_courses c ON c.id = e.course_id
            WHERE e.id = @enrollment_id
              AND e.learner_user_id = @learner
              AND e.status = 'active'
              AND c.id = @course_id
              AND c.status = 'published'
              AND c.course_document->>'visibility' = 'public'
              AND c.course_document#>>'{provenance,reviewStatus}' = 'approved'
              AND EXISTS (
                  SELECT 1
                  FROM jsonb_array_elements(
                      CASE WHEN jsonb_typeof(c.course_document->'assessments') = 'array'
                           THEN c.course_document->'assessments' ELSE '[]'::jsonb END
                  ) AS assessment_rows(assessment)
                  WHERE assessment->>'id' = @assessment_id
                    AND assessment->>'status' = 'published'
                    AND CASE
                        WHEN jsonb_typeof(assessment->'version') = 'number'
                        THEN (assessment->>'version')::integer ELSE 1
                    END = @assessment_version
              )
            RETURNING id;
            """, connection, transaction))
        {
            command.Parameters.AddWithValue("id", attemptId);
            command.Parameters.AddWithValue("enrollment_id", enrollmentId);
            command.Parameters.AddWithValue("learner", learnerUserId);
            command.Parameters.AddWithValue("course_id", courseId);
            command.Parameters.AddWithValue("assessment_id", assessmentId);
            command.Parameters.AddWithValue("assessment_version", grade.AssessmentVersion);
            command.Parameters.Add(new NpgsqlParameter("answers", NpgsqlDbType.Text)
                { Value = grade.AnswersJson });
            command.Parameters.AddWithValue("score", grade.Score);
            command.Parameters.AddWithValue("max_score", grade.MaxScore);
            command.Parameters.AddWithValue("passed", grade.Passed);
            var result = await command.ExecuteScalarAsync(ct);
            if (result is not Guid) return null;
        }

        await using (var audit = new NpgsqlCommand("""
            INSERT INTO academy_audit_events
                (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
            VALUES
                (@id, @actor, NULL, 'creator_course.assessment_submitted',
                 'creator_course_assessment_attempt', @attempt, @metadata);
            """, connection, transaction))
        {
            audit.Parameters.AddWithValue("id", Guid.NewGuid());
            audit.Parameters.AddWithValue("actor", learnerUserId);
            audit.Parameters.AddWithValue("attempt", attemptId.ToString());
            audit.Parameters.Add("metadata", NpgsqlTypes.NpgsqlDbType.Jsonb).Value =
                new JsonObject
                {
                    ["courseId"] = courseId.ToString(),
                    ["assessmentId"] = assessmentId,
                    ["assessmentVersion"] = grade.AssessmentVersion,
                    ["passed"] = grade.Passed
                }.ToJsonString();
            await audit.ExecuteNonQueryAsync(ct);
        }

        await transaction.CommitAsync(ct);
        return attemptId;
    }

    public async Task<JsonObject?> GetPublishedLevelAsync(
        string slug, Guid courseId, string levelId, Guid? learnerUserId, CancellationToken ct)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            SELECT l.level_document::text
            FROM creator_course_levels l
            JOIN creator_courses c ON c.id = l.creator_course_id
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            JOIN educator_profiles ep ON ep.user_id = w.user_id
            JOIN academy_users u ON u.id = w.user_id
            WHERE w.public_slug = @slug AND w.status = 'active' AND u.is_active = true
              AND ep.status = 'published' AND ep.public_profile = true
              AND c.id = @course_id AND c.status = 'published'
              AND c.course_document->>'visibility' = 'public'
              AND c.course_document#>>'{provenance,reviewStatus}' = 'approved'
              AND (
                  NOT EXISTS (
                      SELECT 1 FROM creator_course_prices p
                      WHERE p.course_id = c.id AND p.is_active = true
                  )
                  OR EXISTS (
                      SELECT 1 FROM creator_course_enrollments e
                      WHERE e.course_id = c.id
                        AND e.learner_user_id = @learner_user_id
                        AND e.status = 'active'
                  )
              )
              AND l.id = @level_id AND l.status = 'published';
            """, connection);
        command.Parameters.AddWithValue("slug", slug.Trim().ToLowerInvariant());
        command.Parameters.AddWithValue("course_id", courseId);
        command.Parameters.AddWithValue("level_id", levelId);
        command.Parameters.AddWithValue("learner_user_id", (object?)learnerUserId ?? DBNull.Value);
        var json = await command.ExecuteScalarAsync(ct) as string;
        return json is null ? null : JsonNode.Parse(json)!.AsObject();
    }

    public static JsonObject ToStudentAssessment(JsonObject source)
    {
        var assessment = (JsonObject)source.DeepClone();
        if (assessment["questions"] is JsonArray questions)
        {
            foreach (var question in questions.OfType<JsonObject>())
            {
                question.Remove("correctOptionId");
                question.Remove("correctOptionIds");
                question.Remove("correctTextAnswers");
            }
        }
        return assessment;
    }

    public static JsonObject ToStudentLevelDocument(JsonObject source)
    {
        var level = (JsonObject)source.DeepClone();

        // Public previews must never disclose private storage identifiers, signed-media
        // references, live meeting URLs, or internal review/source metadata.
        level.Remove("media");
        level.Remove("liveSessions");
        level.Remove("provenance");

        if (level["units"] is JsonArray units)
        {
            foreach (var unit in units.OfType<JsonObject>())
            {
                unit.Remove("media");
                if (unit["lessons"] is not JsonArray lessons) continue;
                foreach (var lesson in lessons.OfType<JsonObject>())
                {
                    lesson.Remove("media");
                    if (lesson["content"]?["blocks"] is not JsonArray blocks) continue;
                    var safeBlocks = blocks.OfType<JsonObject>()
                        .Where(block => ReadString(block["type"]) != "image")
                        .Select(block =>
                        {
                            var safeBlock = (JsonObject)block.DeepClone();
                            safeBlock.Remove("assetId");
                            return (JsonNode?)safeBlock;
                        }).ToArray();
                    lesson["content"]!["blocks"] = new JsonArray(safeBlocks);
                }
            }
        }

        if (level["assessments"] is JsonArray assessments)
        {
            level["assessments"] = new JsonArray(assessments.OfType<JsonObject>()
                .Where(item => ReadString(item["status"]) == "published")
                .Select(ToStudentAssessment).Cast<JsonNode?>().ToArray());
        }
        return level;
    }

    public async Task<(IReadOnlyList<CreatorCourseCatalogItem> Courses, string? Error)> ListPublishedCatalogWithStatusAsync(
        CancellationToken ct)
    {
        if (_dataSource is null) return (Array.Empty<CreatorCourseCatalogItem>(), "database_unavailable");
        try
        {
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            SELECT c.id, w.public_slug, ep.display_name, c.title, c.description, c.language_code,
                   CASE
                       WHEN jsonb_typeof(c.course_document->'levelRefs') = 'array'
                       THEN jsonb_array_length(c.course_document->'levelRefs')
                       ELSE 0
                   END AS level_count,
                   c.updated_at
            FROM creator_courses c
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            JOIN educator_profiles ep ON ep.user_id = w.user_id
            JOIN academy_users u ON u.id = w.user_id
            WHERE c.status = 'published' AND w.status = 'active' AND u.is_active = true
              AND c.course_document->>'visibility' = 'public'
              AND c.course_document#>>'{provenance,reviewStatus}' = 'approved'
              AND ep.status = 'published' AND ep.public_profile = true
            ORDER BY c.updated_at DESC, c.id
            LIMIT 200;
            """, connection);
        await using var reader = await command.ExecuteReaderAsync(ct);
        var courses = new List<CreatorCourseCatalogItem>();
        while (await reader.ReadAsync(ct))
        {
            var updatedAt = reader.GetDateTime(7);
            courses.Add(new CreatorCourseCatalogItem(
                reader.GetGuid(0), reader.GetString(1), reader.GetString(2),
                reader.GetString(3), reader.GetString(4), reader.GetString(5),
                reader.GetInt32(6),
                new DateTimeOffset(DateTime.SpecifyKind(updatedAt, DateTimeKind.Utc))));
        }
        return (courses, null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return (Array.Empty<CreatorCourseCatalogItem>(), "database_unavailable");
        }
    }

    public async Task<(IReadOnlyList<CreatorCourseCatalogItem> Courses, string? Error)> ListPublishedCatalogByCreatorWithStatusAsync(
        string slug, CancellationToken ct)
    {
        var normalizedSlug = slug?.Trim().ToLowerInvariant();
        if (string.IsNullOrWhiteSpace(normalizedSlug) || normalizedSlug.Length > 80)
            return (Array.Empty<CreatorCourseCatalogItem>(), "invalid_slug");
        if (_dataSource is null) return (Array.Empty<CreatorCourseCatalogItem>(), "database_unavailable");

        try
        {
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            SELECT c.id, w.public_slug, ep.display_name, c.title, c.description, c.language_code,
                   CASE
                       WHEN jsonb_typeof(c.course_document->'levelRefs') = 'array'
                       THEN jsonb_array_length(c.course_document->'levelRefs')
                       ELSE 0
                   END AS level_count,
                   c.updated_at
            FROM creator_courses c
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            JOIN educator_profiles ep ON ep.user_id = w.user_id
            JOIN academy_users u ON u.id = w.user_id
            WHERE w.public_slug = @slug AND w.status = 'active' AND u.is_active = true
              AND c.status = 'published'
              AND c.course_document->>'visibility' = 'public'
              AND c.course_document#>>'{provenance,reviewStatus}' = 'approved'
              AND ep.status = 'published' AND ep.public_profile = true
            ORDER BY c.updated_at DESC, c.id
            LIMIT 100;
            """, connection);
        command.Parameters.AddWithValue("slug", normalizedSlug);
        await using var reader = await command.ExecuteReaderAsync(ct);
        var courses = new List<CreatorCourseCatalogItem>();
        while (await reader.ReadAsync(ct))
        {
            var updatedAt = reader.GetDateTime(7);
            courses.Add(new CreatorCourseCatalogItem(
                reader.GetGuid(0), reader.GetString(1), reader.GetString(2),
                reader.GetString(3), reader.GetString(4), reader.GetString(5),
                reader.GetInt32(6),
                new DateTimeOffset(DateTime.SpecifyKind(updatedAt, DateTimeKind.Utc))));
        }
        return (courses, null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return (Array.Empty<CreatorCourseCatalogItem>(), "database_unavailable");
        }
    }

    public async Task<CreatorCourseRecord?> GetPublishedAsync(string slug, Guid courseId, CancellationToken ct)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            SELECT c.id, c.creator_workspace_id, c.title, c.description, c.language_code,
                   c.course_document::text, c.status, c.version, c.created_at, c.updated_at
            FROM creator_courses c
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            JOIN educator_profiles ep ON ep.user_id = w.user_id
            JOIN academy_users u ON u.id = w.user_id
            WHERE w.public_slug = @slug AND w.status = 'active' AND u.is_active = true
              AND ep.status = 'published' AND ep.public_profile = true
              AND c.id = @course_id AND c.status = 'published'
              AND c.course_document->>'visibility' = 'public'
              AND c.course_document#>>'{provenance,reviewStatus}' = 'approved';
            """, connection);
        command.Parameters.AddWithValue("slug", slug.Trim().ToLowerInvariant());
        command.Parameters.AddWithValue("course_id", courseId);
        await using var reader = await command.ExecuteReaderAsync(ct);
        return await reader.ReadAsync(ct) ? Read(reader) : null;
    }

    public async Task<string?> CreateAssessmentAsync(
        Guid userId, Guid courseId, JsonObject assessment, CancellationToken ct)
    {
        if (_dataSource is null) return "database_unavailable";
        if (!IsValidAssessmentDocument(assessment)) return "invalid_assessment_document";
        assessment["scope"] = "course";
        assessment["status"] = "draft";
        assessment["version"] = 1;
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        await using var command = new NpgsqlCommand("""
            UPDATE creator_courses c
            SET course_document = jsonb_set(
                    jsonb_set(
                        course_document,
                        '{assessments}',
                        COALESCE(course_document->'assessments', '[]'::jsonb) ||
                            jsonb_build_array(@assessment::jsonb),
                        true),
                    '{contentVersion}',
                    to_jsonb(COALESCE((course_document->>'contentVersion')::int, 1) + 1), true),
                version = version + 1, updated_at = now()
            FROM creator_workspaces w
            WHERE c.creator_workspace_id = w.id AND w.user_id = @user_id
              AND w.status = 'active' AND c.id = @course_id AND c.status = 'draft'
              AND NOT EXISTS (
                  SELECT 1 FROM jsonb_array_elements(
                      COALESCE(c.course_document->'assessments', '[]'::jsonb)) existing
                  WHERE existing->>'id' = @assessment_id);
            """, connection, transaction);
        command.Parameters.Add(new NpgsqlParameter("assessment", NpgsqlDbType.Text)
            { Value = assessment.ToJsonString() });
        command.Parameters.AddWithValue("assessment_id", assessment["id"]!.GetValue<string>());
        command.Parameters.AddWithValue("course_id", courseId);
        command.Parameters.AddWithValue("user_id", userId);
        if (await command.ExecuteNonQueryAsync(ct) != 1)
            return "course_not_found_locked_or_assessment_exists";
        await RecordAuditAsync(connection, transaction, userId,
            "creator.course_assessment_created", "creator_course", courseId.ToString(),
            new JsonObject { ["assessmentId"] = assessment["id"]!.GetValue<string>() }, ct);
        await transaction.CommitAsync(ct);
        return null;
    }

    public async Task<(IReadOnlyList<JsonObject> Items, string? Error)> ListAssessmentsWithStatusAsync(
        Guid userId, Guid courseId, CancellationToken ct)
    {
        if (_dataSource is null) return (Array.Empty<JsonObject>(), "database_unavailable");
        if (userId == Guid.Empty || courseId == Guid.Empty)
            return (Array.Empty<JsonObject>(), "invalid_identifier");
        try
        {
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            SELECT COALESCE(course_document->'assessments', '[]'::jsonb)::text
            FROM creator_courses c
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            WHERE c.id = @course_id AND w.user_id = @user_id;
            """, connection);
        command.Parameters.AddWithValue("course_id", courseId);
        command.Parameters.AddWithValue("user_id", userId);
        var json = await command.ExecuteScalarAsync(ct) as string;
        if (json is null) return (Array.Empty<JsonObject>(), null);
        var items = JsonNode.Parse(json)!.AsArray().OfType<JsonObject>()
            .Select(item => (JsonObject)item.DeepClone()).ToArray();
        return (items, null);
    }

    public async Task<string?> CreateLevelAsync(
        Guid userId, Guid courseId, JsonObject document, CancellationToken ct)
    {
        if (_dataSource is null) return "database_unavailable";
        if (!IsValidLevelDocument(document)) return "invalid_level_document";
        var levelId = ReadString(document["id"])!;
        var title = document["title"]!;
        document["documentType"] = "level";
        document["status"] = "draft";
        document["version"] = 1;
        if (document["units"] is not JsonArray) document["units"] = new JsonArray();

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        // Use the same parent-first lock order as SubmitAsync to serialize edits with review submission.
        await using (var courseLock = new NpgsqlCommand("""
            SELECT c.id
            FROM creator_courses c
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            WHERE c.id = @course_id AND w.user_id = @user_id
              AND w.status = 'active' AND c.status = 'draft'
            FOR UPDATE OF c;
            """, connection, transaction))
        {
            courseLock.Parameters.AddWithValue("course_id", courseId);
            courseLock.Parameters.AddWithValue("user_id", userId);
            if (await courseLock.ExecuteScalarAsync(ct) is null)
                return "course_not_found_locked_or_level_exists";
        }
        await using var insert = new NpgsqlCommand("""
            INSERT INTO creator_course_levels
                (id, creator_course_id, title, level_document, sort_order)
            SELECT @level_id, c.id, @title::jsonb, @document::jsonb,
                   COALESCE((SELECT max(sort_order) + 1 FROM creator_course_levels
                             WHERE creator_course_id = c.id), 0)
            FROM creator_courses c
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            WHERE c.id = @course_id AND w.user_id = @user_id
              AND w.status = 'active' AND c.status = 'draft'
            RETURNING sort_order;
            """, connection, transaction);
        insert.Parameters.AddWithValue("level_id", levelId);
        insert.Parameters.Add(new NpgsqlParameter("title", NpgsqlDbType.Text) { Value = title.ToJsonString() });
        insert.Parameters.Add(new NpgsqlParameter("document", NpgsqlDbType.Text) { Value = document.ToJsonString() });
        insert.Parameters.AddWithValue("course_id", courseId);
        insert.Parameters.AddWithValue("user_id", userId);
        var orderValue = await insert.ExecuteScalarAsync(ct);
        if (orderValue is null) return "course_not_found_locked_or_level_exists";
        var order = Convert.ToInt32(orderValue);
        await using var update = new NpgsqlCommand("""
            UPDATE creator_courses
            SET course_document = jsonb_set(
                jsonb_set(
                    course_document, '{levelRefs}',
                    COALESCE(course_document->'levelRefs', '[]'::jsonb) ||
                    jsonb_build_array(jsonb_build_object(
                        'id', @level_id, 'path', 'levels/' || @level_id || '.json',
                        'title', @title::jsonb, 'order', @sort_order,
                        'status', 'draft', 'reviewStatus', 'needs_review', 'version', 1)),
                    true),
                '{contentVersion}',
                to_jsonb(COALESCE((course_document->>'contentVersion')::int, 1) + 1), true),
                version = version + 1, updated_at = now()
            WHERE id = @course_id;
            """, connection, transaction);
        update.Parameters.AddWithValue("level_id", levelId);
        update.Parameters.Add(new NpgsqlParameter("title", NpgsqlDbType.Text) { Value = title.ToJsonString() });
        update.Parameters.AddWithValue("sort_order", order);
        update.Parameters.AddWithValue("course_id", courseId);
        await update.ExecuteNonQueryAsync(ct);
        await RecordAuditAsync(connection, transaction, userId,
            "creator.course_level_created", "creator_course", courseId.ToString(),
            new JsonObject { ["levelId"] = levelId, ["version"] = 1 }, ct);
        await transaction.CommitAsync(ct);
        return null;
    }

    public async Task<(IReadOnlyList<JsonObject> Items, string? Error)> ListLevelsWithStatusAsync(
        Guid userId, Guid courseId, CancellationToken ct)
    {
        if (_dataSource is null) return (Array.Empty<JsonObject>(), "database_unavailable");
        if (userId == Guid.Empty || courseId == Guid.Empty)
            return (Array.Empty<JsonObject>(), "invalid_identifier");
        try
        {
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            SELECT l.level_document::text
            FROM creator_course_levels l
            JOIN creator_courses c ON c.id = l.creator_course_id
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            WHERE c.id = @course_id AND w.user_id = @user_id
            ORDER BY l.sort_order, l.id;
            """, connection);
        command.Parameters.AddWithValue("course_id", courseId);
        command.Parameters.AddWithValue("user_id", userId);
        var result = new List<JsonObject>();
        await using var reader = await command.ExecuteReaderAsync(ct);
        while (await reader.ReadAsync(ct))
            result.Add(JsonNode.Parse(reader.GetString(0))!.AsObject());
        return (result, null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return (Array.Empty<JsonObject>(), "database_unavailable");
        }
    }

    public async Task<IReadOnlyList<JsonObject>?> ListSubmittedLevelsAsync(
        Guid courseId, CancellationToken ct)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using (var courseCheck = new NpgsqlCommand("""
            SELECT EXISTS(
                SELECT 1 FROM creator_courses
                WHERE id = @course_id AND status = 'submitted');
            """, connection))
        {
            courseCheck.Parameters.AddWithValue("course_id", courseId);
            if (await courseCheck.ExecuteScalarAsync(ct) is not true)
                return null;
        }

        await using var command = new NpgsqlCommand("""
            SELECT l.level_document::text
            FROM creator_course_levels l
            WHERE l.creator_course_id = @course_id
            ORDER BY l.sort_order, l.id;
            """, connection);
        command.Parameters.AddWithValue("course_id", courseId);
        var levels = new List<JsonObject>();
        await using var reader = await command.ExecuteReaderAsync(ct);
        while (await reader.ReadAsync(ct))
            levels.Add(JsonNode.Parse(reader.GetString(0))!.AsObject());
        return levels;
    }

    public async Task<string?> UpdateLevelAsync(
        Guid userId, Guid courseId, string levelId, int expectedVersion,
        JsonObject document, CancellationToken ct)
    {
        if (_dataSource is null) return "database_unavailable";
        var title = document["title"];
        if (expectedVersion < 1 || ReadString(document["id"]) != levelId
            || !IsValidLevelDocument(document))
            return "invalid_level_document";
        document["documentType"] = "level";
        document["status"] = "draft";
        document["version"] = expectedVersion + 1;
        if (document["units"] is not JsonArray) document["units"] = new JsonArray();
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        // Lock the parent before the level row; SubmitAsync follows the same order.
        await using (var courseLock = new NpgsqlCommand("""
            SELECT c.id
            FROM creator_courses c
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            WHERE c.id = @course_id AND w.user_id = @user_id
              AND w.status = 'active' AND c.status = 'draft'
            FOR UPDATE OF c;
            """, connection, transaction))
        {
            courseLock.Parameters.AddWithValue("course_id", courseId);
            courseLock.Parameters.AddWithValue("user_id", userId);
            if (await courseLock.ExecuteScalarAsync(ct) is null)
                return "level_not_found_locked_or_version_conflict";
        }
        await using var command = new NpgsqlCommand("""
            UPDATE creator_course_levels l
            SET title = @title::jsonb, level_document = @document::jsonb,
                version = version + 1, updated_at = now()
            FROM creator_courses c
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            WHERE l.creator_course_id = c.id AND c.id = @course_id
              AND w.user_id = @user_id AND w.status = 'active'
              AND c.status = 'draft' AND l.id = @level_id AND l.status = 'draft'
              AND l.version = @expected_version;
            """, connection, transaction);
        command.Parameters.Add(new NpgsqlParameter("title", NpgsqlDbType.Text) { Value = title.ToJsonString() });
        command.Parameters.Add(new NpgsqlParameter("document", NpgsqlDbType.Text) { Value = document.ToJsonString() });
        command.Parameters.AddWithValue("course_id", courseId);
        command.Parameters.AddWithValue("user_id", userId);
        command.Parameters.AddWithValue("level_id", levelId);
        command.Parameters.AddWithValue("expected_version", expectedVersion);
        if (await command.ExecuteNonQueryAsync(ct) != 1) return "level_not_found_locked_or_version_conflict";
        await using var sync = new NpgsqlCommand("""
            UPDATE creator_courses
            SET course_document = jsonb_set(
                jsonb_set(course_document, '{levelRefs}',
                    (SELECT jsonb_agg(
                        CASE WHEN item->>'id' = @level_id
                             THEN jsonb_set(jsonb_set(item, '{version}', to_jsonb(@version), true),
                                            '{title}', @title::jsonb, true)
                             ELSE item END ORDER BY (item->>'order')::int)
                     FROM jsonb_array_elements(course_document->'levelRefs') item), true),
                '{contentVersion}',
                to_jsonb(COALESCE((course_document->>'contentVersion')::int, 1) + 1), true),
                version = version + 1, updated_at = now()
            WHERE id = @course_id;
            """, connection, transaction);
        sync.Parameters.AddWithValue("level_id", levelId);
        sync.Parameters.AddWithValue("version", expectedVersion + 1);
        sync.Parameters.Add(new NpgsqlParameter("title", NpgsqlDbType.Text) { Value = title.ToJsonString() });
        sync.Parameters.AddWithValue("course_id", courseId);
        await sync.ExecuteNonQueryAsync(ct);
        await RecordAuditAsync(connection, transaction, userId,
            "creator.course_level_updated", "creator_course", courseId.ToString(),
            new JsonObject { ["levelId"] = levelId, ["version"] = expectedVersion + 1 }, ct);
        await transaction.CommitAsync(ct);
        return null;
    }

    private static async Task RecordAuditAsync(
        NpgsqlConnection connection, NpgsqlTransaction transaction, Guid actorUserId,
        string action, string resourceType, string resourceId, JsonObject metadata,
        CancellationToken ct)
    {
        await using var audit = new NpgsqlCommand("""
            INSERT INTO academy_audit_events
                (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
            VALUES
                (@id, @actor, NULL, @action, @resource_type, @resource_id, @metadata);
            """, connection, transaction);
        audit.Parameters.AddWithValue("id", Guid.NewGuid());
        audit.Parameters.AddWithValue("actor", actorUserId);
        audit.Parameters.AddWithValue("action", action);
        audit.Parameters.AddWithValue("resource_type", resourceType);
        audit.Parameters.AddWithValue("resource_id", resourceId);
        audit.Parameters.Add("metadata", NpgsqlTypes.NpgsqlDbType.Jsonb).Value =
            metadata.ToJsonString();
        await audit.ExecuteNonQueryAsync(ct);
    }

    private static async Task<List<CreatorCourseRecord>> ReadManyAsync(NpgsqlCommand command, CancellationToken ct)
    {
        var result = new List<CreatorCourseRecord>();
        await using var reader = await command.ExecuteReaderAsync(ct);
        while (await reader.ReadAsync(ct)) result.Add(Read(reader));
        return result;
    }

    private static CreatorCourseRecord Read(NpgsqlDataReader reader) => new(
        reader.GetGuid(0), reader.GetGuid(1), reader.GetString(2), reader.GetString(3),
        reader.GetString(4), JsonNode.Parse(reader.GetString(5))!.AsObject(),
        reader.GetString(6), reader.GetInt32(7), Utc(reader.GetDateTime(8)), Utc(reader.GetDateTime(9)));

    private static DateTimeOffset Utc(DateTime value) =>
        new(DateTime.SpecifyKind(value, DateTimeKind.Utc));

    public static bool IsValidCourseDocument(JsonObject document) =>
        TryReadMetadata(document, out _, out _, out _);

    private static bool TryReadMetadata(JsonObject document, out string title, out string description, out string language)
    {
        title = ReadLocalized(document["title"]);
        description = ReadLocalized(document["description"]);
        language = ReadString(document["language"])?.Trim() ?? "";
        var academic = document["academic"] as JsonObject;
        var delivery = document["delivery"] as JsonObject;
        var provenance = document["provenance"] as JsonObject;
        var stage = ReadString(academic?["stage"]);
        var subjectId = ReadString(academic?["subjectId"]);
        var deliveryMode = ReadString(delivery?["mode"]);
        var license = ReadString(provenance?["license"]);
        var reviewStatus = ReadString(provenance?["reviewStatus"]);
        var courseId = ReadString(document["id"]) ?? "";
        var slug = ReadString(document["slug"]) ?? "";
        return ReadString(document["documentType"]) == "course"
            && System.Text.RegularExpressions.Regex.IsMatch(courseId, "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$")
            && System.Text.RegularExpressions.Regex.IsMatch(slug, "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,99}$")
            && title.Length is >= 2 and <= 200
            && description.Length <= 10000
            && System.Text.RegularExpressions.Regex.IsMatch(language, "^[a-z]{2,3}(-[A-Z]{2})?$")
            && (stage is "basic" or "secondary" or "university" or "professional")
            && !string.IsNullOrWhiteSpace(subjectId)
            && (deliveryMode is "self_paced" or "instructor_led" or "blended" or "live_online")
            && (document["visibility"]?.GetValue<string>() is "private" or "unlisted" or "public")
            && document["levelRefs"] is JsonArray
            && (ReadInt(document["contentVersion"]) is > 0)
            && !string.IsNullOrWhiteSpace(license)
            && (reviewStatus is "needs_review" or "in_review" or "approved" or "rejected");
    }

    public static bool IsValidAssessmentDocument(JsonObject assessment)
    {
        var id = ReadString(assessment["id"]) ?? "";
        var title = assessment["title"] as JsonObject;
        var questions = assessment["questions"] as JsonArray;
        var threshold = assessment["passThresholdPercent"] is JsonValue thresholdValue
            && thresholdValue.TryGetValue<double>(out var parsedThreshold) ? parsedThreshold : 60d;
        if (!System.Text.RegularExpressions.Regex.IsMatch(id, "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$")
            || title is null || title.Count == 0
            || title.Any(item => item.Value is not JsonValue value
                || !value.TryGetValue<string>(out var text) || string.IsNullOrWhiteSpace(text))
            || threshold is < 0 or > 100
            || questions is null || questions.Count == 0 || questions.Count > 200)
            return false;
        var seen = new HashSet<string>(StringComparer.Ordinal);
        foreach (var question in questions.OfType<JsonObject>())
        {
            var questionId = ReadString(question["id"]) ?? "";
            var prompt = question["prompt"] as JsonObject;
            var type = ReadString(question["type"]);
            var pointsValid = question["points"] is JsonValue pointsValue
                && pointsValue.TryGetValue<double>(out var points) && points >= 0;
            if (!System.Text.RegularExpressions.Regex.IsMatch(
                    questionId, "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$")
                || !seen.Add(questionId) || !pointsValid
                || prompt is null || prompt.Count == 0
                || prompt.Any(item => item.Value is not JsonValue promptValue
                    || !promptValue.TryGetValue<string>(out var promptText)
                    || string.IsNullOrWhiteSpace(promptText))
                || (type is not ("single_choice" or "multiple_choice" or "short_answer")))
                return false;
            if (type is "single_choice" or "multiple_choice")
            {
                var options = question["options"] as JsonArray;
                var correct = question["correctOptionIds"] as JsonArray;
                var optionObjects = options?.OfType<JsonObject>().ToArray() ?? [];
                var optionIds = optionObjects.Select(option => ReadString(option["id"]))
                    .Where(optionId => !string.IsNullOrWhiteSpace(optionId)).ToHashSet(StringComparer.Ordinal);
                var correctIds = correct?.Select(ReadString).ToArray() ?? [];
                var optionsValid = optionObjects.All(option =>
                    System.Text.RegularExpressions.Regex.IsMatch(
                        ReadString(option["id"]) ?? "", "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$")
                    && option["text"] is JsonObject optionText && optionText.Count > 0
                    && optionText.All(item => item.Value is JsonValue textValue
                        && textValue.TryGetValue<string>(out var optionLabel)
                        && !string.IsNullOrWhiteSpace(optionLabel)));
                if (options is null || options.Count < 2 || options.Count > 10
                    || optionObjects.Length != options.Count || !optionsValid || optionIds.Count != options.Count
                    || correctIds.Length == 0 || correctIds.Any(answer => answer is null || !optionIds.Contains(answer))
                    || correctIds.Distinct(StringComparer.Ordinal).Count() != correctIds.Length
                    || (type == "single_choice" && correctIds.Length != 1)
                    || question["correctTextAnswers"] is not null)
                    return false;
            }
            else
            {
                var textAnswers = question["correctTextAnswers"] as JsonArray;
                if (textAnswers is null || textAnswers.Count == 0 || textAnswers.Count > 50
                    || textAnswers.Any(answer => answer is not JsonValue value
                        || !value.TryGetValue<string>(out var textAnswer)
                        || string.IsNullOrWhiteSpace(textAnswer) || textAnswer.Length > 500)
                    || textAnswers.Select(answer => answer!.GetValue<string>().Trim())
                        .Distinct(StringComparer.OrdinalIgnoreCase).Count() != textAnswers.Count
                    || (question["options"] is JsonArray suppliedOptions && suppliedOptions.Count != 0)
                    || question["correctOptionIds"] is not null
                    || question["correctOptionId"] is not null)
                    return false;
            }
        }
        return questions.Count == questions.OfType<JsonObject>().Count();
    }

    public static bool IsValidLevelDocument(JsonObject document)
    {
        static bool ValidId(string? value) =>
            value is not null && System.Text.RegularExpressions.Regex.IsMatch(
                value, "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$");
        static bool ValidLocalized(JsonNode? node) =>
            node is JsonObject localized && localized.Count > 0
            && localized.All(item => item.Value is JsonValue value
                && value.TryGetValue<string>(out var text)
                && !string.IsNullOrWhiteSpace(text));
        static bool ValidOrder(JsonNode? node) =>
            node is JsonValue value && value.TryGetValue<int>(out var order) && order >= 0;

        if (!ValidId(ReadString(document["id"]))
            || !ValidId(ReadString(document["courseId"]))
            || !ValidLocalized(document["title"])
            || ReadString(document["documentType"]) != "level"
            || document["units"] is not JsonArray units || units.Count > 100
            || document["assessments"] is not JsonArray)
            return false;

        var unitIds = new HashSet<string>(StringComparer.Ordinal);
        foreach (var unit in units.OfType<JsonObject>())
        {
            var unitId = ReadString(unit["id"]);
            if (!ValidId(unitId) || !unitIds.Add(unitId) || !ValidLocalized(unit["title"])
                || !ValidOrder(unit["order"]) || unit["lessons"] is not JsonArray lessons)
                return false;

            var lessonIds = new HashSet<string>(StringComparer.Ordinal);
            foreach (var lesson in lessons.OfType<JsonObject>())
            {
                var lessonId = ReadString(lesson["id"]);
                var content = lesson["content"] as JsonObject;
                var blocks = content?["blocks"] as JsonArray;
                if (!ValidId(lessonId) || !lessonIds.Add(lessonId)
                    || !ValidLocalized(lesson["title"]) || !ValidOrder(lesson["order"])
                    || lesson["contentVersion"] is not JsonValue contentVersionValue
                    || !contentVersionValue.TryGetValue<int>(out var contentVersion)
                    || contentVersion < 1
                    || ReadString(lesson["status"]) is not ("draft" or "review" or "approved" or "published" or "archived")
                    || blocks is null)
                    return false;
                foreach (var block in blocks.OfType<JsonObject>())
                {
                    var type = ReadString(block["type"]);
                    if (type is not ("text" or "heading" or "code" or "quote" or "image" or "callout"))
                        return false;
                    if (type is "text" or "heading" or "quote" or "callout")
                    {
                        if (!ValidLocalized(block["text"])) return false;
                    }
                    if (type == "code" && string.IsNullOrWhiteSpace(ReadString(block["code"])))
                        return false;
                    if (type == "image" && string.IsNullOrWhiteSpace(ReadString(block["assetId"])))
                        return false;
                }
                if (blocks.Count != blocks.OfType<JsonObject>().Count()) return false;
            }
            if (lessons.Count != lessons.OfType<JsonObject>().Count()) return false;
        }
        return units.Count == units.OfType<JsonObject>().Count();
    }

    private static string? ReadString(JsonNode? node) =>
        node is JsonValue value && value.TryGetValue<string>(out var text) ? text : null;

    private static int? ReadInt(JsonNode? node) =>
        node is JsonValue value && value.TryGetValue<int>(out var number) ? number : null;

    private static string ReadLocalized(JsonNode? node)
    {
        if (node is JsonValue value && value.TryGetValue<string>(out var text))
            return text.Trim();
        if (node is not JsonObject localized) return "";
        foreach (var key in new[] { "ar", "en" })
            if (localized[key] is JsonValue candidate
                && candidate.TryGetValue<string>(out var localizedText)
                && !string.IsNullOrWhiteSpace(localizedText))
                return localizedText.Trim();
        return localized.Select(pair => pair.Value is JsonValue candidate
                && candidate.TryGetValue<string>(out var localizedText) ? localizedText : null)
            .FirstOrDefault(value => !string.IsNullOrWhiteSpace(value))?.Trim() ?? "";
    }
}

                        THEN (lesson->>'contentVersion')::integer ELSE 1 END,
                   now(), now()
            FROM creator_course_enrollments e
            JOIN creator_courses c ON c.id = e.course_id
            JOIN creator_course_levels l ON l.creator_course_id = c.id
            CROSS JOIN LATERAL jsonb_array_elements(
                CASE WHEN jsonb_typeof(l.level_document->'units') = 'array'
                     THEN l.level_document->'units' ELSE '[]'::jsonb END) AS unit_rows(unit)
            CROSS JOIN LATERAL jsonb_array_elements(
                CASE WHEN jsonb_typeof(unit->'lessons') = 'array'
                     THEN unit->'lessons' ELSE '[]'::jsonb END) AS lesson_rows(lesson)
            WHERE e.id = @enrollment_id
              AND e.learner_user_id = @learner
              AND e.status = 'active'
              AND c.status = 'published'
              AND l.status = 'published'
              AND lesson->>'id' = @lesson_id
            ON CONFLICT (enrollment_id, lesson_id)
            DO UPDATE SET
                content_version = EXCLUDED.content_version,
                completed_at = COALESCE(
                    creator_course_lesson_progress.completed_at, now()),
                updated_at = now()
            RETURNING lesson_id, content_version, completed_at;
            """, connection);
        command.Parameters.AddWithValue("id", Guid.NewGuid());
        command.Parameters.AddWithValue("enrollment_id", enrollmentId);
        command.Parameters.AddWithValue("learner", learnerUserId);
        command.Parameters.AddWithValue("lesson_id", lessonId.Trim());
        await using var reader = await command.ExecuteReaderAsync(ct);
        if (!await reader.ReadAsync(ct)) return null;
        var completedAt = reader.GetDateTime(2);
        return new JsonObject
        {
            ["lessonId"] = reader.GetString(0),
            ["contentVersion"] = reader.GetInt32(1),
            ["completedAt"] = new DateTimeOffset(DateTime.SpecifyKind(
                completedAt, DateTimeKind.Utc)).ToString("O")
        };
    }

    public async Task<JsonObject?> GetPublishedLevelAsync(
        string slug, Guid courseId, string levelId, Guid? learnerUserId, CancellationToken ct)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            SELECT l.level_document::text
            FROM creator_course_levels l
            JOIN creator_courses c ON c.id = l.creator_course_id
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            JOIN educator_profiles ep ON ep.user_id = w.user_id
            JOIN academy_users u ON u.id = w.user_id
            WHERE w.public_slug = @slug AND w.status = 'active' AND u.is_active = true
              AND ep.status = 'published' AND ep.public_profile = true
              AND c.id = @course_id AND c.status = 'published'
              AND c.course_document->>'visibility' = 'public'
              AND c.course_document#>>'{provenance,reviewStatus}' = 'approved'
              AND (
                  NOT EXISTS (
                      SELECT 1 FROM creator_course_prices p
                      WHERE p.course_id = c.id AND p.is_active = true
                  )
                  OR EXISTS (
                      SELECT 1 FROM creator_course_enrollments e
                      WHERE e.course_id = c.id
                        AND e.learner_user_id = @learner_user_id
                        AND e.status = 'active'
                  )
              )
              AND l.id = @level_id AND l.status = 'published';
            """, connection);
        command.Parameters.AddWithValue("slug", slug.Trim().ToLowerInvariant());
        command.Parameters.AddWithValue("course_id", courseId);
        command.Parameters.AddWithValue("level_id", levelId);
        command.Parameters.AddWithValue("learner_user_id", (object?)learnerUserId ?? DBNull.Value);
        var json = await command.ExecuteScalarAsync(ct) as string;
        return json is null ? null : JsonNode.Parse(json)!.AsObject();
    }

    public static JsonObject ToStudentAssessment(JsonObject source)
    {
        var assessment = (JsonObject)source.DeepClone();
        if (assessment["questions"] is JsonArray questions)
        {
            foreach (var question in questions.OfType<JsonObject>())
            {
                question.Remove("correctOptionId");
                question.Remove("correctOptionIds");
                question.Remove("correctTextAnswers");
            }
        }
        return assessment;
    }

    public static JsonObject ToStudentLevelDocument(JsonObject source)
    {
        var level = (JsonObject)source.DeepClone();

        // Public previews must never disclose private storage identifiers, signed-media
        // references, live meeting URLs, or internal review/source metadata.
        level.Remove("media");
        level.Remove("liveSessions");
        level.Remove("provenance");

        if (level["units"] is JsonArray units)
        {
            foreach (var unit in units.OfType<JsonObject>())
            {
                unit.Remove("media");
                if (unit["lessons"] is not JsonArray lessons) continue;
                foreach (var lesson in lessons.OfType<JsonObject>())
                {
                    lesson.Remove("media");
                    if (lesson["content"]?["blocks"] is not JsonArray blocks) continue;
                    var safeBlocks = blocks.OfType<JsonObject>()
                        .Where(block => ReadString(block["type"]) != "image")
                        .Select(block =>
                        {
                            var safeBlock = (JsonObject)block.DeepClone();
                            safeBlock.Remove("assetId");
                            return (JsonNode?)safeBlock;
                        }).ToArray();
                    lesson["content"]!["blocks"] = new JsonArray(safeBlocks);
                }
            }
        }

        if (level["assessments"] is JsonArray assessments)
        {
            level["assessments"] = new JsonArray(assessments.OfType<JsonObject>()
                .Where(item => ReadString(item["status"]) == "published")
                .Select(ToStudentAssessment).Cast<JsonNode?>().ToArray());
        }
        return level;
    }

    public async Task<IReadOnlyList<CreatorCourseCatalogItem>> ListPublishedCatalogAsync(
        CancellationToken ct)
    {
        if (_dataSource is null) return Array.Empty<CreatorCourseCatalogItem>();
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            SELECT c.id, w.public_slug, ep.display_name, c.title, c.description, c.language_code,
                   CASE
                       WHEN jsonb_typeof(c.course_document->'levelRefs') = 'array'
                       THEN jsonb_array_length(c.course_document->'levelRefs')
                       ELSE 0
                   END AS level_count,
                   c.updated_at
            FROM creator_courses c
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            JOIN educator_profiles ep ON ep.user_id = w.user_id
            JOIN academy_users u ON u.id = w.user_id
            WHERE c.status = 'published' AND w.status = 'active' AND u.is_active = true
              AND c.course_document->>'visibility' = 'public'
              AND c.course_document#>>'{provenance,reviewStatus}' = 'approved'
              AND ep.status = 'published' AND ep.public_profile = true
            ORDER BY c.updated_at DESC, c.id
            LIMIT 200;
            """, connection);
        await using var reader = await command.ExecuteReaderAsync(ct);
        var courses = new List<CreatorCourseCatalogItem>();
        while (await reader.ReadAsync(ct))
        {
            var updatedAt = reader.GetDateTime(7);
            courses.Add(new CreatorCourseCatalogItem(
                reader.GetGuid(0), reader.GetString(1), reader.GetString(2),
                reader.GetString(3), reader.GetString(4), reader.GetString(5),
                reader.GetInt32(6),
                new DateTimeOffset(DateTime.SpecifyKind(updatedAt, DateTimeKind.Utc))));
        }
        return courses;
    }

    public async Task<IReadOnlyList<CreatorCourseCatalogItem>> ListPublishedCatalogByCreatorAsync(
        string slug, CancellationToken ct)
    {
        if (_dataSource is null) return Array.Empty<CreatorCourseCatalogItem>();
        var normalizedSlug = slug?.Trim().ToLowerInvariant();
        if (string.IsNullOrWhiteSpace(normalizedSlug) || normalizedSlug.Length > 80)
            return Array.Empty<CreatorCourseCatalogItem>();

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            SELECT c.id, w.public_slug, ep.display_name, c.title, c.description, c.language_code,
                   CASE
                       WHEN jsonb_typeof(c.course_document->'levelRefs') = 'array'
                       THEN jsonb_array_length(c.course_document->'levelRefs')
                       ELSE 0
                   END AS level_count,
                   c.updated_at
            FROM creator_courses c
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            JOIN educator_profiles ep ON ep.user_id = w.user_id
            JOIN academy_users u ON u.id = w.user_id
            WHERE w.public_slug = @slug AND w.status = 'active' AND u.is_active = true
              AND c.status = 'published'
              AND c.course_document->>'visibility' = 'public'
              AND c.course_document#>>'{provenance,reviewStatus}' = 'approved'
              AND ep.status = 'published' AND ep.public_profile = true
            ORDER BY c.updated_at DESC, c.id
            LIMIT 100;
            """, connection);
        command.Parameters.AddWithValue("slug", normalizedSlug);
        await using var reader = await command.ExecuteReaderAsync(ct);
        var courses = new List<CreatorCourseCatalogItem>();
        while (await reader.ReadAsync(ct))
        {
            var updatedAt = reader.GetDateTime(7);
            courses.Add(new CreatorCourseCatalogItem(
                reader.GetGuid(0), reader.GetString(1), reader.GetString(2),
                reader.GetString(3), reader.GetString(4), reader.GetString(5),
                reader.GetInt32(6),
                new DateTimeOffset(DateTime.SpecifyKind(updatedAt, DateTimeKind.Utc))));
        }
        return courses;
    }

    public async Task<CreatorCourseRecord?> GetPublishedAsync(string slug, Guid courseId, CancellationToken ct)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            SELECT c.id, c.creator_workspace_id, c.title, c.description, c.language_code,
                   c.course_document::text, c.status, c.version, c.created_at, c.updated_at
            FROM creator_courses c
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            JOIN educator_profiles ep ON ep.user_id = w.user_id
            JOIN academy_users u ON u.id = w.user_id
            WHERE w.public_slug = @slug AND w.status = 'active' AND u.is_active = true
              AND ep.status = 'published' AND ep.public_profile = true
              AND c.id = @course_id AND c.status = 'published'
              AND c.course_document->>'visibility' = 'public'
              AND c.course_document#>>'{provenance,reviewStatus}' = 'approved';
            """, connection);
        command.Parameters.AddWithValue("slug", slug.Trim().ToLowerInvariant());
        command.Parameters.AddWithValue("course_id", courseId);
        await using var reader = await command.ExecuteReaderAsync(ct);
        return await reader.ReadAsync(ct) ? Read(reader) : null;
    }

    public async Task<string?> CreateAssessmentAsync(
        Guid userId, Guid courseId, JsonObject assessment, CancellationToken ct)
    {
        if (_dataSource is null) return "database_unavailable";
        if (!IsValidAssessmentDocument(assessment)) return "invalid_assessment_document";
        assessment["scope"] = "course";
        assessment["status"] = "draft";
        assessment["version"] = 1;
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            UPDATE creator_courses c
            SET course_document = jsonb_set(
                    jsonb_set(
                        course_document,
                        '{assessments}',
                        COALESCE(course_document->'assessments', '[]'::jsonb) ||
                            jsonb_build_array(@assessment::jsonb),
                        true),
                    '{contentVersion}',
                    to_jsonb(COALESCE((course_document->>'contentVersion')::int, 1) + 1), true),
                version = version + 1, updated_at = now()
            FROM creator_workspaces w
            WHERE c.creator_workspace_id = w.id AND w.user_id = @user_id
              AND w.status = 'active' AND c.id = @course_id AND c.status = 'draft'
              AND NOT EXISTS (
                  SELECT 1 FROM jsonb_array_elements(
                      COALESCE(c.course_document->'assessments', '[]'::jsonb)) existing
                  WHERE existing->>'id' = @assessment_id);
            """, connection);
        command.Parameters.Add(new NpgsqlParameter("assessment", NpgsqlDbType.Text)
            { Value = assessment.ToJsonString() });
        command.Parameters.AddWithValue("assessment_id", assessment["id"]!.GetValue<string>());
        command.Parameters.AddWithValue("course_id", courseId);
        command.Parameters.AddWithValue("user_id", userId);
        return await command.ExecuteNonQueryAsync(ct) == 1 ? null : "course_not_found_locked_or_assessment_exists";
    }

    public async Task<IReadOnlyList<JsonObject>> ListAssessmentsAsync(
        Guid userId, Guid courseId, CancellationToken ct)
    {
        if (_dataSource is null) return Array.Empty<JsonObject>();
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            SELECT COALESCE(course_document->'assessments', '[]'::jsonb)::text
            FROM creator_courses c
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            WHERE c.id = @course_id AND w.user_id = @user_id;
            """, connection);
        command.Parameters.AddWithValue("course_id", courseId);
        command.Parameters.AddWithValue("user_id", userId);
        var json = await command.ExecuteScalarAsync(ct) as string;
        if (json is null) return Array.Empty<JsonObject>();
        return JsonNode.Parse(json)!.AsArray().OfType<JsonObject>()
            .Select(item => (JsonObject)item.DeepClone()).ToArray();
    }

    public async Task<string?> CreateLevelAsync(
        Guid userId, Guid courseId, JsonObject document, CancellationToken ct)
    {
        if (_dataSource is null) return "database_unavailable";
        if (!IsValidLevelDocument(document)) return "invalid_level_document";
        var levelId = ReadString(document["id"])!;
        var title = document["title"]!;
        document["documentType"] = "level";
        document["status"] = "draft";
        document["version"] = 1;
        if (document["units"] is not JsonArray) document["units"] = new JsonArray();

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        // Use the same parent-first lock order as SubmitAsync to serialize edits with review submission.
        await using (var courseLock = new NpgsqlCommand("""
            SELECT c.id
            FROM creator_courses c
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            WHERE c.id = @course_id AND w.user_id = @user_id
              AND w.status = 'active' AND c.status = 'draft'
            FOR UPDATE OF c;
            """, connection, transaction))
        {
            courseLock.Parameters.AddWithValue("course_id", courseId);
            courseLock.Parameters.AddWithValue("user_id", userId);
            if (await courseLock.ExecuteScalarAsync(ct) is null)
                return "course_not_found_locked_or_level_exists";
        }
        await using var insert = new NpgsqlCommand("""
            INSERT INTO creator_course_levels
                (id, creator_course_id, title, level_document, sort_order)
            SELECT @level_id, c.id, @title::jsonb, @document::jsonb,
                   COALESCE((SELECT max(sort_order) + 1 FROM creator_course_levels
                             WHERE creator_course_id = c.id), 0)
            FROM creator_courses c
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            WHERE c.id = @course_id AND w.user_id = @user_id
              AND w.status = 'active' AND c.status = 'draft'
            RETURNING sort_order;
            """, connection, transaction);
        insert.Parameters.AddWithValue("level_id", levelId);
        insert.Parameters.Add(new NpgsqlParameter("title", NpgsqlDbType.Text) { Value = title.ToJsonString() });
        insert.Parameters.Add(new NpgsqlParameter("document", NpgsqlDbType.Text) { Value = document.ToJsonString() });
        insert.Parameters.AddWithValue("course_id", courseId);
        insert.Parameters.AddWithValue("user_id", userId);
        var orderValue = await insert.ExecuteScalarAsync(ct);
        if (orderValue is null) return "course_not_found_locked_or_level_exists";
        var order = Convert.ToInt32(orderValue);
        await using var update = new NpgsqlCommand("""
            UPDATE creator_courses
            SET course_document = jsonb_set(
                jsonb_set(
                    course_document, '{levelRefs}',
                    COALESCE(course_document->'levelRefs', '[]'::jsonb) ||
                    jsonb_build_array(jsonb_build_object(
                        'id', @level_id, 'path', 'levels/' || @level_id || '.json',
                        'title', @title::jsonb, 'order', @sort_order,
                        'status', 'draft', 'reviewStatus', 'needs_review', 'version', 1)),
                    true),
                '{contentVersion}',
                to_jsonb(COALESCE((course_document->>'contentVersion')::int, 1) + 1), true),
                version = version + 1, updated_at = now()
            WHERE id = @course_id;
            """, connection, transaction);
        update.Parameters.AddWithValue("level_id", levelId);
        update.Parameters.Add(new NpgsqlParameter("title", NpgsqlDbType.Text) { Value = title.ToJsonString() });
        update.Parameters.AddWithValue("sort_order", order);
        update.Parameters.AddWithValue("course_id", courseId);
        await update.ExecuteNonQueryAsync(ct);
        await transaction.CommitAsync(ct);
        return null;
    }

    public async Task<IReadOnlyList<JsonObject>> ListLevelsAsync(
        Guid userId, Guid courseId, CancellationToken ct)
    {
        if (_dataSource is null) return Array.Empty<JsonObject>();
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            SELECT l.level_document::text
            FROM creator_course_levels l
            JOIN creator_courses c ON c.id = l.creator_course_id
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            WHERE c.id = @course_id AND w.user_id = @user_id
            ORDER BY l.sort_order, l.id;
            """, connection);
        command.Parameters.AddWithValue("course_id", courseId);
        command.Parameters.AddWithValue("user_id", userId);
        var result = new List<JsonObject>();
        await using var reader = await command.ExecuteReaderAsync(ct);
        while (await reader.ReadAsync(ct))
            result.Add(JsonNode.Parse(reader.GetString(0))!.AsObject());
        return result;
    }

    public async Task<IReadOnlyList<JsonObject>?> ListSubmittedLevelsAsync(
        Guid courseId, CancellationToken ct)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using (var courseCheck = new NpgsqlCommand("""
            SELECT EXISTS(
                SELECT 1 FROM creator_courses
                WHERE id = @course_id AND status = 'submitted');
            """, connection))
        {
            courseCheck.Parameters.AddWithValue("course_id", courseId);
            if (await courseCheck.ExecuteScalarAsync(ct) is not true)
                return null;
        }

        await using var command = new NpgsqlCommand("""
            SELECT l.level_document::text
            FROM creator_course_levels l
            WHERE l.creator_course_id = @course_id
            ORDER BY l.sort_order, l.id;
            """, connection);
        command.Parameters.AddWithValue("course_id", courseId);
        var levels = new List<JsonObject>();
        await using var reader = await command.ExecuteReaderAsync(ct);
        while (await reader.ReadAsync(ct))
            levels.Add(JsonNode.Parse(reader.GetString(0))!.AsObject());
        return levels;
    }

    public async Task<string?> UpdateLevelAsync(
        Guid userId, Guid courseId, string levelId, int expectedVersion,
        JsonObject document, CancellationToken ct)
    {
        if (_dataSource is null) return "database_unavailable";
        var title = document["title"];
        if (expectedVersion < 1 || ReadString(document["id"]) != levelId
            || !IsValidLevelDocument(document))
            return "invalid_level_document";
        document["documentType"] = "level";
        document["status"] = "draft";
        document["version"] = expectedVersion + 1;
        if (document["units"] is not JsonArray) document["units"] = new JsonArray();
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        // Lock the parent before the level row; SubmitAsync follows the same order.
        await using (var courseLock = new NpgsqlCommand("""
            SELECT c.id
            FROM creator_courses c
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            WHERE c.id = @course_id AND w.user_id = @user_id
              AND w.status = 'active' AND c.status = 'draft'
            FOR UPDATE OF c;
            """, connection, transaction))
        {
            courseLock.Parameters.AddWithValue("course_id", courseId);
            courseLock.Parameters.AddWithValue("user_id", userId);
            if (await courseLock.ExecuteScalarAsync(ct) is null)
                return "level_not_found_locked_or_version_conflict";
        }
        await using var command = new NpgsqlCommand("""
            UPDATE creator_course_levels l
            SET title = @title::jsonb, level_document = @document::jsonb,
                version = version + 1, updated_at = now()
            FROM creator_courses c
            JOIN creator_workspaces w ON w.id = c.creator_workspace_id
            WHERE l.creator_course_id = c.id AND c.id = @course_id
              AND w.user_id = @user_id AND w.status = 'active'
              AND c.status = 'draft' AND l.id = @level_id AND l.status = 'draft'
              AND l.version = @expected_version;
            """, connection, transaction);
        command.Parameters.Add(new NpgsqlParameter("title", NpgsqlDbType.Text) { Value = title.ToJsonString() });
        command.Parameters.Add(new NpgsqlParameter("document", NpgsqlDbType.Text) { Value = document.ToJsonString() });
        command.Parameters.AddWithValue("course_id", courseId);
        command.Parameters.AddWithValue("user_id", userId);
        command.Parameters.AddWithValue("level_id", levelId);
        command.Parameters.AddWithValue("expected_version", expectedVersion);
        if (await command.ExecuteNonQueryAsync(ct) != 1) return "level_not_found_locked_or_version_conflict";
        await using var sync = new NpgsqlCommand("""
            UPDATE creator_courses
            SET course_document = jsonb_set(
                jsonb_set(course_document, '{levelRefs}',
                    (SELECT jsonb_agg(
                        CASE WHEN item->>'id' = @level_id
                             THEN jsonb_set(jsonb_set(item, '{version}', to_jsonb(@version), true),
                                            '{title}', @title::jsonb, true)
                             ELSE item END ORDER BY (item->>'order')::int)
                     FROM jsonb_array_elements(course_document->'levelRefs') item), true),
                '{contentVersion}',
                to_jsonb(COALESCE((course_document->>'contentVersion')::int, 1) + 1), true),
                version = version + 1, updated_at = now()
            WHERE id = @course_id;
            """, connection, transaction);
        sync.Parameters.AddWithValue("level_id", levelId);
        sync.Parameters.AddWithValue("version", expectedVersion + 1);
        sync.Parameters.Add(new NpgsqlParameter("title", NpgsqlDbType.Text) { Value = title.ToJsonString() });
        sync.Parameters.AddWithValue("course_id", courseId);
        await sync.ExecuteNonQueryAsync(ct);
        await transaction.CommitAsync(ct);
        return null;
    }

    private static async Task<List<CreatorCourseRecord>> ReadManyAsync(NpgsqlCommand command, CancellationToken ct)
    {
        var result = new List<CreatorCourseRecord>();
        await using var reader = await command.ExecuteReaderAsync(ct);
        while (await reader.ReadAsync(ct)) result.Add(Read(reader));
        return result;
    }

    private static CreatorCourseRecord Read(NpgsqlDataReader reader) => new(
        reader.GetGuid(0), reader.GetGuid(1), reader.GetString(2), reader.GetString(3),
        reader.GetString(4), JsonNode.Parse(reader.GetString(5))!.AsObject(),
        reader.GetString(6), reader.GetInt32(7), Utc(reader.GetDateTime(8)), Utc(reader.GetDateTime(9)));

    private static DateTimeOffset Utc(DateTime value) =>
        new(DateTime.SpecifyKind(value, DateTimeKind.Utc));

    public static bool IsValidCourseDocument(JsonObject document) =>
        TryReadMetadata(document, out _, out _, out _);

    private static bool TryReadMetadata(JsonObject document, out string title, out string description, out string language)
    {
        title = ReadLocalized(document["title"]);
        description = ReadLocalized(document["description"]);
        language = ReadString(document["language"])?.Trim() ?? "";
        var academic = document["academic"] as JsonObject;
        var delivery = document["delivery"] as JsonObject;
        var provenance = document["provenance"] as JsonObject;
        var stage = ReadString(academic?["stage"]);
        var subjectId = ReadString(academic?["subjectId"]);
        var deliveryMode = ReadString(delivery?["mode"]);
        var license = ReadString(provenance?["license"]);
        var reviewStatus = ReadString(provenance?["reviewStatus"]);
        var courseId = ReadString(document["id"]) ?? "";
        var slug = ReadString(document["slug"]) ?? "";
        return ReadString(document["documentType"]) == "course"
            && System.Text.RegularExpressions.Regex.IsMatch(courseId, "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$")
            && System.Text.RegularExpressions.Regex.IsMatch(slug, "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,99}$")
            && title.Length is >= 2 and <= 200
            && description.Length <= 10000
            && System.Text.RegularExpressions.Regex.IsMatch(language, "^[a-z]{2,3}(-[A-Z]{2})?$")
            && (stage is "basic" or "secondary" or "university" or "professional")
            && !string.IsNullOrWhiteSpace(subjectId)
            && (deliveryMode is "self_paced" or "instructor_led" or "blended" or "live_online")
            && (document["visibility"]?.GetValue<string>() is "private" or "unlisted" or "public")
            && document["levelRefs"] is JsonArray
            && (ReadInt(document["contentVersion"]) is > 0)
            && !string.IsNullOrWhiteSpace(license)
            && (reviewStatus is "needs_review" or "in_review" or "approved" or "rejected");
    }

    public static bool IsValidAssessmentDocument(JsonObject assessment)
    {
        var id = ReadString(assessment["id"]) ?? "";
        var title = assessment["title"] as JsonObject;
        var questions = assessment["questions"] as JsonArray;
        var threshold = assessment["passThresholdPercent"] is JsonValue thresholdValue
            && thresholdValue.TryGetValue<double>(out var parsedThreshold) ? parsedThreshold : 60d;
        if (!System.Text.RegularExpressions.Regex.IsMatch(id, "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$")
            || title is null || title.Count == 0
            || title.Any(item => item.Value is not JsonValue value
                || !value.TryGetValue<string>(out var text) || string.IsNullOrWhiteSpace(text))
            || threshold is < 0 or > 100
            || questions is null || questions.Count == 0 || questions.Count > 200)
            return false;
        var seen = new HashSet<string>(StringComparer.Ordinal);
        foreach (var question in questions.OfType<JsonObject>())
        {
            var questionId = ReadString(question["id"]) ?? "";
            var prompt = question["prompt"] as JsonObject;
            var type = ReadString(question["type"]);
            var pointsValid = question["points"] is JsonValue pointsValue
                && pointsValue.TryGetValue<double>(out var points) && points >= 0;
            if (!System.Text.RegularExpressions.Regex.IsMatch(
                    questionId, "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$")
                || !seen.Add(questionId) || !pointsValid
                || prompt is null || prompt.Count == 0
                || prompt.Any(item => item.Value is not JsonValue promptValue
                    || !promptValue.TryGetValue<string>(out var promptText)
                    || string.IsNullOrWhiteSpace(promptText))
                || (type is not ("single_choice" or "multiple_choice" or "short_answer")))
                return false;
            if (type is "single_choice" or "multiple_choice")
            {
                var options = question["options"] as JsonArray;
                var correct = question["correctOptionIds"] as JsonArray;
                var optionObjects = options?.OfType<JsonObject>().ToArray() ?? [];
                var optionIds = optionObjects.Select(option => ReadString(option["id"]))
                    .Where(optionId => !string.IsNullOrWhiteSpace(optionId)).ToHashSet(StringComparer.Ordinal);
                var correctIds = correct?.Select(ReadString).ToArray() ?? [];
                var optionsValid = optionObjects.All(option =>
                    System.Text.RegularExpressions.Regex.IsMatch(
                        ReadString(option["id"]) ?? "", "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$")
                    && option["text"] is JsonObject optionText && optionText.Count > 0
                    && optionText.All(item => item.Value is JsonValue textValue
                        && textValue.TryGetValue<string>(out var optionLabel)
                        && !string.IsNullOrWhiteSpace(optionLabel)));
                if (options is null || options.Count < 2 || options.Count > 10
                    || optionObjects.Length != options.Count || !optionsValid || optionIds.Count != options.Count
                    || correctIds.Length == 0 || correctIds.Any(answer => answer is null || !optionIds.Contains(answer))
                    || correctIds.Distinct(StringComparer.Ordinal).Count() != correctIds.Length
                    || (type == "single_choice" && correctIds.Length != 1)
                    || question["correctTextAnswers"] is not null)
                    return false;
            }
            else
            {
                var textAnswers = question["correctTextAnswers"] as JsonArray;
                if (textAnswers is null || textAnswers.Count == 0 || textAnswers.Count > 50
                    || textAnswers.Any(answer => answer is not JsonValue value
                        || !value.TryGetValue<string>(out var textAnswer)
                        || string.IsNullOrWhiteSpace(textAnswer) || textAnswer.Length > 500)
                    || textAnswers.Select(answer => answer!.GetValue<string>().Trim())
                        .Distinct(StringComparer.OrdinalIgnoreCase).Count() != textAnswers.Count
                    || (question["options"] is JsonArray suppliedOptions && suppliedOptions.Count != 0)
                    || question["correctOptionIds"] is not null
                    || question["correctOptionId"] is not null)
                    return false;
            }
        }
        return questions.Count == questions.OfType<JsonObject>().Count();
    }

    public static bool IsValidLevelDocument(JsonObject document)
    {
        static bool ValidId(string? value) =>
            value is not null && System.Text.RegularExpressions.Regex.IsMatch(
                value, "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$");
        static bool ValidLocalized(JsonNode? node) =>
            node is JsonObject localized && localized.Count > 0
            && localized.All(item => item.Value is JsonValue value
                && value.TryGetValue<string>(out var text)
                && !string.IsNullOrWhiteSpace(text));
        static bool ValidOrder(JsonNode? node) =>
            node is JsonValue value && value.TryGetValue<int>(out var order) && order >= 0;

        if (!ValidId(ReadString(document["id"]))
            || !ValidId(ReadString(document["courseId"]))
            || !ValidLocalized(document["title"])
            || ReadString(document["documentType"]) != "level"
            || document["units"] is not JsonArray units || units.Count > 100
            || document["assessments"] is not JsonArray)
            return false;

        var unitIds = new HashSet<string>(StringComparer.Ordinal);
        foreach (var unit in units.OfType<JsonObject>())
        {
            var unitId = ReadString(unit["id"]);
            if (!ValidId(unitId) || !unitIds.Add(unitId) || !ValidLocalized(unit["title"])
                || !ValidOrder(unit["order"]) || unit["lessons"] is not JsonArray lessons)
                return false;

            var lessonIds = new HashSet<string>(StringComparer.Ordinal);
            foreach (var lesson in lessons.OfType<JsonObject>())
            {
                var lessonId = ReadString(lesson["id"]);
                var content = lesson["content"] as JsonObject;
                var blocks = content?["blocks"] as JsonArray;
                if (!ValidId(lessonId) || !lessonIds.Add(lessonId)
                    || !ValidLocalized(lesson["title"]) || !ValidOrder(lesson["order"])
                    || lesson["contentVersion"] is not JsonValue contentVersionValue
                    || !contentVersionValue.TryGetValue<int>(out var contentVersion)
                    || contentVersion < 1
                    || ReadString(lesson["status"]) is not ("draft" or "review" or "approved" or "published" or "archived")
                    || blocks is null)
                    return false;
                foreach (var block in blocks.OfType<JsonObject>())
                {
                    var type = ReadString(block["type"]);
                    if (type is not ("text" or "heading" or "code" or "quote" or "image" or "callout"))
                        return false;
                    if (type is "text" or "heading" or "quote" or "callout")
                    {
                        if (!ValidLocalized(block["text"])) return false;
                    }
                    if (type == "code" && string.IsNullOrWhiteSpace(ReadString(block["code"])))
                        return false;
                    if (type == "image" && string.IsNullOrWhiteSpace(ReadString(block["assetId"])))
                        return false;
                }
                if (blocks.Count != blocks.OfType<JsonObject>().Count()) return false;
            }
            if (lessons.Count != lessons.OfType<JsonObject>().Count()) return false;
        }
        return units.Count == units.OfType<JsonObject>().Count();
    }

    private static string? ReadString(JsonNode? node) =>
        node is JsonValue value && value.TryGetValue<string>(out var text) ? text : null;

    private static int? ReadInt(JsonNode? node) =>
        node is JsonValue value && value.TryGetValue<int>(out var number) ? number : null;

    private static string ReadLocalized(JsonNode? node)
    {
        if (node is JsonValue value && value.TryGetValue<string>(out var text))
            return text.Trim();
        if (node is not JsonObject localized) return "";
        foreach (var key in new[] { "ar", "en" })
            if (localized[key] is JsonValue candidate
                && candidate.TryGetValue<string>(out var localizedText)
                && !string.IsNullOrWhiteSpace(localizedText))
                return localizedText.Trim();
        return localized.Select(pair => pair.Value is JsonValue candidate
                && candidate.TryGetValue<string>(out var localizedText) ? localizedText : null)
            .FirstOrDefault(value => !string.IsNullOrWhiteSpace(value))?.Trim() ?? "";
    }
}
