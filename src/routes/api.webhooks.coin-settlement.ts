import { createFileRoute } from '@tanstack/react-router';

const json = (data: unknown, status = 200) =>
  new Response(JSON.stringify(data), {
    status,
    headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' },
  });

function constantTimeEqualHex(a: string, b: string): boolean {
  if (!a || !b || a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

async function computeHmacHex(algorithm: 'SHA-256' | 'SHA-512', secret: string, payload: string): Promise<string> {
  const enc = new TextEncoder();
  const key = await crypto.subtle.importKey(
    'raw',
    enc.encode(secret),
    { name: 'HMAC', hash: algorithm },
    false,
    ['sign'],
  );
  const sigBuf = await crypto.subtle.sign('HMAC', key, enc.encode(payload));
  return Array.from(new Uint8Array(sigBuf))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

async function handleCoinSettlementWebhook(request: Request): Promise<Response> {
  const webhookSecret = (process.env['COIN_SETTLEMENT_WEBHOOK_SECRET'] || '').trim();
  const paystackSecret = (process.env['PAYSTACK_SECRET_KEY'] || '').trim();

  if (!webhookSecret && !paystackSecret) {
    return json(
      {
        ok: false,
        error: 'Bank settlement webhook secret is not configured in runtime environment',
      },
      503,
    );
  }

  const rawBody = await request.text();
  if (!rawBody.trim()) {
    return json({ ok: false, error: 'Empty webhook body' }, 400);
  }

  let authorized = false;
  let inferredProvider = 'bank_webhook';

  const paystackSig = (request.headers.get('x-paystack-signature') || '').trim().toLowerCase();
  if (paystackSecret && paystackSig) {
    const expected = await computeHmacHex('SHA-512', paystackSecret, rawBody);
    if (constantTimeEqualHex(expected, paystackSig)) {
      authorized = true;
      inferredProvider = 'paystack';
    }
  }

  const genericSig = (request.headers.get('x-coin-settlement-signature') || '').trim().toLowerCase();
  if (!authorized && webhookSecret && genericSig) {
    const expected = await computeHmacHex('SHA-256', webhookSecret, rawBody);
    if (constantTimeEqualHex(expected, genericSig)) {
      authorized = true;
    }
  }

  const authHeader = (request.headers.get('authorization') || '').trim();
  if (!authorized && webhookSecret && authHeader === `Bearer ${webhookSecret}`) {
    authorized = true;
  }

  if (!authorized) {
    return json({ ok: false, error: 'Unauthorized webhook signature' }, 401);
  }

  let payload: any;
  try {
    payload = JSON.parse(rawBody);
  } catch {
    return json({ ok: false, error: 'Invalid JSON payload' }, 400);
  }

  const url = process.env['SUPABASE_URL'] || process.env['VITE_SUPABASE_URL'];
  const serviceKey = process.env['SUPABASE_SERVICE_ROLE_KEY'];
  if (!url || !serviceKey) {
    return json({ ok: false, error: 'Supabase service credentials are not configured' }, 503);
  }

  // Normalize either Paystack charge.success events or generic Zitro settlement webhook payloads
  const eventType = String(payload?.event || payload?.event_type || '').toLowerCase();
  const dataObj = payload?.data && typeof payload.data === 'object' ? payload.data : payload;

  if (payload?.event && eventType !== 'charge.success' && eventType !== 'transfer.success' && eventType !== 'settlement.verified') {
    return json({ ok: true, ignored: true, reason: `Unsupported event type: ${payload.event}` }, 200);
  }

  const provider = String(payload?.provider || inferredProvider || 'bank_webhook').trim();
  const eventKey = String(
    payload?.event_key ||
      payload?.id ||
      dataObj?.id ||
      dataObj?.reference ||
      dataObj?.bank_settlement_reference ||
      '',
  ).trim();
  const paymentReference = String(
    dataObj?.payment_reference ||
      dataObj?.metadata?.payment_reference ||
      dataObj?.reference ||
      payload?.payment_reference ||
      '',
  ).trim();
  const bankSettlementReference = String(
    dataObj?.bank_settlement_reference ||
      dataObj?.gateway_response ||
      dataObj?.reference ||
      payload?.bank_settlement_reference ||
      eventKey ||
      '',
  ).trim();

  // Paystack sends minor units (kobo) when event is charge.success without explicit major unit field
  const rawAmount =
    typeof dataObj?.verified_amount === 'number'
      ? dataObj.verified_amount
      : typeof dataObj?.amount === 'number' && payload?.event === 'charge.success'
        ? dataObj.amount / 100
        : Number(dataObj?.verified_amount ?? dataObj?.amount ?? 0);
  const currency = String(dataObj?.verified_currency || dataObj?.currency || payload?.currency || 'NGN')
    .trim()
    .toUpperCase();

  if (!eventKey || !paymentReference || !bankSettlementReference || !Number.isFinite(rawAmount) || rawAmount <= 0) {
    return json({ ok: false, error: 'Missing required settlement fields (event_key, payment_reference, bank_settlement_reference, verified_amount)' }, 400);
  }

  const { createClient } = await import('@supabase/supabase-js');
  const sb = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });

  const { data, error } = await sb.rpc('confirm_coin_settlement_webhook', {
    p_provider: provider,
    p_event_key: eventKey,
    p_payment_reference: paymentReference,
    p_bank_settlement_reference: bankSettlementReference,
    p_verified_amount: rawAmount,
    p_verified_currency: currency,
    p_raw_payload: payload,
  });

  if (error) {
    return json({ ok: false, error: error.message }, 422);
  }

  return json({ ok: true, result: data }, 200);
}

export const Route = createFileRoute('/api/webhooks/coin-settlement')({
  server: {
    handlers: {
      POST: async ({ request }) => handleCoinSettlementWebhook(request),
    },
  },
});
