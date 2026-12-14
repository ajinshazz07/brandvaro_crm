# Call recordings and app-to-app calling: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the Flutter staff app safe for the new call-recording ledger and give authorised roles the Call Recordings screen (list, totals, filters, private playback) and dashboard recording cards, then prepare the LiveKit calling phases.

**Architecture:** Flutter talks only to the existing shared backend (Lovable Cloud / Supabase project `frrvdnvtvaaahvdzdsik`) through the signed-in staff session: the RPCs `list_call_recordings`, `call_recording_summary`, `call_recording_filter_options` and the function `get-recording-url`. Nothing in this plan changes the database, RLS, the web app or the call server. A new feature module `lib/features/recordings/` follows the app's existing pattern (repository + cubit + page). The call-save path in `LeadRepository` is fixed so that one intended call produces one ledger row with a stable `call_attempt_id`, which every later phase depends on.

**Tech Stack:** Flutter (Dart ≥3.4), supabase_flutter ^2.18, flutter_bloc ^9, `just_audio` (new; pin after checking current version and licence), flutter_test.

**Spec:** `~/Downloads/Brandvaro_Flutter_Developer_Handover_Dec2026.pdf` (11 pages, 14 Dec 2026) and `~/Downloads/brandvaro-call-server-kit.zip` (LiveKit + Egress + forwarder). Earlier brief: `Brandvaro_Flutter_Development_Overview_v1.pdf`.

## What is in this plan, and what is not

The handover covers five separate systems. Only the first can be built and tested now without breaking the "no backend change without approval" rule and without servers that don't exist yet:

| Phase | What | Status | Blocked on |
|---|---|---|---|
| **A (this plan)** | Ledger-safe call saving + Call Recordings screen + playback + dashboard recording cards | **Ready to build** | A signed-in test session for Task 1 (the user signs in; no password is stored) |
| B | Staff app-to-app audio calls (`livekit_client`, `livekit-call` start/end, call screen) | Plan later | LiveKit server running (kit not deployed); recording-consent wording and timing (owner) |
| C | Customer app + secure invitations + incoming-call UI (CallKit / ConnectionService) | Plan later | Owner approval of customer identity/invitation design; **new backend functions** (needs approval: the current `livekit-call` returns the customer pass to the staff app) |
| D | Push notifications (`firebase_messaging`, `device_tokens`, `mark-notification-received`) | Plan later | A Firebase project for `com.brandvaro.app` (still missing since 2026-12-08) |
| E | Server: deploy the kit, DNS/TLS, firewall, TURN, secrets | DevOps | A VPS, a domain (e.g. `calls.brandvaro.com`), secrets entered in the CRM |

## Global Constraints

- "Do not migrate production into a second database. Reuse existing accounts, UUIDs, RLS and server functions." No migrations, no RLS edits, no web edits in this plan.
- "Only publishable connection configuration belongs in the app. Never include service-role credentials, LiveKit API secrets, the recording-ingest secret or customer join passes in logs." The API log client must not print `get-recording-url` responses (signed URLs).
- "Playback is for super admin, BDM, owner, area manager, manager and head telecaller, within their existing scope. Telecaller and viewer playback is not allowed."
- "Record only newly logged calls from 14 December 2026 onward. Do not backfill old calls or alter real dealership data for testing." Live checks use only the Test dealership and the test leads "AppTest Owner One/Two".
- "No phone uploads": Flutter never writes recordings, `call_logs`, storage or recording metadata.
- Playback: `POST get-recording-url {"recording_id": "<uuid>"}`; URL valid 300 s; request only on Play; 401 → sign in, 404 → unavailable or not allowed, 409 → not ready, 503 → Retry.
- Lists: "Web pagination requests 26 rows, displays 25, and uses the extra row to enable Next. Reset the page when filters change. Date start is inclusive; end is exclusive at the next midnight." Dates are India time (Asia/Kolkata), like the rest of the app.
- "Recording requests use 15-second timeouts." "A failed aggregate must not display zeros or carry another branch's counts. Cancel/ignore obsolete requests after branch/filter switches."
- KPIs: Total = ledger rows; Answered = `call_status=answered`; Available = `recording_status=available`; Processing is its own count (not a failure); Failed/missing = `recording_status=failed`, or answered with none/deleted; Duration from `total_duration_seconds`, shown as minutes and seconds.
- Dashboard recording cards: "last 30 calendar days over the user's permitted scope, independently of other dashboard filters. Label this clearly."
- Call saving: "Keep the attempt ID across interruptions; avoid inventing a second attempt on every Retry. Prevent duplicate submits." "Existing outcome saves must continue to work if recording delivery fails."
- Outcome → ledger: Not Answered → no_answer; Busy → busy; Switched Off / Wrong Number → failed; others → answered (server-side; the app only saves the outcome).

