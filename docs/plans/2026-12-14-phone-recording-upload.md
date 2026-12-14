# Phone call-recording upload: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** After a staff member saves an answered SIM call on an Android phone, the app finds the phone's own call recording, asks the staff member to confirm, and uploads it securely, so the recording appears on Call Recordings (the web page and the app's screen from the first plan).

**Architecture:**
- **Server:** one new Supabase Edge Function, `upload-call-recording`, written here as a reviewed package for the web owner to deploy. It checks the staff login, then hands the file to the existing `ingest-call-recording` with the server-side secret.
  - It needs no database migration.
  - It reuses the existing storage, metadata and ledger logic.
  - The recording secret never leaves the server.
- **Phone:** a small Android MediaStore channel finds the recording file. A persistent queue uploads it with retries.
- The first plan's work (Call Recordings screen, playback, dashboard cards, one ledger row per call) stays as is. LiveKit stays a later phase.

**Tech Stack:**
- Flutter/Dart.
- Kotlin (MethodChannel, MediaStore).
- `permission_handler` (MIT), pinned after a version and licence check.
- TypeScript Edge Function (Deno at runtime). Its tests run in Node 24 with `node --test`, as in the call-server kit.

**Spec:**
- The user's decisions on 2026-12-14:
  - "secure phone upload route so staff calls save to Supabase and appear on Call Recordings"
  - Auto-find + confirm, with manual choice as a backup.
  - "I write it, web owner deploys".
  - Keep both (the first plan's work and LiveKit).
- The handover PDF (`~/Downloads/Brandvaro_Flutter_Developer_Handover_Dec2026.pdf`) for the ledger, ingest and playback contracts.
- The kit (`~/Downloads/brandvaro-call-server-kit.zip`, `forwarder/main.ts`) for the ingest request shape.

## Decisions this plan makes against the handover (approved by the user)

- The handover says "no phone uploads". The user chose phone upload. The safeguard: the phone never writes storage or tables. It goes through an authenticated server function that checks ownership, size and type, then uses the same ingest path as the call server.
- The handover says "Ordinary SIM / tel: calls are not recorded by this workflow". This plan adds that workflow on **Android only**. iPhone apps cannot read call recordings, so iOS shows nothing new.

## Global Constraints

- I write no migrations, RLS changes or deploys to the shared backend. The server package is handed to the web owner. Until it is deployed, the phone feature stays switched off by a server check (Task 6).
- "Never include service-role credentials, LiveKit API secrets, the recording-ingest secret … in logs." The ingest secret is used only inside the Edge Function.
- Ingest contract (from the handover and `forwarder/main.ts`):
  - A `multipart/form-data` POST to `ingest-call-recording` with header `x-recording-secret`.
  - Fields: `call_attempt_id`, `provider_recording_id`, `status` (`available` | `failed`), optional `duration_seconds`, and `file` up to **50 MB**.
  - Answers: 200/201 = stored, 409 = already has a recording, 404 = attempt not saved yet.
- Only **answered** outcomes get a recording: everything except Not Answered, Busy, Switched Off and Wrong Number (the handover's ledger mapping).
- "Record only newly logged calls from 14 December 2026 onward." Only attempts saved within the last **48 h** (the forwarder's retry window) can receive an upload.
- Before any upload, the phone shows a consent notice. Its wording is a placeholder until the owner approves it (an open owner decision in the handover).
- Live checks use only the Test dealership and its test leads.

## Review Focus

1. **The wrong file is attached**, e.g. the previous call's recording or a WhatsApp voice note. Ranking accepts only files from call-recording folders created after the Call tap. The confirm screen shows the file's time and length. (Task 3: ranking tests.)
2. **The same file is uploaded for two calls.** `provider_recording_id` is `phone-sha256:<hash>`, so the server refuses a reuse with 409, and the phone shows "This recording is already attached to another call." (Tasks 1 and 4.)
3. **A renamed non-audio file, or a file over 50 MB.** The server checks the first bytes and the size. The phone checks the size before sending. (Tasks 1 and 4.)
4. **The app is killed mid-upload, or another person signs in on the same phone.** The queue survives a restart. Jobs belong to the person who made them; sign-out deletes the jobs and their cached files. (Task 4.)
5. **The staff member skips.** Skip is sent as `status=failed`, so the call shows "Missing" instead of "Waiting for audio" forever. (Tasks 1 and 5.)

---

## File structure

```
server/upload-call-recording/logic.ts        # pure checks: request, file sniff, attempt rules, form for ingest, status mapping
server/upload-call-recording/logic.test.ts   # node --test
server/upload-call-recording/index.ts        # Deno.serve handler (auth, read attempt as the user, forward to ingest)
server/upload-call-recording/README.md       # for the web owner: what it does, secrets it reads, deploy and test steps
android/app/src/main/kotlin/com/brandvaro/app/CallRecordingsChannel.kt  # MediaStore query + copy to cache
android/app/src/main/AndroidManifest.xml     # READ_MEDIA_AUDIO; READ_EXTERNAL_STORAGE maxSdkVersion=32
lib/features/recordings/upload/phone_audio.dart        # PhoneAudio model + RecordingFinder (channel) + rankCandidates()
lib/features/recordings/upload/upload_queue.dart       # UploadJob, RecordingUploadQueue (persistent), RecordingUploader (HTTP)
lib/features/recordings/upload/attach_recording_sheet.dart  # consent + candidates + Upload / Choose another / Skip
lib/repositories/lead_repository.dart        # + SavedCall lastSavedCall(leadId)
lib/features/lead_detail/sheets.dart         # after an answered save on Android → attach sheet
test/phone_audio_test.dart, test/upload_queue_test.dart, test/attach_recording_sheet_test.dart, test/saved_call_test.dart
```

---

### Task 1: Server function `upload-call-recording` (package for the web owner)

**Files:** Create everything in `server/upload-call-recording/`.

**Interfaces:**
- Produces the HTTP contract the phone uses (Task 4):
  - The request is `POST /functions/v1/upload-call-recording`, with `Authorization: Bearer <staff access token>` and `apikey`.
  - The body is multipart with these fields:
    - `call_attempt_id` (uuid)
    - `kind`: `upload` | `skip`
    - for `upload`: `file`, `sha256` (hex), optional `duration_seconds`
- Answers:

| Status | Meaning |
|---|---|
| 200 | `{"status":"uploaded"}` or `{"status":"skipped"}` |
| 400 | Bad request or not audio |
| 401 | Not signed in |
| 403 | Not your call |
| 404 | Call not found, or not saved yet |
| 409 | Already has a recording, or this file is already attached elsewhere |
| 410 | Older than 48 h, or not an answered outcome |
| 413 | Larger than 50 MB |
| 503 | Ingest unavailable |

- `logic.ts` exports:
  - `sniffAudio(bytes: Uint8Array): 'm4a'|'amr'|'mp3'|'ogg'|'wav'|'3gp'|null`
  - `checkAttempt(a: {staff_id, submitted_at, outcome}, userId: string, now: Date): {ok: true} | {ok: false, status: 403|404|410, reason: string}`
  - `ingestForm(input): FormData`, which sets `provider_recording_id = 'phone-sha256:' + sha256`
  - `mapIngestStatus(status: number): number` (200/201 → 200, 409 → 409, 404 → 404, else 503)
  - `ANSWERED_EXCLUDED = ['Not Answered','Busy','Switched Off','Wrong Number']`
  - `MAX_BYTES = 50 * 1024 * 1024`
  - `WINDOW_MS = 48 * 3600 * 1000`

- [ ] **Step 1: Failing tests** in `logic.test.ts`:
  - **sniffAudio:**
    - `ftypM4A ` at bytes 4–11 → `m4a`; `ftyp3gp` → `3gp`.
    - `#!AMR` → `amr`; `OggS` → `ogg`.
    - `ID3`, or `0xFF 0xFB` → `mp3`.
    - `RIFF....WAVE` → `wav`.
    - A PNG header, or empty bytes → `null`.
  - **checkAttempt:**
    - Another staff member → 403.
    - `submitted_at` null → 404 with reason `not_saved`.
    - Submitted 49 h ago → 410.
    - Outcome `Busy` → 410.
    - Your own answered call saved 1 h ago → ok.
  - **ingestForm** carries `call_attempt_id`, `status=available`, `provider_recording_id='phone-sha256:abc'`, `duration_seconds` and `file`. For a skip: `status=failed` and no file.
  - **mapIngestStatus:** 201 → 200, 409 → 409, 500 → 503.
- [ ] **Step 2:** Run `node --test server/upload-call-recording/logic.test.ts`. Expected: FAIL (module missing).
- [ ] **Step 3: Implement `logic.ts`.** Then write `index.ts`:
  1. Allow `POST` and `OPTIONS` only.
  2. Read the user with `supabase.auth.getUser(token)`.
  3. Read the attempt with a client that **uses the caller's token**, so RLS applies: `call_attempts.select('id, staff_id, submitted_at, outcome').eq('id', …)`.
  4. Check the size from `Content-Length` and from the file, the first 16 bytes, and the SHA-256 against the given `sha256`.
  5. POST to `${SUPABASE_URL}/functions/v1/ingest-call-recording` with `x-recording-secret: RECORDING_INGEST_SECRET`.
  6. Log only the attempt id, the status and the size: no tokens, URLs or file names.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5: Write `README.md`** for the web owner:
  - Secrets it reads: `SUPABASE_URL`, `SUPABASE_ANON_KEY` and `RECORDING_INGEST_SECRET`. All exist already.
  - Deploy with `supabase functions deploy upload-call-recording`.
  - Confirm three ingest details:
    - Which content types and file extensions ingest accepts (it currently receives OGG from the forwarder).
    - That a reused `provider_recording_id` answers 409.
    - That `status=failed` without a file marks the call missing.
  - A curl smoke test with a Test-dealership login.
- [ ] **Step 6:** Commit `feat(server): upload-call-recording function for phone uploads (to be deployed by the web owner)`.

### Task 2: Remember the saved call for the upload

**Files:** Modify `lib/repositories/lead_repository.dart`. Test `test/saved_call_test.dart`. Use the harness from `test/call_attempt_ledger_test.dart`.

**Interfaces:**
- Produces `class SavedCall { final String attemptId, leadId, phone, outcome; final DateTime startedAt, savedAt; bool get answered; }`.
- Produces `SavedCall? LeadRepository.lastSavedCall(String leadId)`. It is in memory only and holds the last call this person saved on this lead in this session.
- `startedAt` is the Call tap time stored with the open attempt (the `|ms` part already saved by `OpenAttemptStore`). Expose it as `Future<(String, DateTime)?> OpenAttemptStore.getWithTime(userId, leadId)`.

- [ ] **Step 1: Failing tests:**
  - After `startCall` and then `logCall('Interested', …)`: `lastSavedCall('L')` has the same attempt id, `startedAt` within 1 s of the tap, and `answered == true`.
  - With `Busy`: `answered == false`.
  - With no Call tap: `startedAt == savedAt`. The finder then searches back 15 min (Task 3).
- [ ] **Step 2:** Run the tests. Expected: FAIL.
- [ ] **Step 3:** Implement. `answered` = the outcome is not in {Not Answered, Busy, Switched Off, Wrong Number}.
- [ ] **Step 4:** Run `flutter test`. Expected: all pass.
- [ ] **Step 5:** Commit.

### Task 3: Find the phone's call recording (Android)

**Files:**
- `CallRecordingsChannel.kt`, registered in `MainActivity.kt`.
- Manifest permissions.
- `lib/features/recordings/upload/phone_audio.dart`.
- `pubspec.yaml` (`permission_handler`).
- Test: `test/phone_audio_test.dart`.

**Interfaces:**
- **Channel** `com.brandvaro.app/call_recordings`:
  - `find({fromMs, toMs})` → `List<Map>` with keys `uri, name, relativePath, sizeBytes, durationMs, addedMs`, from `MediaStore.Audio.Media` where `DATE_ADDED` is between from and to.
  - `copyToCache({uri})` → an absolute path in the app cache dir.
- **`class PhoneAudio`** has those fields plus `bool get looksLikeCallRecording`. That is true when the path or name contains `call`, `record` or `recorder` (case-insensitive), and false for paths containing `whatsapp`, `telegram`, `music` or `download`.
- **`class RecordingFinder`:**
  - `Future<bool> ensurePermission()`
  - `Future<List<PhoneAudio>> near(SavedCall call)`: searches from `startedAt − 2 min` (or `savedAt − 15 min` with no tap) to `savedAt + 10 min`.
  - `Future<List<PhoneAudio>> recent(Duration back)`: the manual "Choose another" list, last 24 h.
  - `Future<String> copy(PhoneAudio a)`
- **`List<PhoneAudio> rankCandidates(List<PhoneAudio> all, SavedCall call)`** is a pure function:
  - Drop: not `looksLikeCallRecording`, `durationMs < 3000`, `sizeBytes > 50 MB`, `addedMs < startedAt − 2 min`.
  - Order: the name contains the last 6 digits of the lead phone first, then the closest `addedMs` after `startedAt`.

- [ ] **Step 1: Failing tests:**
  - **Ranking:**
    - A file named `Call recording Ravi_+919876543210_…m4a` ranks above a closer file without the number.
    - A WhatsApp `.opus` voice note is dropped.
    - A 2-second file is dropped.
    - A recording from before the Call tap (the previous call) is dropped.
    - A 60 MB file is dropped.
  - **Channel:** the wrapper sends `fromMs`/`toMs` for `near` as stated, and maps the map keys. Use `TestDefaultBinaryMessengerBinding` to mock the channel.
  - **Permission denied:** `near` returns an empty list and `permissionDenied` is set.
- [ ] **Step 2:** Run the tests. Expected: FAIL.
- [ ] **Step 3: Implement the Dart side, then the Kotlin side.**
  - `ContentResolver.query` with a projection for the six fields.
  - `copyToCache` streams `openInputStream(uri)` into `cacheDir/recordings/<random>.<ext>`.
  - Errors return a `PlatformException` with code `not_found` or `io`.
  - Manifest: `READ_MEDIA_AUDIO`, plus `READ_EXTERNAL_STORAGE` with `android:maxSdkVersion="32"`.
- [ ] **Step 4:** Run `flutter test` and `flutter build apk --debug`. Expected: pass, and the build succeeds.
- [ ] **Step 5:** Commit.

### Task 4: Persistent upload queue

**Files:** `lib/features/recordings/upload/upload_queue.dart`. Modify `auth_repository.dart` (sign-out clears it) and `main.dart` (start and resume trigger `process()`). Test: `test/upload_queue_test.dart`.

**Interfaces:**
- **`class UploadJob`** carries `userId, attemptId, kind ('upload'|'skip'), path?, sha256?, sizeBytes?, durationSeconds?, createdAt, attempts, nextAt, lastError?`, with JSON round-trip.
- **`RecordingUploader`** (HTTP) has `Future<int> send(UploadJob job, String accessToken)`, returning the HTTP status, or 0 on a network error.
- **`RecordingUploadQueue(uploader, {now, tokenOf})`:**
  - `Future<void> add(UploadJob)`
  - `Future<void> process()`
  - `Stream<Map<String, UploadState>> get states`, where `UploadState` is one of `queued | uploading | done | failed(message)`
  - `Future<void> clearAll()`, which also deletes cached files
  - Jobs are kept in `shared_preferences` key `recording_uploads`.
- **Steps per answer:**

| Answer | What the queue does |
|---|---|
| 200 | Done; delete the cached file. |
| 409 | Done, with the message "This call already has a recording, or this file is attached to another call." Delete the file. |
| 404, 0, 429, 5xx | Retry with backoff `min(30 min, 1 min × 2^attempts)`. |
| 401 | Wait (retry when signed in). |
| 400, 403, 410, 413 | Failed, with a readable message; delete the file. |
| Any, after 48 h from `createdAt` | Failed: "Upload gave up after 48 hours." |

- `sha256` is computed on the phone from the cached file (`package:crypto`, already a transitive dependency; add it if the lint asks).
- Only jobs whose `userId` matches the signed-in person are sent.

- [ ] **Step 1: Failing tests** (fake uploader and clock):
  - Each row of the table above.
  - Jobs survive a new queue instance.
  - A job of user A is not sent while B is signed in.
  - `clearAll` deletes the queued cached files (use a temp dir).
  - A file over 50 MB is refused at `add` with "This recording is larger than 50 MB."
  - Two `process()` calls at the same time send each job once.
- [ ] **Step 2:** Run the tests. Expected: FAIL.
- [ ] **Step 3: Implement.** `RecordingUploader` uses `http.MultipartRequest` to `${SupabaseConfig.url}/functions/v1/upload-call-recording`, with `Authorization: Bearer` and `apikey: SupabaseConfig.publishableKey`. Add a test that `ApiLogClient` hides this function's request body.
- [ ] **Step 4:** Run `flutter test`. Expected: all pass.
- [ ] **Step 5:** Commit.

### Task 5: Confirm-and-upload sheet after an answered call

**Files:** `attach_recording_sheet.dart`. Modify `lib/features/lead_detail/sheets.dart` (after a successful answered save, on Android, open the sheet) and the More tab (a "Recording uploads" row while jobs are pending or failed). Test: `test/attach_recording_sheet_test.dart`.

**Interfaces:** `Future<void> showAttachRecording(BuildContext, {required SavedCall call, required RecordingFinder finder, required RecordingUploadQueue queue})`.

- [ ] **Step 1: Failing widget tests** (fake finder and queue):
  - The sheet shows the consent text: "The phone's recording of this call will be uploaded to the CRM. Only managers in your dealership can play it." (placeholder wording; owner approval pending).
  - It shows the best candidate's time (IST) and length, with **Upload**, **Choose another** and **Skip**.
  - **Upload** copies the file, then queues an `upload` job for the call's attempt id, and the sheet closes with "Uploading the recording…".
  - **Choose another** lists `recent(24 h)` call recordings; picking one uploads that one.
  - **Skip** queues a `skip` job.
  - No candidates: "No call recording found on this phone. Is call recording turned on in your Phone app?", with **Choose another** and **Skip**.
  - Permission denied: an explanation plus **Allow access**, and Skip still works.
  - The sheet never opens for an unanswered outcome, on iOS (`defaultTargetPlatform`), or when the server function is unavailable (Task 6 flag false).
- [ ] **Step 2:** Run the tests. Expected: FAIL.
- [ ] **Step 3:** Implement. The More row "Recording uploads (n)" lists failed jobs with Retry.
- [ ] **Step 4:** Run `flutter test` and `flutter analyze`. Expected: clean.
- [ ] **Step 5:** Commit.

### Task 6: Switched off until the server function is live

**Files:** `upload_queue.dart` (or a small `upload_availability.dart`). Test in `test/upload_queue_test.dart`.

**Interfaces:** `Future<bool> phoneUploadAvailable()` sends `OPTIONS /functions/v1/upload-call-recording` and caches the answer for 1 h. A 2xx or 204 means available. 404 means not deployed, and the sheet is not offered.

- [ ] **Step 1: Failing tests:**
  - A 404 answer means the sheet is not offered.
  - A 204 answer means it is offered.
  - A network error means it is not offered and is asked again on the next call.
- [ ] **Steps 2–5:** Run the tests (expected FAIL), implement, run them again (expected PASS), then commit.

### Task 7: Live checks (with the first plan's Task 8) and docs

- [ ] **Step 1:** `flutter analyze && flutter test && node --test server/upload-call-recording/logic.test.ts`. Expected: everything is clean and passes.
- [ ] **Step 2:** The first plan's Task 8 checks (ledger +1 per call, role access, playback). Run them after the user has run `tool/probe_recordings.dart`; reconcile `call_recording.dart` with `docs/contracts/call-recordings.md`.
- [ ] **Step 3: Live phone upload.** This needs the function deployed by the web owner, and a physical Android phone with built-in call recording turned on.
  1. Call the test lead "AppTest Owner Two" from the app.
  2. Save "Interested".
  3. Confirm the found file.
  4. Expected: the Call Recordings list shows the call as "Available" and it plays.
  5. Repeat with Skip. Expected: "Missing".
  6. Repeat with airplane mode during the upload. Expected: it uploads after the network returns.
- [ ] **Step 4:** Update `docs/release.md`. Commit.

---

## Not in this plan

- iPhone: apps cannot read call recordings.
- Background upload while the app is closed (WorkManager): uploads continue on the next app open.
- The consent wording and retention period: owner decisions.
- LiveKit app-to-app calls: a later phase, as decided.
