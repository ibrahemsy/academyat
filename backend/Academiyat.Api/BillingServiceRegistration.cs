namespace Academiyat.Api;

/// <summary>
/// DI and endpoint registration for marketplace billing.
/// Call from Program.cs:
///   builder.Services.AddMarketplaceBilling();
///   app.MapEducatorCreatorEndpoints();
///   app.MapMarketplaceBillingEndpoints();
/// </summary>
public static class BillingServiceRegistration
{
    public static IServiceCollection AddMarketplaceBilling(this IServiceCollection services)
    {
        services.AddSingleton<EducatorStore>();
        services.AddSingleton<CreatorWorkspaceStore>();
        services.AddSingleton<MarketplaceBillingStore>();
        services.AddSingleton<SandboxPaymentProvider>();
        services.AddSingleton<IPaymentProvider>(sp => sp.GetRequiredService<SandboxPaymentProvider>());
        services.AddSingleton<PaymentProviderResolver>();
        return services;
    }
}
