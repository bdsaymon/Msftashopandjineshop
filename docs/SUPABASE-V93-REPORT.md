# MSFTA SHOP v9.3 — Supabase configuration report

Date: 2026-12-07
Scope: connect and complete the Supabase backend of the existing app without
changing the frontend design or rebuilding the application.

---

## 0. Status summary (read this first)

| Area | Status |
|---|---|
| Existing integration reviewed | ✅ done — 91 existing migrations, 67 tables, 156 policies audited |
| Migration set written and validated | ✅ 10 new migration files, applied to a real PostgreSQL 16 instance |
| Database tests | ✅ 6 acceptance suites + 84 verification checks pass |
| Product catalog import | ✅ 3 products / 15 packages / 2 offers, idempotent, validated |
| Frontend/env wiring fixed | ✅ publishable-key support, storage-key fix, typecheck + build pass |
| **Applied to the live Supabase project** | ❌ **blocked — no working credentials in this environment** |

**The live database was not modified.** The Supabase connector rejected every
call with `Authentication failed (401). Please reauthenticate.`, and this
sandbox has no outbound network access to `*.supabase.co` (only GitHub, npm and
PyPI are reachable). `.env.local` in the repository contains only
`placeholder` values, and no real key exists anywhere in the repo — so there
was nothing to connect with.

Everything below was therefore executed against a **real PostgreSQL 16 server**
with a Supabase-compatible `auth`/`storage`/role bootstrap, applying the whole
migration history in order and then the new migrations. That is a genuine
database test — not a plan — but it is not the same as being applied to your
production project. Section 12 lists exactly what remains.

---

## 1. Connected Supabase project reference

**Not verified.** Two different project refs appear in the repository, and
neither can be confirmed from this environment:

| Source | Value |
|---|---|
| `SUPABASE_SETUP.md` (project URL + ID) | `kwmglxcplwtnulqnftzz` |
| `src/integrations/supabase/client.ts` (old auth storage key) | `kwmglxcplwtnulqnftzz` |
| `supabase/config.toml` (`project_id`) | `yafqdernublglhicmmzj` |
| `.env.local` | `https://placeholder.supabase.co` (placeholder) |

`docs/SECURITY-HARDENING.md` already flagged this as unresolved. I did **not**
guess a credential or write one into the repo. The app no longer hardcodes a
ref: the auth storage key is now derived from `VITE_SUPABASE_URL`
(`sb-<ref>-auth-token`), so once the correct URL is set the client, the session
key and the project agree automatically.

`node scripts/verify-supabase.mjs` prints the resolved project ref before
running its checks, which settles the question definitively.

---

## 2. Tables created

New, additive tables (the storefront read path is unchanged):

| Table | Purpose |
|---|---|
| `product_packages` | normalized mirror of `products.packages` JSONB (label, price, original_price, stock, active, sort) |
| `product_images` | gallery per product; `products.image` remains the primary |
| `product_variants` | server / region / denomination variants with price deltas |
| `order_items` | one line per order, written by trigger |

Repaired tables that earlier migrations created but never finished configuring
(RLS enabled with **zero** policies, so they were deny-all even for admins):
`coupons`, `coupon_redemptions`, `inventory_movements`, `wallet_transactions`,
`wallet_refunds`, `payment_methods`.

`product_offers` is deliberately a **view** over `offers`, not a duplicate
table, with `security_invoker = on` so the underlying RLS still applies.

## 3. Tables updated

| Table | Added / changed |
|---|---|
| `products` | `original_price`, `sku`, `region_code`, `available_regions`, `server_options`, `requires_server`, `currency`, generated `is_active`; full unique index on `slug` |
| `categories` | `title`, `subtitle`, `description`, `image_url`, `icon`, `sort_order`, generated `is_active` |
| `offers` | `discount_percent`, `original_price`, `offer_price`, `starts_at`, `ends_at`, `is_active`, `banner_url`, `coupon_code`, `sort_order` |
| `orders` | `order_number` (sequence-backed), `product_id`, `package_id`, `quantity`, `subtotal`, `discount_amount`, `final_amount`; indexes on user/status/payment/product |
| `payment_gateways` | `requires_manual_verification` (default true) |

Existing columns were **never dropped or renamed**, so current queries keep
working. `orders.price` remains the authoritative charged amount; the new
numeric columns are derived from it.

## 4. Migrations created

