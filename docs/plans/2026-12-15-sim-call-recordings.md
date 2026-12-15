# SIM call recordings: build plan (revised with Lovable's Update 02)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task by task. Steps use checkbox (`- [ ]`) syntax.

**Goal:** a staff member calls a customer from their own SIM, as today, and the phone's built-in recorder records the call. After the result is saved, the app uploads that recording to the CRM's own `upload-call-recording`, and managers play it on Call Recordings (web and app). Done means it works on real staff phones at the Test dealership, then in a pilot.

**Inputs:**
- The user's decision on 15 Dec 2026: SIM recording upload is the main feature, and App call stays switched off.
- Lovable's "Flutter plan Update 02" (PDF plus `brandvaro_flutter_update02.patch`, made against `main` at afc375a). Both were read as data, not run.
- `docs/lovable/BACKEND-CONTRACT.md`.

This replaces the first version of this plan, written earlier on 15 Dec. Lovable's answers changed Task 1: we no longer deploy our own server function.

---

## 1. What Lovable's Update 02 tells us

| Their point | Checked against our code | Verdict |
|---|---|---|
| `upload-call-recording` on the server is the CRM's own. Don't deploy `server/upload-call-recording/` | The server answers as described (OPTIONS 200, POST without login 401) | **Accept.** Delete our folder (Task 1) |
| The app sends the file with no audio label, so the CRM answers 400 on every upload | True: `MultipartFile.fromPath` with no `contentType` is sent as `application/octet-stream` | **Accept. A real bug:** no upload could ever succeed |
| "The phone's only copy is then deleted" | Not quite: the app deletes its own cache copy, and the phone's recording stays. But with no way to attach later, the call loses its recording | Fixed by the label, and by Task 4 (add it later) |
| Limit is 25 MB, not 50 MB | Our limit came from the call server's ingest | **Accept** |
| AMR and 3GP are not accepted | Some older phone recorders save AMR | **Accept;** tell staff at once (Task 1) and in Check this phone (Task 3) |
| CRM fields: `call_attempt_id`, `duration_seconds`, `file`; `kind` and `sha256` ignored; no "skip" | We send `kind` and `sha256`, and send a "skip" request with no file | **Accept, and go further:** send only the three fields, and send nothing on Skip. The patch keeps sending skips and quietly ignores the 400 |
| Stored once per call as `phone:<attempt_id>`; the same upload again answers 200 duplicate | We treat 200 as done | Fine |
| *(Not in their plan)* The CRM no longer stops **the same file attached to two different calls** | Our server package used the file's hash to refuse this; the CRM keys by attempt only | **New app-side guard** (Task 2) |
| 409 `retry:true` means "result not saved yet" | The app reads 409 as final and never reads the body | **Retry on `retry:true`** (Task 1) |
| Summary total is `recordings_failed_or_missing` | We didn't know that name, so the card would show 0 | **Accept** |
| `http_parser` as a direct dependency (4.1.2, already in the lock file) | Needed for the label | **Accept** |
| App call matches `livekit-call` field for field; customer identity is `customer-<lead_id>` | Matches our contract section 1.5 | Confirmed; nothing to build |
| Staff can read their own `call_attempts` (RLS) | Needed by Task 4 | Confirmed |
| Database changes: none. Web changes: none | — | Nothing for the owner to approve |

**The patch:**
- It applies cleanly to our code (`git apply --check` passes).
- Lovable ran it with Flutter 3.50.3; we use 3.47.8, so our own test run decides.
- We take its label detector (`audioContentType`), the 25 MB limit, the summary key, the dependency and its tests. We rebuild the rest with the changes above, rather than applying it as is.

## 2. Still open (not for this build)

