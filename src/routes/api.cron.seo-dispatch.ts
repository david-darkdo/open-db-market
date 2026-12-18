import { createFileRoute } from '@tanstack/react-router';
import { publicDb } from '@/lib/public-db.server';
import { processDiscoveryOutboxQueue } from '@/lib/indexnow.server';

async function handleCron(request: Request): Promise<Response> {
  const cronSecret = (process.env['CRON_SECRET'] ?? '').trim();
  const isProduction = process.env.NODE_ENV === 'production';

  // 1. In production, strictly require CRON_SECRET to be configured
  if (isProduction && !cronSecret) {
    return new Response(
      JSON.stringify({
        error: 'CRON_DISABLED: CRON_SECRET is not configured in server environment variables.',
      }),
      {
        status: 503,
        headers: {
          'Content-Type': 'application/json; charset=utf-8',
          'Cache-Control': 'no-store',
        },
      }
    );
  }

  // 2. If CRON_SECRET is configured, strictly authenticate via header (Authorization: Bearer <secret> or x-cron-secret)
  // URL query parameter secrets are strictly rejected to prevent leakage in server, proxy, and browser logs.
  if (cronSecret) {
    const authHeader = request.headers.get('Authorization') ?? '';
    const xSecret = request.headers.get('x-cron-secret') ?? '';

    const isBearerValid = authHeader === `Bearer ${cronSecret}`;
    const isHeaderValid = xSecret === cronSecret;

    if (!isBearerValid && !isHeaderValid) {
      return new Response(
        JSON.stringify({
          error: 'UNAUTHORIZED: Valid CRON_SECRET header (Bearer or x-cron-secret) is required to trigger SEO dispatch worker.',
        }),
        {
          status: 401,
          headers: {
            'Content-Type': 'application/json; charset=utf-8',
            'Cache-Control': 'no-store',
          },
        }
      );
    }
  }

  // 3. Background worker requires service_role client in production to bypass RLS and execute claim/report RPCs
  const supabaseUrl = process.env['SUPABASE_URL'] || process.env['VITE_SUPABASE_URL'];
  const serviceRoleKey = process.env['SUPABASE_SERVICE_ROLE_KEY'];

  if (!serviceRoleKey && isProduction) {
    return new Response(
      JSON.stringify({
        error: 'SERVICE_UNAVAILABLE: SUPABASE_SERVICE_ROLE_KEY is required for SEO cron dispatch in production.',
      }),
      {
        status: 503,
        headers: {
          'Content-Type': 'application/json; charset=utf-8',
          'Cache-Control': 'no-store',
        },
      }
    );
  }

  try {
    let sb: any;
    if (supabaseUrl && serviceRoleKey) {
      const { createClient } = await import('@supabase/supabase-js');
      sb = createClient(supabaseUrl, serviceRoleKey, {
        auth: { persistSession: false, autoRefreshToken: false },
      });
    } else {
      sb = publicDb();
    }

    // Refresh pre-aggregated location SEO landing eligibility stats on scheduled cron runs
    let locationStatsRefresh: unknown = null;
    try {
      if (typeof sb?.rpc === 'function') {
        const refreshRes = await sb.rpc('refresh_geo_seo_landing_stats');
        if (!refreshRes?.error) {
          locationStatsRefresh = refreshRes?.data ?? null;
        }
      }
    } catch {
      // Never block existing outbox dispatch on optional location stats refresh
    }

    // Smaller batch size (50) prevents shared CF Worker egress bursts from triggering HTTP 429
    const report = await processDiscoveryOutboxQueue(sb, { batchSize: 50, runSource: 'scheduled_cron' });

    return new Response(
      JSON.stringify({
        success: report.accepted,
        claimed: report.claimedCount,
        submitted: report.submittedCount,
        accepted: report.accepted,
        httpStatus: report.httpStatus,
        durationMs: report.durationMs,
        ...(locationStatsRefresh ? { locationStatsRefresh } : {}),
        ...(report.error ? { error: report.error } : {}),
        timestamp: new Date().toISOString(),
      }),
      {
        status: report.accepted ? 200 : 502,
        headers: {
          'Content-Type': 'application/json; charset=utf-8',
          'Cache-Control': 'no-store',
        },
      }
    );
  } catch (err) {
    return new Response(
      JSON.stringify({
        success: false,
        error: err instanceof Error ? err.message : 'Unknown dispatch worker error',
        timestamp: new Date().toISOString(),
      }),
      {
        status: 500,
        headers: {
          'Content-Type': 'application/json; charset=utf-8',
          'Cache-Control': 'no-store',
        },
      }
    );
  }
}

export const Route = createFileRoute('/api/cron/seo-dispatch')({
  server: {
    handlers: {
      GET: async ({ request }) => handleCron(request),
      POST: async ({ request }) => handleCron(request),
    },
  },
});