| File | Purpose |
|---|---|
| `20261005000000_restore_security_helpers.sql` | restore `has_role` / `is_super_admin` before the October migrations that call them |
| `20260818071000_products_slug_full_unique.sql` | full (non-partial) unique index on `products.slug` so `ON CONFLICT (slug)` seeds work |
| `20261128000000_fix_content_revision_trigger.sql` | fix `log_content_revision()` before the November order migration |
| `20261207140000_v93_security_helpers.sql` | `is_admin()`, `is_current_user_admin()`, `touch_updated_at()`, self-role-change guard |
| `20261207140100_v93_catalog_completion.sql` | catalog tables, columns, package/image/offer sync triggers, `expire_stale_offers()` |
| `20261207140200_v93_orders_coupons_wallet.sql` | order line items, order numbers, totals, strict initial state, coupon expiry, `decrement_product_stock()` repair |
| `20261207140300_v93_storage_buckets.sql` | 4 buckets, public read, admin write, private per-user uploads |
| `20261207140400_v93_rls_policies.sql` | RLS for all 18 tables + storage |
| `20261207140500_v93_verification.sql` | `public.v93_verify()` — 84 self-checks |
| `20261207140600_v93_legacy_repairs.sql` | revision-trigger body, digital-codes trigger/indexes, dev test table, `rate_limit_hits` RLS |

One already-applied file was corrected in place because its statement could
never have run anywhere (PostgreSQL rejects `CREATE TRIGGER IF NOT EXISTS`):
`20260726094624_…` — replaced with `DROP TRIGGER IF EXISTS` + `CREATE
TRIGGER`. No other applied migration body was edited.

All new files are idempotent: `IF NOT EXISTS`, `CREATE OR REPLACE`,
`DROP POLICY IF EXISTS` + `CREATE POLICY`, guarded `DO` blocks. Nothing is
dropped except the empty developer test table `_topup_test`.

## 5. Migrations applied

Applied and verified **locally** against PostgreSQL 16.2 with a Supabase
bootstrap (`auth.users`, `auth.uid()/role()/jwt()`, `storage.buckets/objects`,
`anon`/`authenticated`/`service_role`):

- full history (91 existing files) + the 10 new files = 101 migrations, in timestamp order;
- new migrations: **0 errors**;
- remaining errors are environment-only and pre-existing: `pg_cron` not
  installed locally, `storage.policy` inserts in two 2026-08 bucket files (that
  table never existed in Supabase either), and one developer self-test insert.

Not applied to the live project — see section 12.

## 6. Row Level Security

RLS is enabled on all 18 requested tables (verified programmatically: 0 tables
with RLS disabled). 156 policies exist across the schema; per table:

`admin_access 3 · app_config 3 · categories 3 · coupons 2 ·
inventory_movements 2 · offers 3 · order_items 3 · orders 6 ·
payment_gateways 4 · payment_methods 4 · product_images 2 ·
product_packages 2 · product_variants 2 · products 3 · profiles 5 ·
user_roles 4 · wallet_refunds 4 · wallet_topups 4`

| Actor | Can do |
|---|---|
| `anon` | read **active** products, active categories, packages/variants/images of active products, **live** offers only, active payment methods. No orders, coupons, wallet, admin tables (no table grants at all). |
| `authenticated` (customer) | own profile (read/update), own orders (read/insert), own order items, own wallet rows, own refund requests, own uploads folder; request a role is blocked |
| admin (`is_admin()`) | full catalog, packages, prices, offers, coupons, orders, payments, refunds, inventory, roles, storage |

Admin rights are resolved server-side by `public.is_admin(uuid)`, which accepts
any of the three admin models this repo has used: `admin_access` (current),
`user_roles.role in ('admin','moderator')` (legacy), `super_admins.identifier`
(legacy single-admin gate). Self-role changes are blocked by
`trg_prevent_self_role_change` **and** by the absence of any non-admin write
policy on `user_roles`/`admin_access`.

## 7. Storage buckets

| Bucket | Public | Limit | Types |
|---|---|---|---|
| `product-images` | yes | 5 MB | jpeg, png, webp, avif, gif |
| `category-images` | yes | 2 MB | jpeg, png, webp, avif |
| `promotional-banners` | yes | 5 MB | jpeg, png, webp, avif, gif |
| `user-uploads` | **no** | 10 MB | jpeg, png, webp, avif, gif, pdf |

