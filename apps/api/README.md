# Backend API

NestJS 12 + TypeScript, REST, PostgreSQL.

## Run locally

```bash
docker compose up -d        # from the repository root: starts PostgreSQL
cd apps/api
cp .env.example .env
npm install
npm run start:dev           # http://localhost:4000/api/health
```

| Endpoint | Meaning |
|---|---|
| `GET /api/health` | The process is running |
| `GET /api/health/ready` | The database is reachable (503 if not) |

## Checks

```bash
npm run typecheck && npm run lint && npm test && npm run test:e2e && npm run test:db && npm run build
```

## Layout

| Path | Purpose |
|---|---|
| `src/config` | Environment variables, validated at startup |
| `src/database` | Prisma client |
| `prisma` | Schema and migrations |
| `src/health` | Health checks |

## Sign-in and roles

| Endpoint | Does |
|---|---|
| `POST /api/auth/login` | `{ email, password }`; sets the cookies |
| `POST /api/auth/refresh` | Swaps the refresh token for a new pair |
| `POST /api/auth/logout` | Ends the sign-in |
| `POST /api/auth/change-password` | `{ currentPassword, newPassword }`; ends other sessions. Also replaces a temporary password |
| `PATCH /api/users/:id/credentials` | `user.credentials` (super admin): `{ yourPassword, email?, temporaryPassword? }` |
| `GET /api/auth/me` | The signed-in user, with `permissions` (sorted) and `branchIds` |
| `GET /api/roles` | Super admin only: every role and permission as the database holds them (read only) |

- Every route requires sign-in unless marked `@Public()`, and every signed-in route declares the
  permission it needs with `@RequirePermission('lead.assign')` (403 "Your role does not allow this"
  otherwise). `test/authorization.db-spec.ts` fails if a route declares neither; only `GET /auth/me`
  is exempt.
- Wherever a request names a branch, the service calls `assertBranchAccess` (`src/auth/branch-access.ts`):
  the branch must be active, in the user's client, and one of their branches for managers and
  telecallers. Every refusal is 400 "Branch not found, or not one you can use".
- `IdentifyGuard` builds the signed-in context (`AuthContext` in `src/auth/decorators.ts`) on every
  request: user, role, client, branches and permissions, from `user_roles`, `role_permissions` and
  `user_branches`. Nothing in it comes from the request. A user with no role assignment is treated
  as signed out.
- Roles and permissions are defined once in `src/auth/permissions.ts`. The database holds the same
  matrix, seeded by migration, and `test/rbac.db-spec.ts` fails if they differ. To change the
  matrix, change both in a new migration.
- Lead visibility uses all of a user's branches. User and branch lists still use the first branch;
  that moves to the client isolation phase.
- Cookies are HTTP-only, SameSite=Lax, and Secure on staging and production.
- Access tokens last 15 minutes. A sign-in lasts 7 days; refresh tokens are single use.
- Deactivating a user or client takes effect on their next request.
- Role checks do not separate clients. Every query on client data must filter by the signed-in
  user's `tenantId` (and branch or assignee where the role requires it), with a test.

Create the first super admin (asks for a password of 12 or more characters):

```bash
npm run create-admin -- you@example.com "Your Name"
```

In production the console and API must be subdomains of one domain, with `COOKIE_DOMAIN` set to it.
Passwords can only be replaced, never read. A temporary password allows nothing but choosing a new one.
Any change of email or password raises the user's `credentials_version`. Access and refresh tokens
carry it and are refused once it moves on, even if they were being issued at that moment.
Five wrong guesses of your own password within 15 minutes (on change-password or the credentials
route) are audited and end all your sessions.

Not built: email reset links, MFA. A lost super admin password needs a developer.

## Clients, branches and users

