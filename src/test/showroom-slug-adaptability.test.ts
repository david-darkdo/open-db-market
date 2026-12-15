import fs from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { resolveShowroomSlugRedirect } from '@/lib/public.functions';

function makeMockSupabase({
  redirectRow = null,
  redirectError = null,
  targetStore = null,
  targetError = null,
}: {
  redirectRow?: { seller_id: string } | null;
  redirectError?: { message: string } | null;
  targetStore?: { slug: string } | null;
  targetError?: { message: string } | null;
}) {
  return {
    from(table: string) {
      return {
        select() {
          return {
            eq() {
              return {
                async maybeSingle() {
                  if (table === 'storefront_slug_redirects') {
                    return { data: redirectRow, error: redirectError };
                  }
                  if (table === 'storefronts') {
                    return { data: targetStore, error: targetError };
                  }
                  return { data: null, error: null };
                },
              };
            },
          };
        },
      };
    },
  };
}

describe('Showroom slug adaptability & redirect resolution', () => {
  it('resolves a permanent redirect target when an old slug maps to a distinct current storefront slug', async () => {
    const sb = makeMockSupabase({
      redirectRow: { seller_id: '30aa40a4-19e6-4f8c-bc69-7ef92972ce9c' },
      targetStore: { slug: 'de-enreach-concept-nig-ltd' },
    });
    const target = await resolveShowroomSlugRedirect(sb, 'de-enreach-old-name');
    expect(target).toBe('de-enreach-concept-nig-ltd');
  });

  it('prevents self-redirect loops if redirect table matches the requested slug', async () => {
    const sb = makeMockSupabase({
      redirectRow: { seller_id: '30aa40a4-19e6-4f8c-bc69-7ef92972ce9c' },
      targetStore: { slug: 'same-slug' },
    });
    const target = await resolveShowroomSlugRedirect(sb, 'same-slug');
    expect(target).toBeNull();
  });

  it('returns null gracefully when no redirect exists or a query errors', async () => {
    expect(await resolveShowroomSlugRedirect(makeMockSupabase({}), 'missing-slug')).toBeNull();
    expect(
      await resolveShowroomSlugRedirect(
        makeMockSupabase({ redirectError: { message: 'db error' } }),
        'errored-slug'
      )
    ).toBeNull();
  });

  it('migration 0097 preserves SEO-first slug rules, single RPC overload, and loop prevention', () => {
    const sql = fs.readFileSync(
      path.resolve(process.cwd(), 'drizzle/migrations/0097_storefront_slug_adaptability_and_taxonomy.sql'),
      'utf8'
    );
    expect(sql).toContain('CREATE TABLE IF NOT EXISTS public.storefront_slug_redirects');
    expect(sql).toContain('is_storefront_slug_established');
    expect(sql).toContain('DROP FUNCTION IF EXISTS public.update_showroom_profile(uuid, text, text, text, text, uuid, uuid);');
    expect(sql).toContain('DROP FUNCTION IF EXISTS public.update_showroom_profile(uuid, text, text, text, text, uuid, uuid, text);');
    expect(sql).toContain('DELETE FROM public.storefront_slug_redirects');
    expect(sql).toContain('wall-mounted-wash-basins');
    expect(sql).toContain('exposed-concealed-shower-mixers');
    expect(sql).toContain('bulletproof-armored-security-doors');
  });
});
