# Brandvaro staff app ↔ Lovable backend: contract for call recordings

**For Lovable (the web CRM project).** This file lists everything the Flutter staff app
(this repo) uses from the shared Supabase backend for calls and call recordings.

**How we work:**
1. Lovable reads this file and the code it points to.
2. Lovable builds or confirms the backend side.
3. Lovable answers with an implementation-plan PDF for the Flutter app, which the owner drops into the Flutter project.

After each update the Flutter side adds a change report in `docs/updates/`.

- **Backend:** one Supabase project, `frrvdnvtvaaahvdzdsik`, shared by the web CRM and this app: same users, roles, row-level security and tables.
- **App:** Flutter, Android first (iOS later). It signs in with Supabase Auth and calls only RPCs, tables under RLS and Edge Functions, always with the user's own session.
- **Rules both sides keep:**
  - No database change (table, column, function, RLS policy, trigger) without the owner's written approval. Each change must be listed in the plan PDF with its reason and impact.
  - No secret in the app: no service-role key, `RECORDING_INGEST_SECRET`, `LIVEKIT_API_KEY` or `LIVEKIT_API_SECRET`, and no customer join pass in logs.
  - Times are stored in UTC; the CRM shows them in IST (UTC+05:30).

---

## 1. What the app already uses (please confirm the names and types)

### 1.1 Starting and saving a call (the call ledger)
| Step | What the app does | Where |
|---|---|---|
| Call tap | `rpc acquire_call_lock(p_lead_id uuid, p_ttl_seconds int = 90)` → `{ ok, attempt_id }` | `lib/repositories/lead_repository.dart` (startCall) |
| Save result | `update call_attempts set outcome, remarks, submitted_at = now, locked_until = null where id = <attempt_id> and submitted_at is null` | same file (logCall) |
| After save | `update call_attempts set locked_until = null where lead_id = … and staff_id = me and submitted_at is null` (unlocks only; never stamps other attempts) | same file |

The app expects the trigger **`call_attempts_log_to_ledger`** to turn each submitted attempt into **exactly one** `call_logs` row.

Outcome to call status:
- Not Answered → `no_answer`
- Busy → `busy`
- Switched Off, Wrong Number → `failed`
- Every other outcome → `answered`

The attempt id is kept on the phone for 2 hours, so a call saved after an app restart goes to the same attempt.

### 1.2 Call Recordings list, totals and filters
All three RPCs take the same filter parameters. The app sends only the ones that are set.

| Parameter | Value the app sends |
|---|---|
| `_from` | `'2026-12-14T00:00:00+05:30'` (IST midnight, inclusive) |
| `_to` | next IST midnight (exclusive) |
| `_client_id`, `_telecaller_id` | uuid |
| `_call_status` | `answered` / `no_answer` / `busy` / `failed` |
| `_recording_status` | `available` / `processing` / `failed` / `none` |
| `_call_type` | text (not shown on screen yet) |
| `_search` | name or phone text |
| `_limit`, `_offset` | list only: the app asks for 26 rows and shows 25 per page |

- **`list_call_recordings`** must return an array of rows. The app accepts these field names (first match wins); please tell us the real ones:
  - id: `call_log_id` | `id`
  - `recording_id`
  - time: `started_at` | `call_started_at` | `created_at`
  - `lead_id`
  - lead name: `lead_name` | `customer_name`
  - phone: `phone_number` | `lead_phone` | `phone`
  - staff name: `telecaller_name` | `staff_name`
  - dealership: `client_name` | `dealership_name`
  - `call_type`, `call_status`, `recording_status`
  - duration: `duration_seconds` | `recording_duration` | `duration_sec`
- **`call_recording_summary`** must return one object, or a one-row array, with:
  - total: `total_calls` | `total`
  - answered: `answered_calls` | `answered`
  - available: `available_recordings` | `recordings_available` | `available`
  - waiting: `processing_recordings` | `recordings_processing` | `processing`
  - failed: `failed_recordings` | `recordings_failed` | `failed`
  - missing: `missing_recordings` | `recordings_missing` | `missing`, or one combined key: `failed_or_missing` | `missing_or_failed` | `failed_missing`
  - talk time: `total_duration_seconds`
- **`call_recording_filter_options(_from, _to)`** must return:
  - dealerships: `clients` | `dealerships`
  - staff: `telecallers` | `staff`
  - each item: `{ id, name | full_name | label }`

**Who sees recordings:** super admin, owner, BDM, area manager, manager and head telecaller. Telecallers and viewers get none. The server must enforce this, not only the app.

### 1.3 Playback
- `POST functions/v1/get-recording-url { "recording_id": uuid }` → `{ url }`, an https link that lasts about 300 s.
- The app renews the link after 290 s.
- Errors the app understands:

| Code | Meaning |
|---|---|
| 401 | sign in again |
| 404 | not available, or not allowed |
| 409 | still processing |
| 503 / other | try again |

