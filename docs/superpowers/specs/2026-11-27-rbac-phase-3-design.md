# RBAC phase 3: permission checks and branch access

Status: **approved** on 27 November 2026, in conversation. Builds on
`2026-11-27-rbac-phase-1-2-design.md`.

## Why

Access to actions is decided by role lists on routes (`@Roles`), and the rule "may this person use
this branch?" is written separately in the leads and users services. Phase 3 replaces both with one
reusable check each, driven by the permissions and branches already loaded into the signed-in
context, so a rule is defined once and tested once.

## Goals

- `@RequirePermission('<permission>')` on every route that needs sign-in, checked by `AccessGuard`
  against `context.permissions`. `@Roles` and its metadata are removed.
- Every non-public route must declare a permission. Only `GET /auth/me`, `POST /auth/refresh` and
  `POST /auth/logout` are exempt, being about one's own session. A test enforces this.
- One helper, `assertBranchAccess`, used wherever a request names a branch: adding a lead,
  assigning a lead, and adding or changing a user.

## Non-goals

- Which records each role sees in lists and lookups (lead scope, user and branch lists): the
  isolation phase. Those still use `branchId`.
- Using several branches per user in practice (the sync trigger still allows one).
- Console changes.

## Anti-goal

Any change in who can do what. Every existing test passes unchanged.

## Design

**Permission per route**, from the approved matrix:

| Route | Permission |
|---|---|
| `GET /tenants` | `client.view` |
| `POST /tenants`, `PATCH /tenants/:id` | `client.manage` |
| `GET /branches` | `branch.view` |
| `POST /branches`, `PATCH /branches/:id` | `branch.manage` |
| `GET /users` | `user.view` |
| `POST /users` | `user.create` |
| `PATCH /users/:id` | `user.manage` |
| `GET /leads`, `/leads/summary`, `/leads/:id` | `lead.view` |
| `POST /leads` | `lead.create` |
| `PATCH /leads/:id`, `POST /leads/:id/outcome` | `lead.edit` |
| `POST /leads/:id/assign` | `lead.assign` |
| `POST /leads/:id/claim` | `lead.claim` |
| `POST /leads/:id/reopen` | `lead.reopen` |

A missing permission answers 403, "Your role does not allow this", as today.

**Branch access.** `assertBranchAccess(db, context, tenantId, branchId)` allows the branch only if
all of these hold:
- it exists, is active and belongs to `tenantId`;
- the user is a super admin, or `tenantId` is their own client;
- for branch-bound roles (manager, telecaller), it is one of `context.branchIds`.

Otherwise it answers **400, "Branch not found, or not one you can use"**, with the same message in
every case, so a branch of another client is not revealed. 400 rather than 404 keeps today's status
codes: the branch is request input, not the addressed resource. It returns the branch name for the
timeline.

Wherever a branch-bound user leaves the branch out, the default is still their (first) branch.

## Tests

- A route test calls every protected endpoint as each role. It expects 403 exactly when the matrix
  denies, and 401 when signed out.
- A coverage test lists every route and fails if one has neither `@Public()` nor
  `@RequirePermission`, apart from the three session routes.
- Branch access tests: another client's branch, an inactive branch, a manager outside their
  branches, a manager with two branches using the second, and the same message for "other
  client" and "does not exist".
