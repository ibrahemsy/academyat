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
builder.Services.AddSingleton<ContentAuthoringStore>();
builder.Services.AddSingleton<AssessmentGradingService>();
builder.Services.AddSingleton<PrivateMediaStore>();
builder.Services.AddSingleton<AuthTokenService>();
builder.Services.AddMarketplaceBilling();
builder.Services.AddSingleton<CreatorLearningCollectionsStore>();
builder.Services.AddSingleton<CreatorCourseStore>();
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
app.UseHttpsRedirection();
app.UseCors("ClientApps");
app.UseAuthentication();
app.UseRateLimiter();
app.UseAuthorization();

var identityStore = app.Services.GetRequiredService<IdentityStore>();
await identityStore.InitializeAsync(app.Configuration);

app.MapHealthChecks("/health/live");

// Independent educator profiles, affiliations, and creator workspaces.
app.MapEducatorCreatorEndpoints();
app.MapMarketplaceBillingEndpoints();
app.MapCreatorLearningCollectionsEndpoints();
app.MapCreatorCourseEndpoints();

app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/media", async (
    string academyId, string courseId, HttpRequest request,
    ClaimsPrincipal principal, IdentityStore identity, ContentAuthoringStore authoring,
    PrivateMediaStore media, CancellationToken ct) =>
{
    if (!await CanAccessCourseAsync(principal, identity, academyId, courseId, ct))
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
    var validPdf = kind == "pdf" && extension == ".pdf"        && file.ContentType == "application/pdf";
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
    if (!await CanAccessCourseAsync(principal, identity, academyId, courseId, ct))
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
    if (!await CanAccessCourseAsync(principal, identity, academyId, courseId, ct))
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
    {        await media.DeleteAsync(stored.StorageKey);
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