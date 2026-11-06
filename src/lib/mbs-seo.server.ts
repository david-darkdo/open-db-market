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
  error?: string;
}

/** Fetch high-level GSC search analytics, properties, and sitemap status via MBS */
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
    // 1. Fetch properties & project info
    const [propRes, sitemapRes] = await Promise.all([
      fetch(`${baseUrl}/v1/properties`, { headers }),
      fetch(`${baseUrl}/v1/sitemaps?siteUrl=sc-domain:zitromarket.com`, { headers }),
    ]);

    const propData = await propRes.json();
    const sitemapData = await sitemapRes.json();

    const assignedProp = propData.assigned_properties?.[0];
    const propertyIdentifier = assignedProp?.property_identifier || 'sc-domain:zitromarket.com';

    // 2. Fetch search analytics (default last 30 days)
    const end = options?.endDate || new Date().toISOString().split('T')[0];
    const startDateObj = new Date();
    startDateObj.setDate(startDateObj.getDate() - 30);
    const start = options?.startDate || startDateObj.toISOString().split('T')[0];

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
      }),
    ]);

    const dailyData = await dailyRes.json();
    const pagesData = await pagesRes.json();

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
      connected: Boolean(propData.google_oauth_connected),
      projectSlug: propData.project_slug || 'zitro-market',
      propertyIdentifier,
      googleVerified: assignedProp?.google_verified ?? true,
      permissionLevel: assignedProp?.permission_level || 'siteOwner',
      lastSyncedAt: assignedProp?.last_synced_at,
      summary,
      dailyRows,
      topPages,
      sitemaps,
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

/** Submit a sitemap URL to Google Search Console via MBS */
export async function submitMbsSitemap(
  sitemapPath = 'https://zitromarket.com/sitemap.xml',
  siteUrl = 'sc-domain:zitromarket.com'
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

  try {
    const res = await fetch(`${baseUrl}/v1/sitemaps/submit`, {
      method: 'POST',
      headers,
      body: JSON.stringify({
        site_url: siteUrl,
        feedpath: sitemapPath,
      }),
    });

    const data = await res.json();
    if (!res.ok || !data.ok) {
      return {
        ok: false,
        error: data.error?.message || `HTTP ${res.status}: Failed to submit sitemap.`,
      };
    }

    return { ok: true, message: data.message || 'Sitemap successfully submitted to Google Search Console.' };
  } catch (err: any) {
    return { ok: false, error: err?.message || 'Failed to submit sitemap via MBS.' };
  }
}
