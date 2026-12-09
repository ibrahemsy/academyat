using Academiyat.Api;
using System.Security.Claims;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Threading.RateLimiting;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.AspNetCore.Http.Features;
using Microsoft.IdentityModel.Tokens;

var builder = WebApplication.CreateBuilder(args);
const long maxMediaUploadBytes = 2L * 1024 * 1024 * 1024 + 10L * 1024 * 1024;
builder.WebHost.ConfigureKestrel(options =>
    options.Limits.MaxRequestBodySize = maxMediaUploadBytes);
builder.Services.Configure<FormOptions>(options =>
    options.MultipartBodyLengthLimit = maxMediaUploadBytes);
var signingKey = builder.Configuration["Auth:SigningKey"];
if (string.IsNullOrWhiteSpace(signingKey))
{
    if (!builder.Environment.IsDevelopment())
        throw new InvalidOperationException("Configure Auth:SigningKey with a secret of at least 32 characters.");
    signingKey = Convert.ToBase64String(System.Security.Cryptography.RandomNumberGenerator.GetBytes(48));
    builder.Configuration["Auth:SigningKey"] = signingKey;
}
if (Encoding.UTF8.GetByteCount(signingKey) < 32)
    throw new InvalidOperationException("Auth:SigningKey must contain at least 32 bytes.");
builder.Services.AddProblemDetails();
builder.Services.AddHealthChecks();
builder.Services.AddHttpClient<LearningIntelligenceClient>(client =>
    client.Timeout = TimeSpan.FromSeconds(5));
builder.Services.AddSingleton<IdentityStore>();
builder.Services.AddSingleton<EducatorStore>();
builder.Services.AddSingleton<CreatorWorkspaceStore>();
builder.Services.AddSingleton<MarketplacePricingStore>();
builder.Services.AddSingleton<MarketplaceCommissionRulesStore>();
builder.Services.AddSingleton<MarketplaceRefundStore>();
builder.Services.AddSingleton<MarketplaceCheckoutStore>();
builder.Services.AddSingleton<MarketplaceCreatorEarningsStore>();
builder.Services.AddSingleton<ContentAuthoringStore>();
builder.Services.AddSingleton<AssessmentGradingService>();
builder.Services.AddSingleton<PrivateMediaStore>();
builder.Services.AddSingleton<AuthTokenService>();
builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.TokenValidationParameters = new TokenValidationParameters
        {
            ValidateIssuer = true,
            ValidIssuer = builder.Configuration["Auth:Issuer"] ?? "academiyat",
            ValidateAudience = true,
            ValidAudience = builder.Configuration["Auth:Audience"] ?? "academiyat-clients",
            ValidateIssuerSigningKey = true,
            IssuerSigningKey = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(signingKey)),
            ValidateLifetime = true,
            ClockSkew = TimeSpan.FromSeconds(30)
        };
        options.Events = new JwtBearerEvents
        {
            OnTokenValidated = async context =>
            {
                var userIdValue = context.Principal?.FindFirstValue(ClaimTypes.NameIdentifier);
                if (!Guid.TryParse(userIdValue, out var userId))
                {
                    context.Fail("The access token does not identify a valid user.");
                    return;
                }

                var identity = context.HttpContext.RequestServices.GetRequiredService<IdentityStore>();
                if (!await identity.IsUserActiveAsync(userId, context.HttpContext.RequestAborted))
                    context.Fail("The account is inactive or no longer available.");
            }
        };
    });
builder.Services.AddAuthorization(options =>
{
    options.AddPolicy("SuperAdmin", policy => policy.RequireRole("super_admin"));
});
builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    options.AddPolicy("auth", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 10,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0,
                AutoReplenishment = true
            }));
    options.AddPolicy("media-upload", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 5,
                Window = TimeSpan.FromHours(1),
                QueueLimit = 0,
                AutoReplenishment = true
            }));
    options.AddPolicy("learning-recommendations", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            context.User.FindFirstValue(ClaimTypes.NameIdentifier)
                ?? context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 20,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0,
                AutoReplenishment = true
            }));
});
builder.Services.AddSingleton<CourseContentStore>();
builder.Services.AddCors(options =>
{
    options.AddPolicy("ClientApps", policy =>
    {
        var configuredOrigins = builder.Configuration.GetSection("Cors:AllowedOrigins").Get<string[]>() ?? [];
        policy.SetIsOriginAllowed(origin =>
        {
            if (configuredOrigins.Contains(origin, StringComparer.OrdinalIgnoreCase)) return true;
            if (!builder.Environment.IsDevelopment()) return false;
            return Uri.TryCreate(origin, UriKind.Absolute, out var uri)
                && (uri.Host.Equals("localhost", StringComparison.OrdinalIgnoreCase)
                    || uri.Host.Equals("127.0.0.1", StringComparison.OrdinalIgnoreCase));
        }).AllowAnyHeader().AllowAnyMethod()
          .WithExposedHeaders("Accept-Ranges", "Content-Range", "Content-Length");
    });
});

var app = builder.Build();
var isDevelopment = app.Environment.IsDevelopment();
app.UseExceptionHandler();
app.Use(async (context, next) =>
{
    if (context.Request.Path.StartsWithSegments("/api/v1/auth", StringComparison.OrdinalIgnoreCase))
    {
        context.Response.Headers["Cache-Control"] = "no-store, no-cache, must-revalidate";
        context.Response.Headers["Pragma"] = "no-cache";
        context.Response.Headers["Expires"] = "0";
    }

    await next();
});
app.UseHttpsRedirection();
app.UseCors("ClientApps");
app.UseAuthentication();
app.UseRateLimiter();
app.UseAuthorization();

var identityStore = app.Services.GetRequiredService<IdentityStore>();
await identityStore.InitializeAsync(app.Configuration);

app.MapGet("/certificate.html", () => Results.Content(
    CertificateVerificationPage.Html, "text/html; charset=utf-8"));

app.MapHealthChecks("/health/live");

app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/media", async (
    string academyId, string courseId, HttpRequest request,
    ClaimsPrincipal principal, IdentityStore identity, ContentAuthoringStore authoring,
    PrivateMediaStore media, CancellationToken ct) =>
{
    if (!await CanEditContentWithoutPublishingAsync(
            principal, identity, authoring, academyId, courseId, new JsonObject(), ct))
        return Results.Forbid();
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();

    var form = await request.ReadFormAsync(ct);
    var file = form.Files.GetFile("file");
    if (file is null || file.Length <= 0)
        return Results.BadRequest(new { code = "media_file_required" });

    var kind = form["kind"].ToString().Trim().ToLowerInvariant();
    var extension = Path.GetExtension(file.FileName).ToLowerInvariant();
    var validVideo = kind == "video"
        && ((extension == ".mp4" && file.ContentType == "video/mp4")
            || (extension == ".webm" && file.ContentType == "video/webm"));
    var validPdf = kind == "pdf" && extension == ".pdf"
        && file.ContentType == "application/pdf";
    if (!validVideo && !validPdf)
        return Results.BadRequest(new { code = "unsupported_media_type" });
    var maximumBytes = validVideo ? 2L * 1024 * 1024 * 1024 : 50L * 1024 * 1024;
    if (file.Length > maximumBytes)
        return Results.BadRequest(new { code = "media_file_too_large", maximumBytes });
    if (!int.TryParse(form["expectedVersion"], out var expectedVersion) || expectedVersion < 1)
        return Results.BadRequest(new { code = "expected_version_required" });

    var assetId = Guid.NewGuid();
    StoredMediaFile stored;
    try
    {
        stored = await media.SaveAsync(file, academyId, assetId, extension, ct);
    }
    catch (IOException)
    {
        return Results.Problem(title: "Private media storage is unavailable", statusCode: 503);
    }

    if (!await media.HasValidSignatureAsync(stored.StorageKey, extension, ct))
    {
        await media.DeleteAsync(stored.StorageKey);
        return Results.BadRequest(new { code = "media_file_signature_mismatch" });
    }

    Guid? inserted;
    try
    {
        inserted = await identity.CreateMediaAssetAsync(
            assetId, academyId, courseId, null, null, null, kind, file.FileName,
            validVideo ? "video/" + (extension == ".mp4" ? "mp4" : "webm") : "application/pdf",
            stored.StorageKey, stored.SizeBytes, stored.Sha256, userId.Value, ct);
    }
    catch
    {
        await media.DeleteAsync(stored.StorageKey);
        throw;
    }
    if (inserted is null)
    {
        await media.DeleteAsync(stored.StorageKey);
        return Results.Forbid();
    }

    var attached = await authoring.AttachCourseMediaAssetAsync(
        academyId, courseId, assetId, kind, expectedVersion, ct);
    if (!attached.Success)
    {
        await identity.DeleteMediaAssetAsync(assetId, ct);
        await media.DeleteAsync(stored.StorageKey);
        return ToWriteResult(attached);
    }

    await identity.RecordAuditEventAsync(userId, academyId, "media.uploaded", "media_asset",
        assetId.ToString(), new JsonObject { ["kind"] = kind, ["courseId"] = courseId, ["placement"] = "course" }, ct);
    return Results.Created($"/api/v1/media/{assetId}", new
    {
        assetId,
        kind,
        contentType = stored.ContentType,
        sizeBytes = stored.SizeBytes,
        sha256 = stored.Sha256,
        attachedDocumentVersion = attached.Document?["contentVersion"]?.GetValue<int>()
    });
}).RequireAuthorization().RequireRateLimiting("media-upload").DisableAntiforgery();

app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/live-sessions", async (
    string academyId, string courseId, string levelId, AddLiveSessionRequest request,
    ContentAuthoringStore authoring, IdentityStore identity, ClaimsPrincipal principal,
    CancellationToken ct) =>
{
    if (!await CanEditContentWithoutPublishingAsync(
            principal, identity, authoring, academyId, courseId, new JsonObject(), ct))
        return Results.Forbid();
    var result = await authoring.AddLiveSessionAsync(
        academyId, courseId, levelId, request.Session, request.ExpectedVersion, ct);
    if (result.Success)
        await identity.RecordAuditEventAsync(ActorId(principal), academyId, "live_session.created",
            "live_session", request.Session["id"]?.ToString() ?? "unknown",
            new JsonObject { ["courseId"] = courseId, ["levelId"] = levelId, ["provider"] = "google_meet" }, ct);
    return ToWriteResult(result);
}).RequireAuthorization();

app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/media", async (
    string academyId, string courseId, string levelId, HttpRequest request,
    ClaimsPrincipal principal, IdentityStore identity, ContentAuthoringStore authoring,
    PrivateMediaStore media, CancellationToken ct) =>
{
    if (!await CanEditContentWithoutPublishingAsync(
            principal, identity, authoring, academyId, courseId, new JsonObject(), ct))
        return Results.Forbid();
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();

    var form = await request.ReadFormAsync(ct);
    var file = form.Files.GetFile("file");
    if (file is null || file.Length <= 0)
        return Results.BadRequest(new { code = "media_file_required" });

    var kind = form["kind"].ToString().Trim().ToLowerInvariant();
    var extension = Path.GetExtension(file.FileName).ToLowerInvariant();
    var validVideo = kind == "video"
        && ((extension == ".mp4" && file.ContentType == "video/mp4")
            || (extension == ".webm" && file.ContentType == "video/webm"));
    var validPdf = kind == "pdf" && extension == ".pdf"
        && file.ContentType == "application/pdf";
    if (!validVideo && !validPdf)
        return Results.BadRequest(new { code = "unsupported_media_type" });
    var maximumBytes = validVideo ? 2L * 1024 * 1024 * 1024 : 50L * 1024 * 1024;
    if (file.Length > maximumBytes)
        return Results.BadRequest(new { code = "media_file_too_large", maximumBytes });

    var lessonId = string.IsNullOrWhiteSpace(form["lessonId"]) ? null : form["lessonId"].ToString();
    var unitId = string.IsNullOrWhiteSpace(form["unitId"]) ? null : form["unitId"].ToString();
    if (lessonId is not null && unitId is not null)
        return Results.BadRequest(new { code = "choose_one_media_target" });
    if (!int.TryParse(form["expectedVersion"], out var expectedVersion) || expectedVersion < 1)
        return Results.BadRequest(new { code = "expected_version_required" });

    var assetId = Guid.NewGuid();
    StoredMediaFile stored;
    try
    {
        stored = await media.SaveAsync(file, academyId, assetId, extension, ct);
    }
    catch (IOException)
    {
        return Results.Problem(title: "Private media storage is unavailable", statusCode: 503);
    }

    if (!await media.HasValidSignatureAsync(stored.StorageKey, extension, ct))
    {
        await media.DeleteAsync(stored.StorageKey);
        return Results.BadRequest(new { code = "media_file_signature_mismatch" });
    }

    Guid? inserted;
    try
    {
        inserted = await identity.CreateMediaAssetAsync(
            assetId, academyId, courseId, levelId, unitId, lessonId, kind, file.FileName,
            validVideo ? "video/" + (extension == ".mp4" ? "mp4" : "webm") : "application/pdf",
            stored.StorageKey, stored.SizeBytes, stored.Sha256, userId.Value, ct);
    }
    catch
    {
        await media.DeleteAsync(stored.StorageKey);
        throw;
    }
    if (inserted is null)
    {
        await media.DeleteAsync(stored.StorageKey);
        return Results.Forbid();
    }

    var attached = await authoring.AttachMediaAssetAsync(
        academyId, courseId, levelId, unitId, lessonId, assetId, kind, expectedVersion, ct);
    if (!attached.Success)
    {
        await identity.DeleteMediaAssetAsync(assetId, ct);
        await media.DeleteAsync(stored.StorageKey);
        return ToWriteResult(attached);
    }

    await identity.RecordAuditEventAsync(userId, academyId, "media.uploaded", "media_asset",
        assetId.ToString(), new JsonObject { ["kind"] = kind, ["courseId"] = courseId, ["levelId"] = levelId }, ct);
    return Results.Created($"/api/v1/media/{assetId}", new
    {
        assetId,
        kind,
        contentType = stored.ContentType,
        sizeBytes = stored.SizeBytes,
        sha256 = stored.Sha256,
        attachedDocumentVersion = attached.Document?["version"]?.GetValue<int>()
    });
}).RequireAuthorization().RequireRateLimiting("media-upload").DisableAntiforgery();



