using System.Security.Claims;
using System.Text;
using System.Security.Cryptography;
using System.Text.Json.Nodes;
using Npgsql;

namespace Academiyat.Api;

public static class MarketplaceBillingEndpoints
{
    private const int MaxWebhookBodyBytes = 64 * 1024;

    public static void MapMarketplaceBillingEndpoints(this WebApplication app)
    {
        // ---------- Super-admin: platform plans ----------
        app.MapPost("/api/v1/admin/billing/plans", async (
            CreatePlanRequest request,
            ClaimsPrincipal principal,
            MarketplaceBillingStore billing,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            if (!IsSuperAdmin(principal)) return Results.Forbid();
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            var display = request.DisplayName ?? new JsonObject { ["en"] = request.PlanKey ?? "plan" };
            var (plan, error) = await billing.CreatePlanAsync(
                request.PlanKey ?? "",
                display,
                request.BillingInterval ?? "monthly",
                ct);

            if (error is not null) return Results.BadRequest(new { code = error });

            await identity.RecordAuditEventAsync(
                userId, null, "billing.plan_created", "platform_subscription_plan",
                plan!.Id.ToString(), new JsonObject { ["planKey"] = plan.PlanKey }, ct);

            return Results.Created($"/api/v1/admin/billing/plans/{plan.Id}", plan);
        }).RequireAuthorization("SuperAdmin");

        app.MapGet("/api/v1/admin/billing/plans", async (
            ClaimsPrincipal principal,
            MarketplaceBillingStore billing,
            bool? activeOnly,
            CancellationToken ct) =>
        {
            if (!IsSuperAdmin(principal)) return Results.Forbid();
            var (plans, error) = await billing.ListPlansWithStatusAsync(activeOnly ?? true, ct);
            if (error == "database_unavailable")
                return Results.Problem(
                    statusCode: StatusCodes.Status503ServiceUnavailable,
                    title: "billing_plans_unavailable");
            return Results.Ok(plans);
        }).RequireAuthorization("SuperAdmin");

        // ---------- Super-admin: prices (only super_admin may change) ----------
        app.MapPost("/api/v1/admin/billing/plans/{planId:guid}/prices", async (
            Guid planId,
            SetPriceRequest request,
            ClaimsPrincipal principal,
            MarketplaceBillingStore billing,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            // Defense in depth: policy + explicit role check
            if (!IsSuperAdmin(principal)) return Results.Forbid();
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            var (price, error) = await billing.SetPriceAsync(
                planId,
                request.CountryCode,
                request.CurrencyCode ?? "",
                request.AmountMinor,
                request.Provider ?? "web",
                request.ProviderProductId,
                userId.Value,
                request.Reason ?? "",
                ct);

            if (error is not null) return Results.BadRequest(new { code = error });

            await identity.RecordAuditEventAsync(
                userId, null, "billing.price_changed", "platform_price",
                price!.Id.ToString(),
                new JsonObject
                {
                    ["planId"] = planId.ToString(),
                    ["amountMinor"] = price.AmountMinor,
                    ["currency"] = price.CurrencyCode,
                    ["provider"] = price.Provider,
                    ["country"] = price.CountryCode
                }, ct);

            return Results.Created($"/api/v1/admin/billing/prices/{price.Id}", price);
        }).RequireAuthorization("SuperAdmin");

        app.MapGet("/api/v1/billing/plans/{planId:guid}/price", async (
            Guid planId,
            string? countryCode,
            string currencyCode,
            string? provider,
            MarketplaceBillingStore billing,
            CancellationToken ct) =>
        {
            var price = await billing.GetEffectivePriceAsync(
                planId, countryCode, currencyCode, provider ?? "web", DateTimeOffset.UtcNow, ct);
            if (price is null) return Results.NotFound(new { code = "price_not_found" });
            return Results.Ok(price);
        });

        // ---------- Super-admin: commission rules ----------
        app.MapPost("/api/v1/admin/billing/commission-rules", async (
            UpsertCommissionRuleRequest request,
            ClaimsPrincipal principal,
            MarketplaceBillingStore billing,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            if (!IsSuperAdmin(principal)) return Results.Forbid();
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            var (rule, error) = await billing.UpsertCommissionRuleAsync(
                request.CreatorProfileId,
                request.CountryCode,
                request.ProductType ?? "course",
                request.CommissionBasisPoints,
                userId.Value,
                ct);

            if (error is not null) return Results.BadRequest(new { code = error });

            await identity.RecordAuditEventAsync(
                userId, null, "billing.commission_rule_set", "marketplace_commission_rule",
                rule!.Id.ToString(),
                new JsonObject
                {
                    ["productType"] = rule.ProductType,
                    ["basisPoints"] = rule.CommissionBasisPoints,
                    ["country"] = rule.CountryCode
                }, ct);

            return Results.Created($"/api/v1/admin/billing/commission-rules/{rule.Id}", rule);
        }).RequireAuthorization("SuperAdmin");

        // ---------- Super-admin: provider eligibility ----------
        app.MapPost("/api/v1/admin/billing/providers", async (
            UpsertProviderConfigRequest request,
            ClaimsPrincipal principal,
            MarketplaceBillingStore billing,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            if (!IsSuperAdmin(principal)) return Results.Forbid();
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            var (config, error) = await billing.UpsertProviderConfigAsync(
                request.ProviderKey ?? "",
                request.CountryCode,
                request.CurrencyCode,
                request.Environment ?? "sandbox",
                request.Status ?? "disabled",
                request.CredentialsSecretReference,
                request.Capabilities,
                ct);

            if (error is not null) return Results.BadRequest(new { code = error });

            await identity.RecordAuditEventAsync(
                userId, null, "billing.provider_config_upserted", "payment_provider_config",
                config!.Id.ToString(),
                new JsonObject
                {
                    ["providerKey"] = config.ProviderKey,
                    ["country"] = config.CountryCode,
                    ["status"] = config.Status,
                    ["environment"] = config.Environment
                }, ct);

            return Results.Ok(new
            {
                config.Id,
                config.ProviderKey,
                config.CountryCode,
                config.CurrencyCode,
                config.Environment,
                config.Status,
                // Never expose secret reference content to clients beyond existence flag
                hasCredentialsReference = !string.IsNullOrEmpty(config.CredentialsSecretReference),
                config.Capabilities,
                config.CreatedAt
            });
        }).RequireAuthorization("SuperAdmin");


        app.MapGet("/api/v1/admin/billing/providers", async (
            ClaimsPrincipal principal,
            MarketplaceBillingStore billing,
            string? providerKey, string? countryCode, string? currencyCode,
            string? environment, string? status, int? page, int? pageSize,
            CancellationToken ct) =>
        {
            if (!IsSuperAdmin(principal)) return Results.Forbid();
            var (items, total, error) = await billing.ListProviderConfigsAsync(
                providerKey, countryCode, currencyCode, environment, status,
                page ?? 1, pageSize ?? 25, ct);
            if (error is not null)
                return error switch
                {
                    "database_unavailable" => Results.Problem(
                        title: "Billing database is unavailable", statusCode: 503),
                    _ => Results.BadRequest(new { code = error })
                };
            return Results.Ok(new
            {
                items = items!.Select(config => new
                {
                    config.Id, config.ProviderKey, config.CountryCode, config.CurrencyCode,
                    config.Environment, config.Status,
                    hasCredentialsReference = !string.IsNullOrEmpty(config.CredentialsSecretReference),
                    config.Capabilities, config.CreatedAt
                }),
                totalCount = total,
                page = page ?? 1,
                pageSize = pageSize ?? 25
            });
        }).RequireAuthorization("SuperAdmin");

        // ---------- Creator: earnings & payouts ----------
        app.MapGet("/api/v1/creator/earnings/balance", async (
            ClaimsPrincipal principal,
            CreatorWorkspaceStore creator,
            MarketplaceBillingStore billing,
            string currencyCode,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            if (!MarketplaceBillingStore.TryNormalizeCurrencyCode(
                    currencyCode, out var currency) || currency is null)
                return Results.BadRequest(new { code = "invalid_currency" });

            var workspace = await creator.GetByUserIdAsync(userId.Value, ct);
            if (workspace is null) return Results.NotFound(new { code = "workspace_not_found" });

            try
            {
                var summary = await billing.GetCreatorEarningsSummaryAsync(
                    workspace.Id, currency, ct);
                return Results.Ok(new
                {
                    creatorProfileId = workspace.Id,
                    summary.CurrencyCode,
                    summary.PendingMinor,
                    summary.HeldMinor,
                    summary.AvailableMinor,
                    summary.ReversedMinor,
                    summary.ReservedMinor,
                    summary.SpendableMinor,
                    summary.PaidOutMinor
                });
            }
            catch (InvalidOperationException ex) when (ex.Message == "database_unavailable")
            {
                return Results.Problem(
                    statusCode: StatusCodes.Status503ServiceUnavailable,
                    title: "database_unavailable");
            }
            catch (Exception ex) when (ex is NpgsqlException or TimeoutException)
            {
                return Results.Problem(
                    statusCode: StatusCodes.Status503ServiceUnavailable,
                    title: "earnings_summary_unavailable");
            }
        }).RequireAuthorization();

        app.MapGet("/api/v1/creator/earnings/ledger", async (
            ClaimsPrincipal principal,
            CreatorWorkspaceStore creator,
            MarketplaceBillingStore billing,
            string currencyCode,
            DateTimeOffset? createdFrom,
            DateTimeOffset? createdTo,
            int? page,
            int? pageSize,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            var workspace = await creator.GetByUserIdAsync(userId.Value, ct);
            if (workspace is null) return Results.NotFound(new { code = "workspace_not_found" });

            try
            {
                var (result, error) = await billing.ListCreatorEarningsAsync(
                    workspace.Id, currencyCode, createdFrom, createdTo,
                    page ?? 1, pageSize ?? 25, ct);
                if (error is not null)
                    return error switch
                    {
                        "database_unavailable" => Results.Problem(
                            statusCode: StatusCodes.Status503ServiceUnavailable,
                            title: "database_unavailable"),
                        "invalid_currency" or "invalid_date_range" or "invalid_pagination"
                            => Results.BadRequest(new { code = error }),
                        _ => Results.Problem(statusCode: 500, title: "earnings_ledger_unavailable")
                    };
                return Results.Ok(result);
            }
            catch (Exception ex) when (ex is NpgsqlException or TimeoutException)
            {
                return Results.Problem(
                    statusCode: StatusCodes.Status503ServiceUnavailable,
                    title: "earnings_ledger_unavailable");
            }
        }).RequireAuthorization();

        app.MapGet("/api/v1/creator/payouts", async (
            ClaimsPrincipal principal,
            CreatorWorkspaceStore creator,
            MarketplaceBillingStore billing,
            int? page,
            int? pageSize,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            var workspace = await creator.GetByUserIdAsync(userId.Value, ct);
            if (workspace is null) return Results.NotFound(new { code = "workspace_not_found" });

            try
            {
                var (result, error) = await billing.ListCreatorPayoutRequestsAsync(
                    workspace.Id, page ?? 1, pageSize ?? 25, ct);
                if (error is not null)
                    return error switch
                    {
                        "database_unavailable" => Results.Problem(
                            statusCode: StatusCodes.Status503ServiceUnavailable,
                            title: "database_unavailable"),
                        "invalid_pagination" => Results.BadRequest(new { code = error }),
                        _ => Results.Problem(statusCode: 500, title: "payout_history_unavailable")
                    };
                return Results.Ok(result);
            }
            catch (Exception ex) when (ex is NpgsqlException or TimeoutException)
            {
                return Results.Problem(
                    statusCode: StatusCodes.Status503ServiceUnavailable,
                    title: "payout_history_unavailable");
            }
        }).RequireAuthorization();

        app.MapPost("/api/v1/creator/payouts", async (
            CreatePayoutRequest request,
            ClaimsPrincipal principal,
            CreatorWorkspaceStore creator,
            MarketplaceBillingStore billing,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            var workspace = await creator.GetByUserIdAsync(userId.Value, ct);
            if (workspace is null) return Results.NotFound(new { code = "workspace_not_found" });
            if (workspace.Status != "active")
                return Results.BadRequest(new { code = "workspace_not_active" });

            var (payout, error) = await billing.CreatePayoutRequestAsync(
                workspace.Id,
                request.CurrencyCode ?? "",
                request.AmountMinor,
                request.PayoutProvider ?? "sandbox",
                request.DestinationReference ?? "",
                ct);

            if (error is not null) return Results.BadRequest(new { code = error });

            await identity.RecordAuditEventAsync(
                userId, null, "billing.payout_requested", "creator_payout_request",
                payout!.Id.ToString(),
                new JsonObject
                {
                    ["creatorProfileId"] = payout.CreatorProfileId.ToString(),
                    ["amountMinor"] = payout.AmountMinor,
                    ["currency"] = payout.CurrencyCode,
                    ["payoutProvider"] = payout.PayoutProvider,
                    ["initialStatus"] = payout.Status
                }, ct);

            return Results.Created($"/api/v1/creator/payouts/{payout.Id}", payout);
        }).RequireAuthorization();

        app.MapPost("/api/v1/creator/payouts/{requestId:guid}/cancel", async (
            Guid requestId,
            ClaimsPrincipal principal,
            CreatorWorkspaceStore creator,
            MarketplaceBillingStore billing,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            var workspace = await creator.GetByUserIdAsync(userId.Value, ct);
            if (workspace is null) return Results.NotFound(new { code = "workspace_not_found" });

            var (payout, error) = await billing.CancelCreatorPayoutRequestAsync(
                requestId, workspace.Id, ct);
            if (error == "request_not_found_or_not_cancellable")
                return Results.Conflict(new { code = error });
            if (error is not null)
                return Results.Problem(statusCode: StatusCodes.Status503ServiceUnavailable,
                    title: error);

            await identity.RecordAuditEventAsync(
                userId, null, "billing.payout_cancelled_by_creator", "creator_payout_request",
                payout!.Id.ToString(),
                new JsonObject
                {
                    ["creatorProfileId"] = payout.CreatorProfileId.ToString(),
                    ["amountMinor"] = payout.AmountMinor,
                    ["currency"] = payout.CurrencyCode,
                    ["status"] = payout.Status
                }, ct);

            return Results.Ok(payout);
        }).RequireAuthorization();

        app.MapGet("/api/v1/admin/billing/payouts", async (
            ClaimsPrincipal principal,
            MarketplaceBillingStore billing,
            int? page,
            int? pageSize,
            string? status,
            CancellationToken ct) =>
        {
            if (!IsSuperAdmin(principal)) return Results.Forbid();
            var (result, error) = await billing.ListOpenPayoutRequestsWithStatusAsync(
                page ?? 1, pageSize ?? 25, status, ct);
            if (error == "database_unavailable")
                return Results.Problem(
                    statusCode: StatusCodes.Status503ServiceUnavailable,
                    title: "payout_review_queue_unavailable");
            if (error == "invalid_pagination")
                return Results.BadRequest(new { code = error, maximumPageSize = 100 });
            if (error == "invalid_status_filter")
                return Results.BadRequest(new { code = error });
            return Results.Ok(result);
        }).RequireAuthorization("SuperAdmin");

        app.MapPost("/api/v1/admin/billing/payouts/{requestId:guid}/review", async (
            Guid requestId,
            ReviewPayoutRequest request,
            ClaimsPrincipal principal,
            MarketplaceBillingStore billing,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            if (!IsSuperAdmin(principal)) return Results.Forbid();
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            var (payout, error) = await billing.ReviewPayoutRequestAsync(
                requestId, userId.Value, request.Status ?? "", request.ProviderPayoutReference, ct);

            if (error == "provider_payout_not_supported")
                return Results.Conflict(new
                {
                    code = error,
                    message = "A verified provider transfer is required before a payout can be marked paid."
                });
            if (error is not null) return Results.BadRequest(new { code = error });

            await identity.RecordAuditEventAsync(
                userId, null, "billing.payout_reviewed", "creator_payout_request",
                payout!.Id.ToString(),
                new JsonObject
                {
                    ["creatorProfileId"] = payout.CreatorProfileId.ToString(),
                    ["amountMinor"] = payout.AmountMinor,
                    ["currency"] = payout.CurrencyCode,
                    ["payoutProvider"] = payout.PayoutProvider,
                    ["status"] = payout.Status,
                    // Record only whether a provider reference exists; never copy payout
                    // destination details or provider credentials into the audit stream.
                    ["hasProviderPayoutReference"] = !string.IsNullOrWhiteSpace(
                        payout.ProviderPayoutReference)
                }, ct);

            return Results.Ok(payout);
        }).RequireAuthorization("SuperAdmin");



        app.MapGet("/api/v1/billing/subscription-plans", async (
            string currencyCode,
            string? countryCode,
            MarketplaceBillingStore billing,
            CancellationToken ct) =>
        {
            if (!MarketplaceBillingStore.TryNormalizeCurrencyCode(currencyCode, out var currency)
                || currency is null)
                return Results.BadRequest(new { code = "invalid_currency_code" });
            string? country = null;
            if (!string.IsNullOrWhiteSpace(countryCode)
                && !MarketplaceBillingStore.TryNormalizeCountryCode(countryCode, out country))
                return Results.BadRequest(new { code = "invalid_country_code" });
            var (plans, error) = await billing.ListPlansWithStatusAsync(true, ct);
            if (error is not null)
                return Results.Problem(
                    statusCode: StatusCodes.Status503ServiceUnavailable,
                    title: "subscription_plans_unavailable");

            var items = new List<object>();
            foreach (var plan in plans)
            {
                if (plan.BillingInterval is not ("monthly" or "yearly")) continue;
                var price = await billing.GetEffectivePriceAsync(
                    plan.Id, country, currency, "web", DateTimeOffset.UtcNow, ct);
                if (price is null || price.AmountMinor <= 0) continue;
                items.Add(new
                {
                    planId = plan.Id,
                    plan.PlanKey,
                    plan.DisplayName,
                    plan.BillingInterval,
                    priceId = price.Id,
                    price.CountryCode,
                    price.CurrencyCode,
                    price.AmountMinor
                });
            }
            return Results.Ok(new { items, currencyCode = currency, countryCode = country });
        });

        // ---------- Platform subscription checkout (server-priced; no creator attribution) ----------
        app.MapPost("/api/v1/billing/subscriptions/checkout", async (
            PlatformSubscriptionCheckoutRequest request,
            ClaimsPrincipal principal,
            MarketplaceBillingStore billing,
            PaymentProviderResolver resolver,
            PlatformSubscriptionStore subscriptions,
            IConfiguration configuration,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            if (request.PlanId == Guid.Empty)
                return Results.BadRequest(new { code = "valid_plan_id_required" });
            var idempotencyKey = NormalizeIdempotencyKey(request.IdempotencyKey);
            if (idempotencyKey is null)
                return Results.BadRequest(new { code = "valid_idempotency_key_required" });
            if (!MarketplaceBillingStore.TryNormalizeCurrencyCode(request.CurrencyCode, out var currency)
                || currency is null)
                return Results.BadRequest(new { code = "invalid_currency_code" });

            string? countryCode = null;
            if (!string.IsNullOrWhiteSpace(request.CountryCode)
                && !MarketplaceBillingStore.TryNormalizeCountryCode(request.CountryCode, out countryCode))
                return Results.BadRequest(new { code = "invalid_country_code" });
            if (!TryNormalizeCheckoutReturnUrl(request.SuccessUrl, out var successUrl)
                || !TryNormalizeCheckoutReturnUrl(request.CancelUrl, out var cancelUrl))
                return Results.BadRequest(new { code = "valid_https_return_urls_required" });

            if (!billing.IsAvailable || !subscriptions.IsAvailable)
                return Results.Problem(statusCode: StatusCodes.Status503ServiceUnavailable,
                    title: "subscription_checkout_storage_unavailable");

            var (current, currentError) = await subscriptions.GetCurrentForUserAsync(userId.Value, ct);
            if (currentError is not null)
                return Results.Problem(statusCode: StatusCodes.Status503ServiceUnavailable,
                    title: "subscription_status_unavailable");
            if (current is not null)
                return Results.Conflict(new { code = "active_subscription_already_exists" });

            var (activePlans, planError) = await billing.ListPlansWithStatusAsync(true, ct);
            if (planError is not null)
                return Results.Problem(
                    statusCode: StatusCodes.Status503ServiceUnavailable,
                    title: "subscription_plans_unavailable");
            var selectedPlan = activePlans.FirstOrDefault(plan => plan.Id == request.PlanId);
            if (selectedPlan is null)
                return Results.NotFound(new { code = "active_subscription_plan_not_found" });
            if (selectedPlan.BillingInterval is not ("monthly" or "yearly"))
                return Results.BadRequest(new { code = "unsupported_subscription_billing_interval" });

            var price = await billing.GetEffectivePriceAsync(
                request.PlanId, countryCode, currency, "web", DateTimeOffset.UtcNow, ct);
            if (price is null || price.AmountMinor <= 0)
                return Results.NotFound(new { code = "active_subscription_price_not_found" });

            var environment = configuration["Payments:Environment"] ?? "sandbox";
            if (!environment.Equals("sandbox", StringComparison.OrdinalIgnoreCase))
                return Results.Problem(
                    title: "Live subscription checkout is not enabled for this release",
                    statusCode: StatusCodes.Status503ServiceUnavailable);

            var provider = await resolver.ResolveAsync(countryCode, currency, environment, ct);
            if (provider is null)
                return Results.BadRequest(new { code = "payment_provider_unavailable_for_market" });

            var (intentId, intentError) = await billing.CreatePlatformSubscriptionCheckoutIntentAsync(
                userId.Value, request.PlanId, price, idempotencyKey, "web", ct);
            if (intentError is not null)
                return intentError switch
                {
                    "database_unavailable" => Results.Problem(
                        statusCode: StatusCodes.Status503ServiceUnavailable,
                        title: "subscription_checkout_storage_unavailable"),
                    "idempotency_key_conflict" or "checkout_intent_terminal"
                        or "checkout_already_in_progress"
                        => Results.Conflict(new { code = intentError }),
                    _ => Results.BadRequest(new { code = intentError })
                };

            var metadata = new JsonObject
            {
                ["purchase_kind"] = "platform_subscription",
                ["subscription_checkout_intent_id"] = intentId!.Value.ToString(),
                ["learner_user_id"] = userId.Value.ToString(),
                ["plan_id"] = request.PlanId.ToString(),
                ["price_id"] = price.Id.ToString(),
                ["country_code"] = countryCode,
                ["product_type"] = "subscription"
            };
            var session = await provider.CreateCheckoutSessionAsync(new PaymentCheckoutRequest(
                userId.Value, null, idempotencyKey, currency, price.AmountMinor,
                "subscription", countryCode, "Platform subscription", successUrl, cancelUrl, metadata), ct);
            if (!session.Success)
                return Results.BadRequest(new { code = session.ErrorCode ?? "checkout_failed" });
            if (string.IsNullOrWhiteSpace(session.CheckoutUrl)
                || string.IsNullOrWhiteSpace(session.ProviderSessionId))
                return Results.Problem(
                    title: "Payment provider returned an incomplete checkout session",
                    statusCode: StatusCodes.Status502BadGateway);

            await billing.SavePlatformSubscriptionCheckoutSessionAsync(
                intentId.Value, session.ProviderSessionId, ct);

            return Results.Ok(new
            {
                checkoutUrl = session.CheckoutUrl,
                providerSessionId = session.ProviderSessionId,
                planId = request.PlanId,
                priceId = price.Id,
                amountMinor = price.AmountMinor,
                currencyCode = price.CurrencyCode,
                provider = provider.ProviderKey,
                environment = provider.Environment
            });
        }).RequireAuthorization();

        // ---------- Checkout (sandbox) ----------
        app.MapPost("/api/v1/billing/checkout", async (
            CheckoutRequest request,
            ClaimsPrincipal principal,
            MarketplaceBillingStore billing,
            PaymentProviderResolver resolver,
            CreatorWorkspaceStore creator,
            CreatorCourseStore courses,
            IConfiguration configuration,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            if (request.CreatorProfileId is null)
                return Results.BadRequest(new { code = "creator_required" });

            var targetCreator = await creator.GetByIdAsync(request.CreatorProfileId.Value, ct);
            if (targetCreator is null || targetCreator.Status != "active")
                return Results.NotFound(new { code = "active_creator_not_found" });

            var idempotencyKey = NormalizeIdempotencyKey(request.IdempotencyKey);
            if (idempotencyKey is null)
                return Results.BadRequest(new { code = "valid_idempotency_key_required" });

            if (!MarketplaceBillingStore.TryNormalizeCurrencyCode(
                    request.CurrencyCode, out var currency) || currency is null)
                return Results.BadRequest(new { code = "invalid_currency_code" });

            var productType = string.IsNullOrWhiteSpace(request.ProductType)
                ? "course"
                : request.ProductType.Trim();
            if (!IsSupportedProductType(productType))
                return Results.BadRequest(new { code = "unsupported_product_type" });
            if (productType != "course")
                return Results.BadRequest(new { code = "product_type_not_yet_server_priced" });
            if (request.CourseId is null || request.CourseId == Guid.Empty)
                return Results.BadRequest(new { code = "course_id_required" });

            string? countryCode = null;
            if (!string.IsNullOrWhiteSpace(request.CountryCode))
            {
                if (!MarketplaceBillingStore.TryNormalizeCountryCode(
                        request.CountryCode, out countryCode) || countryCode is null)
                    return Results.BadRequest(new { code = "invalid_country_code" });
            }

            if (request.Description is { Length: > 200 })
                return Results.BadRequest(new { code = "description_too_long" });

            if (!TryNormalizeCheckoutReturnUrl(request.SuccessUrl, out var successUrl)
                || !TryNormalizeCheckoutReturnUrl(request.CancelUrl, out var cancelUrl))
                return Results.BadRequest(new { code = "valid_https_return_urls_required" });

            if (countryCode is null)
                return Results.BadRequest(new { code = "country_code_required_for_course_price" });
            if (!courses.IsAvailable)
                return Results.Problem(statusCode: StatusCodes.Status503ServiceUnavailable,
                    title: "course_pricing_database_unavailable");

            var coursePrice = await courses.GetPublishedCoursePriceAsync(
                request.CourseId.Value, countryCode, currency, ct);
            if (coursePrice is null)
                return Results.NotFound(new { code = "published_course_price_not_found_for_market" });
            if (coursePrice.Value.CreatorWorkspaceId != request.CreatorProfileId.Value)
                return Results.BadRequest(new { code = "course_creator_mismatch" });
            var amountMinor = coursePrice.Value.AmountMinor;

            // This release exposes only the sandbox adapter; server-resolved prices are
            // used even in sandbox so caller-supplied amounts can never set the charge.
            var env = configuration["Payments:Environment"] ?? "sandbox";
            if (!env.Equals("sandbox", StringComparison.OrdinalIgnoreCase))
                return Results.Problem(
                    title: "Live checkout is not enabled for this release",
                    statusCode: StatusCodes.Status503ServiceUnavailable);

            var provider = await resolver.ResolveAsync(
                countryCode, currency, env, ct);

            if (provider is null)
                return Results.BadRequest(new { code = "payment_provider_unavailable_for_market" });

            var intentError = await billing.CreateCheckoutIntentAsync(
                userId.Value,
                request.CreatorProfileId.Value,
                provider.ProviderKey,
                idempotencyKey,
                currency,
                amountMinor,
                productType,
                countryCode,
                request.Description,
                request.CourseId,
                ct);
            if (intentError is not null)
                return intentError switch
                {
                    "database_unavailable" => Results.Problem(
                        title: "Checkout intent storage is unavailable",
                        statusCode: StatusCodes.Status503ServiceUnavailable),
                    "idempotency_key_conflict" or "checkout_already_captured" => Results.Conflict(
                        new { code = intentError }),
                    _ => Results.BadRequest(new { code = intentError })
                };

            var session = await provider.CreateCheckoutSessionAsync(new PaymentCheckoutRequest(
                userId,
                request.CreatorProfileId.Value,
                idempotencyKey,
                currency,
                amountMinor,
                productType,
                countryCode,
                request.Description,
                successUrl,
                cancelUrl,
                BuildServerOwnedCheckoutMetadata(
                    request.Metadata,
                    userId.Value,
                    request.CreatorProfileId.Value,
                    productType,
                    countryCode,
                    request.CourseId)), ct);

            if (!session.Success)
                return Results.BadRequest(new { code = session.ErrorCode ?? "checkout_failed" });
            if (string.IsNullOrWhiteSpace(session.CheckoutUrl)
                || string.IsNullOrWhiteSpace(session.ProviderSessionId))
                return Results.Problem(
                    title: "Payment provider returned an incomplete checkout session",
                    statusCode: StatusCodes.Status502BadGateway);

            await billing.SaveCheckoutSessionAsync(
                idempotencyKey,
                session.ProviderSessionId,
                ct);

            return Results.Ok(new
            {
                checkoutUrl = session.CheckoutUrl,
                providerSessionId = session.ProviderSessionId,
                provider = provider.ProviderKey,
                environment = provider.Environment
            });
        }).RequireAuthorization();

        // ---------- Webhook (sandbox) — no auth; signature verified ----------
        app.MapPost("/api/v1/billing/webhooks/sandbox", async (
            HttpRequest httpRequest,
            SandboxPaymentProvider sandbox,
            MarketplaceBillingStore billing,
            CreatorCourseStore courses,
            PlatformSubscriptionStore subscriptions,
            CancellationToken ct) =>
        {
            var rawBody = await ReadBoundedWebhookBodyAsync(
                httpRequest.Body, httpRequest.ContentLength, MaxWebhookBodyBytes, ct);
            if (rawBody is null)
                return Results.StatusCode(StatusCodes.Status413PayloadTooLarge);

            var headers = httpRequest.Headers.ToDictionary(
                h => h.Key, h => h.Value.ToString(), StringComparer.OrdinalIgnoreCase);

            var result = await sandbox.ProcessWebhookAsync(rawBody, headers, ct);
            if (!result.Accepted)
                return Results.Unauthorized();

            JsonObject? webhookPayload = null;
            try { webhookPayload = JsonNode.Parse(rawBody) as JsonObject; }
            catch { /* provider parser already rejects malformed payloads */ }

            if (webhookPayload is not null
                && string.Equals(
                    webhookPayload["purchase_kind"]?.ToString(),
                    "platform_subscription",
                    StringComparison.Ordinal))
            {
                if (result.Status is "failed" or "cancelled")
                {
                    if (result.IdempotencyKey is null)
                        return Results.BadRequest(new { code = "subscription_checkout_idempotency_required" });
                    var terminalUpdated = await billing.MarkPlatformSubscriptionCheckoutTerminalAsync(
                        result.IdempotencyKey, result.ProviderTransactionId, result.Status, ct);
                    if (!terminalUpdated)
                        return Results.Conflict(new { code = "subscription_checkout_terminal_conflict" });
                    return Results.Ok(new { accepted = true, status = result.Status });
                }

                if (result.Status != "captured"
                    || result.ProviderEventId is null
                    || result.IdempotencyKey is null
                    || result.ProviderTransactionId is null
                    || result.AmountMinor is null
                    || result.CurrencyCode is null
                    || !Guid.TryParse(
                        webhookPayload["subscription_checkout_intent_id"]?.ToString(),
                        out var subscriptionIntentId)
                    || !Guid.TryParse(
                        webhookPayload["learner_user_id"]?.ToString(),
                        out var subscriptionUserId)
                    || !Guid.TryParse(
                        webhookPayload["plan_id"]?.ToString(),
                        out var subscriptionPlanId)
                    || !Guid.TryParse(
                        webhookPayload["price_id"]?.ToString(),
                        out var subscriptionPriceId))
                    return Results.BadRequest(new { code = "valid_subscription_payment_event_required" });

                var payloadHash = Convert.ToHexString(
                    SHA256.HashData(Encoding.UTF8.GetBytes(rawBody))).ToLowerInvariant();
                var activation = await subscriptions.ActivateFromVerifiedCheckoutAsync(
                    subscriptionIntentId,
                    subscriptionUserId,
                    subscriptionPlanId,
                    subscriptionPriceId,
                    result.IdempotencyKey,
                    result.ProviderEventId,
                    result.EventType ?? "payment.captured",
                    result.ProviderTransactionId,
                    result.AmountMinor.Value,
                    result.CurrencyCode,
                    payloadHash,
                    ct);
                if (activation.Error == "database_unavailable")
                    return Results.Problem(
                        statusCode: StatusCodes.Status503ServiceUnavailable,
                        title: "subscription_activation_unavailable");
                if (activation.Error is not null)
                    return Results.Conflict(new { code = activation.Error });
                return Results.Ok(new
                {
                    accepted = true,
                    duplicate = activation.AlreadyProcessed,
                    subscriptionId = activation.SubscriptionId
                });
            }

            if (result.Status == "captured"
                && result.IdempotencyKey is not null
                && result.AmountMinor is not null
                && result.CurrencyCode is not null)
            {
                // Creator and product type should be in the webhook payload metadata in production.
                // For sandbox we accept explicit fields when present.
                JsonObject? payload = null;
                try { payload = JsonNode.Parse(rawBody) as JsonObject; } catch { /* ignore */ }

                if (!TryReadCapturedWebhookAttribution(
                    payload, out var learnerId, out var creatorId,
                    out var productType, out var country, out var courseId))
                    return Results.BadRequest(new { code = "valid_payment_attribution_required" });

                var matchesIntent = await billing.MatchesCheckoutIntentAsync(
                    learnerId,
                    creatorId,
                    sandbox.ProviderKey,
                    result.IdempotencyKey,
                    result.CurrencyCode,
                    result.AmountMinor.Value,
                    productType,
                    country,
                    result.ProviderTransactionId,
                    courseId,
                    ct);
                if (!matchesIntent)
                    return Results.Conflict(new { code = "checkout_intent_mismatch" });

                var (tx, entry, error) = await billing.RecordCapturedPaymentAsync(
                    learnerId,
                    creatorId,
                    sandbox.ProviderKey,
                    result.ProviderTransactionId,
                    result.IdempotencyKey,
                    result.CurrencyCode,
                    result.AmountMinor.Value,
                    productType,
                    country,
                    payload,
                    ct);

                if (error == "provider_transaction_reused")
                    return Results.Conflict(new { code = error });
                if (error is not null)
                    return Results.BadRequest(new { code = error });

                await billing.MarkCheckoutIntentCapturedAsync(
                    result.IdempotencyKey,
                    result.ProviderTransactionId!,
                    tx!.Id,
                    ct);

                if (productType == "course" && courseId is not null)
                    await courses.EnrollFromCapturedPaymentAsync(
                        learnerId, courseId.Value, tx.Id, ct);

                return Results.Ok(new
                {
                    accepted = true,
                    transactionId = tx!.Id,
                    commissionEntryId = entry?.Id,
                    status = tx.Status
                });
            }

            if (result.Status is "failed" or "cancelled"
                && result.ProviderTransactionId is not null
                && result.IdempotencyKey is not null)
            {
                var updated = await billing.MarkCheckoutIntentTerminalAsync(
                    result.IdempotencyKey,
                    result.ProviderTransactionId,
                    result.Status,
                    ct);
                if (!updated)
                    return Results.Conflict(new { code = "checkout_intent_terminal_conflict" });
                return Results.Ok(new { accepted = true, status = result.Status });
            }

            return Results.Ok(new { accepted = true, eventType = result.EventType });
        }).DisableAntiforgery();

        // ---------- Super-admin: financial transaction ledger ----------
        app.MapGet("/api/v1/admin/billing/reconciliation", async (
            ClaimsPrincipal principal, MarketplaceBillingStore billing, int? limit, CancellationToken ct) =>
        {
            if (!IsSuperAdmin(principal)) return Results.Forbid();
            var issueLimit = limit ?? 100;
            if (issueLimit is < 1 or > 500)
                return Results.BadRequest(new { code = "invalid_issue_limit" });
            var (report, error) = await billing.GetBillingReconciliationReportAsync(issueLimit, ct);
            if (error is not null)
                return error switch
                {
                    "database_unavailable" => Results.Problem(title: "Billing database is unavailable", statusCode: 503),
                    "invalid_issue_limit" => Results.BadRequest(new { code = error }),
                    _ => Results.Problem(title: "Unable to reconcile billing ledger", statusCode: 500)
                };
            return Results.Ok(report);
        }).RequireAuthorization("SuperAdmin");

        app.MapGet("/api/v1/admin/billing/transactions", async (
            ClaimsPrincipal principal,
            MarketplaceBillingStore billing,
            string? status,
            string? currencyCode,
            DateTimeOffset? createdFrom,
            DateTimeOffset? createdTo,
            int? page,
            int? pageSize,
            CancellationToken ct) =>
        {
            if (!IsSuperAdmin(principal)) return Results.Forbid();
            var currentPage = page ?? 1;
            var currentPageSize = pageSize ?? 25;
            if (currentPage < 1 || currentPageSize is < 1 or > 100)
                return Results.BadRequest(new { code = "invalid_pagination" });
            if (createdFrom is not null && createdTo is not null
                && (createdFrom.Value >= createdTo.Value
                    || createdTo.Value - createdFrom.Value > TimeSpan.FromDays(366)))
                return Results.BadRequest(new { code = "invalid_date_range" });
            var (result, error) = await billing.ListAdminPaymentTransactionsAsync(
                status, currencyCode, createdFrom, createdTo,
                currentPage, currentPageSize, ct);
            if (error is not null)
                return error switch
                {
                    "database_unavailable" => Results.Problem(
                        title: "Billing database is unavailable", statusCode: 503),
                    "invalid_status" or "invalid_currency" or "invalid_date_range" or "invalid_pagination"
                        => Results.BadRequest(new { code = error }),
                    _ => Results.Problem(title: "Unable to load billing transactions", statusCode: 500)
                };
            return Results.Ok(result);
        }).RequireAuthorization("SuperAdmin");

        // ---------- Refund (admin) ----------
        app.MapPost("/api/v1/admin/billing/transactions/{transactionId:guid}/refund", async (
            Guid transactionId,
            RefundRequest request,
            ClaimsPrincipal principal,
            MarketplaceBillingStore billing,
            CreatorCourseStore courses,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            if (!IsSuperAdmin(principal)) return Results.Forbid();
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            var (tx, error) = await billing.ApplyRefundAsync(
                transactionId, request.AmountMinor, request.Reason ?? "admin_refund", ct);

            if (error == "provider_refund_not_supported")
                return Results.Conflict(new
                {
                    code = error,
                    message = "A provider-side refund workflow is required before this payment can be refunded."
                });
            if (error is not null) return Results.BadRequest(new { code = error });
            if (tx!.Status == "refunded")
                await courses.RevokeEnrollmentForRefundAsync(tx.Id, ct);

            await identity.RecordAuditEventAsync(
                userId, null, "billing.refund_applied", "marketplace_payment_transaction",
                tx!.Id.ToString(),
                new JsonObject
                {
                    ["amountMinor"] = request.AmountMinor,
                    ["status"] = tx.Status
                }, ct);

            return Results.Ok(tx);
        }).RequireAuthorization("SuperAdmin");
    }

