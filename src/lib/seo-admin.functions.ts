import { createServerFn } from '@tanstack/react-start';
import { requireSupabaseAuth } from '@/integrations/supabase/auth-middleware';
import { SITE_ORIGIN } from './seo';
import {
  buildSitemapIndexEntriesFromInventory,
  loadEligibleSitemapInventory,
} from './sitemap.server';
import {
  getServerIndexNowKey,
  processDiscoveryOutboxQueue,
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
    let processingCount = 0;
    let submittedCount = 0;
    let failedCount = 0;
    let deadLetterCount = 0;
    let recentOutbox: OutboxRowSummary[] = [];

    try {
      const [pendingRes, processingRes, submittedRes, failedRes, deadLetterRes, recentRes] = await Promise.all([
        (supabase as any)
          .from('seo_discovery_outbox')
          .select('id', { count: 'exact', head: true })
          .eq('status', 'pending'),
        (supabase as any)
          .from('seo_discovery_outbox')
          .select('id', { count: 'exact', head: true })
          .eq('status', 'processing'),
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
          .select('id', { count: 'exact', head: true })
          .eq('status', 'dead_letter'),
        (supabase as any)
          .from('seo_discovery_outbox')
          .select('id,canonical_url,entity_type,event_type,status,attempts,last_error,submitted_at,updated_at')
          .order('updated_at', { ascending: false })
          .limit(25),
      ]);

      if (!recentRes.error) {
        outboxMigrationApplied = true;
        pendingCount = Number(pendingRes.count ?? 0);
        processingCount = Number(processingRes.count ?? 0);
        submittedCount = Number(submittedRes.count ?? 0);
        failedCount = Number(failedRes.count ?? 0);
        deadLetterCount = Number(deadLetterRes.count ?? 0);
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
      cronEndpointUrl: `${SITE_ORIGIN}/api/cron/seo-dispatch`,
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
        processingCount,
        submittedCount,
        failedCount,
        deadLetterCount,
        totalEvents: pendingCount + processingCount + submittedCount + failedCount + deadLetterCount,
        recentItems: recentOutbox,
      },
    };
  });

export const processAdminOutboxQueueFn = createServerFn({ method: 'POST' })
  .middleware([requireSupabaseAuth])
  .inputValidator((input?: { batchSize?: number }) => input ?? { batchSize: 200 })
  .handler(async ({ context, data }) => {
    const supabase = context.supabase;
    await assertAdmin(supabase);
    return processDiscoveryOutboxQueue(supabase, { batchSize: data?.batchSize ?? 200 });
  });

export const retryFailedOutboxEventsFn = createServerFn({ method: 'POST' })
  .middleware([requireSupabaseAuth])
  .handler(async ({ context }) => {
    const supabase = context.supabase;
    await assertAdmin(supabase);

    try {
      const { data, error } = await (supabase as any).rpc('retry_failed_seo_discovery_events');
      if (!error && typeof data === 'number') {
        return { resetCount: data };
      }
    } catch {
      // Fallback if RPC is not present
    }

    const { data: rows, error: updateErr } = await (supabase as any)
      .from('seo_discovery_outbox')
      .update({
        status: 'pending',
        attempts: 0,
        next_attempt_at: new Date().toISOString(),
        last_error: null,
        updated_at: new Date().toISOString(),
      })
      .in('status', ['failed', 'dead_letter'])
      .select('id');

    if (updateErr) {
      throw new Error(`Failed to reset failed events: ${updateErr.message}`);
    }

    return { resetCount: rows?.length ?? 0 };
  });

export const dispatchAdminIndexNowFn = createServerFn({ method: 'POST' })
  .middleware([requireSupabaseAuth])
  .inputValidator((input?: { mode?: 'outbox' | 'all_eligible' }) => input ?? { mode: 'outbox' })
  .handler(async ({ context, data }) => {
    const supabase = context.supabase;
    await assertAdmin(supabase);
    const mode = data?.mode ?? 'outbox';

    if (mode === 'outbox') {
      const report = await processDiscoveryOutboxQueue(supabase, { batchSize: 200 });
      return {
        configured: Boolean(getServerIndexNowKey()),
        submittedCount: report.submittedCount,
        accepted: report.accepted,
        httpStatus: report.httpStatus,
        urls: [],
        error: report.error,
      };
    }

    // mode === 'all_eligible'
    const inv = await loadEligibleSitemapInventory();
    const candidateUrls = [
      ...inv.staticEntries.map((e) => e.loc),
      ...inv.categoryEntries.map((e) => e.loc),
      ...inv.productEntries.slice(0, 100).map((e) => e.loc),
      ...inv.showroomEntries.slice(0, 50).map((e) => e.loc),
      ...inv.serviceEntries.slice(0, 50).map((e) => e.loc),
    ];

    return submitIndexNowBatch(candidateUrls, { enforceCooldown: false });
  });
