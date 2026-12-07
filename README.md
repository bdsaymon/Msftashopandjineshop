# MSFTA SHOP — Admin

TanStack Start + Vite admin panel for MSFTA SHOP, backed by Supabase.

Self-hosted: no third-party platform wrapper, the vite plugins are wired
directly in `vite.config.ts`.

## Development

```bash
npm install
npm run dev        # vite dev — http://localhost:8080
```

## Build

```bash
npm run build      # production build → dist/
npm run preview    # serve the production build
npm run build:dev  # development-mode build
```

## Quality

```bash
npx tsc --noEmit   # type check
npm run lint       # eslint
npm run format     # prettier
```

## Environment

Copy `.env.local` and fill in real values. Never commit secrets.

| Variable | Used by |
|---|---|
| `VITE_SUPABASE_URL` | browser client |
| `VITE_SUPABASE_PUBLISHABLE_KEY` | browser client (anon, RLS active) |
| `SUPABASE_URL` | SSR / route handlers |
| `SUPABASE_PUBLISHABLE_KEY` | SSR auth middleware |
| `SUPABASE_SERVICE_ROLE_KEY` | server only — bypasses RLS |

## Database

Migrations live in `supabase/migrations`. Project ref is set in
`supabase/config.toml`.

## Retired files

`.lovable-bak/` holds files retired from the app, kept for recovery only.
Do not import from it.