using Microsoft.Extensions.Hosting;

namespace Academiyat.Api;

public sealed class PlatformSubscriptionExpiryWorker(
    IServiceScopeFactory scopeFactory,
    ILogger<PlatformSubscriptionExpiryWorker> logger) : BackgroundService
{
    private static readonly TimeSpan SweepInterval = TimeSpan.FromMinutes(5);

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        using var timer = new PeriodicTimer(SweepInterval);
        while (await timer.WaitForNextTickAsync(stoppingToken))
        {
            try
            {
                await using var scope = scopeFactory.CreateAsyncScope();
                var subscriptions = scope.ServiceProvider
                    .GetRequiredService<PlatformSubscriptionStore>();
                var result = await subscriptions.ExpireDueAsync(100, stoppingToken);

                if (result.Error is not null)
                {
                    logger.LogWarning(
                        "Platform subscription expiry sweep did not complete: {Error}",
                        result.Error);
                    continue;
                }

                if (result.ExpiredSubscriptions > 0 || result.ExpiredCheckoutIntents > 0)
                {
                    logger.LogInformation(
                        "Platform subscription expiry sweep completed. Expired subscriptions: {Subscriptions}; checkout intents: {CheckoutIntents}",
                        result.ExpiredSubscriptions,
                        result.ExpiredCheckoutIntents);
                }
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
            {
                break;
            }
            catch (Exception exception)
            {
                logger.LogError(exception, "Unexpected platform subscription expiry sweep failure.");
            }
        }
    }
}
