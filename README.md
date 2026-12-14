# Auto Lead Pro — Flutter + Supabase (Phase 1)

> **Current backend (Dec 2026):** this app uses the existing Supabase project shared with the web app.
> Do **not** run the files in `supabase/` against that project: they describe an older, separate design
> and clash with its tables. Sections below about `leads_v` and `rpc_*` describe that older design.
>
> Run: copy `env/supabase.example.json` to `env/supabase.json`, fill in the URL and the publishable (anon)
> key, then `flutter run --dart-define-from-file=env/supabase.json`.

This is the foundation of the rebuild described in the Developer Handover Blueprint:
the cleaned database, every lead rule on the server, lead intake, and the
telecaller / head telecaller / manager flow in a Flutter phone app.

---

## 1. How it is built (the whole idea in one picture)

```
 Flutter screen ──► Cubit ──► Repository ──► Supabase ──► SQL function (the rule)
   (shows)        (state)    (one call)      (HTTP)       (checks + saves, 1 transaction)
```

Three rules keep it simple, and they are the fix for most bugs in the blueprint's "Lessons learned":

| Rule | Why |
|---|---|
| **The app never reads the `leads` table.** It reads the view `leads_v`, which filters rows by role and masks the phone on the server. | One place decides who sees what. Telecallers can't get a number by calling the API directly. |
| **The app never writes a table.** Every change is one `rpc_*` function, and each one is a single transaction. | The rules can't be skipped from a screen, and the call outcome is saved once, not in four requests. |
| **Every tile and its list use the same metric name** (`lead_matches()` in SQL). | The tile number always equals the list behind it. |

The Flutter app is thin: it shows data and sends actions. If a rule is broken, the server
answers with a plain message ("Remarks must be at least 3 characters"), and the app shows it.

---

## 2. Folder map

```
supabase/
  migrations/
    ..0100_schema.sql        tables (clean: 1 assignee column, 1 follow-up column)
    ..0200_security.sql      role helpers, can_see_lead(), leads_v view, RLS
    ..0300_lead_actions.sql  pick, call, log outcome, status, close sale, assign, route
    ..0400_intake.sql        ONE intake path: webhook + Add Lead, duplicates, routing
    ..0500_metrics.sql       metric dictionary: tile counts + lists
    ..0600_grants.sql        explicit grants (nothing is open by default)
    ..0700_jobs.sql          pg_cron: release stale picks, clean logs
  functions/intake/index.ts  webhook for Meta / Pabbly
  seed.sql                   demo dealership, 2 branches, 6 leads (test data only)
  tests/                     ~45 role and rule checks you can run on any Postgres 16

app/lib/
  main.dart                  start-up, chooses Login / Home by session
  core/                      api() wrapper (timeout + errors), LoadState, shared widgets
  models/                    AppUser, Lead, LeadOptions (fixed lists)
  repositories/              AuthRepository, LeadRepository  ← all server calls
  features/
    auth/                    login, forgot password, session
    home/                    bottom tabs
    workboard/               tiles + Pick Leads Now (refreshes every 20 s)
    leads/                   lead list for any metric, search, infinite scroll
    lead_detail/             detail, timeline, call flow, outcome / status / close / assign sheets
    add_lead/                add lead with duplicate warning
    settings/                profile, version, sign out
```

---

## 3. Setup (about 30 minutes)

### Supabase
1. Create **two** projects: `auto-lead-pro-staging` and `auto-lead-pro-prod` (blueprint: never test on production).
2. Dashboard → Database → Extensions → enable **pg_cron**.
3. Run the migrations in order. Either:
   - `supabase link --project-ref <ref>` then `supabase db push`, or
   - paste each file from `supabase/migrations/` into the SQL Editor, in order.
4. Staging only: run `supabase/seed.sql`.
5. Authentication → Providers → Email: turn **off** "Allow new users to sign up" (admin-created accounts only).
6. Create staff: Authentication → Users → Add user (email, password, Auto confirm). Then in the SQL editor:
   ```sql
   select dev_grant_role('tele1@demo.test', 'telecaller', 'KOC');
   select dev_grant_role('manager@demo.test', 'manager', 'KOC');
   select dev_grant_role('headtc@demo.test', 'head_telecaller', 'TCR');
   select dev_grant_role('owner@demo.test', 'owner');
   ```

### Intake webhook
```bash
supabase functions deploy intake --no-verify-jwt
```
Pabbly URL: `https://<ref>.supabase.co/functions/v1/intake?client_id=<client uuid>`
with header `x-api-key: <secret>`. Set a client's secret with:
```sql
update clients set webhook_secret_hash = encode(digest('<new secret>', 'sha256'), 'hex') where id = '<client uuid>';
```
The seed's demo secret is `demo-secret-change-me`. Test it:
```bash
curl -X POST "https://<ref>.supabase.co/functions/v1/intake?client_id=11111111-1111-1111-1111-111111111111" \
  -H "x-api-key: demo-secret-change-me" -H "content-type: application/json" \
  -d '{"full_name":"Test Rider","phone_number":"9876511111","vehicle":"Activa","branch_code":"KOC","leadgen_id":"meta-1"}'
```