app.MapGet("/api/v1/media/{assetId:guid}/access", async (
    Guid assetId, ClaimsPrincipal principal, IdentityStore identity,
    AuthTokenService tokens, HttpRequest request, IConfiguration configuration,
    IWebHostEnvironment environment, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var asset = await identity.GetMediaAssetAsync(assetId, ct);
    if (asset is null || asset.Status != "ready") return Results.NotFound();
    if (!await identity.CanAccessMediaAsync(userId.Value, asset.AcademyId, asset.CourseId, ct))
        return Results.Forbid();
    var token = tokens.CreateMediaAccessToken(assetId, userId.Value);
    var configuredOrigin = configuration["Media:PublicBaseUrl"]?.TrimEnd('/');
    string publicOrigin;
    if (!string.IsNullOrWhiteSpace(configuredOrigin))
    {
        if (!Uri.TryCreate(configuredOrigin, UriKind.Absolute, out var publicUri)
            || (publicUri.Scheme != Uri.UriSchemeHttps
                && !(environment.IsDevelopment() && publicUri.Host is "localhost" or "127.0.0.1")))
            return Results.Problem(title: "Media public origin must be HTTPS", statusCode: 503);
        publicOrigin = configuredOrigin;
    }
    else
    {
        var localHost = request.Host.Host is "localhost" or "127.0.0.1";
        if (!environment.IsDevelopment() && !localHost)
            return Results.Problem(title: "Configure Media:PublicBaseUrl with the public HTTPS API origin", statusCode: 503);
        publicOrigin = $"{request.Scheme}://{request.Host}";
    }
    var streamUrl = $"{publicOrigin}/api/v1/media/{assetId}/stream?token={Uri.EscapeDataString(token)}";
    return Results.Ok(new
    {
        streamUrl,
        expiresAt = DateTimeOffset.UtcNow.AddHours(2)
    });
}).RequireAuthorization();

app.MapGet("/api/v1/media/{assetId:guid}/stream", async (
    Guid assetId, HttpContext context, IdentityStore identity,
    AuthTokenService tokens, PrivateMediaStore media, CancellationToken ct) =>
{
    var token = context.Request.Query["token"].ToString();
    if (string.IsNullOrWhiteSpace(token)
        || !tokens.TryValidateMediaAccessToken(token, assetId, out var userId))
        return Results.Unauthorized();
    var asset = await identity.GetMediaAssetAsync(assetId, ct);
    if (asset is null || asset.Status != "ready") return Results.NotFound();
    if (!await identity.CanAccessMediaAsync(userId, asset.AcademyId, asset.CourseId, ct))
        return Results.Forbid();
    var stream = media.OpenRead(asset.StorageKey);
    if (stream is null) return Results.NotFound();
    context.Response.Headers["Content-Disposition"] = "inline";
    context.Response.Headers["Cache-Control"] = "private, no-store";
    context.Response.Headers["Referrer-Policy"] = "no-referrer";
    context.Response.Headers["X-Content-Type-Options"] = "nosniff";
    return Results.File(stream, asset.ContentType, enableRangeProcessing: true);
});

app.MapGet("/api/v1/media/{assetId:guid}", async (
    Guid assetId, ClaimsPrincipal principal, IdentityStore identity,
    PrivateMediaStore media, HttpContext context, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var asset = await identity.GetMediaAssetAsync(assetId, ct);
    if (asset is null || asset.Status != "ready") return Results.NotFound();
    if (!await identity.CanAccessMediaAsync(userId.Value, asset.AcademyId, asset.CourseId, ct))
        return Results.Forbid();
    var stream = media.OpenRead(asset.StorageKey);
    if (stream is null) return Results.NotFound();
    context.Response.Headers["Content-Disposition"] = "inline";
    context.Response.Headers["Cache-Control"] = "private, no-store";
    context.Response.Headers["Referrer-Policy"] = "no-referrer";
    context.Response.Headers["X-Content-Type-Options"] = "nosniff";
    return Results.File(stream, asset.ContentType, enableRangeProcessing: true);
}).RequireAuthorization();

app.MapGet("/api/v1/health/ready", (IdentityStore store) => Results.Ok(new
{
    status = store.IsAvailable ? "ready" : "degraded",
    service = "academiyat-api",
    database = store.IsAvailable ? "configured" : "not_configured",
    version = "v1"
}));


app.MapPost("/api/v1/auth/register", async (
    RegisterRequest request,
    IdentityStore store,
    AuthTokenService tokens,
    IConfiguration configuration,
    CancellationToken ct) =>
{
    if (!configuration.GetValue("Auth:AllowPublicRegistration", false))
        return Results.Problem(title: "Public registration is disabled", statusCode: StatusCodes.Status403Forbidden);
    if (string.IsNullOrWhiteSpace(request.Email) || string.IsNullOrWhiteSpace(request.Password))
        return Results.BadRequest(new { code = "email_and_password_required" });

    if (string.IsNullOrWhiteSpace(request.AcademyId))
        return Results.BadRequest(new { code = "academy_id_required" });
    var (user, membershipStatus, error) = await store.RegisterForAcademyAsync(
        request.Email, request.Password, request.AcademyId, ct);
    if (error is not null)
        return error switch
        {
            "database_unavailable" => Results.Problem(title: "Identity database is not configured", statusCode: 503),
            "password_policy" => Results.BadRequest(new { code = error, minimumLength = 12 }),
            "invalid_email" => Results.BadRequest(new { code = error }),
            "email_already_registered" => Results.Conflict(new { code = error }),
            "membership_already_exists" => Results.Conflict(new { code = error }),
            "invalid_credentials" => Results.Unauthorized(),
            "academy_not_found" => Results.NotFound(new { code = error }),
            "registration_invite_only" => Results.Problem(title: "This academy requires an invitation", statusCode: 403),
            _ => Results.BadRequest(new { code = error })
        };
    await store.RecordAuditEventAsync(user!.Id, request.AcademyId, "student.registered", "membership",
        user.Id.ToString(), new JsonObject { ["status"] = membershipStatus }, ct);
    return Results.Ok(new
    {
        accessToken = tokens.Create(user),
        tokenType = "Bearer",
        expiresIn = 1800,
        membershipStatus,
        user = new { id = user.Id, email = user.Email, role = user.Role }
    });
}).RequireRateLimiting("auth");

app.MapPost("/api/v1/auth/login", async (
    LoginRequest request,
    IdentityStore store,
    AuthTokenService tokens,
    CancellationToken ct) =>
{
    if (string.IsNullOrWhiteSpace(request.Email) || string.IsNullOrWhiteSpace(request.Password))
        return Results.BadRequest(new { code = "email_and_password_required" });

    var (user, error) = await store.ValidateCredentialsAsync(request.Email, request.Password, ct);
    if (error is not null)
        return error switch
        {
            "database_unavailable" => Results.Problem(title: "Identity database is not configured", statusCode: 503),
            "account_disabled" => Results.Problem(title: "Account is disabled", statusCode: 403),
            "account_temporarily_locked" => Results.Problem(title: "Account temporarily locked", statusCode: 429),
            _ => Results.Unauthorized()
        };
    return Results.Ok(new
    {
        accessToken = tokens.Create(user!),
        tokenType = "Bearer",
        expiresIn = 1800,
        user = new { id = user!.Id, email = user.Email, role = user.Role }
    });
}).RequireRateLimiting("auth");


app.MapPost("/api/v1/auth/change-password", async (
    ChangePasswordRequest request, ClaimsPrincipal principal, IdentityStore store, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var error = await store.ChangePasswordAsync(userId.Value, request.CurrentPassword, request.NewPassword, ct);
    if (error is not null)
        return error switch
        {
            "password_policy" => Results.BadRequest(new { code = error, minimumLength = 12 }),
            "current_password_incorrect" => Results.BadRequest(new { code = error }),
            "database_unavailable" => Results.Problem(title: "Identity database is not configured", statusCode: 503),
            _ => Results.NotFound(new { code = error })
        };
    await store.RecordAuditEventAsync(userId, null, "account.password_changed", "user", userId.Value.ToString(), null, ct);
    return Results.NoContent();
}).RequireAuthorization();

app.MapGet("/api/v1/auth/me", async (ClaimsPrincipal principal, IdentityStore store, CancellationToken ct) =>
{
    var subject = principal.FindFirstValue(ClaimTypes.NameIdentifier);
    if (!Guid.TryParse(subject, out var id)) return Results.Unauthorized();
    var user = await store.FindByIdAsync(id, ct);
    return user is null
        ? Results.Unauthorized()
        : Results.Ok(new {
            id = user.Id,
            email = user.Email,
            role = user.Role,
            emailConfirmed = user.EmailConfirmed,
            memberships = await store.GetUserMembershipsAsync(id, ct)
        });
}).RequireAuthorization();


app.MapPost("/api/v1/learning/recommendations/courses", async (
    LearningRecommendationInput request, ClaimsPrincipal principal,
    CourseContentStore content, LearningIntelligenceClient intelligence,
    IConfiguration configuration, CancellationToken ct) =>
{
    if (ActorId(principal) is null) return Results.Unauthorized();
    if (!configuration.GetValue("LearningIntelligence:RecommendationsEnabled", false))
        return Results.Problem(title: "Learning recommendations are not enabled", statusCode: 503);
    if (string.IsNullOrWhiteSpace(request.Goal) || request.Goal.Trim().Length < 2
        || request.Goal.Trim().Length > 300
        || request.Interests is { Length: > 20 }
        || request.Interests?.Any(item => string.IsNullOrWhiteSpace(item) || item.Length > 100) == true)
        return Results.BadRequest(new { code = "invalid_recommendation_request" });

    var learnerLevel = (request.LearnerLevel ?? "unknown").Trim().ToLowerInvariant();
    if (learnerLevel is not ("unknown" or "beginner" or "intermediate" or "advanced"))
        return Results.BadRequest(new { code = "invalid_learner_level" });
    var locale = string.Equals(request.Locale, "ar", StringComparison.OrdinalIgnoreCase) ? "ar" : "en";

    var catalogJson = await content.ReadCatalogAsync(ct);
    if (catalogJson is null)
        return Results.Problem(title: "Published course catalogue is unavailable", statusCode: 503);

    using var catalog = JsonDocument.Parse(catalogJson);
    if (!catalog.RootElement.TryGetProperty("courses", out var courseArray)
        || courseArray.ValueKind != JsonValueKind.Array)
        return Results.Problem(title: "Published course catalogue is invalid", statusCode: 503);

    var candidates = new List<CourseRecommendationCandidate>();
    foreach (var course in courseArray.EnumerateArray())
    {
        if (course.ValueKind != JsonValueKind.Object
            || !course.TryGetProperty("id", out var courseId)
            || courseId.ValueKind != JsonValueKind.String
            || !course.TryGetProperty("academyId", out var academyId)
            || academyId.ValueKind != JsonValueKind.String)
            continue;

        var title = LocalizedCatalogText(course, "title", locale);
        if (string.IsNullOrWhiteSpace(title)) continue;
        if (title.Length > 200) title = title[..200];
        var summary = LocalizedCatalogText(course, "description", locale);
        if (summary.Length > 1_000) summary = summary[..1_000];
        candidates.Add(new CourseRecommendationCandidate(
            academyId.GetString()!,
            courseId.GetString()!,
            title,
            summary,
            Array.Empty<string>(),
            "all_levels"));
        if (candidates.Count == 100) break;
    }

    if (candidates.Count == 0)
        return Results.Ok(new CourseRecommendationResponse(
            "transparent-rules-v1",
            Array.Empty<CourseRecommendationItem>()));

    var recommendation = await intelligence.RecommendCoursesAsync(
        new CourseRecommendationRequest(
            request.Goal.Trim(),
            request.Interests?.Select(item => item.Trim()).Distinct(StringComparer.OrdinalIgnoreCase).ToArray()
                ?? Array.Empty<string>(),
            learnerLevel,
            candidates),
        ct);
    return recommendation is null
        ? Results.Problem(title: "Learning recommendations are temporarily unavailable", statusCode: 503)
        : Results.Ok(recommendation);
}).RequireAuthorization().RequireRateLimiting("learning-recommendations");

