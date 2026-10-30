import { createClient } from "@supabase/supabase-js";
import type { Database } from "../integrations/supabase/types.ts";

/** Anonymous (publishable-key) client for public SSR reads. RLS applies as `anon`. Call only inside handlers. */
export function publicDb() {
  const url = (process.env["SUPABASE_URL"] ?? process.env["VITE_SUPABASE_URL"])!;
  const key = (process.env["SUPABASE_PUBLISHABLE_KEY"] ?? process.env["VITE_SUPABASE_PUBLISHABLE_KEY"] ?? process.env["VITE_SUPABASE_ANON_KEY"])!;
  return createClient<Database>(url, key, {
    auth: { persistSession: false, autoRefreshToken: false, storage: undefined },
    global: {
      fetch: (input, init) => {
        const h = new Headers(init?.headers);
        if (key.startsWith("sb_") && h.get("Authorization") === `Bearer ${key}`) h.delete("Authorization");
        h.set("apikey", key);
        return fetch(input, { ...init, headers: h });
      },
    },
  });
}
