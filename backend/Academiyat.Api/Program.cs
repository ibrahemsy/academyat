using Academiyat.Api;
using System.Security.Claims;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Threading.RateLimiting;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.AspNetCore.Mvc;
using Microsoft.IdentityModel.Tokens;

var builder = WebApplication.CreateBuilder(args);
const long defaultMaxRequestBodyBytes = 64L * 1024 * 1024;
const long maxMediaUploadBytes = 2L * 1024 * 1024 * 1024 + 10L * 1024 * 1024;
const long maxCurriculumArchiveBytes = CurriculumPackageInspector.MaximumArchiveBytes;
// Keep ordinary API requests bounded; only the authenticated media endpoints opt into the larger upload limit.
builder.WebHost.ConfigureKestrel(options =>
    options.Limits.MaxRequestBodySize = defaultMaxRequestBodyBytes);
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
builder.Services.AddExceptionHandler<DatabaseUnavailableExceptionHandler>();
builder.Services.AddHealthChecks();
builder.Services.AddHttpClient<LearningIntelligenceClient>(client =>
    client.Timeout = TimeSpan.FromSeconds(5));
builder.Services.AddHttpClient<PasswordResetEmailSender>();
builder.Services.AddHttpClient<EmailVerificationEmailSender>();
builder.Services.AddSingleton<EmailVerificationStore>();
builder.Services.AddSingleton<IdentityStore>();
builder.Services.AddSingleton<StudentWalletStore>();
builder.Services.AddSingleton<InstitutionStore>();
builder.Services.AddSingleton<InstitutionFinanceStore>();
builder.Services.AddSingleton<CreatorWorkspaceStore>();
builder.Services.AddSingleton<PlatformBillingStore>();
builder.Services.AddSingleton<EducatorStore>();
builder.Services.AddSingleton<ContentAuthoringStore>();
builder.Services.AddSingleton<CurriculumPackageInspector>();
builder.Services.AddSingleton<CurriculumImportBatchStore>();
builder.Services.AddSingleton<ClamAvScanner>();
builder.Services.AddSingleton<AssessmentGradingService>();
builder.Services.AddSingleton<PrivateMediaStore>();
builder.Services.AddSingleton<PrivateContentAssetStore>();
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
                var subject = context.Principal?.FindFirstValue(ClaimTypes.NameIdentifier);
                if (!Guid.TryParse(subject, out var userId))
                {
                    context.Fail("The access token does not identify a valid account.");
                    return;
                }

                try
                {
                    var store = context.HttpContext.RequestServices.GetRequiredService<IdentityStore>();
                    var currentRole = await store.GetActiveUserRoleAsync(
                        userId, context.HttpContext.RequestAborted);
                    var tokenRole = context.Principal?.FindFirstValue(ClaimTypes.Role);
                    if (!JwtRoleValidationPolicy.MatchesCurrentRole(tokenRole, currentRole))
                        context.Fail("The account is inactive or its permissions have changed.");
                }
                catch (OperationCanceledException) when (context.HttpContext.RequestAborted.IsCancellationRequested)
                {
                    throw;
                }
                catch (Exception exception)
                {
                    var logger = context.HttpContext.RequestServices
                        .GetRequiredService<ILoggerFactory>()
                        .CreateLogger("Academiyat.Authentication");
                    logger.LogError(exception, "Unable to verify the active state for authenticated account {UserId}.", userId);
                    context.Fail("The account status could not be verified.");
                }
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
            // Authenticated users keep one upload budget across changing IP addresses.
            context.User.FindFirstValue(ClaimTypes.NameIdentifier)
                ?? context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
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
    options.AddPolicy("assessment-submit", context =>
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
    options.AddPolicy("learning-progress", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            context.User.FindFirstValue(ClaimTypes.NameIdentifier)
                ?? context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 60,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0,
                AutoReplenishment = true
            }));
    options.AddPolicy("sensitive-account", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            context.User.FindFirstValue(ClaimTypes.NameIdentifier)
                ?? context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 5,
                Window = TimeSpan.FromMinutes(15),
                QueueLimit = 0,
                AutoReplenishment = true
            }));
    options.AddPolicy("media-access", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            context.User.FindFirstValue(ClaimTypes.NameIdentifier)
                ?? context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 30,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0,
                AutoReplenishment = true
            }));
    options.AddPolicy("course-orders", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            context.User.FindFirstValue(ClaimTypes.NameIdentifier)
                ?? context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 30,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0,
                AutoReplenishment = true
            }));
});
builder.Services.AddSingleton<PostgresContentDocumentReadStore>();
builder.Services.AddSingleton<PostgresContentDocumentWriteStore>();
builder.Services.AddSingleton<CourseContentStore>();
builder.Services.AddSingleton<ContentDocumentMigrationPreviewStore>();
builder.Services.AddHostedService<ContentDocumentProjectionWorker>();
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
if (!isDevelopment)
    app.UseHsts();
app.Use(async (context, next) =>
{
    context.Response.OnStarting(() =>
    {
        var headers = context.Response.Headers;
        headers["X-Content-Type-Options"] = "nosniff";
        headers["X-Frame-Options"] = "DENY";
        headers["Referrer-Policy"] = "no-referrer";
        headers["Permissions-Policy"] = "camera=(), microphone=(), geolocation=()";
        headers["Content-Security-Policy"] = "default-src 'none'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'";
        if (context.Request.Path.StartsWithSegments("/api/v1/auth"))
        {
            headers["Cache-Control"] = "no-store, no-cache, max-age=0";
            headers["Pragma"] = "no-cache";
            headers["Expires"] = "0";
        }
        return Task.CompletedTask;
    });
    await next();
});
app.UseExceptionHandler();
app.UseHttpsRedirection();
app.UseCors("ClientApps");
app.UseAuthentication();
app.UseRateLimiter();
app.UseAuthorization();

var identityStore = app.Services.GetRequiredService<IdentityStore>();
await identityStore.InitializeAsync(app.Configuration);

app.MapHealthChecks("/health/live");
app.MapEducatorProfileEndpoints();
app.MapPost("/api/v1/admin/institutions", async (
    CreateInstitutionRequest request, InstitutionStore institutions,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    var created = await institutions.CreateAsync(
        request.Slug, request.LegalName, request.DisplayName?.ToJsonString() ?? "{}",
        request.CountryCode, request.OwnerEmail, actorId.Value, ct);
    if (created.Error is not null)
        return created.Error switch
        {
            "database_unavailable" => Results.Problem(title: "Identity database is unavailable", statusCode: 503),
            "institution_slug_or_owner_conflict" => Results.Conflict(new { code = created.Error }),
            "owner_account_not_found" => Results.NotFound(new { code = created.Error }),
            _ => Results.BadRequest(new { code = created.Error })
        };
    return Results.Created($"/api/v1/institutions/{created.Id:D}",
        new { institutionId = created.Id, slug = request.Slug.Trim().ToLowerInvariant(), status = "active" });
}).RequireAuthorization("SuperAdmin");

app.MapPut("/api/v1/institutions/{institutionId:guid}/profile", async (
    Guid institutionId, UpdateInstitutionProfileRequest request,
    ClaimsPrincipal principal, InstitutionStore institutions, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var error = await institutions.UpdateProfileAsync(
        userId.Value, institutionId, request.LegalName,
        request.DisplayName?.ToJsonString() ?? "{}", request.CountryCode, ct);
    if (error is not null)
        return error switch
        {
            "database_unavailable" => Results.Problem(title: "Institution database is unavailable", statusCode: 503),
            "institution_forbidden" => Results.Forbid(),
            "institution_not_found" => Results.NotFound(new { code = error }),
            _ => Results.BadRequest(new { code = error })
        };
    return Results.Ok(new { institutionId, status = "updated" });
}).RequireAuthorization();

app.MapGet("/api/v1/admin/institutions", async (
    InstitutionStore institutions, CancellationToken ct) =>
{
    if (!institutions.IsAvailable)
        return Results.Problem(title: "Institution database is unavailable", statusCode: 503);
    return Results.Ok(await institutions.ListAllForAdminAsync(ct));
}).RequireAuthorization("SuperAdmin");

app.MapPatch("/api/v1/admin/institutions/{institutionId:guid}/status", async (
    Guid institutionId, UpdateInstitutionStatusRequest request,
    ClaimsPrincipal principal, InstitutionStore institutions, CancellationToken ct) =>
{
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    var error = await institutions.SetStatusAsync(actorId.Value, institutionId, request.Status, ct);
    if (error is not null)
        return error switch
        {
            "database_unavailable" => Results.Problem(title: "Institution database is unavailable", statusCode: 503),
            "institution_not_found_or_archived" => Results.NotFound(new { code = error }),
            _ => Results.BadRequest(new { code = error })
        };
    return Results.Ok(new { institutionId, status = request.Status });
}).RequireAuthorization("SuperAdmin");

app.MapGet("/api/v1/institutions/me", async (
    ClaimsPrincipal principal, InstitutionStore institutions, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!institutions.IsAvailable)
        return Results.Problem(title: "Institution database is unavailable", statusCode: 503);
    return Results.Ok(await institutions.ListForUserAsync(userId.Value, ct));
}).RequireAuthorization();


app.MapGet("/api/v1/institutions/invitations/me", async (
    ClaimsPrincipal principal, InstitutionStore institutions, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!institutions.IsAvailable)
        return Results.Problem(title: "Institution database is unavailable", statusCode: 503);
    return Results.Ok(await institutions.ListInvitationsForUserAsync(userId.Value, ct));
}).RequireAuthorization();

app.MapPost("/api/v1/institutions/{institutionId:guid}/invitations/accept", async (
    Guid institutionId, ClaimsPrincipal principal, InstitutionStore institutions, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var error = await institutions.AcceptInvitationAsync(userId.Value, institutionId, ct);
    if (error is not null)
        return error switch
        {
            "database_unavailable" => Results.Problem(title: "Institution database is unavailable", statusCode: 503),
            "invitation_not_found" => Results.NotFound(new { code = error }),
            "invitation_expired" => Results.Conflict(new { code = error }),
            _ => Results.BadRequest(new { code = error })
        };
    return Results.Ok(new { institutionId, status = "active" });
}).RequireAuthorization();

app.MapPost("/api/v1/institutions/{institutionId:guid}/invitations/decline", async (
    Guid institutionId, ClaimsPrincipal principal, InstitutionStore institutions, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var error = await institutions.DeclineInvitationAsync(userId.Value, institutionId, ct);
    if (error is not null)
        return error switch
        {
            "database_unavailable" => Results.Problem(title: "Institution database is unavailable", statusCode: 503),
            "invitation_not_found" => Results.NotFound(new { code = error }),
            _ => Results.BadRequest(new { code = error })
        };
    return Results.Ok(new { institutionId, status = "declined" });
}).RequireAuthorization();

app.MapPost("/api/v1/institutions/{institutionId:guid}/members/{memberUserId:guid}/resend-invitation", async (
    Guid institutionId, Guid memberUserId, ClaimsPrincipal principal,
    InstitutionStore institutions, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var error = await institutions.ResendInvitationAsync(
        userId.Value, institutionId, memberUserId, ct);
    if (error is not null)
        return error switch
        {
            "database_unavailable" => Results.Problem(title: "Institution database is unavailable", statusCode: 503),
            "institution_forbidden" => Results.Forbid(),
            "invitation_not_resendable" => Results.NotFound(new { code = error }),
            "active_user_not_found" => Results.NotFound(new { code = error }),
            _ => Results.BadRequest(new { code = error })
        };
    return Results.Ok(new { institutionId, memberUserId, status = "pending", expiresInDays = 30 });
}).RequireAuthorization();

app.MapGet("/api/v1/institutions/{institutionId:guid}/finance/ledger", async (
    Guid institutionId, string? currencyCode, DateTimeOffset? fromUtc, DateTimeOffset? toUtc,
    int? page, int? pageSize, ClaimsPrincipal principal,
    InstitutionFinanceStore finance, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!finance.IsAvailable)
        return Results.Problem(title: "Institution finance database is unavailable", statusCode: 503);
    var requestedPage = page ?? 1;
    var requestedPageSize = pageSize ?? 25;
    if (requestedPage < 1 || requestedPageSize is < 1 or > 100
        || requestedPage > int.MaxValue / requestedPageSize)
        return Results.BadRequest(new { code = "invalid_pagination" });
    if (fromUtc.HasValue && toUtc.HasValue && toUtc.Value <= fromUtc.Value)
        return Results.BadRequest(new { code = "invalid_date_range" });
    if (!string.IsNullOrWhiteSpace(currencyCode)
        && !System.Text.RegularExpressions.Regex.IsMatch(currencyCode.Trim(), "^[A-Za-z]{3}$"))
        return Results.BadRequest(new { code = "invalid_currency_code" });

    var ledger = await finance.GetLedgerAsync(
        userId.Value, institutionId, currencyCode?.Trim().ToUpperInvariant(),
        fromUtc, toUtc, requestedPage, requestedPageSize, ct);
    return ledger is null ? Results.Forbid() : Results.Ok(ledger);
}).RequireAuthorization();

app.MapGet("/api/v1/institutions/{institutionId:guid}/finance/ledger/export", async (
    Guid institutionId, string? currencyCode, DateTimeOffset? fromUtc, DateTimeOffset? toUtc,
    ClaimsPrincipal principal, InstitutionFinanceStore finance, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!finance.IsAvailable)
        return Results.Problem(title: "Institution finance database is unavailable", statusCode: 503);
    var result = await finance.ExportLedgerAsync(
        userId.Value, institutionId, currencyCode, fromUtc, toUtc, ct);
    if (result.Error is not null)
        return result.Error switch
        {
            "institution_finance_forbidden" => Results.Forbid(),
            "export_limit_exceeded" => Results.Problem(
                title: "The selected statement exceeds the 10,000-entry export limit",
                statusCode: StatusCodes.Status413PayloadTooLarge),
            _ => Results.BadRequest(new { code = result.Error })
        };

    static string Csv(string? value)
    {
        var safe = value ?? string.Empty;
        var formulaCandidate = safe.TrimStart();
        if (formulaCandidate.Length > 0 && "+-=@".Contains(formulaCandidate[0]))
            safe = "'" + safe;
        return "\"" + safe.Replace("\"", "\"\"") + "\"";
    }
    var csv = new System.Text.StringBuilder();
    csv.AppendLine("entry_id,created_at_utc,account_key,account_name,entry_type,direction,currency_code,amount_minor,description,academy_id,source_order_id,external_reference,status,reversal_of_entry_id");
    foreach (var entry in result.Entries!)
    {
        var fields = new[]
        {
            entry.Id.ToString("D"),
            entry.CreatedAt.ToUniversalTime().ToString("O"),
            entry.AccountKey,
            entry.AccountName,
            entry.EntryType,
            entry.Direction,
            entry.CurrencyCode,
            entry.AmountMinor.ToString(System.Globalization.CultureInfo.InvariantCulture),
            entry.Description,
            entry.AcademyId ?? string.Empty,
            entry.SourceOrderId?.ToString("D") ?? string.Empty,
            entry.ExternalReference ?? string.Empty,
            entry.Status,
            entry.ReversalOfEntryId?.ToString("D") ?? string.Empty
        };
        csv.AppendLine(string.Join(",", fields.Select(Csv)));
    }
    var encoding = new System.Text.UTF8Encoding(true);
    var bytes = encoding.GetPreamble().Concat(encoding.GetBytes(csv.ToString())).ToArray();
    return Results.File(bytes, "text/csv; charset=utf-8",
        $"institution-finance-{institutionId:N}.csv");
}).RequireAuthorization();

app.MapPost("/api/v1/institutions/{institutionId:guid}/finance/entries", async (
    Guid institutionId, CreateInstitutionFinanceEntryRequest request,
    ClaimsPrincipal principal, InstitutionFinanceStore finance, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!finance.IsAvailable)
        return Results.Problem(title: "Institution finance database is unavailable", statusCode: 503);
    var result = await finance.CreateManualEntryAsync(
        userId.Value, institutionId, request.EntryType, request.Direction,
        request.CurrencyCode, request.AmountMinor, request.IdempotencyKey,
        request.Description, request.ExternalReference, request.AcademyId, ct);
    if (result.Error is not null)
        return result.Error switch
        {
            "database_unavailable" => Results.Problem(title: "Institution finance database is unavailable", statusCode: 503),
            "institution_finance_forbidden" => Results.Forbid(),
            "academy_not_linked_to_institution" => Results.BadRequest(new { code = result.Error }),
            "idempotency_key_conflict" => Results.Conflict(new { code = result.Error }),
            _ => Results.BadRequest(new { code = result.Error })
        };
    return Results.Ok(new { entryId = result.EntryId, status = "posted" });
}).RequireAuthorization();

app.MapPost("/api/v1/institutions/{institutionId:guid}/finance/entries/{entryId:guid}/reverse", async (
    Guid institutionId, Guid entryId, ReverseInstitutionFinanceEntryRequest request,
    ClaimsPrincipal principal, InstitutionFinanceStore finance, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!finance.IsAvailable)
        return Results.Problem(title: "Institution finance database is unavailable", statusCode: 503);
    var result = await finance.ReverseEntryAsync(
        userId.Value, institutionId, entryId, request.IdempotencyKey,
        request.Description, request.ExternalReference, ct);
    if (result.Error is not null)
        return result.Error switch
        {
            "database_unavailable" => Results.Problem(title: "Institution finance database is unavailable", statusCode: 503),
            "institution_finance_forbidden" => Results.Forbid(),
            "ledger_entry_not_found" => Results.NotFound(new { code = result.Error }),
            "ledger_entry_already_reversed" or "idempotency_key_conflict"
                => Results.Conflict(new { code = result.Error }),
            _ => Results.BadRequest(new { code = result.Error })
        };
    return Results.Ok(new { entryId = result.EntryId, reversedEntryId = entryId, status = "reversed" });
}).RequireAuthorization();

