using System.Net;
using System.Net.Http.Headers;
using Academiyat.Api;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Npgsql;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class AuthenticationHttpIntegrationTests : IAsyncLifetime
{
    private const string SigningKey = "academiyat-http-integration-test-signing-key-2026-12";
    private const string Issuer = "academiyat-http-tests";
    private const string Audience = "academiyat-http-test-clients";

    private WebApplicationFactory<Program> _factory = null!;
    private HttpClient _client = null!;
    private IdentityStore _identity = null!;
    private AuthTokenService _tokens = null!;
    private string _connectionString = null!;

    public Task InitializeAsync()
    {
        _connectionString = Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING")
            ?? throw new InvalidOperationException(
                "Set ACADEMIYAT_TEST_CONNECTION_STRING to a disposable PostgreSQL test database.");

        _factory = new WebApplicationFactory<Program>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Testing");
            builder.ConfigureAppConfiguration((_, configuration) =>
                configuration.AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["ConnectionStrings:Academiyat"] = _connectionString,
                    ["Auth:SigningKey"] = SigningKey,
                    ["Auth:Issuer"] = Issuer,
                    ["Auth:Audience"] = Audience
                }));
        });

        _client = _factory.CreateClient();
        _identity = _factory.Services.GetRequiredService<IdentityStore>();
        _tokens = _factory.Services.GetRequiredService<AuthTokenService>();
        return Task.CompletedTask;
    }

    public async Task DisposeAsync()
    {
        _client?.Dispose();
        if (_factory is not null)
            await _factory.DisposeAsync();
    }

    [PostgresRequiredFact]
    public async Task Auth_me_uses_real_jwt_validation_and_current_database_role()
    {
        using (var anonymousResponse = await _client.GetAsync("/api/v1/auth/me"))
            Assert.Equal(HttpStatusCode.Unauthorized, anonymousResponse.StatusCode);

        var email = $"http-auth-{Guid.NewGuid():N}@example.com";
        const string password = "Integration-Test-Password-2026!";
        var registration = await _identity.RegisterAsync(email, password, CancellationToken.None);
        Assert.Null(registration.Error);
        var user = Assert.IsType<AcademyUser>(registration.User);

        try
        {
            _client.DefaultRequestHeaders.Authorization =
                new AuthenticationHeaderValue("Bearer", _tokens.Create(user));
            using (var validResponse = await _client.GetAsync("/api/v1/auth/me"))
            {
                Assert.Equal(HttpStatusCode.OK, validResponse.StatusCode);
                var body = await validResponse.Content.ReadAsStringAsync();
                Assert.Contains(user.Id.ToString(), body, StringComparison.OrdinalIgnoreCase);
                Assert.Contains("\"role\":\"student\"", body, StringComparison.Ordinal);
            }

            // A valid student identity must not pass the SuperAdmin endpoint policy.
            using (var studentAdminResponse = await _client.GetAsync("/api/v1/admin/institutions"))
                Assert.Equal(HttpStatusCode.Forbidden, studentAdminResponse.StatusCode);

            await using (var connection = new NpgsqlConnection(_connectionString))
            {
                await connection.OpenAsync();
                await using var promote = new NpgsqlCommand(
                    "UPDATE academy_users SET global_role = 'super_admin' WHERE id = @id;", connection);
                promote.Parameters.AddWithValue("id", user.Id);
                Assert.Equal(1, await promote.ExecuteNonQueryAsync());
            }

            var promotedUser = user with { Role = "super_admin" };
            _client.DefaultRequestHeaders.Authorization =
                new AuthenticationHeaderValue("Bearer", _tokens.Create(promotedUser));
            using (var superAdminResponse = await _client.GetAsync("/api/v1/admin/institutions"))
                Assert.Equal(HttpStatusCode.OK, superAdminResponse.StatusCode);

            // A correctly signed old student token is rejected after the database role changes.
            _client.DefaultRequestHeaders.Authorization =
                new AuthenticationHeaderValue("Bearer", _tokens.Create(user));
            using (var staleRoleResponse = await _client.GetAsync("/api/v1/auth/me"))
                Assert.Equal(HttpStatusCode.Unauthorized, staleRoleResponse.StatusCode);

            await using (var connection = new NpgsqlConnection(_connectionString))
            {
                await connection.OpenAsync();
                await using var deactivate = new NpgsqlCommand(
                    "UPDATE academy_users SET is_active = false WHERE id = @id;", connection);
                deactivate.Parameters.AddWithValue("id", user.Id);
                Assert.Equal(1, await deactivate.ExecuteNonQueryAsync());
            }

            _client.DefaultRequestHeaders.Authorization =
                new AuthenticationHeaderValue("Bearer", _tokens.Create(promotedUser));
            using var inactiveResponse = await _client.GetAsync("/api/v1/auth/me");
            Assert.Equal(HttpStatusCode.Unauthorized, inactiveResponse.StatusCode);
        }
        finally
        {
            _client.DefaultRequestHeaders.Authorization = null;
            await using var connection = new NpgsqlConnection(_connectionString);
            await connection.OpenAsync();
            await using var delete = new NpgsqlCommand(
                "DELETE FROM academy_users WHERE id = @id;", connection);
            delete.Parameters.AddWithValue("id", user.Id);
            await delete.ExecuteNonQueryAsync();
        }
    }
}

public sealed class PostgresRequiredFactAttribute : FactAttribute
{
    public PostgresRequiredFactAttribute()
    {
        if (string.IsNullOrWhiteSpace(
            Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING")))
        {
            Skip = "Requires ACADEMIYAT_TEST_CONNECTION_STRING pointing to a disposable PostgreSQL test database.";
        }
    }
}
