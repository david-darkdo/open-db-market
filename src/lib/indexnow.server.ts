import { SITE_ORIGIN, canonicalPath } from './seo.ts';

export const INDEXNOW_ENDPOINT = 'https://api.indexnow.org/indexnow';
export const INDEXNOW_ENDPOINTS = [
  'https://api.indexnow.org/indexnow',
  'https://www.bing.com/indexnow',
  'https://yandex.com/indexnow',
] as const;
export const INDEXNOW_HOST = 'zitromarket.com';
export const INDEXNOW_MAX_BATCH = 10_000;
export const INDEXNOW_DEDUPE_WINDOW_MS = 15 * 60 * 1000; // 15 minutes
export const INDEXNOW_MAX_RETRIES = 12;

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
 * Parse an HTTP Retry-After header (either integer seconds or IMF-fixdate) into bounded seconds.
 */
export function parseRetryAfterSeconds(headerVal: string | null, nowMs = Date.now()): number | null {
  if (!headerVal) return null;
  const trimmed = headerVal.trim();
  if (!trimmed) return null;
  if (/^\d+$/.test(trimmed)) {
    const secs = Number.parseInt(trimmed, 10);
    return Number.isFinite(secs) && secs > 0 ? Math.min(secs, 43_200) : null;
  }
  const dateMs = Date.parse(trimmed);
  if (!Number.isNaN(dateMs)) {
    const diffSecs = Math.ceil((dateMs - nowMs) / 1000);
    return diffSecs > 0 ? Math.min(diffSecs, 43_200) : null;
  }
  return null;
}

/**
 * Compute bounded exponential backoff in seconds for retry scheduling.
 * HTTP 429 rate-limits start at 15 min (900s) up to 12 hours (43,200s);
 * other transient failures start at 1 min (60s) up to 6 hours (21,600s).
 */
export function computeIndexNowBackoffSeconds(attempts: number, httpStatus?: number | null): number {
  if (httpStatus === 429) {
    const clamped = Math.max(1, Math.min(attempts, 6));
    return Math.min(43_200, 900 * Math.pow(2, clamped - 1));
  }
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
  retryAfterSeconds?: number | null | undefined;
  endpointUsed?: string | undefined;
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
    keyLocation: `${SITE_ORIGIN}/${key}.txt`,
    urlList: urls,
  };

  let lastRes: Response | null = null;
  let lastEndpoint: string = INDEXNOW_ENDPOINTS[0];
  let lastRetryAfter: number | null = null;
  let lastNetworkError: string | null = null;

  for (const endpoint of INDEXNOW_ENDPOINTS) {
    lastEndpoint = endpoint;
    try {
      const res = await fetch(endpoint, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: JSON.stringify(payload),
        signal: AbortSignal.timeout(8000),
      });

      lastRes = res;
      const retryAfter = parseRetryAfterSeconds(res.headers?.get?.('Retry-After') ?? null);
      if (retryAfter !== null) {
        lastRetryAfter = retryAfter;
      }

      if (res.status === 200 || res.status === 202) {
        const now = Date.now();
        for (const u of urls) {
          recentSubmissionMap.set(u, now);
        }
        return {
          configured: true,
          submittedCount: urls.length,
          accepted: true,
          httpStatus: res.status,
          urls,
          endpointUsed: endpoint,
        };
      }

      // Retry next IndexNow gateway on transient throttling (429) or 5xx upstream failure
      if (res.status === 429 || res.status >= 500) {
        continue;
      }

      // Permanent 4xx rejection (400/403/422): stop failing over and report accurately
      return {
        configured: true,
        submittedCount: 0,
        accepted: false,
        httpStatus: res.status,
        urls,
        error: `IndexNow responded with HTTP ${res.status}`,
        retryAfterSeconds: lastRetryAfter,
        endpointUsed: endpoint,
      };
    } catch (err) {
      lastNetworkError = err instanceof Error ? err.message : 'IndexNow network submission failed';
    }
  }

  if (lastRes) {
    return {
      configured: true,
      submittedCount: 0,
      accepted: false,
      httpStatus: lastRes.status,
      urls,
      error: `IndexNow responded with HTTP ${lastRes.status}`,
      retryAfterSeconds: lastRetryAfter,
      endpointUsed: lastEndpoint,
    };
  }

  return {
    configured: true,
    submittedCount: 0,
    accepted: false,
    httpStatus: null,
    urls,
    error: lastNetworkError || 'IndexNow network submission failed',
    retryAfterSeconds: null,
    endpointUsed: lastEndpoint,
  };
}

export interface QueueProcessingReport {
  claimedCount: number;
  submittedCount: number;
  accepted: boolean;
  httpStatus: number | null;
  error?: string | undefined;
  durationMs: number;
  batchesProcessed?: number;
}

/**
 * Process due outbox events safely, idempotently, and within execution time budgets.
 * Uses atomic row locking (FOR UPDATE SKIP LOCKED) to prevent concurrent workers
 * from dispatching the same URLs simultaneously.
 *
 * Supports bounded multi-batch execution: processes multiple batches in one cron invocation
 * while respecting Vercel function timeout limits (stops safely before budget exhaustion).
 * Records an execution audit row in public.seo_discovery_run_log.
 */
