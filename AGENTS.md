# AGENTS.md

MSFTA SHOP — admin app (msfta-admin).

Self-hosted TanStack Start + Vite on a Supabase project. No third-party
platform wrapper: the vite plugins are wired up directly in `vite.config.ts`.

## Conventions

- Package manager: npm.
- Type check before commit: `npx tsc --noEmit`.
- Build: `npm run build` (output goes to `dist/`).
- Dev: `npm run dev` (port 8080).
- Secrets live in `.env.local` only, never hard-coded.
- `.lovable-bak/` holds retired files kept for recovery. Do not import from it.