app.MapPost("/api/v1/institutions/{institutionId:guid}/finance/orders/{orderId:guid}/refunds", async (
    Guid institutionId, Guid orderId, RecordInstitutionRefundRequest request,
    ClaimsPrincipal principal, InstitutionFinanceStore finance, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!finance.IsAvailable)
        return Results.Problem(title: "Institution finance database is unavailable", statusCode: 503);
    var result = await finance.RecordRefundAsync(
        userId.Value, institutionId, orderId, request.CurrencyCode,
        request.AmountMinor, request.IdempotencyKey, request.Description,
        request.ExternalReference, ct);
    if (result.Error is not null)
        return result.Error switch
        {
            "database_unavailable" => Results.Problem(title: "Institution finance database is unavailable", statusCode: 503),
            "institution_finance_forbidden" => Results.Forbid(),
            "paid_institution_order_not_found" => Results.NotFound(new { code = result.Error }),
            "institution_revenue_not_recorded" => Results.Conflict(new { code = result.Error }),
            "refund_exceeds_paid_amount" or "refund_currency_mismatch"
                or "refund_order_state_conflict" or "idempotency_key_conflict"
                => Results.Conflict(new { code = result.Error }),
            _ => Results.BadRequest(new { code = result.Error })
        };
    return Results.Ok(new { entryId = result.EntryId, orderId, status = "refund_recorded" });
}).RequireAuthorization();

app.MapGet("/api/v1/institutions/{institutionId:guid}/reports/courses", async (
    Guid institutionId, ClaimsPrincipal principal, InstitutionStore institutions, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (await institutions.GetOverviewReportAsync(userId.Value, institutionId, ct) is null)
        return Results.NotFound();
    var report = await institutions.GetCourseEnrollmentReportAsync(userId.Value, institutionId, ct);
    return report is null
        ? Results.Problem(title: "Institution database is unavailable", statusCode: 503)
        : Results.Ok(report);
}).RequireAuthorization();

app.MapGet("/api/v1/institutions/{institutionId:guid}/reports/course-progress", async (
    Guid institutionId, ClaimsPrincipal principal, InstitutionStore institutions, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (await institutions.GetOverviewReportAsync(userId.Value, institutionId, ct) is null)
        return Results.NotFound();
    var report = await institutions.GetCourseProgressReportAsync(userId.Value, institutionId, ct);
    return report is null
        ? Results.Problem(title: "Institution database is unavailable", statusCode: 503)
        : Results.Ok(report);
}).RequireAuthorization();

app.MapGet("/api/v1/institutions/{institutionId:guid}/reports/assessment-performance", async (
    Guid institutionId, ClaimsPrincipal principal, InstitutionStore institutions, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (await institutions.GetOverviewReportAsync(userId.Value, institutionId, ct) is null)
        return Results.NotFound();
    var report = await institutions.GetAssessmentPerformanceReportAsync(
        userId.Value, institutionId, ct);
    return report is null
        ? Results.Problem(title: "Institution database is unavailable", statusCode: 503)
        : Results.Ok(report);
}).RequireAuthorization();

app.MapGet("/api/v1/institutions/{institutionId:guid}/reports/enrollment-trend", async (
    Guid institutionId, ClaimsPrincipal principal, InstitutionStore institutions, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (await institutions.GetOverviewReportAsync(userId.Value, institutionId, ct) is null)
        return Results.NotFound();
    var report = await institutions.GetEnrollmentTrendReportAsync(userId.Value, institutionId, ct);
    return report is null
        ? Results.Problem(title: "Institution database is unavailable", statusCode: 503)
        : Results.Ok(report);
}).RequireAuthorization();

app.MapGet("/api/v1/institutions/{institutionId:guid}/reports/overview", async (
    Guid institutionId, ClaimsPrincipal principal, InstitutionStore institutions, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!institutions.IsAvailable)
        return Results.Problem(title: "Institution database is unavailable", statusCode: 503);
    var report = await institutions.GetOverviewReportAsync(userId.Value, institutionId, ct);
    return report is null ? Results.Forbid() : Results.Ok(report);
}).RequireAuthorization();

app.MapGet("/api/v1/institutions/{institutionId:guid}/members", async (
    Guid institutionId, ClaimsPrincipal principal, InstitutionStore institutions, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!institutions.IsAvailable)
        return Results.Problem(title: "Institution database is unavailable", statusCode: 503);
    var members = await institutions.ListMembersAsync(userId.Value, institutionId, ct);
    return members is null ? Results.Forbid() : Results.Ok(members);
}).RequireAuthorization();

app.MapPut("/api/v1/institutions/{institutionId:guid}/members", async (
    Guid institutionId, InstitutionMemberRequest request, ClaimsPrincipal principal,
    InstitutionStore institutions, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var error = await institutions.AddMemberAsync(
        userId.Value, institutionId, request.Email, request.Role, ct);
    if (error is not null)
        return error switch
        {
            "database_unavailable" => Results.Problem(title: "Institution database is unavailable", statusCode: 503),
            "institution_forbidden" => Results.Forbid(),
            "active_user_not_found" => Results.NotFound(new { code = error }),
            "user_already_member" or "invitation_already_pending" => Results.Conflict(new { code = error }),
            _ => Results.BadRequest(new { code = error })
        };
    return Results.Accepted($"/api/v1/institutions/{institutionId:D}/members",
        new { institutionId, email = request.Email, role = request.Role, status = "pending" });
}).RequireAuthorization();

app.MapDelete("/api/v1/institutions/{institutionId:guid}/members/{memberUserId:guid}", async (
    Guid institutionId, Guid memberUserId, ClaimsPrincipal principal,
    InstitutionStore institutions, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var error = await institutions.RevokeMemberAsync(
        userId.Value, institutionId, memberUserId, ct);
    if (error is not null)
        return error switch
        {
            "database_unavailable" => Results.Problem(title: "Institution database is unavailable", statusCode: 503),
            "institution_forbidden" => Results.Forbid(),
            "institution_member_not_found" => Results.NotFound(new { code = error }),
            "cannot_revoke_self" or "institution_owner_protected" => Results.Conflict(new { code = error }),
            _ => Results.BadRequest(new { code = error })
        };
    return Results.Ok(new { institutionId, memberUserId, status = "revoked" });
}).RequireAuthorization();

app.MapPost("/api/v1/institutions/{institutionId:guid}/ownership/transfer", async (
    Guid institutionId, InstitutionOwnershipTransferRequest request,
    ClaimsPrincipal principal, InstitutionStore institutions, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var error = await institutions.TransferOwnershipAsync(
        userId.Value, institutionId, request.NewOwnerUserId, ct);
    if (error is not null)
        return error switch
        {
            "database_unavailable" => Results.Problem(title: "Institution database is unavailable", statusCode: 503),
            "institution_owner_required" => Results.Forbid(),
            "new_owner_must_be_active_member" => Results.Conflict(new { code = error }),
            "same_owner" => Results.BadRequest(new { code = error }),
            _ => Results.BadRequest(new { code = error })
        };
    return Results.Ok(new {
        institutionId,
        previousOwnerUserId = userId.Value,
        newOwnerUserId = request.NewOwnerUserId,
        status = "transferred"
    });
}).RequireAuthorization();

app.MapGet("/api/v1/admin/institutions/{institutionId:guid}/ownership/recovery-candidates", async (
    Guid institutionId, InstitutionStore institutions, CancellationToken ct) =>
{
    if (!institutions.IsAvailable)
        return Results.Problem(title: "Institution database is unavailable", statusCode: 503);
    var candidates = await institutions.ListRecoveryCandidatesAsync(institutionId, ct);
    return candidates is null ? Results.NotFound() : Results.Ok(candidates);
}).RequireAuthorization("SuperAdmin");

app.MapPost("/api/v1/admin/institutions/{institutionId:guid}/ownership/recover", async (
    Guid institutionId, InstitutionOwnershipRecoveryRequest request,
    ClaimsPrincipal principal, InstitutionStore institutions, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var error = await institutions.RecoverOwnershipAsync(
        userId.Value, institutionId, request.NewOwnerUserId, request.Reason, ct);
    if (error is not null)
        return error switch
        {
            "database_unavailable" => Results.Problem(title: "Institution database is unavailable", statusCode: 503),
            "invalid_recovery_reason" => Results.BadRequest(new { code = error, minimumLength = 12 }),
            "institution_not_active" => Results.Conflict(new { code = error }),
            "recovery_target_must_be_active_member" => Results.Conflict(new { code = error }),
            "recovery_target_already_owner" => Results.Conflict(new { code = error }),
            "owner_recovery_not_eligible" => Results.Conflict(new { code = error }),
            "multiple_active_owners_detected" => Results.Conflict(new { code = error }),
            _ => Results.BadRequest(new { code = error })
        };
    return Results.Ok(new {
        institutionId,
        newOwnerUserId = request.NewOwnerUserId,
        status = "recovered"
    });
}).RequireAuthorization("SuperAdmin");

app.MapGet("/api/v1/institutions/{institutionId:guid}/academies", async (
    Guid institutionId, ClaimsPrincipal principal, InstitutionStore institutions, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!institutions.IsAvailable)
        return Results.Problem(title: "Institution database is unavailable", statusCode: 503);
    var academies = await institutions.ListAcademiesAsync(userId.Value, institutionId, ct);
    return academies is null ? Results.Forbid() : Results.Ok(academies);
}).RequireAuthorization();

app.MapPut("/api/v1/institutions/{institutionId:guid}/academies/{academyId}", async (
    Guid institutionId, string academyId, ClaimsPrincipal principal,
    InstitutionStore institutions, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var error = await institutions.LinkAcademyAsync(userId.Value, institutionId, academyId, ct);
    if (error is not null)
        return error switch
        {
            "database_unavailable" => Results.Problem(title: "Institution database is unavailable", statusCode: 503),
            "institution_forbidden" => Results.Forbid(),
            "academy_not_found" => Results.NotFound(new { code = error }),
            "academy_already_linked" => Results.Conflict(new { code = error }),
            _ => Results.BadRequest(new { code = error })
        };
    return Results.Ok(new { institutionId, academyId, linked = true });
}).RequireAuthorization();

app.MapDelete("/api/v1/institutions/{institutionId:guid}/academies/{academyId}", async (
    Guid institutionId, string academyId, ClaimsPrincipal principal,
    InstitutionStore institutions, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var error = await institutions.UnlinkAcademyAsync(userId.Value, institutionId, academyId, ct);
    if (error is not null)
        return error switch
        {
            "database_unavailable" => Results.Problem(title: "Institution database is unavailable", statusCode: 503),
            "institution_forbidden" => Results.Forbid(),
            "academy_link_not_found" => Results.NotFound(new { code = error }),
            _ => Results.BadRequest(new { code = error })
        };
    return Results.Ok(new { institutionId, academyId, linked = false });
}).RequireAuthorization();


app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/media", async (
    string academyId, string courseId, HttpRequest request,
    ClaimsPrincipal principal, IdentityStore identity, EducatorStore educators, ContentAuthoringStore authoring,
    PrivateMediaStore media, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();

    if (request.ContentLength > maxMediaUploadBytes)
        return Results.BadRequest(new { code = "media_request_too_large", maximumBytes = maxMediaUploadBytes });

    var assetId = Guid.NewGuid();
    MultipartMediaUpload upload;
    try
    {
        upload = await MultipartMediaUploadReader.ReadAndStoreAsync(request, media, academyId, assetId, ct);
    }
    catch (InvalidDataException)
    {
        return Results.BadRequest(new { code = "invalid_media_multipart" });
    }
    catch (InvalidOperationException)
    {
        return Results.BadRequest(new { code = "invalid_media_upload" });
    }
    catch (IOException)
    {
        return Results.Problem(title: "Private media storage is unavailable", statusCode: 503);
    }

    if (upload.LessonId is not null || upload.UnitId is not null)
    {
        await media.DeleteAsync(upload.Stored.StorageKey);
        return Results.BadRequest(new { code = "course_media_cannot_target_lesson_or_unit" });
    }

    var kind = upload.Kind;
    var extension = upload.Extension;
    var expectedVersion = upload.ExpectedVersion;
    var stored = upload.Stored;

    if (!await media.HasValidSignatureAsync(stored.StorageKey, extension, ct))
    {
        await media.DeleteAsync(stored.StorageKey);
        return Results.BadRequest(new { code = "media_file_signature_mismatch" });
    }

    Guid? inserted;
    try
    {
        inserted = await identity.CreateMediaAssetAsync(
            assetId, academyId, courseId, null, null, null, kind, upload.OriginalFileName,
            stored.ContentType,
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
}).RequireAuthorization().RequireRateLimiting("media-upload").WithMetadata(new RequestSizeLimitAttribute(maxMediaUploadBytes)).DisableAntiforgery();

app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/live-sessions", async (
    string academyId, string courseId, string levelId, AddLiveSessionRequest request,
    ContentAuthoringStore authoring, IdentityStore identity, ClaimsPrincipal principal,
    CancellationToken ct) =>
{
    // Scheduling a live session publishes a learner-facing event and meeting link.
    // Reserve this operation for academy administrators; assigned instructors can
    // prepare lesson content through the review workflow instead.
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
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
    ClaimsPrincipal principal, IdentityStore identity, EducatorStore educators, ContentAuthoringStore authoring,
    PrivateMediaStore media, CancellationToken ct) =>
{
    if (!await CanAccessCourseAsync(principal, identity, educators, authoring, academyId, courseId, ct))
        return Results.Forbid();
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();

    if (request.ContentLength > maxMediaUploadBytes)
        return Results.BadRequest(new { code = "media_request_too_large", maximumBytes = maxMediaUploadBytes });

    var assetId = Guid.NewGuid();
    MultipartMediaUpload upload;
    try
    {
        upload = await MultipartMediaUploadReader.ReadAndStoreAsync(request, media, academyId, assetId, ct);
    }
    catch (InvalidDataException)
    {
        return Results.BadRequest(new { code = "invalid_media_multipart" });
    }
    catch (InvalidOperationException)
    {
        return Results.BadRequest(new { code = "invalid_media_upload" });
    }
    catch (IOException)
    {
        return Results.Problem(title: "Private media storage is unavailable", statusCode: 503);
    }

    var kind = upload.Kind;
    var extension = upload.Extension;
    var expectedVersion = upload.ExpectedVersion;
    var lessonId = upload.LessonId;
    var unitId = upload.UnitId;
    if (!await CanAttachMediaAsync(
            principal, identity, educators, authoring, academyId, courseId, levelId, lessonId, unitId, ct))
    {
        await media.DeleteAsync(upload.Stored.StorageKey);
        return Results.Forbid();
    }
    if (lessonId is not null && unitId is not null)
    {
        await media.DeleteAsync(upload.Stored.StorageKey);
        return Results.BadRequest(new { code = "choose_one_media_target" });
    }
    var stored = upload.Stored;

    if (!await media.HasValidSignatureAsync(stored.StorageKey, extension, ct))
    {
        await media.DeleteAsync(stored.StorageKey);
        return Results.BadRequest(new { code = "media_file_signature_mismatch" });
    }

    Guid? inserted;
    try
    {
        inserted = await identity.CreateMediaAssetAsync(
            assetId, academyId, courseId, levelId, unitId, lessonId, kind, upload.OriginalFileName,
            stored.ContentType,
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
}).RequireAuthorization().RequireRateLimiting("media-upload").WithMetadata(new RequestSizeLimitAttribute(maxMediaUploadBytes)).DisableAntiforgery();



app.MapGet("/api/v1/content-assets/{assetId:guid}/access", async (
    Guid assetId, ClaimsPrincipal principal, IdentityStore identity,
    AuthTokenService tokens, HttpRequest request, IConfiguration configuration,
    IWebHostEnvironment environment, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var asset = await identity.GetContentAssetAsync(assetId, ct);
    if (asset is null || asset.Status != "ready"
        || asset.MalwareScanStatus != "clean"
        || asset.RightsStatus is not ("owned" or "licensed" or "public_domain" or "creative_commons"))
        return Results.NotFound();
    if (!await identity.CanAccessContentAssetAsync(userId.Value, assetId, ct))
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

    request.HttpContext.Response.Headers["Cache-Control"] = "private, no-store";
    request.HttpContext.Response.Headers["Pragma"] = "no-cache";
    request.HttpContext.Response.Headers["Referrer-Policy"] = "no-referrer";
    request.HttpContext.Response.Headers["X-Content-Type-Options"] = "nosniff";
    var streamPath = $"{publicOrigin}/api/v1/content-assets/{assetId}/stream";
    var isVideo = asset.ContentType.StartsWith("video/", StringComparison.OrdinalIgnoreCase);
    return Results.Ok(new
    {
        streamUrl = isVideo ? streamPath : $"{streamPath}?token={Uri.EscapeDataString(token)}",
        mediaAccessToken = token,
        expiresAt = DateTimeOffset.UtcNow.AddHours(2)
    });
}).RequireAuthorization().RequireRateLimiting("media-access");

app.MapGet("/api/v1/content-assets/{assetId:guid}/stream", async (
    Guid assetId, HttpContext context, IdentityStore identity,
    AuthTokenService tokens, PrivateContentAssetStore contentAssets, CancellationToken ct) =>
{
    context.Response.Headers["Cache-Control"] = "private, no-store";
    context.Response.Headers["Pragma"] = "no-cache";
    context.Response.Headers["Referrer-Policy"] = "no-referrer";
    context.Response.Headers["X-Content-Type-Options"] = "nosniff";

    var authorization = context.Request.Headers.Authorization.ToString();
    var usesQueryToken = string.IsNullOrWhiteSpace(authorization)
        && !string.IsNullOrWhiteSpace(context.Request.Query["token"]);
    var token = authorization.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase)
        ? authorization["Bearer ".Length..].Trim()
        : string.IsNullOrWhiteSpace(authorization)
            ? context.Request.Query["token"].ToString()
            : string.Empty;
    if (string.IsNullOrWhiteSpace(token)
        || !tokens.TryValidateMediaAccessToken(token, assetId, out var userId))
        return Results.Unauthorized();

    var asset = await identity.GetContentAssetAsync(assetId, ct);
    if (asset is null || asset.Status != "ready"
        || asset.MalwareScanStatus != "clean"
        || asset.RightsStatus is not ("owned" or "licensed" or "public_domain" or "creative_commons"))
        return Results.NotFound();
    if (usesQueryToken && !AuthTokenService.AllowsQueryStringMediaToken(asset.ContentType))
        return Results.Unauthorized();
    if (!await identity.CanAccessContentAssetAsync(userId, assetId, ct))
        return Results.Forbid();

    var stream = contentAssets.OpenRead(asset.StorageKey);
    if (stream is null) return Results.NotFound();
    context.Response.Headers["Content-Disposition"] = "inline";
    return Results.File(stream, asset.ContentType, enableRangeProcessing: true);
}).RequireRateLimiting("media-access");

