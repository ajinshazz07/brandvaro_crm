# SIM call recordings: finish, prove and roll out

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task by task. Steps use checkbox (`- [ ]`) syntax.

**Goal:** a staff member calls a customer from their own SIM, as today; the phone's built-in call recorder records it; after the result is saved, the app attaches that recording to the call. Managers play it on Call Recordings (web and app). Done means it works on real staff phones at the Test dealership, then in a pilot.

**Decision (user, 15 Dec 2026):** this is the main recording feature. App call (LiveKit) stays switched off (`APP_CALLS` unset) until a call server and a customer join path exist. Branch `feat/app-call-background` stays unmerged until then.

**Architecture:** most of it is already built and on `main` (Update 1, plan `2026-12-14-phone-recording-upload.md`):
- **Phone:** the Android channel reads the phone's audio files (read only, never changes or deletes them) and ranks the likely recording. A confirm sheet shows it, and a persistent queue uploads it with retries.
- **Server:** `upload-call-recording` checks the staff login and the call attempt, then passes the file to the existing `ingest-call-recording` with the server-side secret. The package is in `server/upload-call-recording/`; Lovable deploys it.
- **Playback and lists:** Call Recordings screen, dashboard cards, one ledger row per call. Already built.

**Tech stack:** Flutter/Dart, Kotlin (MethodChannel, MediaStore, TelecomManager), TypeScript Edge Function (tests with `node --test`).

**Spec:**
- The user's decisions of 14 and 15 Dec 2026.
- `docs/lovable/BACKEND-CONTRACT.md` (contract with Lovable).
- `docs/plans/2026-12-14-phone-recording-upload.md` (the built design and its ingest contract).

---

## 1. Where things stand

| Part | State |
|---|---|
| Call → result form → one ledger row per call | Built, tested, live on the release build |
| Find, confirm and upload the recording (Android) | Built and unit-tested; **never run against the real server** |
| Upload queue (survives restarts; per person; cleared on sign-out) | Built and tested |
| Call Recordings screen, playback, dashboard cards | Built; no recording exists yet to play |
| Server function `upload-call-recording` | Package written here. **A different function with this name is already on the server**, of unknown origin |
| Consent wording | Placeholder; the owner has not approved it |
| Real phones | Not tested |

## 2. Problems found while planning (fixed by this plan)

1. **The app's on-switch trusts the wrong function.**
   - The app switches the upload offer on when `OPTIONS upload-call-recording` answers anything but 404.
   - The unknown function answers 200, so a build from `main` would already offer uploads and send them to code we don't know.
   - Fix (Task 1): the app turns uploads on only when the function names itself as ours, with a header; Lovable's deploy adds it.
2. **Phones using the Google Phone app keep call recordings private.**
   - The Google Phone app (Pixel, Motorola, Nokia, most Xiaomi/Redmi/POCO and newer OnePlus phones sold in India) saves call recordings inside its own app. Other apps cannot read them, so on these phones nothing can be attached.
   - **This corrects my earlier statement** that Pixels in India would work.
   - Phones with their own Phone app save readable files: Samsung (One UI), Vivo (Funtouch/OriginOS), Oppo and Realme (ColorOS/Realme UI), older Xiaomi MIUI and OnePlus OxygenOS 11 or earlier.
   - Fix (Task 2): a "Check this phone" screen tells each staff member before the pilot whether their phone works.
   - Owner decision (section 4): which phones staff use for work calls.
3. **No second chance.** If the recording isn't found the moment the result is saved (the recorder was slow, or the staff member tapped Skip by mistake), it can never be attached. Fix (Task 3): "Look again" in the sheet, and "Add recording" on the lead's recent calls for 48 hours.
4. **The release build carries App call's microphone permission.** Play would ask for an audio-recording declaration for a feature that is switched off. Fix (Task 4): App call's permissions leave release builds until App call is switched on.

## 3. What Lovable (backend) must do

**No database changes.** If any turn out to be needed, they need the owner's approval first, one at a time.

1. **Say what the existing `upload-call-recording` on the server is.** Then either:
   - replace it with our package `server/upload-call-recording/` (preferred, deployed as written; Task 1 adds one header), or
   - send its exact request and answers so the app can match it.