| Endpoint | Who | Does |
|---|---|---|
| `GET /api/tenants` | Super admin (all), client admin (own) | List clients |
| `POST /api/tenants`, `PATCH /api/tenants/:id` | Super admin | Add, rename, deactivate a client |
| `GET /api/branches` | Super admin, client admin, manager (own branch) | List branches |
| `POST /api/branches`, `PATCH /api/branches/:id` | Super admin, client admin | Add, rename, deactivate |
| `GET /api/users` | Super admin, client admin, manager (own branch) | List users |
| `POST /api/users`, `PATCH /api/users/:id` | Super admin, client admin | Add, change role or branch, deactivate |

- Client scoping lives in `src/organisation/scope.ts`. Another client's record answers 404.
- A super admin must send `tenantId` when creating; for anyone else it is their own client.
- Super admins are created only with `npm run create-admin`, never through the API.
- Nobody can change their own role or deactivate themselves.
- A branch with active users cannot be deactivated. Deactivating a user ends their sessions.
- Every change is written to `audit_logs` in the same transaction, without passwords.
- Lists are not paginated yet.

## Leads

| Endpoint | Who | Does |
|---|---|---|
| `GET /api/leads?view=&q=&page=` | Everyone, scoped | Lists 50 per page; views: all, needs-routing, new, due-today, missed, sold |
| `GET /api/leads/summary` | Everyone, scoped | Dashboard counts, using the same filters as the lists |
| `GET /api/leads/:id` | Everyone, scoped | Lead with its timeline |
| `POST /api/leads` | Everyone | Telecallers add for themselves; managers to their branch |
| `PATCH /api/leads/:id` | Assignee, managers, admins | Edit name, phone, email |
| `POST /api/leads/:id/assign` | Managers (own branch), admins | Set branch and assignee; both empty sends it back for routing |
| `POST /api/leads/:id/claim` | Telecallers | Take an unassigned lead in their branch; first one wins |
| `POST /api/leads/:id/outcome` | Assignee, managers, admins | NOTE, FOLLOW_UP (with dueAt), SOLD, LOST (with reason) |
| `POST /api/leads/:id/reopen` | Managers, admins | Reopen a sold or lost lead |
| `DELETE /api/leads/:id` | `lead.delete` (super admin, client admin) | Hide the lead (204); restorable |

- Telecallers see their own leads and unassigned leads in their branch. Managers see their branch.
- Phone numbers are stored as +91...; a 10-digit number is taken as Indian. A repeated number is
  flagged on the timeline, not refused.
- "Due today" and "missed" use each client's own time zone.
- Changes are refused with 409 if someone else changed the lead since it was read.
- The timeline (`lead_activities`) is the record of lead changes; they are not copied to `audit_logs`,
  except deleting and restoring, which are in both.
- Deleting hides a lead from everyone: it sets `deleted_at` and `deleted_by_id`, and `leadScope` (plus
  the few queries that bypass it) skips such rows. Nothing is removed.
- Restoring is on request, from this folder:

  ```bash
  npm run deleted-leads                 # newest first; add -- --client <part of name> to filter
  npm run restore-lead -- <lead id>     # brings it back with its open follow-up
  ```

## Request handling

- Bodies and queries are checked against DTO classes (`class-validator`). Unknown fields are rejected.
- Errors are `{ statusCode, message, requestId }`. Unexpected errors show no detail.
- Each request is logged with its ID, without query string, headers or body.
- 100 requests a minute per address; health checks are exempt. The count is per server instance.
- No other browser origin is allowed unless listed in `CORS_ORIGINS`.
- `NODE_ENV` is required.

Before deploying behind a proxy or load balancer, configure trusted proxies. Otherwise every
visitor shares the proxy's address and therefore one rate limit.

## Database

Prisma 7 with Prisma Migrations. Design: [docs/database-design.md](../../docs/database-design.md).

| Command | Does |
|---|---|
| `npm run db:migrate` | Create and apply a migration after editing the schema (local only) |
| `npm run db:deploy` | Apply committed migrations; the only command for staging and production |
| `npm run test:db` | Check the database rules against the `crm_test` database |

Check constraints and partial indexes are written by hand in the migration SQL.
Read every generated migration before committing it, so that none of them is dropped.
Never edit a migration that has been applied elsewhere.

## Not built yet

Client, user and lead endpoints, and the tenant filtering that goes with them.