app.MapGet("/api/v1/media/{assetId:guid}/access", async (
    Guid assetId, ClaimsPrincipal principal, IdentityStore identity, ContentAuthoringStore authoring,
    AuthTokenService tokens, HttpRequest request, IConfiguration configuration,
    IWebHostEnvironment environment, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var asset = await identity.GetMediaAssetAsync(assetId, ct);
    if (asset is null || asset.Status != "ready") return Results.NotFound();
    var coursePublished = await authoring.IsCoursePublishedForLearnersAsync(
        asset.AcademyId, asset.CourseId, ct);
    var levelPublished = await authoring.IsLevelPublishedForLearnersAsync(
        asset.AcademyId, asset.CourseId, asset.LevelId, ct);
    var lessonPublished = await authoring.IsLessonPublishedForLearnersAsync(
        asset.AcademyId, asset.CourseId, asset.LevelId, asset.LessonId, ct);
    if (!await identity.CanAccessMediaAsync(
        userId.Value, asset.AcademyId, asset.CourseId, coursePublished,
        asset.LevelId, levelPublished, asset.LessonId, lessonPublished, ct))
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
    // The short-lived stream URL contains a bearer-like capability token.
    // Never let browsers or intermediary caches retain this response, and prevent
    // the page URL from being sent as a referrer to another origin.
    request.HttpContext.Response.Headers["Cache-Control"] = "private, no-store";
    request.HttpContext.Response.Headers["Pragma"] = "no-cache";
    request.HttpContext.Response.Headers["Referrer-Policy"] = "no-referrer";
    request.HttpContext.Response.Headers["X-Content-Type-Options"] = "nosniff";
    var streamPath = $"{publicOrigin}/api/v1/media/{assetId}/stream";
    // Native video playback can attach Authorization headers. PDF viewers
    // launched outside the app generally cannot, so retain the short-lived
    // query capability only for that compatibility path.
    var isVideo = asset.ContentType.StartsWith("video/", StringComparison.OrdinalIgnoreCase);
    var streamUrl = isVideo
        ? streamPath
        : $"{streamPath}?token={Uri.EscapeDataString(token)}";
    return Results.Ok(new
    {
        streamUrl,
        mediaAccessToken = token,
        expiresAt = DateTimeOffset.UtcNow.AddHours(2)
    });
}).RequireAuthorization().RequireRateLimiting("media-access");

app.MapGet("/api/v1/media/{assetId:guid}/stream", async (
    Guid assetId, HttpContext context, IdentityStore identity, ContentAuthoringStore authoring,
    AuthTokenService tokens, PrivateMediaStore media, CancellationToken ct) =>
{
    // Apply privacy headers before authorization so error responses carrying a
    // capability URL are not cached or exposed through cross-origin referrers.
    context.Response.Headers["Cache-Control"] = "private, no-store";
    context.Response.Headers["Pragma"] = "no-cache";
    context.Response.Headers["Referrer-Policy"] = "no-referrer";
    context.Response.Headers["X-Content-Type-Options"] = "nosniff";

    // Prefer the Authorization header for native playback so the bearer-like
    // capability is not embedded in video URLs, browser history, or URL logs.
    // Query tokens remain supported for external PDF viewers that cannot attach
    // custom request headers; keep those tokens short-lived and no-store.
    var authorization = context.Request.Headers.Authorization.ToString();
    var usesQueryToken = string.IsNullOrWhiteSpace(authorization)
        && !string.IsNullOrWhiteSpace(context.Request.Query["token"]);
    var token = authorization.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase)
        ? authorization["Bearer ".Length..].Trim()
        : string.IsNullOrWhiteSpace(authorization)
            ? context.Request.Query["token"].ToString()
            : string.Empty;
    if (string.IsNullOrWhiteSpace(token)
        || !tokens.TryValidateMediaAccessToken(token, assetId, out var userId))
        return Results.Unauthorized();
    var asset = await identity.GetMediaAssetAsync(assetId, ct);
    if (asset is null || asset.Status != "ready") return Results.NotFound();
    // Query-string capabilities are retained only for external PDF viewers.
    // Video playback must use the Authorization header to avoid URL/history/log leakage.
    if (usesQueryToken && !AuthTokenService.AllowsQueryStringMediaToken(asset.ContentType))
        return Results.Unauthorized();
    var coursePublished = await authoring.IsCoursePublishedForLearnersAsync(
        asset.AcademyId, asset.CourseId, ct);
    var levelPublished = await authoring.IsLevelPublishedForLearnersAsync(
        asset.AcademyId, asset.CourseId, asset.LevelId, ct);
    var lessonPublished = await authoring.IsLessonPublishedForLearnersAsync(
        asset.AcademyId, asset.CourseId, asset.LevelId, asset.LessonId, ct);
    if (!await identity.CanAccessMediaAsync(
        userId, asset.AcademyId, asset.CourseId, coursePublished,
        asset.LevelId, levelPublished, asset.LessonId, lessonPublished, ct))
        return Results.Forbid();
    var stream = media.OpenRead(asset.StorageKey);
    if (stream is null) return Results.NotFound();
    context.Response.Headers["Content-Disposition"] = "inline";
    context.Response.Headers["Cache-Control"] = "private, no-store";
    context.Response.Headers["Pragma"] = "no-cache";
    context.Response.Headers["Referrer-Policy"] = "no-referrer";
    context.Response.Headers["X-Content-Type-Options"] = "nosniff";
    return Results.File(stream, asset.ContentType, enableRangeProcessing: true);
}).RequireRateLimiting("media-access");

app.MapGet("/api/v1/media/{assetId:guid}", async (
    Guid assetId, ClaimsPrincipal principal, IdentityStore identity, ContentAuthoringStore authoring,
    PrivateMediaStore media, HttpContext context, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var asset = await identity.GetMediaAssetAsync(assetId, ct);
    if (asset is null || asset.Status != "ready") return Results.NotFound();
    var coursePublished = await authoring.IsCoursePublishedForLearnersAsync(
        asset.AcademyId, asset.CourseId, ct);
    var levelPublished = await authoring.IsLevelPublishedForLearnersAsync(
        asset.AcademyId, asset.CourseId, asset.LevelId, ct);
    var lessonPublished = await authoring.IsLessonPublishedForLearnersAsync(
        asset.AcademyId, asset.CourseId, asset.LevelId, asset.LessonId, ct);
    if (!await identity.CanAccessMediaAsync(
        userId.Value, asset.AcademyId, asset.CourseId, coursePublished,
        asset.LevelId, levelPublished, asset.LessonId, lessonPublished, ct))
        return Results.Forbid();
    var stream = media.OpenRead(asset.StorageKey);
    if (stream is null) return Results.NotFound();
    context.Response.Headers["Content-Disposition"] = "inline";
    context.Response.Headers["Cache-Control"] = "private, no-store";
    context.Response.Headers["Pragma"] = "no-cache";
    context.Response.Headers["Referrer-Policy"] = "no-referrer";
    context.Response.Headers["X-Content-Type-Options"] = "nosniff";
    return Results.File(stream, asset.ContentType, enableRangeProcessing: true);
}).RequireAuthorization().RequireRateLimiting("media-access");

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
    EmailVerificationStore verificationStore,
    EmailVerificationEmailSender emailSender,
    ILogger<EmailVerificationEmailSender> logger,
    IConfiguration configuration,
    CancellationToken ct) =>
{
    if (!configuration.GetValue("Auth:AllowPublicRegistration", false))
        return Results.Problem(title: "Public registration is disabled", statusCode: StatusCodes.Status403Forbidden);
    if (string.IsNullOrWhiteSpace(request.Email) || string.IsNullOrWhiteSpace(request.Password))
        return Results.BadRequest(new { code = "email_and_password_required" });

    if (string.IsNullOrWhiteSpace(request.AcademyId))
        return Results.BadRequest(new { code = "academy_id_required" });
    if (string.IsNullOrWhiteSpace(request.DisplayName)
        || request.DisplayName.Trim().Length > 100
        || request.DisplayName.Any(char.IsControl))
        return Results.BadRequest(new { code = "invalid_display_name" });
    var (user, membershipStatus, error) = await store.RegisterForAcademyAsync(
        request.Email, request.Password, request.AcademyId, request.DisplayName, ct);
    if (error is not null)
        return error switch
        {
            "database_unavailable" => Results.Problem(title: "Identity database is not configured", statusCode: 503),
            "password_policy" => Results.BadRequest(new { code = error, minimumLength = 12 }),
            "invalid_display_name" => Results.BadRequest(new { code = error }),
            "invalid_email" => Results.BadRequest(new { code = error }),
            "email_already_registered" => Results.Conflict(new { code = error }),
            "membership_already_exists" => Results.Conflict(new { code = error }),
            "invalid_credentials" => Results.Unauthorized(),
            "academy_not_found" => Results.NotFound(new { code = error }),
            "registration_invite_only" => Results.Problem(title: "This academy requires an invitation", statusCode: 403),
            _ => Results.BadRequest(new { code = error })
        };
    if (user is null)
        return Results.Problem(title: "Registration did not return an account", statusCode: 503);
    await store.RecordAuditEventAsync(user.Id, request.AcademyId, "student.registered",
        "membership", user.Id.ToString(),
        new JsonObject
        {
            ["status"] = membershipStatus,
            ["emailVerificationRequired"] = !user.EmailConfirmed
        }, ct);
    if (user is { EmailConfirmed: false })
    {
        if (!emailSender.IsConfigured)
            return Results.Problem(
                title: "Email verification delivery is not configured",
                statusCode: StatusCodes.Status503ServiceUnavailable,
                extensions: new Dictionary<string, object?> { ["code"] = "email_verification_delivery_unavailable" });

        var (rawToken, recipient, tokenError) =
            await verificationStore.CreateTokenAsync(request.Email, ct);
        if (tokenError == "database_unavailable" || rawToken is null || recipient is null)
            return Results.Problem(title: "Unable to create an email verification token", statusCode: 503);

        var sent = false;
        try
        {
            sent = await emailSender.SendAsync(recipient, rawToken, ct);
        }
        catch (Exception exception) when (exception is HttpRequestException or TaskCanceledException)
        {
            logger.LogError(exception, "Registration email verification delivery failed");
        }
        if (!sent)
        {
            await verificationStore.RevokeTokenAsync(rawToken, CancellationToken.None);
            return Results.Problem(
                title: "Email verification message could not be delivered",
                statusCode: StatusCodes.Status503ServiceUnavailable,
                extensions: new Dictionary<string, object?> { ["code"] = "email_verification_delivery_failed" });
        }

        return Results.Accepted(value: new
        {
            emailVerificationRequired = true,
            membershipStatus,
            message = "تم إنشاء الحساب. أرسلنا رابط تأكيد إلى بريدك الإلكتروني؛ أكّد البريد ثم سجّل الدخول."
        });
    }
    var refreshToken = await store.CreateRefreshSessionAsync(user!.Id, ct);
    if (refreshToken is null)
        return Results.Problem(title: "Unable to create an authentication session", statusCode: 503);
    return Results.Ok(new
    {
        accessToken = tokens.Create(user),
        refreshToken,
        tokenType = "Bearer",
        expiresIn = 1800,
        membershipStatus,
        user = new { id = user.Id, email = user.Email, displayName = user.DisplayName, role = user.Role }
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
    if (!MembershipEmailPolicy.IsValid(request.Email))
        return Results.Unauthorized();

    var (user, error) = await store.ValidateCredentialsAsync(request.Email, request.Password, ct);
    if (error is not null)
        return error switch
        {
            "database_unavailable" => Results.Problem(title: "Identity database is not configured", statusCode: 503),
            // Invalid password, unknown account, disabled account and lockout intentionally share one response.
            _ => Results.Unauthorized()
        };
    if (user is { EmailConfirmed: false })
        return Results.Problem(
            title: "Email verification is required before sign-in",
            statusCode: StatusCodes.Status403Forbidden,
            extensions: new Dictionary<string, object?> { ["code"] = "email_verification_required" });
    var refreshToken = await store.CreateRefreshSessionAsync(user!.Id, ct);
    if (refreshToken is null)
        return Results.Problem(title: "Unable to create an authentication session", statusCode: 503);
    return Results.Ok(new
    {
        accessToken = tokens.Create(user),
        refreshToken,
        tokenType = "Bearer",
        expiresIn = 1800,
        user = new { id = user.Id, email = user.Email, displayName = user.DisplayName, role = user.Role }
    });
}).RequireRateLimiting("auth");

app.MapPost("/api/v1/auth/refresh", async (
    RefreshTokenRequest request,
    IdentityStore store,
    AuthTokenService tokens,
    CancellationToken ct) =>
{
    var (user, refreshToken, error) =
        await store.RotateRefreshSessionAsync(request.RefreshToken ?? string.Empty, ct);
    if (error == "database_unavailable")
        return Results.Problem(title: "Identity database is not configured", statusCode: 503);
    if (error is not null || user is null || refreshToken is null)
        return Results.Unauthorized();
    if (!user.EmailConfirmed)
    {
        await store.RevokeRefreshSessionAsync(refreshToken, ct);
        return Results.Problem(
            title: "Email verification is required before sign-in",
            statusCode: StatusCodes.Status403Forbidden,
            extensions: new Dictionary<string, object?> { ["code"] = "email_verification_required" });
    }
    return Results.Ok(new
    {
        accessToken = tokens.Create(user),
        refreshToken,
        tokenType = "Bearer",
        expiresIn = 1800,
        user = new { id = user.Id, email = user.Email, displayName = user.DisplayName, role = user.Role }
    });
}).RequireRateLimiting("auth");

app.MapPost("/api/v1/auth/logout", async (
    RefreshTokenRequest request,
    IdentityStore store,
    CancellationToken ct) =>
{
    await store.RevokeRefreshSessionAsync(request.RefreshToken, ct);
    return Results.NoContent();
}).RequireRateLimiting("auth");

app.MapPost("/api/v1/auth/email-verification/request", async (
    EmailVerificationRequest request,
    EmailVerificationStore verificationStore,
    EmailVerificationEmailSender emailSender,
    ILogger<EmailVerificationEmailSender> logger,
    CancellationToken ct) =>
{
    if (!emailSender.IsConfigured)
        return Results.Problem(
            title: "Email verification delivery is not configured",
            statusCode: StatusCodes.Status503ServiceUnavailable,
            extensions: new Dictionary<string, object?> { ["code"] = "email_verification_delivery_unavailable" });

    var (rawToken, recipient, error) =
        await verificationStore.CreateTokenAsync(request.Email ?? string.Empty, ct);
    if (error == "database_unavailable")
        return Results.Problem(title: "Identity database is not configured", statusCode: 503);

    if (rawToken is not null && recipient is not null)
    {
        var sent = false;
        try
        {
            sent = await emailSender.SendAsync(recipient, rawToken, ct);
        }
        catch (Exception exception) when (exception is HttpRequestException or TaskCanceledException)
        {
            logger.LogError(exception, "Email verification delivery failed");
        }
        if (!sent)
        {
            await verificationStore.RevokeTokenAsync(rawToken, CancellationToken.None);
            logger.LogError("Email verification delivery failed; the verification token was revoked.");
        }
    }

    return Results.Accepted(value: new
    {
        message = "إذا كان البريد مرتبطاً بحساب غير مفعّل، فستصلك رسالة لتأكيده. تحقق من صندوق الوارد والبريد غير الهام."
    });
}).RequireRateLimiting("auth");

app.MapPost("/api/v1/auth/email-verification/confirm", async (
    EmailVerificationConfirmRequest request,
    EmailVerificationStore verificationStore,
    CancellationToken ct) =>
{
    var error = await verificationStore.ConfirmTokenAsync(request.Token ?? string.Empty, ct);
    if (error is null)
        return Results.Ok(new { message = "تم تأكيد البريد الإلكتروني. يمكنك تسجيل الدخول الآن." });
    return error switch
    {
        "database_unavailable" => Results.Problem(title: "Identity database is not configured", statusCode: 503),
        _ => Results.BadRequest(new { code = "invalid_or_expired_verification_token" })
    };
}).RequireRateLimiting("auth");

app.MapPost("/api/v1/auth/password-reset/request", async (
    PasswordResetRequest request,
    IdentityStore store,
    PasswordResetEmailSender emailSender,
    ILogger<PasswordResetEmailSender> logger,
    CancellationToken ct) =>
{
    // Fail closed when delivery is not configured; never create an undisclosed reset token.
    if (!emailSender.IsConfigured)
        return Results.Problem(
            title: "Password reset email delivery is not configured",
            statusCode: StatusCodes.Status503ServiceUnavailable,
            extensions: new Dictionary<string, object?> { ["code"] = "password_reset_delivery_unavailable" });

    var (rawToken, recipient, error) =
        await store.CreatePasswordResetTokenAsync(request.Email ?? string.Empty, ct);
    if (error == "database_unavailable")
        return Results.Problem(title: "Identity database is not configured", statusCode: 503);

    if (rawToken is not null && recipient is not null)
    {
        var sent = false;
        try
        {
            sent = await emailSender.SendAsync(recipient, rawToken, ct);
        }
        catch (Exception exception) when (exception is HttpRequestException or TaskCanceledException)
        {
            logger.LogError(exception, "Password reset email delivery failed");
        }

        if (!sent)
        {
            await store.RevokePasswordResetTokenAsync(rawToken, CancellationToken.None);
            logger.LogError("Password reset email could not be delivered; the reset token was revoked.");
        }
    }

    // The same response is returned whether or not the email belongs to an account.
    return Results.Accepted(value: new
    {
        message = "إذا كان البريد مرتبطاً بحساب نشط، فستصلك رسالة تتضمن رابط استعادة صالحاً لمدة 30 دقيقة."
    });
}).RequireRateLimiting("auth");

app.MapPost("/api/v1/auth/password-reset/confirm", async (
    PasswordResetConfirmRequest request,
    IdentityStore store,
    CancellationToken ct) =>
{
    var error = await store.ResetPasswordAsync(
        request.Token ?? string.Empty, request.NewPassword ?? string.Empty, ct);
    if (error is null)
        return Results.Ok(new { message = "تم تغيير كلمة المرور. سجّل الدخول مجدداً." });
    return error switch
    {
        "database_unavailable" => Results.Problem(title: "Identity database is not configured", statusCode: 503),
        "password_policy" => Results.BadRequest(new { code = error, minimumLength = 12 }),
        _ => Results.BadRequest(new { code = "invalid_or_expired_reset_token" })
    };
}).RequireRateLimiting("auth");


app.MapGet("/api/v1/creator/workspace", async (
    CreatorWorkspaceStore creators, IdentityStore identity,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!await identity.IsActiveUserAsync(userId.Value, ct)) return Results.Forbid();
    if (!creators.IsAvailable)
        return Results.Problem(title: "Creator database is not configured", statusCode: 503);
    var workspace = await creators.GetByUserIdAsync(userId.Value, ct);
    return workspace is null ? Results.NotFound(new { code = "creator_workspace_not_found" })
        : Results.Ok(workspace);
}).RequireAuthorization();

