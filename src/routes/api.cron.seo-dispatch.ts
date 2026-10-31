import { createFileRoute } from '@tanstack/react-router';
import { publicDb } from '@/lib/public-db.server';
import { processDiscoveryOutboxQueue } from '@/lib/indexnow.server';

async function handleCron(request: Request): Promise<Response> {
  const cronSecret = (process.env['CRON_SECRET'] ?? '').trim();

  // If CRON_SECRET is configured, strictly enforce authentication
  if (cronSecret) {
    const authHeader = request.headers.get('Authorization') ?? '';
    const xSecret = request.headers.get('x-cron-secret') ?? '';
    const url = new URL(request.url);
    const querySecret = url.searchParams.get('secret') ?? '';

    const isBearerValid = authHeader === `Bearer ${cronSecret}`;
    const isHeaderValid = xSecret === cronSecret;
    const isQueryValid = querySecret === cronSecret;

    if (!isBearerValid && !isHeaderValid && !isQueryValid) {
      return new Response(
        JSON.stringify({
          error: 'UNAUTHORIZED: Valid CRON_SECRET is required to trigger SEO dispatch worker.',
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
  } else if (process.env.NODE_ENV === 'production') {
    // In production, reject cron execution if secret is not set to prevent unauthenticated resource exhaustion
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

  try {
    const supabaseUrl = process.env['SUPABASE_URL'] || process.env['VITE_SUPABASE_URL'];
    const serviceRoleKey = process.env['SUPABASE_SERVICE_ROLE_KEY'];
    let sb: any;

    if (supabaseUrl && serviceRoleKey) {
      const { createClient } = await import('@supabase/supabase-js');
      sb = createClient(supabaseUrl, serviceRoleKey, {
        auth: { persistSession: false, autoRefreshToken: false },
      });
    } else {
      sb = publicDb();
    }

    const report = await processDiscoveryOutboxQueue(sb, { batchSize: 200 });

    return new Response(
      JSON.stringify({
        success: report.accepted,
        claimed: report.claimedCount,
        submitted: report.submittedCount,
        accepted: report.accepted,
        httpStatus: report.httpStatus,
        durationMs: report.durationMs,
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
    console.error('Error during scheduled SEO dispatch:', err);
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
