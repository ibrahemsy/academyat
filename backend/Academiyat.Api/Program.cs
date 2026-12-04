using System.Text.Json;
using System.Text.Json.Serialization;

var builder = WebApplication.CreateBuilder(args);

builder.Services.ConfigureHttpJsonOptions(options =>
{
    options.SerializerOptions.PropertyNamingPolicy = JsonNamingPolicy.CamelCase;
    options.SerializerOptions.DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull;
    options.SerializerOptions.Converters.Add(new JsonStringEnumConverter(JsonNamingPolicy.CamelCase));
});
builder.Services.AddProblemDetails();
builder.Services.AddHealthChecks();
builder.Services.AddCors(options =>
{
    options.AddPolicy("FlutterClients", policy =>
        policy.WithOrigins(builder.Configuration.GetSection("Cors:AllowedOrigins").Get<string[]>() ?? [])
              .AllowAnyHeader()
              .AllowAnyMethod());
});

var app = builder.Build();
app.UseExceptionHandler();
app.UseHttpsRedirection();
app.UseCors("FlutterClients");

app.MapGet("/api/v1/health", () => Results.Ok(new
{
    status = "healthy",
    service = "academiyat-api",
    version = "v1"
}));
app.MapHealthChecks("/health/ready");
app.MapGet("/api/v1/catalog/stages", () => Results.Problem(
    title: "Catalog provider is not configured",
    detail: "Connect the versioned JSON catalog repository/storage provider before enabling this endpoint.",
    statusCode: StatusCodes.Status503ServiceUnavailable));

app.Run();
