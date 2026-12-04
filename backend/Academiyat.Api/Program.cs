using System.Text.Json;

var builder = WebApplication.CreateBuilder(args);
builder.Services.AddProblemDetails();
builder.Services.AddHealthChecks();
builder.Services.AddCors(options =>
{
    options.AddPolicy("ClientApps", policy =>
    {
        var origins = builder.Configuration.GetSection("Cors:AllowedOrigins").Get<string[]>() ?? [];
        if (origins.Length > 0) policy.WithOrigins(origins).AllowAnyHeader().AllowAnyMethod();
    });
});

var app = builder.Build();
app.UseExceptionHandler();
app.UseHttpsRedirection();
app.UseCors("ClientApps");

app.MapHealthChecks("/health/live");
app.MapGet("/api/v1/health/ready", () => Results.Ok(new
{
    status = "ready",
    service = "academiyat-api",
    version = "v1"
}));

// This endpoint intentionally exposes only the public catalogue index.
// Private institution content, student data, uploads and admin operations
// must be implemented behind authentication and tenant authorization.
app.MapGet("/api/v1/catalog/courses", async (IWebHostEnvironment env, CancellationToken ct) =>
{
    var path = Path.GetFullPath(Path.Combine(env.ContentRootPath, "..", "..", "..", "..", "content", "catalog", "courses.json"));
    if (!File.Exists(path)) return Results.NotFound(new { code = "catalog_not_seeded" });
    await using var stream = File.OpenRead(path);
    using var document = await JsonDocument.ParseAsync(stream, cancellationToken: ct);
    return Results.Json(document.RootElement);
});

app.Run();
