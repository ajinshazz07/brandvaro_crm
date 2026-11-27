# Auto Lead Pro: project overview

Source: *Auto Lead Pro — Development Timetable & Project Execution Plan*, prepared for
Brandvaro Innovations Pvt. Ltd.

## Decisions of 27 November 2026

These override the plan summarised below where they differ.

- The product is built from scratch. No old application data is migrated.
- No mobile app for now. The web console must work well on phones.
- No customer or task management in the first release.
- Hosting is not decided.

## What it is

A **multi-tenant lead management CRM** for sales teams that work leads by phone.
Leads arrive from Meta ads (via a Meta intake service and Pabbly), are routed to the
right client and branch, and are worked by telecallers on a mobile app: pick a lead,
call, record the outcome, schedule follow-ups and close the sale. Managers and admins
use a web console and dashboards.

This is a **rebuild of an existing application** with substantial business logic and
live data. Clients are migrated one at a time, with the old app kept read-only during
the transition.

## Users and tenancy

- **Tenants:** clients, each with branches and staff.
- **Roles named in the plan:** telecaller, head telecaller, admin. Other roles are
  implied ("test accounts for each user role") and must be confirmed.
- Every role may only see its authorised data; role and tenant security is tested
  explicitly.

## Technology stack

| Layer | Technology |
|---|---|
| Mobile apps (iOS, Android) | React Native + Expo + TypeScript |
| Web admin console | Next.js (React) + TypeScript |
| Backend API | Node.js + NestJS |
| Database | PostgreSQL |
| Auth | Secure role-based authentication |
| API style | REST |
| Push notifications | Firebase Cloud Messaging |
| Source control | GitHub (company organisation), pull requests only |
| Hosting | Company-owned hosting and cloud infrastructure |

## Feature modules

| Module | Scope |
|---|---|
| Foundation | Repo, schema review, API foundation, login, roles and tenant permissions, CI |
| Lead management | Inbox, details, add lead, pick and assign, activity timeline |
| Calling and follow-up | Call flow, outcome recording (transactional), follow-up scheduling, Today and Missed screens, calendar, sale closure, server-side status rules |
| Lead intake | Meta intake, Pabbly, field mapping, duplicate detection, needs-routing review queue |
| Admin console | Clients, branches, staff, integrations |
| Dashboards and reports | Central metrics service, role dashboards, lead stats, staff performance and leaderboard, exports |
| Notifications | Firebase push, due and missed follow-up alerts, scheduled jobs, head telecaller workflow |
| Release and migration | Security and performance tests, store submission, pilot, parallel run, client-by-client migration |

## Timeline: 8 weeks + 2 weeks contingency

| Week | Focus | Milestone |
|---|---|---|
| Before 1 | Access, environments, test accounts, review existing app | Environment ready, architecture agreed |
| 1 | Foundation and authentication | Every role logs in and sees only its data |
| 2 | Lead management | A telecaller picks and opens a lead on a phone |
| 3 | Calling and follow-up | Full call → follow-up → sale cycle works |
| 4 | Lead intake and admin console | A test Meta lead reaches the right branch; unresolved leads are reviewable |
| 5 | Dashboards and reports | Every dashboard tile matches its list and the database |
| 6 | Notifications and operations | Real staff receive and open push notifications |
| 7 | Testing and release prep | Both apps submitted to the stores |
| 8 | Pilot and migration prep | Pilot client runs on the new app for one week |
| 9–10 | Contingency and rollout | All clients migrated; old app switched off |

## Ways of working

- Daily: review blockers, AI-assisted development, testing and code review, a written
  report (done, in progress, blockers, next priorities).
- Weekly: a working test build and a Friday demo.
- All changes via GitHub pull requests; staging before production.
- Automated tests for permissions, lead routing and dashboard accuracy.
- AI-generated code must be reviewed, tested and understood before merging.

## Key conditions and risks

- 8 weeks is a **target, not a guarantee**: it depends on access, stable requirements,
  migration complexity, integration availability and client testing.
- **Understand the existing rules before rebuilding screens.** The existing app's
  business logic is the specification.
- App store review (iOS especially) can add delay; weeks 9–10 absorb this.

## Open questions before Week 1

1. Migration approach (the API uses NestJS).
2. Access to the existing application, its database and the handover blueprint.
3. Full list of roles and what each can see and do.
4. Lead status rules and routing rules (client → branch → telecaller).
5. Meta and Pabbly access and the field mappings in use today.
6. Company GitHub organisation, hosting and Firebase project access.