    /// <summary>
    /// Reads a webhook body with a strict byte limit, including requests that omit Content-Length.
    /// Returns null when the declared or streamed body exceeds the limit or is not valid UTF-8.
    /// </summary>
    public static async Task<string?> ReadBoundedWebhookBodyAsync(
        Stream body,
        long? contentLength,
        int maxBytes,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(body);
        if (maxBytes < 1) throw new ArgumentOutOfRangeException(nameof(maxBytes));
        if (contentLength is > 0 && contentLength.Value > maxBytes)
            return null;

        using var buffer = new MemoryStream(Math.Min(maxBytes, 8192));
        // Use wider arithmetic for the overflow probe so int.MaxValue remains a valid limit.
        var chunkLength = (int)Math.Min(8192L, (long)maxBytes + 1L);
        var chunk = new byte[chunkLength];
        long total = 0;
        while (true)
        {
            var remainingWithOverflowProbe = (long)maxBytes + 1L - total;
            if (remainingWithOverflowProbe <= 0)
                return null;

            var readLength = (int)Math.Min(chunk.Length, remainingWithOverflowProbe);
            var read = await body.ReadAsync(
                chunk.AsMemory(0, readLength),
                cancellationToken);
            if (read == 0) break;
            total += read;
            if (total > maxBytes) return null;
            await buffer.WriteAsync(chunk.AsMemory(0, read), cancellationToken);
        }

        try
        {
            return new UTF8Encoding(false, true).GetString(buffer.GetBuffer(), 0, (int)buffer.Length);
        }
        catch (DecoderFallbackException)
        {
            return null;
        }
    }

