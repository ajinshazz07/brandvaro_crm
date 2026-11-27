# Web console

Next.js 16 (App Router) + TypeScript + Tailwind CSS 4 + shadcn/ui (Radix, "Nova" style).
Run it from the repository root with `npm run dev`; see [docs/running-locally.md](../../docs/running-locally.md).

## Design system

| What | Where |
|---|---|
| Colours, radius, fonts (design tokens) | `src/app/globals.css` (`:root`, and `.dark`, not switched on yet) |
| Brand colour | `--primary` in `globals.css` |
| Lead status colours | `--status-*` in `globals.css`, used by `StatusBadge` |
| shadcn/ui components (generated, editable) | `src/components/ui/` |
| Console building blocks (page title, tables, badges, notices) | `src/components/ui.tsx` |
| Forms and action buttons | `src/components/forms.tsx` |
| App shell: sidebar, phone menu, brand mark | `src/app/(console)/layout.tsx`, `src/components/Nav.tsx`, `MobileMenu.tsx`, `Brand.tsx` |

Rules:

- Use theme colours (`bg-card`, `text-muted-foreground`, `bg-primary`…), never fixed ones like `slate-500`,
  so a brand change is one edit in `globals.css`.
- Add components with `npx shadcn@4.23.0 add <name>`, then check `package.json`: pin new
  packages to an exact version at least two weeks old.
- `shadcn` is a development dependency: only its stylesheet is used, at build time.
- Every screen works from 360px wide upward without sideways scrolling.

The logo is a placeholder (`Brand.tsx`) until there is a real one.

## Data

Server components read from the API with `src/lib/api.ts`, as the signed-in user. Changes go
from the browser through `apiSend` in `src/lib/session.ts`. Types shared with the API are in
`src/lib/api-types.ts`.
