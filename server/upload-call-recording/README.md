# upload-call-recording (for the web/Lovable project owner)

Lets a signed-in staff member upload the **phone's own recording** of their
saved, answered SIM call, so it appears on Call Recordings. Written in the
Flutter repo for review; **you deploy it** to the shared project
(`frrvdnvtvaaahvdzdsik`). It needs **no database migration** and no new secret.

## What it does
1. Accepts `POST` multipart from the app with the staff access token
   (`Authorization: Bearer …`). Fields: `call_attempt_id`, `kind`
   (`upload` | `skip`), and for uploads `file`, `sha256`, optional `duration_seconds`.
2. Checks, as the caller (row level security applies): the attempt exists, is
   **theirs** (`staff_id`), is **saved** (`submitted_at`), is **under 48 h** old,
   and (for uploads) is an **answered** outcome (not Not Answered / Busy /
   Switched Off / Wrong Number).
3. Checks the file: at most **50 MB**, first bytes are a call-recorder audio
   format (m4a/3gp/amr/mp3/ogg/wav), and the SHA-256 matches.
4. Forwards to the existing `ingest-call-recording` with `x-recording-secret`
   — the **same form the LiveKit forwarder sends**:
   `call_attempt_id`, `status=available|failed`,
   `provider_recording_id=phone-sha256:<hash>` (skip: `phone-skip:<attempt>`),
   `duration_seconds`, `file`.
5. Answers the app: 200 `{status: uploaded|skipped}`, 400, 401, 403, 404
   (not found / not saved yet), 409 (already has a recording or file used
   elsewhere), 410 (too old / not answered), 413, 503.

Logs only the attempt id, kind, byte count and ingest status.

## Secrets it reads (all already set for ingest/LiveKit)
`SUPABASE_URL`, `SUPABASE_ANON_KEY` (provided by Supabase), `RECORDING_INGEST_SECRET`.

## Please confirm before deploying
- [ ] `ingest-call-recording` accepts these content types / extensions
      (it receives `audio/ogg` from the forwarder today):
      `audio/mp4` (.m4a), `audio/3gpp` (.3gp), `audio/amr`, `audio/mpeg`, `audio/wav`.
      If not, either widen ingest's allow-list or tell us which to refuse.
- [ ] A second upload with the **same `provider_recording_id`** for another
      call answers **409** (this blocks one file being attached to two calls).
- [ ] `status=failed` **without a file** marks the call's recording as failed
      (the app's "Skip").
- [ ] Staff can `select` their own `call_attempts` rows under RLS (the app
      already does this today).
- [ ] Playback of these formats works on the web page (m4a and mp3 play in
      every browser; amr/3gp may not — consider converting or refusing).

## Deploy
```bash
supabase functions deploy upload-call-recording --project-ref frrvdnvtvaaahvdzdsik
```
(JWT verification stays **on**: callers must be signed in.)

## Smoke test (Test dealership only)
```bash
TOKEN=<access token of a Test-dealership telecaller>
curl -s -X POST "$SUPABASE_URL/functions/v1/upload-call-recording" \
  -H "Authorization: Bearer $TOKEN" -H "apikey: $ANON" \
  --form-string call_attempt_id=<their saved answered attempt> \
  --form-string kind=upload --form-string sha256=$(shasum -a 256 test.m4a | cut -d' ' -f1) \
  -F file=@test.m4a
# expect {"status":"uploaded"}; the call then shows "Available" on Call Recordings
```

## Tests
`node --test server/upload-call-recording/logic.test.ts` (Node 24, no build step).
