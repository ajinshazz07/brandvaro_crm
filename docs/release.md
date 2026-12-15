# Release setup (Android)

| Item | Value |
|---|---|
| App ID | `com.brandvaro.app` (permanent after the first Play upload) |
| App name | Brandvaro |
| Icon | Web `public/icon-512*.png` → `assets/icon/`; regenerate with `dart run flutter_launcher_icons` |
| Version | `pubspec.yaml` `version:` (raise the `+N` build number for every upload) |

## Signing
- Upload key: `~/Keys/brandvaro/upload-keystore.jks` (alias `upload`), outside the project.
- Passwords: `android/key.properties` (git-ignored) and a copy in `~/Keys/brandvaro/key.properties.backup`.
- **Back up both files somewhere safe and private** (password manager or encrypted drive).
  Use Google Play App Signing: if the upload key is lost, Play support can reset it.
- Without `android/key.properties`, release builds use the debug key and print a warning. Never upload those.

## Build
```
flutter build appbundle --release --dart-define-from-file=env/supabase.json
# → build/app/outputs/bundle/release/app-release.aab
```
Debug logging of API calls exists only in debug builds.

## Play Console: Data safety answers (check before submitting)
- Collects: name, email (account); phone number, name, other info (customer enquiries, "provided by the business").
- Shared with third parties: no (service providers only).
- Encrypted in transit: yes. Users can request deletion: yes, via dealership/contact email.
- No ads, no location, no contacts, no call logs, no photos.
- **Audio (since call recordings):** the app reads the phone's call recordings
  (READ_MEDIA_AUDIO; READ_EXTERNAL_STORAGE up to Android 12) and uploads one only after
  the staff member confirms it, for an answered call they saved. Declare "Audio: voice or
  sound recordings", collected, not shared, required for the feature, encrypted in transit.
  Tell staff and customers that calls may be recorded (owner's wording and retention period).
- Privacy policy URL: publish `docs/privacy-policy.md` once completed.

## Before the first upload
1. Step 5 (real-data testing) done and fixed.
2. Privacy policy completed and published.
3. Store listing: short and full description, 512×512 icon (`assets/icon/icon-512.png`),
   feature graphic 1024×500, at least 2 phone screenshots.
4. Start with **Internal testing** (up to 100 testers by email).

## Before releasing call recordings
1. The CRM's own `upload-call-recording` is live (confirmed by Lovable, Update 02). The app has no server code to deploy.
2. The owner has approved the consent text (`recordingConsentText` in
   `lib/features/recordings/upload/attach_recording_sheet.dart`) and the retention period.
3. The live checks in `docs/plans/2026-12-14-call-recordings.md` (Task 8) and
   `docs/plans/2026-12-14-phone-recording-upload.md` (Task 7), and Task 7 of
   `docs/plans/2026-12-15-sim-call-recordings.md`, are done.

## In-app calls (App call)
- Release builds are made **without** `APP_CALLS` until customers have a way to join and the call server runs.
- Release builds also leave out App call's permissions (microphone, audio settings, Bluetooth, foreground service):
  `android/app/src/release/AndroidManifest.xml` removes them. Check with
  `aapt2 dump permissions build/app/outputs/flutter-apk/app-release.apk`: only `INTERNET`, `ACCESS_NETWORK_STATE`,
  the audio-file permissions and Android's internal `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` remain. **When App call ships, delete that file's entries**, or the call has no microphone.
- Never build a release with `CALL_PILOT=true`. The app ignores it in release builds anyway.
- When App call ships, Play Console data safety must add **Audio: voice or sound recordings** (the microphone during app calls; recorded by the call server and kept in the CRM).

## App version check
- On every start, the app asks the CRM's `app-config` function for the minimum and latest version (see `docs/lovable/APP-CONFIG-REQUEST.md`).
- **For each release:**
  1. Raise `version:` in `pubspec.yaml`, e.g. `1.0.1+2`. Only `1.0.1` is compared.
  2. Then, in the CRM's function settings, raise `MOBILE_ANDROID_LATEST_VERSION`. Raise `MOBILE_ANDROID_MIN_VERSION` only to force everyone onto the new version.
- **Never raise the minimum above a version that isn't installable yet.** Everyone on older versions would be blocked with nothing to update to.