- **Owner:**
  - consent wording (placeholder in the app);
  - what customers are told (India's DPDP Act 2023; check with a lawyer);
  - how long recordings are kept;
  - which phones staff use for work calls;
  - pilot staff.
- **Phones using the Google Phone app** (Pixel, Motorola, Nokia, most Xiaomi/Redmi/POCO and newer OnePlus phones sold in India) keep call recordings private. Nothing can be attached on them. Samsung, Vivo, Oppo and Realme phones with their own Phone app work.
- **App call:** stays switched off, and branch `feat/app-call-background` stays parked.

---

## Global constraints

- No migrations, RLS changes, web changes or deploys. Nothing in this plan needs any.
- The app never edits or deletes the phone's own recordings. It deletes only its own cache copies.
- The upload goes to the CRM's `upload-call-recording`: POST multipart, staff session, fields `call_attempt_id`, `duration_seconds` (optional, 0–86400) and `file`. The file is at most **25 MB**, labelled with one of `audio/mp4`, `audio/x-m4a`, `audio/aac`, `audio/mpeg`, `audio/mp3`, `audio/ogg`, `audio/webm`, `audio/wav`, `audio/x-wav`, and its first bytes must match.
- Answers:
  - 201 saved; 200 duplicate (done);
  - 400 refused (final);
  - 401 sign in;
  - 404 not found yet (retry);
  - 409 final, unless the body has `retry:true`;
  - 503 retry.
- Android only. `APP_CALLS` stays unset in every build this plan ships.
- Live tests use only the Test dealership and its "AppTest …" leads.

## Review focus

1. **A file the CRM can't store** (AMR, 3GP, not audio, over 25 MB) is refused when staff tap Upload, with the exact message. It never becomes a failed job later.
2. **The same recording for a second call** is refused on the phone, including after an app restart.
3. **Skip sends nothing.** The call then shows "Missing" on the web by itself.
4. **"Look again" and "Add recording later"** never offer a file from before that call's Call tap, or for a call older than 48 h or one that already has a recording.
5. **A release build** contains no App call permissions, and uploads still work in it.

---

### Task 1: Uploads match the CRM's function

**Files:**
- Modify: `lib/features/recordings/upload/upload_queue.dart`, `phone_audio.dart`, `attach_recording_sheet.dart`, `upload_availability.dart` (comment only)
- Modify: `lib/models/call_recording.dart`
- Modify: `pubspec.yaml`, `pubspec.lock`
- Delete: `server/upload-call-recording/` (all four files), and its mention in `docs/lovable/BACKEND-CONTRACT.md` and `docs/release.md`
- Test: `test/upload_queue_test.dart`, `test/phone_audio_test.dart`, `test/recordings_models_test.dart`, `test/attach_recording_sheet_test.dart`

**Interfaces:**
- `String? audioContentType(List<int> head, String name)`: from the patch, unchanged; null means the CRM can't store it.
- `Future<String?> recordingFormatProblem(String path)`: returns null when the file is fine. Otherwise it returns `'This recording is in a format the CRM can't store (AMR or 3GP). Set your phone's call recorder to M4A or MP3 if it has that option.'`, or `'This recording is larger than 25 MB.'`.
- `const maxRecordingBytes = 25 * 1024 * 1024`.
- `RecordingUploadQueue.addSkip` is removed. Skip closes the sheet and sends nothing.

- [ ] **Step 1: failing tests**
  - The patch's tests: label m4a/ogg/wav/mp3/aac/webm; AMR, 3GP and short files give null; the file part is labelled `audio/mp4`; nothing is sent for AMR; the summary key `recordings_failed_or_missing` is read; the 25 MB limits.
  - `'only call_attempt_id, duration_seconds and file are sent'`: no `kind`, no `sha256`.
  - `'Upload with an AMR recording shows the format message in the sheet and queues nothing'`.
  - `'Skip sends nothing and closes the sheet'`.
  - `'409 with retry:true is tried again; 409 without it is final'`.
- [ ] **Step 2:** run `flutter test` on those files. Expected: the new tests FAIL.
- [ ] **Step 3: implement:**
  - the label and the 25 MB limit (from the patch);
  - the format check in the sheet before queueing; keep the send-time check as a guard;
  - remove the skip job (and old skip jobs still stored on a phone are dropped on load);
  - send three fields only;
  - read the 409 body for `retry`;
  - the summary key;
  - `http_parser: ^4.1.2`.
- [ ] **Step 4:** delete `server/upload-call-recording/`. Update the contract (section 1: "the CRM's own function; contract as in Lovable Update 02") and the release notes.
- [ ] **Step 5:** `flutter analyze` is clean and the full `flutter test` passes. Commit: `fix(recordings): uploads match the CRM's upload-call-recording`.

### Task 2: The same recording can't be attached to two calls

**Files:** `lib/features/recordings/upload/upload_queue.dart` (or a small `uploaded_files.dart`), `attach_recording_sheet.dart`; test `test/upload_queue_test.dart`.

**Interfaces:**
- The queue keeps the hash of every file this person uploaded successfully, with its attempt id, for 7 days, in shared preferences under the person's user id. It is cleared on sign-out with the jobs.
- `addUpload(attemptId, path)` throws `AppException('This recording is already attached to another call.')` when the hash belongs to another attempt. The same attempt is allowed (resending).

- [ ] **Step 1:** failing tests:
  - a second call with the same file is refused, also with a new queue object (an app restart);
  - the same call again is allowed;
  - another person's history doesn't count;
  - an entry older than 7 days is forgotten.
- [ ] **Step 2:** run; FAIL. Implement; PASS. Full suite passes. Commit: `feat(recordings): refuse one recording for two calls`.

### Task 3: "Check this phone" (Settings)

**Files:**
- `CallRecordingsChannel.kt`: method `phoneInfo` returns `{dialer, maker}` (TelecomManager default dialer; needs no permission).
- New: `lib/features/recordings/upload/phone_check.dart` and `phone_check_page.dart`.
- `settings_page.dart`: row "Check call recording on this phone" (Android only).
- Test: `test/phone_check_test.dart`.

**Interfaces:**
- `enum PhoneCheck { works, wrongFormat, noRecordingsYet, googleDialer, noAccess }`
- `PhoneCheckResult { verdict, recentRecordings, dialer }`
- Rules, first match wins:
  1. Dialer `com.google.android.dialer` → `googleDialer`.
  2. Audio access refused → `noAccess`.
  3. The newest call recording from the last 7 days has no `audioContentType` → `wrongFormat`.
  4. At least one call recording → `works`.
  5. Otherwise → `noRecordingsYet`.

**Texts (exact):**
- works: "Call recordings on this phone can be attached. Found {n} in the last 7 days."
- wrongFormat: "This phone saves call recordings as AMR or 3GP, which the CRM can't store. If your Phone app's recording settings have M4A or MP3, choose it, make a test call, then check again."
- noRecordingsYet: "No call recordings found yet. Turn on automatic call recording in your Phone app (Settings → Record calls → all calls), make one test call, then check again."
- googleDialer: "This phone uses the Google Phone app, which keeps call recordings private. They can't be attached from this phone. Ask your manager about a work phone."
- noAccess: "The app needs access to audio files to find call recordings." with "Allow access".

- [ ] **Step 1:** failing tests for each verdict, and "Google Phone app wins even when audio files exist". The page shows each exact text, and "Check again" runs the check again.
- [ ] **Step 2:** implement; PASS.
- [ ] **Step 3:** the Kotlin `phoneInfo`; `flutter build apk --debug` succeeds.
- [ ] **Step 4:** the attach sheet's "nothing found" state shows the Google Phone app text on such phones. Test it.
- [ ] **Step 5:** full suite passes. Commit: `feat(recordings): check this phone`.

### Task 4: A second chance to attach

**Files:**
- `attach_recording_sheet.dart`: "Look again" when nothing is found or after an error.
- `lead_repository.dart`: `Future<List<AttachableCall>> attachableCalls(String leadId)`.
- The lead's call history (`lib/features/lead_detail/`): "Add recording" opens the sheet for that attempt.
- Tests: `test/attach_recording_sheet_test.dart`, `test/attachable_calls_test.dart`.

**Interfaces:**
- `AttachableCall { attemptId, startedAt, savedAt, outcome }` becomes the `SavedCall` the sheet uses, so the same ranking applies: files from the Call tap onward.
- `attachableCalls`:
  - **includes** this person's own submitted attempts on the lead, saved in the last 48 h, with an answered outcome (not Not Answered, Busy, Switched Off or Wrong Number), and with no recording, or one marked missing or failed;
  - **leaves out** any attempt with a recording upload still in the queue.

- [ ] **Step 1:** failing tests:
  - "Look again" finds a file that appeared after the first search;
  - `attachableCalls` leaves out: older than 48 h, not answered, already has a recording, someone else's attempt, and an upload in the queue;
  - "Add recording" shows only on attachable calls;
  - a 409 on a later attach shows "This call already has a recording." and removes the button.
- [ ] **Step 2:** implement; PASS. Full suite passes. Commit: `feat(recordings): look again and add a recording later`.

### Task 5: Keep App call out of release builds

**Files:**
- New: `android/app/src/release/AndroidManifest.xml`, using `tools:node="remove"` for `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS`, `CHANGE_NETWORK_STATE`, `BLUETOOTH_CONNECT`, and (if that branch is merged later) `BLUETOOTH`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MICROPHONE` and the `CallMicService`.
- `docs/release.md`: how to put them back when App call ships.

- [ ] **Step 1:** build a release APK and list its permissions (`aapt2 dump permissions`). Expected: `RECORD_AUDIO` is listed.
- [ ] **Step 2:** add the release manifest and build again. Expected: none of those permissions; `READ_MEDIA_AUDIO` and `INTERNET` still listed.
- [ ] **Step 3:** a debug build still lists `RECORD_AUDIO`.
- [ ] **Step 4:** the release build runs on the emulator: App call is hidden, and the attach sheet opens after an answered save.
- [ ] **Step 5:** commit: `build(android): leave App call permissions out of release builds`.

### Task 6: Final review, report, handover

- [ ] **Step 1:** a fresh reviewer checks the whole branch against this plan and the review focus. Critical and important findings are fixed test-first.
- [ ] **Step 2:** write change report 3 (`docs/updates/2026-12-15-sim-recordings.md` + PDF in Downloads) for Lovable. It covers:
  - what was taken from their patch and what was changed, and why;
  - the same-file gap (ask whether the CRM wants to check it too);
  - no database changes.
- [ ] **Step 3:** update `docs/lovable/BACKEND-CONTRACT.md` with their answers (field names, the upload contract, the 409 meanings).

### Task 7: Prove it live (needs you, Lovable and real phones)

- [ ] **Step 1, you, emulator:** sign in as owner and run `dart run tool/probe_recordings.dart`; then as a telecaller.
- [ ] **Step 2, you, a supported Android phone (Lovable's section 7):**
  1. Check this phone says it works.
  2. Call a Test lead by SIM with the recorder on, save an answered result, upload. The call shows Available on the web and plays for a Test manager or owner.
  3. Set the recorder to AMR, if the phone allows it: the format message appears and nothing is sent.
  4. Try the same recording for a second call: refused.
  5. Skip on one call: it shows Missing on the web.
  6. In-app "Failed or missing" equals the web's figure for the same dates.
- [ ] **Step 3, phone matrix:**

| Phone (dialer) | Expected |
|---|---|
| Samsung (Samsung Phone) | Works |
| Vivo, Oppo or Realme (own dialer) | Works |
| Any Google Phone app phone | "Can't be attached from this phone" |

  Also: kill the app mid-upload (it resumes); airplane mode (it waits, then sends); sign out with an upload waiting (warning, then deleted).
- [ ] **Step 4:** add the results to change report 3.

### Task 8: Pilot, then everyone (owner)

- [ ] **Setup for 2–3 telecallers on supported phones:**
  - auto-record on;
  - Check this phone says it works;
  - consent wording approved;
  - customer script line agreed.
- [ ] **One week:** the share of answered calls with an Available recording (target ≥ 80% on supported phones); wrong files attached (target 0); uploads stuck in the queue.
- [ ] **Then:**
  - a Play Store release;
  - data safety: "Audio files: read to attach call recordings that staff confirm; uploaded to the dealership's CRM";
  - no microphone declaration, because of Task 5.

---

## Order and who does what

| # | Work | Who | Needs |
|---|---|---|---|
| 1 | Tasks 1–6 (about 2–3 days) | Claude | Nothing; can start now |
| 2 | Owner decisions (section 2) | Owner | — |
| 3 | Probe with owner + telecaller logins | You | — |
| 4 | Phone tests (Task 7) | You + staff phones | 1, 3 |
| 5 | Pilot, then rollout (Task 8) | Owner + staff | 2, 4 |

Lovable has nothing new to build for this plan. Change report 3 asks one question only (the same-file check on the CRM side).