app.MapPost("/api/v1/creator/workspace", async (
    CreateCreatorWorkspaceRequest request,
    CreatorWorkspaceStore creators, IdentityStore identity,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!await identity.IsActiveUserAsync(userId.Value, ct)) return Results.Forbid();
    if (!creators.IsAvailable)
        return Results.Problem(title: "Creator database is not configured", statusCode: 503);
    if (!await creators.EnsureEducatorProfileAsync(userId.Value, ct))
        return Results.NotFound(new { code = "educator_profile_unavailable" });

    var (workspace, error) = await creators.CreateWorkspaceAsync(
        userId.Value, request.PublicSlug, request.CreatorTypes ?? Array.Empty<string>(), ct);
    if (error is not null)
        return error switch
        {
            "workspace_already_exists" or "slug_or_workspace_conflict" =>
                Results.Conflict(new { code = error }),
            "database_unavailable" => Results.Problem(title: "Creator database is not configured", statusCode: 503),
            _ => Results.BadRequest(new { code = error })
        };
    await identity.RecordAuditEventAsync(userId, null, "creator.workspace_created",
        "creator_workspace", workspace!.Id.ToString("D"),
        new JsonObject { ["status"] = workspace.Status, ["publicSlug"] = workspace.PublicSlug }, ct);
    return Results.Created("/api/v1/creator/workspace", workspace);
}).RequireAuthorization();

app.MapGet("/api/v1/creator/channels", async (
    CreatorWorkspaceStore creators, IdentityStore identity,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!await identity.IsActiveUserAsync(userId.Value, ct)) return Results.Forbid();
    if (!creators.IsAvailable)
        return Results.Problem(title: "Creator database is not configured", statusCode: 503);
    return Results.Ok(await creators.ListChannelsAsync(userId.Value, ct));
}).RequireAuthorization();

app.MapGet("/api/v1/admin/subscription-plans", async (
    PlatformBillingStore billing, CancellationToken ct) =>
{
    if (!billing.IsAvailable)
        return Results.Problem(title: "Billing database is not configured", statusCode: 503);
    return Results.Ok(await billing.ListPlansAsync(ct));
}).RequireAuthorization("SuperAdmin");

app.MapPost("/api/v1/admin/subscription-plans", async (
    CreatePlatformSubscriptionPlanRequest request, PlatformBillingStore billing,
    IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    if (!billing.IsAvailable)
        return Results.Problem(title: "Billing database is not configured", statusCode: 503);
    var created = await billing.CreatePlanAsync(
        request.PlanKey, request.DisplayName, request.BillingInterval,
        request.CurrencyCode, request.Provider, request.CountryCode,
        request.ProviderProductId, request.AmountMinor, actorId.Value, ct);
    if (created.Error is not null)
        return created.Error switch
        {
            "database_unavailable" => Results.Problem(title: "Billing database is not configured", statusCode: 503),
            "plan_key_already_exists" => Results.Conflict(new { code = created.Error }),
            _ => Results.BadRequest(new { code = created.Error })
        };
    await identity.RecordAuditEventAsync(actorId, null, "billing.subscription_plan_created",
        "subscription_plan", created.Id!.Value.ToString("D"),
        new JsonObject { ["planKey"] = request.PlanKey, ["billingInterval"] = request.BillingInterval,
            ["currencyCode"] = request.CurrencyCode, ["provider"] = request.Provider,
            ["amountMinor"] = request.AmountMinor }, ct);
    return Results.Created("/api/v1/admin/subscription-plans/" + created.Id,
        new { id = created.Id, planKey = request.PlanKey });
}).RequireAuthorization("SuperAdmin");

app.MapPost("/api/v1/admin/subscription-plans/{planId:guid}/prices", async (
    Guid planId, AddPlatformPriceRequest request, PlatformBillingStore billing,
    IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    if (!billing.IsAvailable)
        return Results.Problem(title: "Billing database is not configured", statusCode: 503);
    var error = await billing.AddPriceAsync(
        planId, request.CurrencyCode, request.Provider, request.CountryCode,
        request.ProviderProductId, request.AmountMinor, request.Reason, actorId.Value, ct);
    if (error is not null)
        return error switch
        {
            "database_unavailable" => Results.Problem(title: "Billing database is not configured", statusCode: 503),
            "subscription_plan_not_found" => Results.NotFound(new { code = error }),
            _ => Results.BadRequest(new { code = error })
        };
    await identity.RecordAuditEventAsync(actorId, null, "billing.subscription_price_changed",
        "subscription_plan", planId.ToString("D"),
        new JsonObject { ["currencyCode"] = request.CurrencyCode, ["provider"] = request.Provider,
            ["countryCode"] = request.CountryCode, ["amountMinor"] = request.AmountMinor,
            ["reason"] = request.Reason }, ct);
    return Results.NoContent();
}).RequireAuthorization("SuperAdmin");

app.MapPost("/api/v1/creator/payout-requests", async (
    CreateCreatorPayoutRequest request, CreatorWorkspaceStore creators,
    IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!await identity.IsActiveUserAsync(userId.Value, ct)) return Results.Forbid();
    if (!creators.IsAvailable)
        return Results.Problem(title: "Creator database is not configured", statusCode: 503);
    var created = await creators.CreatePayoutRequestAsync(
        userId.Value, request.CurrencyCode, request.AmountMinor,
        request.PayoutProvider, request.DestinationReference, ct);
    if (created.Error is not null)
        return created.Error switch
        {
            "database_unavailable" => Results.Problem(title: "Creator database is not configured", statusCode: 503),
            "active_creator_workspace_required" => Results.Conflict(new { code = created.Error }),
            "insufficient_available_balance" => Results.Conflict(new { code = created.Error }),
            _ => Results.BadRequest(new { code = created.Error })
        };
    await identity.RecordAuditEventAsync(userId, null, "creator.payout_requested",
        "creator_payout_request", created.RequestId!.Value.ToString("D"),
        new JsonObject { ["currencyCode"] = request.CurrencyCode,
            ["amountMinor"] = request.AmountMinor, ["payoutProvider"] = request.PayoutProvider }, ct);
    return Results.Created("/api/v1/creator/payout-requests/" + created.RequestId,
        new { id = created.RequestId, status = "requested" });
}).RequireAuthorization();

app.MapGet("/api/v1/admin/creator-payout-requests", async (
    string? status, int? limit, int? offset, CreatorWorkspaceStore creators,
    CancellationToken ct) =>
{
    if (!creators.IsAvailable)
        return Results.Problem(title: "Creator database is not configured", statusCode: 503);
    var allowed = new[] { "requested", "under_review", "approved", "processing", "paid", "rejected", "failed", "cancelled" };
    if (!string.IsNullOrWhiteSpace(status) && !allowed.Contains(status, StringComparer.Ordinal))
        return Results.BadRequest(new { code = "invalid_payout_status_filter" });
    if (!CourseOrderListPaginationPolicy.TryResolvePage(limit, offset, out var pageLimit, out var pageOffset))
        return Results.BadRequest(new { code = "invalid_payout_pagination" });
    var requests = await creators.ListAdminPayoutRequestsAsync(status, pageLimit, pageOffset, ct);
    return Results.Ok(new { requests, limit = pageLimit, offset = pageOffset });
}).RequireAuthorization("SuperAdmin");

app.MapPost("/api/v1/admin/creator-payout-requests/{requestId:guid}/review", async (
    Guid requestId, ReviewCreatorPayoutRequest request, CreatorWorkspaceStore creators,
    IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    var reviewerId = ActorId(principal);
    if (reviewerId is null) return Results.Unauthorized();
    if (!await identity.IsActiveUserAsync(reviewerId.Value, ct)) return Results.Forbid();
    if (!creators.IsAvailable)
        return Results.Problem(title: "Creator database is not configured", statusCode: 503);
    var error = await creators.ReviewPayoutRequestAsync(
        requestId, reviewerId.Value, request.Status, request.ProviderPayoutReference, ct);
    if (error is not null)
        return error switch
        {
            "payout_request_not_found" => Results.NotFound(new { code = error }),
            "invalid_payout_transition" or "payout_balance_no_longer_available" =>
                Results.Conflict(new { code = error }),
            "database_unavailable" => Results.Problem(title: "Creator database is not configured", statusCode: 503),
            _ => Results.BadRequest(new { code = error })
        };
    await identity.RecordAuditEventAsync(reviewerId, null, "creator.payout_reviewed",
        "creator_payout_request", requestId.ToString("D"),
        new JsonObject { ["status"] = request.Status,
            ["providerPayoutReference"] = request.ProviderPayoutReference }, ct);
    return Results.NoContent();
}).RequireAuthorization("SuperAdmin");

app.MapGet("/api/v1/creator/finance", async (
    CreatorWorkspaceStore creators, IdentityStore identity,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!await identity.IsActiveUserAsync(userId.Value, ct)) return Results.Forbid();
    if (!creators.IsAvailable)
        return Results.Problem(title: "Creator database is not configured", statusCode: 503);
    var snapshot = await creators.GetFinanceSnapshotAsync(userId.Value, ct);
    return snapshot is null
        ? Results.NotFound(new { code = "creator_workspace_not_found" })
        : Results.Ok(snapshot);
}).RequireAuthorization();

app.MapPost("/api/v1/creator/channels/youtube", async (
    LinkCreatorYouTubeChannelRequest request,
    CreatorWorkspaceStore creators, IdentityStore identity,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!await identity.IsActiveUserAsync(userId.Value, ct)) return Results.Forbid();
    if (!creators.IsAvailable)
        return Results.Problem(title: "Creator database is not configured", statusCode: 503);
    var (channel, error) = await creators.LinkYouTubeChannelAsync(
        userId.Value, request.ExternalChannelId, request.ChannelTitle, request.ChannelUrl, ct);
    if (error is not null)
        return error switch
        {
            "workspace_required" => Results.Conflict(new { code = error }),
            "channel_already_linked" => Results.Conflict(new { code = error }),
            "database_unavailable" => Results.Problem(title: "Creator database is not configured", statusCode: 503),
            _ => Results.BadRequest(new { code = error })
        };
    await identity.RecordAuditEventAsync(userId, null, "creator.youtube_channel_linked",
        "creator_channel", channel!.Id.ToString("D"),
        new JsonObject { ["provider"] = "youtube", ["verificationStatus"] = channel.VerificationStatus }, ct);
    return Results.Created("/api/v1/creator/channels", channel);
}).RequireAuthorization();

app.MapGet("/api/v1/admin/creator-workspaces/review-queue", async (
    CreatorWorkspaceStore creators, CancellationToken ct) =>
{
    if (!creators.IsAvailable)
        return Results.Problem(title: "Creator database is not configured", statusCode: 503);
    return Results.Ok(await creators.ListPendingReviewAsync(ct));
}).RequireAuthorization("SuperAdmin");

app.MapPost("/api/v1/admin/creator-workspaces/{workspaceId:guid}/review", async (
    Guid workspaceId, ReviewCreatorWorkspaceRequest request,
    CreatorWorkspaceStore creators, IdentityStore identity,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    var reviewerId = ActorId(principal);
    if (reviewerId is null) return Results.Unauthorized();
    if (!await identity.IsActiveUserAsync(reviewerId.Value, ct)) return Results.Forbid();
    if (!creators.IsAvailable)
        return Results.Problem(title: "Creator database is not configured", statusCode: 503);
    var error = await creators.ReviewWorkspaceAsync(
        workspaceId, reviewerId.Value, request.Decision, request.Notes, ct);
    if (error is not null)
        return error switch
        {
            "workspace_not_found" => Results.NotFound(new { code = error }),
            "workspace_not_awaiting_review" or "creator_cannot_review_own_workspace" =>
                Results.Conflict(new { code = error }),
            "review_rejection_reason_required" => Results.BadRequest(new { code = error }),
            "review_notes_too_long" => Results.BadRequest(new { code = error }),
            "invalid_review_decision" => Results.BadRequest(new { code = error }),
            "database_unavailable" => Results.Problem(title: "Creator database is not configured", statusCode: 503),
            _ => Results.BadRequest(new { code = error })
        };
    await identity.RecordAuditEventAsync(reviewerId, null,
        request.Decision == "approve" ? "creator.workspace_approved" : "creator.workspace_rejected",
        "creator_workspace", workspaceId.ToString("D"),
        new JsonObject { ["decision"] = request.Decision, ["notes"] = request.Notes?.Trim() }, ct);
    return Results.Ok(new { id = workspaceId, status = request.Decision == "approve" ? "active" : "rejected" });
}).RequireAuthorization("SuperAdmin");

app.MapPost("/api/v1/creator/workspace/resubmit", async (
    CreatorWorkspaceStore creators, IdentityStore identity,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!await identity.IsActiveUserAsync(userId.Value, ct)) return Results.Forbid();
    if (!creators.IsAvailable)
        return Results.Problem(title: "Creator database is not configured", statusCode: 503);
    var error = await creators.ResubmitWorkspaceAsync(userId.Value, ct);
    if (error is not null)
        return error switch
        {
            "workspace_not_found" => Results.NotFound(new { code = error }),
            "workspace_not_resubmittable" => Results.Conflict(new { code = error }),
            "database_unavailable" => Results.Problem(title: "Creator database is not configured", statusCode: 503),
            _ => Results.BadRequest(new { code = error })
        };
    await identity.RecordAuditEventAsync(userId, null, "creator.workspace_resubmitted",
        "creator_workspace", userId.Value.ToString("D"), null, ct);
    return Results.Ok(new { status = "pending_review" });
}).RequireAuthorization();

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
}).RequireAuthorization().RequireRateLimiting("sensitive-account");