Writes to the three catalogue buckets require `is_admin()` plus an allowed
extension. `user-uploads` is per-user-folder (`<uid>/…`) for read/write/delete;
admins can read for support but not into another user's folder by default.
Size and MIME limits are enforced by the Storage API from the bucket settings,
extension checks are a second layer in the policies.

## 8. Authentication

Preserved as-is (no redesign): email/password sign-up, login, logout, password
recovery (`resetPasswordForEmail` with `emailRedirectTo`), PKCE session
persistence, and the `handle_new_user` → `profiles` trigger.

Two configuration defects were fixed in code:

1. `src/integrations/supabase/env.ts` read **only** `VITE_SUPABASE_ANON_KEY`,
   while the build and `.env.example` use `VITE_SUPABASE_PUBLISHABLE_KEY` — so a
   correctly configured publishable key was ignored. It now accepts both, plus
   the SSR `SUPABASE_*` names.
2. `client.ts` hardcoded `sb-kwmglxcplwtnulqnftzz-auth-token` as the storage
   key while `config.toml` names a different project — sessions written by the
   real project were invisible. The key is now derived from the configured URL.

Auth server settings (site URL, redirect allow-list, email confirmation) live
in the dashboard and could not be read: that is part of section 12.

## 9. Database functions and triggers

Added: `is_admin(uuid)`, `is_current_user_admin()`, `sync_product_packages()`,
`sync_product_primary_image()`, `sync_offer_state()`, `sync_coupon_state()`,
`expire_stale_offers()`, `expire_stale_coupons()`, `coupon_is_valid(text)`,
`finalize_order_row()`, `create_order_item_from_order()`,
`prevent_self_role_change()`, `v93_verify()`.

Restored (had been dropped while policies still referenced them): `has_role`,
`is_super_admin`, `decrement_product_stock`, `touch_updated_at`,
`log_content_revision` (corrected), `force_orders_initial_state` (strict).

Preserved untouched: `create_user_order` (7-arg, coupon + redeem),
`enforce_order_price_and_debit`, `create_wallet_topup`, `validate_coupon`,
`validate_redeem_discount`, `apply_redeem_credit`, `approve_wallet_topup`,
`try_credit_wallet_topup`.

Triggers: `trg_product_packages_touch`, `trg_product_variants_touch`,
`trg_sync_product_packages`, `trg_sync_product_primary_image`,
`trg_sync_offer_state`, `trg_offers_touch`, `trg_sync_coupon_state`,
`trg_coupons_touch`, `trg_orders_finalize_amount`, `trg_create_order_item`,
`trg_prevent_self_role_change`, `trg_force_orders_initial_state`,
`touch_digital_codes_updated_at`. No duplicates: every definition is
`DROP … IF EXISTS` + `CREATE` or `CREATE OR REPLACE`.

## 10. Product import results

Source: `https://jineshop.com/` (public product pages, checked 2026-12-07).
Only names, package labels and listed prices were taken — no JineShop artwork,
branding, account data or private API.

| Product | Status | Packages | Starting price |
|---|---|---|---|
| UniPin Voucher (BDT) | active | 9 | ৳23 |
| PUBG Mobile UC (JineShop listing) | inactive | 5 | ৳500 |
| Free Fire Weekly (price check required) | inactive | 1 | ৳158 |

2 historical offers (`SISTER25`, Free Fire ৳148) inserted as **inactive** —
current validity was not confirmed, so they must not be redeemable.

Verified in the local database: migration applies, re-running it is idempotent
(3 products / 15 packages / 2 offers before and after), every JSONB package is
mirrored into `product_packages` (9/5/1), and the slug unique index prevents
duplicates. `supabase/data/jineshop-catalog.json` is the reviewable source and
`npm run validate:catalog` rejects duplicates, non-numeric/zero prices,
unverified-but-active products, unknown category references and missing
source URLs (tested with a deliberately corrupted file — it fails as intended).

Nothing was invented: the two unverified products carry a `verificationNote`
and stay inactive until the owner confirms price and availability.

## 11. Security issues fixed

These were found in the existing migrations and would have affected the live
project:

1. **`has_role` / `is_super_admin` dropped but still referenced.** Migration
   `20260725071328` deleted both helpers; dozens of policies still call them, so
   those queries raise `function … does not exist`. Later migrations
   (`20261006090000`, `20261130000000`) aborted on their first admin policy,
   leaving tables with RLS enabled and **no policies** and no grants. Restored
   (self-only, non-enumerable) + all policies recreated.
