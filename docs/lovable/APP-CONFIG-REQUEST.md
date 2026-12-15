# Request for Lovable: app version check (`app-config`)

The Brandvaro mobile app now checks on every start, and each time it comes back to the front, whether it is still allowed to run. It needs **one small public Edge Function** on the CRM. **It needs no database change.**

## The function

`GET /functions/v1/app-config`

**Before sign-in:**
- It must answer without a signed-in user, so set `verify_jwt = false`.
- The app sends only the public (anon/publishable) key, as `apikey` and `Authorization: Bearer`.

**The answer** (200, `application/json`):

```json
{
  "android": {
    "min_version": "1.0.0",
    "latest_version": "1.0.0",
    "update_url": "https://play.google.com/store/apps/details?id=com.brandvaro.app",
    "message": null
  },
  "ios": null
}
```

| Field | Meaning in the app |
|---|---|
| `min_version` | An app **older** than this is **blocked**: a full "Update required" screen with Update and Check again. Nothing else works, including sign-in. |
| `latest_version` | An app older than this (but at the minimum) shows a banner, "A new version of Brandvaro (x.y.z) is available.", with **Later** and **Update**. Later is remembered for that version. |
| `update_url` | Where Update goes: the Play Store page, or a download link while testing with APK files. If empty, the block screen says "Ask your manager for the new version." |
| `message` | Optional. Replaces the block screen's default text. |
| `ios` | `null` until the iPhone app exists. A platform with no entry is never blocked. |

**Version format:**
- Versions are `MAJOR.MINOR.PATCH` (e.g. `1.2.0`), compared number by number.
- The build number after `+` is ignored.

## Where the values live

The owner should be able to change them without a code deploy. Edge Function secrets are enough, for example:
- `MOBILE_ANDROID_MIN_VERSION`
- `MOBILE_ANDROID_LATEST_VERSION`
- `MOBILE_ANDROID_UPDATE_URL`
- `MOBILE_MESSAGE`

Please **do not** use the existing `app_versions` table: it versions the web build.

## Safety, as the app is built

| Situation | What the app does |
|---|---|
| The function does not exist yet (404) | Nothing. The app runs normally. |
| A broken answer, a server error, or no network | It uses the last good answer. So an app that must update stays blocked while offline. With no earlier answer, it runs normally. |
| The function is removed later (404) | The old answer is forgotten. Nothing blocks. |
| An app newer than `latest_version` (a test build) | Nothing. |

**Rolling out:**
1. Start with `min_version` = `latest_version` = the version staff have now (`1.0.0`).
2. Raise `latest_version` when a new version is out.
3. Raise `min_version` only when an old version must stop, for example after a breaking CRM change.
