# Phone Upload Pilot (Update 05) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the existing SIM-call recording upload ready for one consented real-phone pilot, as Lovable's Update 05 describes, and close the four gaps between that guide and the code.

**Architecture:** No new feature and no backend change. Task 0 separates the unrelated uncommitted Exotel work from `main`. Tasks 1–2 make the upload queue follow the guide's result rules exactly. Task 3 adds a "Copy test report" that fills the guide's score sheet without secrets. Task 4 is the pilot itself, run by people, not code.

**Tech Stack:** Flutter (package `auto_lead_pro`), `http` multipart, Android method channel `com.brandvaro.app/call_recordings` (Kotlin), `package_info_plus`, `flutter_test` with `MockClient`.

**Spec:** `~/Downloads/Brandvaro_Flutter_Plan_Update05_PhoneUpload_Setup.pdf` (Lovable, 16 Dec 2026, reviewed against commit 42bdb7a).

## What the guide gets right, and what the code already does

Checked against the code on 2026-12-16. These need **no work**:

| Guide says | Code today |
|---|---|
| Audio label from leading bytes, M4A = `audio/mp4`, MP3 = `audio/mpeg` | `fileAudioType()` in `phone_audio.dart`; AMR/3GP refused on the phone |
| 25 MB limit | refused before sending (`upload_queue_test`: "a file over 25 MB…") |
| Upload only after the result is saved; 48 h window | `attach_recording_sheet.dart` only offers it after a saved answered call; `uploadWindow = 48h` |
| 409 `retry:true` → save first, then retry | mapped to 503 and retried |
| 503 / no network → keep the copy, retry with backoff | 2, 4, 8 … min, max 30 |
| Never touch the dialer's original file | `CallRecordingsChannel.kt` only reads |
| Check waiting uploads before sign-out | Settings → Sign out already warns "N call recordings haven't uploaded yet" |
| Version gate, no bypass | `app-config` check on `main` |

## The gaps this plan closes

1. **The working tree is not the commit the guide reviewed.** `main` has uncommitted Exotel cloud-call work (13 changed files plus new files). When `exotel-call` is deployed it takes over the Call button, and it lets **telecallers play recordings**. The guide says the opposite: "Telecallers/viewers cannot play recordings", and no Exotel is needed. The pilot must run on 42bdb7a behaviour.
2. **Every final 409 says "This call already has a recording."** The guide says a final 409 can also be an expired window. The person sees the wrong reason.
3. **404 is retried for 48 hours.** The guide says 404 means the own-call lookup failed, and the attempt must not change. Retrying silently for two days hides a real problem from the tester.
4. **The score sheet is filled in by hand.** Phone model, Android and dialer version, file format and size, upload status and attempt ID are all known to the app. A tester copying them by hand will make mistakes, or paste a token.

## Global Constraints

- No database, RLS, storage or server-function change. Use only `upload-call-recording`, never direct storage writes or the ingest secret.
- One recording per call; never replace one. Keep the same `call_attempt_id` from start through outcome save to upload.
- Playback roles stay: super admin, BDM, owner, area manager, manager, head telecaller. Not telecaller or viewer.
- No passwords, tokens, access keys, customer names or customer phone numbers in any report, log or evidence.
- Pilot only on the Test dealership with synthetic leads and consenting participants.
- Keep `pubspec.lock`; no dependency upgrades.

## Review Focus

- **A 409 after a send whose answer was lost, where the window has since expired.** Today that counts as "uploaded". It must count as uploaded only when the body does not say the window expired (Task 1 test `409 expired after a lost answer is a failure, not done`).
- **A 409 body that is not JSON, or JSON without a message.** This must fall back to today's text, not crash and not show `null` (Task 1 test `409 with an unreadable body keeps the old message`).
- **A 404 on the first try straight after saving** (server replica lag). One quick retry must still happen before giving up (Task 2 test `404 is tried 3 times, then fails with the attempt id`).
- **The test report on a phone where the native call fails** (an old app build, or iOS). Every field must read "unknown" rather than the copy failing (Task 3 test `report fields are unknown when the channel fails`).
- **A failed upload on the Recording uploads page.** It must show the short attempt ID the guide asks testers to send (Task 3 test `failed upload shows its attempt id`).

---

### Task 0: Put the Exotel work on its own branch (needs the user's yes)

Nothing is deleted; the work moves off `main` so the pilot build matches 42bdb7a.

