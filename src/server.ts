import "./lib/error-capture";

import { consumeLastCapturedError } from "./lib/error-capture";
import { renderErrorPage } from "./lib/error-page";
import { SITE_ORIGIN } from "./lib/seo";

type ServerEntry = {
  fetch: (request: Request, env: unknown, ctx: unknown) => Promise<Response> | Response;
};

let serverEntryPromise: Promise<ServerEntry> | undefined;

async function getServerEntry(): Promise<ServerEntry> {
  if (!serverEntryPromise) {
    serverEntryPromise = import("@tanstack/react-start/server-entry").then(
      (m) => (m.default ?? m) as ServerEntry,
    );
  }
  return serverEntryPromise;
}

// h3 swallows in-handler throws into a normal 500 Response with body
// {"unhandled":true,"message":"HTTPError"} — try/catch alone never fires for those.
async function normalizeCatastrophicSsrResponse(response: Response): Promise<Response> {
  if (response.status < 500) return response;
  const contentType = response.headers.get("content-type") ?? "";
  if (!contentType.includes("application/json")) return response;

  const body = await response.clone().text();
  if (!isH3SwallowedErrorBody(body)) return response;

  console.error(consumeLastCapturedError() ?? new Error(`h3 swallowed SSR error: ${body}`));
  return new Response(renderErrorPage(), {
    status: 500,
    headers: { "content-type": "text/html; charset=utf-8" },
  });
}

function isH3SwallowedErrorBody(body: string): boolean {
  try {
    const payload = JSON.parse(body) as { unhandled?: unknown; message?: unknown };
    return payload.unhandled === true && payload.message === "HTTPError";
  } catch {
    return false;
  }
}

async function fetchHandler(request: Request, env: unknown, ctx: unknown) {
    try {
      const handler = await getServerEntry();
      const response = await handler.fetch(request, env, ctx);
      return await normalizeCatastrophicSsrResponse(response);
    } catch (error) {
      console.error(error);
      return new Response(renderErrorPage(), {
        status: 500,
        headers: { "content-type": "text/html; charset=utf-8" },
      });
    }
}

export function shouldRunSeoDispatch(scheduledTime: number, cron?: string): boolean {
  if (cron && cron.includes('10')) return true;
  const minuteEpoch = Math.floor((scheduledTime || Date.now()) / 60_000);
  return minuteEpoch % 10 === 0;
}

function resolveIndexNowKeyFromRuntime(env: unknown): string {
  const fromEnv =
    env && typeof env === 'object' && typeof (env as Record<string, unknown>)['INDEXNOW_KEY'] === 'string'
      ? String((env as Record<string, unknown>)['INDEXNOW_KEY'])
      : '';
  return (fromEnv || process.env['INDEXNOW_KEY'] || '').trim();
}

/**
 * Redirects alternate hosts (www.zitromarket.com), HTTP plain-text requests on the
 * production domain, and non-API trailing slashes to the single canonical HTTPS URL
 * in one permanent 301 hop. Leaves localhost and workers.dev origins untouched.
 */
export function canonicalizeRequestRedirect(requestUrl: URL, canonicalOrigin = SITE_ORIGIN): string | null {
  const canonical = new URL(canonicalOrigin);
  const hostname = requestUrl.hostname.toLowerCase();
  const canonicalHost = canonical.hostname.toLowerCase();

  const needsHostOrProtoRedirect =
    hostname === `www.${canonicalHost}` ||
    (hostname === canonicalHost && requestUrl.protocol !== canonical.protocol);
  const needsTrailingSlashRedirect =
    requestUrl.pathname.length > 1 &&
    requestUrl.pathname.endsWith('/') &&
    !requestUrl.pathname.startsWith('/api/');

  if (!needsHostOrProtoRedirect && !needsTrailingSlashRedirect) {
    return null;
  }

  const targetOrigin = needsHostOrProtoRedirect ? canonical.origin : requestUrl.origin;
  const cleanPath = needsTrailingSlashRedirect
    ? requestUrl.pathname.replace(/\/+$/, '') || '/'
    : requestUrl.pathname;

  return `${targetOrigin}${cleanPath}${requestUrl.search}`;
}

