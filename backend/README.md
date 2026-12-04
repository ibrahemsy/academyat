# Backend

The API foundation is ASP.NET Core / C# on .NET 10. No Supabase SDK, Supabase URL, service-role key or client-side database connection is used.

## Current status
- Minimal API project and liveness/readiness endpoints.
- Public course-catalog index endpoint only.
- No production database, authentication, tenant gateway, upload service, Meet integration or admin CRUD has been implemented yet.

## Planned service projects
- Academiyat.Identity
- Academiyat.Tenants
- Academiyat.Curriculum
- Academiyat.Learning
- Academiyat.Assessments
- Academiyat.Media
- Academiyat.Integrations.Google
- Academiyat.Workers

## Run locally
```sh
dotnet run --project backend/Academiyat.Api
```

Configure secrets through environment variables or a secret manager. Never commit passwords, signing keys, database connection strings or Google OAuth secrets.
