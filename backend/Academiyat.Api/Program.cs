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
builder.Services.AddHttpClient(nameof(EmailDeliveryService), client =>
    client.Timeout = TimeSpan.FromSeconds(10));
builder.Services.AddTransient<EmailDeliveryService>();
builder.Services.AddSingleton<IdentityStore>();
builder.Services.AddSingleton<ContentAuthoringStore>();
builder.Services.AddSingleton<AssessmentGradingService>();
builder.Services.AddSingleton<PrivateMediaStore>();
builder.Services.AddSingleton<AuthTokenService>();
builder.Services.AddMarketplaceBilling();
builder.Services.AddSingleton<PlatformSubscriptionStore>();
builder.Services.AddHostedService<PlatformSubscriptionExpiryWorker>();
builder.Services.AddSingleton<PlatformSubscriptionAdminStore>();
builder.Services.AddSingleton<CreatorLearningCollectionsStore>();
builder.Services.AddSingleton<CreatorCourseStore>();
builder.Services.AddSingleton<CreatorReferralStore>();
builder.Services.AddSingleton<EducatorAffiliationManagementStore>();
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
                var subject = context.Principal?.FindFirstValue(ClaimTypes.NameIdentifier);
                var tokenId = context.Principal?.FindFirstValue("jti");
                if (!Guid.TryParse(subject, out var userId)
                    || !Guid.TryParse(tokenId, out var accessTokenId))
                {
                    context.Fail("Access token session identity is invalid.");
                    return;
                }

                var identityStore = context.HttpContext.RequestServices
                    .GetRequiredService<IdentityStore>();
                if (!await identityStore.IsAccessTokenActiveAsync(
                    userId, accessTokenId, context.HttpContext.RequestAborted))
                    context.Fail("Access token session has been revoked or expired.");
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
    options.AddPolicy("creator-referral-management", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            context.User.FindFirstValue(ClaimTypes.NameIdentifier)
                ?? context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 5,
                Window = TimeSpan.FromHours(1),
                QueueLimit = 0,
                AutoReplenishment = true
            }));
    options.AddPolicy("referral-attribution", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            context.User.FindFirstValue(ClaimTypes.NameIdentifier)
                ?? context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 10,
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
app.MapEducatorAffiliationManagementEndpoints();
app.MapMarketplaceBillingEndpoints();
app.MapPlatformSubscriptionEndpoints();
app.MapPlatformSubscriptionAdminEndpoints();
app.MapCreatorLearningCollectionsEndpoints();
app.MapCreatorCourseEndpoints();
app.MapCreatorReferralEndpoints();

app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/media", async (
    string academyId, string courseId, HttpRequest request,
    ClaimsPrincipal principal, IdentityStore identity, ContentAuthoringStore authoring,
    PrivateMediaStore media, ILogger<Program> logger, CancellationToken ct) =>
{
    if (!await CanEditCourseWithoutPublishingAsync(
            principal, identity, authoring, academyId, courseId, ct))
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
    var validImage = kind == "image"
        && (((extension is ".jpg" or ".jpeg") && file.ContentType == "image/jpeg")
            || (extension == ".png" && file.ContentType == "image/png")
            || (extension == ".webp" && file.ContentType == "image/webp"));
    if (!validVideo && !validPdf && !validImage)
        return Results.BadRequest(new { code = "unsupported_media_type" });
    var maximumBytes = validVideo ? 2L * 1024 * 1024 * 1024
        : validImage ? 20L * 1024 * 1024 : 50L * 1024 * 1024;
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
            validVideo ? "video/" + (extension == ".mp4" ? "mp4" : "webm")
                : validImage ? ((extension is ".jpg" or ".jpeg") ? "image/jpeg" : "image/" + extension.TrimStart('.'))
                : "application/pdf",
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

    try
    {
        await identity.RecordAuditEventAsync(userId, academyId, "media.uploaded", "media_asset",
            assetId.ToString(), new JsonObject { ["kind"] = kind, ["courseId"] = courseId, ["placement"] = "course" }, ct);
    }
    catch (Exception exception) when (exception is not OperationCanceledException)
    {
        logger.LogWarning(exception, "Could not record course media upload audit event for {AcademyId}/{CourseId}/{AssetId}.",
            academyId, courseId, assetId);
    }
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
    ILogger<Program> logger, CancellationToken ct) =>
{
    if (!await CanEditContentWithoutPublishingAsync(
            principal, identity, authoring, academyId, courseId, levelId, ct))
        return Results.Forbid();
    var result = await authoring.AddLiveSessionAsync(
        academyId, courseId, levelId, request.Session, request.ExpectedVersion, ct);
    if (result.Success)
    {
        try
        {
            await identity.RecordAuditEventAsync(ActorId(principal), academyId, "live_session.created",
                "live_session", request.Session["id"]?.ToString() ?? "unknown",
                new JsonObject { ["courseId"] = courseId, ["levelId"] = levelId, ["provider"] = "google_meet" }, ct);
        }
        catch (Exception exception) when (exception is not OperationCanceledException)
        {
            logger.LogWarning(exception,
                "Could not record live-session creation audit event for {AcademyId}/{CourseId}/{LevelId}.",
                academyId, courseId, levelId);
        }
    }
    return ToWriteResult(result);
}).RequireAuthorization();