## Review Focus

1. **The app is killed during a call and reopened:** the saved result must go to the same `call_attempt_id` that was opened, not a new one, so the recording can attach. (Task 2: persisted open attempt test.)
2. **Saving a call closes the staff member's other open attempts on that lead:** each one stamped `submitted_at` becomes an extra counted call in the ledger. (Task 2: stale-attempt test + Task 8 live ledger check.)
3. **A playback link expires while the sheet is open (paused > 5 minutes):** pressing Play again fetches a new link, with no error shown. (Task 6: renewal test.)
4. **Filters changed quickly, or the summary fails while the list loads:** the screen never shows zeros or the previous filter's totals. (Task 5: stale-response and failed-summary tests.)
5. **A telecaller or viewer:** no Call Recordings entry, no dashboard recording cards, and a direct `get-recording-url` call is refused by the server. (Task 3 and Task 8 live check.)

---

## File structure

```
tool/probe_recordings.dart                      # one-off: signs in (email/password from env), prints the column names of each RPC; no data values
docs/contracts/call-recordings.md               # the probe's output: exact parameters and fields (source of truth for the models)
lib/models/call_recording.dart                  # CallRecording, RecordingSummary, RecordingFilterOptions, RecordingFilters, RecordingPage
lib/models/app_user.dart                        # + canPlayRecordings
lib/repositories/lead_repository.dart           # call-attempt fixes (persisted open attempt, no stale ledger rows)
lib/repositories/open_attempt_store.dart        # remembers the open attempt id per lead across restarts
lib/repositories/recordings_repository.dart     # list / summary / filter options / play URL, 15 s timeouts, status → message
lib/features/recordings/recordings_cubit.dart   # filters, paging, stale-response guard
lib/features/recordings/recordings_page.dart    # list + KPIs + filters + states
lib/features/recordings/recording_player.dart   # play sheet (just_audio behind a small interface)
lib/features/dashboard/widgets/recording_cards.dart
lib/features/settings/…                         # entry "Call recordings" in More, authorised roles only
test/call_attempt_ledger_test.dart, test/recordings_models_test.dart, test/recordings_repository_test.dart,
test/recordings_page_test.dart, test/recording_player_test.dart, test/recording_cards_test.dart, test/recordings_access_test.dart
```

---

### Task 1: Capture the exact server contract

The web source is no longer on this Mac and the API schema listing is turned off, so the return fields of the three RPCs are unknown. Guessing them would break silently.

**Files:** Create `tool/probe_recordings.dart`, `docs/contracts/call-recordings.md`.

**Interfaces:** Produces `docs/contracts/call-recordings.md`: for each of `list_call_recordings`, `call_recording_summary`, `call_recording_filter_options` and `get-recording-url`, the parameter names and the returned field names and JSON types. Later tasks read field names from this file only.

- [ ] **Step 1:** Write `tool/probe_recordings.dart`. It reads `BV_EMAIL`, `BV_PASSWORD` and `env/supabase.json`, signs in, calls each RPC with `_from` = 30 days ago, `_to` = tomorrow (India dates), `_limit: 1`, `_offset: 0`, and prints only keys and value types (never values, never URLs). It calls `get-recording-url` with a random UUID and prints only the status code. Then it signs out.
- [ ] **Step 2:** The user runs it with an **owner** login on the Test dealership: `BV_EMAIL=… BV_PASSWORD=… dart run tool/probe_recordings.dart`. Expected: four sections printed. If an RPC is missing (PGRST202), stop and report: the backend is not ready for this plan.
- [ ] **Step 3:** Run it again with a **telecaller** login. Expected: the list/summary are refused or empty, and `get-recording-url` answers 404 or 403. Record the result.
- [ ] **Step 4:** Write `docs/contracts/call-recordings.md` from the output. Commit `docs: call recording server contract`.