- [ ] **Step 1:** Ask the user. "Move the uncommitted Exotel and telecaller-playback work to a new branch `feat/exotel-cloud-calls` and leave `main` at 42bdb7a?" Stop if they say no, and record that the pilot build includes Exotel (it stays dormant while `exotel-call` answers 404) and telecaller playback.
- [ ] **Step 2:** `git switch -c feat/exotel-cloud-calls`, `git add -A -- lib test supabase docs/privacy-policy.md docs/release.md`, then commit `wip(calls): Exotel cloud calls and telecaller playback (unreviewed, parked)`. Do not push.
- [ ] **Step 3:** `git switch main`. Expected: `git status -s` shows only `docs/plans/2026-12-16-phone-upload-pilot.md`.
- [ ] **Step 4:** `git switch -c feat/phone-upload-pilot`. Run `flutter test`. Expected: `All tests passed` (1,413 on 42bdb7a).

### Task 1: Show the server's reason on a final 409

**Files:**
- Modify: `lib/features/recordings/upload/upload_queue.dart`
- Test: `test/upload_queue_test.dart`

**Interfaces:**
- Produces: `class UploadResult { final int status; final String? message; final bool expired; const UploadResult(this.status, {this.message, this.expired = false}); }`
- Changes: `RecordingUploader.send` returns `Future<UploadResult>` (was `Future<int>`). `FakeUploader.answers` in the test becomes `List<UploadResult>`. `_answer(UploadJob, UploadResult)`.

The 409 body fields are not written in the guide. Read `message`, then `error`, as the human text. Treat the body as **expired** when `code` or `reason` is `"window_expired"`, or the text contains `48 hours` or `expired`. Ask Lovable for the exact field (see the end of this plan) and tighten this once they answer.

- [ ] **Step 1: Write the failing tests**

```dart
test('final 409 shows the server message', () async {
  up.answers.add(const UploadResult(409, message: 'Recording window closed (48 hours).', expired: true));
  // add a job, run the queue
  expect((await queue.failed()).single.lastError, 'This call is too old: recordings can be added for 48 hours after the result is saved.');
});
test('409 with an unreadable body keeps the old message', () async {
  up.answers.add(const UploadResult(409));
  expect((await queue.failed()).single.lastError, alreadyHasRecording);
});
test('409 expired after a lost answer is a failure, not done', () async {
  // first send: UploadResult(0) (no network) -> maybeSent; second: UploadResult(409, expired: true)
  expect(await queue.pending(), isEmpty);
  expect((await queue.failed()).single.lastError, contains('too old'));
});
test('HttpRecordingUploader reads message and expiry from a 409 body', () async {
  // MockClient answers 409 {"retry":false,"message":"Recording window expired"}
  expect(result.status, 409); expect(result.message, 'Recording window expired'); expect(result.expired, isTrue);
});
```

- [ ] **Step 2:** `flutter test test/upload_queue_test.dart`. Expected: FAIL (`UploadResult` not defined).
- [ ] **Step 3:** Add `UploadResult`, parse the body in `HttpRecordingUploader.send`, and change `_answer`. `409 when job.maybeSent && !r.expired` → done. `409 && r.expired` → the "too old" text above. Any other 409 → `alreadyHasRecording`. Keep `retry:true` → 503.
- [ ] **Step 4:** `flutter test`. Expected: all pass, including the existing 409 tests (lines 152, 231, 239, 272, 311, 320).
- [ ] **Step 5:** Commit `fix(uploads): final 409 shows why: expired window vs existing recording`.

### Task 2: Stop retrying 404 for 48 hours

**Files:**
- Modify: `lib/features/recordings/upload/upload_queue.dart`
- Test: `test/upload_queue_test.dart`

**Interfaces:**
- Consumes: `UploadResult` (Task 1).
- Produces: `const maxNotFoundTries = 3;`

- [ ] **Step 1: Write the failing test**

```dart
test('404 is tried 3 times, then fails with the attempt id', () async {
  up.answers.addAll(List.filled(3, const UploadResult(404)));
  // run, advance the clock by retryWait each time
  expect(up.sent.length, 3);
  expect((await queue.failed()).single.lastError,
      "The CRM couldn't find this call for your account. Send this to your manager: call ${shortId(job.attemptId)}.");
});
```

- [ ] **Step 2:** Run it. Expected: FAIL (it keeps retrying).
- [ ] **Step 3:** In `_answer`, a `case 404 when job.attempts + 1 >= maxNotFoundTries` finishes with that text. Add `String shortId(String uuid) => uuid.split('-').first;` (first 8 characters). Never change `attemptId`.
- [ ] **Step 4:** `flutter test`. Expected: all pass. The `$status: retried later` test no longer lists 404 past the third try; update its list to `[0, 429, 500, 503]`.
- [ ] **Step 5:** Commit `fix(uploads): 404 gives up after 3 tries and names the call`.

### Task 3: "Copy test report" for the pilot score sheet

