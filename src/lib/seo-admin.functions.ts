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
import {
  getMbsSeoOverview,
  inspectMbsUrl,
  submitMbsSitemap,
} from './mbs-seo.server';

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

export interface SeoMonitoringAlert {
  code: string;
  severity: 'critical' | 'warning' | 'info' | string;
  count?: number;
  last_dispatch_at?: string;
  message: string;
}

export interface SeoLedgerTypeStats {
  eligible: number;
  submitted_indexnow: number;
  never_submitted: number;
  outbox_error: number;
  bing_crawled: number;
}

export interface SeoReconciliationRunSummary {
  id: string;
  run_source: string;
  expired_subscriptions_processed: number;
  active_products: number;
  paused_quota_products: number;
  active_services: number;
  paused_quota_services: number;
  eligible_showrooms: number;
  empty_or_ineligible_showrooms: number;
  indexable_location_pages: number;
  outbox_pending: number;
  outbox_submitted: number;
  outbox_failed: number;
  outbox_skipped: number;
  redirect_registry_count: number;
  alerts?: SeoMonitoringAlert[];
  created_at: string;
}

export interface SeoDiscoveryMonitoringSummary {
  latest_reconciliation_run: SeoReconciliationRunSummary | null;
  latest_dispatch_run: {
    id: string;
    run_source: string;
    started_at: string | null;
    completed_at: string | null;
    claimed_count: number;
    submitted_count: number;
    skipped_count: number;
    failed_count: number;
    http_status: number | null;
    duration_ms: number | null;
    error_message: string | null;
  } | null;
  outbox: {
    pending: number;
    processing: number;
    submitted: number;
    failed: number;
    dead_letter: number;
    skipped: number;
    total: number;
  };
  ledger: {
    total_eligible: number;
    total_excluded_or_historical: number;
    never_submitted_indexnow: number;
    submitted_indexnow: number;
    bing_inspected: number;
    bing_crawled: number;
    by_type: Record<string, SeoLedgerTypeStats>;
  };
  alerts: SeoMonitoringAlert[];
  error_urls: Array<{
    id: string;
    canonical_url: string;
    entity_type: string;
    status: string;
    attempts: number;
    last_error: string | null;
    updated_at: string;
  }>;
  never_submitted_samples: Array<{
    canonical_url: string;
    entity_type: string;
    sitemap_partition: string;
    last_entity_updated_at: string | null;
  }>;
}

export const getAdminSeoOverviewFn = createServerFn({ method: 'GET' })
  .middleware([requireSupabaseAuth])
  .handler(async ({ context }) => {
    const supabase = context.supabase;
    await assertAdmin(supabase);

    const inventory = await loadEligibleSitemapInventory();
    const sitemapPartitions = buildSitemapIndexEntriesFromInventory(inventory);

    let outboxMigrationApplied = false;
    let countsAvailable = false;
    let pendingCount: number | null = null;
    let processingCount: number | null = null;
    let submittedCount: number | null = null;
    let failedCount: number | null = null;
    let deadLetterCount: number | null = null;
    let totalEvents: number | null = null;
    let recentOutbox: OutboxRowSummary[] = [];
    let outboxError: string | null = null;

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

      const anyError =
        pendingRes.error ||
        processingRes.error ||
        submittedRes.error ||
        failedRes.error ||
        deadLetterRes.error ||
        recentRes.error;

      if (!anyError) {
        outboxMigrationApplied = true;
        countsAvailable = true;
        const pCount = typeof pendingRes.count === 'number' ? pendingRes.count : 0;
        const prCount = typeof processingRes.count === 'number' ? processingRes.count : 0;
        const sCount = typeof submittedRes.count === 'number' ? submittedRes.count : 0;
        const fCount = typeof failedRes.count === 'number' ? failedRes.count : 0;
        const dCount = typeof deadLetterRes.count === 'number' ? deadLetterRes.count : 0;

        pendingCount = pCount;
        processingCount = prCount;
        submittedCount = sCount;
        failedCount = fCount;
        deadLetterCount = dCount;
        totalEvents = pCount + prCount + sCount + fCount + dCount;
        recentOutbox = (recentRes.data ?? []) as OutboxRowSummary[];
      } else {
        outboxError = (anyError as any)?.message ?? 'One or more outbox queries returned an error';
        if ((anyError as any)?.code === '42P01') {
          outboxMigrationApplied = false;
        } else {
          outboxMigrationApplied = true;
        }
      }
    } catch (err: any) {
      outboxMigrationApplied = false;
      countsAvailable = false;
      outboxError = err?.message ?? 'Failed to access seo_discovery_outbox';
    }

    const indexNowKey = getServerIndexNowKey();

    let monitoring: SeoDiscoveryMonitoringSummary | null = null;
    try {
      const { data: monData, error: monErr } = await (supabase as any).rpc('get_seo_discovery_monitoring_summary');
      if (!monErr && monData && typeof monData === 'object') {
        monitoring = monData as SeoDiscoveryMonitoringSummary;
      }
    } catch {
      monitoring = null;
    }

    const locationEntries = inventory.locationEntries ?? [];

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
        locations: locationEntries.length,
        totalIndexableUrls:
          inventory.staticEntries.length +
          inventory.categoryEntries.length +
          inventory.productEntries.length +
          inventory.showroomEntries.length +
          inventory.serviceEntries.length +
          locationEntries.length,
      },
      sitemapPartitions: sitemapPartitions.map((p) => {
        let urlCount = 0;
        if (p.loc.endsWith('/static.xml')) urlCount = inventory.staticEntries.length;
        else if (p.loc.endsWith('/categories.xml')) urlCount = inventory.categoryEntries.length;
        else if (p.loc.includes('/products-')) urlCount = inventory.productEntries.length;
        else if (p.loc.includes('/showrooms-')) urlCount = inventory.showroomEntries.length;
        else if (p.loc.includes('/services-')) urlCount = inventory.serviceEntries.length;
        else if (p.loc.includes('/locations-')) urlCount = locationEntries.length;
        return {
          loc: p.loc,
          lastmod: p.lastmod ?? null,
          urlCount,
        };
      }),
      diagnostics: inventory.diagnostics,
      monitoring,
      outbox: {
        migrationApplied: outboxMigrationApplied,
        countsAvailable,
        outboxError,
        pendingCount,
        processingCount,
        submittedCount,
        failedCount,
        deadLetterCount,
        totalEvents,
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
    return processDiscoveryOutboxQueue(supabase, { batchSize: data?.batchSize ?? 200, runSource: 'admin_manual' });
  });

