# Database design, first release

Status: **approved** on 27 November 2026 and built in the first migration. Roles and permissions
were added by the `rbac_tables` migration (see below).

Decided on 27 November 2026: built from scratch with no old data to migrate; no mobile app for
now; no customer or task management in the first release.

## Conventions

- PostgreSQL 17, Prisma 7.10.1, Prisma Migrations.
- UUID primary keys. `created_at` and `updated_at` as `timestamptz`, stored in UTC.
- Tables owned by a client carry `tenant_id`.
- Records are deactivated or hidden, never removed. Leads are hidden by setting `deleted_at`.

## Tables

| Table | Main columns | Keys and rules |
|---|---|---|
| `tenants` | name, time_zone (default `Asia/Kolkata`), is_active | |
| `branches` | tenant_id, name, is_active | Unique (tenant_id, name); unique (tenant_id, id) |
| `users` | tenant_id, branch_id, name, email, password_hash, role, is_active, must_change_password, credentials_version | Unique email, stored in lower case; unique (tenant_id, id) |
| `refresh_tokens` | user_id, token_hash, family_id, expires_at, revoked_at, credentials_version | Unique token_hash; index user_id, family_id |
| `leads` | tenant_id, branch_id, assignee_id, name, phone, email, source, external_id, status, deleted_at, deleted_by_id | Unique (tenant_id, source, external_id); `deleted_at` and `deleted_by_id` set together (`leads_deleted_together`) |
| `lead_activities` | tenant_id, lead_id, actor_id, type, note, data, created_at | Append-only; index (lead_id, created_at) |
| `follow_ups` | tenant_id, lead_id, assignee_id, due_at, completed_at, outcome | One open follow-up per lead |
| `audit_logs` | tenant_id, actor_id, action, entity, entity_id, data, ip, created_at | Append-only; index (tenant_id, created_at) |

## Roles and permissions

Added by migration `rbac_tables`. Design: `docs/superpowers/specs/2026-11-27-rbac-phase-1-2-design.md`.

| Table | Columns | Keys and rules |
|---|---|---|
| `roles` | key (text PK), name, scope (`GLOBAL`, `TENANT`, `BRANCH`, `OWN`) | Four rows, seeded |
| `permissions` | key (text PK, e.g. `lead.assign`), description | Sixteen rows, seeded |
| `role_permissions` | role_key, permission_key | PK on both; seeded from `src/auth/permissions.ts` |
| `user_roles` | user_id (PK), role_key, tenant_id | Empty tenant_id only for a super admin; FK (tenant_id, user_id) to users |
| `user_branches` | user_id, branch_id, tenant_id | PK (user_id, branch_id); FKs keep user and branch in the same client |

**Transition.** `users.role` and `users.branch_id` remain. The trigger `A_users_sync_access` (named to fire before the foreign-key cascades) copies
every change to them into `user_roles` and `user_branches` in the same transaction. A later
**contract migration** will drop those two columns, the `Role` enum and the trigger, once no code
reads them. The trigger must go before any user is given more than one branch, because it keeps
only the branch in `users.branch_id`.

Enumerations:

- `role`: `SUPER_ADMIN`, `CLIENT_ADMIN`, `MANAGER`, `TELECALLER`
- `status`: `NEW`, `ASSIGNED`, `FOLLOW_UP`, `SOLD`, `LOST`
- `source`: `MANUAL`, `META`

## Integrity rules

- A super admin has no tenant. Every other user has one. Managers and telecallers also have a
  branch.
- Composite foreign keys, such as `leads (tenant_id, branch_id)` to `branches (tenant_id, id)`,
  stop a row pointing into another client's data. `lead_activities` and `follow_ups` reference
  leads the same way, so `leads` is also unique on (tenant_id, id).
- A lead with no branch is "needs routing" and cannot have an assignee.
- `external_id` is empty for manual leads, so they are not limited by its unique rule.
- Phone numbers are stored in international format. A repeated phone number within a client is
  flagged, not rejected.

Prisma's schema cannot express the check constraints or the two partial indexes on
`follow_ups`. These go as SQL in the migration file.

## Indexes on leads

- (tenant_id, created_at): inbox
- (tenant_id, branch_id, status): branch views and dashboard counts
- (tenant_id, assignee_id, status): a telecaller's queue
- (tenant_id, phone): duplicate check

`follow_ups` has an index on (tenant_id, assignee_id, due_at) for open rows, for Today and Missed.

## Transactions

- Assigning a lead: lead update and activity entry together.
- Recording a call outcome: follow-up, status and activity together.
- Rotating a refresh token: revoke the old one and issue the new one together.

## Impact

- **Data:** none at risk. The database is empty.
- **API:** adds Prisma, which replaces the earlier `pg` pool. The health check endpoints are unchanged.
- **Console:** no change until screens are connected to the API.

## Security

- Passwords will be hashed with Argon2id (with the login module). Only hashes of refresh tokens are stored.
- Reusing a revoked refresh token revokes its whole family.
- The API takes the tenant from the signed-in user, never from the request. Composite keys do
  not stop one client reading another's rows, so this needs its own tests.
- Row-level security is not included at first. It can be added as a second layer.

## Left for later

Sale amounts and details, Meta and Pabbly event log, notifications, device tokens, customers,
tasks, settings. Each arrives with its own migration.