app.MapGet("/api/v1/learning/enrollments", async (
    ClaimsPrincipal principal, IdentityStore identity, CourseContentStore content,
    CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is not configured", statusCode: 503);

    var enrollments = await identity.ListEnrollmentsAsync(userId.Value, ct);
    var catalogueJson = await content.ReadCatalogAsync(ct);
    if (catalogueJson is null) return Results.Ok(enrollments);

    using var catalogue = System.Text.Json.JsonDocument.Parse(catalogueJson);
    var root = catalogue.RootElement;
    var academyTitles = new Dictionary<string, System.Text.Json.JsonElement>(StringComparer.Ordinal);
    var courseTitles = new Dictionary<string, System.Text.Json.JsonElement>(StringComparer.Ordinal);
    if (root.TryGetProperty("academies", out var academies)
        && academies.ValueKind == System.Text.Json.JsonValueKind.Array)
    {
        foreach (var academy in academies.EnumerateArray())
        {
            if (academy.ValueKind == System.Text.Json.JsonValueKind.Object
                && academy.TryGetProperty("id", out var id)
                && id.ValueKind == System.Text.Json.JsonValueKind.String
                && academy.TryGetProperty("title", out var title))
                academyTitles[id.GetString()!] = title.Clone();
        }
    }
    if (root.TryGetProperty("courses", out var courses)
        && courses.ValueKind == System.Text.Json.JsonValueKind.Array)
    {
        foreach (var course in courses.EnumerateArray())
        {
            if (course.ValueKind == System.Text.Json.JsonValueKind.Object
                && course.TryGetProperty("id", out var id)
                && id.ValueKind == System.Text.Json.JsonValueKind.String
                && course.TryGetProperty("title", out var title))
                courseTitles[id.GetString()!] = title.Clone();
        }
    }

    static string? DisplayTitle(System.Text.Json.JsonElement title)
    {
        if (title.ValueKind == System.Text.Json.JsonValueKind.String)
            return title.GetString();
        if (title.ValueKind != System.Text.Json.JsonValueKind.Object) return null;
        foreach (var language in new[] { "ar", "en" })
            if (title.TryGetProperty(language, out var localized)
                && localized.ValueKind == System.Text.Json.JsonValueKind.String
                && !string.IsNullOrWhiteSpace(localized.GetString()))
                return localized.GetString();
        return null;
    }

    var enriched = enrollments.Select(enrollment =>
    {
        // Enrollment rows remain the authorization source; catalogue titles are display-only.
        var academyId = enrollment.AcademyId;
        var courseId = enrollment.CourseId;
        return new
        {
            enrollmentId = enrollment.EnrollmentId,
            academyId,
            courseId,
            status = enrollment.Status,
            enrolledAt = enrollment.EnrolledAt,
            trackedLessons = enrollment.TrackedLessons,
            completedLessons = enrollment.CompletedLessons,
            averageProgressPercent = enrollment.AverageProgressPercent,
            lastActivityAt = enrollment.LastActivityAt,
            courseTitle = courseTitles.TryGetValue(courseId, out var courseTitle)
                ? DisplayTitle(courseTitle) : null,
            academyTitle = academyTitles.TryGetValue(academyId, out var academyTitle)
                ? DisplayTitle(academyTitle) : null
        };
    }).ToArray();
    return Results.Ok(enriched);
}).RequireAuthorization();

app.MapGet("/api/v1/learning/enrollments/{enrollmentId:guid}/academies/{academyId}/courses/{courseId}/levels/{levelId}/live-sessions", async (
    Guid enrollmentId, string academyId, string courseId, string levelId,
    ClaimsPrincipal principal, IdentityStore identity, CourseContentStore content,
    CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is not configured", statusCode: 503);
    if (!await identity.HasActiveEnrollmentAsync(
        userId.Value, enrollmentId, academyId, courseId, ct))
        return Results.Forbid();
    var sessions = await content.ReadLiveSessionsForEnrollmentAsync(
        academyId, courseId, levelId, ct);
    return sessions is null
        ? Results.NotFound(new { code = "published_level_not_found" })
        : Results.Content(sessions, "application/json; charset=utf-8");
}).RequireAuthorization();

app.MapPost("/api/v1/learning/enrollments", async (
    CreateEnrollmentRequest request, ClaimsPrincipal principal, IdentityStore identity,
    CourseContentStore content, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var course = await content.ReadCourseAsync(request.AcademyId, request.CourseId, ct);
    if (course is null) return Results.NotFound(new { code = "published_course_not_found" });

    // Do not activate a paid or unpriced course without verified payment.
    // Free enrollment is allowed only when the published course explicitly says isFree=true.
    if (!CourseEnrollmentPolicy.IsExplicitlyFree(course))
        return Results.Problem(
            title: "Payment is required before enrollment",
            detail: "This course is not explicitly marked as free. Complete a verified checkout or an approved manual-payment request before enrollment.",
            statusCode: StatusCodes.Status402PaymentRequired,
            extensions: new Dictionary<string, object?>
            {
                ["code"] = "payment_required",
                ["paymentStatus"] = "not_configured"
            });

    var (enrollmentId, error) = await identity.CreateEnrollmentAsync(
        userId.Value, request.AcademyId, request.CourseId, ct);
    if (error is not null)
        return error switch
        {
            "database_unavailable" => Results.Problem(title: "Identity database is not configured", statusCode: 503),
            _ => Results.Forbid()
        };
    await identity.RecordAuditEventAsync(userId, request.AcademyId, "course.enrolled", "enrollment",
        enrollmentId!.Value.ToString(), null, ct);
    return Results.Created($"/api/v1/learning/enrollments/{enrollmentId}", new
    {
        enrollmentId,
        academyId = request.AcademyId,
        courseId = request.CourseId,
        status = "active"
    });
}).RequireAuthorization();

app.MapGet("/api/v1/learning/checkout/orders/{orderId:guid}", async (
    Guid orderId, ClaimsPrincipal principal, MarketplaceCheckoutStore checkout,
    CancellationToken ct) =>
{
    var learnerId = ActorId(principal);
    if (learnerId is null) return Results.Unauthorized();
    var order = await checkout.GetOrderAsync(orderId, learnerId.Value, ct);
    return order is null ? Results.NotFound(new { code = "order_not_found" }) : Results.Ok(order);
}).RequireAuthorization();

app.MapPost("/api/v1/learning/checkout/orders/{orderId:guid}/evidence", async (
    Guid orderId, HttpRequest request, ClaimsPrincipal principal, IdentityStore identity,
    MarketplaceCheckoutStore checkout, PrivateMediaStore media, CancellationToken ct) =>
{
    var learnerId = ActorId(principal);
    if (learnerId is null) return Results.Unauthorized();
    var form = await request.ReadFormAsync(ct);
    var file = form.Files.GetFile("file");
    if (file is null) return Results.BadRequest(new { code = "evidence_file_required" });
    if (file.Length > 10L * 1024 * 1024)
        return Results.BadRequest(new { code = "evidence_file_too_large", maximumBytes = 10L * 1024 * 1024 });

    try
    {
        var (evidence, error) = await checkout.StorePaymentEvidenceAsync(
            orderId, learnerId.Value, file, media, ct);
        if (error is not null)
            return error switch
            {
                "order_not_found" => Results.NotFound(new { code = error }),
                "order_not_payable" or "order_expired" => Results.Conflict(new { code = error }),
                "evidence_reference_invalid" or "evidence_reference_not_found"
                    or "evidence_file_size_invalid" or "unsupported_evidence_type"
                    or "evidence_signature_mismatch" => Results.BadRequest(new { code = error }),
                _ => Results.Problem(title: "Could not store payment evidence", statusCode: 503)
            };
        await identity.RecordAuditEventAsync(learnerId, evidence!.AcademyId,
            "payment_evidence.uploaded", "payment_evidence", evidence.Id.ToString(),
            new JsonObject
            {
                ["orderId"] = orderId.ToString(),
                ["sizeBytes"] = evidence.SizeBytes,
                ["contentType"] = evidence.ContentType
            }, ct);
        return Results.Created($"/api/v1/learning/checkout/orders/{orderId}/evidence/{evidence.Id}",
            new { evidenceId = evidence.Id, evidenceReference = $"payment-evidence:{evidence.Id}",
                evidence.ContentType, evidence.SizeBytes, evidence.Sha256 });
    }
    catch (IOException)
    {
        return Results.Problem(title: "Private evidence storage is unavailable", statusCode: 503);
    }
}).RequireAuthorization().RequireRateLimiting("media-upload").DisableAntiforgery()
  .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(11L * 1024 * 1024));

app.MapGet("/api/v1/admin/academies/{academyId}/manual-payments/evidence/{evidenceId:guid}", async (
    string academyId, Guid evidenceId, ClaimsPrincipal principal, IdentityStore identity,
    MarketplaceCheckoutStore checkout, PrivateMediaStore media, HttpContext context, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var evidence = await checkout.GetPendingPaymentEvidenceAsync(evidenceId, academyId, ct);
    if (evidence is null) return Results.NotFound(new { code = "payment_evidence_not_found" });
    var stream = media.OpenRead(evidence.StorageKey);
    if (stream is null) return Results.NotFound(new { code = "payment_evidence_file_missing" });
    context.Response.Headers["Cache-Control"] = "private, no-store";
    context.Response.Headers["X-Content-Type-Options"] = "nosniff";
    context.Response.Headers["Referrer-Policy"] = "no-referrer";
    return Results.File(stream, evidence.ContentType,
        fileDownloadName: Path.GetFileName(evidence.OriginalFileName));
}).RequireAuthorization();

app.MapPost("/api/v1/learning/checkout/orders/{orderId:guid}/manual-payment", async (
    Guid orderId, SubmitManualPaymentRequest request, ClaimsPrincipal principal,
    IdentityStore identity, MarketplaceCheckoutStore checkout, CancellationToken ct) =>
{
    var learnerId = ActorId(principal);
    if (learnerId is null) return Results.Unauthorized();
    var provider = request.ProviderKey?.Trim().ToLowerInvariant() ?? "";
    if (provider is not ("sham_cash" or "in_person" or "bank_transfer" or "other_local"))
        return Results.BadRequest(new { code = "unsupported_manual_payment_provider" });
    var payerReference = request.PayerReference?.Trim();
    var evidenceReference = request.EvidenceReference?.Trim();
    var note = request.LearnerNote?.Trim() ?? "";
    if (payerReference?.Length > 160 || evidenceReference?.Length > 500 || note.Length > 1000)
        return Results.BadRequest(new { code = "manual_payment_field_too_long" });
    if (string.IsNullOrWhiteSpace(evidenceReference) && string.IsNullOrWhiteSpace(payerReference))
        return Results.BadRequest(new { code = "payment_reference_or_evidence_required" });
    var (submission, error) = await checkout.SubmitManualPaymentAsync(
        orderId, learnerId.Value, provider, payerReference, evidenceReference, note, ct);
    if (error is not null)
        return error switch
        {
            "order_not_found" => Results.NotFound(new { code = error }),
            "order_not_payable" or "order_expired" or "order_state_conflict" =>
                Results.Conflict(new { code = error }),
            "evidence_reference_invalid" or "evidence_reference_not_found" =>
                Results.BadRequest(new { code = error }),
            _ => Results.Problem(title: "Could not submit payment", statusCode: 503)
        };
    await identity.RecordAuditEventAsync(learnerId, submission!.AcademyId,
        "manual_payment.submitted", "manual_payment", submission.Id.ToString(),
        new JsonObject
        {
            ["orderId"] = orderId.ToString(),
            ["providerKey"] = provider,
            ["hasPayerReference"] = !string.IsNullOrWhiteSpace(payerReference),
            ["hasEvidenceReference"] = !string.IsNullOrWhiteSpace(evidenceReference)
        }, ct);
    return Results.Created($"/api/v1/learning/checkout/orders/{orderId}/manual-payment",
        new { submission.Id, submission.OrderId, submission.Status });
}).RequireAuthorization();

app.MapGet("/api/v1/admin/academies/{academyId}/manual-payments/pending", async (
    string academyId, ClaimsPrincipal principal, IdentityStore identity,
    MarketplaceCheckoutStore checkout, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    if (!checkout.IsAvailable) return Results.Problem(title: "Database unavailable", statusCode: 503);
    var submissions = await checkout.ListPendingManualPaymentsAsync(academyId, ct);
    return Results.Ok(submissions);
}).RequireAuthorization();

app.MapPost("/api/v1/admin/academies/{academyId}/manual-payments/{submissionId:guid}/review", async (
    string academyId, Guid submissionId, ReviewManualPaymentRequest request,
    ClaimsPrincipal principal, IdentityStore identity, CourseContentStore content,
    MarketplaceCheckoutStore checkout, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var reviewerId = ActorId(principal);
    if (reviewerId is null) return Results.Unauthorized();
    var pendingItems = await checkout.ListPendingManualPaymentsAsync(academyId, ct);
    var pendingItem = pendingItems.FirstOrDefault(item => item.Id == submissionId);
    if (pendingItem is null) return Results.NotFound(new { code = "submission_not_found" });
    if (request.Approve && await content.ReadCourseAsync(academyId, pendingItem.CourseId, ct) is null)
        return Results.Conflict(new { code = "course_not_published" });
    var note = request.ReviewNote?.Trim() ?? "";
    if (note.Length > 1000 || (!request.Approve && note.Length < 3))
        return Results.BadRequest(new { code = "review_note_required_or_too_long" });
    var (submission, error) = await checkout.ReviewManualPaymentAsync(
        submissionId, academyId, reviewerId.Value, request.Approve, note, ct);
    if (error is not null)
        return error switch
        {
            "submission_not_found" => Results.NotFound(new { code = error }),
            "submission_already_reviewed" or "order_state_conflict" or "submission_state_conflict" =>
                Results.Conflict(new { code = error }),
            "active_student_membership_required" or "commission_rule_not_configured" =>
                Results.Conflict(new { code = error }),
            _ => Results.Problem(title: "Could not review payment", statusCode: 503)
        };
    if (!string.Equals(submission!.AcademyId, academyId, StringComparison.Ordinal))
        return Results.NotFound(new { code = "submission_not_found" });
    await identity.RecordAuditEventAsync(reviewerId, academyId,
        request.Approve ? "manual_payment.approved" : "manual_payment.rejected",
        "manual_payment", submissionId.ToString(),
        new JsonObject { ["orderId"] = submission.OrderId.ToString(), ["reviewNote"] = note }, ct);
    return Results.Ok(new
    {
        submission.Id, submission.OrderId, submission.Status,
        enrollmentActivated = request.Approve
    });
}).RequireAuthorization();