    public static bool IsSupportedProductType(string? productType)
        => productType is "course" or "subscription" or "live_session" or "digital_resource";

    public static bool TryNormalizeCheckoutReturnUrl(string? value, out string normalizedUrl)
    {
        normalizedUrl = "";
        var candidate = value?.Trim();
        if (string.IsNullOrEmpty(candidate) || candidate.Length > 2048
            || !Uri.TryCreate(candidate, UriKind.Absolute, out var uri)
            || uri.Scheme != Uri.UriSchemeHttps
            || string.IsNullOrWhiteSpace(uri.Host)
            || !string.IsNullOrEmpty(uri.UserInfo))
            return false;

        normalizedUrl = uri.AbsoluteUri;
        return true;
    }

    public static bool TryReadCapturedWebhookAttribution(
        JsonObject? payload,
        out Guid learnerUserId,
        out Guid creatorProfileId,
        out string productType,
        out string? countryCode,
        out Guid? courseId)
    {
        learnerUserId = Guid.Empty;
        creatorProfileId = Guid.Empty;
        productType = "";
        countryCode = null;
        courseId = null;

        if (payload is null
            || !Guid.TryParse(payload["learner_user_id"]?.ToString(), out learnerUserId)
            || learnerUserId == Guid.Empty
            || !Guid.TryParse(payload["creator_profile_id"]?.ToString(), out creatorProfileId)
            || creatorProfileId == Guid.Empty)
            return false;

        var rawProductType = payload["product_type"]?.ToString()?.Trim();
        if (rawProductType is not ("course" or "subscription" or "live_session" or "digital_resource"))
            return false;

        productType = rawProductType;
        if (productType == "course")
        {
            if (!Guid.TryParse(payload["course_id"]?.ToString(), out var parsedCourseId)
                || parsedCourseId == Guid.Empty)
                return false;
            courseId = parsedCourseId;
        }
        var rawCountry = payload["country_code"]?.ToString()?.Trim();
        if (!string.IsNullOrEmpty(rawCountry))
        {
            if (rawCountry.Length != 2 || !rawCountry.All(char.IsAsciiLetter))
                return false;
            countryCode = rawCountry.ToUpperInvariant();
        }

        return true;
    }

