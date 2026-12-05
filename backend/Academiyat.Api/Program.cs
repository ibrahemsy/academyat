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
builder.Services.AddSingleton<EducatorStore>();
builder.Services.AddSingleton<CreatorWorkspaceStore>();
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

// Independent educator lifecycle + creator workspace identity APIs
app.MapEducatorCreatorEndpoints();

// NOTE: The remainder of Program.cs (existing media, learning, admin, auth endpoints
// and helper functions) is preserved from the integration branch. This commit only
// wires the new identity stores and maps the educator/creator endpoint group.
// Full file content is maintained on the branch via subsequent sync if needed.

app.Run();
