# Lead management: add, view, edit, delete

Status: **approved** on 27 November 2026, in conversation.

## Why

Leads can already be added and viewed, and the API can edit them, but the console has no way to
edit or delete a lead. Admins need to remove mistaken, test or spam leads without losing anything,
since a wrong click must be undoable.

## Decisions

Agreed with the product owner:
- Deleting **hides** a lead and keeps everything. It can be restored.
- Restoring happens **on request**: there is no restore screen.
- Approach 1: a deleted mark on `leads`, filtered in the one visibility filter.
- Restoring is done with a command, run by a developer or super admin.

My calls:
- Deleting needs `lead.delete` (super admin, client admin), as in the approved matrix.
- Open follow-ups stay with the deleted lead, hidden, and return on restore.
- A deleted lead is not offered as a duplicate when another lead has the same phone, because its
  link would show "not found".

## Goals

- `DELETE /api/leads/:id`: hides the lead; recorded on its timeline and in the audit log.
- A deleted lead is gone from every list, count, the Follow-ups screen, duplicate warnings and its
  direct link, for every role, and cannot be claimed, assigned or edited.
- `npm run deleted-leads` lists recently deleted leads; `npm run restore-lead -- <id>` restores one.
  Both are recorded.
- Lead page: an "Edit details" form (name, phone, email) and a "Delete lead" button, each shown
  only to users whose permissions allow it and who may work that lead. The API enforces this
  regardless.

## Non-goals

- A restore screen, a recycle bin or automatic purging.
- Clearing a lead's email; editing source or client.
- New Meta leads whose external ID matches a deleted lead's. They hit the existing unique key;
  the intake phase decides how to handle that.

## Database

Migration `lead_soft_delete` adds to `leads`:
- `deleted_at timestamptz NULL`
- `deleted_by_id uuid NULL`, a foreign key to `users(id)`. Plain rather than client-scoped,
  because a super admin has no client, as with `lead_activities.actor_id`.
- `CHECK ((deleted_at IS NULL) = (deleted_by_id IS NULL))`

Impact: two empty columns. Existing leads stay visible. Nothing is backfilled.

## API

- **Hiding:** `leadScope` adds `deletedAt: null`, so every read built on it hides deleted leads.
  The queries that don't use it get the same condition: the duplicate lookup, the claim update and
  its "taken" count, and the guarded update.
- **Delete:** `LeadsService.delete(user, id)` loads the lead through `get` (404 if not visible).
  In one transaction it:
  1. sets `deletedAt` and `deletedById`, conditionally on `deletedAt` still being null, so a
     second delete answers 404;
  2. adds a `DELETED` timeline entry;
  3. writes a `lead.delete` audit row.

  It answers 204.
- **Restore:** `src/leads/deleted-leads.ts` exports `listDeletedLeads` and `restoreLead`, used by
  two thin commands in `src/cli/`. Restoring clears both columns, adds a `RESTORED` timeline entry
  with no actor ("System") and the note "Restored on request", and writes a `lead.restore` audit
  row with no actor.

## Console

- `/auth/me` already returns `permissions`; the console's `Me` type gains it.
- **Edit:** "Edit details" uses the existing form component, sending `PATCH`, prefilled. It shows
  when the user has `lead.edit` and may work the lead: the assignee, a manager or an admin.
- **Delete:** "Delete lead" shows when the user has `lead.delete`. It asks for confirmation, says
  restoring is possible on request, then returns to the lead list with "Lead deleted."

## Tests

- Delete as client admin: the lead disappears from list, count, Follow-ups, duplicate warnings and
  its link. Timeline and audit entries are written.
- Managers and telecallers are refused (403); another client's admin gets 404; a second delete gets
  404; claiming, assigning or editing a deleted lead gets 404.
- Restore brings it back with its open follow-up, and is recorded. Restoring a lead that isn't
  deleted is refused. Listing shows client, who deleted it and when, and can filter by client.
- Edit: a telecaller edits their own lead (phone normalised, `EDITED` entry); another telecaller
  gets 404.
- The check constraint refuses `deleted_at` without `deleted_by_id`.
- Browser: an admin edits and deletes; a telecaller sees "Edit details" on their own lead and no
  delete button.
