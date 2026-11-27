# Credentials Implementation Plan

Spec: `docs/superpowers/specs/2026-11-27-credentials-design.md` (option A, approved: "apply A").
Branch `feat/credentials`. Executed in the main session, tests first.

1. Migration `credentials`; permission `user.credentials` (super admin); access tokens issued before
   `credentials_changed_at` are rejected; temporary passwords block everything but changing it;
   `POST /api/auth/change-password`. Tests: `test/credentials.db-spec.ts`.
2. `PATCH /api/users/:id/credentials`. Tests in the same file; route added to the role matrix.
3. Console: `/account`, forced redirect, `/staff/[id]`. Browser check.
4. Rename clients and branches; docs; full check; independent review.