export default {
  async fetch(request: Request, env: unknown, ctx: unknown) {
    if (request.method === 'GET' || request.method === 'HEAD') {
      const url = new URL(request.url);

      // Single-hop permanent 301 canonical host/protocol + trailing-slash redirect
      const canonicalRedirectUrl = canonicalizeRequestRedirect(url);
      if (canonicalRedirectUrl) {
        return Response.redirect(canonicalRedirectUrl, 301);
      }

      // Authoritative IndexNow key verification endpoint at /{INDEXNOW_KEY}.txt
      const key = resolveIndexNowKeyFromRuntime(env);
      if (key && /^[A-Za-z0-9-]{8,128}$/.test(key) && url.pathname === `/${key}.txt`) {
        return new Response(request.method === 'HEAD' ? null : key, {
          status: 200,
          headers: {
            'Content-Type': 'text/plain; charset=utf-8',
            'Cache-Control': 'public, max-age=300',
          },
        });
      }
    }

    const response = await fetchHandler(request, env, ctx);
    const lifecycleStatus = response.headers.get('X-Zitro-Http-Status');
    if (lifecycleStatus && (request.method === 'GET' || request.method === 'HEAD')) {
      const url = new URL(request.url);
      if (!url.pathname.startsWith('/_server')) {
        const statusCode = Number(lifecycleStatus);
        if (statusCode === 410 || statusCode === 404) {
          const headers = new Headers(response.headers);
          headers.delete('X-Zitro-Http-Status');
          return new Response(request.method === 'HEAD' ? null : response.body, {
            status: statusCode,
            headers,
          });
        }
      }
    }
    return response;
  },
  scheduled(_controller: { cron: string; scheduledTime: number }, env: unknown, ctx: { waitUntil(promise: Promise<unknown>): void }) {
    const secret = process.env['CRON_SECRET'] || '';
    if (!secret) {
      console.error('[scheduled] CRON_SECRET is not configured');
      return;
    }

    const tasks: Promise<unknown>[] = [];

    const pushRequest = new Request('https://zitromarket.com/api/cron/push-dispatch', {
      method: 'POST',
      headers: { Authorization: 'Bearer ' + secret, 'Content-Type': 'application/json' },
    });
    tasks.push(
      fetchHandler(pushRequest, env, ctx)
        .then(async (response) => {
          const body = await response.clone().text().catch(() => '');
          console.log('[push-dispatch] scheduled dispatcher completed', {
            cron: _controller.cron,
            status: response.status,
            response: body.slice(0, 1200),
          });
          if (!response.ok) {
            console.error('[push-dispatch] scheduled dispatcher returned a non-success status', response.status);
          }
        })
        .catch((error) => {
          console.error('[push-dispatch] scheduled dispatcher invocation failed', error);
        })
    );

    if (shouldRunSeoDispatch(_controller.scheduledTime, _controller.cron)) {
      const seoRequest = new Request('https://zitromarket.com/api/cron/seo-dispatch', {
        method: 'POST',
        headers: { Authorization: 'Bearer ' + secret, 'Content-Type': 'application/json' },
      });
      tasks.push(
        fetchHandler(seoRequest, env, ctx)
          .then(async (response) => {
            const body = await response.clone().text().catch(() => '');
            console.log('[seo-dispatch] scheduled dispatcher completed', {
              cron: _controller.cron,
              status: response.status,
              response: body.slice(0, 1200),
            });
            if (!response.ok) {
              console.error('[seo-dispatch] scheduled dispatcher returned a non-success status', response.status);
            }
          })
          .catch((error) => {
            console.error('[seo-dispatch] scheduled dispatcher invocation failed', error);
          })
      );
    }

    ctx.waitUntil(Promise.allSettled(tasks));
  },
};
