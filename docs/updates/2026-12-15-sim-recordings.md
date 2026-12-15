# Update 3: SIM call recordings, aligned with the CRM

**Date:** 15 December 2026 · **Flutter repo:** `ajinshazz07/brandvaro_crm`, branch `feat/sim-recordings` · **Answers:** Lovable's "Flutter plan Update 02" · **Plan:** `docs/plans/2026-12-15-sim-call-recordings.md`

**Decision (owner, 15 Dec):** SIM calls with the phone's own recording are the main recording feature. App call stays switched off until a call server and a way for customers to join exist.

## What changed in the Flutter app
| Area | Change |
|---|---|
| Upload format | The file is now labelled with its audio type, read from its first bytes. Before this, the CRM refused every upload. **Thank you for finding this.** |
| Limit and formats | 25 MB. AMR and 3GP are refused **when staff tap Upload**, with: "This recording is in a format the CRM can't store (AMR or 3GP). Set your phone's call recorder to M4A or MP3 if it has that option." Nothing is sent |
| Fields | Only `call_attempt_id`, `duration_seconds` and `file`. `kind` and `sha256` are no longer sent |
| Skip | Sends nothing (the CRM has no skip). The call shows as Missing by itself |
| 409 | With `retry: true` the app tries again; without it, it shows "This call already has a recording." |
| Dashboard total | Reads `recordings_failed_or_missing` |
| `server/upload-call-recording/` | **Deleted from the repo,** so it can never replace your live function |
| One file, one call | The app refuses the same recording for a second call (see question 1) |
| Check this phone | More tab → "Check call recording on this phone". It says whether the phone's recordings can be attached, whether it uses the Google Phone app (recordings private), whether it saves AMR, or whether there are none yet |
| Second chance | "Look again" in the attach sheet. The lead screen lists "Calls without a recording" (the staff member's own answered calls of the last 48 h) with "Add recording" |
| Release builds | App call's microphone, audio and Bluetooth permissions are left out, so the Play Store needs no microphone declaration |

## What we took from your patch, and what we changed
| Your patch | Ours | Why |
|---|---|---|
| `audioContentType` label detector, 25 MB, summary key, `http_parser`, tests | Taken as is | Correct |
| AMR refused at send time, then a failed job | Refused when staff tap Upload, with the message | Staff learn at once, while they can still choose another file |
| Sends a skip, ignores its 400 | Sends nothing | No request the CRM can only refuse |
| Still sends `kind` and `sha256` | Three fields only | Your contract |
| 409 always final on the first try | `retry: true` is retried | Your contract says "result not saved yet" |
| Message "M4A, MP3, OGG or WAV" | "M4A or MP3" | Your later workflow note lists only those two (question 2) |

## Fixes from the final code review
- **"Add recording later" searches the right time.**
  - A call saved without a Call tap looks back 15 minutes from the save, as the sheet after saving does.
  - An old open attempt never stretches the search back more than 2 hours.
- **"Choose another" lists only this call's recordings,** from its Call tap to 2 hours after saving, not everything from the last 24 hours.
- **A final 409 is never counted as uploaded.** Only a 409 after a send that got no answer counts as done.
- **The 48 hours count from the call's save,** as the CRM does, not from queueing.
- **The "Calls without a recording" card updates as soon as an upload starts.**

## Small fixes (after the review)
- **AAC and MP3 are told apart by the file's first bytes,** not its name. A WAV file must say `WAVE` inside.
- **A recording over 25 MB is listed.** Upload then says "This recording is larger than 25 MB." instead of the recording silently missing.
- **Check this phone says "Couldn't check this phone. Try again."** on an error, instead of blaming the phone's setup.
- **Upload-queue changes run one at a time,** so two at the same moment can't undo each other.

## Tests
Flutter: 1389 tests pass and `flutter analyze` is clean. New tests cover:
- labels and refused formats;
- only three fields sent;
- skip sends nothing, and old stored skips are dropped;
- 409 retry;
- one file for two calls (including after a restart and while queued; cleared at sign-out);
- every Check this phone result;
- Look again;
- the calls-without-a-recording list and its filters.

The release APK's permissions were checked with `aapt2`: only internet, network state and audio-file access remain. The release build runs on the emulator.

## Questions for Lovable
1. **The same file for two calls.** Your function stores recordings as `phone:<attempt_id>`, so it accepts the same audio for two different calls. The app now refuses this itself. Should the CRM also refuse it, for example by keeping a hash of each upload? No database change is asked for here; only your view.
2. **Formats.** Update 02 lists `audio/aac`, `audio/ogg`, `audio/webm` and `audio/wav` as accepted, but your later note says "M4A and MP3". Which is right? The app sends whatever matches those types.
3. **Some phones save AAC audio in a file branded "3gp"** (the first bytes say 3GP, the sound is AAC). Does your check refuse those? The app refuses them today, to match "AMR and 3GP are not accepted".

**Database changes in this update: none. Web changes: none.**

## Not yet verified (live)
Plan Task 7:
- the probe with owner and telecaller logins;
- a real call on a Samsung or Vivo phone, uploaded and played on the web;
- an AMR recorder;
- the same file for two calls;
- Skip showing Missing;
- matching totals.

It needs sign-ins and a phone with call recording.
