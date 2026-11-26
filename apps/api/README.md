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
npm run typecheck && npm run lint && npm test && npm run test:e2e && npm run build
```

## Layout

| Path | Purpose |
|---|---|
| `src/config` | Environment variables, validated at startup |
| `src/database` | PostgreSQL connection pool |
| `src/health` | Health checks |

## Not built yet

Login, roles and tenant permissions (Week 1). Before that, decide:
- ORM and migration tool, after reviewing the existing database schema
- Whether the existing schema is kept or migrated
