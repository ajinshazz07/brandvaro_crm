# Dashboard: implementation plan

> **Update, 1 Dec 2026:** the user widened this to the whole Overview page. Phase 2 sections are built too.
> Not built: remembering the chosen branch, web notification banner, admin links. Still open: comparing numbers with a manager or owner account.

**Goal:** the mobile dashboard looks and counts like the web Branch Dashboard, loads without timeouts, and fits a phone.
**Design source:** web screenshot of 1 Dec 2026, 15:50, and the web source (`Dashboard.tsx` > `ClientDashboard`).
**Architecture:** Screen > `DashboardCubit` > `DashboardRepository` > existing Supabase functions. No new state library.
**Not allowed:** changes to the web app, schema, functions, RLS or production data. Figma designs use invented sample data only.

## Facts found on 1 Dec 2026
- The signed-in account is `viewer`, linked to one client and one branch. Sign-in works.
- The current dashboard fails: of 8 separate counts, 4 always end in HTTP 500 (`57014 statement timeout`, about 8 s each). They repeat on a timer, so the app keeps loading the live database.
- Probable cause: `LeadMetrics._scope` adds no client or branch filter for `viewer` and `area_manager`, so row level security is checked across the whole table. The web always passes the client. Task 1 proves or rejects this.
- `viewer` has no general SELECT policy on `leads`, so zeros are expected for this account. Final checks need a manager or owner account.
- A count response has no body, so the error text is blank on screen.

## Scope
| Section | Content | Source |
|---|---|---|
| Header | client · brand, "Branch Dashboard" (owner: "Dealership Dashboard"), branch picker | `clients`, `branches` |
| Quick actions | Refresh; Add Lead (hidden for viewer) | existing screen |
| Business performance | Revenue MTD, Sale Closed MTD, Bookings, Conversion % | `lead_aggregate_counts` |
| Operational health | New Today, Active Pipeline, Not Contacted, Hot Action Required | same call |
| Risk indicators | Overdue (delayed + missed), Team Performance | same call; `dashboard_team_performance` |
| Action Required | Hot, Overdue, Not contacted, Stale picks | same call; one stale-pick count |

Roles: owner, manager, area manager, viewer. Super admin and BDM reuse it with their own client scope; their network view is a later phase. Telecaller and head telecaller keep their workboard content and get the new theme.
Left out: View Reports, Add Staff, Import Leads (no mobile screens); Integrity alerts (the web passes no value, always 0); language, install, sidebar.
Phase 2: month sales, branches overview, top performers, briefing, analytics charts.

## Screenshot check (user confirmed this image as the design source)
| In the image | On the phone |
|---|---|
| Sidebar: logo, Overview, Leads, Reports, Sign out | Logo in the app bar; bottom navigation for Dashboard and Leads; Sign out stays in Settings; Reports later |
| Profile chip: initials, name, role | Initials avatar in the app bar, opens Settings (name and role are there) |
| Session info card | Left out |
| Global search | Left out; the Leads tab already searches |
| Bell, language, install | Left out (no mobile feature yet). Theme follows the phone |
| "LOADING…" above the title | Client and brand name. The web shows "Loading…" forever when it gets no client; mobile shows the branch name or nothing |
| Bookings tile in gold | Mouse hover state (the status bar shows its link). Normal tile on the phone; gold is the pressed state |
| Info icons: Sale Closed, Bookings, New Today, Not Contacted | Kept: tap opens a short explanation |
| Red border on Hot, amber border on Overdue, delayed and missed pills | Kept |
| Values: gold Revenue, Bookings, New Today; green Sale Closed, Conversion; white Pipeline; amber Not Contacted | Kept |
| Team Performance "—" | Kept when there is no data |
| Action Required, "What needs you now", 5 tiles | Kept as 4 full-width rows; Integrity alerts left out (web value is always 0) |

## Number rules (copied from the web)
- Revenue: "—" when 0 (the function returns 0 today). Conversion: `round(closed / total * 100)`, 0% when total is 0.
- Overdue = `delayed_followup + missed_followup`. Hot card: `hot`, with `hot_pending` "need immediate attention".
- Pass `p_client_ids` always when known; `p_branch_ids` = chosen branch, else a manager's own branches, else null.
- Unknown is never shown as 0: skeleton on first load, "—" plus a banner on failure, old values kept during refresh **for the same scope only**.

## Design tokens (from the web CSS)
| Token | Dark | Light |
|---|---|---|
| background | `#0D0D0D` | `#FBFAF8` |
| card | `#141414` | `#FFFFFF` |
| secondary | `#1F1F1F` | `#F3F1ED` |
| input | `#242424` | `#F7F5F3` |
| border | `#322F29` | `#E3E1DD` |
| foreground | `#F8F6F2` | `#1A1A1A` |
| mutedForeground | `#ADA89F` | `#666666` |
| primary | `#E1B137` | `#C8981E` |
| goldBright | `#F5CA47` | `#F4C025` |
| success | `#28BD5F` | `#28BD5F` |
| warning | `#F69E23` | `#F69E23` |
| destructive | `#E23636` | `#E23636` |
| info | `#3D99F5` | `#3D99F5` |