// Creator payout requests reserve cleared ledger amounts; only super admins may advance settlement states.
app.MapPost("/api/v1/creator/payout-requests", async (
    CreateCreatorPayoutRequest request, ClaimsPrincipal principal,
    MarketplaceCreatorEarningsStore earnings, IdentityStore identity, CancellationToken ct) =>
{
    var creatorUserId = ActorId(principal);
    if (creatorUserId is null) return Results.Unauthorized();
    var currency = request.CurrencyCode?.Trim().ToUpperInvariant() ?? "";
    var provider = request.PayoutProvider?.Trim().ToLowerInvariant() ?? "";
    var destination = request.DestinationReference?.Trim() ?? "";
    if (!System.Text.RegularExpressions.Regex.IsMatch(currency, "^[A-Z]{3}$"))
        return Results.BadRequest(new { code = "invalid_currency" });
    if (request.AmountMinor <= 0)
        return Results.BadRequest(new { code = "invalid_amount" });
    if (provider is not ("bank_transfer" or "sham_cash" or "paypal" or "wise" or "other"))
        return Results.BadRequest(new { code = "unsupported_payout_provider" });
    if (destination.Length is < 4 or > 200 || destination.Any(char.IsControl))
        return Results.BadRequest(new { code = "invalid_payout_destination" });
    var result = await earnings.RequestPayoutAsync(
        creatorUserId.Value, request.AmountMinor, currency, provider, destination, ct);
    if (result.Error == "insufficient_available_balance")
        return Results.Conflict(new { code = result.Error });
    if (result.Error == "active_creator_workspace_required")
        return Results.Forbid();
    if (result.Error is not null)
        return Results.Problem(title: "Payout request could not be created", statusCode: 503);
    await identity.RecordAuditEventAsync(creatorUserId, null, "creator.payout.requested",
        "creator_payout", result.RequestId!.Value.ToString(),
        new JsonObject { ["currencyCode"] = currency, ["amountMinor"] = request.AmountMinor,
            ["provider"] = provider }, ct);
    return Results.Created($"/api/v1/creator/payout-requests/{result.RequestId}",
        new { requestId = result.RequestId, status = "requested" });
}).RequireAuthorization();

app.MapGet("/api/v1/creator/payout-requests", async (
    ClaimsPrincipal principal, MarketplaceCreatorEarningsStore earnings, CancellationToken ct) =>
{
    var creatorUserId = ActorId(principal);
    if (creatorUserId is null) return Results.Unauthorized();
    if (!earnings.IsAvailable)
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    try
    {
        return Results.Ok(new { requests = await earnings.GetCreatorPayoutRequestsAsync(creatorUserId.Value, ct) });
    }
    catch (InvalidOperationException)
    {
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    }
}).RequireAuthorization();

app.MapGet("/api/v1/admin/creator-payouts", async (
    MarketplaceCreatorEarningsStore earnings, CancellationToken ct) =>
{
    if (!earnings.IsAvailable)
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    try
    {
        return Results.Ok(new { payouts = await earnings.GetPendingPayoutsAsync(ct) });
    }
    catch (InvalidOperationException)
    {
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    }
}).RequireAuthorization("SuperAdmin");

app.MapPost("/api/v1/admin/creator-payouts/{requestId:guid}/review", async (
    Guid requestId, ReviewCreatorPayoutRequest request, ClaimsPrincipal principal,
    MarketplaceCreatorEarningsStore earnings, IdentityStore identity, CancellationToken ct) =>
{
    var reviewerId = ActorId(principal);
    if (reviewerId is null) return Results.Unauthorized();
    var status = request.Status?.Trim().ToLowerInvariant() ?? "";
    if (status is not ("under_review" or "approved" or "processing" or "paid" or "rejected" or "failed" or "cancelled"))
        return Results.BadRequest(new { code = "invalid_payout_status" });
    var note = request.ReviewNote?.Trim();
    if (note?.Length > 1000)
        return Results.BadRequest(new { code = "review_note_too_long" });
    var providerReference = request.ProviderPayoutReference?.Trim();
    if (providerReference?.Length > 200)
        return Results.BadRequest(new { code = "provider_reference_too_long" });
    var error = await earnings.ReviewPayoutAsync(
        requestId, reviewerId.Value, status, providerReference, note, ct);
    if (error == "payout_request_not_found") return Results.NotFound(new { code = error });
    if (error == "invalid_payout_status_transition"
        || error == "provider_payout_reference_required")
        return Results.Conflict(new { code = error });
    if (error is not null)
        return Results.Problem(title: "Payout review unavailable", statusCode: 503);
    await identity.RecordAuditEventAsync(reviewerId, null, "creator.payout." + status,
        "creator_payout", requestId.ToString(),
        new JsonObject { ["providerReference"] = providerReference, ["reviewNote"] = note }, ct);
    return Results.Ok(new { requestId, status });
}).RequireAuthorization("SuperAdmin");

app.MapGet("/api/v1/creator/earnings", async (
    ClaimsPrincipal principal, MarketplaceCreatorEarningsStore earnings, CancellationToken ct) =>
{
    var creatorUserId = ActorId(principal);
    if (creatorUserId is null) return Results.Unauthorized();
    if (!earnings.IsAvailable)
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    try
    {
        var summary = await earnings.GetSummaryAsync(creatorUserId.Value, ct);
        return Results.Ok(new { currencies = summary });
    }
    catch (InvalidOperationException)
    {
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    }
}).RequireAuthorization();

app.MapPost("/api/v1/learning/checkout/orders", async (
    CreateCourseOrderRequest request, ClaimsPrincipal principal, IdentityStore identity,
    CourseContentStore content, MarketplacePricingStore pricing, MarketplaceCheckoutStore checkout,
    CancellationToken ct) =>
{
    var learnerId = ActorId(principal);
    if (learnerId is null) return Results.Unauthorized();
    if (string.IsNullOrWhiteSpace(request.AcademyId) || string.IsNullOrWhiteSpace(request.CourseId))
        return Results.BadRequest(new { code = "academy_and_course_required" });
    var currency = request.CurrencyCode?.Trim().ToUpperInvariant() ?? "";
    var country = request.CountryCode?.Trim().ToUpperInvariant();
    var idempotencyKey = request.IdempotencyKey?.Trim() ?? "";
    if (!System.Text.RegularExpressions.Regex.IsMatch(currency, "^[A-Z]{3}$"))
        return Results.BadRequest(new { code = "invalid_currency" });
    if (country is not null && !System.Text.RegularExpressions.Regex.IsMatch(country, "^[A-Z]{2}$"))
        return Results.BadRequest(new { code = "invalid_country" });
    if (idempotencyKey.Length is < 16 or > 120)
        return Results.BadRequest(new { code = "invalid_idempotency_key" });
    if (!await identity.HasAcademyRoleAsync(learnerId.Value, request.AcademyId, ["student"], ct))
        return Results.Forbid();

    var courseJson = await content.ReadCourseAsync(request.AcademyId, request.CourseId, ct);
    if (courseJson is null)
        return Results.NotFound(new { code = "published_course_not_found" });
    if (CourseEnrollmentPolicy.IsExplicitlyFree(courseJson))
        return Results.Conflict(new { code = "course_is_free", message = "Use direct enrollment for a free course." });
    if (!pricing.IsAvailable || !checkout.IsAvailable)
        return Results.Problem(title: "Database unavailable", statusCode: 503);

    try
    {
        var price = await pricing.GetCurrentPriceAsync(
            request.AcademyId, request.CourseId, currency, country, ct);
        if (price is null)
            return Results.Conflict(new { code = "course_price_unavailable" });
        if (price.AmountMinor <= 0)
            return Results.Conflict(new { code = "invalid_paid_course_price" });

        var (order, error) = await checkout.CreateOrderAsync(
            learnerId.Value, request.AcademyId, request.CourseId, currency,
            price.AmountMinor, idempotencyKey, ct);
        if (error is not null)
            return error switch
            {
                "idempotency_key_reused" or "idempotency_conflict" =>
                    Results.Conflict(new { code = error }),
                _ => Results.Problem(title: "Could not create checkout order", statusCode: 503)
            };
        return Results.Ok(order);
    }
    catch (InvalidOperationException)
    {
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    }
}).RequireAuthorization();

app.MapGet("/api/v1/learning/certificates", async (
    ClaimsPrincipal principal, IdentityStore identity, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is not configured", statusCode: 503);

    var certificates = await identity.ListCertificatesForUserAsync(userId.Value, ct);
    return Results.Ok(certificates.Select(certificate => new
    {
        id = certificate.Id,
        certificateNumber = certificate.CertificateNumber,
        academyId = certificate.AcademyId,
        courseId = certificate.CourseId,
        lessonCount = certificate.LessonCount,
        status = certificate.Status,
        issuedAt = certificate.IssuedAt,
        revokedAt = certificate.RevokedAt,
        verificationUrl = $"/api/v1/certificates/{Uri.EscapeDataString(certificate.CertificateNumber)}/verify"
    }));
}).RequireAuthorization();

app.MapGet("/api/v1/certificates/{certificateNumber}/verify", async (
    string certificateNumber, IdentityStore identity, CancellationToken ct) =>
{
    if (!CertificateNumberValidation.IsValid(certificateNumber))
        return Results.BadRequest(new { code = "invalid_certificate_number" });
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is not configured", statusCode: 503);

    var certificate = await identity.FindCertificateByNumberAsync(certificateNumber, ct);
    if (certificate is null)
        return Results.NotFound(new { code = "certificate_not_found", valid = false });

    return Results.Ok(new
    {
        valid = certificate.Status == "issued",
        certificateNumber = certificate.CertificateNumber,
        academyId = certificate.AcademyId,
        courseId = certificate.CourseId,
        lessonCount = certificate.LessonCount,
        status = certificate.Status,
        issuedAt = certificate.IssuedAt,
        revokedAt = certificate.RevokedAt
    });
});

app.MapPost("/api/v1/learning/enrollments/{enrollmentId:guid}/certificate", async (
    Guid enrollmentId, string academyId, string courseId, ClaimsPrincipal principal,
    IdentityStore identity, CourseContentStore content, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is not configured", statusCode: 503);
    if (!await identity.HasCertificateEnrollmentAsync(
        userId.Value, enrollmentId, academyId, courseId, ct))
        return Results.Forbid();

    var courseJson = await content.ReadCourseAsync(academyId, courseId, ct);
    if (courseJson is null)
        return Results.NotFound(new { code = "published_course_not_found" });

    var requiredLessons = new HashSet<(string LevelId, string LessonId)>();
    try
    {
        using var course = System.Text.Json.JsonDocument.Parse(courseJson);
        if (!course.RootElement.TryGetProperty("levelRefs", out var levelRefs)
            || levelRefs.ValueKind != System.Text.Json.JsonValueKind.Array)
            return Results.Conflict(new { code = "course_has_no_published_levels" });

        foreach (var reference in levelRefs.EnumerateArray())
        {
            if (reference.ValueKind != System.Text.Json.JsonValueKind.Object
                || !reference.TryGetProperty("id", out var levelId)
                || levelId.ValueKind != System.Text.Json.JsonValueKind.String
                || string.IsNullOrWhiteSpace(levelId.GetString()))
                continue;

            var levelJson = await content.ReadLevelAsync(
                academyId, courseId, levelId.GetString()!, ct);
            if (levelJson is null)
                return Results.Conflict(new { code = "published_level_unavailable" });
            foreach (var lessonId in LearningContentLookup.GetLessonIds(levelJson))
                requiredLessons.Add((levelId.GetString()!, lessonId));
        }
    }
    catch (System.Text.Json.JsonException)
    {
        return Results.Problem(title: "Published course document is invalid", statusCode: 500);
    }

    var (certificate, error) = await identity.IssueCertificateAsync(
        userId.Value, enrollmentId, academyId, courseId, requiredLessons, ct);
    if (error is not null)
        return error switch
        {
            "database_unavailable" => Results.Problem(
                title: "Identity database is not configured", statusCode: 503),
            "course_has_no_published_lessons" or "course_not_completed" =>
                Results.Conflict(new { code = error }),
            _ => Results.Forbid()
        };
    if (certificate!.Status == "revoked")
        return Results.Conflict(new { code = "certificate_revoked" });

    await identity.RecordAuditEventAsync(
        userId.Value, academyId, "certificate.issued_or_retrieved", "certificate",
        certificate.Id.ToString(), new JsonObject
        {
            ["certificateNumber"] = certificate.CertificateNumber,
            ["courseId"] = courseId
        }, ct);

    return Results.Ok(new
    {
        id = certificate.Id,
        certificateNumber = certificate.CertificateNumber,
        academyId = certificate.AcademyId,
        courseId = certificate.CourseId,
        lessonCount = certificate.LessonCount,
        status = certificate.Status,
        issuedAt = certificate.IssuedAt
    });
}).RequireAuthorization();

