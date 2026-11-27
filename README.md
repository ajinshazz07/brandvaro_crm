# Brandvaro CRM (Auto Lead Pro)

Multi-tenant lead management platform: mobile apps for telecallers, a web admin
console, and a REST API on PostgreSQL. See [docs/project-overview.md](docs/project-overview.md).

## Structure

| Folder | What | Status |
|---|---|---|
| `apps/admin` | Web admin console: Next.js + TypeScript + Tailwind | Screens built with sample data |
| `apps/mobile` | Mobile app: React Native + Expo + TypeScript | Scaffolded |
| `apps/api` | Backend API: NestJS + PostgreSQL | Foundation: config, database connection, health checks |
| `docs` | Project overview and decisions | |

Each app has its own `package.json` and `node_modules`, so the mobile and web
toolchains don't conflict.

## Running

```bash
npm run setup   # first time
npm run dev     # database + API + console at http://localhost:3000
```

To sign in, create a super admin once, with the database running:
`cd apps/api && npm run create-admin -- you@example.com "Your Name"`.
Open the console as `localhost`, not `127.0.0.1`, or the sign-in cookie is not shared.

Troubleshooting: [docs/running-locally.md](docs/running-locally.md).
The mobile app runs separately: `cd apps/mobile && npm start`.

## Working agreement

All changes go through pull requests, are tested on staging before production,
and AI-generated code is reviewed and understood before merging.