**Files:**
- Modify: `android/app/src/main/kotlin/com/brandvaro/app/CallRecordingsChannel.kt` (new method `deviceInfo`)
- Create: `lib/features/recordings/upload/test_report.dart`
- Modify: `lib/features/recordings/upload/recording_uploads_page.dart` (app-bar copy button; attempt ID on failed rows)
- Test: `test/test_report_test.dart`, `test/recording_uploads_page_test.dart`

**Interfaces:**
- Native: `deviceInfo` → `{manufacturer, model, android (Build.VERSION.RELEASE), sdk (int), dialer (package), dialerVersion (versionName)}`. Read-only, no permission.
- Produces: `Future<String> buildTestReport({required RecordingFinder finder, required RecordingUploadQueue queue, required PackageInfo app, MethodChannel? channel})`

The report is plain text, one `key: value` per line, in the guide's order:

```
Brandvaro recording test report
App: 1.0.0 (build N)
Phone: <manufacturer> <model>, Android <release> (SDK <n>)
Dialer: <package> <version>
Phone check: <PhoneCheck verdict message>
Uploads: <n> waiting, <n> failed
- call <shortId>: <format> <size MB>, <waiting | failed: reason>
Earpiece or speaker: ____   Staff voice clear: ____   Customer voice clear: ____
```

- [ ] **Step 1: Write the failing tests**
  - `report lists phone, dialer, app version and each upload with format and size`
  - `report never contains tokens, emails, phone numbers or lead names`: give jobs and a user whose fields contain `eyJ`, `@`, `9876543210` and `Test Lead`; assert none appear.
  - `report fields are unknown when the channel fails`: the channel throws `MissingPluginException`, so the output contains `Phone: unknown`.
  - `failed upload shows its attempt id` (page test): a failed job shows `call 1a2b3c4d`.
- [ ] **Step 2:** Run them. Expected: FAIL.
- [ ] **Step 3:** Add the Kotlin `deviceInfo` (`PackageManager.getPackageInfo(dialer, 0).versionName`, catching `NameNotFoundException` → `""`). Add `buildTestReport`. Add a copy icon (`Icons.copy_all`, tooltip "Copy test report") that puts it on the clipboard and shows the snack "Test report copied". Failed rows show `call <shortId>` under the reason.
- [ ] **Step 4:** `flutter test` and `flutter analyze`. Expected: all pass, `No issues found`.
- [ ] **Step 5:** Build the APKs (`flutter build apk --release --split-per-abi --dart-define-from-file=env/supabase.json` and the universal one) and copy them to `~/Downloads`.
- [ ] **Step 6:** Commit `feat(uploads): copy a test report for the recording pilot`.

### Task 4: The consented pilot (people, not code)

Follow section 10 of the guide; these steps add what it leaves open.

**Before the call (blockers on the user and owner):**
- [ ] A **telecaller login** on the Test dealership and a **Test owner or manager login** for web playback. The guide says the owner login alone is not enough.
- [ ] A synthetic Test lead assigned to that telecaller. Use a new one, `AppTest Pilot One`; don't reuse `AppTest Owner One/Two`.
- [ ] An Android phone whose dialer records to M4A or MP3. Not the Google Phone app (`PhoneCheck.googleDialer`). Samsung or Vivo first. Run More → **Check this phone** first; it must say "can be attached".
- [ ] Both participants agree to be recorded. Owner-approved consent text is still required before any real customer.

**During:** guide steps 3–9. Call from the lead's **Call** button. Talk 30–60 s, taking turns and counting aloud. Save an Answered result, then attach and upload.

**After:**
- [ ] In the app: More → Recording uploads → **Copy test report**. Paste it into the pilot sheet and fill in the three voice lines by ear.
- [ ] Web: as the Test owner or manager, open Call Recordings, play it, and check the lead, staff, time and duration, and that there is exactly one recording.
- [ ] **Offline test** (the guide's release gate): turn on airplane mode, save and upload a second call, close the app, turn the network back on and open the app. It must upload on resume.
- [ ] Repeat on each phone model meant for release.
- [ ] Clean-up list: add the pilot leads to the "test data to delete later" note.

**Pass:** both voices clear, the right call, one recording, visible only to the allowed roles, and the offline test passes. Uploading alone is not a pass.

---

## Questions to send Lovable (one short PDF)

1. What is the exact 409 body for an expired window and for an existing recording (field name and value)? Task 1 guesses `code` or `reason` = `window_expired`, or the text.
2. Does 404 ever mean "not visible yet, try again in a few seconds"? Task 2 assumes no, after 3 tries.
3. The uncommitted Exotel package lets telecallers play their own recordings, but Update 05 says they can't. Which is the CRM's rule? Until they answer, the app follows Update 05.

## Not in this plan

Exotel cloud calls, LiveKit app calls, push notifications, iOS. Each needs its own plan and owner decisions.