2. **Deploy with these secrets:** `RECORDING_INGEST_SECRET` (the same value `ingest-call-recording` checks), and the usual `SUPABASE_URL` and `SUPABASE_ANON_KEY`. The secret is never sent to the app.
3. **Confirm `ingest-call-recording`:**
   - It answers 409 when the attempt already has a recording, or when the same file (`provider_recording_id`) is already used.
   - It answers 404 for an attempt not saved yet.
   - It accepts `status=failed`, which the app sends when staff skip.
   - It accepts uploads up to 48 h after the call.
4. **Confirm:**
   - staff can read their own `call_attempts` (RLS), which the server function relies on;
   - who can play a recording (owner and managers? the telecaller who made the call?) and how long recordings are kept.
5. **Run the checks** in Task 5 step 2 together with us.

## 4. What the owner must decide

| Decision | Why it matters | Suggestion |
|---|---|---|
| Consent wording shown to staff before upload | Shown on every upload sheet; placeholder now | "This call's recording from your phone will be uploaded to the CRM. Managers in your dealership can play it." |
| What customers are told | Customers' voices are personal data (India's DPDP Act 2023) | Staff say at the start: "This call may be recorded for quality." Confirm with a lawyer |
| Which phones staff use for work calls | Google Phone app phones cannot share recordings | Samsung or Vivo/Oppo/Realme for work calls; or the dealership buys a few |
| Turn on auto-record in each phone's Phone app | Without it there is nothing to attach | Do it during pilot setup (Task 5 checklist) |
| Retention period | Storage cost and privacy | 90 days, then delete |
| Pilot staff | Who tests first | 2–3 telecallers on supported phones, one week |

---

## Global constraints

- No migrations, RLS changes or deploys from this repo to the shared backend. Server code is a package for Lovable.
- The app never holds `RECORDING_INGEST_SECRET`, the service-role key or LiveKit keys, and never logs them.
- The app never edits or deletes the phone's own recordings.
- Android only. iPhones cannot read call recordings: iOS shows nothing new.
- Live tests use only the Test dealership and its test leads ("AppTest …").
- `APP_CALLS` stays unset in every build this plan ships.

## Review focus

1. **A foreign or old server function** must never switch uploads on: the header is required, and only the exact value counts.
2. **A Google Phone app phone** says plainly that recordings can't be shared and never shows an empty, confusing sheet.
3. **"Look again" or a later "Add recording"** must never attach a file that is already attached to another call, or one older than this call's Call tap (the same ranking rules as the first sheet).
4. **A release build** must not contain `RECORD_AUDIO`, the foreground-service permissions or the LiveKit service, while debug builds with `APP_CALLS=true` still can.
5. **An attempt older than 48 h, or one that already has a recording,** shows no "Add recording" button.

---

### Task 1: Uploads switch on only for our server function

**Files:**
- Modify: `server/upload-call-recording/index.ts`, `server/upload-call-recording/logic.ts`, `server/upload-call-recording/logic.test.ts`, `server/upload-call-recording/README.md`
- Modify: `lib/features/recordings/upload/upload_availability.dart`
- Test: `test/upload_availability_test.dart`

**Interfaces:**
- Server: every answer, including the OPTIONS check, carries the header `x-brandvaro-upload: 1`; `logic.ts` exports `UPLOAD_MARKER = '1'`.
- App: `UploadAvailability.available()` is true only for a non-5xx answer whose header `x-brandvaro-upload` equals `1`. A 404, a missing header or any other value means false, cached for 1 h. 5xx and network errors are not cached.

- [ ] **Step 1: failing app tests** in `test/upload_availability_test.dart`:
  - `'a function that does not name itself as ours keeps uploads off'`: OPTIONS 200, no header → false;
  - `'our function switches uploads on'`: 204 with `x-brandvaro-upload: 1` → true;
  - `'a different marker keeps uploads off'`: header `2` → false;
  - the existing 404 / 5xx / offline tests stay.
