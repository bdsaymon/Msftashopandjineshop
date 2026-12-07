/**
 * Public (browser-safe) Supabase settings — the only Supabase variables the
 * storefront needs:
 *
 *   VITE_SUPABASE_URL
 *   VITE_SUPABASE_PUBLISHABLE_KEY   (new-style sb_publishable_… key)
 *   VITE_SUPABASE_ANON_KEY          (legacy name, still accepted)
 *
 * `import.meta.env.*` is replaced at build time (client + SSR bundles). The
 * `process.env` fallbacks only exist so SSR still works when a host injects
 * the same public variables at runtime. No secret is ever read here — the
 * service-role key is only used by *.server.ts modules via
 * `src/integrations/supabase/client.server.ts`.
 */

function readEnv(...names: string[]): string | undefined {
  const proc =
    typeof process !== "undefined"
      ? (process.env as Record<string, string | undefined>)
      : ({} as Record<string, string | undefined>);
  const viteEnv =
    (typeof import.meta !== "undefined" && import.meta.env
      ? (import.meta.env as unknown as Record<string, string | undefined>)
      : {}) ?? {};

  for (const name of names) {
    const value = viteEnv[name] ?? proc[name];
    if (value && value.trim() !== "") return value.trim();
  }
  return undefined;
}

export function getSupabasePublicEnv(): {
  url?: string;
  /** New-style key name. Equal to `anonKey` — both point at the same key. */
  publishableKey?: string;
  /** Legacy alias kept so older callers keep compiling. */
  anonKey?: string;
} {
  const url = readEnv("VITE_SUPABASE_URL", "SUPABASE_URL");
  const publishableKey = readEnv(
    "VITE_SUPABASE_PUBLISHABLE_KEY",
    "VITE_SUPABASE_ANON_KEY",
    "SUPABASE_PUBLISHABLE_KEY",
    "SUPABASE_ANON_KEY",
  );
  return { url, publishableKey, anonKey: publishableKey };
}

/** Project ref derived from the public URL (https://<ref>.supabase.co). */
export function supabaseProjectRef(url?: string): string {
  try {
    return new URL(url ?? getSupabasePublicEnv().url ?? "").hostname.split(".")[0] ?? "";
  } catch {
    return "";
  }
}

/** True when a value is missing or still an .env.example placeholder. */
export function isPlaceholderSupabaseValue(value: string | undefined): boolean {
  if (!value) return true;
  const v = value.trim().toLowerCase();
  return (
    v === "" ||
    v.includes("placeholder") ||
    v.includes("your_project_ref") ||
    v.includes("your_publishable_key") ||
    v.includes("your_anon_key")
  );
}

/** Public Storage URL for a file inside a bucket. */
export function supabasePublicObjectUrl(bucket: string, path: string): string {
  const base = (getSupabasePublicEnv().url ?? "").replace(/\/+$/, "");
  return `${base}/storage/v1/object/public/${bucket}/${path.replace(/^\/+/, "")}`;
}
