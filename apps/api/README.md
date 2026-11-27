# Backend API

NestJS 12 + TypeScript, REST, PostgreSQL.

## Run locally

```bash
docker compose up -d        # from the repository root: starts PostgreSQL
cd apps/api
cp .env.example .env
npm install
npm run start:dev           # http://localhost:4000/api/health
```

| Endpoint | Meaning |
|---|---|
| `GET /api/health` | The process is running |
| `GET /api/health/ready` | The database is reachable (503 if not) |

## Checks

```bash
npm run typecheck && npm run lint && npm test && npm run test:e2e && npm run test:db && npm run build
```

## Layout

| Path | Purpose |
|---|---|
| `src/config` | Environment variables, validated at startup |
| `src/database` | Prisma client |
| `prisma` | Schema and migrations |
| `src/health` | Health checks |

## Database

Prisma 7 with Prisma Migrations. Design: [docs/database-design.md](../../docs/database-design.md).

| Command | Does |
|---|---|
| `npm run db:migrate` | Create and apply a migration after editing the schema (local only) |
| `npm run db:deploy` | Apply committed migrations; the only command for staging and production |
| `npm run test:db` | Check the database rules against the `crm_test` database |

Check constraints and partial indexes are written by hand in the migration SQL.
Read every generated migration before committing it, so that none of them is dropped.
Never edit a migration that has been applied elsewhere.

## Not built yet

Login, roles and tenant permissions.