    public static JsonObject BuildServerOwnedCheckoutMetadata(
        JsonObject? suppliedMetadata,
        Guid learnerUserId,
        Guid creatorProfileId,
        string productType,
        string? countryCode,
        Guid? courseId)
    {
        // Copy caller metadata, then overwrite reserved identity/product fields.
        // Client-supplied values must never decide who receives purchase attribution.
        var metadata = suppliedMetadata?.DeepClone() as JsonObject ?? new JsonObject();
        metadata["learner_user_id"] = learnerUserId.ToString();
        metadata["creator_profile_id"] = creatorProfileId.ToString();
        metadata["product_type"] = productType.Trim();
        metadata["course_id"] = courseId?.ToString();
        metadata["country_code"] = string.IsNullOrWhiteSpace(countryCode)
            ? null
            : countryCode.Trim().ToUpperInvariant();
        return metadata;
    }

    public static string? NormalizeIdempotencyKey(string? value)
    {
        var key = value?.Trim();
        return string.IsNullOrEmpty(key) || key.Length > 128 ? null : key;
    }

    private static Guid? ActorId(ClaimsPrincipal principal)
    {
        var value = principal.FindFirstValue(ClaimTypes.NameIdentifier);
        return Guid.TryParse(value, out var id) ? id : null;
    }

