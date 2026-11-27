# Lead management Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Delete leads by hiding them (restorable by command), and edit and delete leads from the console, shown according to permissions.

**Architecture:** Two nullable columns on `leads`; `leadScope` and the few queries that bypass it filter `deletedAt: null`. A `DELETE` route on `LeadsController`. A small library in `src/leads/deleted-leads.ts` behind two CLI commands. Console changes on the lead page and in the shared form components.

**Tech Stack:** NestJS 12, Prisma 7, Next.js 16, Vitest, supertest. Branch `feat/lead-management`.

**Spec:** `docs/superpowers/specs/2026-11-27-lead-management-design.md`

## Global Constraints

- Delete needs `lead.delete`. A lead not visible to the caller: 404. Success: 204.
- Timeline types `DELETED` and `RESTORED`; audit actions `lead.delete` and `lead.restore`.
- Restore note: "Restored on request". The restore actor is null (shown as "System").
- No change for leads that are not deleted: every existing test passes unchanged (15 unit, 11 end-to-end, 66 database).
- `prisma migrate diff ... --script` prints `-- This is an empty migration.` after the migration.
- Commits end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. A deleted lead must not reappear through a path that bypasses `leadScope`: duplicate warnings, claim, Follow-ups views. Tests in Task 1.
2. Two admins deleting at once: one gets 204, the other 404, and only one `DELETED` entry. Task 1.
3. Restoring must bring back the open follow-up so the call isn't lost. Task 2.
4. A telecaller must never see a delete button, even on their own lead. Task 3 browser check.
5. A deleted lead's page opened from an old link shows "not found", not an error. Task 3 browser check.

---

### Task 1: Hide deleted leads and add the delete route

**Files:**
- Modify: `apps/api/prisma/schema.prisma` (`Lead.deletedAt`, `Lead.deletedById`, relation `deletedBy` to `User` named `"LeadDeletedBy"`, back-relation `deletedLeads` on `User`)
- Create: `apps/api/prisma/migrations/<timestamp>_lead_soft_delete/migration.sql` (generated, plus the check `leads_deleted_together`)
- Modify: `apps/api/src/leads/leads.service.ts` (`leadScope`, duplicates, `claim`, `guardedUpdate`, new `delete`)
- Modify: `apps/api/src/leads/leads.controller.ts` (`@Delete(':id')`, `@HttpCode(204)`, `@RequirePermission('lead.delete')`)
- Test: `apps/api/test/lead-delete.db-spec.ts`

**Interfaces:**
- Produces: `LeadsService.delete(user: AuthUser, id: string): Promise<void>`; columns `leads.deleted_at`, `leads.deleted_by_id`, used by Task 2.

- [ ] **Step 1: Write the failing tests** in `lead-delete.db-spec.ts`, with set-up as in `leads.db-spec.ts`: clients A and B, branch A1, adminA, managerA1, callerA1, callerA1b and adminB.
  - `it('hides a deleted lead from every view, count and link')`: adminA adds a lead with phone P assigned to callerA1, with a follow-up due within the hour. `DELETE /leads/:id` → 204. Then:
    - `GET /leads/:id` → 404 for adminA and callerA1;
    - absent from `GET /leads`, `?view=due-today` and `?q=<name>`;
    - `summary.counts.all` is one lower than before;
    - a new lead with phone P returns `duplicates: []`.
  - `it('records who deleted it')`: the database row has `deletedById = adminA`, a `DELETED` activity by adminA, and an audit row `lead.delete` with `entityId = lead id`.
  - `it('refuses managers, telecallers and other clients')`: managerA1 and callerA1 → 403, adminB → 404; the lead is still visible to adminA.
  - `it('deletes once when two admins race')`: two parallel `DELETE`s → statuses `[204, 404]`; one `DELETED` activity.
  - `it('refuses work on a deleted lead')`: on a deleted unassigned lead, callerA1b `POST /claim` → 404; adminA `POST /assign` → 404; adminA `PATCH` → 404.
  - `it('edits a lead: phone normalised, timeline entry, others refused')`: callerA1 `PATCH` own lead `{ phone: '90000 11111' }` → 200 with `+919000011111`, an `EDITED` activity; callerA1b → 404.
  - `it('refuses a deleted mark without who deleted it')`: `UPDATE leads SET deleted_at = now()` → throws `leads_deleted_together`.
- [ ] **Step 2: Run:** `cd apps/api && CHECKPOINT_DISABLE=1 npm run test:db -- lead-delete`. Expected: FAIL (`DELETE` → 404 route not found, or the column is missing).
- [ ] **Step 3: Implement.**
  1. Edit the schema; run `npx prisma migrate dev --create-only --name lead_soft_delete`.
  2. Append `ALTER TABLE "leads" ADD CONSTRAINT "leads_deleted_together" CHECK (("deleted_at" IS NULL) = ("deleted_by_id" IS NULL));`.
  3. Run `npm run db:deploy && npm run db:generate`, then the drift check.
  4. Add `deletedAt: null` to every `leadScope` branch, the duplicate lookup, the claim `updateMany` and its `inBranch` count, and the `guardedUpdate` where clause.
  5. Implement `delete` as the spec describes.