app.MapGet("/api/v1/learning/enrollments/{enrollmentId:guid}/progress", async (
    Guid enrollmentId, string academyId, string courseId, string levelId, string lessonId,
    ClaimsPrincipal principal, IdentityStore identity, CourseContentStore content, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is not configured", statusCode: 503);
    if (!await identity.HasActiveEnrollmentAsync(
        userId.Value, enrollmentId, academyId, courseId, ct))
        return Results.Forbid();
    var levelJson = await content.ReadLevelAsync(academyId, courseId, levelId, ct);
    if (levelJson is null) return Results.NotFound(new { code = "published_level_not_found" });
    if (!LearningContentLookup.ContainsLesson(levelJson, lessonId))
        return Results.NotFound(new { code = "published_lesson_not_found" });
    var progress = await identity.GetLessonProgressAsync(
        userId.Value, enrollmentId, academyId, courseId, levelId, lessonId, ct);
    return progress is null
        ? Results.Ok(new { state = "not_started", progressPercent = 0, lastPositionSeconds = 0 })
        : Results.Ok(new {
            state = progress.State,
            progressPercent = progress.ProgressPercent,
            lastPositionSeconds = progress.LastPositionSeconds,
            updatedAt = progress.UpdatedAt
        });
}).RequireAuthorization();

app.MapPut("/api/v1/learning/enrollments/{enrollmentId:guid}/progress", async (
    Guid enrollmentId, SaveProgressRequest request, ClaimsPrincipal principal,
    IdentityStore identity, CourseContentStore content, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is not configured", statusCode: 503);
    var levelJson = await content.ReadLevelAsync(
        request.AcademyId, request.CourseId, request.LevelId, ct);
    if (levelJson is null) return Results.NotFound(new { code = "published_level_not_found" });
    if (!LearningContentLookup.ContainsLesson(levelJson, request.LessonId))
        return Results.NotFound(new { code = "published_lesson_not_found" });
    var error = await identity.SaveLessonProgressAsync(
        userId.Value, enrollmentId, request.AcademyId, request.CourseId,
        request.LevelId, request.LessonId, request.State,
        request.ProgressPercent, request.LastPositionSeconds, ct);
    if (error is not null)
        return error switch
        {
            "database_unavailable" => Results.Problem(
                title: "Identity database is not configured", statusCode: 503),
            "invalid_progress_state" or "invalid_progress_value" =>
                Results.BadRequest(new { code = error }),
            _ => Results.Forbid()
        };
    return Results.NoContent();
}).RequireAuthorization();


app.MapGet("/api/v1/learning/enrollments/{enrollmentId:guid}/academies/{academyId}/courses/{courseId}/assessments/{assessmentId}/attempts", async (
    Guid enrollmentId, string academyId, string courseId, string assessmentId,
    ClaimsPrincipal principal, CourseContentStore content, IdentityStore identity, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!await identity.HasActiveEnrollmentAsync(userId.Value, enrollmentId, academyId, courseId, ct))
        return Results.Forbid();
    var courseJson = await content.ReadCourseAsync(academyId, courseId, ct);
    if (courseJson is null || !LearningContentLookup.ContainsAssessment(courseJson, assessmentId))
        return Results.NotFound(new { code = "published_assessment_not_found" });
    try
    {
        var attempts = await identity.GetAssessmentAttemptsAsync(
            userId.Value, enrollmentId, academyId, courseId, assessmentId, ct);
        return Results.Ok(new { assessmentId, attempts, total = attempts.Count });
    }
    catch (InvalidOperationException)
    {
        return Results.Problem(title: "Identity database is not configured", statusCode: 503);
    }
}).RequireAuthorization();

app.MapGet("/api/v1/learning/enrollments/{enrollmentId:guid}/academies/{academyId}/courses/{courseId}/levels/{levelId}/assessments/{assessmentId}/attempts", async (
    Guid enrollmentId, string academyId, string courseId, string levelId, string assessmentId,
    ClaimsPrincipal principal, CourseContentStore content, IdentityStore identity, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!await identity.HasActiveEnrollmentAsync(userId.Value, enrollmentId, academyId, courseId, ct))
        return Results.Forbid();
    var courseJson = await content.ReadCourseAsync(academyId, courseId, ct);
    if (courseJson is null || !LearningContentLookup.ContainsLevel(courseJson, levelId))
        return Results.NotFound(new { code = "published_level_not_found" });
    var levelJson = await content.ReadLevelAsync(academyId, courseId, levelId, ct);
    if (levelJson is null || !LearningContentLookup.ContainsAssessment(levelJson, assessmentId))
        return Results.NotFound(new { code = "published_assessment_not_found" });
    try
    {
        var attempts = await identity.GetAssessmentAttemptsAsync(
            userId.Value, enrollmentId, academyId, courseId, assessmentId, ct);
        return Results.Ok(new { assessmentId, attempts, total = attempts.Count });
    }
    catch (InvalidOperationException)
    {
        return Results.Problem(title: "Identity database is not configured", statusCode: 503);
    }
}).RequireAuthorization();

app.MapPost("/api/v1/learning/enrollments/{enrollmentId:guid}/academies/{academyId}/courses/{courseId}/assessments/{assessmentId}/attempts", async (
    Guid enrollmentId, string academyId, string courseId, string assessmentId,
    SubmitAssessmentRequest request, ClaimsPrincipal principal, CourseContentStore content,
    AssessmentGradingService grader, IdentityStore identity, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var courseJson = await content.ReadCourseAsync(academyId, courseId, ct);
    if (courseJson is null) return Results.NotFound(new { code = "published_course_not_found" });
    if (!LearningContentLookup.ContainsAssessment(courseJson, assessmentId))
        return Results.NotFound(new { code = "published_assessment_not_found" });
    var (grade, error) = await grader.GradeCourseAssessmentAsync(
        academyId, courseId, assessmentId, request.Answers, ct);
    if (error is not null)
        return error is "course_not_found" or "assessment_not_found" or "course_not_published" or "assessment_not_published"
            ? Results.NotFound(new { code = error })
            : Results.BadRequest(new { code = error });
    try
    {
        var attemptId = await identity.RecordAssessmentAttemptAsync(
            userId.Value, enrollmentId, academyId, courseId, assessmentId, grade!, ct);
        await identity.RecordAuditEventAsync(userId, academyId, "assessment.course_submitted", "assessment_attempt",
            attemptId.ToString(), new JsonObject { ["assessmentId"] = assessmentId, ["passed"] = grade!.Passed }, ct);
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
    }
    catch (AssessmentAttemptLimitExceededException)
    {
        return Results.Conflict(new { code = "max_attempts_reached" });
    }
    catch (InvalidOperationException)
    {
        return Results.Forbid();
    }
}).RequireAuthorization();

app.MapPost("/api/v1/learning/enrollments/{enrollmentId:guid}/academies/{academyId}/courses/{courseId}/levels/{levelId}/assessments/{assessmentId}/attempts", async (
    Guid enrollmentId, string academyId, string courseId, string levelId, string assessmentId,
    SubmitAssessmentRequest request, ClaimsPrincipal principal, CourseContentStore content,
    AssessmentGradingService grader, IdentityStore identity, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var courseJson = await content.ReadCourseAsync(academyId, courseId, ct);
    if (courseJson is null) return Results.NotFound(new { code = "published_course_not_found" });
    if (!LearningContentLookup.ContainsLevel(courseJson, levelId))
        return Results.NotFound(new { code = "published_level_not_found" });
    var levelJson = await content.ReadLevelAsync(academyId, courseId, levelId, ct);
    if (levelJson is null) return Results.NotFound(new { code = "published_level_not_found" });
    if (!LearningContentLookup.ContainsAssessment(levelJson, assessmentId))
        return Results.NotFound(new { code = "published_assessment_not_found" });
    var (grade, error) = await grader.GradeLevelAssessmentAsync(
        academyId, courseId, levelId, assessmentId, request.Answers, ct);
    if (error is not null)
        return error is "level_not_found" or "assessment_not_found" or "level_not_published" or "assessment_not_published"
            ? Results.NotFound(new { code = error })
            : Results.BadRequest(new { code = error });
    try
    {
        var attemptId = await identity.RecordAssessmentAttemptAsync(
            userId.Value, enrollmentId, academyId, courseId, assessmentId, grade!, ct);
        await identity.RecordAuditEventAsync(userId, academyId, "assessment.submitted", "assessment_attempt",
            attemptId.ToString(), new JsonObject { ["assessmentId"] = assessmentId, ["passed"] = grade!.Passed }, ct);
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
    }
    catch (AssessmentAttemptLimitExceededException)
    {
        return Results.Conflict(new { code = "max_attempts_reached" });
    }
    catch (InvalidOperationException)
    {
        return Results.Forbid();
    }
}).RequireAuthorization();

// Public documents contain catalogue metadata only. Private lesson assets and all
// authoring, learner and institution operations must be protected by authorization.
app.MapGet("/api/v1/catalog/courses", async (CourseContentStore store, CancellationToken ct) =>
{
    try
    {
        var json = await store.ReadCatalogAsync(ct, includeDrafts: isDevelopment);
        return json is null
            ? Results.NotFound(new { code = "catalog_not_seeded" })
            : Results.Content(json, "application/json; charset=utf-8");
    }
    catch (System.Text.Json.JsonException)
    {
        return Results.Problem(title: "Catalogue document is invalid", statusCode: StatusCodes.Status500InternalServerError);
    }
});

app.MapGet("/api/v1/academies/{academyId}/courses/{courseId}", async (
    string academyId, string courseId, CourseContentStore store, CancellationToken ct) =>
{
    try
    {
        var json = await store.ReadCourseAsync(academyId, courseId, ct, includeDrafts: isDevelopment);
        return json is null
            ? Results.NotFound(new { code = "course_not_found" })
            : Results.Content(json, "application/json; charset=utf-8");
    }
    catch (System.Text.Json.JsonException)
    {
        return Results.Problem(title: "Course document is invalid", statusCode: StatusCodes.Status500InternalServerError);
    }
});

app.MapGet("/api/v1/academies/{academyId}/courses/{courseId}/levels/{levelId}", async (
    string academyId, string courseId, string levelId, CourseContentStore store, CancellationToken ct) =>
{
    try
    {
        var json = await store.ReadLevelAsync(academyId, courseId, levelId, ct, includeDrafts: isDevelopment);
        return json is null
            ? Results.NotFound(new { code = "level_not_found" })
            : Results.Content(json, "application/json; charset=utf-8");
    }
    catch (System.Text.Json.JsonException)
    {
        return Results.Problem(title: "Level document is invalid", statusCode: StatusCodes.Status500InternalServerError);
    }
});



app.MapPost("/api/v1/admin/academies", async (
    CreateAcademyRequest request, IdentityStore store, ContentAuthoringStore content,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    var error = await store.CreateAcademyAsync(request.Id, request.Title, request.Stage, request.RegistrationMode, ct);
    if (error is not null)
        return error switch
        {
            "academy_already_exists" => Results.Conflict(new { code = error }),
            "database_unavailable" => Results.Problem(title: "Identity database is not configured", statusCode: 503),
            _ => Results.BadRequest(new { code = error })
        };
    var contentResult = await content.CreateAcademyAsync(request.Id, request.Title, request.Stage, request.RegistrationMode, ct);
    if (!contentResult.Success)
        return Results.Problem(title: contentResult.Error ?? "Unable to create academy catalogue entry", statusCode: 500);
    await store.RecordAuditEventAsync(ActorId(principal), request.Id, "academy.created", "academy", request.Id, null, ct);
    return Results.Created($"/api/v1/admin/academies/{request.Id}", new
    {
        id = request.Id,
        title = request.Title,
        status = "active"
    });
}).RequireAuthorization("SuperAdmin");


app.MapPost("/api/v1/admin/users", async (
    CreateAcademyUserRequest request, IdentityStore store, ClaimsPrincipal principal, CancellationToken ct) =>
{
    var (user, error) = await store.CreateUserForAcademyAsync(
        request.Email, request.Password, request.AcademyId, request.Role, request.Status ?? "active", ct);
    if (error is not null)
        return error switch
        {
            "email_already_registered" => Results.Conflict(new { code = error }),
            "academy_not_found" => Results.NotFound(new { code = error }),
            "database_unavailable" => Results.Problem(title: "Identity database is not configured", statusCode: 503),
            "password_policy" => Results.BadRequest(new { code = error, minimumLength = 12 }),
            _ => Results.BadRequest(new { code = error })
        };
    await store.RecordAuditEventAsync(ActorId(principal), request.AcademyId, "academy.user_created",
        "user", user!.Id.ToString(), new JsonObject { ["role"] = request.Role, ["status"] = request.Status ?? "active" }, ct);
    return Results.Created($"/api/v1/admin/academies/{request.AcademyId}/members/{user!.Id}", new
    {
        id = user.Id,
        email = user.Email,
        globalRole = user.Role,
        academyRole = request.Role,
        membershipStatus = request.Status ?? "active"
    });
}).RequireAuthorization("SuperAdmin");

app.MapPut("/api/v1/admin/academies/{academyId}/members", async (
    string academyId, AcademyMembershipRequest request, IdentityStore store, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, store, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var error = await store.AddMembershipAsync(
        academyId, request.Email, request.Role, request.Status ?? "active", ct);
    if (error is not null)
        return error switch
        {
            "academy_or_user_not_found" => Results.NotFound(new { code = error }),
            "database_unavailable" => Results.Problem(title: "Identity database is not configured", statusCode: 503),
            "last_active_academy_admin" => Results.Conflict(new
            {
                code = error,
                message = "لا يمكن تعليق أو تغيير دور آخر مدير نشط في الأكاديمية. عيّن مديراً نشطاً آخر أولاً."
            }),
            _ => Results.BadRequest(new { code = error })
        };
    await store.RecordAuditEventAsync(ActorId(principal), academyId, "academy.member_assigned", "membership", request.Email,
        new JsonObject { ["role"] = request.Role, ["status"] = request.Status ?? "active" }, ct);
    return Results.Ok(new { academyId, email = request.Email, role = request.Role, status = request.Status ?? "active" });
}).RequireAuthorization();

