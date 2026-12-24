// Single server-only Cloudinary adapter. Credentials are read per call from the
// server environment and never returned, logged, or bundled for the browser.
import { transformation, type DeliverySize, type ResourceType } from '@/lib/media-policy';

export type CloudinaryConfig = { cloudName: string; apiKey: string; apiSecret: string };
export class CloudinarySetupRequired extends Error {
  constructor() { super('Cloudinary is not configured yet. Media uploads to Cloudinary are disabled until setup is complete.'); this.name = 'CloudinarySetupRequired'; }
}

export function readCloudinaryConfig(env: Record<string, string | undefined> = process.env): CloudinaryConfig | null {
  const cloudName = env['CLOUDINARY_CLOUD_NAME']; const apiKey = env['CLOUDINARY_API_KEY']; const apiSecret = env['CLOUDINARY_API_SECRET'];
  if (!cloudName || !apiKey || !apiSecret) return null;
  return { cloudName, apiKey, apiSecret };
}
export function requireCloudinaryConfig(env?: Record<string, string | undefined>): CloudinaryConfig {
  const c = readCloudinaryConfig(env); if (!c) throw new CloudinarySetupRequired(); return c;
}

async function sha1(input: string, enc: 'hex' | 'b64url'): Promise<string> {
  const buf = new Uint8Array(await crypto.subtle.digest('SHA-1', new TextEncoder().encode(input)));
  if (enc === 'hex') return [...buf].map(b => b.toString(16).padStart(2, '0')).join('');
  let s = ''; buf.forEach(b => { s += String.fromCharCode(b); });
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

/** Cloudinary API signature: sorted key=value pairs joined by & with the secret appended. */
export async function signParams(params: Record<string, string | number>, apiSecret: string): Promise<string> {
  const str = Object.keys(params).filter(k => params[k] !== '' && params[k] !== undefined).sort().map(k => `${k}=${params[k]}`).join('&');
  return sha1(str + apiSecret, 'hex');
}

export async function createSignedUpload(cfg: CloudinaryConfig, opts: { publicId: string; resourceType: ResourceType; now?: number }) {
  const timestamp = Math.floor((opts.now ?? Date.now()) / 1000);
  // authenticated type keeps every new asset private; delivery is signed per request.
  const params = { public_id: opts.publicId, timestamp, type: 'authenticated', overwrite: 'false' };
  const signature = await signParams(params, cfg.apiSecret);
  return {
    uploadUrl: `https://api.cloudinary.com/v1_1/${cfg.cloudName}/${opts.resourceType}/upload`,
    fields: { ...params, timestamp: String(timestamp), api_key: cfg.apiKey, signature },
  };
}

/** Verifies the response signature Cloudinary attaches to genuine upload results. */
export async function verifyUploadSignature(cfg: CloudinaryConfig, r: { public_id: string; version: number | string; signature: string }) {
  const expected = await sha1(`public_id=${r.public_id}&version=${r.version}${cfg.apiSecret}`, 'hex');
  return expected === r.signature;
}

/** Signed delivery URL for authenticated assets with responsive automatic format/quality. */
export async function signedDeliveryUrl(cfg: CloudinaryConfig, a: { publicId: string; resourceType: ResourceType; size: DeliverySize; deliveryType?: string }) {
  const t = transformation(a.resourceType, a.size);
  const toSign = `${t}/${a.publicId}`;
  const sig = (await sha1(toSign + cfg.apiSecret, 'b64url')).slice(0, 8);
  return `https://res.cloudinary.com/${cfg.cloudName}/${a.resourceType}/${a.deliveryType ?? 'authenticated'}/s--${sig}--/${toSign}`;
}

export async function destroyAsset(cfg: CloudinaryConfig, a: { publicId: string; resourceType: ResourceType; deliveryType?: string }, fetcher: typeof fetch = fetch) {
  const timestamp = Math.floor(Date.now() / 1000);
  const params = { public_id: a.publicId, timestamp, type: a.deliveryType ?? 'authenticated', invalidate: 'true' };
  const signature = await signParams(params, cfg.apiSecret);
  const body = new URLSearchParams({ ...Object.fromEntries(Object.entries(params).map(([k, v]) => [k, String(v)])), api_key: cfg.apiKey, signature });
  const res = await fetcher(`https://api.cloudinary.com/v1_1/${cfg.cloudName}/${a.resourceType}/destroy`, {
    method: 'POST',
    body,
    signal: AbortSignal.timeout(10000),
  });
  if (!res.ok) throw new Error(`Cloudinary destroy failed [${res.status}]`);
  const json = (await res.json()) as { result?: string };
  if (json.result !== 'ok' && json.result !== 'not found') throw new Error(`Cloudinary destroy failed: ${json.result}`);
}
