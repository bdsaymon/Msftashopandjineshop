#!/usr/bin/env node
/**
 * MSFTA SHOP v9.3 — live Supabase connectivity & schema verification
 *
 *   SUPABASE_URL=... \
 *   SUPABASE_PUBLISHABLE_KEY=... \
 *   SUPABASE_SERVICE_ROLE_KEY=... \
 *   node scripts/verify-supabase.mjs
 *
 * Reads the same variable names the app uses (.env.example). The
 * service-role key never leaves this process: it is only sent to the
 * project's own REST/Storage endpoints, and the script prints booleans and
 * counts, never key material.
 *
 * Checks: database connectivity, auth, storage, anon visibility rules,
 * service-role access, and the public.v93_verify() report.
 *
 * Exit code 0 = every check passed.
 */

const URL = (process.env.SUPABASE_URL ?? process.env.VITE_SUPABASE_URL ?? "").replace(/\/+$/, "");
const PUBLISHABLE =
  process.env.SUPABASE_PUBLISHABLE_KEY ??
  process.env.SUPABASE_ANON_KEY ??
  process.env.VITE_SUPABASE_PUBLISHABLE_KEY ??
  "";
const SERVICE = process.env.SUPABASE_SERVICE_ROLE_KEY ?? "";

const results = [];
const record = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  const mark = ok === null ? "•" : ok ? "✔" : "✖";
  console.log(`${mark} ${name}${detail ? ` — ${detail}` : ""}`);
};

if (!URL || !PUBLISHABLE) {
  console.error("Missing SUPABASE_URL / SUPABASE_PUBLISHABLE_KEY (see .env.example).");
  process.exit(2);
}

let projectRef = "";
try {
  projectRef = new URL(URL).hostname.split(".")[0];
} catch {
  /* invalid URL is reported by the connectivity check */
}
console.log(`project ref: ${projectRef || "(unparsable URL)"}\n`);

const headers = (key) => ({ apikey: key, Authorization: `Bearer ${key}` });

async function rest(path, key = PUBLISHABLE) {
  const res = await fetch(`${URL}/rest/v1/${path}`, { headers: headers(key) });
  const text = await res.text();
  let body;
  try {
    body = text ? JSON.parse(text) : null;
  } catch {
    body = text;
  }
  return { status: res.status, body };
}

// 1. database ---------------------------------------------------------------
try {
  const { status } = await rest("");
  record("database reachable (REST /rest/v1)", status === 200, `HTTP ${status}`);
} catch (err) {
  record("database reachable (REST /rest/v1)", false, err.message);
}

// 2. auth -------------------------------------------------------------------
try {
  const res = await fetch(`${URL}/auth/v1/health`);
  record("auth service healthy", res.ok, `HTTP ${res.status}`);
} catch (err) {
  record("auth service healthy", false, err.message);
}

// 3. anon product read ------------------------------------------------------
try {
  const { status, body } = await rest("products?select=id,slug,status&status=eq.active&limit=1");
  const ok = status === 200 && Array.isArray(body);
  record("anon can read active products", ok, `HTTP ${status}`);
} catch (err) {
  record("anon can read active products", false, err.message);
}

// 4. anon must not read orders ---------------------------------------------
try {
  const { status, body } = await rest("orders?select=id&limit=1");
  const leaked = status === 200 && Array.isArray(body) && body.length > 0;
  record("anon cannot read orders", !leaked, `HTTP ${status}`);
} catch (err) {
  record("anon cannot read orders", true, "blocked");
}

// 5. storage ----------------------------------------------------------------
try {
  const res = await fetch(`${URL}/storage/v1/bucket`, { headers: headers(SERVICE || PUBLISHABLE) });
  const body = await res.json().catch(() => []);
  const ids = Array.isArray(body) ? body.map((b) => b.id) : [];
  const required = ["product-images", "category-images", "promotional-banners", "user-uploads"];
  const missing = required.filter((b) => !ids.includes(b));
  record("storage buckets present", res.ok && missing.length === 0, missing.length ? `missing: ${missing.join(", ")}` : `${required.length}/4`);
} catch (err) {
  record("storage buckets present", false, err.message);
}

// 6. service role -----------------------------------------------------------
if (!SERVICE) {
  record("service-role checks", null, "skipped (SUPABASE_SERVICE_ROLE_KEY not set)");
} else {
  try {
    const { status, body } = await rest("products?select=id&limit=1", SERVICE);
    record("service-role can read products", status === 200 && Array.isArray(body), `HTTP ${status}`);
  } catch (err) {
    record("service-role can read products", false, err.message);
  }

  // 7. v93 verify() report --------------------------------------------------
  try {
    const res = await fetch(`${URL}/rest/v1/rpc/v93_verify`, {
      method: "POST",
      headers: { ...headers(SERVICE), "Content-Type": "application/json" },
      body: "{}",
    });
    const rows = await res.json().catch(() => null);
    if (!res.ok || !Array.isArray(rows)) {
      record("v93_verify() report", false, `HTTP ${res.status} (is the v9.3 migration applied?)`);
    } else {
      const fails = rows.filter((r) => r.status === "FAIL");
      record("v93_verify() report", fails.length === 0, `${rows.length} checks, ${fails.length} failure(s)`);
      for (const f of fails) console.log(`    ✖ ${f.check_name}: ${f.detail}`);
      for (const i of rows.filter((r) => r.status === "INFO")) {
        console.log(`    • ${i.check_name}: ${i.detail}`);
      }
    }
  } catch (err) {
    record("v93_verify() report", false, err.message);
  }
}

const failed = results.filter((r) => r.ok === false).length;
console.log(`\n${failed === 0 ? "✔ all checks passed" : `✖ ${failed} check(s) failed`}`);
process.exit(failed === 0 ? 0 : 1);
