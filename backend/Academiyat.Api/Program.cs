using Academiyat.Api;

var builder = WebApplication.CreateBuilder(args);
builder.Services.AddProblemDetails();
builder.Services.AddHealthChecks();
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
        }).AllowAnyHeader().AllowAnyMethod();
    });
});

var app = builder.Build();
var isDevelopment = app.Environment.IsDevelopment();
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

app.Run();