2. **Infinite recursion on `super_admins`.** That table's SELECT policy queries
   `super_admins`. Because ~40 policies (profiles, orders, products, app_config…)
   subquery the same table, **every authenticated read of those tables failed**
   with `infinite recursion detected in policy`. Replaced with the SECURITY
   DEFINER predicate.
3. **Clients could self-verify an order.** `force_orders_initial_state()` used
   `coalesce(NEW.status,'pending')`, so a supplied `status='complete'` /
   `payment_status='verified'` passed through — skipping manual payment review.
   Now forced unconditionally for every non-`service_role` insert.
4. **Every catalog write was broken.** `log_content_revision()` used
   `array_agg(k)` over `jsonb_each(...)`, which has no `k` column, so every
   INSERT/UPDATE/DELETE on products, categories and offers raised
   `column "k" does not exist`.
5. **`CREATE TRIGGER IF NOT EXISTS`** (invalid SQL) aborted the digital-codes
   migration, so its trigger and four indexes never existed.
6. **Expired offers/coupons stayed active.** Now enforced by triggers, by the
   public read policy (`ends_at > now()`), and by sweep functions.
7. **Inactive catalog rows were world-readable** (`USING (true)` on products,
   categories, offers) and the partial slug index blocked every
   `ON CONFLICT (slug)` seed/import.

Also confirmed: the service-role key is only read in `*.server.ts`, never under
a `VITE_` prefix, and no key material is committed anywhere.

## 12. Remaining configuration requirements

To finish on the live project, in this order:

1. **Reconnect the Supabase app in Arena** (it is currently returning 401), or
   provide the project ref + publishable/service keys through your host's
   environment settings.
2. **Confirm the project ref** (`kwmglxcplwtnulqnftzz` vs `yafqdernublglhicmmzj`)
   — `node scripts/verify-supabase.mjs` reports it.
3. **Apply the migrations** in timestamp order (`supabase db push`, or paste
   each file into the SQL editor). They are idempotent, so re-running is safe.
4. **Set environment variables** (Vercel → Settings → Environment Variables):
   `VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY`,
   `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `SUPABASE_SERVICE_ROLE_KEY`
   (server-only), `VITE_SITE_URL`. Never commit them.
5. **Auth settings** (dashboard): Site URL `https://msfta.shop`, redirect
   allow-list limited to your own domains, email confirmation decision —
   see `SUPABASE_SETUP.md`.
6. **Seed the first admin** via `/admin/setup` or `scripts/seed-users.ts`
   (needs the service-role key), then confirm `admin_access` has the row.
7. **Optional**: schedule `select public.expire_stale_offers()` and
   `expire_stale_coupons()` with `pg_cron` (not present in this sandbox; the
   policies already hide expired rows without it).
8. **Regenerate types** after applying: `supabase gen types typescript` — the
   new columns/tables are not yet in `src/integrations/supabase/types.ts`
   (the app does not read them yet, so this is not blocking).
9. **Review the two unverified JineShop items** and activate them only after the
   owner confirms current price/availability.

---

## How to verify (after step 3)

```bash
# 1. live connectivity + 84 schema checks
SUPABASE_URL=... SUPABASE_PUBLISHABLE_KEY=... SUPABASE_SERVICE_ROLE_KEY=... \
  npm run verify:supabase

# 2. full behavioural test (RLS, coupons, ordering, wallet, stock) — rolls back
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/v93_backend_test.sql

# 3. report inside SQL
select * from public.v93_verify() where status <> 'PASS';

# 4. catalog data
npm run validate:catalog
```

## Evidence from this environment

- PostgreSQL 16.2, full migration history + 10 new files applied in order.
- `select * from v93_verify()` → **84 PASS, 0 FAIL, 4 INFO**
  (INFO = row counts: 7 active categories, active products, live offers,
  mirrored packages).
- `supabase/tests/v93_backend_test.sql` → all six suites pass:
  anon (active-only catalog, no financial access), customer (own data, coupon
  math 100 → 90, wallet 1000 → 910, stock 50 → 49, order row + line item,
  self-verification blocked, forged price replaced by 100), cross-customer
  isolation (0 foreign rows), admin (catalog update, coupon create, inventory
  RPC 40 → 50), storage (4 buckets with limits), `v93_verify()` clean.
- `npx tsc --noEmit` clean, `npm run build` succeeds, `eslint` clean on the
  files changed.