app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/media", async (
    string academyId, string courseId, string levelId, HttpRequest request,
    ClaimsPrincipal principal, IdentityStore identity, ContentAuthoringStore authoring,
    PrivateMediaStore media, CancellationToken ct) =>
{
    if (!await CanEditContentWithoutPublishingAsync(
            principal, identity, authoring, academyId, courseId, levelId, ct))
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
    var validImage = kind == "image"
        && (((extension is ".jpg" or ".jpeg") && file.ContentType == "image/jpeg")
            || (extension == ".png" && file.ContentType == "image/png")
            || (extension == ".webp" && file.ContentType == "image/webp"));
    if (!validVideo && !validPdf && !validImage)
        return Results.BadRequest(new { code = "unsupported_media_type" });
    var maximumBytes = validVideo ? 2L * 1024 * 1024 * 1024
        : validImage ? 20L * 1024 * 1024 : 50L * 1024 * 1024;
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
            validVideo ? "video/" + (extension == ".mp4" ? "mp4" : "webm")
                : validImage ? ((extension is ".jpg" or ".jpeg") ? "image/jpeg" : "image/" + extension.TrimStart('.'))
                : "application/pdf",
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

    try
    {
        await identity.RecordAuditEventAsync(userId, academyId, "media.uploaded", "media_asset",
            assetId.ToString(), new JsonObject { ["kind"] = kind, ["courseId"] = courseId, ["levelId"] = levelId }, ct);
    }
    catch (Exception exception) when (exception is not OperationCanceledException)
    {
        logger.LogWarning(exception,
            "Could not record level media upload audit event for {AcademyId}/{CourseId}/{LevelId}/{AssetId}.",
            academyId, courseId, levelId, assetId);
    }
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

app.MapGet("/api/v1/health/ready", async (
    IdentityStore store, CancellationToken ct) =>
{
    var databaseReady = await store.CheckDatabaseReadyAsync(ct);
    var response = new
    {
        status = databaseReady ? "ready" : "not_ready",
        service = "academiyat-api",
        database = databaseReady ? "reachable" : "unavailable",
        version = "v1"
    };
    return databaseReady
        ? Results.Ok(response)
        : Results.Json(response, statusCode: StatusCodes.Status503ServiceUnavailable);
});


app.MapPost("/api/v1/auth/register", async (
    RegisterRequest request,
    IdentityStore store,
    AuthTokenService tokens,
    IConfiguration configuration,
    EmailDeliveryService emailDelivery,
    ILogger<Program> logger,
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
    try
    {
        await store.RecordAuditEventAsync(user!.Id, request.AcademyId, "student.registered", "membership",
            user.Id.ToString(), new JsonObject { ["status"] = membershipStatus }, ct);
    }
    catch (Exception exception) when (exception is not OperationCanceledException)
    {
        logger.LogWarning(exception,
            "Could not record student registration audit event for {AcademyId}/{UserId}.",
            request.AcademyId, user.Id);
    }
    var verificationEmailSent = false;
    if (!user.EmailConfirmed && emailDelivery.IsConfigured)
    {
        var (recipient, verificationToken) = await store.CreateAccountActionTokenAsync(
            user.Email, "email_verification", ct);
        if (recipient is not null && verificationToken is not null)
            verificationEmailSent = await SendAccountEmailAsync(emailDelivery, recipient,
                "تأكيد البريد الإلكتروني - الأكاديمية العالمية للتعليم",
                "email-verification", verificationToken, ct);
    }
    if (configuration.GetValue("Auth:RequireEmailConfirmation", false) && !user.EmailConfirmed)
    {
        // Registration and academy membership are already committed. Do not
        // report a 503 that encourages a retry which can only hit
        // email_already_registered; the verification-request endpoint can
        // safely issue another message when delivery becomes available.
        return Results.Accepted(value: new {
            code = "email_confirmation_required",
            membershipStatus,
            verificationEmailSent,
            message = verificationEmailSent
                ? "تم إنشاء الحساب. تحقق من بريدك الإلكتروني لتفعيل الحساب."
                : "تم إنشاء الحساب، لكن تعذر إرسال رسالة التحقق حالياً. أعد طلب رسالة التحقق لاحقاً."
        });
    }
    var accessTokenId = Guid.NewGuid();
    var accessToken = tokens.Create(user, accessTokenId);
    var refreshToken = await store.CreateRefreshTokenAsync(user.Id, accessTokenId, ct);
    return Results.Ok(new
    {
        accessToken,
        refreshToken,
        tokenType = "Bearer",
        expiresIn = 1800,
        refreshExpiresIn = 2592000,
        membershipStatus,
        user = new { id = user.Id, email = user.Email, role = user.Role }
    });
}).RequireRateLimiting("auth");

app.MapPost("/api/v1/auth/login", async (
    LoginRequest request,
    IdentityStore store,
    AuthTokenService tokens,
    IConfiguration configuration,
    ILogger<Program> logger,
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
    if (configuration.GetValue("Auth:RequireEmailConfirmation", false)
        && !user!.EmailConfirmed)
        return Results.Problem(title: "Email confirmation is required", statusCode: 403);
    try
    {
        await store.RecordAuditEventAsync(
            user!.Id, null, "account.login_succeeded", "user", user.Id.ToString(),
            new JsonObject { ["authentication"] = "password" }, ct);
    }
    catch (Exception exception) when (exception is not OperationCanceledException)
    {
        logger.LogWarning(exception,
            "Could not record successful-login audit event for user {UserId}.", user!.Id);
    }
    var accessTokenId = Guid.NewGuid();
    var accessToken = tokens.Create(user, accessTokenId);
    var refreshToken = await store.CreateRefreshTokenAsync(user.Id, accessTokenId, ct);
    return Results.Ok(new
    {
        accessToken,
        refreshToken,
        tokenType = "Bearer",
        expiresIn = 1800,
        refreshExpiresIn = 2592000,
        user = new { id = user.Id, email = user.Email, role = user.Role }
    });
}).RequireRateLimiting("auth");



app.MapPost("/api/v1/auth/refresh", async (
    RefreshTokenRequest request, IdentityStore store, AuthTokenService tokens,
    ILogger<Program> logger, CancellationToken ct) =>
{
    var accessTokenId = Guid.NewGuid();
    var (user, refreshToken, reuseDetectedUserId) = await store.RotateRefreshTokenAsync(
        request.RefreshToken, accessTokenId, ct);
    if (reuseDetectedUserId is Guid compromisedUserId)
    {
        try
        {
            await store.RecordAuditEventAsync(
                compromisedUserId, null, "account.refresh_token_reuse_detected",
                "user", compromisedUserId.ToString(), null, ct);
        }
        catch (Exception exception) when (exception is not OperationCanceledException)
        {
            logger.LogWarning(exception, "Could not record refresh-token reuse for user {UserId}.",
                compromisedUserId);
        }
        return Results.Unauthorized();
    }
    if (user is null || refreshToken is null) return Results.Unauthorized();
    var accessToken = tokens.Create(user, accessTokenId);
    // Refresh-token rotation is already committed at this point. Audit logging
    // must not prevent the caller from receiving the replacement token: doing
    // so would strand the client with a token that has already been consumed.
    try
    {
        await store.RecordAuditEventAsync(
            user.Id, null, "account.token_refreshed", "user", user.Id.ToString(), null, ct);
    }
    catch (Exception exception) when (exception is not OperationCanceledException)
    {
        logger.LogWarning(exception,
            "Could not record refresh-token rotation for user {UserId}.", user.Id);
    }
    return Results.Ok(new
    {
        accessToken,
        refreshToken,
        tokenType = "Bearer",
        expiresIn = 1800,
        refreshExpiresIn = 2592000,
        user = new { id = user.Id, email = user.Email, role = user.Role }
    });
}).RequireRateLimiting("auth");

app.MapPost("/api/v1/auth/email-verification/request", async (
    EmailAddressRequest request, IdentityStore store, EmailDeliveryService emailDelivery,
    IConfiguration configuration, CancellationToken ct) =>
{
    if (!emailDelivery.IsConfigured)
        return Results.Problem(title: "Email delivery is not configured", statusCode: 503);
    if (!string.IsNullOrWhiteSpace(request.Email))
    {
        var (recipient, token) = await store.CreateAccountActionTokenAsync(
            request.Email, "email_verification", ct);
        if (recipient is not null && token is not null)
            await SendAccountEmailAsync(emailDelivery, recipient,
                "تأكيد البريد الإلكتروني - الأكاديمية العالمية للتعليم",
                "email-verification", token, ct);
    }
    return Results.Accepted(value: new { message = "إذا كان الحساب يحتاج إلى تأكيد، فسيتم إرسال رسالة إلى البريد المسجل." });
}).RequireRateLimiting("auth");

app.MapPost("/api/v1/auth/email-verification/confirm", async (
    AccountTokenRequest request, IdentityStore store, CancellationToken ct) =>
{
    if (!await store.ConfirmEmailAsync(request.Token, ct))
        return Results.BadRequest(new { code = "invalid_or_expired_token" });
    return Results.Ok(new { emailConfirmed = true });
}).RequireRateLimiting("auth");

app.MapPost("/api/v1/auth/password/forgot", async (
    EmailAddressRequest request, IdentityStore store, EmailDeliveryService emailDelivery,
    IConfiguration configuration, CancellationToken ct) =>
{
    if (!emailDelivery.IsConfigured)
        return Results.Problem(title: "Email delivery is not configured", statusCode: 503);
    if (!string.IsNullOrWhiteSpace(request.Email))
    {
        var (recipient, token) = await store.CreateAccountActionTokenAsync(
            request.Email, "password_reset", ct);
        if (recipient is not null && token is not null)
            await SendAccountEmailAsync(emailDelivery, recipient,
                "إعادة تعيين كلمة المرور - الأكاديمية العالمية للتعليم",
                "password-reset", token, ct);
    }
    return Results.Accepted(value: new { message = "إذا كان البريد مرتبطاً بحساب، فستصلك رسالة لإعادة تعيين كلمة المرور." });
}).RequireRateLimiting("auth");

app.MapPost("/api/v1/auth/password/reset", async (
    PasswordResetRequest request, IdentityStore store, CancellationToken ct) =>
{
    var error = await store.ResetPasswordWithTokenAsync(request.Token, request.NewPassword, ct);
    if (error is not null)
        return error == "password_policy"
            ? Results.BadRequest(new { code = error, minimumLength = 12 })
            : error == "database_unavailable"
                ? Results.Problem(title: "Identity database is unavailable", statusCode: 503)
                : Results.BadRequest(new { code = error });
    return Results.Ok(new { passwordChanged = true, sessionsRevoked = true });
}).RequireRateLimiting("auth");

app.MapPost("/api/v1/auth/change-password", async (
    ChangePasswordRequest request, ClaimsPrincipal principal, IdentityStore store,
    AuthTokenService tokens, ILogger<Program> logger, CancellationToken ct) =>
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
    await store.RevokeAllRefreshTokensAsync(userId.Value, ct);
    var user = await store.FindByIdAsync(userId.Value, ct);
    if (user is null) return Results.Unauthorized();
    var accessTokenId = Guid.NewGuid();
    var accessToken = tokens.Create(user, accessTokenId);
    var replacementRefreshToken = await store.CreateRefreshTokenAsync(userId.Value, accessTokenId, ct);
    try
    {
        await store.RecordAuditEventAsync(
            userId, null, "account.password_changed", "user", userId.Value.ToString(), null, ct);
    }
    catch (Exception exception) when (exception is not OperationCanceledException)
    {
        logger.LogWarning(exception,
            "Could not record password-change audit event for user {UserId}.", userId);
    }
    return Results.Ok(new { accessToken, refreshToken = replacementRefreshToken });
}).RequireAuthorization();

