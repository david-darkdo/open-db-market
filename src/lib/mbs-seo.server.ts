/**
 * Zitro Market — MBS Central SEO Intelligence API Client (Server-Only)
 *
 * Connects Zitro Market to the MBS Google SEO Performance Report API.
 * Reads MBS_SEO_API_BASE_URL and MBS_SEO_API_KEY from the server environment.
 * All credentials remain strictly server-side and are NEVER exposed to the client.
 */

import fs from 'node:fs';
import path from 'node:path';

function resolveMbsCredentials(): { baseUrl: string; apiKey: string } {
  let baseUrl = process.env.MBS_SEO_API_BASE_URL || process.env.MBS_API_BASE_URL || '';
  let apiKey = process.env.MBS_SEO_API_KEY || process.env.MBS_API_KEY || '';

  // Fallback to reading .env.local if running in local development mode without pre-loaded env
  if (!baseUrl || !apiKey) {
    try {
      const candidates = [
        path.resolve(process.cwd(), '.env.local'),
        path.resolve(process.cwd(), '.env'),
      ];
      for (const envPath of candidates) {
        if (fs.existsSync(envPath)) {
          const content = fs.readFileSync(envPath, 'utf8');
          for (const line of content.split(/\r?\n/)) {
            const m = line.match(/^([^#=]+)=(.*)$/);
            if (m) {
              const k = m[1].trim();
              const v = m[2].trim().replace(/^["']|["']$/g, '');
              if (!baseUrl && (k === 'MBS_SEO_API_BASE_URL' || k === 'MBS_API_BASE_URL')) baseUrl = v;
              if (!apiKey && (k === 'MBS_SEO_API_KEY' || k === 'MBS_API_KEY')) apiKey = v;
            }
          }
        }
        if (baseUrl && apiKey) break;
      }
    } catch {
      // Ignore file reading errors in production containers
    }
  }

  return { baseUrl, apiKey };
}

export interface MbsGscSummary {
  rowCount: number;
  totalClicks: number;
  totalImpressions: number;
  averageCtr: number;
  averagePosition: number;
}

export interface MbsGscDailyRow {
  date: string;
  clicks: number;
  impressions: number;
  ctr: number;
  position: number;
}

export interface MbsSitemapStatus {
  path: string;
  isSitemapIndex: boolean;
  isPending: boolean;
  lastSubmitted: string | null;
  lastDownloaded: string | null;
  warningsCount: number;
  errorsCount: number;
  submittedUrls: number;
  indexedUrls: number;
}

export interface MbsUrlInspectionResult {
  url: string;
  verdict: string;
  coverageState: string;
  robotsTxtState: string;
  indexingState: string;
  pageFetchState: string;
  googleCanonical: string | null;
  userCanonical: string | null;
  lastCrawlTime: string | null;
  crawledAs: string | null;
  referringUrls: string[];
  sitemaps: string[];
}

export interface MbsBingSitemapStatus {
  path: string;
  type: string;
  status: string;
  urlCount: number;
  lastCrawled: string | null;
  submitted: string | null;
}

export interface MbsBingOverview {
  connected: boolean;
  siteUrl: string;
  summary?: MbsGscSummary;
  latestCrawlStat?: {
    date: string;
    inIndex: number;
    crawledPages: number;
    crawlErrors: number;
    code2xx: number;
    code4xx: number;
    code5xx: number;
  } | null;
  quota?: {
    dailyQuota: number;
    monthlyQuota: number;
  } | null;
  sitemaps: MbsBingSitemapStatus[];
  error?: string;
}

export interface MbsSeoOverviewResponse {
  configured: boolean;
  connected: boolean;
  projectSlug?: string;
  primaryDomain?: string;
  propertyIdentifier?: string;
  googleVerified?: boolean;
  permissionLevel?: string;
  lastSyncedAt?: string;
  summary?: MbsGscSummary;
  dailyRows?: MbsGscDailyRow[];
  topPages?: Array<{ page: string; clicks: number; impressions: number; ctr: number; position: number }>;
  sitemaps?: MbsSitemapStatus[];
  gscError?: string;
  bing?: MbsBingOverview;
  error?: string;
}

/** Fetch high-level GSC + Bing search analytics, properties, crawl stats, and sitemap status via MBS */
export async function getMbsSeoOverview(options?: {
  startDate?: string;
  endDate?: string;
}): Promise<MbsSeoOverviewResponse> {
  const { baseUrl, apiKey } = resolveMbsCredentials();

  if (!baseUrl || !apiKey) {
    return {
      configured: false,
      connected: false,
      error: 'MBS SEO API credentials (MBS_SEO_API_BASE_URL / MBS_SEO_API_KEY) not configured.',
    };
  }

  const headers = {
    Authorization: `Bearer ${apiKey}`,
    'x-api-key': apiKey,
    'Content-Type': 'application/json',
  };

  try {
    const end = options?.endDate || new Date().toISOString().split('T')[0];
    const startDateObj = new Date();
    startDateObj.setDate(startDateObj.getDate() - 30);
    const start = options?.startDate || startDateObj.toISOString().split('T')[0];

    // 1. Fetch properties, Google sitemaps, and Bing Webmaster endpoints in parallel
    const [propRes, sitemapRes, bingSitemapRes, bingCrawlRes, bingAnalyticsRes] = await Promise.all([
      fetch(`${baseUrl}/v1/properties`, { headers, signal: AbortSignal.timeout(10000) }),
      fetch(`${baseUrl}/v1/sitemaps?siteUrl=sc-domain:zitromarket.com`, { headers, signal: AbortSignal.timeout(10000) }),
      fetch(`${baseUrl}/v1/sitemaps?provider=bing&siteUrl=${encodeURIComponent('https://zitromarket.com')}`, { headers, signal: AbortSignal.timeout(10000) }),
      fetch(`${baseUrl}/v1/crawl-stats?provider=bing&siteUrl=${encodeURIComponent('https://zitromarket.com/')}`, { headers, signal: AbortSignal.timeout(10000) }),
      fetch(`${baseUrl}/v1/search-analytics`, {
        method: 'POST',
        headers,
        body: JSON.stringify({
          provider: 'bing',
          siteUrl: 'https://zitromarket.com/',
          startDate: start,
          endDate: end,
          dimensions: ['date'],
        }),
        signal: AbortSignal.timeout(10000),
      }),
    ]);

    const propData = await propRes.json();
    const sitemapData = await sitemapRes.json();
    const bingSitemapData = await bingSitemapRes.json().catch(() => ({ ok: false }));
    const bingCrawlData = await bingCrawlRes.json().catch(() => ({ ok: false }));
    const bingAnalyticsData = await bingAnalyticsRes.json().catch(() => ({ ok: false }));

    const assignedProp = propData.assigned_properties?.[0];
    const propertyIdentifier = assignedProp?.property_identifier || 'sc-domain:zitromarket.com';
    const googleConnected = Boolean(propData.google_oauth_connected);

    // Build Bing overview independently so Bing telemetry still works even if Google OAuth is revoked
    const bingSitemaps: MbsBingSitemapStatus[] = Array.isArray(bingSitemapData?.sitemaps)
      ? bingSitemapData.sitemaps.map((s: any) => ({
          path: String(s.path || ''),
          type: String(s.type || 'Sitemap'),
          status: String(s.status || 'Unknown'),
          urlCount: Number(s.url_count ?? 0),
          lastCrawled: s.last_crawled || null,
          submitted: s.submitted || null,
        }))
      : [];

    const crawlStatsArr = Array.isArray(bingCrawlData?.crawl_stats) ? bingCrawlData.crawl_stats : [];
    const latestCrawlRaw = crawlStatsArr.length > 0 ? crawlStatsArr[crawlStatsArr.length - 1] : null;
    const bingRawSummary = bingAnalyticsData?.summary;

    const bingOverview: MbsBingOverview = {
      connected: Boolean(bingSitemapData?.ok || bingCrawlData?.ok || bingAnalyticsData?.ok),
      siteUrl: bingSitemapData?.property_identifier || 'https://zitromarket.com/',
      ...(bingRawSummary
        ? {
            summary: {
              rowCount: Number(bingRawSummary.row_count || 0),
              totalClicks: Number(bingRawSummary.total_clicks || 0),
              totalImpressions: Number(bingRawSummary.total_impressions || 0),
              averageCtr: Number(bingRawSummary.average_ctr || 0),
              averagePosition: Number(bingRawSummary.average_position || -1),
            },
          }
        : {}),
      latestCrawlStat: latestCrawlRaw
        ? {
            date: String(latestCrawlRaw.date || ''),
            inIndex: Number(latestCrawlRaw.in_index ?? 0),
            crawledPages: Number(latestCrawlRaw.crawled_pages ?? 0),
            crawlErrors: Number(latestCrawlRaw.crawl_errors ?? 0),
            code2xx: Number(latestCrawlRaw.code_2xx ?? 0),
            code4xx: Number(latestCrawlRaw.code_4xx ?? 0),
            code5xx: Number(latestCrawlRaw.code_5xx ?? 0),
          }
        : null,
      quota: bingCrawlData?.submission_quota
        ? {
            dailyQuota: Number(bingCrawlData.submission_quota.daily_quota ?? 0),
            monthlyQuota: Number(bingCrawlData.submission_quota.monthly_quota ?? 0),
          }
        : null,
      sitemaps: bingSitemaps,
      ...(!bingSitemapData?.ok && bingSitemapData?.error?.message
        ? { error: String(bingSitemapData.error.message) }
        : {}),
    };

    if (!googleConnected || !sitemapRes.ok) {
      const gscErrMsg =
        sitemapData?.error?.message ||
        propData?.error?.message ||
        'Google Search Console OAuth authorization is disconnected/revoked in MBS and requires owner re-authorization.';
      return {
        configured: true,
        connected: false,
        projectSlug: propData.project_slug || 'zitro-market',
        propertyIdentifier,
        googleVerified: assignedProp?.google_verified ?? true,
        permissionLevel: assignedProp?.permission_level || 'siteOwner',
        lastSyncedAt: assignedProp?.last_synced_at,
        gscError: gscErrMsg,
        bing: bingOverview,
      };
    }

    // 2. Fetch Google Search Console analytics when Google OAuth is connected
    const [dailyRes, pagesRes] = await Promise.all([
      fetch(`${baseUrl}/v1/search-analytics`, {
        method: 'POST',
        headers,
        body: JSON.stringify({
          siteUrl: propertyIdentifier,
          startDate: start,
          endDate: end,
          dimensions: ['date'],
        }),
        signal: AbortSignal.timeout(10000),
      }),
      fetch(`${baseUrl}/v1/search-analytics`, {
        method: 'POST',
        headers,
        body: JSON.stringify({
          siteUrl: propertyIdentifier,
          startDate: start,
          endDate: end,
          dimensions: ['page'],
          rowLimit: 20,
        }),
        signal: AbortSignal.timeout(10000),
      }),
    ]);

    const dailyData = await dailyRes.json();
    const pagesData = await pagesRes.json();

    if (!dailyRes.ok || dailyData?.ok === false) {
      return {
        configured: true,
        connected: false,
        projectSlug: propData.project_slug || 'zitro-market',
        propertyIdentifier,
        googleVerified: assignedProp?.google_verified ?? true,
        permissionLevel: assignedProp?.permission_level || 'siteOwner',
        lastSyncedAt: assignedProp?.last_synced_at,
        gscError: dailyData?.error?.message || `HTTP ${dailyRes.status}: Failed to fetch Google search analytics.`,
        bing: bingOverview,
      };
    }

    const rawSummary = dailyData.summary || {};
    const summary: MbsGscSummary = {
      rowCount: rawSummary.row_count || 0,
      totalClicks: rawSummary.total_clicks || 0,
      totalImpressions: rawSummary.total_impressions || 0,
      averageCtr: rawSummary.average_ctr || 0,
      averagePosition: rawSummary.average_position || 0,
    };

    const dailyRows: MbsGscDailyRow[] = (dailyData.rows || []).map((r: any) => ({
      date: r.dimensions?.date || '',
      clicks: r.clicks || 0,
      impressions: r.impressions || 0,
      ctr: r.ctr || 0,
      position: r.position || 0,
    }));

    const topPages = (pagesData.rows || []).map((r: any) => ({
      page: r.dimensions?.page || '',
      clicks: r.clicks || 0,
      impressions: r.impressions || 0,
      ctr: r.ctr || 0,
      position: r.position || 0,
    }));

    const sitemaps: MbsSitemapStatus[] = (sitemapData.sitemaps || []).map((s: any) => {
      const content = s.contents?.[0] || {};
      return {
        path: s.path || '',
        isSitemapIndex: Boolean(s.is_sitemap_index),
        isPending: Boolean(s.is_pending),
        lastSubmitted: s.last_submitted || null,
        lastDownloaded: s.last_downloaded || null,
        warningsCount: s.warnings_count || 0,
        errorsCount: s.errors_count || 0,
        submittedUrls: parseInt(content.submitted || '0', 10),
        indexedUrls: parseInt(content.indexed || '0', 10),
      };
    });

    return {
      configured: true,
      connected: true,
      projectSlug: propData.project_slug || 'zitro-market',
      propertyIdentifier,
      googleVerified: assignedProp?.google_verified ?? true,
      permissionLevel: assignedProp?.permission_level || 'siteOwner',
      lastSyncedAt: assignedProp?.last_synced_at,
      summary,
      dailyRows,
      topPages,
      sitemaps,
      bing: bingOverview,
    };
  } catch (err: any) {
    return {
      configured: true,
      connected: false,
      error: err?.message || 'Failed to communicate with MBS SEO API.',
    };
  }
}

/** Inspect any URL via Google Search Console through MBS */
export async function inspectMbsUrl(
  inspectionUrl: string,
  siteUrl = 'sc-domain:zitromarket.com'
): Promise<{ ok: boolean; inspection?: MbsUrlInspectionResult; error?: string }> {
  const { baseUrl, apiKey } = resolveMbsCredentials();

  if (!baseUrl || !apiKey) {
    return { ok: false, error: 'MBS SEO API credentials not configured.' };
  }

  const headers = {
    Authorization: `Bearer ${apiKey}`,
    'x-api-key': apiKey,
    'Content-Type': 'application/json',
  };

  try {
    const res = await fetch(`${baseUrl}/v1/url-inspection`, {
      method: 'POST',
      headers,
      body: JSON.stringify({
        site_url: siteUrl,
        inspection_url: inspectionUrl,
      }),
      signal: AbortSignal.timeout(10000),
    });

    const data = await res.json();
    if (!res.ok || !data.ok) {
      return {
        ok: false,
        error: data.error?.message || `HTTP ${res.status}: Failed to inspect URL.`,
      };
    }

    const insp = data.inspection || {};
    return {
      ok: true,
      inspection: {
        url: data.inspected_url || inspectionUrl,
        verdict: insp.verdict || 'NEUTRAL',
        coverageState: insp.coverage_state || 'UNKNOWN',
        robotsTxtState: insp.robots_txt_state || 'ROBOTS_TXT_STATE_UNSPECIFIED',
        indexingState: insp.indexing_state || 'INDEXING_STATE_UNSPECIFIED',
        pageFetchState: insp.page_fetch_state || 'PAGE_FETCH_STATE_UNSPECIFIED',
        googleCanonical: insp.google_canonical || null,
        userCanonical: insp.user_canonical || null,
        lastCrawlTime: insp.last_crawl_time || null,
        crawledAs: insp.crawled_as || null,
        referringUrls: insp.referring_urls || [],
        sitemaps: insp.sitemaps || [],
      },
    };
  } catch (err: any) {
    return { ok: false, error: err?.message || 'Failed to inspect URL via MBS.' };
  }
}

/** Submit a sitemap URL to Google Search Console or Microsoft Bing via MBS */
export async function submitMbsSitemap(
  sitemapPath = 'https://zitromarket.com/sitemap.xml',
  siteUrl?: string,
  provider: 'google' | 'bing' = 'google'
): Promise<{ ok: boolean; message?: string; error?: string }> {
  const { baseUrl, apiKey } = resolveMbsCredentials();

  if (!baseUrl || !apiKey) {
    return { ok: false, error: 'MBS SEO API credentials not configured.' };
  }

  const headers = {
    Authorization: `Bearer ${apiKey}`,
    'x-api-key': apiKey,
    'Content-Type': 'application/json',
  };

  const resolvedSiteUrl =
    siteUrl || (provider === 'bing' ? 'https://zitromarket.com/' : 'sc-domain:zitromarket.com');

  try {
    const res = await fetch(`${baseUrl}/v1/sitemaps/submit`, {
      method: 'POST',
      headers,
      body: JSON.stringify({
        provider,
        site_url: resolvedSiteUrl,
        feedpath: sitemapPath,
        sitemap_url: sitemapPath,
      }),
      signal: AbortSignal.timeout(10000),
    });

    const data = await res.json();
    if (!res.ok || !data.ok) {
      return {
        ok: false,
        error: data.error?.message || `HTTP ${res.status}: Failed to submit sitemap.`,
      };
    }

    return {
      ok: true,
      message: data.message || `Sitemap submitted to ${provider === 'bing' ? 'Bing Webmaster Tools' : 'Google Search Console'}.`,
    };
  } catch (err: any) {
    return { ok: false, error: err?.message || 'Failed to submit sitemap via MBS.' };
  }
}
