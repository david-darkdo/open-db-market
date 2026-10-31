import { createFileRoute } from '@tanstack/react-router';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  AlertTriangle,
  CheckCircle2,
  ExternalLink,
  FileCode2,
  Globe,
  RefreshCw,
  SearchCheck,
  Send,
} from 'lucide-react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';
import { fmtDate } from '@/lib/admin';
import {
  dispatchAdminIndexNowFn,
  getAdminSeoOverviewFn,
} from '@/lib/seo-admin.functions';

export const Route = createFileRoute('/admin/seo')({
  component: AdminSearchDiscoveryPage,
});

function AdminSearchDiscoveryPage() {
  const qc = useQueryClient();

  const { data, isLoading, error, refetch, isFetching } = useQuery({
    queryKey: ['admin-seo-overview'],
    queryFn: () => getAdminSeoOverviewFn(),
    staleTime: 30_000,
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

  if (isLoading) {
    return (
      <div className="py-12 text-sm text-muted-foreground">
        Loading Search Discovery Command Centre…
      </div>
    );
  }

  if (error || !data) {
    return (
      <div role="alert" className="rounded-xl border border-destructive/30 bg-destructive/10 p-6 text-sm text-destructive">
        Could not load Search Discovery metrics. Ensure your account has administrator permissions.
      </div>
    );
  }

  const { counts, diagnostics, sitemapPartitions, outbox } = data;

  return (
    <div className="space-y-8 pb-16">
      {/* Header */}
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div>
          <div className="flex items-center gap-2">
            <SearchCheck className="size-5 text-primary" />
            <h2 className="font-display text-xl font-extrabold text-foreground">
              Search Discovery Command Centre
            </h2>
          </div>
          <p className="mt-1 text-xs text-muted-foreground">
            Live indexable inventory, database-driven XML sitemaps, structured data coverage, and IndexNow notification health for{' '}
            <span className="font-semibold text-foreground">{data.siteOrigin}</span>.
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <Button
            variant="outline"
            size="sm"
            onClick={() => void refetch()}
            disabled={isFetching}
          >
            <RefreshCw className={`mr-1.5 size-3.5 ${isFetching ? 'animate-spin' : ''}`} />
            Refresh Diagnostics
          </Button>
          <Button
            size="sm"
            onClick={() => dispatchMutation.mutate('all_eligible')}
            disabled={dispatchMutation.isPending}
          >
            <Send className="mr-1.5 size-3.5" />
            {dispatchMutation.isPending ? 'Submitting…' : 'Push Eligible URLs to IndexNow'}
          </Button>
        </div>
      </div>

      {/* Indexable URL Inventory Cards */}
      <section aria-label="Indexable URL inventory">
        <h3 className="mb-3 text-xs font-bold uppercase tracking-wider text-muted-foreground">
          Eligible Indexable URLs in Sitemap
        </h3>
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-6">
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
            <p className="text-[11px] font-semibold uppercase text-muted-foreground">Categories & Subs</p>
            <p className="mt-1 font-display text-2xl font-extrabold text-foreground">
              {counts.categoriesAndSubcategories}
            </p>
            <p className="mt-0.5 text-[11px] text-muted-foreground">
              {diagnostics.eligibleCategories} cats · {diagnostics.eligibleSubcategories} subs
            </p>
          </div>
          <div className="rounded-xl border bg-card p-4">
            <p className="text-[11px] font-semibold uppercase text-muted-foreground">Core Pages</p>
            <p className="mt-1 font-display text-2xl font-extrabold text-foreground">
              {counts.staticPages}
            </p>
            <p className="mt-0.5 text-[11px] text-muted-foreground">/ & /services</p>
          </div>
        </div>
      </section>

      {/* Sitemap Architecture & Shards Table */}
      <section aria-label="Sitemap index and partitions" className="rounded-2xl border bg-card p-5">
        <div className="flex flex-wrap items-center justify-between gap-2 border-b pb-3">
          <div>
            <h3 className="font-display text-base font-bold text-foreground flex items-center gap-2">
              <FileCode2 className="size-4 text-primary" /> Sitemap Index & Partition Feeds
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

      {/* SEO Content & Eligibility Health Checks */}
      <div className="grid gap-6 md:grid-cols-2">
        <section aria-label="Content SEO health checks" className="rounded-2xl border bg-card p-5">
          <h3 className="font-display text-base font-bold text-foreground">
            Content & Eligibility Hygiene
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

        {/* IndexNow & Search Engine Console Readiness */}
        <section aria-label="IndexNow and Webmaster Tools status" className="rounded-2xl border bg-card p-5">
          <div className="flex items-center justify-between">
            <h3 className="font-display text-base font-bold text-foreground flex items-center gap-2">
              <Globe className="size-4 text-primary" /> IndexNow &amp; Search Console Status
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
            Push notification queue for Bing, Yandex, and participating IndexNow search engines.
          </p>

          <div className="mt-4 grid grid-cols-3 gap-2.5 text-center">
            <div className="rounded-xl border bg-background p-3">
              <p className="text-[10px] font-semibold uppercase text-muted-foreground">Pending</p>
              <p className="mt-1 font-display text-lg font-extrabold text-foreground">
                {outbox.pendingCount}
              </p>
            </div>
            <div className="rounded-xl border bg-background p-3">
              <p className="text-[10px] font-semibold uppercase text-muted-foreground">Submitted</p>
              <p className="mt-1 font-display text-lg font-extrabold text-emerald-600">
                {outbox.submittedCount}
              </p>
            </div>
            <div className="rounded-xl border bg-background p-3">
              <p className="text-[10px] font-semibold uppercase text-muted-foreground">Failed</p>
              <p className="mt-1 font-display text-lg font-extrabold text-amber-600">
                {outbox.failedCount}
              </p>
            </div>
          </div>

          <div className="mt-4 space-y-2 rounded-xl border bg-secondary/30 p-3.5 text-xs">
            <p className="font-bold text-foreground">Search Engine Submission Endpoints</p>
            <p className="text-muted-foreground">
              1. <strong>Google Search Console &amp; Bing Webmaster Tools</strong>: Submit{' '}
              <code className="rounded bg-background px-1.5 py-0.5 font-mono text-[11px]">
                {data.sitemapIndexUrl}
              </code>
            </p>
            <p className="text-muted-foreground">
              2. <strong>IndexNow Key Verification URL</strong>:{' '}
              <code className="rounded bg-background px-1.5 py-0.5 font-mono text-[11px]">
                {data.indexNowKeyLocation}
              </code>{' '}
              (set <code className="font-mono">INDEXNOW_KEY</code> in server environment variables).
            </p>
          </div>
        </section>
      </div>

      {/* Recent Discovery Outbox Queue */}
      {outbox.recentItems.length > 0 && (
        <section aria-label="Recent discovery outbox events" className="rounded-2xl border bg-card p-5">
          <div className="flex items-center justify-between border-b pb-3">
            <div>
              <h3 className="font-display text-base font-bold text-foreground">
                Recent Discovery Outbox Events
              </h3>
              <p className="text-xs text-muted-foreground">
                Deduplicated lifecycle changes queued for IndexNow push notification.
              </p>
            </div>
            <Button
              variant="outline"
              size="sm"
              onClick={() => dispatchMutation.mutate('outbox')}
              disabled={dispatchMutation.isPending || outbox.pendingCount + outbox.failedCount === 0}
            >
              Process Pending Queue ({outbox.pendingCount + outbox.failedCount})
            </Button>
          </div>
          <div className="mt-3 overflow-x-auto">
            <table className="w-full text-left text-xs">
              <thead>
                <tr className="border-b text-muted-foreground">
                  <th className="py-2 font-semibold">Canonical URL</th>
                  <th className="py-2 font-semibold">Entity</th>
                  <th className="py-2 font-semibold">Event</th>
                  <th className="py-2 font-semibold">Status</th>
                  <th className="py-2 font-semibold">Updated</th>
                </tr>
              </thead>
              <tbody className="divide-y">
                {outbox.recentItems.map((item) => (
                  <tr key={item.id}>
                    <td className="py-2 font-mono text-foreground">{item.canonical_url}</td>
                    <td className="py-2 capitalize text-muted-foreground">{item.entity_type}</td>
                    <td className="py-2 capitalize text-muted-foreground">{item.event_type}</td>
                    <td className="py-2">
                      <span
                        className={`rounded-full px-2 py-0.5 text-[10px] font-bold uppercase ${
                          item.status === 'submitted'
                            ? 'bg-emerald-500/10 text-emerald-600'
                            : item.status === 'failed'
                              ? 'bg-destructive/10 text-destructive'
                              : 'bg-primary/10 text-primary'
                        }`}
                      >
                        {item.status}
                      </span>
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