app.MapGet("/api/v1/auth/me", async (ClaimsPrincipal principal, IdentityStore store, InstitutionStore institutions, CancellationToken ct) =>
{
    var subject = principal.FindFirstValue(ClaimTypes.NameIdentifier);
    if (!Guid.TryParse(subject, out var id)) return Results.Unauthorized();
    var user = await store.FindByIdAsync(id, ct);
    return user is null
        ? Results.Unauthorized()
        : Results.Ok(new {
            id = user.Id,
            email = user.Email,
            displayName = user.DisplayName,
            role = user.Role,
            emailConfirmed = user.EmailConfirmed,
            memberships = await store.GetUserMembershipsAsync(id, ct),
            institutions = await institutions.ListForUserAsync(id, ct),
            institutionInvitations = await institutions.ListInvitationsForUserAsync(id, ct)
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

app.MapGet("/api/v1/learning/orders", async (
    int? limit, int? offset, ClaimsPrincipal principal, IdentityStore identity, CancellationToken ct) =>
{
    var learnerId = ActorId(principal);
    if (learnerId is null) return Results.Unauthorized();
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is not configured", statusCode: 503);
    if (!CourseOrderListPaginationPolicy.TryResolvePage(limit, offset, out var pageSize, out var pageOffset))
        return Results.BadRequest(new
        {
            code = "invalid_order_pagination",
            minimumLimit = 1,
            maximumLimit = CourseOrderListPaginationPolicy.MaximumLimit,
            minimumOffset = 0,
            maximumOffset = CourseOrderListPaginationPolicy.MaximumOffset
        });
    // Fetch one extra row even at the maximum page size so hasMore remains
    // accurate for clients requesting 100 rows per page.
    var page = await identity.ListLearnerCourseOrdersAsync(
        learnerId.Value, pageSize + 1, pageOffset, ct);
    var hasMore = page.Count > pageSize;
    var orders = hasMore ? page.Take(pageSize).ToArray() : page.ToArray();
    return Results.Ok(new { count = orders.Length, limit = pageSize, offset = pageOffset, hasMore, orders });
}).RequireAuthorization().RequireRateLimiting("course-orders");

app.MapGet("/api/v1/learning/orders/{orderId:guid}", async (
    Guid orderId, ClaimsPrincipal principal, IdentityStore identity, CancellationToken ct) =>
{
    var learnerId = ActorId(principal);
    if (learnerId is null) return Results.Unauthorized();
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is not configured", statusCode: 503);
    var order = await identity.GetCourseOrderAsync(learnerId.Value, orderId, ct);
    return order is null ? Results.NotFound(new { code = "course_order_not_found" }) : Results.Ok(order);
}).RequireAuthorization().RequireRateLimiting("course-orders");

app.MapGet("/api/v1/admin/academies/{academyId}/orders", async (
    string academyId, string? status, int? limit, int? offset,
    ClaimsPrincipal principal, IdentityStore identity, CancellationToken ct) =>
{
    var reviewerId = ActorId(principal);
    if (reviewerId is null) return Results.Unauthorized();
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is not configured", statusCode: 503);
    if (!CourseOrderListPaginationPolicy.TryResolvePage(limit, offset, out var pageSize, out var pageOffset))
        return Results.BadRequest(new
        {
            code = "invalid_order_pagination",
            minimumLimit = 1,
            maximumLimit = CourseOrderListPaginationPolicy.MaximumLimit,
            minimumOffset = 0,
            maximumOffset = CourseOrderListPaginationPolicy.MaximumOffset
        });
    var allowedStatuses = new[]
    {
        "pending_payment", "pending_manual_review", "paid", "failed",
        "cancelled", "partially_refunded", "refunded"
    };
    if (status is not null && !allowedStatuses.Contains(status, StringComparer.Ordinal))
        return Results.BadRequest(new { code = "invalid_order_status" });
    var globalRole = await identity.GetActiveUserRoleAsync(reviewerId.Value, ct);
    if (globalRole != "super_admin" &&
        !await identity.HasAcademyRoleAsync(
            reviewerId.Value, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var page = await identity.ListAcademyCourseOrdersAsync(
        reviewerId.Value, academyId, status, pageSize + 1, pageOffset, ct);
    var hasMore = page.Count > pageSize;
    var orders = hasMore ? page.Take(pageSize).ToArray() : page;
    return Results.Ok(new { academyId, count = orders.Count, limit = pageSize, offset = pageOffset, hasMore, orders });
}).RequireAuthorization().RequireRateLimiting("course-orders");

app.MapPost("/api/v1/admin/academies/{academyId}/orders/{orderId:guid}/manual-review", async (
    string academyId, Guid orderId, ReviewManualCheckoutRequest request,
    ClaimsPrincipal principal, IdentityStore identity, CancellationToken ct) =>
{
    var reviewerId = ActorId(principal);
    if (reviewerId is null) return Results.Unauthorized();
    if (!ManualCourseOrderReviewPolicy.IsValid(request.Decision, request.Note))
        return Results.BadRequest(new { code = "invalid_manual_review" });
    var globalRole = await identity.GetActiveUserRoleAsync(reviewerId.Value, ct);
    if (globalRole != "super_admin" &&
        !await identity.HasAcademyRoleAsync(
            reviewerId.Value, academyId, ["academy_admin"], ct))
        return Results.Forbid();

    var error = await identity.ReviewManualCourseOrderAsync(
        orderId, academyId, reviewerId.Value, request.Decision, request.Note?.Trim(), ct);
    if (error is not null)
        return error switch
        {
            "database_unavailable" => Results.Problem(title: "Identity database is not configured", statusCode: 503),
            "order_not_reviewable_or_reviewer_forbidden" or "learner_membership_not_active" => Results.Conflict(new { code = error }),
            "manual_review_conflict" or "enrollment_payment_link_conflict" or "enrollment_state_conflict" or "order_items_invalid" => Results.Conflict(new { code = error }),
            _ => Results.BadRequest(new { code = error })
        };

    return Results.Ok(new
    {
        orderId,
        status = request.Decision == "approve" ? "paid" : "failed",
        enrollmentCreated = request.Decision == "approve"
    });
}).RequireAuthorization().RequireRateLimiting("course-orders");

app.MapGet("/api/v1/learning/wallet", async (
    ClaimsPrincipal principal, StudentWalletStore wallets, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!wallets.IsAvailable)
        return Results.Problem(title: "Wallet database is not configured", statusCode: 503);
    return Results.Ok(await wallets.GetSnapshotAsync(userId.Value, ct));
}).RequireAuthorization().RequireRateLimiting("course-orders");

app.MapPost("/api/v1/admin/users/{userId:guid}/wallet/credits", async (
    Guid userId, CreateStudentWalletCreditRequest request, ClaimsPrincipal principal,
    StudentWalletStore wallets, IConfiguration configuration, CancellationToken ct) =>
{
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    if (!wallets.IsAvailable)
        return Results.Problem(title: "Wallet database is not configured", statusCode: 503);

    var allowedCurrencies = configuration.GetSection("Payments:AllowedCurrencies")
        .GetChildren()
        .Select(entry => entry.Value?.Trim().ToUpperInvariant())
        .OfType<string>()
        .Where(code => code.Length > 0)
        .ToHashSet(StringComparer.Ordinal);
    if (allowedCurrencies.Count == 0)
        return Results.Problem(
            title: "Wallet currency allowlist is not configured",
            detail: "Configure Payments:AllowedCurrencies before issuing wallet credits.",
            statusCode: StatusCodes.Status503ServiceUnavailable);

    var currencyCode = request.CurrencyCode?.Trim().ToUpperInvariant() ?? string.Empty;
    if (!allowedCurrencies.Contains(currencyCode))
        return Results.UnprocessableEntity(new { code = "wallet_currency_not_allowed" });

    var result = await wallets.CreditAsync(
        actorId.Value, userId, currencyCode, request.AmountMinor,
        request.IdempotencyKey?.Trim() ?? string.Empty,
        request.Note?.Trim() ?? string.Empty,
        request.ExternalReference?.Trim(), ct);

    if (result.Error is not null)
        return result.Error switch
        {
            "database_unavailable" => Results.Problem(title: "Wallet database is not configured", statusCode: 503),
            "active_student_not_found" => Results.NotFound(new { code = result.Error }),
            "idempotency_key_conflict" or "wallet_balance_conflict" or "wallet_balance_limit_exceeded" =>
                Results.Conflict(new { code = result.Error }),
            _ => Results.BadRequest(new { code = result.Error })
        };

    return Results.Ok(new
    {
        transactionId = result.TransactionId,
        userId,
        currencyCode,
        amountMinor = request.AmountMinor,
        balanceMinor = result.BalanceMinor,
        replayed = result.Replayed
    });
}).RequireAuthorization("SuperAdmin").RequireRateLimiting("sensitive-account");

app.MapPost("/api/v1/learning/checkout/wallet", async (
    CreateWalletCheckoutRequest request, HttpRequest httpRequest, ClaimsPrincipal principal,
    StudentWalletStore wallets, CourseContentStore content, IConfiguration configuration,
    CancellationToken ct) =>
{
    var learnerId = ActorId(principal);
    if (learnerId is null) return Results.Unauthorized();
    if (string.IsNullOrWhiteSpace(request.AcademyId) || request.AcademyId.Length > 128
        || string.IsNullOrWhiteSpace(request.CourseId) || request.CourseId.Length > 128)
        return Results.BadRequest(new { code = "invalid_checkout_request" });

    var idempotencyKey = httpRequest.Headers["Idempotency-Key"].ToString().Trim();
    if (idempotencyKey.Length is < 8 or > 128)
        return Results.BadRequest(new { code = "idempotency_key_required" });

    if (!wallets.IsAvailable)
        return Results.Problem(title: "Wallet database is not configured", statusCode: 503);

    var course = await content.ReadCourseAsync(request.AcademyId, request.CourseId, ct);
    if (course is null) return Results.NotFound(new { code = "published_course_not_found" });

    var allowedCurrencies = configuration.GetSection("Payments:AllowedCurrencies")
        .GetChildren()
        .Select(entry => entry.Value?.Trim().ToUpperInvariant())
        .OfType<string>()
        .Where(code => code.Length > 0)
        .ToHashSet(StringComparer.Ordinal);
    if (allowedCurrencies.Count == 0)
        return Results.Problem(
            title: "Wallet currency allowlist is not configured",
            detail: "Configure Payments:AllowedCurrencies before accepting wallet checkout.",
            statusCode: StatusCodes.Status503ServiceUnavailable);

    if (!CourseCheckoutPricingPolicy.TryResolve(
            course, request.CourseId, out var price, out var pricingError, allowedCurrencies))
        return Results.Json(new { code = pricingError }, statusCode: 422);

    var result = await wallets.CheckoutCourseAsync(
        learnerId.Value, request.AcademyId, request.CourseId, idempotencyKey, price!, ct);

    if (result.Error is not null)
        return result.Error switch
        {
            "database_unavailable" => Results.Problem(title: "Wallet database is not configured", statusCode: 503),
            "active_student_membership_required" => Results.Forbid(),
            "insufficient_wallet_balance" => Results.Conflict(new
            {
                code = result.Error,
                currencyCode = price!.CurrencyCode,
                requiredAmountMinor = price.TotalMinor,
                availableBalanceMinor = result.BalanceMinor ?? 0
            }),
            "course_enrollment_exists" or "enrollment_state_conflict"
                or "idempotency_key_conflict" or "checkout_order_pending"
                or "wallet_balance_conflict" or "wallet_settlement_conflict" =>
                Results.Conflict(new { code = result.Error }),
            _ => Results.BadRequest(new { code = result.Error })
        };

    var response = new
    {
        orderId = result.OrderId,
        status = result.Status,
        paymentMethod = "wallet",
        currencyCode = price!.CurrencyCode,
        subtotalMinor = price.AmountMinor,
        discountMinor = price.DiscountMinor,
        totalMinor = price.TotalMinor,
        balanceAfterMinor = result.BalanceMinor,
        replayed = result.Replayed,
        enrollmentCreated = result.EnrollmentId is not null,
        enrollmentId = result.EnrollmentId
    };
    return result.Replayed
        ? Results.Ok(response)
        : Results.Created($"/api/v1/learning/orders/{result.OrderId}", response);
}).RequireAuthorization().RequireRateLimiting("course-orders");

app.MapPost("/api/v1/learning/checkout/manual", async (
    CreateManualCheckoutRequest request, HttpRequest httpRequest, ClaimsPrincipal principal,
    IdentityStore identity, CourseContentStore content, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (string.IsNullOrWhiteSpace(request.AcademyId) || request.AcademyId.Length > 128
        || string.IsNullOrWhiteSpace(request.CourseId) || request.CourseId.Length > 128
        || !ManualCheckoutEvidencePolicy.IsValid(request.PaymentMethod, request.EvidenceReference))
        return Results.BadRequest(new { code = "invalid_checkout_request" });

    var idempotencyKey = httpRequest.Headers["Idempotency-Key"].ToString().Trim();
    if (idempotencyKey.Length is < 8 or > 128)
        return Results.BadRequest(new { code = "idempotency_key_required" });

    var course = await content.ReadCourseAsync(request.AcademyId, request.CourseId, ct);
    if (course is null) return Results.NotFound(new { code = "published_course_not_found" });

    // Paid checkout fails closed until the deployment explicitly configures the
    // ISO 4217 currencies it supports for manual collection and reconciliation.
    var allowedCurrencies = builder.Configuration.GetSection("Payments:AllowedCurrencies")
        .GetChildren()
        .Select(entry => entry.Value?.Trim().ToUpperInvariant())
        .OfType<string>()
        .Where(code => code.Length > 0)
        .ToHashSet(StringComparer.Ordinal);
    if (allowedCurrencies.Count == 0)
        return Results.Problem(
            title: "Payment currency allowlist is not configured",
            detail: "Configure Payments:AllowedCurrencies before accepting paid checkout requests.",
            statusCode: StatusCodes.Status503ServiceUnavailable);

    if (!CourseCheckoutPricingPolicy.TryResolve(
            course, request.CourseId, out var resolvedPrice, out var pricingError, allowedCurrencies))
        return Results.Json(new { code = pricingError }, statusCode: 422);

    var currencyCode = resolvedPrice!.CurrencyCode;
    var amountMinor = resolvedPrice.AmountMinor;
    var discountMinor = resolvedPrice.DiscountMinor;
    var titleJson = resolvedPrice.TitleJson;
    var snapshotJson = resolvedPrice.SnapshotJson;

    var result = await identity.CreateManualCourseOrderAsync(
        userId.Value, request.AcademyId, request.CourseId, request.PaymentMethod,
        idempotencyKey, currencyCode, amountMinor, discountMinor,
        titleJson, snapshotJson, request.EvidenceReference?.Trim(), ct);

    if (result.Error is not null)
        return result.Error switch
        {
            "database_unavailable" => Results.Problem(title: "Identity database is not configured", statusCode: 503),
            "active_student_membership_required" => Results.Forbid(),
            "course_enrollment_exists" or "enrollment_state_conflict" or "idempotency_key_conflict" or "checkout_order_pending" => Results.Conflict(new { code = result.Error }),
            _ => Results.BadRequest(new { code = result.Error })
        };

    var response = new
    {
        orderId = result.OrderId,
        status = result.Status,
        paymentMethod = request.PaymentMethod,
        currencyCode,
        subtotalMinor = amountMinor,
        discountMinor,
        totalMinor = amountMinor - discountMinor,
        replayed = result.Replayed,
        enrollmentCreated = false
    };
    return result.Replayed
        ? Results.Ok(response)
        : Results.Created($"/api/v1/learning/orders/{result.OrderId}", response);
}).RequireAuthorization().RequireRateLimiting("course-orders");

app.MapPost("/api/v1/learning/enrollments", async (
    CreateEnrollmentRequest request, ClaimsPrincipal principal, IdentityStore identity,
    CourseContentStore content, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var course = await content.ReadCourseAsync(request.AcademyId, request.CourseId, ct);
    if (course is null) return Results.NotFound(new { code = "published_course_not_found" });

    // Never create an enrollment for a paid or ambiguously priced course.
    // Checkout/settlement must release paid enrollment through a trusted server path.
    using (var courseDocument = JsonDocument.Parse(course))
    {
        var root = courseDocument.RootElement;
        if (!root.TryGetProperty("pricing", out var pricing)
            || pricing.ValueKind != JsonValueKind.Object
            || !pricing.TryGetProperty("isFree", out var isFree)
            || isFree.ValueKind != JsonValueKind.True
            || !pricing.TryGetProperty("amountMinor", out var amount)
            || amount.ValueKind != JsonValueKind.Number
            || !amount.TryGetInt64(out var amountMinor)
            || amountMinor != 0
            || (pricing.TryGetProperty("discountMinor", out var discount)
                && (discount.ValueKind != JsonValueKind.Number
                    || !discount.TryGetInt64(out var discountMinor)
                    || discountMinor != 0))
            || !pricing.TryGetProperty("currencyCode", out var currency)
            || currency.ValueKind != JsonValueKind.String
            || currency.GetString() is not { Length: 3 } currencyCode
            || currencyCode.Any(character => character is < 'A' or > 'Z'))
        {
            return Results.Json(
                new { code = "course_checkout_required" },
                statusCode: StatusCodes.Status402PaymentRequired);
        }
    }

    var (enrollmentId, error) = await identity.CreateEnrollmentAsync(
        userId.Value, request.AcademyId, request.CourseId, ct);
    if (error is not null)
        return error switch
        {
            "database_unavailable" => Results.Problem(title: "Identity database is not configured", statusCode: 503),
            "enrollment_state_conflict" => Results.Conflict(new { code = error }),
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
}).RequireAuthorization().RequireRateLimiting("learning-progress");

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
}).RequireAuthorization().RequireRateLimiting("learning-progress");


app.MapPost("/api/v1/learning/enrollments/{enrollmentId:guid}/academies/{academyId}/courses/{courseId}/assessments/{assessmentId}/attempts", async (
    Guid enrollmentId, string academyId, string courseId, string assessmentId,
    SubmitAssessmentRequest request, ClaimsPrincipal principal, CourseContentStore content,
    AssessmentGradingService grader, IdentityStore identity, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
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
    catch (InvalidOperationException)
    {
        return Results.Forbid();
    }
}).RequireAuthorization().RequireRateLimiting("assessment-submit");

app.MapPost("/api/v1/learning/enrollments/{enrollmentId:guid}/academies/{academyId}/courses/{courseId}/levels/{levelId}/assessments/{assessmentId}/attempts", async (
    Guid enrollmentId, string academyId, string courseId, string levelId, string assessmentId,
    SubmitAssessmentRequest request, ClaimsPrincipal principal, CourseContentStore content,
    AssessmentGradingService grader, IdentityStore identity, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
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
    catch (InvalidOperationException)
    {
        return Results.Forbid();
    }
}).RequireAuthorization().RequireRateLimiting("assessment-submit");



// Public documents contain catalogue metadata only. Private lesson assets and all
// authoring, learner and institution operations must be protected by authorization.
app.MapGet("/api/v1/catalog/academies", async (IdentityStore identity, CancellationToken ct) =>
{
    if (!identity.IsAvailable)
        return Results.Problem(title: "Academy database is not configured", statusCode: 503);
    return Results.Ok(await identity.ListActiveAcademiesAsync(ct));
});

app.MapGet("/api/v1/catalog/courses", async (CourseContentStore store, CancellationToken ct) =>
{
    try
    {
        var json = await store.ReadCatalogAsync(ct);
        return json is null
            ? Results.NotFound(new { code = "catalog_not_seeded" })
            : Results.Content(json, "application/json; charset=utf-8");
    }
    catch (System.Text.Json.JsonException)
    {
        return Results.Problem(title: "Catalogue document is invalid", statusCode: StatusCodes.Status500InternalServerError);
    }
});

app.MapGet("/api/v1/admin/academies/{academyId}/content-documents/migration-preview", async (
    string academyId, ClaimsPrincipal principal, IdentityStore identity,
    ContentDocumentMigrationPreviewStore migrationPreview, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();

    try
    {
        var report = await migrationPreview.PreviewAsync(academyId, ct);
        return Results.Ok(report);
    }
    catch (InvalidOperationException exception) when (exception.Message == "database_unavailable")
    {
        return Results.Problem(
            title: "PostgreSQL is unavailable for the content migration preview",
            statusCode: StatusCodes.Status503ServiceUnavailable);
    }
    catch (InvalidOperationException exception) when (
        exception.Message is "invalid_academy_id" or "unsafe_content_path" or "content_files_unavailable")
    {
        return Results.BadRequest(new { code = exception.Message });
    }
}).RequireAuthorization();

app.MapPost("/api/v1/admin/academies/{academyId}/content-documents/backfill", async (
    string academyId, ContentDocumentBackfillRequest request,
    ClaimsPrincipal principal, IdentityStore identity,
    ContentDocumentMigrationPreviewStore migrationPreview, CancellationToken ct) =>
{
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();

    try
    {
        var report = await migrationPreview.BackfillMissingAsync(
            academyId, actorId.Value, request.Apply, ct);
        if (request.Apply && report.InsertedCourses + report.InsertedLevels > 0)
        {
            await identity.RecordAuditEventAsync(
                actorId, academyId, "content.migration.backfill",
                "content_migration", academyId,
                new JsonObject
                {
                    ["insertedCourses"] = report.InsertedCourses,
                    ["insertedLevels"] = report.InsertedLevels,
                    ["skippedCourses"] = report.SkippedCourses
                }, ct);
        }
        return Results.Ok(report);
    }
    catch (InvalidOperationException exception) when (
        exception.Message is "database_unavailable" or "invalid_academy_id" or "invalid_backfill_actor"
            or "unsafe_content_path" or "content_files_unavailable" or "file_changed_during_backfill"
            or "backfill_limit_exceeded")
    {
        if (exception.Message == "database_unavailable")
            return Results.Problem(title: "Database is unavailable", statusCode: StatusCodes.Status503ServiceUnavailable);
        if (exception.Message == "file_changed_during_backfill")
            return Results.Conflict(new { code = exception.Message });
        if (exception.Message == "backfill_limit_exceeded")
            return Results.StatusCode(StatusCodes.Status413PayloadTooLarge);
        return Results.BadRequest(new { code = exception.Message });
    }
    catch (Npgsql.NpgsqlException)
    {
        return Results.Problem(title: "Database is unavailable", statusCode: StatusCodes.Status503ServiceUnavailable);
    }
}).RequireAuthorization();

app.MapGet("/api/v1/academies/{academyId}/courses/{courseId}", async (
    string academyId, string courseId, CourseContentStore store, CancellationToken ct) =>
{
    try
    {
        var json = await store.ReadCourseAsync(academyId, courseId, ct);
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
        var json = await store.ReadLevelAsync(academyId, courseId, levelId, ct);
        return json is null
            ? Results.NotFound(new { code = "level_not_found" })
            : Results.Content(json, "application/json; charset=utf-8");
    }
    catch (System.Text.Json.JsonException)
    {
        return Results.Problem(title: "Level document is invalid", statusCode: StatusCodes.Status500InternalServerError);
    }
});



app.MapGet("/api/v1/academies/{academyId}/courses/{courseId}/concepts", async (
    string academyId, string courseId, string? locales,
    ClaimsPrincipal principal, IdentityStore identity, EducatorStore educators,
    ContentAuthoringStore authoring, CourseContentStore courses,
    CurriculumImportBatchStore concepts, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    var includeDrafts = false;
    var canRead = false;

    if (userId is Guid actorId
        && await identity.IsActiveUserAsync(actorId, ct)
        && await identity.IsAcademyActiveAsync(academyId, ct))
    {
        includeDrafts = await CanAccessCourseAsync(
            principal, identity, educators, authoring, academyId, courseId, ct);
        canRead = includeDrafts
            || await identity.HasActiveCourseEnrollmentAsync(actorId, academyId, courseId, ct);
    }

    // Public visitors (and signed-in learners without a private enrollment)
    // can only read concepts attached to an actually published public course.
    if (!canRead)
    {
        var publicCourse = await courses.ReadCourseAsync(academyId, courseId, ct);
        if (publicCourse is null)
            return userId is null
                ? Results.NotFound(new { code = "course_not_found" })
                : Results.Forbid();
    }

    var visibleLocales = (locales ?? "ar,tr,en")
        .Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
        .Distinct(StringComparer.OrdinalIgnoreCase)
        .Take(12)
        .ToArray();
    var items = await concepts.ListCourseConceptsAsync(
        academyId, courseId, visibleLocales, includeDrafts, ct);
    return Results.Ok(new { items });
}).AllowAnonymous().RequireRateLimiting("media-access");

app.MapGet("/api/v1/learning/enrollments/{enrollmentId:guid}/academies/{academyId}/courses/{courseId}/concepts/{conceptId:guid}/progress", async (
    Guid enrollmentId, string academyId, string courseId, Guid conceptId, string locale,
    IdentityStore identity, CurriculumImportBatchStore concepts,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!await identity.HasActiveEnrollmentAsync(
            userId.Value, enrollmentId, academyId, courseId, ct))
        return Results.Forbid();
    try
    {
        var progress = await concepts.GetVocabularyProgressAsync(
            userId.Value, conceptId, locale, ct);
        return Results.Ok(progress);
    }
    catch (InvalidOperationException exception) when (exception.Message == "database_unavailable")
    {
        return Results.Problem(title: "Database is unavailable", statusCode: 503);
    }
    catch (InvalidOperationException exception)
    {
        return Results.BadRequest(new { code = exception.Message });
    }
}).RequireAuthorization();

app.MapPut("/api/v1/learning/enrollments/{enrollmentId:guid}/academies/{academyId}/courses/{courseId}/concepts/{conceptId:guid}/progress", async (
    Guid enrollmentId, string academyId, string courseId, Guid conceptId,
    UpdateVocabularyProgressRequest request, IdentityStore identity,
    CurriculumImportBatchStore concepts, ClaimsPrincipal principal, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!await identity.HasActiveEnrollmentAsync(
            userId.Value, enrollmentId, academyId, courseId, ct))
        return Results.Forbid();
    try
    {
        var progress = await concepts.SaveVocabularyProgressAsync(
            userId.Value, academyId, courseId, conceptId,
            request.Locale, request.Status, ct);
        await identity.RecordAuditEventAsync(userId, academyId,
            "vocabulary.progress_updated", "vocabulary_concept", conceptId.ToString("D"),
            new JsonObject
            {
                ["courseId"] = courseId,
                ["locale"] = request.Locale,
                ["status"] = request.Status
            }, ct);
        return Results.Ok(progress);
    }
    catch (KeyNotFoundException)
    {
        return Results.NotFound(new { code = "vocabulary_concept_not_in_course" });
    }
    catch (InvalidOperationException exception) when (exception.Message == "database_unavailable")
    {
        return Results.Problem(title: "Database is unavailable", statusCode: 503);
    }
    catch (InvalidOperationException exception)
    {
        return Results.BadRequest(new { code = exception.Message });
    }
}).RequireAuthorization();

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


app.MapPost("/api/v1/admin/academies/{academyId}/invitations", async (
    string academyId, CreateAcademyInvitationRequest request, IdentityStore store,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, store, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    var lifetimeDays = request.LifetimeDays ?? 7;
    var created = await store.CreateAcademyInvitationAsync(
        academyId, request.Email, request.Role, actorId.Value,
        TimeSpan.FromDays(lifetimeDays), ct);
    if (created.Error is not null)
        return created.Error switch
        {
            "database_unavailable" => Results.Problem(title: "Identity database is not configured", statusCode: 503),
            "invalid_email" => Results.BadRequest(new { code = created.Error }),
            "invalid_membership_role" => Results.BadRequest(new { code = created.Error }),
            "invalid_invitation_lifetime" => Results.BadRequest(new { code = created.Error }),
            "pending_invitation_exists" => Results.Conflict(new { code = created.Error }),
            "academy_not_found" => Results.NotFound(new { code = created.Error }),
            _ => Results.BadRequest(new { code = created.Error })
        };
    await store.RecordAuditEventAsync(actorId, academyId, "academy.invitation_created",
        "academy_invitation", created.Id!.Value.ToString("D"),
        new JsonObject { ["email"] = request.Email, ["role"] = request.Role, ["lifetimeDays"] = lifetimeDays }, ct);
    // The raw secret is returned only once. Share it with the intended recipient
    // through an approved channel; only its hash is persisted.
    return Results.Created($"/api/v1/admin/academies/{academyId}/invitations/{created.Id}",
        new { id = created.Id, email = request.Email, role = request.Role,
            token = created.Token, expiresInDays = lifetimeDays });
}).RequireAuthorization();

app.MapGet("/api/v1/admin/academies/{academyId}/invitations", async (
    string academyId, IdentityStore store, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, store, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    return Results.Ok(await store.ListAcademyInvitationsAsync(academyId, ct));
}).RequireAuthorization();

app.MapPost("/api/v1/admin/academies/{academyId}/invitations/{invitationId:guid}/revoke", async (
    string academyId, Guid invitationId, IdentityStore store,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, store, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var error = await store.RevokeAcademyInvitationAsync(academyId, invitationId, ct);
    if (error is not null)
        return error == "database_unavailable"
            ? Results.Problem(title: "Identity database is not configured", statusCode: 503)
            : Results.Conflict(new { code = error });
    await store.RecordAuditEventAsync(ActorId(principal), academyId, "academy.invitation_revoked",
        "academy_invitation", invitationId.ToString("D"), null, ct);
    return Results.NoContent();
}).RequireAuthorization();

app.MapPost("/api/v1/admin/academies/{academyId}/invitations/{invitationId:guid}/resend", async (
    string academyId, Guid invitationId, ResendAcademyInvitationRequest request,
    IdentityStore store, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, store, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    var lifetimeDays = request.LifetimeDays ?? 7;
    var resent = await store.ResendAcademyInvitationAsync(
        academyId, invitationId, TimeSpan.FromDays(lifetimeDays), ct);
    if (resent.Error is not null)
        return resent.Error switch
        {
            "database_unavailable" => Results.Problem(title: "Identity database is not configured", statusCode: 503),
            "invalid_invitation_lifetime" => Results.BadRequest(new { code = resent.Error }),
            "pending_invitation_exists" => Results.Conflict(new { code = resent.Error }),
            "invitation_not_resendable" => Results.Conflict(new { code = resent.Error }),
            _ => Results.BadRequest(new { code = resent.Error })
        };
    await store.RecordAuditEventAsync(actorId, academyId, "academy.invitation_resent",
        "academy_invitation", invitationId.ToString("D"),
        new JsonObject { ["email"] = resent.Email, ["lifetimeDays"] = lifetimeDays }, ct);
    return Results.Ok(new {
        id = invitationId, email = resent.Email, role = resent.Role,
        token = resent.Token, expiresInDays = lifetimeDays
    });
}).RequireAuthorization();

app.MapPost("/api/v1/academy-invitations/accept", async (
    AcceptAcademyInvitationRequest request, IdentityStore store,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    var accepted = await store.AcceptAcademyInvitationAsync(userId.Value, request.Token, ct);
    if (accepted.Error is not null)
        return accepted.Error switch
        {
            "database_unavailable" => Results.Problem(title: "Identity database is not configured", statusCode: 503),
            "invitation_or_account_not_found" => Results.NotFound(new { code = accepted.Error }),
            "verified_matching_account_required" => Results.Forbid(),
            "membership_already_exists" or "invitation_not_usable" or "invitation_expired" =>
                Results.Conflict(new { code = accepted.Error }),
            _ => Results.BadRequest(new { code = accepted.Error })
        };
    await store.RecordAuditEventAsync(userId, accepted.AcademyId, "academy.invitation_accepted",
        "membership", userId.Value.ToString("D"), null, ct);
    return Results.Ok(new { academyId = accepted.AcademyId, status = "active" });
}).RequireAuthorization().RequireRateLimiting("auth");

app.MapPost("/api/v1/admin/academies/{academyId}/courses", async (
    string academyId, JsonObject course, ContentAuthoringStore content,
    IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    var provenance = course["provenance"] as JsonObject;
    if (provenance is null)
    {
        provenance = new JsonObject();
        course["provenance"] = provenance;
    }
    provenance["createdByUserId"] = actorId.Value.ToString("D");
    var result = await content.CreateCourseAsync(academyId, course, ct);
    if (!result.Success) return ToWriteResult(result);
    var createdCourseId = result.Document?["id"]?.ToString() ?? "unknown";
    await identity.RecordAuditEventAsync(ActorId(principal), academyId, "course.created", "course",
        createdCourseId, null, ct);
    return Results.Created($"/api/v1/academies/{academyId}/courses/{createdCourseId}", result.Document);
}).RequireAuthorization();



app.MapPost("/api/v1/admin/academies/{academyId}/curriculum-imports/preview", async (
    string academyId, HttpRequest request, CurriculumPackageInspector inspector,
    ContentAuthoringStore authoring, IdentityStore identity, ClaimsPrincipal principal,
    CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();

    if (request.ContentLength is > 0 && request.ContentLength > maxCurriculumArchiveBytes)
        return Results.StatusCode(StatusCodes.Status413PayloadTooLarge);
    if (request.ContentType is null
        || !(request.ContentType.StartsWith("application/zip", StringComparison.OrdinalIgnoreCase)
            || request.ContentType.StartsWith("application/x-zip-compressed", StringComparison.OrdinalIgnoreCase)))
        return Results.StatusCode(StatusCodes.Status415UnsupportedMediaType);

    await using var archiveBuffer = new MemoryStream();
    var buffer = new byte[64 * 1024];
    while (true)
    {
        var read = await request.Body.ReadAsync(buffer.AsMemory(), ct);
        if (read == 0) break;
        if (archiveBuffer.Length + read > maxCurriculumArchiveBytes)
            return Results.StatusCode(StatusCodes.Status413PayloadTooLarge);
        await archiveBuffer.WriteAsync(buffer.AsMemory(0, read), ct);
    }
    archiveBuffer.Position = 0;

    var preview = await inspector.InspectAsync(archiveBuffer, ct);
    if (!preview.IsValid)
        return Results.UnprocessableEntity(new
        {
            previewOnly = true,
            valid = false,
            preview.Errors,
            preview.Warnings
        });

    if (preview.CourseId is null)
        return Results.UnprocessableEntity(new { code = "course_identity_missing" });

    if (await authoring.ReadCourseForEditingAsync(academyId, preview.CourseId, ct) is not null)
        return Results.Conflict(new
        {
            code = "course_id_already_exists",
            courseId = preview.CourseId,
            previewOnly = true
        });

    await identity.RecordAuditEventAsync(ActorId(principal), academyId,
        "curriculum_import.previewed", "curriculum_package", preview.PackageId ?? "unknown",
        new JsonObject
        {
            ["courseId"] = preview.CourseId,
            ["levels"] = preview.LevelCount,
            ["lessons"] = preview.LessonCount,
            ["assets"] = preview.AssetCount
        }, ct);

    return Results.Ok(new
    {
        previewOnly = true,
        valid = true,
        preview.PackageId,
        preview.CourseId,
        preview.CourseTitle,
        preview.LevelCount,
        preview.UnitCount,
        preview.LessonCount,
        preview.AssetCount,
        preview.UncompressedBytes,
        preview.Warnings
    });
}).RequireAuthorization().RequireRateLimiting("media-upload")
  .WithMetadata(new RequestSizeLimitAttribute(maxCurriculumArchiveBytes));

app.MapPost("/api/v1/admin/academies/{academyId}/curriculum-imports/stages", async (
    string academyId, HttpRequest request, CurriculumPackageInspector inspector,
    CurriculumImportBatchStore batches, ContentAuthoringStore authoring,
    IdentityStore identity, ClaimsPrincipal principal,
    CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();

    if (request.ContentLength is > 0 && request.ContentLength > maxCurriculumArchiveBytes)
        return Results.StatusCode(StatusCodes.Status413PayloadTooLarge);
    if (request.ContentType is null
        || !(request.ContentType.StartsWith("application/zip", StringComparison.OrdinalIgnoreCase)
            || request.ContentType.StartsWith("application/x-zip-compressed", StringComparison.OrdinalIgnoreCase)))
        return Results.StatusCode(StatusCodes.Status415UnsupportedMediaType);

    await using var archiveBuffer = new MemoryStream();
    var buffer = new byte[64 * 1024];
    while (true)
    {
        var read = await request.Body.ReadAsync(buffer.AsMemory(), ct);
        if (read == 0) break;
        if (archiveBuffer.Length + read > maxCurriculumArchiveBytes)
            return Results.StatusCode(StatusCodes.Status413PayloadTooLarge);
        await archiveBuffer.WriteAsync(buffer.AsMemory(0, read), ct);
    }

    var bytes = archiveBuffer.ToArray();
    await using var previewStream = new MemoryStream(bytes, writable: false);
    var preview = await inspector.InspectAsync(previewStream, ct);
    if (!preview.IsValid)
        return Results.UnprocessableEntity(new
        {
            valid = false,
            preview.Errors,
            preview.Warnings
        });

    if (preview.CourseId is null)
        return Results.UnprocessableEntity(new { code = "course_identity_missing" });
    if (await authoring.ReadCourseForEditingAsync(academyId, preview.CourseId, ct) is not null)
        return Results.Conflict(new { code = "course_id_already_exists", courseId = preview.CourseId });

    try
    {
        var staged = await batches.StageAsync(academyId, actorId.Value, bytes, preview, ct);
        await identity.RecordAuditEventAsync(actorId, academyId,
            "curriculum_import.staged", "curriculum_import_batch", staged.BatchId.ToString("D"),
            new JsonObject
            {
                ["packageId"] = staged.PackageId,
                ["courseId"] = staged.CourseId,
                ["archiveSha256"] = staged.ArchiveSha256,
                ["assetCount"] = staged.AssetCount,
                ["status"] = staged.Status
            }, ct);
        return Results.Created(
            $"/api/v1/admin/academies/{academyId}/curriculum-imports/stages/{staged.BatchId:D}",
            new
            {
                batchId = staged.BatchId,
                staged.Status,
                staged.PackageId,
                staged.CourseId,
                staged.ArchiveSha256,
                staged.ArchiveSizeBytes,
                staged.AssetCount,
                staged.Message,
                malwareScan = "pending",
                rightsReview = "pending",
                importAvailable = false
            });
    }
    catch (InvalidOperationException exception) when (exception.Message == "database_unavailable")
    {
        return Results.Problem(title: "Database is unavailable", statusCode: 503);
    }
}).RequireAuthorization().RequireRateLimiting("media-upload")
  .WithMetadata(new RequestSizeLimitAttribute(maxCurriculumArchiveBytes));

app.MapGet("/api/v1/admin/academies/{academyId}/curriculum-imports/stages", async (
    string academyId, int? take, CurriculumImportBatchStore batches,
    IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    try
    {
        var results = await batches.ListRecentBatchesAsync(academyId, take ?? 20, ct);
        return Results.Ok(new { items = results });
    }
    catch (InvalidOperationException exception) when (exception.Message == "database_unavailable")
    {
        return Results.Problem(title: "Database is unavailable", statusCode: 503);
    }
}).RequireAuthorization();

app.MapGet("/api/v1/admin/academies/{academyId}/curriculum-imports/stages/{batchId:guid}", async (
    string academyId, Guid batchId, CurriculumImportBatchStore batches,
    IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var details = await batches.GetBatchDetailsAsync(academyId, batchId, ct);
    return details is null ? Results.NotFound(new { code = "import_batch_not_found" }) : Results.Ok(details);
}).RequireAuthorization();

app.MapPost("/api/v1/admin/academies/{academyId}/curriculum-imports/stages/{batchId:guid}/security-scan", async (
    string academyId, Guid batchId, CurriculumImportBatchStore batches,
    ClamAvScanner scanner, IdentityStore identity, ClaimsPrincipal principal,
    CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    try
    {
        var result = await batches.ScanAsync(academyId, batchId, scanner, ct);
        await identity.RecordAuditEventAsync(ActorId(principal), academyId,
            "curriculum_import.security_scanned", "curriculum_import_batch", batchId.ToString("D"),
            new JsonObject
            {
                ["status"] = result.Status,
                ["scannedAssets"] = result.ScannedAssets,
                ["infectedAssets"] = result.InfectedAssets
            }, ct);
        return Results.Ok(result);
    }
    catch (KeyNotFoundException)
    {
        return Results.NotFound(new { code = "import_batch_not_found" });
    }
    catch (InvalidOperationException exception) when (
        exception.Message == "malware_scanner_not_configured"
        || exception.Message == "database_unavailable")
    {
        return Results.Problem(title: "Configure and start the malware scanner before scanning imports",
            statusCode: StatusCodes.Status503ServiceUnavailable);
    }
    catch (InvalidOperationException exception)
    {
        return Results.Conflict(new { code = exception.Message });
    }
    catch (Exception exception) when (exception is IOException or System.Net.Sockets.SocketException)
    {
        return Results.Problem(title: "The malware scanner is unavailable or could not complete the scan",
            statusCode: StatusCodes.Status503ServiceUnavailable);
    }
}).RequireAuthorization().RequireRateLimiting("media-upload");

app.MapPut("/api/v1/admin/academies/{academyId}/curriculum-imports/stages/{batchId:guid}/assets/{assetId}/rights", async (
    string academyId, Guid batchId, string assetId, JsonObject request,
    CurriculumImportBatchStore batches, IdentityStore identity,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var status = request["status"]?.GetValue<string>() ?? "";
    var licenseId = request["licenseId"]?.GetValue<string>();
    var attribution = request["attribution"]?.GetValue<string>();
    try
    {
        var result = await batches.UpdateRightsAsync(
            academyId, batchId, assetId, status, licenseId, attribution, ct);
        await identity.RecordAuditEventAsync(ActorId(principal), academyId,
            "curriculum_import.asset_rights_reviewed", "curriculum_import_asset", assetId,
            new JsonObject
            {
                ["batchId"] = batchId.ToString("D"),
                ["rightsStatus"] = status,
                ["reviewComplete"] = result.Complete
            }, ct);
        return Results.Ok(result);
    }
    catch (KeyNotFoundException)
    {
        return Results.NotFound(new { code = "import_asset_not_found" });
    }
    catch (InvalidOperationException exception) when (exception.Message == "database_unavailable")
    {
        return Results.Problem(title: "Database is unavailable", statusCode: 503);
    }
    catch (InvalidOperationException exception)
    {
        return Results.BadRequest(new { code = exception.Message });
    }
}).RequireAuthorization();

app.MapPost("/api/v1/admin/academies/{academyId}/curriculum-imports/stages/{batchId:guid}/cancel", async (
    string academyId, Guid batchId, string? reason,
    CurriculumImportBatchStore batches, IdentityStore identity,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    try
    {
        var result = await batches.CancelAsync(
            academyId, batchId, actorId.Value, reason, ct);
        await identity.RecordAuditEventAsync(actorId, academyId,
            "curriculum_import.cancelled", "curriculum_import_batch", batchId.ToString("D"),
            new JsonObject
            {
                ["archiveDeleted"] = result.ArchiveDeleted,
                ["reason"] = string.IsNullOrWhiteSpace(reason) ? null : reason.Trim()
            }, ct);
        return Results.Ok(result);
    }
    catch (KeyNotFoundException)
    {
        return Results.NotFound(new { code = "import_batch_not_found" });
    }
    catch (InvalidOperationException exception) when (exception.Message == "database_unavailable")
    {
        return Results.Problem(title: "Database is unavailable", statusCode: 503);
    }
    catch (InvalidOperationException exception)
    {
        return Results.Conflict(new { code = exception.Message });
    }
}).RequireAuthorization();

app.MapPost("/api/v1/admin/academies/{academyId}/curriculum-imports/stages/{batchId:guid}/approve", async (
    string academyId, Guid batchId, CurriculumImportBatchStore batches,
    IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    try
    {
        var result = await batches.ApproveAsync(
            academyId, batchId, actorId.Value, ct);
        await identity.RecordAuditEventAsync(actorId, academyId,
            "curriculum_import.approved", "curriculum_import_batch", batchId.ToString("D"),
            new JsonObject
            {
                ["status"] = result.Status,
                ["approvedByUserId"] = result.ApprovedByUserId.ToString("D")
            }, ct);
        return Results.Ok(new
        {
            batchId = result.BatchId,
            result.Status,
            result.ApprovedByUserId,
            result.Message,
            canImport = true
        });
    }
    catch (KeyNotFoundException)
    {
        return Results.NotFound(new { code = "import_batch_not_found" });
    }
    catch (InvalidOperationException exception) when (exception.Message == "database_unavailable")
    {
        return Results.Problem(title: "Database is unavailable", statusCode: 503);
    }
    catch (InvalidOperationException exception)
    {
        return Results.Conflict(new { code = exception.Message });
    }
}).RequireAuthorization();

app.MapPost("/api/v1/admin/academies/{academyId}/curriculum-imports/stages/{batchId:guid}/import", async (
    string academyId, Guid batchId, CurriculumImportBatchStore batches,
    CurriculumPackageInspector inspector, ContentAuthoringStore authoring,
    PrivateContentAssetStore privateAssets, IdentityStore identity,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();

    try
    {
        var result = await batches.ImportAsync(
            academyId, batchId, actorId.Value, inspector, authoring, privateAssets, ct);
        await identity.RecordAuditEventAsync(actorId, academyId,
            "curriculum_import.imported", "curriculum_import_batch", batchId.ToString("D"),
            new JsonObject
            {
                ["courseId"] = result.CourseId,
                ["levels"] = result.ImportedLevels,
                ["assets"] = result.ImportedAssets,
                ["concepts"] = result.ImportedConcepts,
                ["reusedAssets"] = result.ReusedAssets,
                ["status"] = "imported"
            }, ct);
        return Results.Ok(new
        {
            batchId = result.BatchId,
            result.CourseId,
            result.ImportedLevels,
            result.ImportedAssets,
            result.ImportedConcepts,
            result.ReusedAssets,
            status = "imported",
            courseStatus = "draft",
            visibility = "private",
            reviewStatus = "needs_review",
            result.Message
        });
    }
    catch (KeyNotFoundException)
    {
        return Results.NotFound(new { code = "import_batch_not_found" });
    }
    catch (InvalidOperationException exception)
    {
        return Results.Conflict(new { code = exception.Message });
    }
    catch (InvalidDataException exception)
    {
        return Results.UnprocessableEntity(new { code = exception.Message });
    }
    catch (FileNotFoundException)
    {
        return Results.Problem(title: "Quarantined package or media asset is missing", statusCode: 503);
    }
    catch (IOException)
    {
        return Results.Problem(title: "Private content storage is unavailable", statusCode: 503);
    }
}).RequireAuthorization().RequireRateLimiting("media-upload");

app.MapGet("/api/v1/educator/academies/{academyId}/courses/{courseId}", async (
    string academyId, string courseId, ContentAuthoringStore content,
    EducatorStore educators, IdentityStore identity, ClaimsPrincipal principal,
    CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!await identity.IsActiveUserAsync(userId.Value, ct)
        || !await identity.IsAcademyActiveAsync(academyId, ct)
        || !educators.IsAvailable
        || !await educators.HasActiveTeachingAffiliationAsync(userId.Value, academyId, ct))
        return Results.Forbid();
    var json = await content.ReadCourseForEditingAsync(academyId, courseId, ct);
    if (json is null) return Results.NotFound(new { code = "course_not_found" });
    try
    {
        var document = JsonNode.Parse(json) as JsonObject;
        var creator = document?["provenance"]?["createdByUserId"]?.ToString();
        if (!Guid.TryParse(creator, out var creatorId) || creatorId != userId.Value)
            return Results.Forbid();
    }
    catch (JsonException)
    {
        return Results.Problem(title: "Course document is invalid", statusCode: 500);
    }
    return Results.Content(json, "application/json; charset=utf-8");
}).RequireAuthorization();

app.MapGet("/api/v1/educator/academies/{academyId}/courses/{courseId}/levels/{levelId}", async (
    string academyId, string courseId, string levelId, ContentAuthoringStore content,
    EducatorStore educators, IdentityStore identity, ClaimsPrincipal principal,
    CancellationToken ct) =>
{
    var userId = ActorId(principal);
    if (userId is null) return Results.Unauthorized();
    if (!await identity.IsActiveUserAsync(userId.Value, ct)
        || !await identity.IsAcademyActiveAsync(academyId, ct)
        || !educators.IsAvailable
        || !await educators.HasActiveTeachingAffiliationAsync(userId.Value, academyId, ct))
        return Results.Forbid();
    var courseJson = await content.ReadCourseForEditingAsync(academyId, courseId, ct);
    if (courseJson is null) return Results.NotFound(new { code = "course_not_found" });
    try
    {
        var course = JsonNode.Parse(courseJson) as JsonObject;
        var creator = course?["provenance"]?["createdByUserId"]?.ToString();
        if (!Guid.TryParse(creator, out var creatorId) || creatorId != userId.Value)
            return Results.Forbid();
    }
    catch (JsonException)
    {
        return Results.Problem(title: "Course document is invalid", statusCode: 500);
    }
    var levelJson = await content.ReadLevelForEditingAsync(academyId, courseId, levelId, ct);
    return levelJson is null
        ? Results.NotFound(new { code = "level_not_found" })
        : Results.Content(levelJson, "application/json; charset=utf-8");
}).RequireAuthorization();

app.MapPost("/api/v1/educator/academies/{academyId}/courses", async (
    string academyId, JsonObject course, ContentAuthoringStore content,
    EducatorStore educators, IdentityStore identity, ClaimsPrincipal principal,
    CancellationToken ct) =>
{
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    if (!await identity.IsActiveUserAsync(actorId.Value, ct)
        || !await identity.IsAcademyActiveAsync(academyId, ct))
        return Results.Forbid();
    if (!educators.IsAvailable)
        return Results.Problem(title: "Educator database is unavailable", statusCode: 503);
    if (!await educators.HasActiveTeachingAffiliationAsync(actorId.Value, academyId, ct))
        return Results.Forbid();

    var provenance = course["provenance"] as JsonObject;
    if (provenance is null)
    {
        provenance = new JsonObject();
        course["provenance"] = provenance;
    }
    provenance["createdByUserId"] = actorId.Value.ToString("D");
    provenance["license"] ??= "unknown";
    provenance["reviewStatus"] = "needs_review";

    var result = await content.CreateCourseAsync(academyId, course, ct);
    if (!result.Success) return ToWriteResult(result);
    var courseId = result.Document?["id"]?.ToString() ?? "unknown";
    await identity.RecordAuditEventAsync(actorId, academyId, "educator.course_created",
        "course", courseId, new JsonObject { ["ownerUserId"] = actorId.Value.ToString("D") }, ct);
    return Results.Created($"/api/v1/academies/{academyId}/courses/{courseId}", result.Document);
}).RequireAuthorization();

app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels", async (
    string academyId, string courseId, CreateLevelRequest request, ContentAuthoringStore content,
    IdentityStore identity, EducatorStore educators, ClaimsPrincipal principal, CancellationToken ct) =>
{
    // Creating the course structure is an academy-admin operation. Assigned
    // instructors can edit permitted lesson content, but cannot add levels.
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    var levelProvenance = request.Level["provenance"] as JsonObject ?? new JsonObject();
    request.Level["provenance"] = levelProvenance;
    levelProvenance["createdByUserId"] = actorId.Value.ToString("D");
    levelProvenance["reviewStatus"] = "needs_review";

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
    string academyId, CourseContentStore content, ContentAuthoringStore authoring,
    IdentityStore identity, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin", "instructor"], ct)
        && !await IsCourseOwnerInAcademyAsync(principal, identity, authoring, academyId, ct))
        return Results.Forbid();
    IReadOnlyCollection<string>? assignedCourseIds = null;
    var actorId = ActorId(principal);
    if (!principal.IsInRole("super_admin")
        && actorId is not null
        && !await identity.HasAcademyRoleAsync(actorId.Value, academyId, ["academy_admin"], ct))
    {
        var assigned = await identity.GetAssignedCourseIdsAsync(actorId.Value, academyId, ct);
        var owned = await authoring.ListOwnedCourseIdsAsync(academyId, actorId.Value, ct);
        assignedCourseIds = assigned.Concat(owned).Distinct(StringComparer.Ordinal).ToArray();
    }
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
    EducatorStore educators, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanAccessCourseAsync(principal, identity, educators, content, academyId, courseId, ct))
        return Results.Forbid();
    var json = await content.ReadCourseForEditingAsync(academyId, courseId, ct);
    return json is null ? Results.NotFound(new { code = "course_not_found" })
        : Results.Content(json, "application/json; charset=utf-8");
}).RequireAuthorization();

