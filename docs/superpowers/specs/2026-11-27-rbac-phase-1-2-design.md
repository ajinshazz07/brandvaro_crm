# RBAC phases 1 and 2: roles, permissions and the signed-in context

Status: **awaiting approval**. Covers phase 1 (database design) and phase 2 (authentication
context) of the centralised RBAC work. Later phases (permission checks, client and branch
isolation, row-level security, console) get their own designs.

## Why

The API decides access by checking a single fixed role on each route (`@Roles(...)`) and by each
module working out the user's client itself. The goal is one central source of who someone is,
which client they act for, which branches they cover and what they may do, so access rules are
defined once and can be tested on their own. Authentication, permission checks and client
isolation stay separate concerns.

## Decisions

Agreed with the product owner on 27 November 2026:

- Four fixed roles. Permissions are stored in tables but changed only by developers, through
  migrations. Clients cannot create roles. The tables allow custom roles later.
- A manager may cover several branches.
- Existing behaviour is kept. Nothing a user can do today changes in these two phases.

My calls, open to correction:

- **Existing names stay**: `tenants` (the spec's "clients") and `TELECALLER` (the spec's
  "Employee"). Renaming tables and values brings migration risk and no behaviour change. The
  console already shows "Telecaller".
- **NestJS guards**, not Express-style `middleware/*.js` files. The pasted folder layout maps to:
  `authenticateUser` → `IdentifyGuard`, `authorizePermission` → `AccessGuard`,
  `validateTenantAccess` and `validateBranchAccess` → the scope helpers (isolation phase).
- **Text keys as primary keys** for roles (`'MANAGER'`) and permissions (`'lead.assign'`). They
  read clearly in data and logs, and let check constraints refer to a role directly.

## Goals

- Tables: `roles`, `permissions`, `role_permissions`, `user_roles`, `user_branches`, alongside the
  existing `users`, `tenants`, `branches`.
- A seeded permission matrix that reproduces today's access exactly.
- A per-request context holding user, role, client, branches and permissions, loaded from the
  database only.
- `GET /api/auth/me` returns the user's permissions and branches, for the console to use later.

## Non-goals

- Switching route checks from roles to permissions (phase 3).
- Changing which records each role sees, or using several branches in lead scoping (isolation
  phase). Until then the API still sets one branch per user.
- Row-level security and a restricted database user (own phase).
- A screen for editing roles or permissions, or per-client custom roles.
- A lead delete endpoint. `lead.delete` exists as a permission only.

## Anti-goals

- Any user gaining or losing access during these phases.
- Trusting a client, branch or user ID sent by the browser for anything other than a super
  admin's explicit client choice.
- Two sources of truth drifting apart unnoticed.

## Approaches considered

1. **Matrix in code only, no tables.** Simplest, but the request asked for tables, and adding
   custom roles later would mean a redesign. Rejected.
2. **Tables with fixed seeded roles; old columns kept during the move, removed later.** New
   tables are filled from the existing columns. For a while the API writes both, and a later
   migration drops `users.role` and `users.branch_id` once nothing reads them. Each step is
   small and reversible. **Chosen.**
3. **Fully configurable per-client roles now.** Adds editing screens, more ways to misconfigure
   access and more to test, for a need nobody has yet. Rejected for now.

Within approach 2, replacing `users.role` in one migration was also rejected: it would change
every query and constraint at once, which is the hard-to-debug big step the request warns
against.

## Phase 1: database

### New tables

| Table | Columns | Keys and rules |
|---|---|---|
| `roles` | `key` text PK, `name`, `scope` (`GLOBAL`, `TENANT`, `BRANCH`, `OWN`) | Seeded with four rows |
| `permissions` | `key` text PK, `description` | Seeded |
| `role_permissions` | `role_key`, `permission_key` | PK on both; both foreign keys |
| `user_roles` | `user_id`, `role_key`, `tenant_id` nullable, `created_at` | PK `user_id`: one role per user for now. FK `(tenant_id, user_id)` → `users (tenant_id, id)` |
| `user_branches` | `user_id`, `branch_id`, `tenant_id`, `created_at` | PK `(user_id, branch_id)`. FKs `(tenant_id, user_id)` → users and `(tenant_id, branch_id)` → branches |

`scope` describes which records a role reaches. Its use comes in the isolation phase.

### Constraints

- `user_roles`: `(role_key = 'SUPER_ADMIN') = (tenant_id IS NULL)`, the rule now on `users`.
- `user_branches` composite keys stop a user being placed in another client's branch, the way
  `leads` and `follow_ups` work today.
- "Managers and telecallers have at least one branch" spans two tables, so a check constraint
  cannot express it. The service enforces it and a test covers it.
- All foreign keys are `RESTRICT`, as elsewhere.

### Permissions and the matrix