Font Inter, bundled (no network fetch). Radius 12. Card 1 px border. Spacing 4/8/12/16/24. Section label 10–11 px, uppercase, letter-spacing 2. Value 28 px bold, tabular figures. Touch target at least 48. Follow the system theme; dark matches the screenshot.

## Phone layout
Header > picker (full width) > actions > three labelled groups > Action Required. KPI grid 2 columns (1 when text scale is above 1.3 or width is below 320, 4 on tablets). Risk cards and Action rows full width. Bottom navigation stays: Dashboard, Leads, Today, Settings.

## Tasks
### 0. Safety
- [ ] Stop the running app. Commit the current work on a branch (needs approval).

### 1. Fix loading first (TDD)
Files: `lib/repositories/lead_metrics.dart`, `lib/core/api.dart`, `lib/features/workboard/workboard_cubit.dart`, tests.
- [ ] Failing tests: viewer and area manager queries carry `client_id`; viewer also `branch_id` when set; a blank database message becomes readable; two refreshes never overlap; three failures pause polling until Retry.
- [ ] Implement. Poll every 60 s, only while the app is in the foreground and the tab is visible.
- [ ] Measure on the emulator. Pass: no 57014, every call under 3 s. If it still times out, stop and report: a database change needs approval.

### 2. Figma design (Figma MCP)
- [ ] Load `figma-use`, `figma-generate-library` and `figma-generate-design`. Create file "Auto Lead Pro Mobile", then a session.
- [ ] Variables: the tokens above, Dark and Light modes. Text styles.
- [ ] Components: KpiCard (6 tones; loading, value, unknown, pressed; optional info icon), HotCard, OverdueCard, TeamCard, ActionRow, BranchPicker, SectionLabel, ErrorBanner, BottomNav.
- [ ] Frames, 412 x 915: dark loaded, light loaded, loading, error with old values, all zero, large text, branch sheet.
- [ ] Screenshot each frame and compare with the reference. **Gate: user approves before any UI code.**

### 3. Theme
Create `lib/core/theme/app_colors.dart` (ThemeExtension), `app_theme.dart`, Inter assets. Modify `main.dart`, `pubspec.yaml`.
- [ ] Test token values and text contrast (4.5:1). Restyle shared widgets without changing behaviour.

### 4. Data
Create `lib/models/dashboard.dart`, `lib/repositories/dashboard_repository.dart`.
- `DashboardScope(clientIds, branchIds)` with value equality; `DashboardCounts.fromJson`; `TeamPerformance.fromJson`.
- `Future<DashboardCounts> counts(scope)`, `Future<TeamPerformance?> team(scope)`, `Future<int> stalePicks(scope)`, `Future<List<NamedItem>> branches()`.
- [ ] Tests: parsing numbers sent as text, missing values, scope per role, conversion with total 0.

### 5. State
Create `lib/features/dashboard/dashboard_cubit.dart`. State: scope, counts, team, stalePicks, refreshing, error per part.
- [ ] Tests: a late reply for an old branch is ignored; one part failing leaves the others; refresh keeps values; scope change clears them.
- [ ] Remember the chosen branch per user; drop it if no longer allowed.

### 6. Widgets and screen
Create `lib/features/dashboard/dashboard_page.dart` and `widgets/` (one file per component in task 2). Modify `home_shell.dart` to choose dashboard or workboard by role.
- [ ] Widget tests: each state, both themes, 320 px width, text scale 2.0, no overflow, screen reader labels.

### 7. Tile to list
Modify `lead_metrics.dart`, `lead_list_page.dart`, `lead_list_cubit.dart`: optional branch, new metrics `bookings` and `stale_picks`.
Revenue and Sale Closed > `sales_month`; New Today > `new_today`; Pipeline > `open`; Not Contacted > `uncontacted`; Hot > `hot_pending`; Overdue > `overdue`. Conversion and Team do not open a list.
- [ ] Test that every tappable tile maps to a known metric and passes the branch.

### 8. Verify
- [ ] `flutter analyze` clean, all tests pass, debug and release builds.
- [ ] Emulator screenshots against Figma, dark and light.
- [ ] Same account, same minute: every number equals the web. Manager or owner account required.
- [ ] At most 3 calls per refresh; none in the background.
- [ ] No writes were sent. Code review, then user acceptance.

## Done when
All task 8 checks pass and the user accepts the screen. Anything untested is listed, not assumed.

## Risks
| Risk | Response |
|---|---|
| Counts still slow after scoping | Stop, show evidence, propose a database change for approval |
| Viewer sees only zeros | Check with a manager or owner account |
| Figma starter limits | One file, one page; batch the work |
| Web changes its rules | Number rules live in one file with tests |