### Task 2: One intended call = one ledger row, with a stable attempt id

**Files:** Create `lib/repositories/open_attempt_store.dart`. Modify `lib/repositories/lead_repository.dart` (`startCall`, `logCall`, `_closeStaleAttempts`). Test: `test/call_attempt_ledger_test.dart`.

**Interfaces:**
- Produces `class OpenAttemptStore { Future<String?> get(String leadId); Future<void> put(String leadId, String attemptId); Future<void> remove(String leadId); }`, backed by `shared_preferences` with the key `open_attempt:<userId>:<leadId>`. On sign-out, every key for that user is cleared.
- Produces `Future<String> LeadRepository.openAttemptId(String leadId)` for Phase B (the id passed to `livekit-call`).

- [ ] **Step 1: Failing tests**, with a fake db layer in the style of `test/dashboard_data_test.dart`:
  - `restart keeps the attempt`: startCall(lead) → new repository instance (same store) → logCall(lead) updates the attempt with the **same id** and calls `acquire_call_lock` exactly once.
  - `retry does not create a second attempt`: logCall fails after the attempt update succeeded, then is retried, and the number of `acquire_call_lock` calls is still 1.
  - `saving does not stamp other open attempts`: two open attempts on the lead; after logCall, only the saved one has `submitted_at`. The other has `locked_until` cleared and `submitted_at` still null.
  - `sign-out clears stored attempts`.