app.MapPost("/api/v1/auth/logout", async (
    RefreshTokenRequest request, ClaimsPrincipal principal, IdentityStore store,
    ILogger<Program> logger, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    await store.RevokeRefreshTokenAsync(userId.Value, request.RefreshToken, ct);
    try
    {
        await store.RecordAuditEventAsync(
            userId, null, "account.logout", "user", userId.Value.ToString(), null, ct);
    }
    catch (Exception exception) when (exception is not OperationCanceledException)
    {
        logger.LogWarning(exception, "Could not record logout audit event for user {UserId}.", userId);
    }
    return Results.NoContent();
}).RequireAuthorization();


app.MapGet("/api/v1/auth/sessions", async (
    ClaimsPrincipal principal, IdentityStore store, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var currentAccessTokenId = principal.FindFirstValue("jti");
    var sessions = await store.ListActiveRefreshSessionsAsync(userId.Value, ct);
    return Results.Ok(sessions.Select(session => new
    {
        id = session.Id,
        createdAt = session.CreatedAt,
        expiresAt = session.ExpiresAt,
        isCurrent = string.Equals(
            session.AccessTokenId?.ToString(), currentAccessTokenId,
            StringComparison.OrdinalIgnoreCase)
    }));
}).RequireAuthorization();

app.MapDelete("/api/v1/auth/sessions/{sessionId:guid}", async (
    Guid sessionId, ClaimsPrincipal principal, IdentityStore store,
    ILogger<Program> logger, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!await store.RevokeRefreshSessionAsync(userId.Value, sessionId, ct))
        return Results.NotFound(new { code = "session_not_found" });
    try
    {
        await store.RecordAuditEventAsync(
            userId, null, "account.session_revoked", "auth_session", sessionId.ToString(), null, ct);
    }
    catch (Exception exception) when (exception is not OperationCanceledException)
    {
        logger.LogWarning(exception,
            "Could not record session-revocation audit event for user {UserId}.", userId);
    }
    return Results.NoContent();
}).RequireAuthorization();

