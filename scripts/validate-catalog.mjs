#!/usr/bin/env node
/**
 * MSFTA SHOP v9.3 — catalog import validator
 *
 *   node scripts/validate-catalog.mjs [path/to/catalog.json]
 *
 * Default file: supabase/data/jineshop-catalog.json
 *
 * Fails (exit 1) when the file would let bad data into Supabase:
 *   - duplicate product slug / package label / category slug
 *   - missing or non-numeric prices, negative or zero prices
 *   - discount percentage outside 0..100
 *   - a product marked `active` that is not `verified` (unverified prices must
 *     never go on sale)
 *   - an unverified entry without a verificationNote
 *   - a category or product reference that does not exist
 *   - an image that is neither a bundled /public path nor an http(s) URL
 *   - a source URL missing for a verified item
 *
 * It prints the normalized package JSON that the SQL importer expects, so a
 * reviewer can diff it against the migration.
 */

import { readFileSync } from "node:fs";
import { resolve } from "node:path";

const file = resolve(process.argv[2] ?? "supabase/data/jineshop-catalog.json");
const errors = [];
const warnings = [];

const fail = (msg) => errors.push(msg);
const warn = (msg) => warnings.push(msg);

let data;
try {
  data = JSON.parse(readFileSync(file, "utf8"));
} catch (err) {
  console.error(`✖ cannot read JSON: ${err.message}`);
  process.exit(1);
}

const SLUG = /^[a-z0-9]+(?:-[a-z0-9]+)*$/;
const isPosNum = (v) => typeof v === "number" && Number.isFinite(v) && v > 0;
const isNonNegNum = (v) => typeof v === "number" && Number.isFinite(v) && v >= 0;

if (!Array.isArray(data.categories) || data.categories.length === 0) {
  fail("categories: must be a non-empty array");
}
if (!Array.isArray(data.products) || data.products.length === 0) {
  fail("products: must be a non-empty array");
}

// ---------------------------------------------------------------- categories
const categorySlugs = new Set();
for (const [i, c] of (data.categories ?? []).entries()) {
  const where = `categories[${i}]`;
  if (!c.slug || !SLUG.test(c.slug)) fail(`${where}: invalid slug "${c.slug}"`);
  if (!c.name?.trim()) fail(`${where}: name required`);
  if (c.slug && categorySlugs.has(c.slug)) fail(`${where}: duplicate category slug "${c.slug}"`);
  categorySlugs.add(c.slug);
  if (c.status && !["active", "inactive"].includes(c.status)) {
    fail(`${where}: status must be active|inactive`);
  }
}

// ------------------------------------------------------------------ products
const productSlugs = new Set();
const packageLabels = new Map();
const mirror = [];

for (const [i, p] of (data.products ?? []).entries()) {
  const where = `products[${i}] (${p.slug ?? "no-slug"})`;

  if (!p.slug || !SLUG.test(p.slug)) fail(`${where}: invalid slug`);
  if (productSlugs.has(p.slug)) fail(`${where}: duplicate product slug`);
  productSlugs.add(p.slug);

  if (!p.name?.trim()) fail(`${where}: name required`);
  if (!categorySlugs.has(p.categorySlug)) {
    fail(`${where}: categorySlug "${p.categorySlug}" not declared in categories`);
  }
  if (!["active", "inactive"].includes(p.status)) {
    fail(`${where}: status must be active|inactive`);
  }
  if (typeof p.verified !== "boolean") {
    fail(`${where}: verified must be true/false`);
  }
  if (p.verified && !p.sourceUrl) {
    fail(`${where}: verified item must carry its sourceUrl`);
  }
  if (!p.verified && !p.verificationNote?.trim()) {
    fail(`${where}: unverified item must explain why in verificationNote`);
  }
  // The rule that matters commercially: nothing unverified may go on sale.
  if (p.status === "active" && !p.verified) {
    fail(`${where}: active but not verified — unverified prices must stay inactive`);
  }
  if (!isNonNegNum(p.stock)) fail(`${where}: stock must be a number >= 0`);
  if (!isNonNegNum(p.discountPercent)) fail(`${where}: discountPercent must be >= 0`);
  if (p.discountPercent > 100) fail(`${where}: discountPercent must be <= 100`);

  if (p.image && !/^https?:\/\//.test(p.image) && !p.image.startsWith("/")) {
    fail(`${where}: image must be an http(s) URL or a /public path`);
  }

  if (!Array.isArray(p.packages) || p.packages.length === 0) {
    fail(`${where}: at least one package required`);
    continue;
  }

  const seen = new Set();
  for (const [j, pkg] of p.packages.entries()) {
    const pw = `${where}.packages[${j}]`;
    if (!pkg.label?.trim()) fail(`${pw}: label required`);
    if (seen.has(pkg.label)) fail(`${pw}: duplicate package label "${pkg.label}"`);
    seen.add(pkg.label);
    if (!isPosNum(pkg.price)) fail(`${pw}: price must be a positive number (got ${pkg.price})`);
    if (pkg.originalPrice !== undefined && !isPosNum(pkg.originalPrice)) {
      fail(`${pw}: originalPrice must be a positive number`);
    }
    if (pkg.originalPrice !== undefined && pkg.price > pkg.originalPrice) {
      warn(`${pw}: price ${pkg.price} is higher than originalPrice ${pkg.originalPrice}`);
    }
  }

  const labels = p.packages.map((pkg) => pkg.label);
  packageLabels.set(p.slug, labels);

  const cheapest = Math.min(...p.packages.map((pkg) => pkg.price));
  mirror.push({
    slug: p.slug,
    packages: p.packages.map((pkg) => ({ label: pkg.label, price: pkg.price })),
    startingPrice: cheapest,
    status: p.status,
  });
}

// -------------------------------------------------------------------- offers
for (const [i, o] of (data.offers ?? []).entries()) {
  const where = `offers[${i}] (${o.title ?? "no-title"})`;
  if (!o.title?.trim()) fail(`${where}: title required`);
  if (!["active", "inactive"].includes(o.status)) fail(`${where}: status must be active|inactive`);
  if (o.status === "active" && o.verified !== true) {
    fail(`${where}: active offer must be verified`);
  }
  if (o.productSlug && !productSlugs.has(o.productSlug)) {
    fail(`${where}: productSlug "${o.productSlug}" does not exist`);
  }
  if (o.discountPercent !== undefined) {
    if (!isNonNegNum(o.discountPercent) || o.discountPercent > 100) {
      fail(`${where}: discountPercent must be between 0 and 100`);
    }
  }
}

// -------------------------------------------------------------------- report
console.log(`catalog: ${file}`);
console.log(`  categories: ${data.categories?.length ?? 0}`);
console.log(`  products  : ${data.products?.length ?? 0}`);
console.log(`  packages  : ${[...packageLabels.values()].reduce((n, l) => n + l.length, 0)}`);
console.log(`  offers    : ${data.offers?.length ?? 0}`);
for (const p of mirror) {
  console.log(`    - ${p.slug} [${p.status}] ${p.packages.length} pkg, from ${p.startingPrice}`);
}

for (const w of warnings) console.warn(`⚠ ${w}`);

if (errors.length > 0) {
  console.error(`\n✖ ${errors.length} problem(s):`);
  for (const e of errors) console.error(`  - ${e}`);
  process.exit(1);
}

console.log("\n✔ catalog is valid");