- [ ] **Step 2:** run `flutter test test/upload_availability_test.dart`. Expected: the first test FAILS (today any 200 counts).
- [ ] **Step 3:** implement the header check in `upload_availability.dart`.
- [ ] **Step 4: failing server test** in `logic.test.ts`: `'every answer names the function'`. The helper that builds answers adds `x-brandvaro-upload: 1`. Run `node --test server/upload-call-recording/` and see it fail; add the header in `logic.ts`/`index.ts` (OPTIONS too); run again: PASS.
- [ ] **Step 5:** README: "The app turns uploads on only when it sees `x-brandvaro-upload: 1`; keep it when changing the function."
- [ ] **Step 6:** `flutter test` and `node --test server/upload-call-recording/` both pass. Commit: `fix(recordings): turn uploads on only for our server function`.

### Task 2: "Check this phone" (Settings)

**Files:**
- Modify: `android/app/src/main/kotlin/com/brandvaro/app/CallRecordingsChannel.kt`: new method `phoneInfo` → `{dialer: <default dialer package or "">, maker: Build.MANUFACTURER}` (TelecomManager.defaultDialerPackage; no permission needed).
- Create: `lib/features/recordings/upload/phone_check.dart`: `PhoneCheckResult` and `Future<PhoneCheckResult> checkPhone(RecordingFinder finder)`.
- Create: `lib/features/recordings/upload/phone_check_page.dart`
- Modify: `lib/features/settings/settings_page.dart`: row "Check call recording on this phone" (Android only).
- Test: `test/phone_check_test.dart`

**Interfaces:**
- `enum PhoneCheck { works, noRecordingsYet, googleDialer, noAccess }`
- `class PhoneCheckResult { final PhoneCheck verdict; final int recentRecordings; final String dialer; }`
- `checkPhone`:
  - dialer `com.google.android.dialer` → `googleDialer` (even if other audio exists);
  - audio access refused → `noAccess`;
  - at least one `looksLikeCallRecording` file in the last 7 days → `works`;
  - otherwise → `noRecordingsYet`.

**Page texts (exact):**
- works: "Call recordings on this phone can be attached. Found {n} in the last 7 days."
- noRecordingsYet: "No call recordings found yet. Turn on automatic call recording in your Phone app (Settings → Record calls → all calls), make one test call, then check again."
- googleDialer: "This phone uses the Google Phone app, which keeps call recordings private. They can't be attached from this phone. Ask your manager about a work phone."
- noAccess: "The app needs access to audio files to find call recordings." with an "Allow access" button.

- [ ] **Step 1:** failing tests for all four verdicts in `test/phone_check_test.dart` (fake finder and channel), plus `'Google Phone app wins even when audio files exist'`.
- [ ] **Step 2:** run; FAIL (no `checkPhone`). Implement; run; PASS.
- [ ] **Step 3:** page widget test: each verdict shows its exact text; "Check again" runs the check again.
- [ ] **Step 4:** the Kotlin `phoneInfo` method; `flutter build apk --debug` succeeds.
- [ ] **Step 5:** the attach sheet's empty state uses the Google Phone app text when the check says `googleDialer`; test it.
- [ ] **Step 6:** `flutter test` passes. Commit: `feat(recordings): check this phone`.

### Task 3: A second chance to attach

**Files:**
- Modify: `lib/features/recordings/upload/attach_recording_sheet.dart`: a "Look again" button when nothing is found or after an error; it runs the same search again.
- Modify: `lib/repositories/lead_repository.dart`: `Future<List<AttachableCall>> attachableCalls(String leadId)`: this person's own submitted attempts on the lead, from the last 48 h, answered outcomes only, with no recording yet (read with the person's own login, as RLS allows).
- Modify: the lead's call history list (`lib/features/lead_detail/`): an "Add recording" button on each attachable call opens the attach sheet for that attempt.
- Test: `test/attach_recording_sheet_test.dart`, `test/attachable_calls_test.dart`

**Interfaces:**
- `class AttachableCall { final String attemptId; final DateTime startedAt, savedAt; final String outcome; }` maps to the `SavedCall` the sheet already takes (same ranking: files from the Call tap onward).

- [ ] **Step 1: failing tests:**
  - "Look again" finds a file that appeared after the first search;
  - `attachableCalls` leaves out: older than 48 h, Not Answered/Busy/Switched Off/Wrong Number, already has a recording (any status other than waiting or missing), and someone else's attempt;
  - the history list shows "Add recording" only on attachable calls.
- [ ] **Step 2:** run; FAIL. Implement; PASS.
- [ ] **Step 3:** a 409 answer ("already attached") on a later attach shows "This call already has a recording." and removes the button.
- [ ] **Step 4:** `flutter test` passes. Commit: `feat(recordings): look again and add a recording later`.