app.MapGet("/api/v1/admin/academies/{academyId}/members", async (
    string academyId, IdentityStore store, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, store, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    return Results.Ok(await store.ListMembershipsAsync(academyId, ct));
}).RequireAuthorization();


app.MapPost("/api/v1/admin/academies/{academyId}/courses", async (
    string academyId, JsonObject course, ContentAuthoringStore content,
    IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var result = await content.CreateCourseAsync(academyId, course, ct);
    if (!result.Success) return ToWriteResult(result);
    var createdCourseId = result.Document?["id"]?.ToString() ?? "unknown";
    await identity.RecordAuditEventAsync(ActorId(principal), academyId, "course.created", "course",
        createdCourseId, null, ct);
    return Results.Created($"/api/v1/academies/{academyId}/courses/{createdCourseId}", result.Document);
}).RequireAuthorization();

app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels", async (
    string academyId, string courseId, CreateLevelRequest request, ContentAuthoringStore content,
    IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var result = await content.CreateLevelAsync(
        academyId, courseId, request.Level, request.ExpectedCourseVersion, ct);
    if (!result.Success) return ToWriteResult(result);
    var createdLevelId = result.Document?["id"]?.ToString() ?? "unknown";
    await identity.RecordAuditEventAsync(ActorId(principal), academyId, "level.created", "level",
        createdLevelId, null, ct);
    return Results.Created(
        $"/api/v1/academies/{academyId}/courses/{courseId}/levels/{createdLevelId}",
        result.Document);
}).RequireAuthorization();




app.MapGet("/api/v1/academies/{academyId}/admin/catalog/courses", async (
    string academyId, CourseContentStore content, IdentityStore identity,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin", "instructor"], ct))
        return Results.Forbid();
    IReadOnlyCollection<string>? assignedCourseIds = null;
    if (!principal.IsInRole("super_admin")
        && !await identity.HasAcademyRoleAsync(ActorId(principal)!.Value, academyId, ["academy_admin"], ct))
        assignedCourseIds = await identity.GetAssignedCourseIdsAsync(ActorId(principal)!.Value, academyId, ct);
    var json = await content.ReadAcademyCatalogAsync(academyId, ct, assignedCourseIds);
    return json is null
        ? Results.NotFound(new { code = "academy_catalog_not_found" })
        : Results.Content(json, "application/json; charset=utf-8");
}).RequireAuthorization();

app.MapGet("/api/v1/admin/catalog/courses", async (
    CourseContentStore content, CancellationToken ct) =>
{
    var json = await content.ReadCatalogAsync(ct, includeDrafts: true);
    return json is null
        ? Results.NotFound(new { code = "catalog_not_seeded" })
        : Results.Content(json, "application/json; charset=utf-8");
}).RequireAuthorization("SuperAdmin");

app.MapGet("/api/v1/admin/academies/{academyId}/courses/{courseId}", async (
    string academyId, string courseId, ContentAuthoringStore content, IdentityStore identity,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanAccessCourseAsync(principal, identity, academyId, courseId, ct))
        return Results.Forbid();
    var json = await content.ReadCourseForEditingAsync(academyId, courseId, ct);
    return json is null ? Results.NotFound(new { code = "course_not_found" })
        : Results.Content(json, "application/json; charset=utf-8");
}).RequireAuthorization();

app.MapGet("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}", async (
    string academyId, string courseId, string levelId, ContentAuthoringStore content,
    IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanAccessCourseAsync(principal, identity, academyId, courseId, ct))
        return Results.Forbid();
    var json = await content.ReadLevelForEditingAsync(academyId, courseId, levelId, ct);
    return json is null ? Results.NotFound(new { code = "level_not_found" })
        : Results.Content(json, "application/json; charset=utf-8");
}).RequireAuthorization();




app.MapGet("/api/v1/instructor/academies/{academyId}/courses/{courseId}/assessment-progress", async (
    string academyId, string courseId, IdentityStore identity,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is unavailable", statusCode: 503);
    var instructorId = ActorId(principal);
    if (instructorId is null) return Results.Unauthorized();
    if (!await identity.IsInstructorAssignedAsync(instructorId.Value, academyId, courseId, ct))
        return Results.Forbid();
    var assessments = await identity.ListCourseAssessmentProgressAsync(
        instructorId.Value, academyId, courseId, canManageAcademy: false, cancellationToken: ct);
    return Results.Ok(assessments);
}).RequireAuthorization();

app.MapGet("/api/v1/admin/academies/{academyId}/courses/{courseId}/assessment-progress", async (
    string academyId, string courseId, IdentityStore identity,
    ContentAuthoringStore content, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is unavailable", statusCode: 503);
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    if (await content.ReadCourseForEditingAsync(academyId, courseId, ct) is null)
        return Results.NotFound(new { code = "course_not_found" });
    var adminId = ActorId(principal);
    if (adminId is null && !principal.IsInRole("super_admin"))
        return Results.Unauthorized();
    var assessments = await identity.ListCourseAssessmentProgressAsync(
        adminId ?? Guid.Empty, academyId, courseId, canManageAcademy: true, cancellationToken: ct);
    return Results.Ok(assessments);
}).RequireAuthorization();

app.MapGet("/api/v1/instructor/academies/{academyId}/courses/{courseId}/level-progress", async (
    string academyId, string courseId, IdentityStore identity,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is unavailable", statusCode: 503);
    var instructorId = ActorId(principal);
    if (instructorId is null) return Results.Unauthorized();
    if (!await identity.IsInstructorAssignedAsync(instructorId.Value, academyId, courseId, ct))
        return Results.Forbid();
    var levels = await identity.ListCourseLevelProgressAsync(
        instructorId.Value, academyId, courseId, canManageAcademy: false, cancellationToken: ct);
    return Results.Ok(levels);
}).RequireAuthorization();

app.MapGet("/api/v1/admin/academies/{academyId}/courses/{courseId}/level-progress", async (
    string academyId, string courseId, IdentityStore identity,
    ContentAuthoringStore content, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is unavailable", statusCode: 503);
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    if (await content.ReadCourseForEditingAsync(academyId, courseId, ct) is null)
        return Results.NotFound(new { code = "course_not_found" });
    var adminId = ActorId(principal);
    if (adminId is null && !principal.IsInRole("super_admin"))
        return Results.Unauthorized();
    var levels = await identity.ListCourseLevelProgressAsync(
        adminId ?? Guid.Empty, academyId, courseId, canManageAcademy: true, cancellationToken: ct);
    return Results.Ok(levels);
}).RequireAuthorization();

app.MapGet("/api/v1/instructor/academies/{academyId}/courses/{courseId}/learners", async (
    string academyId, string courseId, IdentityStore identity,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is unavailable", statusCode: 503);
    var instructorId = ActorId(principal);
    if (instructorId is null) return Results.Unauthorized();
    if (!await identity.IsInstructorAssignedAsync(instructorId.Value, academyId, courseId, ct))
        return Results.Forbid();

    var learners = await identity.ListCourseLearnerProgressAsync(
        instructorId.Value, academyId, courseId, canManageAcademy: false, cancellationToken: ct);
    return Results.Ok(learners.Select(learner => new
    {
        enrollmentId = learner.EnrollmentId,
        studentId = learner.UserId,
        email = learner.Email,
        enrollmentStatus = learner.EnrollmentStatus,
        enrolledAt = learner.EnrolledAt,
        trackedLessons = learner.TrackedLessons,
        completedLessons = learner.CompletedLessons,
        averageProgressPercent = learner.AverageProgressPercent,
        lastActivityAt = learner.LastActivityAt,
        assessmentAttempts = learner.AssessmentAttempts,
        averageAssessmentScore = learner.AverageAssessmentScore,
        hasIssuedCertificate = learner.HasIssuedCertificate
    }));
}).RequireAuthorization();

app.MapGet("/api/v1/admin/academies/{academyId}/courses/{courseId}/learners", async (
    string academyId, string courseId, IdentityStore identity,
    ContentAuthoringStore content, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is unavailable", statusCode: 503);
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    if (await content.ReadCourseForEditingAsync(academyId, courseId, ct) is null)
        return Results.NotFound(new { code = "course_not_found" });

    var adminId = ActorId(principal);
    if (adminId is null && !principal.IsInRole("super_admin"))
        return Results.Unauthorized();
    var learners = await identity.ListCourseLearnerProgressAsync(
        adminId ?? Guid.Empty, academyId, courseId, canManageAcademy: true, cancellationToken: ct);
    return Results.Ok(learners.Select(learner => new
    {
        enrollmentId = learner.EnrollmentId,
        studentId = learner.UserId,
        email = learner.Email,
        enrollmentStatus = learner.EnrollmentStatus,
        enrolledAt = learner.EnrolledAt,
        trackedLessons = learner.TrackedLessons,
        completedLessons = learner.CompletedLessons,
        averageProgressPercent = learner.AverageProgressPercent,
        lastActivityAt = learner.LastActivityAt,
        assessmentAttempts = learner.AssessmentAttempts,
        averageAssessmentScore = learner.AverageAssessmentScore,
        hasIssuedCertificate = learner.HasIssuedCertificate
    }));
}).RequireAuthorization();

app.MapGet("/api/v1/admin/academies/{academyId}/courses/{courseId}/instructors", async (
    string academyId, string courseId, ContentAuthoringStore content,
    IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is unavailable", statusCode: 503);
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    if (await content.ReadCourseForEditingAsync(academyId, courseId, ct) is null)
        return Results.NotFound(new { code = "course_not_found" });
    var assignments = await identity.ListCourseInstructorsAsync(academyId, courseId, ct);
    return Results.Ok(assignments.Select(item => new
    {
        email = item.Email,
        assignedAt = item.AssignedAt
    }));
}).RequireAuthorization();

app.MapPut("/api/v1/admin/academies/{academyId}/courses/{courseId}/instructors", async (
    string academyId, string courseId, CourseInstructorRequest request,
    ContentAuthoringStore content, IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    if (string.IsNullOrWhiteSpace(request.Email))
        return Results.BadRequest(new { code = "instructor_email_required" });
    if (await content.ReadCourseForEditingAsync(academyId, courseId, ct) is null)
        return Results.NotFound(new { code = "course_not_found" });
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    var error = await identity.AssignCourseInstructorAsync(academyId, courseId, request.Email, actorId.Value, ct);
    if (error is not null)
        return error == "active_instructor_membership_required"
            ? Results.BadRequest(new { code = error })
            : Results.Problem(title: "Instructor assignment failed", statusCode: 503);
    await identity.RecordAuditEventAsync(actorId, academyId, "course.instructor_assigned", "course", courseId,
        new JsonObject { ["email"] = request.Email }, ct);
    return Results.Ok(new { academyId, courseId, instructor = request.Email, status = "active" });
}).RequireAuthorization();

app.MapDelete("/api/v1/admin/academies/{academyId}/courses/{courseId}/instructors/{email}", async (
    string academyId, string courseId, string email,
    ContentAuthoringStore content, IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    if (string.IsNullOrWhiteSpace(email))
        return Results.BadRequest(new { code = "instructor_email_required" });
    if (await content.ReadCourseForEditingAsync(academyId, courseId, ct) is null)
        return Results.NotFound(new { code = "course_not_found" });
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    var error = await identity.UnassignCourseInstructorAsync(academyId, courseId, email, ct);
    if (error is not null)
        return error switch
        {
            "course_instructor_assignment_not_found" => Results.NotFound(new { code = error }),
            _ => Results.Problem(title: "Instructor unassignment failed", statusCode: 503)
        };
    await identity.RecordAuditEventAsync(actorId, academyId, "course.instructor_unassigned", "course", courseId,
        new JsonObject { ["email"] = email }, ct);
    return Results.Ok(new { academyId, courseId, instructor = email, status = "unassigned" });
}).RequireAuthorization();

app.MapPut("/api/v1/admin/academies/{academyId}/courses/{courseId}", async (
    string academyId, string courseId, UpdateDocumentRequest request,
    ContentAuthoringStore store, IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var result = await store.UpdateCourseAsync(
        academyId, courseId, request.Document, request.ExpectedVersion, ct);
    if (result.Success)
        await identity.RecordAuditEventAsync(ActorId(principal), academyId, "course.updated", "course", courseId, null, ct);
    return ToWriteResult(result);
}).RequireAuthorization();

app.MapPut("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}", async (
    string academyId, string courseId, string levelId, UpdateDocumentRequest request,
    ContentAuthoringStore store, IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanEditContentWithoutPublishingAsync(
            principal, identity, store, academyId, courseId, request.Document, ct))
        return Results.Forbid();
    var result = await store.UpdateLevelAsync(
        academyId, courseId, levelId, request.Document, request.ExpectedVersion, ct);
    if (result.Success)
        await identity.RecordAuditEventAsync(ActorId(principal), academyId, "level.updated", "level", levelId, null, ct);
    return ToWriteResult(result);
}).RequireAuthorization();

app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/lessons", async (
    string academyId, string courseId, string levelId, AddLessonRequest request,
    ContentAuthoringStore store, IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanEditContentWithoutPublishingAsync(
            principal, identity, store, academyId, courseId, request.Lesson, ct))
        return Results.Forbid();
    var result = await store.AddLessonAsync(academyId, courseId, levelId, request, ct);
    if (result.Success)
        await identity.RecordAuditEventAsync(ActorId(principal), academyId, "lesson.created", "lesson",
            request.Lesson["id"]?.ToString() ?? "unknown", new JsonObject { ["placement"] = request.Placement }, ct);
    return ToWriteResult(result);
}).RequireAuthorization();