export async function processDiscoveryOutboxQueue(
  supabase: any,
  options: {
    batchSize?: number;
    lockSeconds?: number;
    keyOverride?: string | null;
    runSource?: 'scheduled_cron' | 'admin_manual' | 'cli_backfill';
    maxExecutionTimeMs?: number;
  } = {}
): Promise<QueueProcessingReport> {
  const startMs = Date.now();
  const startedAt = new Date().toISOString();
  const batchSize = Math.max(1, Math.min(options.batchSize ?? 200, 1000));
  const lockSeconds = options.lockSeconds ?? 300;
  const runSource = options.runSource ?? 'scheduled_cron';
  const maxExecutionTimeMs = options.maxExecutionTimeMs ?? 8000; // 8 second default budget

  let totalClaimed = 0;
  let totalSubmitted = 0;
  let totalFailed = 0;
  let lastHttpStatus: number | null = 200;
  let overallAccepted = true;
  let lastError: string | undefined = undefined;
  let batchesProcessed = 0;

  const maxBatches = 10;

  while (batchesProcessed < maxBatches) {
    // 1. Time-budget check: ensure we leave at least 2000ms headroom for network reporting & DB write
    if (Date.now() - startMs > maxExecutionTimeMs - 2000) {
      break;
    }

    let batchRows: Array<{
      id: string;
      canonical_url: string;
      entity_type?: string;
      entity_id?: string;
      event_type?: string;
      attempts: number;
    }> = [];

    // Atomic RPC claim with row-level locks & pre-submission eligibility rechecking
    try {
      const { data, error } = await supabase.rpc('claim_seo_discovery_queue', {
        p_batch_size: batchSize,
        p_lock_seconds: lockSeconds,
      });

      if (error) {
        lastError = `CLAIM_FAILED: ${error.message ?? 'Atomic claim RPC failed'}`;
        overallAccepted = false;
        break;
      }

      if (Array.isArray(data)) {
        batchRows = data.map((r: any) => ({
          id: String(r.id),
          canonical_url: String(r.canonical_url),
          entity_type: r.entity_type ? String(r.entity_type) : undefined,
          entity_id: r.entity_id ? String(r.entity_id) : undefined,
          event_type: r.event_type ? String(r.event_type) : undefined,
          attempts: Number(r.attempts ?? 0),
        }));
      }
    } catch (err: any) {
      lastError = `CLAIM_FAILED: ${err?.message ?? 'Atomic claim RPC execution error'}`;
      overallAccepted = false;
      break;
    }

    // If no records were claimed, the queue is drained: exit cleanly
    if (batchRows.length === 0) {
      break;
    }

    batchesProcessed++;
    totalClaimed += batchRows.length;

    const candidateUrls = batchRows.map((r) => r.canonical_url);
    const submitResult = await submitIndexNowBatch(candidateUrls, {
      enforceCooldown: false,
      keyOverride: options.keyOverride,
    });

    lastHttpStatus = submitResult.httpStatus;

    if (!submitResult.accepted) {
      overallAccepted = false;
      lastError = submitResult.error ?? `HTTP ${submitResult.httpStatus}`;
      totalFailed += batchRows.length;
    } else {
      totalSubmitted += submitResult.submittedCount;
    }

    // Report batch results back to database via atomic RPC (including Retry-After when throttled)
    const reportPayload = batchRows.map((row) => ({
      id: row.id,
      accepted: submitResult.accepted,
      http_status: submitResult.httpStatus,
      error: submitResult.error ?? null,
      retry_after_seconds: submitResult.retryAfterSeconds ?? null,
    }));

    try {
      const { error: rpcErr } = await supabase.rpc('report_seo_discovery_batch', {
        p_results: reportPayload,
      });
      if (rpcErr) {
        lastError = `REPORT_FAILED: ${rpcErr.message ?? 'Atomic report RPC failed'}`;
        overallAccepted = false;
        break;
      }
    } catch (err: any) {
      lastError = `REPORT_FAILED: ${err?.message ?? 'Atomic report RPC execution error'}`;
      overallAccepted = false;
      break;
    }

    // If IndexNow rejected this batch, don't continue hammering with subsequent batches
    if (!submitResult.accepted) {
      break;
    }

    // If the claimed rows were fewer than batchSize, queue is drained
    if (batchRows.length < batchSize) {
      break;
    }
  }

  const durationMs = Date.now() - startMs;

  // Asynchronously record execution audit log in public.seo_discovery_run_log
  try {
    let totalSkipped = 0;
    try {
      const { count } = await supabase
        .from('seo_discovery_outbox')
        .select('*', { count: 'exact', head: true })
        .eq('status', 'skipped')
        .gte('updated_at', startedAt);
      totalSkipped = count ?? 0;
    } catch {
      totalSkipped = 0;
    }

    await supabase.from('seo_discovery_run_log').insert({
      run_source: runSource,
      started_at: startedAt,
      completed_at: new Date().toISOString(),
      claimed_count: totalClaimed,
      submitted_count: totalSubmitted,
      skipped_count: totalSkipped,
      failed_count: totalFailed,
      http_status: lastHttpStatus,
      duration_ms: durationMs,
      error_message: lastError ?? null,
    });
  } catch {
    // Non-blocking: failure to write audit log must never fail worker execution
  }

  return {
    claimedCount: totalClaimed,
    submittedCount: totalSubmitted,
    accepted: overallAccepted,
    httpStatus: lastHttpStatus,
    error: lastError,
    durationMs,
    batchesProcessed,
  };
}
