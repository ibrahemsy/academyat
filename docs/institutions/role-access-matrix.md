# Institution role access matrix

This matrix documents the current institution workspace behavior in the Flutter client and the authoritative API checks. UI visibility is a convenience only; the API remains the security boundary.

| Capability | Owner | Admin | Academic manager | Finance | Viewer |
|---|---:|---:|---:|---:|---:|
| Open active institution workspace | Yes | Yes | Yes | Yes | Yes |
| View institution overview and academic reports | Yes | Yes | Yes | Yes | Yes |
| Read member directory | Yes | Yes | Yes | Yes | Yes |
| Read linked academy directory | Yes | Yes | Yes | Yes | Yes |
| Update institution profile | Yes | Yes | No | No | No |
| Invite, resend, or revoke members | Yes | Yes | No | No | No |
| Transfer institution ownership | Yes | No | No | No | No |
| Link or unlink academies | Yes | Yes | Yes | No | No |
| Open institution finance ledger | Yes | Yes | No | Yes | No |

## Platform administration

- Creating institutions, listing all institutions, changing institution status, listing ownership-recovery candidates, and recovering ownership require the SuperAdmin authorization policy.
- Ownership transfer within an institution is restricted to the current active owner and an eligible active institution-admin recipient.
- Ownership recovery is a separate super-admin workflow and requires a recorded reason; it is not an ordinary member action.

## Enforcement notes

- InstitutionDetailPage uses role-based visibility for actions. Tests cover all five institution roles, including owner-only ownership transfer and finance-ledger access for the finance role.
- API/store authorization independently checks active institution membership, institution status, actor account activity, and permitted role for each mutation/report family.
- JWT validation re-reads the user's current global role and active state on each authenticated request. A disabled account or changed global role invalidates the request even if the access token has not expired.
- The Flutter role filter must never be treated as authorization. Keep server-side checks and regression tests when adding or changing capabilities.

## Verification status

The role matrix and source guards were reviewed and regression tests are present. The Flutter tests, .NET build, and PostgreSQL integration tests have NOT been executed in this environment because GitHub Actions runner startup remains blocked by the account-level spending restriction. Do not interpret this document as a successful build or test report.