app.MapGet("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}", async (
    string academyId, string courseId, string levelId, ContentAuthoringStore content,
    IdentityStore identity, EducatorStore educators, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanAccessCourseAsync(principal, identity, educators, content, academyId, courseId, ct))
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
}).RequireAuthorization();

app.MapGet("/api/v1/admin/academies/{academyId}/courses/{courseId}/learners", async (
    string academyId, string courseId, IdentityStore identity,
    ContentAuthoringStore content, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is unavailable", statusCode: 503);
    var adminId = ActorId(principal);
    if (adminId is null) return Results.Unauthorized();
    if (!await identity.IsActiveUserAsync(adminId.Value, ct)
        || !await identity.HasAcademyRoleAsync(adminId.Value, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    if (await content.ReadCourseForEditingAsync(academyId, courseId, ct) is null)
        return Results.NotFound(new { code = "course_not_found" });
    var learners = await identity.ListAcademyCourseLearnerProgressAsync(academyId, courseId, ct);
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
    if (!MembershipEmailPolicy.IsValid(request.Email))
        return Results.BadRequest(new { code = "instructor_email_invalid" });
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

app.MapPost("/api/v1/academies/{academyId}/courses/{courseId}/submit-review", async (
    string academyId, string courseId, SubmitCourseForReviewRequest request,
    ContentAuthoringStore content, IdentityStore identity, EducatorStore educators,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    if (principal.IsInRole("super_admin"))
        return Results.Forbid();

    // Reuse the same persisted-identity authorization as course editing:
    // active account + active academy + academy-admin membership, active
    // course assignment, or course ownership with an active teaching affiliation.
    var courseJson = await content.ReadCourseForEditingAsync(academyId, courseId, ct);
    if (courseJson is null) return Results.NotFound(new { code = "course_not_found" });
    if (!await CanAccessCourseAsync(
            principal, identity, educators, content, academyId, courseId, ct))
        return Results.Forbid();

    var result = await content.SubmitCourseForReviewAsync(
        academyId, courseId, actorId.Value.ToString("D"), request.ExpectedVersion, ct);
    if (result.Success)
        await identity.RecordAuditEventAsync(actorId, academyId, "course.submitted_for_review",
            "course", courseId, new JsonObject
            {
                ["contentVersion"] = result.Document?["contentVersion"]?.DeepClone()
            }, ct);
    return ToWriteResult(result);
}).RequireAuthorization();

app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/review", async (
    string academyId, string courseId, ReviewCourseRequest request,
    ContentAuthoringStore store, IdentityStore identity, CurriculumImportBatchStore imports,
    ClaimsPrincipal principal, ILogger<ContentAuthoringStore> logger, CancellationToken ct) =>
{
    if (!principal.IsInRole("super_admin"))
        return Results.Forbid();
    var reviewerId = ActorId(principal);
    if (reviewerId is null) return Results.Unauthorized();
    if (!identity.IsAvailable)
        return Results.Problem(title: "Identity database is not configured", statusCode: 503);
    if (!await identity.IsActiveUserAsync(reviewerId.Value, ct)
        || !await identity.IsAcademyActiveAsync(academyId, ct))
        return Results.Forbid();

    var result = await store.ReviewCourseAsync(
        academyId, courseId, request.Decision, reviewerId.Value.ToString("D"),
        request.Notes, request.ExpectedVersion, ct);
    if (result.Success)
    {
        try
        {
            await imports.SyncCoursePublicationAsync(
                academyId, courseId, request.Decision == "approve", ct);
        }
        catch (Exception exception)
        {
            logger.LogError(exception,
                "Course {CourseId} was reviewed but concept publication synchronization failed for academy {AcademyId}",
                courseId, academyId);
            return Results.Problem(
                title: "Course review was saved, but the concept library synchronization needs retry",
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }

        await identity.RecordAuditEventAsync(reviewerId, academyId,
            request.Decision == "approve" ? "course.approved" : "course.rejected",
            "course", courseId,
            new JsonObject
            {
                ["contentVersion"] = result.Document?["contentVersion"]?.DeepClone(),
                ["notes"] = string.IsNullOrWhiteSpace(request.Notes) ? null : request.Notes.Trim()
            }, ct);
    }
    return ToWriteResult(result);
}).RequireAuthorization("SuperAdmin");

app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/content/{documentType}/{documentId}/review", async (
    string academyId, string courseId, string levelId, string documentType, string documentId,
    ReviewLevelContentRequest request, ContentAuthoringStore store, IdentityStore identity,
    CurriculumImportBatchStore imports, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"], ct))
        return Results.Forbid();
    var reviewerId = ActorId(principal);
    if (reviewerId is null) return Results.Unauthorized();

    var result = await store.ReviewLevelContentAsync(
        academyId, courseId, levelId, documentType, documentId,
        request.Decision, reviewerId.Value.ToString("D"), request.Notes,
        request.ExpectedVersion, ct);
    if (result.Success && documentType == "level")
    {
        try
        {
            await imports.SyncLevelPublicationAsync(
                academyId, courseId, levelId, request.Decision == "approve", ct);
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception)
        {
            return Results.Problem(
                title: "Level review was saved, but PostgreSQL asset publication synchronization needs retry",
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
    }
    if (result.Success)
        await identity.RecordAuditEventAsync(reviewerId, academyId,
            $"content.{documentType}_{request.Decision}", documentType, documentId,
            new JsonObject
            {
                ["courseId"] = courseId,
                ["levelId"] = levelId,
                ["reviewNotes"] = string.IsNullOrWhiteSpace(request.Notes) ? null : request.Notes.Trim(),
                ["contentVersion"] = result.Document?["version"]?.DeepClone()
            }, ct);
    return ToWriteResult(result);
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
    ContentAuthoringStore store, IdentityStore identity, EducatorStore educators, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanEditContentWithoutPublishingAsync(
            principal, identity, educators, store, academyId, courseId, levelId, "level", request.Document, ct))
        return Results.Forbid();
    var result = await store.UpdateLevelAsync(
        academyId, courseId, levelId, request.Document, request.ExpectedVersion, ct);
    if (result.Success)
        await identity.RecordAuditEventAsync(ActorId(principal), academyId, "level.updated", "level", levelId, null, ct);
    return ToWriteResult(result);
}).RequireAuthorization();

app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/lessons", async (
    string academyId, string courseId, string levelId, AddLessonRequest request,
    ContentAuthoringStore store, IdentityStore identity, EducatorStore educators, ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanAccessCourseAsync(principal, identity, educators, store, academyId, courseId, ct))
        return Results.Forbid();
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    if (!principal.IsInRole("super_admin")
        && !await identity.HasAcademyRoleAsync(actorId.Value, academyId, ["academy_admin"], ct))
    {
        var levelJson = await store.ReadLevelForEditingAsync(academyId, courseId, levelId, ct);
        if (levelJson is null) return Results.NotFound(new { code = "level_not_found" });
        try
        {
            var level = JsonNode.Parse(levelJson) as JsonObject;
            if (level is null || !InstructorContentEditPolicy.CanAddLesson(level, levelId))
                return Results.Forbid();
        }
        catch (System.Text.Json.JsonException)
        {
            return Results.Problem(title: "Level content is invalid", statusCode: 500);
        }
    }
    var lessonProvenance = request.Lesson["provenance"] as JsonObject ?? new JsonObject();
    request.Lesson["provenance"] = lessonProvenance;
    lessonProvenance["createdByUserId"] = actorId.Value.ToString("D");
    lessonProvenance["reviewStatus"] = "needs_review";
    var result = await store.AddLessonAsync(academyId, courseId, levelId, request, ct);
    if (result.Success)
        await identity.RecordAuditEventAsync(ActorId(principal), academyId, "lesson.created", "lesson",
            request.Lesson["id"]?.ToString() ?? "unknown", new JsonObject { ["placement"] = request.Placement }, ct);
    return ToWriteResult(result);
}).RequireAuthorization();

