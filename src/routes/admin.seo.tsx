import { createFileRoute } from '@tanstack/react-router';
import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  AlertTriangle,
  CheckCircle2,
  Clock,
  ExternalLink,
  FileCode2,
  Globe,
  Info,
  Play,
  RefreshCw,
  RotateCcw,
  Search,
  SearchCheck,
  Send,
  TrendingUp,
  BarChart3,
  ShieldCheck,
  SearchCode,
  Loader2,
} from 'lucide-react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { fmtDate } from '@/lib/admin';
import { getCommandCenterTelemetryFn } from '@/lib/analytics.functions';
import {
  dispatchAdminIndexNowFn,
  getAdminSeoOverviewFn,
  processAdminOutboxQueueFn,
  retryFailedOutboxEventsFn,
  runAdminSeoReconciliationFn,
  getAdminMbsSeoOverviewFn,
  inspectAdminUrlFn,
  submitAdminSitemapGscFn,
} from '@/lib/seo-admin.functions';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/admin/seo')({
  head: () =>
    pageHead('Search & SEO Intelligence', 'Sitemap partitions, IndexNow outbox, internal search intelligence, and webmaster status.', {
      noindex: true,
    }),
  component: AdminSearchDiscoveryPage,
});

function AdminSearchDiscoveryPage() {
  const qc = useQueryClient();

  const { data, isLoading, error, refetch, isFetching } = useQuery({
    queryKey: ['admin-seo-overview'],
    queryFn: () => getAdminSeoOverviewFn(),
    staleTime: 30_000,
  });

  const { data: telemetry } = useQuery({
    queryKey: ['admin-command-center-telemetry', 30],
    queryFn: () => getCommandCenterTelemetryFn({ data: { days: 30 } }),
    staleTime: 30_000,
  });

  const { data: mbsData, isLoading: mbsLoading, refetch: refetchMbs, isFetching: mbsFetching } = useQuery({
    queryKey: ['admin-mbs-seo-overview'],
    queryFn: () => getAdminMbsSeoOverviewFn({ data: {} }),
    staleTime: 60_000,
  });

  const [inspectUrlInput, setInspectUrlInput] = useState('https://zitromarket.com/');
  const [inspectResult, setInspectResult] = useState<any>(null);

  const inspectMutation = useMutation({
    mutationFn: (url: string) => inspectAdminUrlFn({ data: { url } }),
    onSuccess: (res) => {
      if (res.ok) {
        setInspectResult(res.inspection);
        toast.success(`Inspection completed for ${res.inspection?.url}`);
      } else {
        toast.error(res.error ?? 'Inspection returned an error.');
      }
    },
    onError: (err) => {
      toast.error(err instanceof Error ? err.message : 'URL inspection failed.');
    },
  });

  const submitGscSitemapMutation = useMutation({
    mutationFn: () => submitAdminSitemapGscFn({ data: {} }),
    onSuccess: (res) => {
      if (res.ok) {
        toast.success(res.message ?? 'Sitemap submitted to Google Search Console.');
        void qc.invalidateQueries({ queryKey: ['admin-mbs-seo-overview'] });
      } else {
        toast.error(res.error ?? 'Failed to submit sitemap.');
      }
    },
    onError: (err) => {
      toast.error(err instanceof Error ? err.message : 'GSC submission failed.');
    },
  });

  const dispatchMutation = useMutation({
    mutationFn: (mode: 'outbox' | 'all_eligible') =>
      dispatchAdminIndexNowFn({ data: { mode } }),
    onSuccess: (res) => {
      if (!res.configured) {
        toast.info(res.error ?? 'INDEXNOW_KEY is not configured yet.');
      } else if (res.accepted) {
        toast.success(`Submitted ${res.submittedCount} canonical URLs to IndexNow.`);
      } else {
        toast.error(res.error ?? 'IndexNow submission returned an error.');
      }
      void qc.invalidateQueries({ queryKey: ['admin-seo-overview'] });
    },
    onError: (err) => {
      toast.error(err instanceof Error ? err.message : 'Could not dispatch IndexNow batch.');
    },
  });

  const processQueueMutation = useMutation({
    mutationFn: () => processAdminOutboxQueueFn({ data: { batchSize: 200 } }),
    onSuccess: (report) => {
      if (report.claimedCount === 0) {
        toast.info('No due events pending in discovery queue.');
      } else if (report.accepted) {
        toast.success(
          `Claimed and submitted ${report.submittedCount} URLs in ${report.durationMs}ms.`
        );
      } else {
        toast.error(report.error ?? 'Queue batch dispatch encountered an error.');
      }
      void qc.invalidateQueries({ queryKey: ['admin-seo-overview'] });
    },
    onError: (err) => {
      toast.error(err instanceof Error ? err.message : 'Failed to process queue.');
    },
  });

  const retryMutation = useMutation({
    mutationFn: () => retryFailedOutboxEventsFn(),
    onSuccess: (res) => {
      toast.success(`Reset ${res.resetCount} failed events back to pending for retry.`);
      void qc.invalidateQueries({ queryKey: ['admin-seo-overview'] });
    },
    onError: (err) => {
      toast.error(err instanceof Error ? err.message : 'Failed to retry events.');
    },
  });

  const reconcileMutation = useMutation({
    mutationFn: () => runAdminSeoReconciliationFn(),
    onSuccess: () => {
      toast.success('SEO discovery ledger & reconciliation snapshot updated.');
      void qc.invalidateQueries({ queryKey: ['admin-seo-overview'] });
    },
    onError: (err) => {
      toast.error(err instanceof Error ? err.message : 'Reconciliation snapshot failed.');
    },
  });

  const submitBingSitemapMutation = useMutation({
    mutationFn: () => submitAdminSitemapGscFn({ data: { provider: 'bing' } }),
    onSuccess: (res) => {
      if (res.ok) {
        toast.success(res.message ?? 'Sitemap submitted to Microsoft Bing.');
        void qc.invalidateQueries({ queryKey: ['admin-mbs-seo-overview'] });
      } else {
        toast.error(res.error ?? 'Failed to submit sitemap to Bing.');
      }
    },
    onError: (err) => {
      toast.error(err instanceof Error ? err.message : 'Bing sitemap submission failed.');
    },
  });

  if (isLoading) {
    return (
      <div className="py-12 text-sm text-muted-foreground">
        Loading Search &amp; SEO Intelligence…
      </div>
    );
  }

  if (error || !data) {
    return (
      <div role="alert" className="rounded-xl border border-destructive/30 bg-destructive/10 p-6 text-sm text-destructive">
        Could not load Search &amp; SEO Intelligence metrics. Ensure your account has administrator permissions.
      </div>
    );
  }

  const { counts, diagnostics, sitemapPartitions, outbox, monitoring } = data;
  const monAlerts = monitoring?.alerts ?? [];
  const monLedgerByType = monitoring?.ledger?.by_type ?? {};
  const monLatestRun = monitoring?.latest_reconciliation_run;
  const monLatestDispatch = monitoring?.latest_dispatch_run;
  const srch = telemetry?.search;
  const ev = telemetry?.events;

  return (
    <div className="space-y-8 pb-16">
      {/* Header */}
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div>
          <div className="flex items-center gap-2">
            <SearchCheck className="size-5 text-primary" />
            <h2 className="font-display text-xl font-extrabold text-foreground">
              Search &amp; SEO Intelligence
            </h2>
          </div>
          <p className="mt-1 text-xs text-muted-foreground">
            Live indexable inventory, database-driven XML sitemaps, internal search telemetry, Google Search Console integration, and IndexNow health for{' '}
            <span className="font-semibold text-foreground">{data.siteOrigin}</span>.
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <Button
            variant="outline"
            size="sm"
            onClick={() => {
              void refetch();
              void refetchMbs();
            }}
            disabled={isFetching || mbsFetching}
          >
            <RefreshCw className={`mr-1.5 size-3.5 ${(isFetching || mbsFetching) ? 'animate-spin' : ''}`} />
            Refresh Diagnostics
          </Button>
          <Button
            size="sm"
            onClick={() => dispatchMutation.mutate('all_eligible')}
            disabled={dispatchMutation.isPending}
          >
            <Send className="mr-1.5 size-3.5" />
            {dispatchMutation.isPending ? 'Submitting…' : 'Push All Eligible to IndexNow'}
          </Button>
        </div>
      </div>

      {/* Indexable URL Inventory Cards */}
      <section aria-label="Indexable URL inventory">
        <h3 className="mb-3 text-xs font-bold uppercase tracking-wider text-muted-foreground">
          Eligible Indexable URLs in Sitemap
        </h3>
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-4 lg:grid-cols-7">
          <div className="rounded-xl border bg-card p-4">
            <p className="text-[11px] font-semibold uppercase text-muted-foreground">Total Indexable</p>
            <p className="mt-1 font-display text-2xl font-extrabold text-primary">
              {counts.totalIndexableUrls}
            </p>
            <p className="mt-0.5 text-[11px] text-muted-foreground">Canonical URLs</p>
          </div>
          <div className="rounded-xl border bg-card p-4">
            <p className="text-[11px] font-semibold uppercase text-muted-foreground">Products</p>
            <p className="mt-1 font-display text-2xl font-extrabold text-foreground">
              {counts.products}
            </p>
            <p className="mt-0.5 text-[11px] text-muted-foreground">
              of {diagnostics.totalPublishedProducts} published
            </p>
          </div>
          <div className="rounded-xl border bg-card p-4">
            <p className="text-[11px] font-semibold uppercase text-muted-foreground">Showrooms</p>
            <p className="mt-1 font-display text-2xl font-extrabold text-foreground">
              {counts.showrooms}
            </p>
            <p className="mt-0.5 text-[11px] text-muted-foreground">
              of {diagnostics.totalStorefronts} storefronts
            </p>
          </div>
          <div className="rounded-xl border bg-card p-4">
            <p className="text-[11px] font-semibold uppercase text-muted-foreground">Services</p>
            <p className="mt-1 font-display text-2xl font-extrabold text-foreground">
              {counts.services}
            </p>
            <p className="mt-0.5 text-[11px] text-muted-foreground">
              of {diagnostics.totalPublishedServices} published
            </p>
          </div>
          <div className="rounded-xl border bg-card p-4">
            <p className="text-[11px] font-semibold uppercase text-muted-foreground">Categories &amp; Subs</p>
            <p className="mt-1 font-display text-2xl font-extrabold text-foreground">
              {counts.categoriesAndSubcategories}
            </p>
            <p className="mt-0.5 text-[11px] text-muted-foreground">
              {diagnostics.eligibleCategories} cats · {diagnostics.eligibleSubcategories} subs
            </p>
          </div>
          <div className="rounded-xl border bg-card p-4">
            <p className="text-[11px] font-semibold uppercase text-muted-foreground">Location Pages</p>
            <p className="mt-1 font-display text-2xl font-extrabold text-foreground">
              {counts.locations ?? 0}
            </p>
            <p className="mt-0.5 text-[11px] text-muted-foreground">Indexable geo hubs</p>
          </div>
          <div className="rounded-xl border bg-card p-4">
            <p className="text-[11px] font-semibold uppercase text-muted-foreground">Core Pages</p>
            <p className="mt-1 font-display text-2xl font-extrabold text-foreground">
              {counts.staticPages}
            </p>
            <p className="mt-0.5 text-[11px] text-muted-foreground">/, /services, /support</p>
          </div>
        </div>
      </section>

      {/* Durable Discovery Ledger & Automated Reconciliation Alerts */}
      {monitoring && (
        <section aria-label="Discovery Reconciliation Ledger" className="rounded-2xl border bg-card p-5 space-y-4">
          <div className="flex flex-wrap items-center justify-between gap-2 border-b pb-3">
            <div>
              <h3 className="font-display text-base font-bold text-foreground flex items-center gap-2">
                <ShieldCheck className="size-4 text-primary" /> Permanent Discovery Ledger &amp; Health Alerts
              </h3>
              <p className="text-xs text-muted-foreground">
                Last DB reconciliation:{' '}
                <strong className="text-foreground">
                  {monLatestRun?.created_at ? fmtDate(String(monLatestRun.created_at)) : 'Not recorded'}
                </strong>
                {' · '}
                Last CF cron run:{' '}
                <strong className="text-foreground">
                  {monLatestDispatch?.completed_at ? fmtDate(String(monLatestDispatch.completed_at)) : 'Not recorded'}
                </strong>
              </p>
            </div>
            <Button
              variant="outline"
              size="sm"
              onClick={() => reconcileMutation.mutate()}
              disabled={reconcileMutation.isPending}
            >
              <RefreshCw className={`mr-1.5 size-3.5 ${reconcileMutation.isPending ? 'animate-spin' : ''}`} />
              {reconcileMutation.isPending ? 'Reconciling…' : 'Run Reconciliation'}
            </Button>
          </div>

          {monAlerts.length > 0 ? (
            <div className="space-y-2">
              {monAlerts.map((a, idx) => (
                <div
                  key={`${String(a.code)}-${idx}`}
                  className={`flex items-start gap-2 rounded-xl border px-3.5 py-2.5 text-xs ${
                    a.severity === 'critical'
                      ? 'border-destructive/40 bg-destructive/10 text-destructive'
                      : a.severity === 'warning'
                        ? 'border-amber-500/40 bg-amber-500/10 text-amber-700'
                        : 'border-border bg-muted/40 text-muted-foreground'
                  }`}
                >
                  <AlertTriangle className="mt-0.5 size-3.5 shrink-0" />
                  <div>
                    <span className="font-bold">{String(a.code)}:</span> {String(a.message)}
                  </div>
                </div>
              ))}
            </div>
          ) : (
            <div className="flex items-center gap-2 rounded-xl border border-emerald-500/30 bg-emerald-500/10 px-3.5 py-2.5 text-xs text-emerald-700">
              <CheckCircle2 className="size-4 shrink-0" />
              All discovery outbox, cron scheduling, and URL ledger invariants are healthy.
            </div>
          )}

          {Object.keys(monLedgerByType).length > 0 && (
            <div className="overflow-x-auto">
              <table className="w-full text-left text-xs">
                <thead>
                  <tr className="border-b text-muted-foreground">
                    <th className="py-2 font-semibold">Inventory Group</th>
                    <th className="py-2 text-right font-semibold">Eligible</th>
                    <th className="py-2 text-right font-semibold">IndexNow Sent</th>
                    <th className="py-2 text-right font-semibold">Never Submitted</th>
                    <th className="py-2 text-right font-semibold">Outbox Errors</th>
                    <th className="py-2 text-right font-semibold">Bing Crawled (Sampled)</th>
                  </tr>
                </thead>
                <tbody className="divide-y">
                  {Object.entries(monLedgerByType).map(([type, row]) => (
                    <tr key={type}>
                      <td className="py-2 font-semibold capitalize text-foreground">{type}</td>
                      <td className="py-2 text-right font-mono">{row.eligible ?? 0}</td>
                      <td className="py-2 text-right font-mono text-emerald-600">{row.submitted_indexnow ?? 0}</td>
                      <td className="py-2 text-right font-mono text-muted-foreground">{row.never_submitted ?? 0}</td>
                      <td
                        className={`py-2 text-right font-mono ${
                          (row.outbox_error ?? 0) > 0 ? 'font-bold text-destructive' : 'text-muted-foreground'
                        }`}
                      >
                        {row.outbox_error ?? 0}
                      </td>
                      <td className="py-2 text-right font-mono text-primary">{row.bing_crawled ?? 0}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </section>
      )}

      {/* External Google Search Console Integration (Powered by MBS SEO API) */}
      <section aria-label="Google Search Console Integration" className="rounded-2xl border bg-card p-5 space-y-5">
        <div className="flex flex-wrap items-center justify-between gap-2 border-b pb-3">
          <div>
            <h3 className="font-display text-base font-bold text-foreground flex items-center gap-2">
              <Globe className="size-4 text-primary" /> Google Search Console Performance &amp; Indexing
            </h3>
            <p className="text-xs text-muted-foreground">
              Live Google Search Console domain reporting via MBS Central SEO Intelligence API.
            </p>
          </div>
          <div className="flex items-center gap-2">
            {mbsData?.connected ? (
              <span className="inline-flex items-center gap-1 rounded-full bg-emerald-500/10 px-2.5 py-0.5 text-[11px] font-bold text-emerald-600">
                <CheckCircle2 className="size-3.5" /> GSC Connected ({mbsData.propertyIdentifier})
              </span>
            ) : mbsData?.configured ? (
              <span className="inline-flex items-center gap-1 rounded-full bg-destructive/10 px-2.5 py-0.5 text-[11px] font-bold text-destructive">
                <AlertTriangle className="size-3.5" /> GSC OAuth Re-authorization Required
              </span>
            ) : (
              <span className="inline-flex items-center gap-1 rounded-full bg-muted px-2.5 py-0.5 text-[11px] font-medium text-muted-foreground">
                <Info className="size-3.5" /> MBS API Awaiting Credentials
              </span>
            )}
          </div>
        </div>

        {mbsLoading ? (
          <div className="flex items-center gap-2 py-6 text-xs text-muted-foreground">
            <Loader2 className="size-4 animate-spin text-primary" />
            <span>Fetching live Google Search Console metrics…</span>
          </div>
        ) : mbsData?.summary ? (
          <div className="space-y-4">
            {/* GSC Key Metrics Cards */}
            <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
              <div className="rounded-xl border bg-background p-3.5">
                <p className="text-[10px] font-semibold uppercase text-muted-foreground">Google Clicks</p>
                <p className="mt-1 font-display text-xl font-extrabold text-primary">
                  {mbsData.summary.totalClicks}
                </p>
                <p className="mt-0.5 text-[10px] text-muted-foreground">Last 30 Days (Organic)</p>
              </div>
              <div className="rounded-xl border bg-background p-3.5">
                <p className="text-[10px] font-semibold uppercase text-muted-foreground">Google Impressions</p>
                <p className="mt-1 font-display text-xl font-extrabold text-foreground">
                  {mbsData.summary.totalImpressions}
                </p>
                <p className="mt-0.5 text-[10px] text-muted-foreground">Last 30 Days</p>
              </div>
              <div className="rounded-xl border bg-background p-3.5">
                <p className="text-[10px] font-semibold uppercase text-muted-foreground">Average CTR</p>
                <p className="mt-1 font-display text-xl font-extrabold text-emerald-600">
                  {Math.round(mbsData.summary.averageCtr * 100)}%
                </p>
                <p className="mt-0.5 text-[10px] text-muted-foreground">Click-through Rate</p>
              </div>
              <div className="rounded-xl border bg-background p-3.5">
                <p className="text-[10px] font-semibold uppercase text-muted-foreground">Average Position</p>
                <p className="mt-1 font-display text-xl font-extrabold text-foreground">
                  {mbsData.summary.averagePosition.toFixed(1)}
                </p>
                <p className="mt-0.5 text-[10px] text-muted-foreground">Google Rank</p>
              </div>
            </div>

            {/* GSC Sitemaps Status */}
            {mbsData.sitemaps && mbsData.sitemaps.length > 0 && (
              <div className="rounded-xl border bg-background p-4 space-y-2">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <div>
                    <h4 className="text-xs font-bold uppercase tracking-wider text-muted-foreground flex items-center gap-1.5">
                      <ShieldCheck className="size-3.5 text-emerald-600" /> Google Search Console Sitemap Processing
                    </h4>
                    <p className="mt-0.5 text-[11px] text-muted-foreground">
                      Note: Google’s Sitemaps API rollup counter returns 0 for parent &lt;sitemapindex&gt; files; use Live URL Inspection below for real-time per-URL index verdicts.
                    </p>
                  </div>
                  <Button
                    variant="outline"
                    size="sm"
                    className="h-7 text-xs"
                    onClick={() => submitGscSitemapMutation.mutate()}
                    disabled={submitGscSitemapMutation.isPending}
                  >
                    <Send className="mr-1 size-3" />
                    {submitGscSitemapMutation.isPending ? 'Submitting…' : 'Sync Sitemap via MBS'}
                  </Button>
                </div>
                {mbsData.sitemaps.map((sm) => (
                  <div key={sm.path} className="flex flex-wrap items-center justify-between gap-2 text-xs border-t pt-2">
                    <span className="font-mono font-medium">{sm.path}</span>
                    <div className="flex items-center gap-4 text-muted-foreground">
                      <span>Submitted URLs: <strong className="text-foreground">{sm.submittedUrls}</strong></span>
                      <span title="Deprecated Google Sitemaps API rollup field on sitemapindex; use Live URL Inspection for true index status">
                        API Rollup Indexed: <strong className="text-foreground">{sm.indexedUrls}</strong>
                      </span>
                      <span>Last Crawled: <strong className="text-foreground">{sm.lastDownloaded ? fmtDate(sm.lastDownloaded) : 'Processing'}</strong></span>
                      <span>Errors: <strong className={sm.errorsCount > 0 ? 'text-destructive' : 'text-emerald-600'}>{sm.errorsCount}</strong></span>
                    </div>
                  </div>
                ))}
              </div>
            )}

            {/* Interactive URL Inspection Form */}
            <div className="rounded-xl border bg-background p-4 space-y-3">
              <h4 className="text-xs font-bold uppercase tracking-wider text-muted-foreground flex items-center gap-1.5">
                <SearchCode className="size-3.5 text-primary" /> Live Google Index URL Inspection (Read-Only Diagnostic Scope)
              </h4>
              <p className="text-xs text-muted-foreground">
                Queries Google’s URL Inspection API (<code className="font-mono text-[11px]">webmasters.readonly</code>) for real-time crawl state, canonical selection, and index verdict. Manual “Request Indexing” actions for individual URLs must be triggered in the Google Search Console web UI.
              </p>
              <div className="flex flex-wrap gap-2">
                <Input
                  value={inspectUrlInput}
                  onChange={(e) => setInspectUrlInput(e.target.value)}
                  placeholder="https://zitromarket.com/..."
                  className="h-8 max-w-md text-xs font-mono"
                />
                <Button
                  size="sm"
                  className="h-8 text-xs"
                  onClick={() => inspectMutation.mutate(inspectUrlInput.trim())}
                  disabled={inspectMutation.isPending || !inspectUrlInput.trim()}
                >
                  {inspectMutation.isPending ? (
                    <>
                      <Loader2 className="mr-1 size-3.5 animate-spin" />
                      Inspecting…
                    </>
                  ) : (
                    <>
                      <Search className="mr-1 size-3.5" />
                      Inspect URL
                    </>
                  )}
                </Button>
              </div>

              {inspectResult && (
                <div className="rounded-lg border bg-card p-3 text-xs space-y-2 mt-2">
                  <div className="flex items-center justify-between border-b pb-1.5">
                    <span className="font-bold text-foreground font-mono">{inspectResult.url}</span>
                    <span
                      className={`rounded-full px-2 py-0.5 text-[10px] font-bold uppercase ${
                        inspectResult.verdict === 'PASS'
                          ? 'bg-emerald-500/10 text-emerald-600'
                          : 'bg-amber-500/10 text-amber-600'
                      }`}
                    >
                      {inspectResult.verdict}: {inspectResult.coverageState}
                    </span>
                  </div>
                  <div className="grid grid-cols-2 gap-2 text-muted-foreground sm:grid-cols-4">
                    <div>
                      <p className="text-[10px] uppercase font-semibold">Robots.txt</p>
                      <p className="text-foreground font-medium">{inspectResult.robotsTxtState}</p>
                    </div>
                    <div>
                      <p className="text-[10px] uppercase font-semibold">Indexing Allowed</p>
                      <p className="text-foreground font-medium">{inspectResult.indexingState}</p>
                    </div>
                    <div>
                      <p className="text-[10px] uppercase font-semibold">Last Crawl Time</p>
                      <p className="text-foreground font-medium">{inspectResult.lastCrawlTime ? fmtDate(inspectResult.lastCrawlTime) : 'Never crawled'}</p>
                    </div>
                    <div>
                      <p className="text-[10px] uppercase font-semibold">Crawled As</p>
                      <p className="text-foreground font-medium">{inspectResult.crawledAs || '—'}</p>
                    </div>
                  </div>
                  {inspectResult.googleCanonical && (
                    <div className="border-t pt-1.5 text-muted-foreground">
                      <span>Google Canonical: <strong className="font-mono text-foreground">{inspectResult.googleCanonical}</strong></span>
                    </div>
                  )}
                  {inspectResult.referringUrls && inspectResult.referringUrls.length > 0 && (
                    <div className="border-t pt-1.5 text-muted-foreground">
                      <p className="text-[10px] uppercase font-semibold">Referring URLs:</p>
                      <ul className="list-disc pl-4 font-mono text-[11px] text-foreground">
                        {inspectResult.referringUrls.map((u: string) => (
                          <li key={u}>{u}</li>
                        ))}
                      </ul>
                    </div>
                  )}
                </div>
              )}
            </div>
          </div>
        ) : (
          <div className="rounded-xl border border-amber-500/30 bg-amber-500/10 p-4 text-xs text-amber-800 space-y-1">
            <p className="font-bold">Google Search Console metrics currently unavailable</p>
            <p>{mbsData?.gscError || mbsData?.error || 'Google Search Console metrics will appear here once OAuth is connected through MBS.'}</p>
          </div>
        )}
      </section>

      {/* Bing Webmaster Tools Integration (Powered by MBS SEO API) */}
      {mbsData?.bing && (
        <section aria-label="Bing Webmaster Tools Integration" className="rounded-2xl border bg-card p-5 space-y-4">
          <div className="flex flex-wrap items-center justify-between gap-2 border-b pb-3">
            <div>
              <h3 className="font-display text-base font-bold text-foreground flex items-center gap-2">
                <Globe className="size-4 text-primary" /> Microsoft Bing Webmaster Tools
              </h3>
              <p className="text-xs text-muted-foreground">
                Verified property {mbsData.bing.siteUrl} via MBS SEO Intelligence API.
              </p>
            </div>
            <div className="flex items-center gap-2">
              {mbsData.bing.connected ? (
                <span className="inline-flex items-center gap-1 rounded-full bg-emerald-500/10 px-2.5 py-0.5 text-[11px] font-bold text-emerald-600">
                  <CheckCircle2 className="size-3.5" /> Bing Connected
                </span>
              ) : (
                <span className="inline-flex items-center gap-1 rounded-full bg-amber-500/10 px-2.5 py-0.5 text-[11px] font-bold text-amber-600">
                  <AlertTriangle className="size-3.5" /> Bing Unavailable
                </span>
              )}
              <Button
                variant="outline"
                size="sm"
                onClick={() => submitBingSitemapMutation.mutate()}
                disabled={submitBingSitemapMutation.isPending}
              >
                <Send className="mr-1.5 size-3" />
                {submitBingSitemapMutation.isPending ? 'Submitting…' : 'Resubmit to Bing'}
              </Button>
            </div>
          </div>

          <div className="grid grid-cols-2 gap-3 sm:grid-cols-5">
            <div className="rounded-xl border bg-background p-3.5">
              <p className="text-[10px] font-semibold uppercase text-muted-foreground">Bing Clicks</p>
              <p className="mt-1 font-display text-xl font-extrabold text-primary">
                {mbsData.bing.summary?.totalClicks ?? 0}
              </p>
            </div>
            <div className="rounded-xl border bg-background p-3.5">
              <p className="text-[10px] font-semibold uppercase text-muted-foreground">Bing Impressions</p>
              <p className="mt-1 font-display text-xl font-extrabold text-foreground">
                {mbsData.bing.summary?.totalImpressions ?? 0}
              </p>
            </div>
            <div className="rounded-xl border bg-background p-3.5">
              <p className="text-[10px] font-semibold uppercase text-muted-foreground">Pages In Index</p>
              <p className="mt-1 font-display text-xl font-extrabold text-emerald-600">
                {mbsData.bing.latestCrawlStat?.inIndex ?? 0}
              </p>
              <p className="mt-0.5 text-[10px] text-muted-foreground">
                {mbsData.bing.latestCrawlStat?.date ? mbsData.bing.latestCrawlStat.date.slice(0, 10) : 'Latest'}
              </p>
            </div>
            <div className="rounded-xl border bg-background p-3.5">
              <p className="text-[10px] font-semibold uppercase text-muted-foreground">Cumulative 2xx</p>
              <p className="mt-1 font-display text-xl font-extrabold text-foreground">
                {mbsData.bing.latestCrawlStat?.code2xx ?? 0}
              </p>
            </div>
            <div className="rounded-xl border bg-background p-3.5">
              <p className="text-[10px] font-semibold uppercase text-muted-foreground">Crawl 4xx / 5xx</p>
              <p className="mt-1 font-display text-xl font-extrabold text-foreground">
                {mbsData.bing.latestCrawlStat?.code4xx ?? 0} / {mbsData.bing.latestCrawlStat?.code5xx ?? 0}
              </p>
            </div>
          </div>

          {mbsData.bing.sitemaps.length > 0 && (
            <div className="overflow-x-auto">
              <table className="w-full text-left text-xs">
                <thead>
                  <tr className="border-b text-muted-foreground">
                    <th className="pb-1.5">Bing Sitemap Feed</th>
                    <th className="pb-1.5">Status</th>
                    <th className="pb-1.5 text-right">URL Count</th>
                    <th className="pb-1.5 text-right">Last Crawled</th>
                  </tr>
                </thead>
                <tbody className="divide-y">
                  {mbsData.bing.sitemaps.map((sm) => (
                    <tr key={sm.path}>
                      <td className="py-1.5 font-mono text-foreground">{sm.path}</td>
                      <td className="py-1.5">
                        <span className="text-emerald-600 font-semibold">{sm.status}</span>
                      </td>
                      <td className="py-1.5 text-right font-mono">{sm.urlCount}</td>
                      <td className="py-1.5 text-right text-muted-foreground">
                        {sm.lastCrawled ? fmtDate(sm.lastCrawled) : '—'}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </section>
      )}

      {/* Internal Search Intelligence (30 Days) */}
      <section aria-label="Internal Search Intelligence" className="rounded-2xl border bg-card p-5 space-y-5">
        <div className="flex flex-wrap items-center justify-between gap-2 border-b pb-3">
          <div>
            <h3 className="font-display text-base font-bold text-foreground flex items-center gap-2">
              <Search className="size-4 text-primary" /> Internal Marketplace Search Intelligence (30 Days)
            </h3>
            <p className="text-xs text-muted-foreground">
              Real buyer search queries, zero-result gaps, search latency, and search-to-click engagement.
            </p>
          </div>
        </div>

        <div className="grid grid-cols-2 gap-3 sm:grid-cols-5">
          <div className="rounded-xl border bg-background p-3.5">
            <p className="text-[10px] font-semibold uppercase text-muted-foreground">Total Searches</p>
            <p className="mt-1 font-display text-xl font-extrabold">{srch?.total_searches ?? 0}</p>
          </div>
          <div className="rounded-xl border bg-background p-3.5">
            <p className="text-[10px] font-semibold uppercase text-muted-foreground">Unique Queries</p>
            <p className="mt-1 font-display text-xl font-extrabold">{srch?.unique_queries ?? 0}</p>
          </div>
          <div className="rounded-xl border bg-background p-3.5">
            <p className="text-[10px] font-semibold uppercase text-muted-foreground">Zero-Result Rate</p>
            <p className="mt-1 font-display text-xl font-extrabold text-amber-600">
              {srch?.zero_result_rate_pct ?? 0}%
            </p>
          </div>
          <div className="rounded-xl border bg-background p-3.5">
            <p className="text-[10px] font-semibold uppercase text-muted-foreground">Search Result Clicks</p>
            <p className="mt-1 font-display text-xl font-extrabold text-primary">
              {ev?.search_clicks ?? 0}
            </p>
          </div>
          <div className="rounded-xl border bg-background p-3.5">
            <p className="text-[10px] font-semibold uppercase text-muted-foreground">Avg Latency</p>
            <p className="mt-1 font-display text-xl font-extrabold">{srch?.avg_duration_ms ?? 0} ms</p>
          </div>
        </div>

        <div className="grid gap-4 md:grid-cols-2">
          <div className="rounded-xl border bg-background p-4">
            <h4 className="mb-2 text-xs font-bold uppercase tracking-wider text-muted-foreground">
              Top Search Queries
            </h4>
            {telemetry?.top_queries && telemetry.top_queries.length > 0 ? (
              <table className="w-full text-left text-xs">
                <thead>
                  <tr className="border-b text-muted-foreground">
                    <th className="pb-1.5">Query</th>
                    <th className="pb-1.5 text-right">Count</th>
                    <th className="pb-1.5 text-right">Avg Results</th>
                  </tr>
                </thead>
                <tbody className="divide-y">
                  {telemetry.top_queries.slice(0, 10).map((q) => (
                    <tr key={q.query_normalized}>
                      <td className="py-1.5 font-semibold">{q.query_raw}</td>
                      <td className="py-1.5 text-right font-mono">{q.query_count}</td>
                      <td className="py-1.5 text-right font-mono text-muted-foreground">{q.avg_results}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            ) : (
              <p className="py-4 text-center text-xs text-muted-foreground">No search queries recorded yet.</p>
            )}
          </div>

          <div className="rounded-xl border bg-background p-4">
            <h4 className="mb-2 text-xs font-bold uppercase tracking-wider text-muted-foreground">
              Zero-Result Queries (Supply Gaps)
            </h4>
            {telemetry?.zero_result_queries && telemetry.zero_result_queries.length > 0 ? (
              <table className="w-full text-left text-xs">
                <thead>
                  <tr className="border-b text-muted-foreground">
                    <th className="pb-1.5">Query</th>
                    <th className="pb-1.5 text-right">Count</th>
                    <th className="pb-1.5 text-right">Last Seen</th>
                  </tr>
                </thead>
                <tbody className="divide-y">
                  {telemetry.zero_result_queries.slice(0, 10).map((q) => (
                    <tr key={q.query_normalized}>
                      <td className="py-1.5 font-semibold text-amber-700">{q.query_raw}</td>
                      <td className="py-1.5 text-right font-mono">{q.query_count}</td>
                      <td className="py-1.5 text-right text-muted-foreground">{fmtDate(q.last_seen)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            ) : (
              <p className="py-4 text-center text-xs text-muted-foreground">No zero-result queries recorded.</p>
            )}
          </div>
        </div>
      </section>

      {/* Sitemap Architecture & Shards Table */}
      <section aria-label="Sitemap index and partitions" className="rounded-2xl border bg-card p-5">
        <div className="flex flex-wrap items-center justify-between gap-2 border-b pb-3">
          <div>
            <h3 className="font-display text-base font-bold text-foreground flex items-center gap-2">
              <FileCode2 className="size-4 text-primary" /> Sitemap Index &amp; Partition Feeds
            </h3>
            <p className="text-xs text-muted-foreground">
              Database-driven XML feeds using canonical origin {data.siteOrigin} (sharded at 10,000 URLs per file).
            </p>
          </div>
          <div className="flex items-center gap-3 text-xs">
            <a
              href="/sitemap.xml"
              target="_blank"
              rel="noopener noreferrer"
              className="inline-flex items-center gap-1 font-semibold text-primary hover:underline"
            >
              /sitemap.xml <ExternalLink className="size-3" />
            </a>
            <a
              href="/robots.txt"
              target="_blank"
              rel="noopener noreferrer"
              className="inline-flex items-center gap-1 font-semibold text-primary hover:underline"
            >
              /robots.txt <ExternalLink className="size-3" />
            </a>
          </div>
        </div>

        <div className="mt-3 overflow-x-auto">
          <table className="w-full text-left text-xs">
            <thead>
              <tr className="border-b text-muted-foreground">
                <th className="py-2 font-semibold">Sitemap Partition URL</th>
                <th className="py-2 font-semibold">Eligible URLs</th>
                <th className="py-2 font-semibold">Last Modified</th>
                <th className="py-2 text-right font-semibold">Inspect</th>
              </tr>
            </thead>
            <tbody className="divide-y">
              {sitemapPartitions.map((part) => {
                const relativePath = part.loc.replace(data.siteOrigin, '');
                return (
                  <tr key={part.loc}>
                    <td className="py-2.5 font-mono font-medium text-foreground">{part.loc}</td>
                    <td className="py-2.5 font-semibold">{part.urlCount}</td>
                    <td className="py-2.5 text-muted-foreground">{fmtDate(part.lastmod)}</td>
                    <td className="py-2.5 text-right">
                      <a
                        href={relativePath}
                        target="_blank"
                        rel="noopener noreferrer"
                        className="inline-flex items-center gap-1 font-semibold text-primary hover:underline"
                      >
                        Open XML <ExternalLink className="size-3" />
                      </a>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      </section>

      {/* SEO Content & Eligibility Health Checks + IndexNow Queue */}
      <div className="grid gap-6 md:grid-cols-2">
        <section aria-label="Content SEO health checks" className="rounded-2xl border bg-card p-5">
          <h3 className="font-display text-base font-bold text-foreground">
            Content &amp; Eligibility Hygiene
          </h3>
          <p className="mt-0.5 text-xs text-muted-foreground">
            Automated guards protecting Zitro Market against thin, duplicate, or expired pages.
          </p>

          <ul className="mt-4 space-y-2.5 text-xs">
            <li className="flex items-center justify-between rounded-lg border bg-background px-3 py-2">
              <span>Empty categories excluded from sitemaps (`noindex, follow`)</span>
              <span className="font-bold text-foreground">
                {Math.max(0, diagnostics.totalActiveCategories - diagnostics.eligibleCategories)} of{' '}
                {diagnostics.totalActiveCategories}
              </span>
            </li>
            <li className="flex items-center justify-between rounded-lg border bg-background px-3 py-2">
              <span>Empty subcategories excluded from sitemaps (`noindex, follow`)</span>
              <span className="font-bold text-foreground">
                {Math.max(0, diagnostics.totalActiveSubcategories - diagnostics.eligibleSubcategories)} of{' '}
                {diagnostics.totalActiveSubcategories}
              </span>
            </li>
            <li className="flex items-center justify-between rounded-lg border bg-background px-3 py-2">
              <span>Published products excluded (inactive/expired seller plan)</span>
              <span className="font-bold text-foreground">
                {diagnostics.excludedProductsInactiveSellerOrEntitlement}
              </span>
            </li>
            <li className="flex items-center justify-between rounded-lg border bg-background px-3 py-2">
              <span>Published services excluded (inactive/expired seller plan)</span>
              <span className="font-bold text-foreground">
                {diagnostics.excludedServicesInactiveSellerOrEntitlement}
              </span>
            </li>
            <li className="flex items-center justify-between rounded-lg border bg-background px-3 py-2">
              <span>Eligible products with short/missing description (&lt; 20 chars)</span>
              <span
                className={`font-bold ${
                  diagnostics.productsMissingDescription > 0 ? 'text-amber-600' : 'text-emerald-600'
                }`}
              >
                {diagnostics.productsMissingDescription}
              </span>
            </li>
            <li className="flex items-center justify-between rounded-lg border bg-background px-3 py-2">
              <span>Eligible showrooms missing bio &amp; tagline</span>
              <span
                className={`font-bold ${
                  diagnostics.showroomsMissingBio > 0 ? 'text-amber-600' : 'text-emerald-600'
                }`}
              >
                {diagnostics.showroomsMissingBio}
              </span>
            </li>
          </ul>
        </section>

        {/* IndexNow & Queue Status */}
        <section aria-label="IndexNow and Webmaster Tools status" className="rounded-2xl border bg-card p-5">
          <div className="flex items-center justify-between">
            <h3 className="font-display text-base font-bold text-foreground flex items-center gap-2">
              <Globe className="size-4 text-primary" /> IndexNow &amp; Discovery Queue Status
            </h3>
            {data.indexNowConfigured ? (
              <span className="inline-flex items-center gap-1 rounded-full bg-emerald-500/10 px-2.5 py-0.5 text-[11px] font-bold text-emerald-600">
                <CheckCircle2 className="size-3.5" /> Key Configured
              </span>
            ) : (
              <span className="inline-flex items-center gap-1 rounded-full bg-amber-500/10 px-2.5 py-0.5 text-[11px] font-bold text-amber-600">
                <AlertTriangle className="size-3.5" /> Key Awaiting Env Setup
              </span>
            )}
          </div>
          <p className="mt-0.5 text-xs text-muted-foreground">
            Automated push notification queue with bounded exponential backoff for Bing, Yandex, and IndexNow engines.
          </p>

          <div className="mt-4 grid grid-cols-2 gap-2.5 sm:grid-cols-4 text-center">
            <div className="rounded-xl border bg-background p-3">
              <p className="text-[10px] font-semibold uppercase text-muted-foreground">Pending</p>
              <p className="mt-1 font-display text-lg font-extrabold text-foreground">
                {outbox.pendingCount !== null ? outbox.pendingCount : '—'}
              </p>
            </div>
            <div className="rounded-xl border bg-background p-3">
              <p className="text-[10px] font-semibold uppercase text-muted-foreground">Submitted</p>
              <p className="mt-1 font-display text-lg font-extrabold text-emerald-600">
                {outbox.submittedCount !== null ? outbox.submittedCount : '—'}
              </p>
            </div>
            <div className="rounded-xl border bg-background p-3">
              <p className="text-[10px] font-semibold uppercase text-muted-foreground">Failed (Retrying)</p>
              <p className="mt-1 font-display text-lg font-extrabold text-amber-600">
                {outbox.failedCount !== null ? outbox.failedCount : '—'}
              </p>
            </div>
            <div className="rounded-xl border bg-background p-3">
              <p className="text-[10px] font-semibold uppercase text-muted-foreground">Terminal Dead-Letter</p>
              <p className="mt-1 font-display text-lg font-extrabold text-destructive">
                {outbox.deadLetterCount !== null ? outbox.deadLetterCount : '—'}
              </p>
            </div>
          </div>

          <div className="mt-4 flex flex-wrap items-center gap-2">
            <Button
              variant="outline"
              size="sm"
              onClick={() => processQueueMutation.mutate()}
              disabled={
                processQueueMutation.isPending ||
                !outbox.countsAvailable ||
                ((outbox.pendingCount ?? 0) + (outbox.failedCount ?? 0) === 0)
              }
            >
              <Play className="mr-1.5 size-3.5" />
              {processQueueMutation.isPending ? 'Processing Queue…' : 'Process Due Queue Now'}
            </Button>
            {((outbox.failedCount ?? 0) > 0 || (outbox.deadLetterCount ?? 0) > 0) && (
              <Button
                variant="outline"
                size="sm"
                onClick={() => retryMutation.mutate()}
                disabled={retryMutation.isPending}
              >
                <RotateCcw className="mr-1.5 size-3.5" />
                {retryMutation.isPending ? 'Resetting…' : 'Retry Failed Events'}
              </Button>
            )}
          </div>

          <div className="mt-4 space-y-2 rounded-xl border bg-secondary/30 p-3.5 text-xs">
            <p className="font-bold text-foreground">Automated Dispatch Architecture</p>
            <p className="text-muted-foreground flex items-center gap-1.5">
              <Clock className="size-3.5 text-primary shrink-0" />
              <strong>Scheduled Cron</strong>: Runs every 10 minutes via{' '}
              <code className="rounded bg-background px-1.5 py-0.5 font-mono text-[11px]">
                {data.cronEndpointUrl}
              </code>
              .
            </p>
            <p className="text-muted-foreground">
              <strong>IndexNow Key Location</strong>:{' '}
              <code className="rounded bg-background px-1.5 py-0.5 font-mono text-[11px]">
                {data.indexNowKeyLocation}
              </code>
            </p>
          </div>
        </section>
      </div>

      {/* Recent Discovery Outbox Queue */}
      {outbox.recentItems.length > 0 && (
        <section aria-label="Recent discovery outbox events" className="rounded-2xl border bg-card p-5">
          <div className="flex flex-wrap items-center justify-between gap-2 border-b pb-3">
            <div>
              <h3 className="font-display text-base font-bold text-foreground">
                Recent Discovery Outbox Events
              </h3>
              <p className="text-xs text-muted-foreground">
                Deduplicated lifecycle changes queued for search engine discovery and IndexNow.
              </p>
            </div>
            <div className="flex items-center gap-2">
              <span className="text-xs text-muted-foreground">
                Total Queue Records: <strong>{outbox.totalEvents ?? '—'}</strong>
              </span>
            </div>
          </div>
          <div className="mt-3 overflow-x-auto">
            <table className="w-full text-left text-xs">
              <thead>
                <tr className="border-b text-muted-foreground">
                  <th className="py-2 font-semibold">Canonical URL</th>
                  <th className="py-2 font-semibold">Entity</th>
                  <th className="py-2 font-semibold">Event</th>
                  <th className="py-2 font-semibold">Status</th>
                  <th className="py-2 font-semibold">Attempts</th>
                  <th className="py-2 font-semibold">Last Error</th>
                  <th className="py-2 font-semibold">Updated</th>
                </tr>
              </thead>
              <tbody className="divide-y">
                {outbox.recentItems.map((item) => (
                  <tr key={item.id}>
                    <td className="py-2 font-mono text-foreground max-w-[260px] truncate" title={item.canonical_url}>
                      {item.canonical_url}
                    </td>
                    <td className="py-2 capitalize text-muted-foreground">{item.entity_type}</td>
                    <td className="py-2 capitalize text-muted-foreground">{item.event_type}</td>
                    <td className="py-2">
                      <span
                        className={`rounded-full px-2 py-0.5 text-[10px] font-bold uppercase ${
                          item.status === 'submitted'
                            ? 'bg-emerald-500/10 text-emerald-600'
                            : item.status === 'failed'
                            ? 'bg-amber-500/10 text-amber-600'
                            : item.status === 'dead_letter'
                            ? 'bg-destructive/10 text-destructive'
                            : 'bg-primary/10 text-primary'
                        }`}
                      >
                        {item.status}
                      </span>
                    </td>
                    <td className="py-2 font-mono">{item.attempts}</td>
                    <td className="py-2 max-w-[200px] truncate text-muted-foreground" title={item.last_error ?? 'None'}>
                      {item.last_error ?? '—'}
                    </td>
                    <td className="py-2 text-muted-foreground">{fmtDate(item.updated_at)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </section>
      )}
    </div>
  );
}
