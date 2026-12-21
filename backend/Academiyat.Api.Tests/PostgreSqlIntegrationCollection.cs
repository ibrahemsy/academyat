using Xunit;

namespace Academiyat.Api.Tests;

/// <summary>
/// Database integration tests share one PostgreSQL database. Schema bootstrap and
/// versioned migrations must not run concurrently with account or wallet mutations.
/// </summary>
[CollectionDefinition(Name, DisableParallelization = true)]
public sealed class PostgreSqlIntegrationCollection
{
    public const string Name = "PostgreSQL integration";
}
