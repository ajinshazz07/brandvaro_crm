# AutoLead Pro: project audit (27 November 2026)

Audited `feature/admin-ui` at `9d26833`, including the uncommitted changes in the working copy.
No application code was changed.

## Summary

The repository is a clean, small foundation, not yet a CRM. It has a NestJS API with health
checks, a Next.js console showing sample data, and an empty Expo app. There is no schema, no
authentication and no business logic. Nothing here should hold real customer data or be exposed
to the internet.

## 1. Checks run

| Check | Result |
|---|---|
| API typecheck, lint | Pass |
| API tests | Pass: 3 unit, 4 end-to-end (database stubbed) |
| Console lint, production build | Pass |
| Mobile typecheck | Pass |
| Console routes | All return 200 |
| `npm audit` | API 0, console 0, mobile 3 moderate |
| Secrets in Git history | Pattern search found only the local-only database password; no real `.env` file was committed |

The mobile findings come from `minimatch` through `expo`. The offered `--force` fix downgrades
Expo to 52 and should not be run.

Not checked: GitHub settings, branch protection and pull requests (`gh` is not installed), and
the mobile app on a device.

## 2. Technologies

| Area | In the repository | Required by the instructions | Gap |
|---|---|---|---|
| Console | Next.js 16.4.6, React 19.3, TypeScript 5.9, Tailwind 4.3 | Next.js, TS, Tailwind, shadcn/ui | shadcn/ui |
| API | NestJS 12, TypeScript 6.0, `pg` | NestJS, REST | None for the base |
| Database | PostgreSQL 17 (Docker) | PostgreSQL, Prisma, migrations | Prisma |
| Auth | None | JWT, refresh tokens, RBAC | All |
| Mobile | Expo 58, React Native 0.88 | Not listed | Needs a decision |
| Infrastructure | Docker Compose for the database only | Docker, CI/CD, production setup | Most |
| Tests | Vitest (API) | Unit and integration | None for console or mobile; no real-database tests |

**Prisma version:** on 27 November 2026 the npm `latest` tag of `prisma` is `8.0.0-rc.36`, a
release candidate, while `@prisma/client` `latest` is `7.10.1`. Pin both to `7.10.1`. A plain
`npm install prisma` would give mismatched versions. Compatibility with NestJS 12 is untested.

## 3. Feature status

| Module | Status |
|---|---|
| 1. Authentication and authorization | Login form only; shows "Sign-in is not built yet" |
| 2. Admin dashboard | Screen with sample data |
| 3. User management | Read-only staff list, sample data |
| 4. Lead management | List and detail screens, sample data; no add or edit |
| 5. Customer management | Missing |
| 6. Lead assignment | Missing (assignee is displayed only) |
| 7. Pipeline and status | Status badges only; no transition rules |
| 8. Follow-up scheduling | Today and Missed lists, sample data; no scheduling |
| 9. Task management | Missing |
| 10. Notifications | Missing |
| 11. Reports and analytics | Missing beyond dashboard counts and staff totals |
| 12. Activity logs | Sample timeline only |
| 13. Settings and configuration | Missing; integrations page is a static list |

Complete and working: environment validation, connection pool, `/api/health`,
`/api/health/ready`, local setup scripts.

## 4. Database design

There is none: no tables, no migrations, no Prisma schema. The local `crm` database is empty.

The project overview says this rebuilds an existing application with live data, and that its
business rules are the specification. That application and its schema have not been reviewed.
Designing final tables without it risks losing data or rules at migration.

A provisional shape, for discussion only (not a migration):

- `tenants` (clients), `branches`
- `users`, `memberships` (user, tenant, branch, role), `refresh_tokens`
- `leads` (tenant, branch nullable, assignee nullable, status, source, external ID)
- `lead_activities`, `call_outcomes`, `follow_ups`, `sales`, `customers`
- `notifications`, `device_tokens`, `audit_logs`, `integration_events`

Decisions it must settle:

- Every tenant-owned row carries `tenant_id`, with composite foreign keys so a lead cannot
  point to another tenant's branch or user.
- Whether PostgreSQL row-level security backs up the application checks.
- Duplicate-lead rule, and a unique key on the external lead ID so repeated webhooks are safe.
- Time zone for "due today". The sample code uses a fixed date and date-only strings.
- Mapping and ID preservation for data from the old application.

## 5. Security and architecture findings

### Must fix before real data or any deployment

