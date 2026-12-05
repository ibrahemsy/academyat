# Program.cs identity wiring (phase 1)

## Required DI registrations (already intended)

```csharp
builder.Services.AddSingleton<EducatorStore>();
builder.Services.AddSingleton<CreatorWorkspaceStore>();
```

## Required endpoint map (after health checks)

```csharp
app.MapEducatorCreatorEndpoints();
```

## API surface added by this phase

| Method | Path | Auth | Purpose |
|--------|------|------|--------|
| POST | /api/v1/educator/profile | JWT | Upsert educator profile |
| GET | /api/v1/educator/profile | JWT | Get own profile |
| POST | /api/v1/educator/profile/submit | JWT | Submit for review |
| GET | /api/v1/educator/categories | Public | List active categories |
| POST | /api/v1/educator/credentials | JWT | Add credential |
| GET | /api/v1/educator/credentials | JWT | List own credentials |
| POST | /api/v1/educator/affiliations | JWT | Request institution affiliation |
| GET | /api/v1/educator/affiliations | JWT | List own affiliations |
| POST | /api/v1/creator/workspace | JWT | Create creator workspace |
| GET | /api/v1/creator/workspace | JWT | Get own workspace |
| GET | /api/v1/creator/{slug} | Public | Public workspace by slug |
| POST | /api/v1/creator/channels/youtube | JWT | Link YouTube channel |
| GET | /api/v1/creator/channels | JWT | List own channels |

## Merge note

`feature/phase1-backend-identity` contains EducatorStore, CreatorWorkspaceStore, EducatorCreatorEndpoints, and tests.
When merging into `feature/platform-multitenant-foundation`, apply the two wiring lines above to the full Program.cs on the integration branch so existing media/learning/admin endpoints are preserved.