app.MapPut("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/lessons/{lessonId}", async (
    string academyId, string courseId, string levelId, string lessonId,
    UpdateDocumentRequest request, ContentAuthoringStore store, IdentityStore identity,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanEditContentWithoutPublishingAsync(
            principal, identity, store, academyId, courseId, request.Document, ct))
        return Results.Forbid();
    var result = await store.UpdateLessonAsync(
        academyId, courseId, levelId, lessonId, request.Document, request.ExpectedVersion, ct);
    if (result.Success)
        await identity.RecordAuditEventAsync(ActorId(principal), academyId, "lesson.updated", "lesson", lessonId, null, ct);
    return ToWriteResult(result);
}).RequireAuthorization();

app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/assessments", async (
    string academyId, string courseId, string levelId,
    UpdateDocumentRequest request, ContentAuthoringStore store, IdentityStore identity,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanEditContentWithoutPublishingAsync(
            principal, identity, store, academyId, courseId, request.Document, ct))
        return Results.Forbid();
    var result = await store.AddAssessmentAsync(
        academyId, courseId, levelId, request.Document, request.ExpectedVersion, ct);
    if (result.Success)
        await identity.RecordAuditEventAsync(ActorId(principal), academyId, "assessment.created", "assessment",
            request.Document["id"]?.ToString() ?? string.Empty, null, ct);
    return ToWriteResult(result);
}).RequireAuthorization();

app.MapPut("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/assessments/{assessmentId}", async (
    string academyId, string courseId, string levelId, string assessmentId,
    UpdateDocumentRequest request, ContentAuthoringStore store, IdentityStore identity,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanEditContentWithoutPublishingAsync(
            principal, identity, store, academyId, courseId, request.Document, ct))
        return Results.Forbid();
    var result = await store.UpdateAssessmentAsync(
        academyId, courseId, levelId, assessmentId, request.Document, request.ExpectedVersion, ct);
    if (result.Success)
        await identity.RecordAuditEventAsync(ActorId(principal), academyId, "assessment.updated", "assessment", assessmentId, null, ct);
    return ToWriteResult(result);
}).RequireAuthorization();


app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/approve", async (
    string academyId, string courseId, string levelId, ContentAuthoringStore content,
    IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();

    var result = await content.ApproveLevelAsync(academyId, courseId, levelId, ct);
    if (!result.Success) return ToWriteResult(result);
    await identity.RecordAuditEventAsync(ActorId(principal), academyId, "level.approved", "level", levelId,
        new JsonObject { ["courseId"] = courseId }, ct);
    return Results.Ok(result.Document);
}).RequireAuthorization();

app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/publish", async (
    string academyId, string courseId, ContentAuthoringStore content,
    IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();

    var result = await content.PublishCourseAsync(academyId, courseId, ct);
    if (!result.Success) return ToWriteResult(result);
    await identity.RecordAuditEventAsync(ActorId(principal), academyId, "course.published", "course", courseId,
        new JsonObject { ["visibility"] = "public" }, ct);
    return Results.Ok(result.Document);
}).RequireAuthorization();


app.MapGet("/api/v1/admin/academies/{academyId}/courses/{courseId}/price", async (
    string academyId, string courseId, string currency, string? country,
    IdentityStore identity, MarketplacePricingStore pricing, ClaimsPrincipal principal,
    CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    if (!System.Text.RegularExpressions.Regex.IsMatch(currency ?? "", "^[A-Za-z]{3}$"))
        return Results.BadRequest(new { code = "invalid_currency" });
    if (country is not null && !System.Text.RegularExpressions.Regex.IsMatch(country, "^[A-Za-z]{2}$"))
        return Results.BadRequest(new { code = "invalid_country" });
    if (!pricing.IsAvailable) return Results.Problem(title: "Database unavailable", statusCode: 503);
    try
    {
        var price = await pricing.GetCurrentPriceAsync(
            academyId, courseId, currency.ToUpperInvariant(), country?.ToUpperInvariant(), ct);
        return price is null ? Results.NotFound(new { code = "course_price_not_found" }) : Results.Ok(price);
    }
    catch (InvalidOperationException)
    {
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    }
}).RequireAuthorization();

app.MapPut("/api/v1/admin/academies/{academyId}/courses/{courseId}/price", async (
    string academyId, string courseId, SetCoursePriceRequest request,
    IdentityStore identity, ContentAuthoringStore content, MarketplacePricingStore pricing,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    if (await content.ReadCourseForEditingAsync(academyId, courseId, ct) is null)
        return Results.NotFound(new { code = "course_not_found" });
    var currency = request.CurrencyCode?.Trim().ToUpperInvariant() ?? "";
    var country = request.CountryCode?.Trim().ToUpperInvariant();
    if (!System.Text.RegularExpressions.Regex.IsMatch(currency, "^[A-Z]{3}$"))
        return Results.BadRequest(new { code = "invalid_currency" });
    if (country is not null && !System.Text.RegularExpressions.Regex.IsMatch(country, "^[A-Z]{2}$"))
        return Results.BadRequest(new { code = "invalid_country" });
    if (request.AmountMinor <= 0)
        return Results.BadRequest(new { code = "invalid_amount" });
    var reason = request.Reason?.Trim() ?? "";
    if (reason.Length is < 3 or > 500)
        return Results.BadRequest(new { code = "price_change_reason_required" });
    if (!pricing.IsAvailable) return Results.Problem(title: "Database unavailable", statusCode: 503);
    try
    {
        var price = await pricing.SetCurrentPriceAsync(
            academyId, courseId, currency, request.AmountMinor, country, actorId.Value, reason, ct);
        await identity.RecordAuditEventAsync(actorId, academyId, "course.price.updated", "course",
            courseId, new JsonObject
            {
                ["currencyCode"] = currency,
                ["amountMinor"] = request.AmountMinor,
                ["countryCode"] = country,
                ["reason"] = reason
            }, ct);
        return Results.Ok(price);
    }
    catch (InvalidOperationException)
    {
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    }
}).RequireAuthorization();


app.MapGet("/api/v1/admin/marketplace/payments", async (
    MarketplaceRefundStore refunds, CancellationToken ct) =>
{
    if (!refunds.IsAvailable)
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    try
    {
        return Results.Ok(new { payments = await refunds.ListRecentPaymentsAsync(ct) });
    }
    catch (InvalidOperationException)
    {
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    }
}).RequireAuthorization("SuperAdmin");


app.MapPost("/api/v1/admin/marketplace/payments/{paymentId:guid}/refunds", async (
    Guid paymentId, RecordMarketplaceRefundRequest request, ClaimsPrincipal principal,
    MarketplaceRefundStore refunds, IdentityStore identity, CancellationToken ct) =>
{
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    var providerReference = request.ProviderRefundReference?.Trim() ?? "";
    var reason = request.Reason?.Trim() ?? "";
    var idempotencyKey = request.IdempotencyKey?.Trim() ?? "";
    if (request.AmountMinor <= 0)
        return Results.BadRequest(new { code = "invalid_refund_amount" });
    if (providerReference.Length is < 4 or > 200 || providerReference.Any(char.IsControl))
        return Results.BadRequest(new { code = "invalid_provider_refund_reference" });
    if (reason.Length is < 5 or > 1000 || reason.Any(char.IsControl))
        return Results.BadRequest(new { code = "invalid_refund_reason" });
    if (idempotencyKey.Length is < 12 or > 128 || idempotencyKey.Any(char.IsControl))
        return Results.BadRequest(new { code = "invalid_idempotency_key" });
    if (!refunds.IsAvailable)
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    var (result, error) = await refunds.RecordRefundAsync(
        paymentId, request.AmountMinor, providerReference, reason, idempotencyKey, actorId.Value, ct);
    if (error == "payment_not_found") return Results.NotFound(new { code = error });
    if (error is "invalid_refund_amount" or "refund_exceeds_remaining_amount"
        or "payment_not_refundable" or "creator_payout_allocation_requires_manual_settlement"
        or "multiple_commission_entries_require_manual_settlement"
        or "creator_workspace_not_found"
        or "commission_refund_invariant_failed" or "refund_reference_or_idempotency_conflict")
        return Results.Conflict(new { code = error });
    if (error is not null)
        return Results.Problem(title: "Refund could not be recorded", statusCode: 503);
    await identity.RecordAuditEventAsync(actorId, null, "marketplace.payment.refund_recorded",
        "payment_transaction", paymentId.ToString("D"), new JsonObject
        {
            ["refundId"] = result!.RefundId.ToString("D"),
            ["amountMinor"] = result.AmountMinor,
            ["cumulativeRefundedMinor"] = result.CumulativeRefundedMinor,
            ["currencyCode"] = result.CurrencyCode,
            ["fullyRefunded"] = result.FullyRefunded,
            ["providerRefundReference"] = providerReference
        }, ct);
    return Results.Created($"/api/v1/admin/marketplace/refunds/{result!.RefundId:D}", result);
}).RequireAuthorization("SuperAdmin");


app.MapGet("/api/v1/admin/commission-rules", async (
    MarketplaceCommissionRulesStore rules, CancellationToken ct) =>
{
    if (!rules.IsAvailable) return Results.Problem(title: "Database unavailable", statusCode: 503);
    try
    {
        return Results.Ok(new { rules = await rules.ListAsync(ct) });
    }
    catch (InvalidOperationException)
    {
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    }
}).RequireAuthorization("SuperAdmin");

app.MapPost("/api/v1/admin/commission-rules", async (
    CreateCommissionRuleRequest request, ClaimsPrincipal principal,
    MarketplaceCommissionRulesStore rules, IdentityStore identity, CancellationToken ct) =>
{
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    var productType = request.ProductType?.Trim().ToLowerInvariant() ?? "";
    if (productType is not ("course" or "subscription" or "live_session" or "digital_resource"))
        return Results.BadRequest(new { code = "invalid_product_type" });
    if (request.CommissionBasisPoints is < 0 or > 10000)
        return Results.BadRequest(new { code = "commission_basis_points_out_of_range" });
    if (request.CreatorProfileId == Guid.Empty)
        return Results.BadRequest(new { code = "invalid_creator_profile_id" });
    var effectiveFrom = request.EffectiveFrom ?? DateTimeOffset.UtcNow;
    if (effectiveFrom < DateTimeOffset.UtcNow.AddMinutes(-1))
        return Results.BadRequest(new { code = "effective_from_must_not_be_in_past" });
    if (!rules.IsAvailable) return Results.Problem(title: "Database unavailable", statusCode: 503);
    try
    {
        var (rule, error) = await rules.CreateAsync(
            request.CreatorProfileId, null, productType, request.CommissionBasisPoints,
            effectiveFrom, actorId.Value, ct);
        if (error == "future_rule_conflict" || error == "creator_profile_not_active")
            return Results.Conflict(new { code = error });
        if (error is not null)
            return Results.Problem(title: "Could not create commission rule", statusCode: 503);
        await identity.RecordAuditEventAsync(actorId, null, "marketplace.commission_rule.created",
            "commission_rule", rule!.Id.ToString("D"), new JsonObject
            {
                ["creatorProfileId"] = rule.CreatorProfileId?.ToString("D"),
                ["productType"] = rule.ProductType,
                ["commissionBasisPoints"] = rule.CommissionBasisPoints,
                ["effectiveFrom"] = rule.EffectiveFrom
            }, ct);
        return Results.Created($"/api/v1/admin/commission-rules/{rule!.Id:D}", rule);
    }
    catch (InvalidOperationException)
    {
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    }
}).RequireAuthorization("SuperAdmin");

app.MapDelete("/api/v1/admin/commission-rules/{ruleId:guid}", async (
    Guid ruleId, ClaimsPrincipal principal, MarketplaceCommissionRulesStore rules,
    IdentityStore identity, CancellationToken ct) =>
{
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    if (!rules.IsAvailable) return Results.Problem(title: "Database unavailable", statusCode: 503);
    var error = await rules.DeactivateAsync(ruleId, ct);
    if (error == "rule_not_active") return Results.NotFound(new { code = error });
    if (error is not null) return Results.Problem(title: "Could not deactivate commission rule", statusCode: 503);
    await identity.RecordAuditEventAsync(actorId, null, "marketplace.commission_rule.deactivated",
        "commission_rule", ruleId.ToString("D"), null, ct);
    return Results.Ok(new { ruleId, status = "deactivated" });
}).RequireAuthorization("SuperAdmin");


static string LocalizedCatalogText(JsonElement course, string propertyName, string locale)
{
    if (!course.TryGetProperty(propertyName, out var value)) return string.Empty;
    if (value.ValueKind == JsonValueKind.String) return value.GetString() ?? string.Empty;
    if (value.ValueKind != JsonValueKind.Object) return string.Empty;

    foreach (var language in new[] { locale, "en", "ar" }.Distinct(StringComparer.Ordinal))
        if (value.TryGetProperty(language, out var localized)
            && localized.ValueKind == JsonValueKind.String
            && !string.IsNullOrWhiteSpace(localized.GetString()))
            return localized.GetString()!.Trim();

    return value.EnumerateObject()
        .Select(item => item.Value.ValueKind == JsonValueKind.String ? item.Value.GetString() : null)
        .FirstOrDefault(text => !string.IsNullOrWhiteSpace(text))?.Trim() ?? string.Empty;
}

static Guid? ActorId(ClaimsPrincipal principal) =>
    Guid.TryParse(principal.FindFirstValue(ClaimTypes.NameIdentifier), out var id) ? id : null;

static async Task<bool> CanManageAcademyAsync(
    ClaimsPrincipal principal, IdentityStore store, string academyId,
    string[] allowedRoles, CancellationToken cancellationToken)
{
    if (principal.IsInRole("super_admin")) return true;
    var userId = ActorId(principal);
    return userId is not null
        && await store.HasAcademyRoleAsync(userId.Value, academyId, allowedRoles, cancellationToken);
}