app.MapPut("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/lessons/{lessonId}", async (
    string academyId, string courseId, string levelId, string lessonId,
    UpdateDocumentRequest request, ContentAuthoringStore store, IdentityStore identity, EducatorStore educators,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanEditContentWithoutPublishingAsync(
            principal, identity, educators, store, academyId, courseId, levelId, "lesson", request.Document, ct))
        return Results.Forbid();
    var result = await store.UpdateLessonAsync(
        academyId, courseId, levelId, lessonId, request.Document, request.ExpectedVersion, ct);
    if (result.Success)
        await identity.RecordAuditEventAsync(ActorId(principal), academyId, "lesson.updated", "lesson", lessonId, null, ct);
    return ToWriteResult(result);
}).RequireAuthorization();

app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/assessments", async (
    string academyId, string courseId, string levelId, CreateAssessmentRequest request,
    ContentAuthoringStore store, IdentityStore identity, EducatorStore educators,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanAccessCourseAsync(principal, identity, educators, store, academyId, courseId, ct))
        return Results.Forbid();
    var actorId = ActorId(principal);
    if (actorId is null) return Results.Unauthorized();
    if (!principal.IsInRole("super_admin")
        && !await identity.HasAcademyRoleAsync(actorId.Value, academyId, ["academy_admin"], ct))
    {
        var levelJson = await store.ReadLevelForEditingAsync(academyId, courseId, levelId, ct);
        if (levelJson is null) return Results.NotFound(new { code = "level_not_found" });
        try
        {
            var level = JsonNode.Parse(levelJson) as JsonObject;
            if (level is null || !InstructorContentEditPolicy.CanAddLesson(level, levelId))
                return Results.Forbid();
        }
        catch (JsonException)
        {
            return Results.Problem(title: "Level content is invalid", statusCode: 500);
        }
    }
    var assessmentProvenance = request.Assessment["provenance"] as JsonObject ?? new JsonObject();
    request.Assessment["provenance"] = assessmentProvenance;
    assessmentProvenance["createdByUserId"] = actorId.Value.ToString("D");
    assessmentProvenance["reviewStatus"] = "needs_review";
    var result = await store.AddAssessmentAsync(
        academyId, courseId, levelId, request.Assessment, request.ExpectedVersion, ct);
    if (result.Success)
        await identity.RecordAuditEventAsync(ActorId(principal), academyId, "assessment.created", "assessment",
            request.Assessment["id"]?.ToString() ?? "unknown", null, ct);
    return ToWriteResult(result);
}).RequireAuthorization();