app.MapPost("/api/v1/auth/sessions/revoke-others", async (
    RefreshTokenRequest request, ClaimsPrincipal principal, IdentityStore store,
    ILogger<Program> logger, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var revokedCount = await store.RevokeOtherRefreshSessionsAsync(
        userId.Value, request.RefreshToken, ct);
    if (revokedCount < 0) return Results.Unauthorized();
    try
    {
        await store.RecordAuditEventAsync(
            userId, null, "account.other_sessions_revoked", "auth_session", "other_sessions",
            new JsonObject { ["revokedCount"] = revokedCount }, ct);
    }
    catch (Exception exception) when (exception is not OperationCanceledException)
    {
        logger.LogWarning(exception,
            "Could not record other-session revocation audit event for user {UserId}.", userId);
    }
    return Results.Ok(new { revokedCount });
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


app.MapGet("/api/v1/admin/audit-events", async (
    ClaimsPrincipal principal, IdentityStore store, string? academyId,
    string? action, string? resourceType, string? actorEmail, DateTimeOffset? createdFrom, DateTimeOffset? createdTo,
    int page = 1, int pageSize = 50, CancellationToken ct = default) =>
{
    if (!store.IsAvailable)
        return Results.Problem(title: "Identity database is unavailable", statusCode: 503);
    if (page is < 1 or > 1_000_000 || pageSize is < 1 or > 100
        || (action is not null && (string.IsNullOrWhiteSpace(action) || action.Length > 100))
        || (resourceType is not null && (string.IsNullOrWhiteSpace(resourceType) || resourceType.Length > 80))
        || (actorEmail is not null && (string.IsNullOrWhiteSpace(actorEmail) || actorEmail.Length > 254))
        || (academyId is not null && (string.IsNullOrWhiteSpace(academyId) || academyId.Length > 128))
        || (createdFrom.HasValue && createdTo.HasValue && createdTo.Value <= createdFrom.Value)
        || (createdFrom.HasValue && createdTo.HasValue
            && createdTo.Value - createdFrom.Value > TimeSpan.FromDays(366)))
        return Results.BadRequest(new { code = "invalid_audit_query", maximumPageSize = 100 });

    if (!principal.IsInRole("super_admin"))
    {
        var actorId = ActorId(principal);
        if (actorId is null) return Results.Unauthorized();
        if (string.IsNullOrWhiteSpace(academyId)
            || !await store.HasAcademyRoleAsync(actorId.Value, academyId, ["academy_admin"], ct))
            return Results.Forbid();
    }

    var result = await store.ListAuditEventsAsync(academyId, action, resourceType, actorEmail, createdFrom, createdTo, page, pageSize, ct);
    return Results.Ok(new
    {
        page,
        pageSize,
        totalCount = result.TotalCount,
        items = result.Items.Select(item => new
        {
            id = item.Id,
            actorUserId = item.ActorUserId,
            actorEmail = item.ActorEmail,
            academyId = item.AcademyId,
            action = item.Action,
            resourceType = item.ResourceType,
            resourceId = item.ResourceId,
            metadataJson = item.MetadataJson,
            createdAt = item.CreatedAt
        })
    });
}).RequireAuthorization();

app.MapGet("/api/v1/admin/audit-events/export", async (
    ClaimsPrincipal principal, IdentityStore store, string? academyId,
    string? action, string? resourceType, string? actorEmail,
    DateTimeOffset? createdFrom, DateTimeOffset? createdTo,
    CancellationToken ct) =>
{
    if (!store.IsAvailable)
        return Results.Problem(title: "Identity database is unavailable", statusCode: 503);
    if ((action is not null && (string.IsNullOrWhiteSpace(action) || action.Length > 100))
        || (resourceType is not null && (string.IsNullOrWhiteSpace(resourceType) || resourceType.Length > 80))
        || (actorEmail is not null && (string.IsNullOrWhiteSpace(actorEmail) || actorEmail.Length > 254))
        || (academyId is not null && (string.IsNullOrWhiteSpace(academyId) || academyId.Length > 128))
        || (createdFrom.HasValue && createdTo.HasValue && createdTo.Value <= createdFrom.Value)
        || (createdFrom.HasValue && createdTo.HasValue
            && createdTo.Value - createdFrom.Value > TimeSpan.FromDays(366)))
        return Results.BadRequest(new { code = "invalid_audit_query" });

    if (!principal.IsInRole("super_admin"))
    {
        var actorId = ActorId(principal);
        if (actorId is null) return Results.Unauthorized();
        if (string.IsNullOrWhiteSpace(academyId)
            || !await store.HasAcademyRoleAsync(actorId.Value, academyId, ["academy_admin"], ct))
            return Results.Forbid();
    }

    const int maximumExportRows = 5000;
    const int exportPageSize = 100;
    var firstPage = await store.ListAuditEventsAsync(
        academyId, action, resourceType, actorEmail, createdFrom, createdTo,
        1, exportPageSize, ct);
    if (firstPage.TotalCount > maximumExportRows)
        return Results.Problem(
            title: "Audit export exceeds the row limit",
            detail: "Narrow the filters to export no more than 5,000 events.",
            statusCode: StatusCodes.Status413PayloadTooLarge);

    var rows = new List<AuditEventRecord>();
    var pageCount = (int)Math.Ceiling(firstPage.TotalCount / (double)exportPageSize);
    for (var page = 1; page <= pageCount; page++)
    {
        var result = page == 1
            ? firstPage
            : await store.ListAuditEventsAsync(
                academyId, action, resourceType, actorEmail, createdFrom, createdTo,
                page, exportPageSize, ct);
        rows.AddRange(result.Items);
    }

    return Results.File(
        AuditCsvFormatter.CreateUtf8File(rows),
        "text/csv; charset=utf-8",
        "academiyat-audit-events.csv");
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
    ClaimsPrincipal principal, IdentityStore identity, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is not configured", statusCode: 503);
    return Results.Ok(await identity.ListEnrollmentsAsync(userId.Value, ct));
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
    CourseContentStore content, ILogger<Program> logger, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var course = await content.ReadCourseAsync(request.AcademyId, request.CourseId, ct);
    if (course is null) return Results.NotFound(new { code = "published_course_not_found" });
    var (enrollmentId, error) = await identity.CreateEnrollmentAsync(
        userId.Value, request.AcademyId, request.CourseId, ct);
    if (error is not null)
        return error switch
        {
            "database_unavailable" => Results.Problem(title: "Identity database is not configured", statusCode: 503),
            _ => Results.Forbid()
        };
    try
    {
        await identity.RecordAuditEventAsync(userId, request.AcademyId, "course.enrolled", "enrollment",
            enrollmentId!.Value.ToString(), null, ct);
    }
    catch (Exception exception) when (exception is not OperationCanceledException)
    {
        logger.LogWarning(exception,
            "Could not record enrollment audit event for {AcademyId}/{EnrollmentId}.",
            request.AcademyId, enrollmentId);
    }
    return Results.Created($"/api/v1/learning/enrollments/{enrollmentId}", new
    {
        enrollmentId,
        academyId = request.AcademyId,
        courseId = request.CourseId,
        status = "active"
    });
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
    IdentityStore identity, CourseContentStore content, ILogger<Program> logger,
    CancellationToken ct) =>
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

    // Certificate issuance is already committed by IssueCertificateAsync.
    // Audit storage is secondary and must not turn a successful issuance into
    // an apparent failure that prompts clients to retry.
    try
    {
        await identity.RecordAuditEventAsync(
            userId.Value, academyId, "certificate.issued_or_retrieved", "certificate",
            certificate.Id.ToString(), new JsonObject
            {
                ["certificateNumber"] = certificate.CertificateNumber,
                ["courseId"] = courseId
            }, ct);
    }
    catch (Exception exception) when (exception is not OperationCanceledException)
    {
        logger.LogWarning(exception,
            "Could not record certificate issuance audit event for {AcademyId}/{CertificateId}.",
            academyId, certificate.Id);
    }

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
    if (!await identity.HasActiveEnrollmentAsync(
        userId.Value, enrollmentId, request.AcademyId, request.CourseId, ct))
        return Results.Forbid();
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


app.MapPost("/api/v1/learning/enrollments/{enrollmentId:guid}/academies/{academyId}/courses/{courseId}/assessments/{assessmentId}/attempts", async (
    Guid enrollmentId, string academyId, string courseId, string assessmentId,
    SubmitAssessmentRequest request, ClaimsPrincipal principal, CourseContentStore content,
    AssessmentGradingService grader, IdentityStore identity, ILogger<Program> logger, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is not configured", statusCode: 503);
    if (!await identity.HasActiveEnrollmentAsync(
        userId.Value, enrollmentId, academyId, courseId, ct))
        return Results.Forbid();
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
        try
        {
            await identity.RecordAuditEventAsync(userId, academyId, "assessment.course_submitted", "assessment_attempt",
                attemptId.ToString(), new JsonObject { ["assessmentId"] = assessmentId, ["passed"] = grade!.Passed }, ct);
        }
        catch (Exception exception) when (exception is not OperationCanceledException)
        {
            logger.LogWarning(exception,
                "Could not record course assessment audit event for {AcademyId}/{CourseId}/{AssessmentId}/{AttemptId}.",
                academyId, courseId, assessmentId, attemptId);
        }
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
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is not configured", statusCode: 503);
    if (!await identity.HasActiveEnrollmentAsync(
        userId.Value, enrollmentId, academyId, courseId, ct))
        return Results.Forbid();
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
        try
        {
            await identity.RecordAuditEventAsync(userId, academyId, "assessment.submitted", "assessment_attempt",
                attemptId.ToString(), new JsonObject { ["assessmentId"] = assessmentId, ["passed"] = grade!.Passed }, ct);
        }
        catch (Exception exception) when (exception is not OperationCanceledException)
        {
            logger.LogWarning(exception,
                "Could not record level assessment audit event for {AcademyId}/{CourseId}/{LevelId}/{AssessmentId}/{AttemptId}.",
                academyId, courseId, levelId, assessmentId, attemptId);
        }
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
    catch (InvalidOperationException)
    {
        return Results.Forbid();
    }
}).RequireAuthorization();




app.MapGet("/api/v1/learning/enrollments/{enrollmentId:guid}/assessments/{assessmentId}/attempts", async (
    Guid enrollmentId, string assessmentId, ClaimsPrincipal principal,
    IdentityStore identity, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (string.IsNullOrWhiteSpace(assessmentId) || assessmentId.Length > 80)
        return Results.BadRequest(new { code = "invalid_assessment_id" });
    var attempts = await identity.ListAssessmentAttemptsAsync(userId.Value, enrollmentId, assessmentId, ct);
    return attempts is null
        ? Results.NotFound(new { code = "active_enrollment_not_found" })
        : Results.Ok(new { assessmentId, attempts });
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
    ClaimsPrincipal principal, ILogger<Program> logger, CancellationToken ct) =>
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
    try
    {
        await store.RecordAuditEventAsync(
            ActorId(principal), request.Id, "academy.created", "academy", request.Id, null, ct);
    }
    catch (Exception exception) when (exception is not OperationCanceledException)
    {
        logger.LogWarning(exception,
            "Could not record academy-creation audit event for {AcademyId}.", request.Id);
    }
    return Results.Created($"/api/v1/admin/academies/{request.Id}", new
    {
        id = request.Id,
        title = request.Title,
        status = "active"
    });
}).RequireAuthorization("SuperAdmin");


app.MapPost("/api/v1/admin/users", async (
    CreateAcademyUserRequest request, IdentityStore store, ClaimsPrincipal principal,
    ILogger<Program> logger, CancellationToken ct) =>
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
    try
    {
        await store.RecordAuditEventAsync(ActorId(principal), request.AcademyId, "academy.user_created",
            "user", user!.Id.ToString(),
            new JsonObject { ["role"] = request.Role, ["status"] = request.Status ?? "active" }, ct);
    }
    catch (Exception exception) when (exception is not OperationCanceledException)
    {
        logger.LogWarning(exception,
            "Could not record academy-user creation audit event for {AcademyId}/{UserId}.",
            request.AcademyId, user!.Id);
    }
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
    if (!store.IsAvailable)
        return Results.Problem(title: "Identity database is unavailable", statusCode: 503);
    if (!await CanManageAcademyAsync(principal, store, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    try
    {
        var error = await store.AddMembershipAsync(
            academyId, request.Email, request.Role, request.Status ?? "active", ct, ActorId(principal));
        if (error == "already_current")
            return Results.Ok(new
            {
                academyId,
                email = request.Email,
                role = request.Role,
                status = request.Status ?? "active",
                result = "already_current"
            });
        if (error is not null)
            return error switch
            {
                "academy_or_user_not_found" => Results.NotFound(new { code = error }),
                "database_unavailable" => Results.Problem(title: "Identity database is unavailable", statusCode: 503),
                "last_active_academy_admin" => Results.Conflict(new
                {
                    code = error,
                    message = "لا يمكن تعليق أو تغيير دور آخر مدير نشط في الأكاديمية. عيّن مديراً نشطاً آخر أولاً."
                }),
                _ => Results.BadRequest(new { code = error })
            };
        return Results.Ok(new { academyId, email = request.Email, role = request.Role, status = request.Status ?? "active" });
    }
    catch (Exception ex) when (ex is Npgsql.NpgsqlException or TimeoutException)
    {
        return Results.Problem(
            title: "Academy membership update is temporarily unavailable", statusCode: 503);
    }
}).RequireAuthorization();

app.MapGet("/api/v1/admin/academies/{academyId}/members", async (
    string academyId, IdentityStore store, ClaimsPrincipal principal,
    string? search, string? role, string? status,
    int? page, int? pageSize, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, store, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var requestedPage = page ?? 1;
    var requestedPageSize = pageSize ?? 25;
    var validationError = IdentityStore.ValidateMembershipDirectoryQuery(
        search, role, status, requestedPage, requestedPageSize);
    if (validationError is not null)
        return Results.BadRequest(new { code = validationError });
    try
    {
        var (result, error) = await store.ListMembershipsAsync(
            academyId, search, role, status, requestedPage, requestedPageSize, ct);
        if (error is not null)
            return error switch
            {
                "database_unavailable" => Results.Problem(
                    title: "Identity database is unavailable", statusCode: 503),
                _ => Results.BadRequest(new { code = error })
            };
        return Results.Ok(result);
    }
    catch (Exception ex) when (ex is Npgsql.NpgsqlException or TimeoutException)
    {
        return Results.Problem(
            title: "Academy member directory is temporarily unavailable", statusCode: 503);
    }
}).RequireAuthorization();


app.MapGet("/api/v1/admin/academies/{academyId}/members/export", async (
    string academyId, IdentityStore store, ClaimsPrincipal principal, HttpContext httpContext,
    string? search, string? role, string? status, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, store, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var validationError = IdentityStore.ValidateMembershipDirectoryQuery(
        search, role, status, 1, 25);
    if (validationError is not null)
        return Results.BadRequest(new { code = validationError });
    try
    {
        var (result, error) = await store.ExportMembershipsAsync(
            academyId, search, role, status, ct);
        if (error is not null)
            return error == "database_unavailable"
                ? Results.Problem(title: "Identity database is unavailable", statusCode: 503)
                : Results.BadRequest(new { code = error });
        if (result is null)
            return Results.Problem(title: "Academy member export is unavailable", statusCode: 503);

        static string CsvCell(string value)
        {
            if (value.Length > 0 && value[0] is '=' or '+' or '-' or '@' or '\t' or '\r')
                value = "'" + value;
            return "\"" + value.Replace("\"", "\"\"") + "\"";
        }

        var csv = new StringBuilder();
        csv.Append("user_id,email,role,status,joined_at_utc\r\n");
        foreach (var item in result.Items)
        {
            csv.Append(CsvCell(item.UserId.ToString())).Append(',')
                .Append(CsvCell(item.Email)).Append(',')
                .Append(CsvCell(item.Role)).Append(',')
                .Append(CsvCell(item.Status)).Append(',')
                .Append(CsvCell(item.JoinedAt.ToUniversalTime().ToString("O")))
                .Append("\r\n");
        }
        httpContext.Response.Headers["X-Export-Truncated"] = result.Truncated ? "true" : "false";
        httpContext.Response.Headers["X-Export-Limit"] = "10000";
        var bytes = Encoding.UTF8.GetPreamble().Concat(Encoding.UTF8.GetBytes(csv.ToString())).ToArray();
        return Results.File(bytes, "text/csv; charset=utf-8", "academy-members.csv");
    }
    catch (Exception ex) when (ex is Npgsql.NpgsqlException or TimeoutException)
    {
        return Results.Problem(
            title: "Academy member export is temporarily unavailable", statusCode: 503);
    }
}).RequireAuthorization();

app.MapPost("/api/v1/admin/academies/{academyId}/courses", async (
    string academyId, JsonObject course, ContentAuthoringStore content,
    IdentityStore identity, ClaimsPrincipal principal, ILogger<Program> logger, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var result = await content.CreateCourseAsync(academyId, course, ct);
    if (!result.Success) return ToWriteResult(result);
    var createdCourseId = result.Document?["id"]?.ToString() ?? "unknown";
    try
    {
        await identity.RecordAuditEventAsync(ActorId(principal), academyId, "course.created", "course",
            createdCourseId, null, ct);
    }
    catch (Exception exception) when (exception is not OperationCanceledException)
    {
        logger.LogWarning(exception,
            "Could not record course creation audit event for {AcademyId}/{CourseId}.",
            academyId, createdCourseId);
    }
    return Results.Created($"/api/v1/academies/{academyId}/courses/{createdCourseId}", result.Document);
}).RequireAuthorization();

app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels", async (
    string academyId, string courseId, CreateLevelRequest request, ContentAuthoringStore content,
    IdentityStore identity, ClaimsPrincipal principal, ILogger<Program> logger, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var result = await content.CreateLevelAsync(
        academyId, courseId, request.Level, request.ExpectedCourseVersion, ct);
    if (!result.Success) return ToWriteResult(result);
    var createdLevelId = result.Document?["id"]?.ToString() ?? "unknown";
    try
    {
        await identity.RecordAuditEventAsync(ActorId(principal), academyId, "level.created", "level",
            createdLevelId, null, ct);
    }
    catch (Exception exception) when (exception is not OperationCanceledException)
    {
        logger.LogWarning(exception,
            "Could not record level creation audit event for {AcademyId}/{CourseId}/{LevelId}.",
            academyId, courseId, createdLevelId);
    }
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


app.MapGet("/api/v1/instructor/academies/{academyId}/courses/{courseId}/learners", async (
    string academyId, string courseId, IdentityStore identity,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is unavailable", statusCode: 503);
    var instructorId = ActorId(principal);
    if (instructorId is null) return Results.Unauthorized();
    try
    {
        if (!await identity.IsInstructorAssignedAsync(instructorId.Value, academyId, courseId, ct))
            return Results.Forbid();

        var learners = await identity.ListCourseLearnerProgressAsync(
            instructorId.Value, academyId, courseId, ct);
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
    }
    catch (Exception ex) when (ex is Npgsql.NpgsqlException or TimeoutException)
    {
        return Results.Problem(
            title: "Instructor learner progress is temporarily unavailable", statusCode: 503);
    }
}).RequireAuthorization();

app.MapGet("/api/v1/instructor/academies/{academyId}/courses/{courseId}/learners/{enrollmentId:guid}/assessment-attempts", async (
    string academyId, string courseId, Guid enrollmentId, IdentityStore identity,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is unavailable", statusCode: 503);
    var instructorId = ActorId(principal);
    if (instructorId is null) return Results.Unauthorized();
    if (!await identity.IsInstructorAssignedAsync(instructorId.Value, academyId, courseId, ct))
        return Results.Forbid();
    var attempts = await identity.ListInstructorAssessmentAttemptsAsync(
        instructorId.Value, academyId, courseId, enrollmentId, ct);
    return attempts is null
        ? Results.NotFound(new { code = "active_course_learner_not_found" })
        : Results.Ok(attempts);
}).RequireAuthorization();

app.MapGet("/api/v1/admin/academies/{academyId}/instructors/assignments", async (
    string academyId, IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is unavailable", statusCode: 503);
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    try
    {
        var instructors = await identity.ListAcademyInstructorAssignmentsAsync(academyId, ct);
        return Results.Ok(instructors.Select(item => new
        {
            userId = item.UserId,
            email = item.Email,
            membershipStatus = item.MembershipStatus,
            joinedAt = item.JoinedAt,
            assignedCourseIds = item.AssignedCourseIds,
            assignedCourseCount = item.AssignedCourseIds.Count
        }));
    }
    catch (Exception ex) when (ex is Npgsql.NpgsqlException or TimeoutException)
    {
        return Results.Problem(
            title: "Academy instructor assignment overview is temporarily unavailable",
            statusCode: 503);
    }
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
    try
    {
        var assignments = await identity.ListCourseInstructorsAsync(academyId, courseId, ct);
        return Results.Ok(assignments.Select(item => new
        {
            email = item.Email,
            assignedAt = item.AssignedAt,
            responsibility = item.Responsibility
        }));
    }
    catch (Exception ex) when (ex is Npgsql.NpgsqlException or TimeoutException)
    {
        return Results.Problem(title: "Course instructor assignments are temporarily unavailable", statusCode: 503);
    }
}).RequireAuthorization();

app.MapPut("/api/v1/admin/academies/{academyId}/courses/{courseId}/instructors", async (
    string academyId, string courseId, CourseInstructorRequest request,
    ContentAuthoringStore content, IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is unavailable", statusCode: 503);
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    if (string.IsNullOrWhiteSpace(request.Email))
        return Results.BadRequest(new { code = "instructor_email_required" });
    if (await content.ReadCourseForEditingAsync(academyId, courseId, ct) is null)
        return Results.NotFound(new { code = "course_not_found" });
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    string? error;
    try
    {
        error = await identity.AssignCourseInstructorAsync(academyId, courseId, request.Email, actorId.Value, ct,
            request.Responsibility ?? "lead_instructor");
    }
    catch (Exception ex) when (ex is Npgsql.NpgsqlException or TimeoutException)
    {
        return Results.Problem(title: "Instructor assignment is temporarily unavailable", statusCode: 503);
    }
    if (error == "already_assigned")
        return Results.Ok(new { academyId, courseId, instructor = request.Email, responsibility = request.Responsibility ?? "lead_instructor", status = "already_assigned" });
    if (error is not null)
        return error switch
        {
            "active_instructor_membership_required" or "invalid_instructor_responsibility"
                => Results.BadRequest(new { code = error }),
            "educator_responsibility_mismatch"
                => Results.Conflict(new { code = error }),
            _ => Results.Problem(title: "Instructor assignment failed", statusCode: 503)
        };
    return Results.Ok(new { academyId, courseId, instructor = request.Email, responsibility = request.Responsibility ?? "lead_instructor", status = "active" });
}).RequireAuthorization();

app.MapDelete("/api/v1/admin/academies/{academyId}/courses/{courseId}/instructors/{email}", async (
    string academyId, string courseId, string email,
    ContentAuthoringStore content, IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is unavailable", statusCode: 503);
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    if (string.IsNullOrWhiteSpace(email))
        return Results.BadRequest(new { code = "instructor_email_required" });
    if (await content.ReadCourseForEditingAsync(academyId, courseId, ct) is null)
        return Results.NotFound(new { code = "course_not_found" });
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    string? error;
    try
    {
        error = await identity.UnassignCourseInstructorAsync(academyId, courseId, email, actorId.Value, ct);
    }
    catch (Exception ex) when (ex is Npgsql.NpgsqlException or TimeoutException)
    {
        return Results.Problem(title: "Instructor unassignment is temporarily unavailable", statusCode: 503);
    }
    if (error == "course_instructor_assignment_not_found")
        return Results.Ok(new { academyId, courseId, instructor = email, status = "already_unassigned" });
    if (error is not null)
        return Results.Problem(title: "Instructor unassignment failed", statusCode: 503);
    return Results.Ok(new { academyId, courseId, instructor = email, status = "unassigned" });
}).RequireAuthorization();

app.MapPut("/api/v1/admin/academies/{academyId}/courses/{courseId}", async (
    string academyId, string courseId, UpdateDocumentRequest request,
    ContentAuthoringStore store, IdentityStore identity, ClaimsPrincipal principal,
    ILogger<Program> logger, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var result = await store.UpdateCourseAsync(
        academyId, courseId, request.Document, request.ExpectedVersion, ct);
    if (result.Success)
    {
        try
        {
            await identity.RecordAuditEventAsync(
                ActorId(principal), academyId, "course.updated", "course", courseId, null, ct);
        }
        catch (Exception exception) when (exception is not OperationCanceledException)
        {
            logger.LogWarning(exception, "Could not record course update audit event for {AcademyId}/{CourseId}.",
                academyId, courseId);
        }
    }
    return ToWriteResult(result);
}).RequireAuthorization();

app.MapPut("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}", async (
    string academyId, string courseId, string levelId, UpdateDocumentRequest request,
    ContentAuthoringStore store, IdentityStore identity, ClaimsPrincipal principal,
    ILogger<Program> logger, CancellationToken ct) =>
{
    if (!await CanEditContentWithoutPublishingAsync(
            principal, identity, store, academyId, courseId, levelId, ct))
        return Results.Forbid();
    var result = await store.UpdateLevelAsync(
        academyId, courseId, levelId, request.Document, request.ExpectedVersion, ct);
    if (result.Success)
    {
        try
        {
            await identity.RecordAuditEventAsync(
                ActorId(principal), academyId, "level.updated", "level", levelId, null, ct);
        }
        catch (Exception exception) when (exception is not OperationCanceledException)
        {
            logger.LogWarning(exception, "Could not record level update audit event for {AcademyId}/{CourseId}/{LevelId}.",
                academyId, courseId, levelId);
        }
    }
    return ToWriteResult(result);
}).RequireAuthorization();

app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/lessons", async (
    string academyId, string courseId, string levelId, AddLessonRequest request,
    ContentAuthoringStore store, IdentityStore identity, ClaimsPrincipal principal,
    ILogger<Program> logger, CancellationToken ct) =>
{
    // Lesson creation follows the same persisted-content policy as lesson edits:
    // instructors cannot mutate a published or already-approved level.
    if (!await CanEditContentWithoutPublishingAsync(
            principal, identity, store, academyId, courseId, levelId, ct))
        return Results.Forbid();
    var result = await store.AddLessonAsync(academyId, courseId, levelId, request, ct);
    if (result.Success)
    {
        try
        {
            await identity.RecordAuditEventAsync(ActorId(principal), academyId, "lesson.created", "lesson",
                request.Lesson["id"]?.ToString() ?? "unknown",
                new JsonObject { ["placement"] = request.Placement }, ct);
        }
        catch (Exception exception) when (exception is not OperationCanceledException)
        {
            logger.LogWarning(exception,
                "Could not record lesson creation audit event for {AcademyId}/{CourseId}/{LevelId}.",
                academyId, courseId, levelId);
        }
    }
    return ToWriteResult(result);
}).RequireAuthorization();

app.MapPut("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/lessons/{lessonId}", async (
    string academyId, string courseId, string levelId, string lessonId,
    UpdateDocumentRequest request, ContentAuthoringStore store, IdentityStore identity,
    ClaimsPrincipal principal, ILogger<Program> logger, CancellationToken ct) =>
{
    if (!await CanEditContentWithoutPublishingAsync(
            principal, identity, store, academyId, courseId, levelId, ct))
        return Results.Forbid();
    var result = await store.UpdateLessonAsync(
        academyId, courseId, levelId, lessonId, request.Document, request.ExpectedVersion, ct);
    if (result.Success)
    {
        // The content write is already committed. Audit availability must not
        // turn a successful save into an apparent failure for the editor.
        try
        {
            await identity.RecordAuditEventAsync(
                ActorId(principal), academyId, "lesson.updated", "lesson", lessonId, null, ct);
        }
        catch (Exception exception) when (exception is not OperationCanceledException)
        {
            logger.LogWarning(exception,
                "Could not record lesson update audit event for {AcademyId}/{CourseId}/{LessonId}.",
                academyId, courseId, lessonId);
        }
    }
    return ToWriteResult(result);
}).RequireAuthorization();

app.MapPut("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/assessments/{assessmentId}", async (
    string academyId, string courseId, string levelId, string assessmentId,
    UpdateDocumentRequest request, ContentAuthoringStore store, IdentityStore identity,
    ClaimsPrincipal principal, ILogger<Program> logger, CancellationToken ct) =>
{
    if (!await CanEditContentWithoutPublishingAsync(
            principal, identity, store, academyId, courseId, levelId, ct))
        return Results.Forbid();
    var result = await store.UpdateAssessmentAsync(
        academyId, courseId, levelId, assessmentId, request.Document, request.ExpectedVersion, ct);
    if (result.Success)
    {
        // The assessment document is committed before audit logging is attempted.
        try
        {
            await identity.RecordAuditEventAsync(
                ActorId(principal), academyId, "assessment.updated", "assessment",
                assessmentId, null, ct);
        }
        catch (Exception exception) when (exception is not OperationCanceledException)
        {
            logger.LogWarning(exception,
                "Could not record assessment update audit event for {AcademyId}/{CourseId}/{LevelId}/{AssessmentId}.",
                academyId, courseId, levelId, assessmentId);
        }
    }
    return ToWriteResult(result);
}).RequireAuthorization();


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

static async Task<bool> SendAccountEmailAsync(
    EmailDeliveryService delivery, string recipient,
    string subject, string action, string token, CancellationToken cancellationToken)
{
    var operation = action == "password-reset" ? "إعادة تعيين كلمة المرور" : "تأكيد البريد الإلكتروني";
    var text = $"{operation}. أدخل الرمز التالي داخل تطبيق الأكاديمية. الرمز صالح لفترة محدودة ويستخدم مرة واحدة:\\n{token}";
    var html = $"<p>{operation}. أدخل الرمز التالي داخل تطبيق الأكاديمية. الرمز صالح لفترة محدودة ويستخدم مرة واحدة:</p><p><strong>{System.Net.WebUtility.HtmlEncode(token)}</strong></p>";
    return await delivery.SendAsync(recipient, subject, text, html, cancellationToken);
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

static async Task<bool> CanEditCourseWithoutPublishingAsync(
    ClaimsPrincipal principal, IdentityStore identityStore, ContentAuthoringStore contentStore,
    string academyId, string courseId, CancellationToken cancellationToken)
{
    if (!await CanAccessCourseAsync(principal, identityStore, academyId, courseId, cancellationToken))
        return false;
    if (principal.IsInRole("super_admin")) return true;

    var userId = ActorId(principal);
    if (userId is null) return false;
    if (await identityStore.HasAcademyRoleAsync(userId.Value, academyId, ["academy_admin"], cancellationToken))
        return true;

    var storedJson = await contentStore.ReadCourseForEditingAsync(
        academyId, courseId, cancellationToken);
    if (string.IsNullOrWhiteSpace(storedJson)) return false;

    JsonObject storedDocument;
    try
    {
        var parsedDocument = JsonNode.Parse(storedJson);
        if (parsedDocument is not JsonObject parsedObject) return false;
        storedDocument = parsedObject;
    }
    catch (JsonException)
    {
        return false;
    }

    static bool TryReadOptionalString(JsonNode? node, out string? value)
    {
        if (node is null)
        {
            value = null;
            return true;
        }
        if (node is JsonValue jsonValue && jsonValue.TryGetValue<string>(out var parsed))
        {
            value = parsed;
            return true;
        }
        value = null;
        return false;
    }

    if (!TryReadOptionalString(storedDocument["status"], out var status))
        return false;
    var provenance = storedDocument["provenance"] as JsonObject;
    var reviewNode = storedDocument["reviewStatus"] ?? provenance?["reviewStatus"];
    if (!TryReadOptionalString(reviewNode, out var reviewStatus))
        return false;

    return (status is "draft" or "review")
        && (reviewStatus is null or "needs_review" or "in_review");
}

static async Task<bool> CanEditContentWithoutPublishingAsync(
    ClaimsPrincipal principal, IdentityStore identityStore, ContentAuthoringStore contentStore,
    string academyId, string courseId, string levelId, CancellationToken cancellationToken)
{
    if (!await CanAccessCourseAsync(principal, identityStore, academyId, courseId, cancellationToken))
        return false;
    if (principal.IsInRole("super_admin")) return true;

    var userId = ActorId(principal);
    if (userId is null) return false;
    if (await identityStore.HasAcademyRoleAsync(userId.Value, academyId, ["academy_admin"], cancellationToken))
        return true;

    // Authorization must be based on the persisted level, never the caller's replacement
    // document. Otherwise a caller could relabel published content as draft in the request.
    var storedJson = await contentStore.ReadLevelForEditingAsync(
        academyId, courseId, levelId, cancellationToken);
    if (string.IsNullOrWhiteSpace(storedJson)) return false;

    JsonObject storedDocument;
    try
    {
        var parsedDocument = JsonNode.Parse(storedJson);
        if (parsedDocument is not JsonObject parsedObject) return false;
        storedDocument = parsedObject;
    }
    catch (JsonException)
    {
        return false;
    }

    // Treat malformed persisted metadata as a denial, not as an API 500
    // or as a missing review status that could accidentally authorize editing.
    static bool TryReadOptionalString(JsonNode? node, out string? value)
    {
        if (node is null)
        {
            value = null;
            return true;
        }
        if (node is JsonValue jsonValue && jsonValue.TryGetValue<string>(out var parsed))
        {
            value = parsed;
            return true;
        }
        value = null;
        return false;
    }

    if (!TryReadOptionalString(storedDocument["status"], out var status))
        return false;
    var provenance = storedDocument["provenance"] as JsonObject;
    var reviewNode = storedDocument["reviewStatus"]
        ?? provenance?["reviewStatus"];
    if (!TryReadOptionalString(reviewNode, out var reviewStatus))
        return false;

    return (status is "draft" or "review")
        && (reviewStatus is null or "needs_review" or "in_review");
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

app.Run();

public sealed record UpdateDocumentRequest(JsonObject Document, int ExpectedVersion);


public sealed record RegisterRequest(string Email, string Password, string AcademyId);
public sealed record EmailAddressRequest(string Email);
public sealed record AccountTokenRequest(string Token);
public sealed record PasswordResetRequest(string Token, string NewPassword);

public sealed record LoginRequest(string Email, string Password);
public sealed record RefreshTokenRequest(string RefreshToken);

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

public sealed record CourseInstructorRequest(string Email, string? Responsibility = null);
public sealed record AddLiveSessionRequest(JsonObject Session, int ExpectedVersion);
