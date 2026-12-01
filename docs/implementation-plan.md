# AutoLead Pro: project overview and implementation plan

As of 27 November 2026. Where this differs from [project-overview.md](project-overview.md), which
summarises the original plan, this document is current.

## 1. What we are building

A web-based, multi-tenant lead management CRM for sales teams that work leads by phone. Each
client has its own branches and staff, and sees only its own data. Leads are added by hand or
arrive from Meta ads, are routed to a branch and a telecaller, and are worked through calls and
follow-ups to a sale.

**In scope for the first release:** sign-in and roles, clients, branches and users, leads,
assignment, follow-ups, Meta intake, dashboards and reports, notifications.

**Not in scope for now:** mobile app (the web console must work on phones), customer management,
task management, migration of data from an older system.

## 2. Users and roles

| Role | Sees | Can do |
|---|---|---|
| Super admin | All clients | Manage clients, branches, users and leads |
| Client admin | Own client | Manage branches, users and leads |
| Manager | Own branch | Assign and reopen leads |
| Telecaller | Own and unassigned leads in their branch | Take, call, follow up, close |

## 3. Technology

| Layer | Choice |
|---|---|
| Console | Next.js, TypeScript, Tailwind CSS, shadcn/ui |
| API | NestJS, REST, TypeScript |
| Database | PostgreSQL, Prisma, Prisma Migrations |
| Sign-in | Argon2id, short-lived JWT, rotating refresh tokens, HTTP-only cookies |
| Hosting | Console and API as subdomains of one domain, outside Lovable. Provider not chosen |

## 4. Where we are

| Done | Branch | On GitHub |
|---|---|---|
| First console screens | `feature/admin-ui` | Yes |
| CI and local fixes | `chore/housekeeping-ci` | Yes |
| Database schema with Prisma | `feat/database-prisma` | Yes |
| API validation, errors, logging, rate limits | `feat/api-hardening` | Yes |
| Sign-in and roles | `feat/auth` | Yes |
| Clients, branches, users | `feat/organisation` | Yes |
| Leads, assignment, follow-ups | `feat/leads` | **No** |
| Design foundation (shadcn/ui, phone layout) | `feat/ui-foundation` | **No** |

The branches build on each other and none is merged into `main`. CI has been simulated locally;
its results on GitHub have not been checked.

## 5. Plan

Each phase ends with tests passing, a browser check, updated docs and a pull request.

| # | Phase | Work | Done when | Needs first |
|---|---|---|---|---|
| A | Merge what is built | Push the last two branches, open pull requests in order, protect `main` | `main` has everything and CI is green on GitHub | Approval to push |
| B | Shared patterns | Field-level form errors, confirm dialogs, toast messages, consistent loading and empty states | No browser alerts remain | |
| C | Screen redesign | Rebuild each screen on the shared patterns | Every screen works for each role on desktop and phone | B |
| D | Telecaller on the phone | "My day" screen, tap to call, quick outcome entry | A telecaller works a day's calls on a phone | C |
| E | Account and editing gaps | Edit lead details, change a user's role or branch, change and reset password, settings, pagination of staff and client lists | An admin needs no database access for daily work | Email provider for resets |
| F | Meta and Pabbly intake | Signed webhook, field mapping, event log, repeat-safe imports, routing queue | A test Meta lead reaches the right branch | Meta and Pabbly access |
| G | Reports | Staff performance, conversion, leaderboard, exports | Report figures match the lead lists | Agreed metrics |
| H | Notifications | In-app and web push, due and missed follow-up alerts, scheduled jobs | Staff receive reminders on time | Notification channel |
| I | Production readiness | Dockerfiles, staging, HTTPS, trusted proxy settings, backups with a tested restore, monitoring, error tracking, console content security policy | Staging restore and rollback are rehearsed | Domain, hosting |
| J | Quality and release | End-to-end browser tests in CI, security review, performance and accessibility checks, pilot | A pilot client uses it for one week | I |

**Order:** A, B, C, D first. F can start as soon as access is available. Start I early, because
hosting and domain choices affect it. Nothing is deployed without approval.

The original plan targeted 8 weeks plus 2 of contingency. It assumed a mobile app and an existing
system, so that timeline needs to be estimated again.

## 6. Risks

| Risk | Effect | Action |
|---|---|---|
| Nothing merged into `main` | Long branch stack gets harder to review | Do phase A now |
| No Meta or Pabbly access | Intake cannot be built or tested | Request early |
| Hosting and domain undecided | Blocks staging and sign-in cookie settings | Decide before phase I |
| Rate limits are held in memory | Wrong with several API instances | Use a shared store if scaling out |
| Client separation relies on API query filters | A missed filter could expose data | Isolation tests for every new endpoint; consider row-level security |
| Prisma tooling dependency advisory (`effect`) | Reported high severity | Recheck at each Prisma release |

## 7. Decisions needed

1. Which domain and hosting provider?
2. May a telecaller reopen a sold or lost lead? Currently only managers and admins can.
3. Do you have Meta and Pabbly access, and what fields do they send?
4. Which reports matter most?
5. Logo, brand colours and font? The current ones are placeholders.
6. How should staff be notified: email, WhatsApp, browser push?
