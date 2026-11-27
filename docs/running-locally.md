# Running the project on your Mac

## First time only
1. Install Node.js 24+ and Docker Desktop.
2. From the project root: `npm run setup`

## Every time
1. Open Docker Desktop and wait until it is running.
2. From the project root: `npm run dev`
3. Open http://localhost:3000
4. Stop with **Ctrl+C**. `npm run stop` also stops the database (data is kept).

## How the pieces connect

```
Browser -> Console (Next.js, :3000) -> API (NestJS, :4000) -> PostgreSQL (Docker, :5433)
```
Today the console only asks the API whether it is healthy (the dot in the sidebar).
Everything else on screen is sample data from `apps/admin/src/lib/sample-data.ts`.

## When something goes wrong
Run `npm run doctor` first. It names the problem and the fix.

| What you see | Cause | Fix |
|---|---|---|
| `Docker running` FAIL | Docker Desktop is closed | Open it, wait, retry |
| `Port ... free` FAIL | An earlier run is still going | `lsof -i :3000` shows the process; `kill <PID>` |
| Red dot: "API not reachable" | The API is not running | Read the `[api]` lines in the terminal |
| Red dot: "database down" | PostgreSQL stopped | `docker compose up -d` |
| `role "crm" does not exist` | The API reached a different PostgreSQL | `DATABASE_URL` must use `127.0.0.1:5433` |
| `Invalid environment` | Wrong value in `apps/api/.env` | Compare with `.env.example` |
| `Cannot find module` | Packages missing after a pull | `npm run setup` |
| Odd Next.js errors after moving files | Stale cache | Stop, `rm -rf apps/admin/.next`, start again |

## Where to change things

| To change | Edit |
|---|---|
| A screen | `apps/admin/src/app/(console)/<name>/page.tsx` |
| The sidebar menu | `apps/admin/src/components/Nav.tsx` |
| Shared table, badges, headings | `apps/admin/src/components/ui.tsx` |
| Sample data | `apps/admin/src/lib/sample-data.ts` |
| How screens get data | `apps/admin/src/lib/data.ts` |
| An API endpoint | `apps/api/src/` |

## Before pushing
`npm run check` runs the API checks and builds the console.
