using System.Security.Claims;
using System.Text.Json.Nodes;

namespace Academiyat.Api;

public static class CreatorCourseEndpoints
{
    public static void MapCreatorCourseEndpoints(this WebApplication app)
    {
        app.MapPost("/api/v1/creator/courses", async (
            CreateCreatorCourseRequest request, ClaimsPrincipal principal,
            CreatorCourseStore courses, IdentityStore identity, CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            if (!courses.IsAvailable) return Results.Problem(statusCode: 503, title: "database_unavailable");
            if (request.CourseDocument is null) return Results.BadRequest(new { code = "course_document_required" });
            var (course, error) = await courses.CreateAsync(userId.Value, request.CourseDocument, ct);
            if (error is not null)
                return error switch
                {
                    "database_unavailable" => Results.Problem(statusCode: 503, title: error),
                    "active_creator_workspace_required" => Results.Conflict(new { code = error }),
                    _ => Results.BadRequest(new { code = error })
                };
            await identity.RecordAuditEventAsync(userId, null, "creator.course_created",
                "creator_course", course!.Id.ToString(), new JsonObject { ["version"] = course.Version }, ct);
            return Results.Created($"/api/v1/creator/courses/{course.Id}", course);
        }).RequireAuthorization();

        app.MapGet("/api/v1/creator/{slug}/courses", async (
            string slug, CreatorCourseStore courses, CancellationToken ct) =>
        {
            if (!courses.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            return Results.Ok(await courses.ListPublishedCatalogByCreatorAsync(slug, ct));
        });

        app.MapGet("/api/v1/creator/courses/{courseId:guid}/analytics", async (
            Guid courseId, ClaimsPrincipal principal,
            CreatorCourseStore courses, CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            if (!courses.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");

            var analytics = await courses.GetOwnedCourseAnalyticsAsync(userId.Value, courseId, ct);
            return analytics is null
                ? Results.NotFound(new { code = "creator_course_not_found" })
                : Results.Ok(analytics);
        }).RequireAuthorization();

        app.MapGet("/api/v1/creator/courses", async (
            ClaimsPrincipal principal, CreatorCourseStore courses, CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            if (!courses.IsAvailable) return Results.Problem(statusCode: 503, title: "database_unavailable");
            return Results.Ok(await courses.ListOwnedAsync(userId.Value, ct));
        }).RequireAuthorization();

        app.MapPut("/api/v1/creator/courses/{courseId:guid}", async (
            Guid courseId, UpdateCreatorCourseRequest request, ClaimsPrincipal principal,
            CreatorCourseStore courses, IdentityStore identity, CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            if (request.CourseDocument is null) return Results.BadRequest(new { code = "course_document_required" });
            var (course, error) = await courses.UpdateAsync(userId.Value, courseId,
                request.ExpectedVersion, request.CourseDocument, ct);
            if (error is not null)
                return error == "database_unavailable" ? Results.Problem(statusCode: 503, title: error)
                    : Results.Conflict(new { code = error });
            await identity.RecordAuditEventAsync(userId, null, "creator.course_updated",
                "creator_course", course!.Id.ToString(), new JsonObject { ["version"] = course.Version }, ct);
            return Results.Ok(course);
        }).RequireAuthorization();

        app.MapGet("/api/v1/creator/courses/{courseId:guid}/levels", async (
            Guid courseId, ClaimsPrincipal principal, CreatorCourseStore courses, CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            if (!courses.IsAvailable) return Results.Problem(statusCode: 503, title: "database_unavailable");
            return Results.Ok(await courses.ListLevelsAsync(userId.Value, courseId, ct));
        }).RequireAuthorization();

        app.MapPost("/api/v1/creator/courses/{courseId:guid}/levels", async (
            Guid courseId, CreateCreatorLevelRequest request, ClaimsPrincipal principal,
            CreatorCourseStore courses, IdentityStore identity, CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            if (request.LevelDocument is null)
                return Results.BadRequest(new { code = "level_document_required" });
            var error = await courses.CreateLevelAsync(userId.Value, courseId, request.LevelDocument, ct);
            if (error is not null)
                return error == "database_unavailable" ? Results.Problem(statusCode: 503, title: error)
                    : Results.Conflict(new { code = error });
            await identity.RecordAuditEventAsync(userId, null, "creator.course_level_created",
                "creator_course", courseId.ToString(),
                new JsonObject { ["levelId"] = request.LevelDocument["id"]?.DeepClone() }, ct);
            return Results.Created($"/api/v1/creator/courses/{courseId}/levels",
                new { courseId, levelId = request.LevelDocument["id"]?.ToString(), status = "draft" });
        }).RequireAuthorization();

        app.MapPut("/api/v1/creator/courses/{courseId:guid}/levels/{levelId}", async (
            Guid courseId, string levelId, UpdateCreatorLevelRequest request,
            ClaimsPrincipal principal, CreatorCourseStore courses, IdentityStore identity, CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            if (request.LevelDocument is null)
                return Results.BadRequest(new { code = "level_document_required" });
            var error = await courses.UpdateLevelAsync(userId.Value, courseId, levelId,
                request.ExpectedVersion, request.LevelDocument, ct);
            if (error is not null)
                return error == "database_unavailable" ? Results.Problem(statusCode: 503, title: error)
                    : Results.Conflict(new { code = error });
            await identity.RecordAuditEventAsync(userId, null, "creator.course_level_updated",
                "creator_course", courseId.ToString(),
                new JsonObject { ["levelId"] = levelId, ["expectedVersion"] = request.ExpectedVersion }, ct);
            return Results.Ok(new { courseId, levelId, version = request.ExpectedVersion + 1 });
        }).RequireAuthorization();

        app.MapGet("/api/v1/creator/courses/{courseId:guid}/assessments", async (
            Guid courseId, ClaimsPrincipal principal, CreatorCourseStore courses, CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            if (!courses.IsAvailable) return Results.Problem(statusCode: 503, title: "database_unavailable");
            return Results.Ok(await courses.ListAssessmentsAsync(userId.Value, courseId, ct));
        }).RequireAuthorization();

        app.MapPost("/api/v1/creator/courses/{courseId:guid}/assessments", async (
            Guid courseId, CreateCreatorAssessmentRequest request, ClaimsPrincipal principal,
            CreatorCourseStore courses, IdentityStore identity, CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            if (request.Assessment is null)
                return Results.BadRequest(new { code = "assessment_document_required" });
            var error = await courses.CreateAssessmentAsync(userId.Value, courseId, request.Assessment, ct);
            if (error is not null)
                return error == "database_unavailable" ? Results.Problem(statusCode: 503, title: error)
                    : Results.Conflict(new { code = error });
            await identity.RecordAuditEventAsync(userId, null, "creator.course_assessment_created",
                "creator_course", courseId.ToString(),
                new JsonObject { ["assessmentId"] = request.Assessment["id"]?.DeepClone() }, ct);
            return Results.Created($"/api/v1/creator/courses/{courseId}/assessments",
                new { courseId, assessmentId = request.Assessment["id"]?.ToString(), status = "draft" });
        }).RequireAuthorization();

        app.MapPost("/api/v1/creator/courses/{courseId:guid}/submit", async (
            Guid courseId, ClaimsPrincipal principal, CreatorCourseStore courses,
            IdentityStore identity, CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            var error = await courses.SubmitAsync(userId.Value, courseId, ct);
            if (error is not null)
            {
                return error switch
                {
                    "database_unavailable" => Results.Problem(statusCode: 503, title: error),
                    "course_requires_at_least_one_lesson" =>
                        Results.UnprocessableEntity(new { code = error }),
                    "draft_course_not_found" => Results.NotFound(new { code = error }),
                    _ => Results.Conflict(new { code = error })
                };
            }
            await identity.RecordAuditEventAsync(userId, null, "creator.course_submitted",
                "creator_course", courseId.ToString(), new JsonObject(), ct);
            return Results.Ok(new { status = "submitted" });
        }).RequireAuthorization();

        app.MapGet("/api/v1/admin/creator-courses/submissions", async (
            CreatorCourseStore courses, CancellationToken ct) =>
        {
            if (!courses.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            return Results.Ok(await courses.ListSubmittedAsync(ct));
        }).RequireAuthorization("SuperAdmin");

        app.MapGet("/api/v1/admin/creator-courses/{courseId:guid}/levels", async (
            Guid courseId, CreatorCourseStore courses, CancellationToken ct) =>
        {
            if (!courses.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            var levels = await courses.ListSubmittedLevelsAsync(courseId, ct);
            return levels is null ? Results.NotFound(new { code = "submitted_course_not_found" })
                : Results.Ok(levels);
        }).RequireAuthorization("SuperAdmin");

        app.MapPost("/api/v1/admin/creator-courses/{courseId:guid}/review", async (
            Guid courseId, ReviewCreatorCourseRequest request, ClaimsPrincipal principal,
            CreatorCourseStore courses, IdentityStore identity, CancellationToken ct) =>
        {
            var reviewerId = ActorId(principal);
            if (reviewerId is null) return Results.Unauthorized();
            var status = request.Status ?? "";
            var error = await courses.ReviewAsync(reviewerId.Value, courseId, status, ct);
            if (error is not null)
                return error switch
                {
                    "database_unavailable" => Results.Problem(statusCode: 503, title: error),
                    "submitted_course_not_found" => Results.NotFound(new { code = error }),
                    _ => Results.BadRequest(new { code = error })
                };
            await identity.RecordAuditEventAsync(reviewerId, null, "creator.course_reviewed",
                "creator_course", courseId.ToString(), new JsonObject { ["status"] = status }, ct);
            return Results.Ok(new { courseId, status });
        }).RequireAuthorization("SuperAdmin");

        app.MapPut("/api/v1/creator/courses/{courseId:guid}/prices", async (
            Guid courseId, SetCreatorCoursePriceRequest request,
            ClaimsPrincipal principal, CreatorCourseStore courses,
            IdentityStore identity, CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            if (!courses.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            var error = await courses.SetCoursePriceAsync(
                userId.Value, courseId, request.CountryCode ?? "",
                request.CurrencyCode ?? "", request.AmountMinor, ct);
            if (error is not null)
                return error switch
                {
                    "database_unavailable" => Results.Problem(statusCode: 503, title: error),
                    "owned_course_not_found" => Results.NotFound(new { code = error }),
                    _ => Results.BadRequest(new { code = error })
                };
            await identity.RecordAuditEventAsync(userId, null, "creator.course_price_updated",
                "creator_course", courseId.ToString(),
                new JsonObject {
                    ["countryCode"] = request.CountryCode?.Trim().ToUpperInvariant(),
                    ["currencyCode"] = request.CurrencyCode?.Trim().ToUpperInvariant(),
                    ["amountMinor"] = request.AmountMinor
                }, ct);
            return Results.Ok(new {
                courseId,
                countryCode = request.CountryCode?.Trim().ToUpperInvariant(),
                currencyCode = request.CurrencyCode?.Trim().ToUpperInvariant(),
                amountMinor = request.AmountMinor
            });
        }).RequireAuthorization();

        app.MapGet("/api/v1/creator/courses/{courseId:guid}/price", async (
            Guid courseId, string countryCode, string currencyCode,
            CreatorCourseStore courses, CancellationToken ct) =>
        {
            if (!courses.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            var price = await courses.GetPublishedCoursePriceAsync(
                courseId, countryCode, currencyCode, ct);
            return price is null
                ? Results.NotFound(new { code = "published_course_price_not_found_for_market" })
                : Results.Ok(new {
                    courseId,
                    countryCode = countryCode.Trim().ToUpperInvariant(),
                    currencyCode = currencyCode.Trim().ToUpperInvariant(),
                    amountMinor = price.Value.AmountMinor
                });
        });

        // Public marketplace catalogue uses a distinct route from the authenticated
        // creator workspace route above (GET /api/v1/creator/courses).
        app.MapGet("/api/v1/creator/catalog/courses", async (
            CreatorCourseStore courses, CancellationToken ct) =>
        {
            if (!courses.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            return Results.Ok(await courses.ListPublishedCatalogAsync(ct));
        });

        app.MapGet("/api/v1/creator/{slug}/courses/{courseId:guid}/levels/{levelId}", async (
            string slug, Guid courseId, string levelId,
            ClaimsPrincipal principal, CreatorCourseStore courses, CancellationToken ct) =>
        {
            if (!courses.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            var level = await courses.GetPublishedLevelAsync(
                slug, courseId, levelId, ActorId(principal), ct);
            return level is null ? Results.NotFound()
                : Results.Ok(CreatorCourseStore.ToStudentLevelDocument(level));
        });

        app.MapGet("/api/v1/learning/creator-enrollments", async (
            ClaimsPrincipal principal, CreatorCourseStore courses, CancellationToken ct) =>
        {
            var learnerId = ActorId(principal);
            if (learnerId is null) return Results.Unauthorized();
            if (!courses.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            return Results.Ok(await courses.ListLearnerEnrollmentsAsync(learnerId.Value, ct));
        }).RequireAuthorization();

        app.MapGet("/api/v1/learning/creator/{slug}/courses/{courseId:guid}/assessments/{assessmentId}/attempts", async (
            string slug, Guid courseId, string assessmentId, Guid enrollmentId,
            ClaimsPrincipal principal, CreatorCourseStore courses, CancellationToken ct) =>
        {
            var learnerId = ActorId(principal);
            if (learnerId is null) return Results.Unauthorized();
            if (!courses.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            var course = await courses.GetPublishedAsync(slug, courseId, ct);
            if (course is null)
                return Results.NotFound(new { code = "published_course_not_found" });
            var assessmentIsPublished = course.CourseDocument["assessments"] is JsonArray assessments
                && assessments.OfType<JsonObject>().Any(item =>
                    item["id"]?.ToString() == assessmentId
                    && item["status"]?.ToString() == "published");
            if (!assessmentIsPublished)
                return Results.NotFound(new { code = "assessment_not_found" });
            var attempts = await courses.ListLearnerAssessmentAttemptsAsync(
                learnerId.Value, enrollmentId, courseId, assessmentId, ct);
            return attempts is null
                ? Results.NotFound(new { code = "active_enrollment_not_found" })
                : Results.Ok(attempts);
        }).RequireAuthorization();

        app.MapPost("/api/v1/learning/creator/{slug}/courses/{courseId:guid}/assessments/{assessmentId}/attempts", async (
            string slug, Guid courseId, string assessmentId, Guid enrollmentId,
            SubmitCreatorCourseAssessmentRequest request, ClaimsPrincipal principal,
            CreatorCourseStore courses, AssessmentGradingService grader,
            IdentityStore identity, CancellationToken ct) =>
        {
            var learnerId = ActorId(principal);
            if (learnerId is null) return Results.Unauthorized();
            if (!courses.IsAvailable || !identity.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            if (request.Answers is null)
                return Results.BadRequest(new { code = "invalid_answers" });
            if (!await courses.HasActiveEnrollmentAsync(learnerId.Value, courseId, ct))
                return Results.Forbid();
            var course = await courses.GetPublishedAsync(slug, courseId, ct);
            if (course is null)
                return Results.NotFound(new { code = "published_course_not_found" });
            var (grade, error) = grader.GradeCreatorCourseAssessment(
                course.CourseDocument, assessmentId, request.Answers);
            if (error is not null)
                return error switch
                {
                    "assessment_not_found" or "assessment_not_published" =>
                        Results.NotFound(new { code = error }),
                    _ => Results.BadRequest(new { code = error })
                };
            var attemptId = await courses.RecordLearnerAssessmentAttemptAsync(
                learnerId.Value, enrollmentId, courseId, assessmentId, grade!, ct);
            if (attemptId is null)
                return Results.Forbid();
            await identity.RecordAuditEventAsync(learnerId, null,
                "creator_course.assessment_submitted", "creator_course_assessment_attempt",
                attemptId.Value.ToString(),
                new JsonObject {
                    ["courseId"] = courseId.ToString(),
                    ["assessmentId"] = assessmentId,
                    ["passed"] = grade!.Passed
                }, ct);
            return Results.Ok(new
            {
                attemptId,
                assessmentId,
                assessmentVersion = grade!.AssessmentVersion,
                score = grade.Score,
                maxScore = grade.MaxScore,
                passed = grade.Passed,
                passThresholdPercent = grade.PassThresholdPercent
            });
        }).RequireAuthorization()
          .RequireRateLimiting("assessment-submission")
          .WithRequestSizeLimit(64 * 1024);

        app.MapGet("/api/v1/learning/creator-enrollments/{enrollmentId:guid}/progress", async (
            Guid enrollmentId, ClaimsPrincipal principal, CreatorCourseStore courses,
            CancellationToken ct) =>
        {
            var learnerId = ActorId(principal);
            if (learnerId is null) return Results.Unauthorized();
            if (!courses.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            var progress = await courses.ListLearnerLessonProgressAsync(
                learnerId.Value, enrollmentId, ct);
            return progress is null
                ? Results.NotFound(new { code = "active_enrollment_not_found" })
                : Results.Ok(progress);
        }).RequireAuthorization();

        app.MapPost("/api/v1/learning/creator-enrollments/{enrollmentId:guid}/lessons/{lessonId}/complete", async (
            Guid enrollmentId, string lessonId, ClaimsPrincipal principal,
            CreatorCourseStore courses, IdentityStore identity, CancellationToken ct) =>
        {
            var learnerId = ActorId(principal);
            if (learnerId is null) return Results.Unauthorized();
            if (!courses.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            var progress = await courses.MarkLearnerLessonCompletedAsync(
                learnerId.Value, enrollmentId, lessonId, ct);
            if (progress is null)
                return Results.NotFound(new { code = "published_lesson_or_active_enrollment_not_found" });
            await identity.RecordAuditEventAsync(learnerId, null,
                "creator_course.lesson_completed", "creator_course_enrollment",
                enrollmentId.ToString(), new JsonObject { ["lessonId"] = lessonId }, ct);
            return Results.Ok(progress);
        }).RequireAuthorization();

        app.MapGet("/api/v1/creator/{slug}/courses/{courseId:guid}", async (
            string slug, Guid courseId, CreatorCourseStore courses, CancellationToken ct) =>
        {
            if (!courses.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            var course = await courses.GetPublishedAsync(slug, courseId, ct);
            if (course is null) return Results.NotFound();
            // Public responses expose metadata only, never private assessment or media fields.
            return Results.Ok(new
            {
                course.Id,
                creatorProfileId = course.CreatorWorkspaceId,
                course.Title,
                course.Description,
                course.LanguageCode,
                course.Status,
                course.Version,
                levelRefs = course.CourseDocument["levelRefs"]?.DeepClone(),
                assessments = course.CourseDocument["assessments"] is JsonArray assessments
                    ? assessments.OfType<JsonObject>()
                        .Where(item => item["status"]?.GetValue<string>() == "published")
                        .Select(CreatorCourseStore.ToStudentAssessment).ToArray()
                    : Array.Empty<JsonObject>(),
                course.CreatedAt,
                course.UpdatedAt
            });
        });
    }

    private static Guid? ActorId(ClaimsPrincipal principal)
    {
        var value = principal.FindFirstValue(ClaimTypes.NameIdentifier);
        return Guid.TryParse(value, out var id) ? id : null;
    }
}

public sealed record CreateCreatorCourseRequest(JsonObject? CourseDocument);
public sealed record UpdateCreatorCourseRequest(int ExpectedVersion, JsonObject? CourseDocument);
public sealed record ReviewCreatorCourseRequest(string? Status);
public sealed record SetCreatorCoursePriceRequest(string? CountryCode, string? CurrencyCode, long AmountMinor);

public sealed record CreateCreatorLevelRequest(JsonObject? LevelDocument);
public sealed record UpdateCreatorLevelRequest(int ExpectedVersion, JsonObject? LevelDocument);

public sealed record CreateCreatorAssessmentRequest(JsonObject? Assessment);
public sealed record SubmitCreatorCourseAssessmentRequest(Dictionary<string, string[]> Answers);