### Flutter app
```bash
cd app
flutter create . --project-name auto_lead_pro --org com.brandvaro --platforms android,ios
flutter pub get
cp env/supabase.example.json env/supabase.json   # then fill in the URL and publishable key
flutter run --dart-define-from-file=env/supabase.json
```
In Android Studio, pick the shared **Brandvaro** run setting (`.run/Brandvaro.run.xml`), which adds that flag.
Only the **publishable (anon)** key goes in the app. Never the service_role or secret key.

Android: the Call and WhatsApp buttons need this inside `<manifest>` in
`android/app/src/main/AndroidManifest.xml`:
```xml
<queries>
  <intent><action android:name="android.intent.action.DIAL" /><data android:scheme="tel" /></intent>
  <intent><action android:name="android.intent.action.VIEW" /><data android:scheme="https" /></intent>
</queries>
```

### Run the database tests (before every release)
On any machine with Postgres 16:
```bash
PGHOST=localhost PGPORT=5432 PGUSER=postgres bash supabase/tests/run_tests.sh
```
It prints `ok:` for each check. A `FAIL` or `ERROR` line means stop.

---

## 4. What Phase 1 does

**Telecaller:** Workboard tiles → Pick Leads Now → pick → number unmasks → Call →
come back from the dialer → outcome sheet opens by itself → one save → follow-up set →
Update status / Close sale. Today & Missed tab. Add Lead with a duplicate warning.

**Head telecaller:** shared queue → claim → call and log → assign to a telecaller
(blocked by the server until a call is logged).

**Manager / owner / area manager / BDM:** branch or dealership tiles, every list,
assign/reassign, the Needs routing queue → route to a branch, reopen ended leads.

**Server rules that are enforced (and tested):**
- Tenant isolation: one dealership never sees another's leads or staff.
- Telecallers see a phone number only after the lead is theirs.
- Follow-up must be in the future, within 12 months, and is moved into 09:00–19:00 IST.
- No going back to New. Sale Closed only through Close Sale (reason + 10-character remark, no contradicting words).
- Booking / Test Drive need a logged connected call.
- An ended lead is reopened only by a manager or by a re-enquiry.
- Closing stamps `converted_at`, `closed_by`. Losing stamps `lost_at`, `lost_by`. Sales count by `converted_at`.
- The same Meta lead id is never inserted twice. The same phone becomes a re-enquiry (reopened if ended, Cold, or over 7 days old).
- A lead with no matching branch goes to **Needs routing**. It is never dropped into a random branch.
- A picked New lead with no call after 15 minutes returns to the pool (pg_cron, every 5 minutes).

## 4b. Call recordings (December 2026)
- **One ledger row per call:** a Call tap opens one call attempt (kept across app restarts for 2 h);
  saving the result submits that attempt, so the web's Call Recordings counts each call once.
- **Call Recordings screen** (More tab, and six cards on the dashboard) for super admin, owner, BDM,
  area manager, manager and head telecaller: filters, totals, 25 per page, and playback through
  `get-recording-url` (5-minute links, renewed when they expire; no download).
- **Phone upload (Android only):** after an answered call is saved, the app finds the phone's own
  recording of it (Phone app call recording must be on), the staff member confirms, and it uploads
  through the `upload-call-recording` function in `server/` (staff sign-in; the ingest secret stays
  on the server). Uploads wait and retry for up to 48 hours; sign-out deletes waiting uploads.
  More → "Recording uploads" lists waiting and refused ones.
- **Not yet:** iPhone (apps cannot read call recordings there), uploads while the app is closed,
  and LiveKit app-to-app calls with server recording.

## 5. Decisions I made where the blueprint left it open
Confirm these with Sangeeth:
1. **One pick rule:** 15-minute return, no owner lock.
2. **One pending follow-up per lead** (not per lead and staff member).
3. Area managers and BDMs live in `user_roles` (no separate assignment tables).
4. Ending a lead keeps `assigned_to` so sales stay attributed. It clears the follow-up, queue flag and call lock.
5. `assignment_rule`, `max_active_leads_per_telecaller` and `sla_minutes` were left out, because nothing enforced them.

## 6. Not built yet (next phases, in blueprint order)
| Phase | What |
|---|---|
| 2 | Push notifications (FCM + APNs, `notification_outbox`, due/missed follow-up and new-lead alerts). `device_tokens` and `rpc_register_device` are ready. |
| 2 | Follow-up calendar, Not Converted Leads, recycle bin and soft delete, manager auto-distribute |
| 3 | Reports, leaderboard, CSV export, daily summary |
| 3 | Web console for Brandvaro (clients, branches, staff create/reset, integration mapping screen, review queue) |
| 3 | Staff admin edge functions (create user, reset password) to replace the `dev_grant_role` SQL |
| 4 | Malayalam, minimum-version check, store assets, privacy policy, demo login for reviewers |

## 7. Known limits
- Lists refresh every 20 s (workboard) and on pull or return. Supabase Realtime can replace this later.
- `can_see_lead()` runs per row. Fine for thousands of leads per dealership. At hundreds of thousands, check the query plans.
- Dates show in the phone's time zone. Staff phones are in IST, which the server rules use.
