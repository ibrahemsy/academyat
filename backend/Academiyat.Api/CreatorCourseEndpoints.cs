using System.Security.Claims;
using System.Text.Json.Nodes;

namespace Academiyat.Api;

public static class CreatorCourseEndpoints
{
    public static void MapCreatorCourseEndpoints(this WebApplication app)
    {
        // Public marketplace catalogue: only active creators and reviewed, public courses
        // are returned by the store query. No authentication is required for discovery.
        app.MapGet("/api/v1/creator/catalog/courses", async (
            CreatorCourseStore courses,
            CancellationToken ct) =>
        {
            var (catalog, error) = await courses.ListPublishedCatalogWithStatusAsync(ct);
            if (error == "database_unavailable")
                return Results.Problem(statusCode: 503, title: error);
            if (error is not null)
                return Results.BadRequest(new { code = error });
            return Results.Ok(catalog);
        });

        app.MapPost("/api/v1/creator/courses", async (
            CreateCreatorCourseRequest request, ClaimsPrincipal principal,
            CreatorCourseStore courses, CancellationToken ct) =>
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
                    "invalid_user_id" or "invalid_course_document" => Results.BadRequest(new { code = error }),
                    "active_creator_workspace_required" => Results.Conflict(new { code = error }),
                    _ => Results.BadRequest(new { code = error })
                };
            return Results.Created($"/api/v1/creator/courses/{course.Id}", course);
        }).RequireAuthorization().RequirePlatformEntitlement("course.create");

        app.MapGet("/api/v1/creator/{slug}/courses", async (
            string slug, CreatorCourseStore courses, CancellationToken ct) =>
        {
            var (catalog, error) = await courses.ListPublishedCatalogByCreatorWithStatusAsync(slug, ct);
            if (error == "database_unavailable")
                return Results.Problem(statusCode: 503, title: error);
            if (error is not null)
                return Results.BadRequest(new { code = error });
            return Results.Ok(catalog);
        });

        app.MapGet("/api/v1/creator/courses", async (
            ClaimsPrincipal principal, CreatorCourseStore courses, CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            var (ownedCourses, error) = await courses.ListOwnedWithStatusAsync(userId.Value, ct);
            if (error == "database_unavailable")
                return Results.Problem(statusCode: 503, title: error);
            if (error is not null)
                return Results.BadRequest(new { code = error });
            return Results.Ok(ownedCourses);
        }).RequireAuthorization();

        app.MapPut("/api/v1/creator/courses/{courseId:guid}", async (
            Guid courseId, UpdateCreatorCourseRequest request, ClaimsPrincipal principal,
            CreatorCourseStore courses, CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            if (request.CourseDocument is null) return Results.BadRequest(new { code = "course_document_required" });
            var (course, error) = await courses.UpdateAsync(userId.Value, courseId,
                request.ExpectedVersion, request.CourseDocument, ct);
            if (error is not null)
                return error switch
                {
                    "database_unavailable" => Results.Problem(statusCode: 503, title: error),
                    "invalid_identifier" or "invalid_course_document" => Results.BadRequest(new { code = error }),
                    _ => Results.Conflict(new { code = error })
                };
            return Results.Ok(course);
        }).RequireAuthorization();

        app.MapGet("/api/v1/creator/courses/{courseId:guid}/levels", async (
            Guid courseId, ClaimsPrincipal principal, CreatorCourseStore courses, CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            var (levels, error) = await courses.ListLevelsWithStatusAsync(userId.Value, courseId, ct);
            if (error == "database_unavailable")
                return Results.Problem(statusCode: 503, title: error);
            if (error is not null)
                return Results.BadRequest(new { code = error });
            return Results.Ok(levels);
        }).RequireAuthorization();

        app.MapPost("/api/v1/creator/courses/{courseId:guid}/levels", async (
            Guid courseId, CreateCreatorLevelRequest request, ClaimsPrincipal principal,
            CreatorCourseStore courses, CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            if (request.LevelDocument is null)
                return Results.BadRequest(new { code = "level_document_required" });
            var error = await courses.CreateLevelAsync(userId.Value, courseId, request.LevelDocument, ct);
            if (error is not null)
                return error switch
                {
                    "database_unavailable" => Results.Problem(statusCode: 503, title: error),
                    "invalid_identifier" or "invalid_assessment_document" or "invalid_level_document" =>
                        Results.BadRequest(new { code = error }),
                    _ => Results.Conflict(new { code = error })
                };
            return Results.Created($"/api/v1/creator/courses/{courseId}/levels",
                new { courseId, levelId = request.LevelDocument["id"]?.ToString(), status = "draft" });
        }).RequireAuthorization();

        app.MapPut("/api/v1/creator/courses/{courseId:guid}/levels/{levelId}", async (
            Guid courseId, string levelId, UpdateCreatorLevelRequest request,
            ClaimsPrincipal principal, CreatorCourseStore courses, CancellationToken ct) =>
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
            return Results.Ok(new { courseId, levelId, version = request.ExpectedVersion + 1 });
        }).RequireAuthorization();

        app.MapGet("/api/v1/creator/courses/{courseId:guid}/assessments", async (
            Guid courseId, ClaimsPrincipal principal, CreatorCourseStore courses, CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            var (assessments, error) = await courses.ListAssessmentsWithStatusAsync(userId.Value, courseId, ct);
            if (error == "database_unavailable")
                return Results.Problem(statusCode: 503, title: error);
            if (error is not null)
                return Results.BadRequest(new { code = error });
            return Results.Ok(assessments);
        }).RequireAuthorization();

        app.MapPost("/api/v1/creator/courses/{courseId:guid}/assessments", async (
            Guid courseId, CreateCreatorAssessmentRequest request, ClaimsPrincipal principal,
            CreatorCourseStore courses, CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            if (request.Assessment is null)
                return Results.BadRequest(new { code = "assessment_document_required" });
            var error = await courses.CreateAssessmentAsync(userId.Value, courseId, request.Assessment, ct);
            if (error is not null)
                return error switch
                {
                    "database_unavailable" => Results.Problem(statusCode: 503, title: error),
                    "invalid_identifier" or "invalid_assessment_document" or "invalid_level_document" =>
                        Results.BadRequest(new { code = error }),
                    _ => Results.Conflict(new { code = error })
                };
            return Results.Created($"/api/v1/creator/courses/{courseId}/assessments",
                new { courseId, assessmentId = request.Assessment["id"]?.ToString(), status = "draft" });
        }).RequireAuthorization();

        app.MapPost("/api/v1/creator/courses/{courseId:guid}/submit", async (
            Guid courseId, ClaimsPrincipal principal, CreatorCourseStore courses,
            CancellationToken ct) =>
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
                    "invalid_identifier" => Results.BadRequest(new { code = error }),
                    _ => Results.Conflict(new { code = error })
                };
            }
            return Results.Ok(new { status = "submitted" });
        }).RequireAuthorization();

        app.MapGet("/api/v1/admin/creator-courses/submissions", async (
            CreatorCourseStore courses, CancellationToken ct) =>
        {
            var (submittedCourses, error) = await courses.ListSubmittedWithStatusAsync(ct);
            if (error == "database_unavailable")
                return Results.Problem(statusCode: 503, title: error);
            return Results.Ok(submittedCourses);
        }).RequireAuthorization("SuperAdmin");

        app.MapGet("/api/v1/admin/creator-courses/{courseId:guid}/levels", async (
            Guid courseId, CreatorCourseStore courses, CancellationToken ct) =>
        {
            var (levels, error) = await courses.ListSubmittedLevelsWithStatusAsync(courseId, ct);
            if (error == "database_unavailable")
                return Results.Problem(statusCode: 503, title: error);
            if (error is not null)
                return Results.BadRequest(new { code = error });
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
            return Results.Ok(new { courseId, status });
        }).RequireAuthorization("SuperAdmin");

        app.MapPut("/api/v1/creator/courses/{courseId:guid}/prices", async (
            Guid courseId, SetCreatorCoursePriceRequest request,
            ClaimsPrincipal principal, CreatorCourseStore courses,
            CancellationToken ct) =>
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
            var (price, error) = await courses.GetPublishedCoursePriceWithStatusAsync(
                courseId, countryCode, currencyCode, ct);
            if (error == "database_unavailable")
                return Results.Problem(statusCode: 503, title: error);
            if (error is not null)
                return Results.BadRequest(new { code = error });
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
            var (catalog, error) = await courses.ListPublishedCatalogWithStatusAsync(ct);
            if (error == "database_unavailable")
                return Results.Problem(statusCode: 503, title: error);
            return Results.Ok(catalog);
        });

        app.MapGet("/api/v1/creator/{slug}/courses/{courseId:guid}/levels/{levelId}", async (
            string slug, Guid courseId, string levelId,
            ClaimsPrincipal principal, CreatorCourseStore courses, CancellationToken ct) =>
        {
            var (level, error) = await courses.GetPublishedLevelWithStatusAsync(
                slug, courseId, levelId, ActorId(principal), ct);
            if (error == "database_unavailable")
                return Results.Problem(statusCode: 503, title: error);
            if (error is not null)
                return Results.BadRequest(new { code = error });
            return level is null ? Results.NotFound()
                : Results.Ok(CreatorCourseStore.ToStudentLevelDocument(level));
        });

        app.MapGet("/api/v1/learning/creator-enrollments", async (
            ClaimsPrincipal principal, CreatorCourseStore courses, CancellationToken ct) =>
        {
            var learnerId = ActorId(principal);
            if (learnerId is null) return Results.Unauthorized();
            var (enrollments, error) = await courses.ListLearnerEnrollmentsWithStatusAsync(
                learnerId.Value, ct);
            if (error == "database_unavailable")
                return Results.Problem(statusCode: 503, title: error);
            if (error is not null)
                return Results.BadRequest(new { code = error });
            return Results.Ok(enrollments);
        }).RequireAuthorization();

        app.MapGet("/api/v1/learning/creator/{slug}/courses/{courseId:guid}/assessments/{assessmentId}/attempts", async (
            string slug, Guid courseId, string assessmentId, Guid enrollmentId,
            ClaimsPrincipal principal, CreatorCourseStore courses, CancellationToken ct) =>
        {
            var learnerId = ActorId(principal);
            if (learnerId is null) return Results.Unauthorized();
            var (course, courseError) = await courses.GetPublishedWithStatusAsync(slug, courseId, ct);
            if (courseError == "database_unavailable")
                return Results.Problem(statusCode: 503, title: courseError);
            if (courseError is not null)
                return Results.BadRequest(new { code = courseError });
            if (course is null)
                return Results.NotFound(new { code = "published_course_not_found" });
            var assessmentIsPublished = course.CourseDocument["assessments"] is JsonArray assessments
                && assessments.OfType<JsonObject>().Any(item =>
                    item["id"]?.ToString() == assessmentId
                    && item["status"]?.ToString() == "published");
            if (!assessmentIsPublished)
                return Results.NotFound(new { code = "assessment_not_found" });
            var (attempts, error) = await courses.ListLearnerAssessmentAttemptsWithStatusAsync(
                learnerId.Value, enrollmentId, courseId, assessmentId, ct);
            if (error == "database_unavailable")
                return Results.Problem(statusCode: 503, title: error);
            if (error is not null)
                return Results.BadRequest(new { code = error });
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
            var (hasActiveEnrollment, enrollmentError) =
                await courses.HasActiveEnrollmentWithStatusAsync(
                    learnerId.Value, enrollmentId, courseId, ct);
            if (enrollmentError == "database_unavailable")
                return Results.Problem(statusCode: 503, title: enrollmentError);
            if (enrollmentError is not null)
                return Results.BadRequest(new { code = enrollmentError });
            if (!hasActiveEnrollment)
                return Results.Forbid();
            var (course, courseError) = await courses.GetPublishedWithStatusAsync(slug, courseId, ct);
            if (courseError == "database_unavailable")
                return Results.Problem(statusCode: 503, title: courseError);
            if (courseError is not null)
                return Results.BadRequest(new { code = courseError });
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
            var (attemptId, attemptError) = await courses.RecordLearnerAssessmentAttemptWithStatusAsync(
                learnerId.Value, enrollmentId, courseId, assessmentId, grade!, ct);
            if (attemptError == "database_unavailable")
                return Results.Problem(statusCode: 503, title: attemptError);
            if (attemptError is not null)
                return Results.BadRequest(new { code = attemptError });
            if (attemptId is null)
                return Results.Forbid();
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
        }).RequireAuthorization().WithRequestSizeLimit(64 * 1024);

        app.MapGet("/api/v1/learning/creator-enrollments/{enrollmentId:guid}/progress", async (
            Guid enrollmentId, ClaimsPrincipal principal, CreatorCourseStore courses,
            CancellationToken ct) =>
        {
            var learnerId = ActorId(principal);
            if (learnerId is null) return Results.Unauthorized();
            if (!courses.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            var (progress, error) = await courses.ListLearnerLessonProgressWithStatusAsync(
                learnerId.Value, enrollmentId, ct);
            if (error == "database_unavailable")
                return Results.Problem(statusCode: 503, title: error);
            if (error is not null)
                return Results.BadRequest(new { code = error });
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
            var (progress, error) = await courses.MarkLearnerLessonCompletedWithStatusAsync(
                learnerId.Value, enrollmentId, lessonId, ct);
            if (error == "database_unavailable")
                return Results.Problem(statusCode: 503, title: error);
            if (error is not null)
                return Results.BadRequest(new { code = error });
            if (progress is null)
                return Results.NotFound(new { code = "published_lesson_or_active_enrollment_not_found" });
            return Results.Ok(progress);
        }).RequireAuthorization();

        app.MapGet("/api/v1/creator/{slug}/courses/{courseId:guid}", async (
            string slug, Guid courseId, CreatorCourseStore courses, CancellationToken ct) =>
        {
            if (!courses.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            var (course, courseError) = await courses.GetPublishedWithStatusAsync(slug, courseId, ct);
            if (courseError == "database_unavailable")
                return Results.Problem(statusCode: 503, title: courseError);
            if (courseError is not null)
                return Results.BadRequest(new { code = courseError });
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
