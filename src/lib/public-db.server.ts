import { createClient } from "@supabase/supabase-js";
import type { Database } from "@/integrations/supabase/types";
import { fetchWithTimeout } from "./fetch-timeout";

/** Anonymous (publishable-key) client for public SSR reads. RLS applies as `anon`. Call only inside handlers. */
export function publicDb() {
  const url = process.env["SUPABASE_URL"]!;
  const key = process.env["SUPABASE_PUBLISHABLE_KEY"]!;
  return createClient<Database>(url, key, {
    auth: { persistSession: false, autoRefreshToken: false, storage: undefined },
    global: {
      fetch: (input, init) => {
        const h = new Headers(init?.headers);
        if (key.startsWith("sb_") && h.get("Authorization") === `Bearer ${key}`) h.delete("Authorization");
        h.set("apikey", key);
        return fetchWithTimeout(input, init, h, 12_000);
      },
    },
  });
}

export async function resolveMediaKindsByPath(
  sb: any,
  paths: Array<string | null | undefined>,
): Promise<Map<string, "image" | "video">> {
  const unique = [...new Set(paths.filter((p): p is string => Boolean(p)))];
  const map = new Map<string, "image" | "video">();
  if (!unique.length) return map;
  const { data, error } = await sb
    .from("media_assets")
    .select("storage_path,kind")
    .in("storage_path", unique);
  if (!error && Array.isArray(data)) {
    for (const row of data as any[]) {
      if (row?.storage_path && (row.kind === "image" || row.kind === "video")) {
        map.set(row.storage_path, row.kind);
      }
    }
  }
  return map;
}
