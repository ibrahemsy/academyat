namespace Academiyat.Api;

public static class ApiReadinessPolicy
{
    public static int GetStatusCode(bool identityStoreAvailable) =>
        identityStoreAvailable
            ? StatusCodes.Status200OK
            : StatusCodes.Status503ServiceUnavailable;
}
