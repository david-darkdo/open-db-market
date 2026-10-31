import { SITE_ORIGIN, canonicalPath } from './seo.ts';

export const INDEXNOW_ENDPOINT = 'https://api.indexnow.org/indexnow';
export const INDEXNOW_HOST = 'zitromarket.com';
export const INDEXNOW_MAX_BATCH = 10_000;
export const INDEXNOW_DEDUPE_WINDOW_MS = 15 * 60 * 1000; // 15 minutes

const NON_INDEXABLE_PREFIXES = [
  '/admin',
  '/sell',
  '/cart',
  '/auth',
  '/profile',
  '/saved',
  '/settings',
  '/subscription',
  '/create',
  '/search',
  '/media',
] as const;

const recentSubmissionMap = new Map<string, number>();

/**
 * Retrieve the configured server-side IndexNow key, or null if not configured.
 * Valid IndexNow keys are 8..128 characters of [a-zA-Z0-9-].
 */
export function getServerIndexNowKey(): string | null {
  const raw = (process.env['INDEXNOW_KEY'] ?? '').trim();
  if (!raw) return null;
  if (!/^[a-zA-Z0-9-]{8,128}$/.test(raw)) return null;
  return raw;
}

/**
 * Validate and normalize a candidate URL or path into a canonical https://zitromarket.com URL.
 * Rejects external hosts, preview origins, and non-indexable paths (/admin, /search, /cart, etc.).
 */
export function validateAndNormalizeIndexNowUrl(candidate: string): string | null {
  const trimmed = (candidate ?? '').trim();
  if (!trimmed) return null;

  let pathname = trimmed;

  if (/^https?:\/\//i.test(trimmed)) {
    try {
      const parsed = new URL(trimmed);
      if (parsed.origin !== SITE_ORIGIN) {
        return null;
      }
      pathname = parsed.pathname;
    } catch {
      return null;
    }
  } else if (!trimmed.startsWith('/')) {
    return null;
  }

  const normalizedPath = canonicalPath(pathname);

  for (const prefix of NON_INDEXABLE_PREFIXES) {
    if (normalizedPath === prefix || normalizedPath.startsWith(`${prefix}/`)) {
      return null;
    }
  }

  return `${SITE_ORIGIN}${normalizedPath}`;
}

/**
 * Filter, normalize, and deduplicate a batch of candidate URLs.
 */
export function prepareIndexNowUrlBatch(
  candidates: string[],
  options: { enforceCooldown?: boolean; nowMs?: number } = {}
): string[] {
  const now = options.nowMs ?? Date.now();
  const enforceCooldown = options.enforceCooldown ?? false;
  const unique = new Set<string>();

  for (const raw of candidates) {
    const valid = validateAndNormalizeIndexNowUrl(raw);
    if (!valid) continue;

    if (enforceCooldown) {
      const lastSent = recentSubmissionMap.get(valid);
      if (lastSent !== undefined && now - lastSent < INDEXNOW_DEDUPE_WINDOW_MS) {
        continue;
      }
    }

    unique.add(valid);
    if (unique.size >= INDEXNOW_MAX_BATCH) break;
  }

  return [...unique];
}

/**
 * Compute bounded exponential backoff in seconds for retry scheduling.
 */
export function computeIndexNowBackoffSeconds(attempts: number): number {
  const clamped = Math.max(1, Math.min(attempts, 8));
  return Math.min(3600 * 6, 60 * Math.pow(2, clamped - 1));
}

export interface IndexNowSubmissionResult {
  configured: boolean;
  submittedCount: number;
  accepted: boolean;
  httpStatus: number | null;
  urls: string[];
  error?: string | undefined;
}

/**
 * Submit a batch of canonical Zitro Market URLs to IndexNow on the server.
 * Never throws: network or upstream errors are captured in the returned result.
 */
export async function submitIndexNowBatch(
  candidates: string[],
  options: { enforceCooldown?: boolean; keyOverride?: string | null } = {}
): Promise<IndexNowSubmissionResult> {
  const key = options.keyOverride !== undefined ? options.keyOverride : getServerIndexNowKey();
  const urls = prepareIndexNowUrlBatch(candidates, {
    enforceCooldown: options.enforceCooldown ?? true,
  });

  if (!key) {
    return {
      configured: false,
      submittedCount: 0,
      accepted: false,
      httpStatus: null,
      urls,
      error: 'INDEXNOW_KEY is not configured in server environment variables.',
    };
  }

  if (urls.length === 0) {
    return {
      configured: true,
      submittedCount: 0,
      accepted: true,
      httpStatus: 200,
      urls: [],
    };
  }

  const payload = {
    host: INDEXNOW_HOST,
    key,
    keyLocation: `${SITE_ORIGIN}/indexnow.txt`,
    urlList: urls,
  };

  try {
    const res = await fetch(INDEXNOW_ENDPOINT, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json; charset=utf-8',
      },
      body: JSON.stringify(payload),
    });

    const accepted = res.status === 200 || res.status === 202;
    if (accepted) {
      const now = Date.now();
      for (const u of urls) {
        recentSubmissionMap.set(u, now);
      }
    }

    return {
      configured: true,
      submittedCount: accepted ? urls.length : 0,
      accepted,
      httpStatus: res.status,
      urls,
      ...(accepted ? {} : { error: `IndexNow responded with HTTP ${res.status}` }),
    };
  } catch (err) {
    return {
      configured: true,
      submittedCount: 0,
      accepted: false,
      httpStatus: null,
      urls,
      error: err instanceof Error ? err.message : 'IndexNow network submission failed',
    };
  }
}
