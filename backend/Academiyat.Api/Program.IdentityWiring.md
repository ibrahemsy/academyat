# Program.cs identity wiring — merge checklist

## Status on `feature/phase1-backend-identity`

This branch **intentionally carries a reduced `Program.cs`** that registers identity services and maps educator/creator endpoints. It does **not** contain the full media/learning/admin endpoint maps.

Those maps remain the responsibility of `feature/platform-multitenant-foundation`.

## Required lines (must exist after merge)

In DI registration (with the other `AddSingleton` calls):

```csharp
builder.Services.AddSingleton<EducatorStore>();
builder.Services.AddSingleton<CreatorWorkspaceStore>();
```

After `app.MapHealthChecks("/health/live");` and **before** existing `MapPost`/`MapGet` routes:

```csharp
app.MapEducatorCreatorEndpoints();
```

## Merge procedure (do not squash-overwrite Program.cs blindly)

1. Prefer **base branch** (`feature/platform-multitenant-foundation`) version of `Program.cs` as the authority for all existing routes.
2. Apply only the two DI registrations and the single `MapEducatorCreatorEndpoints()` call from this head.
3. Keep all files from this branch:
   - `EducatorStore.cs`
   - `CreatorWorkspaceStore.cs`
   - `EducatorCreatorEndpoints.cs`
   - `Migrations/*`
   - `SqlMigrationRunner.cs`
   - tests under `Academiyat.Api.Tests`

## Verification after merge

```text
rg "AddSingleton<EducatorStore>" backend/Academiyat.Api/Program.cs
rg "MapEducatorCreatorEndpoints" backend/Academiyat.Api/Program.cs
rg "MapPost.*media" backend/Academiyat.Api/Program.cs   # must still exist
```

## API surface (JWT unless noted)

| Method | Path |
|--------|------|
| POST | /api/v1/educator/profile |
| GET | /api/v1/educator/profile |
| POST | /api/v1/educator/profile/submit |
| GET | /api/v1/educator/categories (public) |
| POST/GET | /api/v1/educator/credentials |
| POST/GET | /api/v1/educator/affiliations |
| POST/GET | /api/v1/creator/workspace |
| GET | /api/v1/creator/{slug} (public, active only) |
| POST/GET | /api/v1/creator/channels |