    private static bool IsSuperAdmin(ClaimsPrincipal principal)
        => principal.IsInRole("super_admin");
}

public sealed record CreatePlanRequest(
    string? PlanKey,
    JsonObject? DisplayName,
    string? BillingInterval);

public sealed record SetPriceRequest(
    string? CountryCode,
    string? CurrencyCode,
    long AmountMinor,
    string? Provider,
    string? ProviderProductId,
    string? Reason);

public sealed record UpsertCommissionRuleRequest(
    Guid? CreatorProfileId,
    string? CountryCode,
    string? ProductType,
    int CommissionBasisPoints);

public sealed record UpsertProviderConfigRequest(
    string? ProviderKey,
    string? CountryCode,
    string? CurrencyCode,
    string? Environment,
    string? Status,
    string? CredentialsSecretReference,
    JsonObject? Capabilities);

public sealed record CreatePayoutRequest(
    string? CurrencyCode,
    long AmountMinor,
    string? PayoutProvider,
    string? DestinationReference);

public sealed record ReviewPayoutRequest(
    string? Status,
    string? ProviderPayoutReference);

public sealed record PlatformSubscriptionCheckoutRequest(
    Guid PlanId,
    string? IdempotencyKey,
    string? CurrencyCode,
    string? CountryCode,
    string? SuccessUrl,
    string? CancelUrl);

public sealed record CheckoutRequest(
    Guid? CreatorProfileId,
    Guid? CourseId,
    string? IdempotencyKey,
    string? CurrencyCode,
    long AmountMinor,
    string? ProductType,
    string? CountryCode,
    string? Description,
    string? SuccessUrl,
    string? CancelUrl,
    JsonObject? Metadata);

public sealed record RefundRequest(long AmountMinor, string? Reason);