### 1.4 Phone recording upload (Android; the CRM's own function, per Lovable Update 02)
After an answered call is saved, the app finds the phone's own call recording. The staff member confirms it, and the app uploads it.

- **Upload:** `POST functions/v1/upload-call-recording` (the CRM's function; the app has no server code of its own for it).
  - **Headers:** `Authorization: Bearer <staff session>`, `apikey`.
  - **Fields:** `call_attempt_id`, `duration_seconds` (optional), `file`.
  - **File:** at most 25 MB, labelled with its audio type from its first bytes (`audio/mp4`, `audio/mpeg`, `audio/aac`, `audio/ogg`, `audio/webm`, `audio/wav`). AMR and 3GP are refused on the phone with a message, and nothing is sent.
- **Skip sends nothing.** A saved answered call with no recording shows as Missing by itself.
- **The same file for two calls** is refused on the phone, because the CRM keys recordings by attempt only.
- **Answers:**

| Code | App action |
|---|---|
| 200, 201 | done (200 = the same upload again) |
| 409 with `retry: true` | the result is not saved yet: retry |
| 409 | the call already has a recording, or is older than 48 h: final |
| 400 | refused: final, "The CRM cannot store this file. Use a recorder that saves M4A or MP3." |
| 401 | sign in again |
| 404, 503, no network | retry later, until 48 h after the call's result was saved |
| 409 after a send that got no answer | counted as done (the earlier send most likely worked) |
| OPTIONS answered by anything except 404 | the function exists: the app turns the upload offer on |

### 1.5 In-app calls (App call, built with APP_CALLS=true; added in update 2)
- **Start:** `POST functions/v1/livekit-call {action: "start", call_attempt_id}` → `{url, room, call_attempt_id, staff_token, customer_token}`. All five are required.
  - The attempt comes from `acquire_call_lock`, exactly as for a SIM call, and is kept for 2 h.
  - The staff app joins with `staff_token`. It never logs the passes.
- **End:** `POST livekit-call {action: "end", call_attempt_id}`, sent once when the call ends.
  - Also sent if the app fails to connect after the room was opened.
- **Errors:**
  - A JSON `{error: "text"}` is shown to staff exactly as sent.
  - A 401 without text → "Please sign in again."
  - Anything else → "The call server did not respond. Retry."
- **Customer participants** must have an identity starting with `customer-`. The app uses it to tell the customer apart from the recorder.
- **After an app call** the app saves the result with the measured talk time (`duration_sec`) and never offers a phone-recording upload. The call server's recording is the one that attaches.

---

### 1.6 App version check (added 15 Dec 2026)
- `GET /functions/v1/app-config`, public (`verify_jwt = false`), answering `{android: {min_version, latest_version, update_url, message}, ios}`. Full request: `APP-CONFIG-REQUEST.md`.
- Until it exists, the app gets a 404 and does nothing.

## 2. What we need from Lovable (please answer in your plan PDF)

1. **A function named `upload-call-recording` already exists** on the server.
   - It answers OPTIONS with 200 and POST without a session with 401. Ours answers OPTIONS with 204.
   - Is it ours, from `server/upload-call-recording/`? If it is yours, describe its contract or rename one of them.
   - Until this is settled, Android phones running the current app will offer uploads to it.
2. **Deploy or confirm** `upload-call-recording` with secrets `SUPABASE_URL`, `SUPABASE_ANON_KEY` and `RECORDING_INGEST_SECRET`, then run the README smoke test.
3. **Confirm `ingest-call-recording`:**
   - It answers 409 for a `provider_recording_id` it has already stored.
   - A `status=failed` (skip) never overwrites an `available` recording.
   - Phone uploads are stored in the same private bucket as LiveKit recordings.
4. **Confirm RLS:** a staff member can `select id, staff_id, submitted_at, outcome from call_attempts` for their own attempts. The upload function depends on it.
5. **Confirm the exact field names** in section 1.2 (send one example row of each RPC, with no customer data).
6. **Owner decisions** to record:
   - the consent text shown before upload (the app's placeholder: "The phone's recording of this call will be uploaded to the CRM. Only managers in your dealership can play it.");
   - how long recordings are kept.
7. **In-app calling with LiveKit:** the app side is built (section 1.5). Still open:
   - confirm that customer identities start with `customer-`;
   - how the customer receives `customer_token` (customer app, or a web link);
   - `LIVEKIT_URL = wss://calls.brandvaro.com`. That domain has no DNS record yet, so the call server is not running.

## 3. What the plan PDF for the Flutter app should contain
For each change:
- the backend object (function, RPC or table) with its exact request and response;
- error codes;
- who may call it;
- any database change, marked **NEEDS OWNER APPROVAL** with its reason and impact;
- how to test it on the Test dealership.