| # | Finding | Where |
|---|---|---|
| S1 | No authentication or authorization. Every console page is open | `apps/admin/src/app/(console)/` |
| S2 | "Preview the console without signing in" link | `apps/admin/src/app/login/page.tsx` |
| S3 | No tenant isolation, although the screen says each client sees only its own data | `apps/admin/src/app/(console)/clients/page.tsx` |
| S4 | No global input validation | `apps/api/src/setup.ts` |
| S5 | No rate limiting | API |
| S6 | No security headers; console sends `X-Powered-By: Next.js` | `apps/admin/next.config.ts` |
| S7 | No audit log, request log or error tracking | API |

### Should fix early

| # | Finding | Detail |
|---|---|---|
| A1 | No CI | No `.github` directory; `npm run check` is manual and skips mobile |
| A2 | Ports 3000 and 4000 listen on all network interfaces | Reachable from the local network during development. The database is bound to `127.0.0.1` |
| A3 | `NODE_ENV` defaults to `development` | A misconfigured server should fail instead (`apps/api/src/config/env.ts`) |
| A4 | Database pool has no statement timeout, explicit TLS setting or transaction helper | `apps/api/src/database/database.service.ts` |
| A5 | No shared API contract between API, console and mobile | Console types are marked provisional |
| A6 | Dashboard counts load every lead once per tile | Fine for samples; needs aggregate queries |
| A7 | No error boundary in the console | Loading and empty states exist in places |
| A8 | An unknown lead ID returns HTTP 200 | Likely because the response streams before `notFound()` runs |
| A9 | Version drift | Console uses `@types/node` 20 and TypeScript 5; the API uses 24 and 6; Node is 24 |
| A10 | Outdated or conflicting docs | Console README is the starter template; mobile `AGENTS.md` requires Expo Router, which is not installed |

CORS is not configured. No cross-origin header is sent, so browsers block cross-origin reads.
Keep it that way until there is an explicit list of allowed origins.

## 6. Git status

- Current branch `feature/admin-ui`, level with `origin/feature/admin-ui`.
- It is ahead of `main`, which holds the API foundation.
- A local branch named `93af31d7-561b-4eed-8b57-8d64b23079b4` points at the first commit. It
  looks like a leftover; it has not been deleted.
- Uncommitted: the database port moves from 5432 to 5433 (compose, env example, doctor, docs),
  the API stops sending `X-Powered-By` (with a test), and `.nvmrc` is untracked. These pass the
  checks and should be committed, otherwise a fresh clone behaves differently from this machine.
- The remote is under a personal account. The overview calls for a company organisation.

## 7. Roadmap

Each phase ends with tests passing, docs updated and a pull request.

| Phase | Work | Done when |
|---|---|---|
| 0. Housekeeping | Commit pending changes, merge the console branch, add CI and branch protection | Every pull request is checked automatically |
| 1. Discovery | Review the old app and schema; confirm roles, status and routing rules | Written schema and permission matrix are approved |
| 2. Data foundation | Prisma, first migration, seed data, transaction pattern, real-database tests | Migrations apply to an empty database in CI |
| 3. API hardening | Validation, error format, logging, headers, rate limits, API docs | Security baseline S4 to S6 is tested |
| 4. Auth and tenancy | Password hashing, access and rotating refresh tokens, RBAC, tenant scoping, audit log, console login | Each role sees only its own data, proven by tests |
| 5. Users and organisation | Clients, branches, users | Admin can onboard a client |
| 6. Leads | Create, list, detail, assignment, pipeline, activity log | A telecaller picks and works a lead |
| 7. Follow-up and sales | Call outcomes, scheduling, tasks, customers | Call to follow-up to sale works |
| 8. Intake | Meta and Pabbly, signature checks, duplicates, routing queue | A test lead reaches the right branch |
| 9. Reporting and notifications | Metrics, exports, push and scheduled jobs | Dashboard figures match lists and database |
| 10. Release | Dockerfiles, staging, HTTPS, backups with a tested restore, monitoring, data migration rehearsal | Pilot approved |

The mobile app, if in scope, is built alongside phases 4 to 7.

The overview's target is 8 weeks plus 2 of contingency. The instructions add customer
management, task management and settings, which the overview's module list does not name. Treat
the target as at risk until the old app has been reviewed.

## 8. Decisions needed

1. Can you give access to the old application's code or a schema-only dump?
2. Is the mobile app still in scope?
3. Which roles exist, and what may each see and change?
4. Are customer and task management needed for the first release?
5. Where will it be hosted?

## Recommended next step

Do phase 0, and start phase 1 in parallel. Phase 3 does not depend on the old schema and can
follow while discovery is in progress.