### Task 4: Keep App call out of release builds

**Files:**
- Create: `android/app/src/release/AndroidManifest.xml`: `tools:node="remove"` for `RECORD_AUDIO`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MICROPHONE`, `BLUETOOTH_CONNECT`, `BLUETOOTH`, `MODIFY_AUDIO_SETTINGS`, `CHANGE_NETWORK_STATE`, and the `CallMicService` service (if that branch is merged later).
- Modify: `docs/release.md`: how to build a release with App call (remove that file's entries) when the time comes.
- Test: a script check in the task, not a unit test.

- [ ] **Step 1:** build a release APK; run `aapt2 dump permissions` on it. Expected before the change: `RECORD_AUDIO` listed.
- [ ] **Step 2:** add the release manifest; build again. Expected: none of those permissions are listed; `READ_MEDIA_AUDIO` and `INTERNET` still are.
- [ ] **Step 3:** a debug build still lists `RECORD_AUDIO`.
- [ ] **Step 4:** the release build runs on the emulator; App call is hidden; phone upload still works.
- [ ] **Step 5:** commit: `build(android): leave App call permissions out of release builds`.

### Task 5: Prove it live (needs Lovable, the owner and real phones)

- [ ] **Step 1: user, emulator:** sign in with an owner login and run `dart run tool/probe_recordings.dart`; then with a telecaller login. Expected: the RPCs answer, and own attempts are readable.
- [ ] **Step 2: with Lovable, after their deploy:**
  1. OPTIONS answers with `x-brandvaro-upload: 1`.
  2. A POST without a login answers 401.
  3. Upload a test recording for a Test-dealership call: the recording becomes Available within a minute, and plays on the web and in the app.
  4. The same file for another call answers 409, and the app says "already attached to another call".
  5. Skip: the call shows "Missing".
  6. A renamed non-audio file and a file over 50 MB are refused.
- [ ] **Step 3: real phones.** For each phone: Check this phone → test call to a Test lead → save → upload → play.

| Phone (dialer) | Expected |
|---|---|
| Samsung (Samsung Phone) | Works; files in `Recordings/Call` |
| Vivo or Oppo/Realme (own dialer) | Works |
| Xiaomi with MIUI dialer, if any | Works (`MIUI/sound_recorder/call_rec`) |
| Any Google Phone app phone | "Can't be attached from this phone"; nothing uploads |

  For each phone, also check: the app killed mid-upload (it resumes); airplane mode during upload (it waits, then sends); sign out with a waiting upload (the warning, then it's deleted).
- [ ] **Step 4:** write the results in `docs/updates/2026-12-xx-sim-recordings.md` (change report 3) and its PDF.

### Task 6: Pilot and rollout

- [ ] **Setup per pilot staff member:**
  - supported phone;
  - auto-record on in the Phone app;
  - app installed, signed in;
  - "Check this phone" says it works;
  - staff told the customer script line.
- [ ] **One week with 2–3 telecallers. Watch the dashboard cards:** the share of answered calls with an Available recording (target ≥ 80% on supported phones), Missing, and uploads stuck in the queue.
- [ ] **Review with the owner:** wrong files attached (target 0), staff feedback, storage use.
- [ ] **Then everyone:**
  - a release build to the Play Store;
  - data safety: "Audio files: read to attach call recordings that staff confirm; uploaded to the dealership's CRM";
  - no microphone declaration, because of Task 4.

---

## Order and who does what

| # | Work | Who | Needs |
|---|---|---|---|
| 1 | Send this plan, Update 2 and the contract to Lovable | User | — |
| 2 | Tasks 1–4 (code, about 2 days) | Claude | Nothing; can start now |
| 3 | Answer section 3; deploy the function | Lovable | Task 1's header |
| 4 | Decisions in section 4 | Owner | — |
| 5 | Probe with owner + telecaller logins | User | — |
| 6 | Live server checks (Task 5 step 2) | User + Claude + Lovable | 3, 5 |
| 7 | Real-phone checks (Task 5 step 3) | User + staff phones | 6 |
| 8 | Pilot, then rollout (Task 6) | Owner + staff | 4, 7 |
