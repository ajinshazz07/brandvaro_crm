# Changing usernames and passwords

Status: **proposed, awaiting approval**. No code has been written.

## Need

A super admin must be able to change the sign-in details (username and password) of client
admins, managers and telecallers. The username is the email address. A "client" is a company and
has no login of its own; its client admins do. Everyone also needs to change their own password.

## Today

- `PATCH /api/users/:id` changes name, role, branch and active status. It cannot change email or
  password.
- Nobody can change their own password. There is no reset.
- The Staff screen only adds users and activates or deactivates them.
- Passwords are stored as Argon2id hashes, so **no one, including a super admin, can view an
  existing password**. It can only be replaced.
- Deactivation cuts a user off at once, but an access token stays valid for up to 15 minutes
  otherwise. A password change must therefore also reject tokens issued before it.

## Approaches

| | How a password is replaced | For | Against |
|---|---|---|---|
| **A. Temporary password** (recommended) | The super admin sets one; the user must choose their own at next sign-in | No email service needed; the admin does not know the final password | The temporary one must be passed on privately |
| B. Email reset link | The user receives a link and sets it themselves | The admin never knows any password; users can self-serve | Needs an email provider and a domain, neither chosen yet |
| C. Admin sets the final password | Set and done | Least work | The admin knows users' passwords, so actions cannot be firmly attributed to a person |

B can be added later on top of A.

## Rules (proposed)

- A new permission, `user.credentials`, held by super admins only. It can be granted to client
  admins later.
- It applies to client admins, managers and telecallers. Super admin accounts are not changed
  here; their own password they change themselves.
- Before changing someone's email or password, the super admin re-enters their own password.
- Temporary and new passwords: at least 12 characters.
- Any email or password change ends all of that user's sessions at once.
- A user holding a temporary password can only change it or sign out until they do.
- A duplicate email is refused (409).
- Each change is written to the audit log with who, whom and when, never the password.
- These routes are limited to 10 attempts a minute.

## Database

One migration:
- `users.must_change_password boolean NOT NULL DEFAULT false`
- `users.credentials_changed_at timestamptz NULL`
- the `user.credentials` permission, granted to `SUPER_ADMIN`

Impact: existing users are unaffected and are not asked to change anything.

## API

| Route | Who | Does |
|---|---|---|
| `POST /api/auth/change-password` | Any signed-in user | `{ currentPassword, newPassword }`; clears the temporary flag, ends other sessions |
| `PATCH /api/users/:id/credentials` | `user.credentials` | `{ yourPassword, email?, temporaryPassword? }` |

## Console

- Staff: an "Edit" page per user, with name, role and branch, and a "Sign-in details" section
  shown only with `user.credentials`.
- Account page for everyone: change own password.
- A forced "Choose a new password" screen after signing in with a temporary one.

## Phases

| Phase | Work | Done when |
|---|---|---|
| 1 | Migration; change own password; reject older tokens | Any user changes their password; old sessions stop |
| 2 | Super admin changes email or sets a temporary password; forced change | Refused to every other role, tested |
| 3 | Console: account page, forced screen, Staff edit page | Checked in a browser for each role |
| 4 | Edit client and branch names; docs; full tests; review | All checks pass |

## Not included

Email reset links, multi-factor sign-in, password history, changing super admin accounts from the
console.