- [ ] **Step 4: Run** `npm run typecheck && npm run lint && npm test && npm run test:e2e && CHECKPOINT_DISABLE=1 npm run test:db`. Expected: all pass. Add the new `DELETE` route to `ROUTES` in `test/authorization.db-spec.ts` with `lead.delete`, so the role matrix covers it.
- [ ] **Step 5: Commit:** `feat(api): delete leads by hiding them`

---

### Task 2: Restore on request

**Files:**
- Create: `apps/api/src/leads/deleted-leads.ts`, `apps/api/src/cli/deleted-leads.ts`, `apps/api/src/cli/restore-lead.ts`
- Modify: `apps/api/package.json` (scripts `deleted-leads`, `restore-lead`, each `nest build && node dist/cli/<name>.js`, as `create-admin`)
- Test: `apps/api/test/lead-restore.db-spec.ts`

**Interfaces:**
- Consumes: the Task 1 columns.
- Produces:
  - `listDeletedLeads(db: PrismaClient, options?: { client?: string; limit?: number }): Promise<DeletedLead[]>`, newest first, default limit 50; `client` matches the client name case-insensitively, as a substring.
  - `type DeletedLead = { id: string; name: string; phone: string; client: string; deletedAt: Date; deletedBy: string /* email */ }`.
  - `restoreLead(db: PrismaClient, leadId: string): Promise<{ id: string; name: string }>`. Throws `Error('Lead not found or not deleted')`.

- [ ] **Step 1: Write the failing tests** in `lead-restore.db-spec.ts`. Set-up: adminA deletes two leads in client A (one with an open follow-up) and one in client B, through the API.
  - `it('lists deleted leads with client, who and when, newest first')`, and the filter `{ client: 'a' }` returns only client A's.
  - `it('restores a lead with its open follow-up')`: after `restoreLead`, `GET /leads/:id` → 200, `followUps` has one entry, the lead is back in `?view=due-today`, there is a `RESTORED` activity with `actorId: null` and note "Restored on request", and an audit row `lead.restore`.
  - `it('refuses to restore a lead that is not deleted')`: rejects with "Lead not found or not deleted".
- [ ] **Step 2: Run:** `CHECKPOINT_DISABLE=1 npm run test:db -- lead-restore`. Expected: FAIL, the module cannot be found.
- [ ] **Step 3: Implement** the library: the restore is one transaction with a conditional `updateMany` on `deletedAt: { not: null }`. Then the two commands, which load `.env` like `create-admin`. `deleted-leads` prints a table and takes `--client <text>`; `restore-lead` takes the ID and prints `Restored: <name> (<id>)`.
- [ ] **Step 4: Run all suites,** then `npm run deleted-leads` and `npm run restore-lead -- 00000000-0000-0000-0000-000000000000` against the local database. Expected: a table (possibly empty), then "Lead not found or not deleted" with exit code 1.
- [ ] **Step 5: Commit:** `feat(api): list and restore deleted leads on request`

---

### Task 3: Console edit and delete

**Files:**
- Modify: `apps/admin/src/lib/api-types.ts` (`Me.permissions: string[]`, `Me.branchIds: string[]`)
- Modify: `apps/admin/src/lib/session.ts` (`apiSend` accepts `"DELETE"`, sending no body)
- Modify: `apps/admin/src/components/forms.tsx`
  - `CreateForm` gets `method?: "POST" | "PATCH"`, default POST; on PATCH it keeps the values rather than resetting.
  - `ActionButton` gets `method?: "POST" | "DELETE"`, `variant?: "default" | "destructive"` and `redirectTo?: string`.
- Modify: `apps/admin/src/app/(console)/leads/[id]/page.tsx` (Edit details; Delete lead)
- Modify: `apps/admin/src/app/(console)/leads/page.tsx` (notice "Lead deleted." when `?deleted=1`)

- [ ] **Step 1: Implement** as the spec describes.
  - "Edit details" has fields name, phone and email, prefilled. It shows when `me.permissions` includes `lead.edit` and the user may work the lead (the existing `canWork`).
  - "Delete lead" shows when `me.permissions` includes `lead.delete`. It uses the destructive variant and confirms with: "Delete <name>? It will be hidden from everyone. It can be restored on request." It then goes to `/leads?deleted=1`.
- [ ] **Step 2: Run** `cd apps/admin && npx tsc --noEmit && npm run lint && npm run build`. Expected: all clean.
- [ ] **Step 3: Browser check** on the running app.
  1. As `admin@check.example.test`: edit a lead's name, and the page shows the new name.
  2. Delete it, and you land on the list with "Lead deleted.", with the lead gone.
  3. Opening its old link shows "Not found."
  4. As `caller1@check.example.test`: own lead shows "Edit details" and no delete button.
  5. Restore the deleted lead with `npm run restore-lead -- <id>` and it is visible again.
- [ ] **Step 4: Commit:** `feat(admin): edit and delete leads from the lead page`

---

### Task 4: Docs and full check

- [ ] **Step 1:** In `apps/api/README.md`'s Leads section, add the `DELETE` route, hiding, and the two commands. In `docs/database-design.md`, add the two columns and the check, and replace "Records are deactivated, not deleted" with a note that leads are hidden, not removed.
- [ ] **Step 2:** Run `CHECKPOINT_DISABLE=1 npm run check` from the repository root. Expected: exit 0.
- [ ] **Step 3: Commit:** `docs: deleting and restoring leads`
