# Database design, first release (proposal)

Status: **awaiting approval**. No migration or code has been written.

Decided on 27 November 2026: built from scratch with no old data to migrate; no mobile app for
now; no customer or task management in the first release. The role list is still a proposal.

## Conventions

- PostgreSQL 17, Prisma 7.10.1, Prisma Migrations.
- UUID primary keys. `created_at` and `updated_at` as `timestamptz`, stored in UTC.
- Tables owned by a client carry `tenant_id`.
- Records are deactivated, not deleted.

## Tables

| Table | Main columns | Keys and rules |
|---|---|---|
| `tenants` | name, time_zone (default `Asia/Kolkata`), is_active | |
| `branches` | tenant_id, name, is_active | Unique (tenant_id, name); unique (tenant_id, id) |
| `users` | tenant_id, branch_id, name, email, password_hash, role, is_active | Unique lower(email); unique (tenant_id, id) |
| `refresh_tokens` | user_id, token_hash, family_id, expires_at, revoked_at | Unique token_hash; index user_id, family_id |
| `leads` | tenant_id, branch_id, assignee_id, name, phone, email, source, external_id, status | Unique (tenant_id, source, external_id) |
| `lead_activities` | tenant_id, lead_id, actor_id, type, note, data, created_at | Append-only; index (lead_id, created_at) |
| `follow_ups` | tenant_id, lead_id, assignee_id, due_at, completed_at, outcome | One open follow-up per lead |
| `audit_logs` | tenant_id, actor_id, action, entity, entity_id, data, ip, created_at | Append-only; index (tenant_id, created_at) |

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

Prisma's schema cannot express the check constraints, the lower(email) index or the
"one open follow-up" partial index. These go as SQL in the migration file.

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
- **API:** adds Prisma, which replaces the current `pg` pool and the database health check.
- **Console:** no change until screens are connected to the API.

## Security

- Passwords are hashed with Argon2id. Only hashes of refresh tokens are stored.
- Reusing a revoked refresh token revokes its whole family.
- The API takes the tenant from the signed-in user, never from the request. Composite keys do
  not stop one client reading another's rows, so this needs its own tests.
- Row-level security is not included at first. It can be added as a second layer.

## Left for later

Sale amounts and details, Meta and Pabbly event log, notifications, device tokens, customers,
tasks, settings. Each arrives with its own migration.
