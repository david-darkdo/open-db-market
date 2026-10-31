import { createServerFn } from '@tanstack/react-start';
import { requireSupabaseAuth } from '@/integrations/supabase/auth-middleware';
import { SITE_ORIGIN } from './seo';
import {
  buildSitemapIndexEntriesFromInventory,
  loadEligibleSitemapInventory,
} from './sitemap.server';
import {
  computeIndexNowBackoffSeconds,
  getServerIndexNowKey,
  submitIndexNowBatch,
} from './indexnow.server';

async function assertAdmin(supabase: any) {
  const { data: isAdmin, error } = await supabase.rpc('is_admin');
  if (error || isAdmin !== true) {
    throw new Error('ADMIN_REQUIRED: Administrator privileges are required.');
  }
}

export interface OutboxRowSummary {
  id: string;
  canonical_url: string;
  entity_type: string;
  event_type: string;
  status: string;
  attempts: number;
  last_error: string | null;
  submitted_at: string | null;
  updated_at: string;
}

export const getAdminSeoOverviewFn = createServerFn({ method: 'GET' })
  .middleware([requireSupabaseAuth])
  .handler(async ({ context }) => {
    const supabase = context.supabase;
    await assertAdmin(supabase);

    const inventory = await loadEligibleSitemapInventory();
    const sitemapPartitions = buildSitemapIndexEntriesFromInventory(inventory);

    let outboxMigrationApplied = false;
    let pendingCount = 0;
    let submittedCount = 0;
    let failedCount = 0;
    let recentOutbox: OutboxRowSummary[] = [];

    try {
      const [pendingRes, submittedRes, failedRes, recentRes] = await Promise.all([
        (supabase as any)
          .from('seo_discovery_outbox')
          .select('id', { count: 'exact', head: true })
          .eq('status', 'pending'),
        (supabase as any)
          .from('seo_discovery_outbox')
          .select('id', { count: 'exact', head: true })
          .eq('status', 'submitted'),
        (supabase as any)
          .from('seo_discovery_outbox')
          .select('id', { count: 'exact', head: true })
          .eq('status', 'failed'),
        (supabase as any)
          .from('seo_discovery_outbox')
          .select('id,canonical_url,entity_type,event_type,status,attempts,last_error,submitted_at,updated_at')
          .order('updated_at', { ascending: false })
          .limit(20),
      ]);

      if (!recentRes.error) {
        outboxMigrationApplied = true;
        pendingCount = Number(pendingRes.count ?? 0);
        submittedCount = Number(submittedRes.count ?? 0);
        failedCount = Number(failedRes.count ?? 0);
        recentOutbox = (recentRes.data ?? []) as OutboxRowSummary[];
      }
    } catch {
      outboxMigrationApplied = false;
    }

    const indexNowKey = getServerIndexNowKey();

    return {
      siteOrigin: SITE_ORIGIN,
      sitemapIndexUrl: `${SITE_ORIGIN}/sitemap.xml`,
      robotsTxtUrl: `${SITE_ORIGIN}/robots.txt`,
      indexNowConfigured: Boolean(indexNowKey),
      indexNowKeyLocation: `${SITE_ORIGIN}/indexnow.txt`,
      counts: {
        staticPages: inventory.staticEntries.length,
        categoriesAndSubcategories: inventory.categoryEntries.length,
        products: inventory.productEntries.length,
        showrooms: inventory.showroomEntries.length,
        services: inventory.serviceEntries.length,
        totalIndexableUrls:
          inventory.staticEntries.length +
          inventory.categoryEntries.length +
          inventory.productEntries.length +
          inventory.showroomEntries.length +
          inventory.serviceEntries.length,
      },
      sitemapPartitions: sitemapPartitions.map((p) => {
        let urlCount = 0;
        if (p.loc.endsWith('/static.xml')) urlCount = inventory.staticEntries.length;
        else if (p.loc.endsWith('/categories.xml')) urlCount = inventory.categoryEntries.length;
        else if (p.loc.includes('/products-')) urlCount = inventory.productEntries.length;
        else if (p.loc.includes('/showrooms-')) urlCount = inventory.showroomEntries.length;
        else if (p.loc.includes('/services-')) urlCount = inventory.serviceEntries.length;
        return {
          loc: p.loc,
          lastmod: p.lastmod ?? null,
          urlCount,
        };
      }),
      diagnostics: inventory.diagnostics,
      outbox: {
        migrationApplied: outboxMigrationApplied,
        pendingCount,
        submittedCount,
        failedCount,
        recentItems: recentOutbox,
      },
    };
  });

export const dispatchAdminIndexNowFn = createServerFn({ method: 'POST' })
  .middleware([requireSupabaseAuth])
  .inputValidator((input?: { mode?: 'outbox' | 'all_eligible' }) => input ?? { mode: 'outbox' })
  .handler(async ({ context, data }) => {
    const supabase = context.supabase;
    await assertAdmin(supabase);
    const mode = data?.mode ?? 'outbox';

    let candidateUrls: string[] = [];
    let outboxIds: Array<{ id: string; attempts: number }> = [];

    if (mode === 'outbox') {
      try {
        const { data: rows, error } = await (supabase as any)
          .from('seo_discovery_outbox')
          .select('id,canonical_url,attempts')
          .in('status', ['pending', 'failed'])
          .lte('next_attempt_at', new Date().toISOString())
          .order('updated_at', { ascending: true })
          .limit(200);

        if (!error && Array.isArray(rows) && rows.length > 0) {
          candidateUrls = rows.map((r: any) => String(r.canonical_url));
          outboxIds = rows.map((r: any) => ({ id: String(r.id), attempts: Number(r.attempts ?? 0) }));
        }
      } catch {
        // Fallback to eligible URLs if outbox table is not yet applied
      }
    }

    if (candidateUrls.length === 0) {
      const inv = await loadEligibleSitemapInventory();
      candidateUrls = [
        ...inv.staticEntries.map((e) => e.loc),
        ...inv.categoryEntries.map((e) => e.loc),
        ...inv.productEntries.slice(0, 100).map((e) => e.loc),
        ...inv.showroomEntries.slice(0, 50).map((e) => e.loc),
        ...inv.serviceEntries.slice(0, 50).map((e) => e.loc),
      ];
    }

    const result = await submitIndexNowBatch(candidateUrls, { enforceCooldown: false });

    if (outboxIds.length > 0) {
      const nowIso = new Date().toISOString();
      await Promise.all(
        outboxIds.map(async (row) => {
          const nextAttempts = row.attempts + 1;
          if (result.accepted) {
            await (supabase as any)
              .from('seo_discovery_outbox')
              .update({
                status: 'submitted',
                attempts: nextAttempts,
                submitted_at: nowIso,
                last_error: null,
                updated_at: nowIso,
              })
              .eq('id', row.id);
          } else {
            const backoffSec = computeIndexNowBackoffSeconds(nextAttempts);
            const nextAttemptIso = new Date(Date.now() + backoffSec * 1000).toISOString();
            await (supabase as any)
              .from('seo_discovery_outbox')
              .update({
                status: 'failed',
                attempts: nextAttempts,
                last_error: result.error ?? 'Submission failed',
                next_attempt_at: nextAttemptIso,
                updated_at: nowIso,
              })
              .eq('id', row.id);
          }
        })
      );
    }

    return result;
  });
