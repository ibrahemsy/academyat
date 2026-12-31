using Microsoft.AspNetCore.Diagnostics;
using Microsoft.AspNetCore.Mvc;

namespace Academiyat.Api;

/// <summary>
/// Keeps database outages fail-closed and reports an actionable service-unavailable
/// response instead of an unhandled server error.
/// </summary>
public sealed class DatabaseUnavailableExceptionHandler(
    ILogger<DatabaseUnavailableExceptionHandler> logger,
    IProblemDetailsService problemDetailsService) : IExceptionHandler
{
    public async ValueTask<bool> TryHandleAsync(
        HttpContext httpContext,
        Exception exception,
        CancellationToken cancellationToken)
    {
        if (exception is not InvalidOperationException
            { Message: "database_unavailable" })
            return false;

        logger.LogError(exception, "A required PostgreSQL database is unavailable.");
        httpContext.Response.StatusCode = StatusCodes.Status503ServiceUnavailable;
        await problemDetailsService.WriteAsync(new ProblemDetailsContext
        {
            HttpContext = httpContext,
            ProblemDetails = new ProblemDetails
            {
                Status = StatusCodes.Status503ServiceUnavailable,
                Title = "Database is unavailable"
            }
        });
        return true;
    }
}