export const retryFailedOutboxEventsFn = createServerFn({ method: 'POST' })
  .middleware([requireSupabaseAuth])
  .handler(async ({ context }) => {
    const supabase = context.supabase;
    await assertAdmin(supabase);

    const { data, error } = await (supabase as any).rpc('retry_failed_seo_discovery_events', { p_limit: 200 });
    if (error) {
      throw new Error(`Failed to reset failed events: ${error.message ?? 'RPC error'}`);
    }

    return { resetCount: typeof data === 'number' ? data : 0 };
  });

export const dispatchAdminIndexNowFn = createServerFn({ method: 'POST' })
  .middleware([requireSupabaseAuth])
  .inputValidator((input?: { mode?: 'outbox' | 'all_eligible' }) => input ?? { mode: 'outbox' })
  .handler(async ({ context, data }) => {
    const supabase = context.supabase;
    await assertAdmin(supabase);
    const mode = data?.mode ?? 'outbox';

    if (mode === 'outbox') {
      const report = await processDiscoveryOutboxQueue(supabase, { batchSize: 200, runSource: 'admin_manual' });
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

export const getAdminMbsSeoOverviewFn = createServerFn({ method: 'GET' })
  .middleware([requireSupabaseAuth])
  .inputValidator((input?: { startDate?: string; endDate?: string }) => input ?? {})
  .handler(async ({ context, data }) => {
    const supabase = context.supabase;
    await assertAdmin(supabase);
    return getMbsSeoOverview(data);
  });

export const inspectAdminUrlFn = createServerFn({ method: 'POST' })
  .middleware([requireSupabaseAuth])
  .inputValidator((input: { url: string; siteUrl?: string }) => input)
  .handler(async ({ context, data }) => {
    const supabase = context.supabase;
    await assertAdmin(supabase);
    return inspectMbsUrl(data.url, data.siteUrl);
  });

export const runAdminSeoReconciliationFn = createServerFn({ method: 'POST' })
  .middleware([requireSupabaseAuth])
  .handler(async ({ context }) => {
    const supabase = context.supabase;
    await assertAdmin(supabase);
    const { data, error } = await (supabase as any).rpc('run_seo_reconciliation_snapshot', {
      p_run_source: 'admin_manual',
    });
    if (error) {
      throw new Error(`Failed to run SEO reconciliation snapshot: ${error.message ?? 'RPC error'}`);
    }
    return data as SeoReconciliationRunSummary;
  });

export const submitAdminSitemapGscFn = createServerFn({ method: 'POST' })
  .middleware([requireSupabaseAuth])
  .inputValidator((input?: { sitemapUrl?: string; siteUrl?: string; provider?: 'google' | 'bing' }) => input ?? {})
  .handler(async ({ context, data }) => {
    const supabase = context.supabase;
    await assertAdmin(supabase);
    return submitMbsSitemap(data?.sitemapUrl, data?.siteUrl, data?.provider ?? 'google');
  });