app.MapPut("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/assessments/{assessmentId}", async (
    string academyId, string courseId, string levelId, string assessmentId,
    UpdateDocumentRequest request, ContentAuthoringStore store, IdentityStore identity, EducatorStore educators,
    ClaimsPrincipal principal, CancellationToken ct) =>
{
    if (!await CanEditContentWithoutPublishingAsync(
            principal, identity, educators, store, academyId, courseId, levelId, "assessment", request.Document, ct))
        return Results.Forbid();
    var result = await store.UpdateAssessmentAsync(
        academyId, courseId, levelId, assessmentId, request.Document, request.ExpectedVersion, ct);
    if (result.Success)
        await identity.RecordAuditEventAsync(ActorId(principal), academyId, "assessment.updated", "assessment", assessmentId, null, ct);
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

static Guid? ActorId(ClaimsPrincipal principal) =>
    Guid.TryParse(principal.FindFirstValue(ClaimTypes.NameIdentifier), out var id) ? id : null;

static async Task<bool> IsCourseOwnerInAcademyAsync(
    ClaimsPrincipal principal, IdentityStore identity, ContentAuthoringStore content,
    string academyId, CancellationToken cancellationToken)
{
    var userId = ActorId(principal);
    if (userId is null || !await identity.IsActiveUserAsync(userId.Value, cancellationToken)
        || !await identity.IsAcademyActiveAsync(academyId, cancellationToken))
        return false;
    return (await content.ListOwnedCourseIdsAsync(academyId, userId.Value, cancellationToken)).Count > 0;
}

static async Task<bool> CanManageAcademyAsync(
    ClaimsPrincipal principal, IdentityStore store, string academyId,
    string[] allowedRoles, CancellationToken cancellationToken)
{
    var userId = ActorId(principal);
    if (userId is null || !await store.IsActiveUserAsync(userId.Value, cancellationToken)
        || !await store.IsAcademyActiveAsync(academyId, cancellationToken))
        return false;
    if (principal.IsInRole("super_admin")) return true;
    return await store.HasAcademyRoleAsync(userId.Value, academyId, allowedRoles, cancellationToken);
}

static async Task<bool> CanAccessCourseAsync(
    ClaimsPrincipal principal, IdentityStore store, EducatorStore educators, ContentAuthoringStore content,
    string academyId, string courseId, CancellationToken cancellationToken)
{
    var userId = ActorId(principal);
    if (userId is null || !await store.IsActiveUserAsync(userId.Value, cancellationToken)
        || !await store.IsAcademyActiveAsync(academyId, cancellationToken))
        return false;
    if (principal.IsInRole("super_admin")) return true;
    if (await store.HasAcademyRoleAsync(userId.Value, academyId, ["academy_admin"], cancellationToken)
        || await store.IsInstructorAssignedAsync(userId.Value, academyId, courseId, cancellationToken))
        return true;

    // Course ownership is read from the persisted server-side document. The
    // client cannot grant itself ownership by changing a request payload.
    var courseJson = await content.ReadCourseForEditingAsync(academyId, courseId, cancellationToken);
    if (courseJson is null) return false;
    try
    {
        var document = JsonNode.Parse(courseJson) as JsonObject;
        return Guid.TryParse(document?["provenance"]?["createdByUserId"]?.ToString(), out var creatorId)
            && creatorId == userId.Value
            && educators.IsAvailable
            && await educators.HasActiveTeachingAffiliationAsync(userId.Value, academyId, cancellationToken);
    }
    catch (JsonException)
    {
        return false;
    }
}

static async Task<bool> CanAttachMediaAsync(
    ClaimsPrincipal principal, IdentityStore store, EducatorStore educators, ContentAuthoringStore content,
    string academyId, string courseId, string levelId, string? lessonId, string? unitId,
    CancellationToken cancellationToken)
{
    if (!await CanAccessCourseAsync(principal, store, educators, content, academyId, courseId, cancellationToken))
        return false;

    var userId = ActorId(principal);
    if (userId is null) return false;
    if (principal.IsInRole("super_admin")
        || await store.HasAcademyRoleAsync(userId.Value, academyId, ["academy_admin"], cancellationToken))
        return true;

    // Unit and course-level media remain administrator-managed because those
    // resources do not have an instructor edit policy of their own.
    var levelJson = await content.ReadLevelForEditingAsync(
        academyId, courseId, levelId, cancellationToken);
    if (levelJson is null) return false;

    try
    {
        var level = JsonNode.Parse(levelJson)?.AsObject();
        return level is not null
            && InstructorContentEditPolicy.CanAttachMedia(level, levelId, lessonId, unitId);
    }
    catch (InvalidOperationException)
    {
        return false;
    }
    catch (System.Text.Json.JsonException)
    {
        return false;
    }
}

static async Task<bool> CanEditContentWithoutPublishingAsync(
    ClaimsPrincipal principal, IdentityStore store, EducatorStore educators, ContentAuthoringStore content,
    string academyId, string courseId, string levelId, string expectedDocumentType,
    JsonObject document, CancellationToken cancellationToken)
{
    if (!await CanAccessCourseAsync(principal, store, educators, content, academyId, courseId, cancellationToken))
        return false;
    if (principal.IsInRole("super_admin")) return true;

    var userId = ActorId(principal);
    if (userId is null) return false;
    if (await store.HasAcademyRoleAsync(userId.Value, academyId, ["academy_admin"], cancellationToken))
        return true;

    // Instructor permissions must be based on the persisted document, not only on
    // client-submitted status fields: otherwise a published item could be downgraded
    // in the request body and edited without an academy administrator.
    var levelJson = await content.ReadLevelForEditingAsync(
        academyId, courseId, levelId, cancellationToken);
    if (levelJson is null) return false;

    try
    {
        var level = JsonNode.Parse(levelJson)?.AsObject();
        return level is not null
            && InstructorContentEditPolicy.CanEditWithoutPublishing(level, expectedDocumentType, document);
    }
    catch (InvalidOperationException)
    {
        return false;
    }
    catch (System.Text.Json.JsonException)
    {
        return false;
    }
}

static IResult ToWriteResult(ContentWriteResult result)
{
    if (result.Success) return Results.Ok(result.Document);
    return result.Error switch
    {
        "document_too_large" => Results.Json(
            new { code = result.Error, message = "حجم مستند المحتوى يتجاوز الحد المسموح." },
            statusCode: StatusCodes.Status413PayloadTooLarge),
        "creator_cannot_review_own_course" => Results.Json(
            new { code = result.Error, message = "لا يمكن لمنشئ الدورة اعتماد محتواه بنفسه." },
            statusCode: StatusCodes.Status403Forbidden),
        "creator_cannot_review_own_content" => Results.Json(
            new { code = result.Error, message = "لا يمكن لمنشئ المحتوى اعتماد محتواه بنفسه." },
            statusCode: StatusCodes.Status403Forbidden),
        "document_not_awaiting_review" => Results.Conflict(
            new { code = result.Error, message = "هذا المحتوى ليس ضمن قائمة انتظار المراجعة." }),
        "review_document_not_found" => Results.NotFound(new { code = result.Error }),
        "review_rejection_reason_required" => Results.BadRequest(
            new { code = result.Error, message = "يجب إدخال سبب واضح لرفض الدورة." }),
        "review_notes_too_long" => Results.BadRequest(
            new { code = result.Error, message = "يجب ألا تتجاوز ملاحظات المراجعة 2000 حرف." }),
        "course_not_resubmittable" or "course_submitter_not_owner" => Results.Conflict(new { code = result.Error, message = "لا يمكن إرسال هذه الدورة للمراجعة بهذه الحالة أو بهذه الصلاحية." }),
        "course_not_awaiting_review" => Results.Conflict(new { code = result.Error, message = "هذه الدورة ليست ضمن قائمة انتظار المراجعة." }),
        "version_conflict" => Results.Conflict(new { code = result.Error, message = "أُجري تعديل أحدث على المحتوى. أعد تحميله ثم حاول مجدداً." }),
        "version_exhausted" => Results.Conflict(new { code = result.Error, message = "تعذر حفظ التعديل لأن عدّاد إصدار هذا المستند بلغ الحد الأقصى. يلزم إجراء صيانة للمستند قبل متابعة التحرير." }),
        "level_order_exhausted" or "catalog_level_count_exhausted" => Results.Conflict(new { code = result.Error, message = "تعذر إضافة المستوى لأن عدّاد ترتيب المستويات أو عددها بلغ الحد الأقصى. يلزم إجراء صيانة للفهرس." }),
        "document_not_found" or "level_not_found" or "unit_not_found" or "lesson_not_found" or "assessment_not_found" or "anchor_not_found" => Results.NotFound(new { code = result.Error }),
        "lesson_id_exists" or "live_session_id_exists" => Results.Conflict(new { code = result.Error }),
        _ => Results.BadRequest(new { code = result.Error })
    };
}

app.Run();

public sealed record UpdateDocumentRequest(JsonObject Document, int ExpectedVersion);
public sealed record ReviewCourseRequest(string Decision, string? Notes, int ExpectedVersion);
public sealed record ReviewLevelContentRequest(string Decision, string? Notes, int ExpectedVersion);
public sealed record SubmitCourseForReviewRequest(int ExpectedVersion);


public sealed record RegisterRequest(string Email, string Password, string AcademyId, string DisplayName);
public sealed record CreateCreatorWorkspaceRequest(string PublicSlug, string[]? CreatorTypes);
public sealed record LinkCreatorYouTubeChannelRequest(string ExternalChannelId, string ChannelTitle, string ChannelUrl);
public sealed record ReviewCreatorWorkspaceRequest(string Decision, string? Notes);
public sealed record LoginRequest(string Email, string Password);
public sealed record RefreshTokenRequest(string? RefreshToken);
public sealed record CreateInstitutionFinanceEntryRequest(
    string EntryType, string Direction, string CurrencyCode, long AmountMinor,
    string IdempotencyKey, string Description, string? ExternalReference, string? AcademyId);
public sealed record ReverseInstitutionFinanceEntryRequest(
    string IdempotencyKey, string Description, string? ExternalReference);
public sealed record RecordInstitutionRefundRequest(
    string CurrencyCode, long AmountMinor, string IdempotencyKey,
    string Description, string ExternalReference);
public sealed record EmailVerificationRequest(string? Email);
public sealed record EmailVerificationConfirmRequest(string? Token);
public sealed record PasswordResetRequest(string? Email);
public sealed record PasswordResetConfirmRequest(string? Token, string? NewPassword);

public sealed record CreateAcademyRequest(string Id, JsonObject Title, string Stage, string RegistrationMode);
public sealed record CreateInstitutionRequest(string Slug, string LegalName, JsonObject? DisplayName, string? CountryCode, string OwnerEmail);
public sealed record InstitutionMemberRequest(string Email, string Role);
public sealed record InstitutionOwnershipTransferRequest(Guid NewOwnerUserId);
public sealed record InstitutionOwnershipRecoveryRequest(Guid NewOwnerUserId, string Reason);
public sealed record UpdateInstitutionProfileRequest(string LegalName, JsonObject? DisplayName, string? CountryCode);
public sealed record UpdateInstitutionStatusRequest(string Status);
public sealed record AcademyMembershipRequest(string Email, string Role, string? Status);
public sealed record CreateAcademyInvitationRequest(string Email, string Role, int? LifetimeDays);
public sealed record ResendAcademyInvitationRequest(int? LifetimeDays);
public sealed record CreatePlatformSubscriptionPlanRequest(string PlanKey, JsonObject DisplayName, string BillingInterval, string CurrencyCode, string Provider, string? CountryCode, string? ProviderProductId, long AmountMinor);
public sealed record AddPlatformPriceRequest(string CurrencyCode, string Provider, string? CountryCode, string? ProviderProductId, long AmountMinor, string Reason);
public sealed record CreateCreatorPayoutRequest(string CurrencyCode, long AmountMinor, string PayoutProvider, string DestinationReference);
public sealed record ReviewCreatorPayoutRequest(string Status, string? ProviderPayoutReference);
public sealed record AcceptAcademyInvitationRequest(string Token);

public sealed record CreateLevelRequest(JsonObject Level, int ExpectedCourseVersion);
public sealed record CreateAssessmentRequest(JsonObject Assessment, int ExpectedVersion);

public sealed record CreateAcademyUserRequest(string Email, string Password, string AcademyId, string Role, string? Status);

public sealed record ChangePasswordRequest(string CurrentPassword, string NewPassword);

public sealed record CreateEnrollmentRequest(string AcademyId, string CourseId);
public sealed record UpdateVocabularyProgressRequest(string Locale, string Status);
public sealed record CreateManualCheckoutRequest(string AcademyId, string CourseId, string PaymentMethod, string? EvidenceReference);
public sealed record CreateWalletCheckoutRequest(string AcademyId, string CourseId);
public sealed record CreateStudentWalletCreditRequest(string CurrencyCode, long AmountMinor, string IdempotencyKey, string Note, string? ExternalReference);
public sealed record ReviewManualCheckoutRequest(string Decision, string? Note);
public sealed record LearningRecommendationInput(string Goal, string[]? Interests, string? LearnerLevel, string? Locale);
public sealed record SaveProgressRequest(
    string AcademyId, string CourseId, string LevelId, string LessonId,
    string State, decimal ProgressPercent, int LastPositionSeconds);
public sealed record SubmitAssessmentRequest(Dictionary<string, string[]> Answers);

public sealed record CourseInstructorRequest(string Email);
public sealed record AddLiveSessionRequest(JsonObject Session, int ExpectedVersion);
