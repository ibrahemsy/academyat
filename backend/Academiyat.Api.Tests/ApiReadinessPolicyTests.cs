using Academiyat.Api;
using Microsoft.AspNetCore.Http;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class ApiReadinessPolicyTests
{
    [Fact]
    public void Reports_ready_only_when_identity_store_is_available()
    {
        Assert.Equal(StatusCodes.Status200OK, ApiReadinessPolicy.GetStatusCode(true));
        Assert.Equal(StatusCodes.Status503ServiceUnavailable, ApiReadinessPolicy.GetStatusCode(false));
    }
}