- [ ] **Step 2:** Run `flutter test test/call_attempt_ledger_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - `startCall` stores the attempt id.
  - `logCall` uses the stored id first. It acquires a new lock only when none is stored, or when the stored one is already submitted.
  - `_closeStaleAttempts` becomes "release": it sets `locked_until = null` only, so it no longer writes `submitted_at` or `outcome`.
  - The id is removed from the store only after step 1 of the save succeeds.
- [ ] **Step 4:** Run `flutter test`. Expected: all tests pass, including the existing 1,167.
- [ ] **Step 5:** Commit `fix: keep one call attempt per call so the recording ledger counts it once`.

> Ruling needed at execution (record it): the web's `closeOutStaleAttempts` stamps leftovers. The handover asks to test it "against ledger counting before copying". This plan deliberately does **not** copy it. Task 8 checks the ledger live on the Test dealership.

### Task 3: Who may see recordings

**Files:** Modify `lib/models/app_user.dart`. Test: `test/recordings_access_test.dart`.

**Interfaces:** Produces `bool get canPlayRecordings` on `AppUser`.

- [ ] **Step 1: Failing test.** `canPlayRecordings` is true for superAdmin, owner, bdm, areaManager, manager and headTelecaller. It is false for telecaller and viewer, and false for a user with no roles.
- [ ] **Step 2:** Run the test. Expected: FAIL.
- [ ] **Step 3:** Implement the getter from **any** of the user's role rows (not only `topRole`), because a manager who is also a telecaller still manages.
- [ ] **Step 4:** Run the test. Expected: PASS.
- [ ] **Step 5:** Commit.

> The server is the real gate. This getter only hides entry points.

### Task 4: Models and repository

**Files:** Create `lib/models/call_recording.dart`, `lib/repositories/recordings_repository.dart`. Tests: `test/recordings_models_test.dart`, `test/recordings_repository_test.dart`.

**Interfaces:**
- `RecordingFilters { DateTime from; DateTime to; String? clientId; String? staffId; String? callStatus; String? recordingStatus; String? callType; String search; }`. `toParams(int page)` gives `_from` (inclusive), `_to` (exclusive, the next midnight in India time), `_limit: 26`, `_offset: page*25`, plus the optional fields, with empty values omitted.
- `RecordingPage { List<CallRecording> items /* ≤25 */; bool hasNext /* 26 rows came back */; }`
- `RecordingSummary` holds total, answered, available, processing, failedOrMissing and totalDurationSeconds, plus `String get durationLabel` ("1 h 05 min", "4 min 12 s", "0 s").
- `RecordingsRepository`:
  - `Future<RecordingPage> list(RecordingFilters f, int page)`
  - `Future<RecordingSummary> summary(RecordingFilters f)`
  - `Future<RecordingFilterOptions> filterOptions(DateTime from, DateTime to)`
  - `Future<Uri> playUrl(String recordingId)`
  - Each call has a 15 s timeout, which raises "Recordings are taking too long. Try again."
- `String recordingUrlError(int status)`:
  - 401 → "Please sign in again."
  - 404 → "This recording isn't available."
  - 409 → "The recording is still being processed."
  - 503 or other → "Couldn't load the recording. Try again."
- Field names come from `docs/contracts/call-recordings.md` (Task 1).

- [ ] **Step 1: Failing tests:**
  - `toParams` dates for 14 Dec IST give `_to` = 15 Dec 00:00 IST.
  - Page 2 gives `_offset` 50 and `_limit` 26.
  - 26 rows give 25 items and hasNext; 25 rows give hasNext false.
  - Summary JSON from the contract file parses.
  - `durationLabel` cases.
  - `recordingUrlError` for each status.
  - A timeout produces the message above.
- [ ] **Step 2:** Run the tests. Expected: FAIL.
- [ ] **Step 3:** Implement. Make sure `api_log_client` drops the response body for `get-recording-url` (assert this in a test).
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Commit.

### Task 5: Call Recordings screen

**Files:** Create `lib/features/recordings/recordings_cubit.dart`, `recordings_page.dart`. Modify the More/settings list (entry "Call recordings" only when `canPlayRecordings`). Test: `test/recordings_page_test.dart`.

**Interfaces:**
- `RecordingsCubit(RecordingsRepository repo)`
- States carry filters, page, `AsyncValue`-style list and summary (loading / data / error with message), and filter options.
- Methods: `load()`, `setFilters(RecordingFilters)` (resets to page 0), `next()`, `previous()`, `retry()`.
- Default range: the last 30 days in India time.

- [ ] **Step 1: Failing widget/cubit tests:**
  - The first load shows a loading state, then 25 rows plus KPIs.
  - **Stale response**: filter A is slow and filter B is fast; after both finish, only B's rows and totals show (generation counter).
  - **Summary fails, list succeeds**: the KPI area shows "Couldn't load the totals" and Retry, never zeros.
  - Empty: "No calls match these filters."
  - The list fails: the error message and Retry show; Retry reloads.
  - Changing a filter on page 3 returns to page 1.
  - Next is hidden when `hasNext` is false.
  - A telecaller has no "Call recordings" entry in More.
- [ ] **Step 2:** Run the tests. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - Each row shows: date and time (IST), lead/customer, staff, dealership, call status, recording status ("Waiting for audio" for processing, "Available", "Missing"), duration, and a Play button when available.
  - The dealership and staff filters are filled only from `call_recording_filter_options`.
  - The layout has no sideways scrolling at 360 dp.
- [ ] **Step 4:** Run the tests. Expected: PASS. `flutter analyze` is clean.
- [ ] **Step 5:** Commit.

### Task 6: Private playback

**Files:** Create `lib/features/recordings/recording_player.dart`. Add `just_audio` to `pubspec.yaml`. Test: `test/recording_player_test.dart`.

**Interfaces:**
- `abstract class AudioEngine { Future<Duration?> load(Uri url); Future<void> play(); Future<void> pause(); Stream<AudioState> get states; Future<void> dispose(); }`
- `JustAudioEngine` implements it. Tests use a fake.
- `RecordingPlayerController(RecordingsRepository repo, AudioEngine engine, String recordingId)` exposes `play()`, `pause()` and `state` (idle / fetching / loading / playing / paused / error(message)).

- [ ] **Step 1: Failing tests:**
  - Play fetches a URL once, then loads and plays.
  - Pause and play within 5 min uses no new fetch.
  - **Play after more than 290 s, or after a load error, fetches a fresh URL once** before showing an error.
  - A load longer than 15 s shows "Couldn't load the recording. Try again."
  - A codec error shows "This phone can't play this recording format."
  - 409 shows the processing message.
  - Closing the sheet disposes the engine.
  - The URL never appears in any state or log.
- [ ] **Step 2:** Run the tests. Expected: FAIL.
- [ ] **Step 3:** Implement. The sheet has Play/Pause, a position slider and elapsed/total time. There is no download button.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Commit.

> iOS note: OGG/Opus is not reliably playable by iOS's native player. Android is tested in this plan. iOS needs a real-device check and may need a server-side output format change (Phase E, owner/DevOps).

### Task 7: Dashboard recording cards

**Files:** Create `lib/features/dashboard/widgets/recording_cards.dart`. Modify the dashboard cubit and page to load it for `canPlayRecordings` users. Test: `test/recording_cards_test.dart`.

**Interfaces:** Uses `RecordingsRepository.summary` with `from` = today−30 days and `to` = today+1 (IST). There is no dealership/branch filter, because the server scope applies.

- [ ] **Step 1: Failing tests:**
  - The title reads "Call recordings · last 30 days".
  - The cards are Total calls, Answered, Recordings available, Waiting for audio, Missing, and Talk time.
  - A failure shows an error and Retry, not zeros.
  - Switching the dashboard branch does **not** change these cards, and the label says so.
  - The cards are absent for telecaller and viewer.
  - Tapping a card opens Call Recordings with the matching filter.
- [ ] **Step 2:** Run the tests. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Commit.

### Task 8: Live checks and release notes

**Files:** Modify `docs/release.md` and `README.md` (Call Recordings section).

- [ ] **Step 1:** Run `flutter analyze && flutter test`. Expected: clean, with all tests passing.
- [ ] **Step 2: Ledger check on the Test dealership** (owner login, lead "AppTest Owner Two").
  - Note the Call Recordings total for today.
  - Tap Call, then save "Not Answered". Expected: the total goes up by **exactly 1**, with call status no_answer and no recording.
  - Tap Call twice without saving, then save once. Expected: still +1, not +2.
  - Kill the app after tapping Call, reopen it and save. Expected: +1.
- [ ] **Step 3: Access check.**
  - Telecaller: no entry, and no dashboard cards.
  - Owner: the list matches the web's `/call-recordings` for the same dates (totals and first page).
  - An old recording id from another scope gives "This recording isn't available."
- [ ] **Step 4: Playback** of an available recording on the Android emulator and on a physical Android phone. Pause for more than 5 min, then press Play: it renews and plays. (Needs a recording to exist: if the call server isn't running yet, record this as "not verifiable until Phase E" rather than passing it.)
- [ ] **Step 5:** Update the docs. Commit `docs: call recordings in the staff app`.

---

## Problems found in the handover and kit (to resolve in Phases B–E)

1. **Recording can start before consent.** The kit records automatically as soon as the room is used ("Egress is configured to start automatically"). The handover requires consent *before* recording. Either Egress must be started by the server after the customer accepts the notice, or the owner must approve a notice that plays at join. Decide before Phase B.
2. **The customer's join pass goes to the staff phone.** `livekit-call start` returns `customer_token` to the staff app. Phase C needs a server-side invitation store, which is a backend change and needs approval. Until then, no customer calling can be released safely.
3. **The 90-second call lock expires during a real call.** The current lock TTL is 90 s, while a LiveKit call can last 20 minutes, so another staff member could take the lead mid-call. Phase B must renew the lock (check whether `acquire_call_lock` by the same staff member extends or replaces the attempt) or use a longer TTL for app calls.
4. **The forwarder treats 409 as done but keeps the file.** On a 409 (conflict) the job is deleted, but the audio file stays in `/var/lib/brandvaro-recordings` forever, and nobody is told. Phase E: move it to `failed/` and alert.
5. **No TURN over TLS.** Only UDP 3478 is configured, so customers on office or strict mobile networks may never connect. Phase E: add TURN/TLS on 443 or 5349 before release.
6. **OGG on iOS** (see Task 6). Plan a server-side AAC/M4A output, or an iOS-capable player, before iOS release.
7. **`department_manager` exists in the database enum but not in the app's `AppRole`.** Such users currently get no role here. Verify with the server before adding it, and don't map it to manager.
