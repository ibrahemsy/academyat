# Phase 1 — Baseline audit (Academiyat)

**Date:** 2026-12-13  
**Active branch:** `feature/course-checkout-payment-foundation`  
**Tip (at write time):** see latest commit on branch  
**Does not modify `main`.**

This document implements **Phase 1** of the executive roadmap: establish what exists, what is partial, and what blocks a final release. It is not a claim that acceptance criteria are met.

---

## 1. Repository topology

| Area | Observation |
|------|-------------|
| Many parallel feature/fix branches | platform multitenant, checkout, identity, educators, marketplace, CI fixes |
| Open PRs | #272 checkout foundation (primary for payments), #273 deny unsettled enrollment, #274 pricing contract, #275 enrollment pagination, #276 course review queue |
| Common PR base | `feature/platform-multitenant-foundation` (not `main`) |
| CI workflow | `.github/workflows/academiyat-ci.yml` |
| Documented CI failure mode | Jobs fail before steps (`steps=null`); no successful .NET 10 / Flutter build claimed |
| Required for release builds | Repository Actions variable `ACADEMIYAT_API_URL` = real HTTPS API origin |

**Decision (aligned with executive report):** Do not merge to `main` until acceptance checklist, green CI, and end-to-end paths pass.

---

## 2. Flutter client coverage (v2 structure)

Entry: `frontend/academiyat_app/lib/main_v2.dart`  
Legacy monolith retained: `lib/main.dart` (comparison only).

| Role / area | Screens / services | API binding | Status |
|-------------|-------------------|-------------|--------|
| Auth | login, register, profile, change password | `/auth/login`, `/register`, `/me`, `/change-password`, `/refresh` | Client ready; server refresh must exist |
| Catalogue | home, filters, course detail | `/catalog/courses` + offline cache | Working if API up |
| Learning | levels, lessons, video, PDF open, assessment, progress, certificates | learning/* | Partial; media depends on stream URLs |
| Checkout | free enroll vs manual pay, order status | `/learning/checkout/manual`, `/orders/{id}` | Bound on payment branch |
| Student | dashboard, orders | enrollments, orders | Bound |
| Instructor | workspace, visual editor, JSON editor, progress, create level | instructor/admin level routes | Partial if endpoints missing |
| Institution / academy admin | memberships, payment review | memberships, admin orders | Bound where API exists |
| Creator | workspace, earnings UI | creator/* | UI ready; 404-tolerant if API absent |
| Super-admin style | create academy/course (free/paid), reports | admin/academies | Partial |
| Live sessions | list + open Meet link | live-sessions routes | Join only; **no Meet create** |
| Offline | catalogue snapshot only | local secure storage | **Not full offline** |

---

## 3. Backend / data (from PR #272 and migrations)

| Capability | Status |
|------------|--------|
| Manual checkout (`in_person`, `sham_cash`) + idempotency | Implemented on payment branch (tests not executed in agent env) |
| Academy-admin manual review → enrollment | Implemented |
| Explicit free vs paid pricing policy | Implemented / enforced in related PRs |
| Electronic gateways + webhooks | **Not implemented** |
| Wallet ledger + refunds | **Not implemented** |
| Commission / payout settlement APIs | Schema foundation exists; **live APIs incomplete** |
| Google Calendar Meet creation | **Not implemented** |
| Full media DRM / HLS pipeline | Partial / policy-dependent |

---

## 4. Gap classification (executive priorities)

| ID | Gap | Class | Blocks final? |
|----|-----|-------|---------------|
| G1 | CI green on recent commit | Critical | Yes |
| G2 | Executable integration tests on PostgreSQL | Critical | Yes |
| G3 | Merge strategy: land checkout + deny-unsettled + pricing onto integration branch | Critical | Yes |
| G4 | Electronic payment + webhooks | High (commercial) | For commercial final |
| G5 | Wallet + commissions APIs | High | For creator marketplace final |
| G6 | Meet **creation** OAuth/Calendar | Medium | For live-class final |
| G7 | In-app PDF renderer | Medium | UX |
| G8 | Full offline sync | Medium | Mobile reliability |
| G9 | Visual block designer (drag-drop) | Medium | Authoring UX |
| G10 | Production secrets + HTTPS URL | Critical for packages | Yes |
| G11 | Signed Android/iOS/Windows/Web artifacts | Critical for delivery | Yes |
| G12 | Ops docs + backup restore drill | Critical | Yes |

---

## 5. Final acceptance checklist (0/18)

From executive report — tracking only; **none marked done without evidence**:

1. [ ] Auth register/login/recovery work end-to-end  
2. [ ] Academies, institutions, memberships, permissions complete  
3. [ ] Courses/levels/lessons end-to-end DB  
4. [ ] Visual editor + JSON consistent  
5. [ ] Student multi-course learning + progress  
6. [ ] Instructor content + students + assessments  
7. [ ] Institution members, courses, prices, payments  
8. [ ] Creator publish + earnings  
9. [ ] Platform admin users, academies, reports  
10. [ ] Manual + electronic payment + settlements proven  
11. [ ] Video, PDF, meetings under permissions  
12. [ ] Offline sync safe  
13. [ ] Curriculum structured and importable  
14. [ ] Security + integration + performance tests pass  
15. [ ] CI green on release commit  
16. [ ] Windows, Android, iOS, Web packages built  
17. [ ] Backup/restore tested  
18. [ ] Runbooks delivered  

---

## 6. Immediate next execution order (post Phase 1)

1. **CI:** Obtain workflow run logs for latest tip; fix first real error per job.  
2. **Integration branch:** Rebase/merge #272–#276 onto `feature/platform-multitenant-foundation` with conflict resolution.  
3. **API contract sheet:** Enumerate every Flutter call vs `Program.cs` map.  
4. **Close instructor content path:** create course → level → visual edit → publish → student sees.  
5. **Manual payment E2E** on Staging PostgreSQL.  
6. Only then expand electronic payments / Meet create / offline deep sync.

---

## 7. Explicit non-claims

- No successful CI run is claimed by this document.  
- No production HTTPS URL or secrets are embedded.  
- Flutter v2 is a **structured client parallel** to the monolith, not proof of product completion.  
- Final release requires packages + tests + ops evidence, not GitHub file count.