| Permission | Super admin | Client admin | Manager | Telecaller | Used today by |
|---|---|---|---|---|---|
| `client.view` | ✓ | ✓ | | | `GET /tenants` |
| `client.manage` | ✓ | | | | `POST`, `PATCH /tenants` |
| `branch.view` | ✓ | ✓ | ✓ | | `GET /branches` |
| `branch.manage` | ✓ | ✓ | | | `POST`, `PATCH /branches` |
| `user.view` | ✓ | ✓ | ✓ | | `GET /users` |
| `user.create` | ✓ | ✓ | | | `POST /users` |
| `user.manage` | ✓ | ✓ | | | `PATCH /users` |
| `lead.view` | ✓ | ✓ | ✓ | ✓ | `GET /leads...` |
| `lead.create` | ✓ | ✓ | ✓ | ✓ | `POST /leads` |
| `lead.edit` | ✓ | ✓ | ✓ | ✓ | `PATCH /leads`, outcomes |
| `lead.assign` | ✓ | ✓ | ✓ | | `POST /leads/:id/assign` |
| `lead.claim` | | | | ✓ | `POST /leads/:id/claim` |
| `lead.reopen` | ✓ | ✓ | ✓ | | `POST /leads/:id/reopen` |
| `lead.delete` | ✓ | ✓ | | | No endpoint yet |
| `reports.view` | ✓ | ✓ | ✓ | | Dashboard now; reports later |

The spec's nine permissions are all present. The six extra ones (`*.view`, `lead.assign`,
`lead.claim`, `lead.reopen`) are needed to express today's rules without widening anyone's
access. Which records a permission reaches still depends on the role's scope: a telecaller's
`lead.edit` covers only leads assigned to them.

### One matrix, checked for drift

The matrix lives in `src/auth/permissions.ts` as a constant, and the migration seeds the same
rows. A test compares the database with the constant and fails on any difference.

### Migration `rbac_tables` (expand)

One migration, in one transaction:

1. Create the five tables, keys and constraints.
2. Insert roles, permissions and the matrix.
3. Fill `user_roles` from `users.role` and `users.tenant_id`.
4. Fill `user_branches` from `users.branch_id` where it is set.

Impact: adds tables and rows only. Existing columns, constraints and data are untouched, and the
application runs unchanged if no code is deployed with it. Undoing it means dropping the five
tables. Locally the backfill covers 7 users.

### Writing both during the move

`UsersService.create` and `update` write `users.role` and `users.branch_id` and the matching
`user_roles` and `user_branches` rows in the same transaction. A test checks that the old and new
data agree for every user after each operation.

### Later migration (contract, not in these phases)

When nothing reads `users.role` or `users.branch_id`: move the remaining checks, drop both
columns and the `Role` enum. It gets its own explanation and approval.

## Phase 2: signed-in context

### What it holds

```ts
type AuthContext = {
  userId: string;
  name: string;
  email: string;
  role: RoleKey;                 // from user_roles
  tenantId: string | null;       // null only for a super admin
  branchIds: string[];           // from user_branches
  permissions: ReadonlySet<PermissionKey>;
};
```

### How it is built

- `IdentifyGuard` stays the single entry point. After verifying the token it loads the user with
  role, permissions and branches in one query, keeping the rule that the user and their client
  must be active. Nothing comes from the request body, query or headers.
- It replaces the current `AuthUser` on the request. For phase 3's sake, `role`, `tenantId` and
  `branchId` stay available, with `branchId` as the first of `branchIds`, so existing code and
  `@Roles` keep working unchanged.
- A role, permission or branch change takes effect on the user's next request, because the
  context is loaded every time.
- A super admin's choice of client stays per request and is checked to exist, as now. Choosing a
  client once per session is out of scope.

### `GET /api/auth/me`

Adds `permissions` (sorted list) and `branchIds`. Existing fields are unchanged, so the console
keeps working.

### Prepared for later phases

The context is the one value a later phase will pass to PostgreSQL inside each transaction
(`SET LOCAL`) for row-level security. That also requires the API to connect as a database user
without superuser or `BYPASSRLS` rights. Locally it connects as `crm`, which has both.

## Tests

Phase 1, against a real database:

- The migration applies on an empty database, and on one with users of every role, with correct
  backfill.
- A user cannot be placed in another client's branch; a super admin role with a client and a
  client role without one are both refused.
- Database permissions equal the code matrix.
- After creating and updating users through the API, old and new columns agree.

Phase 2:

- For each role, the context has the expected permissions, client and branches.
- A changed role or branch shows on the next request; a deactivated user or client gets 401.
- `/auth/me` includes permissions and branches and never the password hash.
- Every existing test passes unchanged: 11 unit, 11 end-to-end, 40 database.

## Left to the builder

File layout within `src/auth`, query shape for loading the context, and test helper structure,
as long as the API's behaviour stays the same.