static async Task<bool> CanAccessCourseAsync(
    ClaimsPrincipal principal, IdentityStore store, string academyId, string courseId,
    CancellationToken cancellationToken)
{
    if (principal.IsInRole("super_admin")) return true;
    var userId = ActorId(principal);
    if (userId is null) return false;
    if (await store.HasAcademyRoleAsync(userId.Value, academyId, ["academy_admin"], cancellationToken))
        return true;
    return await store.IsInstructorAssignedAsync(userId.Value, academyId, courseId, cancellationToken);
}

static async Task<bool> CanEditContentWithoutPublishingAsync(
    ClaimsPrincipal principal, IdentityStore store, ContentAuthoringStore authoring,
    string academyId, string courseId, JsonObject document, CancellationToken cancellationToken)
{
    if (!await CanAccessCourseAsync(principal, store, academyId, courseId, cancellationToken))
        return false;
    if (principal.IsInRole("super_admin")) return true;

    var userId = ActorId(principal);
    if (userId is null) return false;
    if (await store.HasAcademyRoleAsync(userId.Value, academyId, ["academy_admin"], cancellationToken))
        return true;

    // Never authorize from client-supplied status fields: an instructor could otherwise
    // downgrade a published document to "draft" in the request and bypass the review gate.
    var courseJson = await authoring.ReadCourseForEditingAsync(academyId, courseId, cancellationToken);
    if (courseJson is null) return false;
    try
    {
        using var course = JsonDocument.Parse(courseJson);
        var root = course.RootElement;
        var status = root.TryGetProperty("status", out var statusValue) && statusValue.ValueKind == JsonValueKind.String
            ? statusValue.GetString() : null;
        var visibility = root.TryGetProperty("visibility", out var visibilityValue) && visibilityValue.ValueKind == JsonValueKind.String
            ? visibilityValue.GetString() : null;
        var reviewStatus = root.TryGetProperty("provenance", out var provenance)
            && provenance.ValueKind == JsonValueKind.Object
            && provenance.TryGetProperty("reviewStatus", out var reviewValue)
            && reviewValue.ValueKind == JsonValueKind.String ? reviewValue.GetString() : null;
        return (status is "draft" or "review")
            && visibility == "private"
            && (reviewStatus is null or "needs_review" or "in_review");
    }
    catch (JsonException)
    {
        return false;
    }
}

static IResult ToWriteResult(ContentWriteResult result)
{
    if (result.Success) return Results.Ok(result.Document);
    return result.Error switch
    {
        "version_conflict" => Results.Conflict(new { code = result.Error, message = "أُجري تعديل أحدث على المحتوى. أعد تحميله ثم حاول مجدداً." }),
        "document_not_found" or "level_not_found" or "unit_not_found" or "lesson_not_found" or "assessment_not_found" or "anchor_not_found" => Results.NotFound(new { code = result.Error }),
        "lesson_id_exists" or "live_session_id_exists" => Results.Conflict(new { code = result.Error }),
        _ => Results.BadRequest(new { code = result.Error })
    };
}


app.MapGet("/api/v1/educator/categories", async (
    EducatorStore educators, CancellationToken ct) =>
{
    if (!educators.IsAvailable)
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    try
    {
        return Results.Ok(new { categories = await educators.ListActiveCategoriesAsync(ct) });
    }
    catch (InvalidOperationException)
    {
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    }
}).RequireAuthorization();

app.MapGet("/api/v1/educator/profile", async (
    ClaimsPrincipal principal, EducatorStore educators, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!educators.IsAvailable)
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    try
    {
        var profile = await educators.GetProfileAsync(userId.Value, ct);
        var categories = await educators.ListActiveCategoriesAsync(ct);
        var credentials = await educators.ListCredentialsAsync(userId.Value, ct);
        var affiliations = await educators.ListAffiliationsAsync(userId.Value, ct);
        return Results.Ok(new { profile, categories, credentials, affiliations });
    }
    catch (InvalidOperationException)
    {
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    }
}).RequireAuthorization();

app.MapPut("/api/v1/educator/profile", async (
    EducatorProfileRequest request, ClaimsPrincipal principal,
    EducatorStore educators, IdentityStore identity, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!educators.IsAvailable)
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    try
    {
        var (profile, error) = await educators.UpsertProfileAsync(
            userId.Value, request.DisplayName ?? "", request.Biography ?? "",
            request.CountryCode, request.TimeZone,
            request.Languages ?? [], request.TeachingModes ?? [],
            request.ExperienceYears, request.PublicProfile,
            request.Categories ?? [], ct);
        if (error is not null)
            return error switch
            {
                "invalid_category" or "invalid_country_code" or "invalid_experience_years"
                    or "invalid_display_name" or "biography_too_long"
                    => Results.BadRequest(new { code = error }),
                "user_not_found" => Results.NotFound(new { code = error }),
                _ => Results.Problem(title: "Could not save educator profile", statusCode: 503)
            };
        await identity.RecordAuditEventAsync(userId, null, "educator.profile.updated",
            "educator_profile", userId.Value.ToString("D"), null, ct);
        return Results.Ok(profile);
    }
    catch (InvalidOperationException)
    {
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    }
}).RequireAuthorization();

app.MapPost("/api/v1/educator/profile/submit", async (
    ClaimsPrincipal principal, EducatorStore educators, IdentityStore identity, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!educators.IsAvailable)
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    var error = await educators.SubmitForReviewAsync(userId.Value, ct);
    if (error == "profile_not_found_or_invalid_state")
        return Results.Conflict(new { code = error });
    if (error is not null)
        return Results.Problem(title: "Could not submit educator profile", statusCode: 503);
    await identity.RecordAuditEventAsync(userId, null, "educator.profile.submitted",
        "educator_profile", userId.Value.ToString("D"), null, ct);
    return Results.Ok(new { status = "submitted" });
}).RequireAuthorization();



app.MapGet("/api/v1/creator/workspace", async (
    ClaimsPrincipal principal, CreatorWorkspaceStore workspaces, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!workspaces.IsAvailable)
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    var workspace = await workspaces.GetByUserIdAsync(userId.Value, ct);
    return workspace is null ? Results.NotFound(new { code = "creator_workspace_not_found" })
        : Results.Ok(workspace);
}).RequireAuthorization();

app.MapPost("/api/v1/creator/workspace", async (
    CreateCreatorWorkspaceRequest request, ClaimsPrincipal principal,
    CreatorWorkspaceStore workspaces, IdentityStore identity, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!workspaces.IsAvailable)
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    var (workspace, error) = await workspaces.CreateWorkspaceAsync(
        userId.Value, request.PublicSlug ?? "", request.CreatorTypes ?? [], ct);
    if (error is not null)
        return error switch
        {
            "educator_profile_required" => Results.Conflict(new { code = error, message = "أنشئ ملف المدرّس واحفظه أولاً." }),
            "workspace_already_exists" or "slug_or_workspace_conflict" => Results.Conflict(new { code = error }),
            "invalid_slug" or "invalid_slug_format" or "at_least_one_creator_type_required"
                => Results.BadRequest(new { code = error }),
            _ => Results.Problem(title: "Could not create creator workspace", statusCode: 503)
        };
    await identity.RecordAuditEventAsync(userId, null, "creator.workspace.created",
        "creator_workspace", workspace!.Id.ToString("D"), new JsonObject
        {
            ["publicSlug"] = workspace.PublicSlug,
            ["creatorTypes"] = JsonSerializer.SerializeToNode(workspace.CreatorTypes)
        }, ct);
    return Results.Created($"/api/v1/creator/workspace", workspace);
}).RequireAuthorization();



app.MapGet("/api/v1/creator/channels", async (
    ClaimsPrincipal principal, CreatorWorkspaceStore workspaces, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!workspaces.IsAvailable)
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    return Results.Ok(new { channels = await workspaces.ListChannelsAsync(userId.Value, ct) });
}).RequireAuthorization();

app.MapPost("/api/v1/creator/channels", async (
    CreateCreatorChannelRequest request, ClaimsPrincipal principal,
    CreatorWorkspaceStore workspaces, IdentityStore identity, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!workspaces.IsAvailable)
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    var (channel, error) = await workspaces.LinkYouTubeChannelAsync(
        userId.Value, request.ExternalChannelId ?? "", request.ChannelTitle ?? "",
        request.ChannelUrl ?? "", ct);
    if (error is not null)
        return error switch
        {
            "workspace_required" => Results.Conflict(new { code = error }),
            "channel_already_linked" => Results.Conflict(new { code = error }),
            "invalid_channel_id" or "invalid_channel_title" or "invalid_channel_url"
                => Results.BadRequest(new { code = error }),
            _ => Results.Problem(title: "Could not link creator channel", statusCode: 503)
        };
    await identity.RecordAuditEventAsync(userId, null, "creator.channel.linked",
        "creator_external_channel", channel!.Id.ToString("D"), new JsonObject
        {
            ["provider"] = channel.Provider,
            ["externalChannelId"] = channel.ExternalChannelId
        }, ct);
    return Results.Created($"/api/v1/creator/channels/{channel!.Id:D}", channel);
}).RequireAuthorization();



app.MapGet("/api/v1/admin/creator-workspaces", async (
    CreatorWorkspaceStore workspaces, CancellationToken ct) =>
{
    if (!workspaces.IsAvailable)
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    return Results.Ok(new { workspaces = await workspaces.ListPendingAsync(ct) });
}).RequireAuthorization("SuperAdmin");

app.MapPost("/api/v1/admin/creator-workspaces/{workspaceId:guid}/review", async (
    Guid workspaceId, ReviewCreatorWorkspaceRequest request,
    ClaimsPrincipal principal, CreatorWorkspaceStore workspaces,
    IdentityStore identity, CancellationToken ct) =>
{
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    if (request.Status is not ("active" or "closed"))
        return Results.BadRequest(new { code = "invalid_review_status" });
    if (!workspaces.IsAvailable)
        return Results.Problem(title: "Database unavailable", statusCode: 503);
    var error = await workspaces.UpdateStatusAsync(workspaceId, actorId.Value, request.Status, true, ct);
    if (error == "workspace_not_found") return Results.NotFound(new { code = error });
    if (error is not null) return Results.Conflict(new { code = error });
    await identity.RecordAuditEventAsync(actorId, null, "creator.workspace.reviewed",
        "creator_workspace", workspaceId.ToString("D"), new JsonObject
        {
            ["status"] = request.Status,
            ["reviewNote"] = request.ReviewNote
        }, ct);
    return Results.Ok(new { workspaceId, status = request.Status });
}).RequireAuthorization("SuperAdmin");


app.Run();

public sealed record UpdateDocumentRequest(JsonObject Document, int ExpectedVersion);


public sealed record RegisterRequest(string Email, string Password, string AcademyId);
public sealed record LoginRequest(string Email, string Password);

public sealed record CreateAcademyRequest(string Id, JsonObject Title, string Stage, string RegistrationMode);
public sealed record AcademyMembershipRequest(string Email, string Role, string? Status);

public sealed record CreateLevelRequest(JsonObject Level, int ExpectedCourseVersion);

public sealed record CreateAcademyUserRequest(string Email, string Password, string AcademyId, string Role, string? Status);

public sealed record ChangePasswordRequest(string CurrentPassword, string NewPassword);

public sealed record CreateEnrollmentRequest(string AcademyId, string CourseId);
public sealed record LearningRecommendationInput(string Goal, string[]? Interests, string? LearnerLevel, string? Locale);
public sealed record SaveProgressRequest(
    string AcademyId, string CourseId, string LevelId, string LessonId,
    string State, decimal ProgressPercent, int LastPositionSeconds);
public sealed record SubmitAssessmentRequest(Dictionary<string, string[]> Answers);

public sealed record CourseInstructorRequest(string Email);
public sealed record AddLiveSessionRequest(JsonObject Session, int ExpectedVersion);

public sealed record CreateCreatorPayoutRequest(string CurrencyCode, long AmountMinor, string PayoutProvider, string DestinationReference);
public sealed record ReviewCreatorPayoutRequest(string Status, string? ProviderPayoutReference, string? ReviewNote);\n\npublic sealed record CreateCommissionRuleRequest(Guid? CreatorProfileId, string ProductType, int CommissionBasisPoints, DateTimeOffset? EffectiveFrom);
public sealed record RecordMarketplaceRefundRequest(long AmountMinor, string ProviderRefundReference, string Reason, string IdempotencyKey);

public sealed record SetCoursePriceRequest(string CurrencyCode, long AmountMinor, string? CountryCode, string Reason);

public sealed record CreateCourseOrderRequest(string AcademyId, string CourseId, string CurrencyCode, string? CountryCode, string IdempotencyKey);

public sealed record SubmitManualPaymentRequest(string ProviderKey, string? PayerReference, string? EvidenceReference, string? LearnerNote);
public sealed record ReviewManualPaymentRequest(bool Approve, string? ReviewNote);

public sealed record EducatorProfileRequest(string? DisplayName, string? Biography, string? CountryCode, string? TimeZone, string[]? Languages, string[]? TeachingModes, short? ExperienceYears, bool PublicProfile, string[]? Categories);

public sealed record CreateCreatorWorkspaceRequest(string? PublicSlug, string[]? CreatorTypes);

public sealed record CreateCreatorChannelRequest(string? ExternalChannelId, string? ChannelTitle, string? ChannelUrl);

public sealed record ReviewCreatorWorkspaceRequest(string Status, string? ReviewNote);
