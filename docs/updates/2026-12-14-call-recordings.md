# Update 1: call recordings in the staff app

**Date:** 14 December 2026 · **Flutter repo:** `ajinshazz07/brandvaro_crm`, branch `main` (3bc15a5) · **Status:** built and tested in code, not yet checked live

## What changed in the Flutter app
| Area | Change |
|---|---|
| Call saving | Each Call tap opens one `call_attempt`. Saving submits that same attempt, even after an app restart (kept 2 h), so the ledger counts each call **once**. Other open attempts are only unlocked, never stamped as saved. |
| Call Recordings screen | More tab → Call recordings: totals, filters (dates, dealership, staff, call status, recording status, search), 25 per page. |
| Dashboard | Six recording cards for the last 30 days. Tapping a card opens the filtered list. |
| Playback | Private player using `get-recording-url`. The link is renewed after 290 s (on Play and on seek); there is no download. |
| Who sees it | Super admin, owner, BDM, area manager, manager, head telecaller. |
| Phone upload (Android) | After an answered call, the app finds the phone's recording, the staff member confirms it (Upload / Choose another / Skip), and it uploads through `upload-call-recording` with retries for 48 h. Sign-out warns first, then deletes uploads not yet sent. |
| Server code (for the backend) | `server/upload-call-recording/` Edge Function, with tests and a deploy README. |

## How the web and the app connect (one database)
```
Staff app ── acquire_call_lock ─────────────► call_attempts ──trigger──► call_logs ◄── Web Call Recordings
Staff app ── list/summary/filter RPCs ──────► same data the web reads
Staff app ── get-recording-url ─────────────► private recording link (same as web)
Staff app ── upload-call-recording ─────────► ingest-call-recording ─► recordings bucket + call_recordings
(later) Call server (LiveKit) ── forwarder ─► ingest-call-recording (same path)
```

## Tests
- Flutter: 1304 tests pass and `flutter analyze` is clean.
- Server logic: 10 of 10 tests pass (`node --test`).
- A fresh code review found 1 critical and 5 important issues. All are fixed, each with a test that failed first.

## Needs the backend (Lovable) or the owner
See `docs/lovable/BACKEND-CONTRACT.md`, section 2. In short:
1. A function named `upload-call-recording` already exists on the server: whose is it?
2. Deploy or confirm the upload function and its secrets.
3. Confirm how `ingest-call-recording` handles duplicates and skips.
4. Confirm the RLS read of own `call_attempts`.
5. Confirm the RPC field names.
6. The owner approves the consent text and how long recordings are kept.
7. LiveKit call server and `livekit-call`: next phase.

**Database changes in this update: none.**

## Not yet verified (live)
- Ledger +1 per call on the Test dealership.
- Telecaller access refused.
- Playback of a real recording.
- Phone upload on a physical Android phone with call recording turned on.
