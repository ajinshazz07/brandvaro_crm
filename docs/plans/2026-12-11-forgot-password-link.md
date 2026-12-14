# Plan: Forgot password page with a reset link

Status: Option A chosen and built on 2026-12-11 (branch feat/forgot-password-page, not yet committed). Manual email check still to do.
Branch to use: a new branch off `feat/dashboard-phase-1`, e.g. `feat/forgot-password-page`.

## The problem

On the login screen, **Forgot password?** has no page of its own (`lib/features/auth/login_page.dart:28`):
- It reads the login form's Email field. If that's empty it only shows a snack bar: "Type your email first, then tap Forgot password".
- It sends a reset link pointing at the web page `https://app.brandvaro.com/reset-password`, the same page the web app uses.
- **The link the app sends is probably broken.** The app's Supabase client uses the **PKCE** sign-in flow (the default in `supabase_flutter`, with `SecurePkceStorage` in `lib/main.dart:66`). So the link it sends carries a PKCE code, and that code can only be exchanged by the device that asked for it. The web page expects the web's own kind of link, and the browser doesn't hold the app's PKCE secret, so the reset likely fails there. To confirm in step 0.

## What the user asked for

1. Tap **Forgot password?** and a new page opens.
2. That page has an **Email** field and, under it, a **Send link** button.
3. Send link emails a password reset link.

## The new page

**Forgot password** screen:

| Part | Detail |
|---|---|
| Back arrow | Returns to the login screen. |
| Title | "Reset your password" |
| Line | "Enter your work email and we'll send you a link to set a new password." |
| Email field | Filled in from the login form if something was typed there. Email keyboard, no autocorrect. |
| **Send link** button | Gold, full width, like the Sign in button. Shows a spinner while sending; can't be tapped twice. |

**After sending**, the same page shows a confirmation instead of the form:
- "Check your email. If **a…@example.com** has a Brandvaro account, we've sent a link to reset your password. Open it on this phone or a computer."
- "The link works once and expires in 1 hour." (Matches Supabase's default expiry; checked in step 0.)
- **Resend link**, disabled for 60 s with a countdown, because Supabase allows one email a minute per user.
- **Back to sign in**.

**Errors in plain words:**
- Empty or badly formed email: "Enter a valid email address." Nothing is sent.
- No internet or timeout: "Couldn't send the link. Check your connection and try again."
- Too many requests: "Wait a minute before asking for another link."

**The same message for every email.** "This email isn't registered" would let anyone check which emails have staff accounts. Supabase returns success for unknown emails anyway. Sign-up is disabled, so only existing staff can ever receive a link: that is the "authorised email" rule.

## Where the link takes the user (decision needed)

### Option A: the web reset page (recommended)

The link opens `https://app.brandvaro.com/reset-password`, the page the web already uses. The user sets the new password there, then signs in to the app with it.

- **Fix for the broken link:** the app sends the request in the **same style as the web** (implicit flow) instead of PKCE.
  - It uses a small separate Supabase Auth client for just this one call, created with `authFlowType: AuthFlowType.implicit` and holding no session.
  - Then the email's link is identical to the one the web sends, and the web page handles it as it does today.
  - The app's normal sign-in keeps using PKCE, unchanged.
- **Works on any device:** the user can open the email on a computer just as well.
- **No backend change at all**: no Supabase setting, email template, migration or web change.

### Option B: the link opens the app

The link opens the Brandvaro app (`brandvaro://reset-password`, a scheme the app already registers), and a **New password** screen in the app sets the password.

- **Supabase setting change:** `brandvaro://reset-password` must be added to Supabase's allowed redirect URLs (Auth → URL Configuration). This needs your approval, since the project is shared.
- **Only works on a phone that has the app.** Opened on a computer, the link goes nowhere useful.
- **More code:** the deep link handler, the new password screen, and handling "link opened while someone else is signed in".

**Recommendation: A.** It's simpler, has no backend change, and works wherever the email is opened. B can come later if staff ask for it.

## Backend and the web app

- **Option A: nothing changes on the backend.** No migration, no table, RLS, function, setting or template change.
  - It uses the existing Supabase Auth call `resetPasswordForEmail`, which the web's Forgot password page already uses.
  - The web app keeps working exactly as now.
- **Option B:** one setting (the allowed redirect URL). Still no database migration.

**Read-only checks before release (step 0):**

| Check | Where | Why |
|---|---|---|
| Who sends auth emails | Supabase → Auth → SMTP settings | Supabase's built-in mailer sends only about **2 emails an hour for the whole project**. If auth emails still use it, resets from the web and the app share that small limit. A custom SMTP fixes it, but that's a separate decision. |
| `https://app.brandvaro.com/reset-password` is an allowed redirect | Auth → URL Configuration | The app's link points there. It already works for the web, so it's almost certainly allowed. |
| Link expiry | Auth → Providers → Email | The "expires in 1 hour" text should match. |

## Code changes (Option A)

| File | Change |
|---|---|
| `lib/features/auth/forgot_password_page.dart` *(new)* | The page: form, sent state, resend countdown, errors. |
| `lib/features/auth/forgot_password_cubit.dart` *(new)* | States: editing, sending, sent (with countdown), error. It keeps the page simple and testable without a network. |
| `lib/repositories/auth_repository.dart` | `sendPasswordReset(email)` sends through the implicit-flow Auth client (`GoTrueClient` with the project URL and publishable key, `autoRefreshToken: false`, no stored session), with the same `redirectTo` as now. It still goes through the existing `api()` wrapper, so the error messages and the 15 s timeout are unchanged. |
| `lib/features/auth/login_page.dart` | **Forgot password?** opens the new page with the email typed so far. The old snack-bar logic is removed. |

The page matches the login screen's look: dark background, logo, the same field style and gold button.

## Tests

Added to the existing suite, with no network (a fake `AuthRepository`, as the current tests use):

**`test/forgot_password_test.dart` (cubit and repository):**
- An empty or badly formed email doesn't send anything and shows the field error.
- A valid email calls the reset once with the trimmed email and the web reset URL.
- The sent message is the same whether or not the email has an account.
- No connection or a timeout shows the error and allows a retry.
- A "too many requests" reply shows the wait message.
- Resend is blocked for 60 s, then sends again.
- A double tap on Send link sends only one request.
- The reset request goes through the implicit-flow client, not the app's PKCE client. This guards against the broken link coming back.

**`test/forgot_password_view_test.dart` (screens):**
- Tapping **Forgot password?** opens the page with the login form's email filled in.
- The full journey: type, send, see the confirmation, resend after the countdown, back to sign in.
- The fields and buttons have screen reader labels, and the confirmation is announced.

**Manual check on the emulator** (live Supabase, Test dealership account only):
1. Send link from the app. The email arrives.
2. Open the link. The web reset page opens and accepts a new password.
3. Sign in to the app with the new password.
4. **Web unaffected:** request a reset from the web's Forgot password page and confirm it still works the same way.

## Order of work

1. Step 0: confirm the current app link fails on the web page, and run the read-only checks above.
2. Your choice of A or B.
3. Code and tests; then the manual check.
4. Commit on the new branch; push and update the PR when you say so.

## What I need from you

1. **A or B:** where the link should go. A is the web page (recommended, no backend change); B is the app (needs one Supabase setting).
2. **For the manual check:** someone who can read the test account's email to open the reset link.
