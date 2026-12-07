import { createStart, createMiddleware } from "@tanstack/react-start";

import { renderErrorPage } from "./lib/error-page";
import { attachSupabaseAuth } from "./integrations/supabase/auth-attacher";
import { ensureRuntimeEnv } from "./lib/runtime-env-bridge.server";

const runtimeEnvMiddleware = createMiddleware().server(async ({ next }) => {
  // Admin-managed env overrides live in app_config. Load them before any
  // handler so the existing process.env reads pick up the current values.
  // BUG-2: ensureRuntimeEnv() এখন ৫s টাইমআউট + ফেল-ক্যাশ + লোকাল-মোড
  // স্কিপ করে — Supabase না পৌঁছালে রিকোয়েস্ট আর চিরতরে ঝুলবে না।
  await ensureRuntimeEnv();
  return next();
});

const errorMiddleware = createMiddleware().server(async ({ next }) => {
  try {
    return await next();
  } catch (error) {
    if (error != null && typeof error === "object" && "statusCode" in error) {
      throw error;
    }
    console.error(error);
    return new Response(renderErrorPage(), {
      status: 500,
      headers: { "content-type": "text/html; charset=utf-8" },
    });
  }
});

export const startInstance = createStart(() => ({
  functionMiddleware: [attachSupabaseAuth],
  requestMiddleware: [runtimeEnvMiddleware, errorMiddleware],
}));