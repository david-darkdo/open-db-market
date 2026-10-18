import { describe, expect, it, vi } from 'vitest';
import { readFileSync, readdirSync, statSync, existsSync } from 'node:fs';
import { join } from 'node:path';
import { createHash } from 'node:crypto';
import { readCloudinaryConfig, requireCloudinaryConfig, CloudinarySetupRequired, signParams, createSignedUpload, verifyUploadSignature, signedDeliveryUrl, destroyAsset } from '@/lib/cloudinary.server';
import { validateUploadRequest, validateUploadResult, deliveryDecision, isCloudinaryPath, cloudinaryStoragePath, referenceAwareDeleteAllowed, transformation } from '@/lib/media-policy';

const cfg = { cloudName: 'demo', apiKey: '123', apiSecret: 'test-secret-xyz' };
const sha1hex = (s: string) => createHash('sha1').update(s).digest('hex');

describe('Cloudinary adapter', () => {
  it('fails closed when any credential is missing', () => {
    expect(readCloudinaryConfig({})).toBeNull();
    expect(readCloudinaryConfig({ CLOUDINARY_CLOUD_NAME: 'x', CLOUDINARY_API_KEY: 'y' })).toBeNull();
    expect(() => requireCloudinaryConfig({})).toThrow(CloudinarySetupRequired);
  });
  it('signs sorted parameters with the secret appended', async () => {
    expect(await signParams({ timestamp: 1, public_id: 'a' }, 's')).toBe(sha1hex('public_id=a&timestamp=1s'));
  });
  it('creates private authenticated uploads without returning the secret', async () => {
    const u = await createSignedUpload(cfg, { publicId: 'openmarkets/s/1', resourceType: 'image', now: 1_700_000_000_000 });
    expect(u.fields.type).toBe('authenticated');
    expect(u.uploadUrl).toBe('https://api.cloudinary.com/v1_1/demo/image/upload');
    expect(JSON.stringify(u)).not.toContain(cfg.apiSecret);
  });
  it('accepts only genuine upload response signatures', async () => {
    const good = sha1hex(`public_id=p&version=5${cfg.apiSecret}`);
    expect(await verifyUploadSignature(cfg, { public_id: 'p', version: 5, signature: good })).toBe(true);
    expect(await verifyUploadSignature(cfg, { public_id: 'other', version: 5, signature: good })).toBe(false);
  });
  it('builds signed responsive delivery URLs', async () => {
    const url = await signedDeliveryUrl(cfg, { publicId: 'openmarkets/s/1', resourceType: 'image', size: 'card' });
    expect(url).toMatch(/^https:\/\/res\.cloudinary\.com\/demo\/image\/authenticated\/s--[A-Za-z0-9_-]{8}--\/c_limit,w_640,f_auto,q_auto\/openmarkets\/s\/1$/);
    expect(url).not.toContain(cfg.apiSecret);
  });
  it('surfaces destroy failures using a test double', async () => {
    const f = vi.fn(async () => new Response('{}', { status: 500 }));
    await expect(destroyAsset(cfg, { publicId: 'p', resourceType: 'image' }, f as any)).rejects.toThrow('[500]');
    const ok = vi.fn(async () => new Response('{"result":"ok"}'));
    await expect(destroyAsset(cfg, { publicId: 'p', resourceType: 'image' }, ok as any)).resolves.toBeUndefined();
  });
});

describe('media policy', () => {
  it('validates MIME and size per target', () => {
    expect(validateUploadRequest('listing', { type: 'video/mp4', size: 10 })).toBe('Use a JPG, PNG or WebP photo.');
    expect(validateUploadRequest('service', { type: 'video/mp4', size: 10 })).toBeNull();
    expect(validateUploadRequest('listing', { type: 'image/png', size: 10 * 1024 * 1024 + 1 })).toBe('Photo must be 10 MB or smaller.');
  });
  it('validates stored dimensions and duration', () => {
    expect(validateUploadResult('image', { resource_type: 'image', bytes: 100, width: 100, height: 900 })).toMatch(/dimensions/);
    expect(validateUploadResult('image', { resource_type: 'image', bytes: 100, width: 800, height: 900 })).toBeNull();
    expect(validateUploadResult('video', { resource_type: 'video', bytes: 100, duration: 121 })).toMatch(/120 seconds/);
    expect(validateUploadResult('image', { resource_type: 'video', bytes: 100 })).toMatch(/type/);
  });
  it('keeps drafts and evidence private', () => {
    expect(deliveryDecision({ isPublished: false, isOwner: false, isAdmin: false })).toBe('deny');
    expect(deliveryDecision({ isPublished: false, isOwner: true, isAdmin: false })).toBe('owner');
    expect(deliveryDecision({ isPublished: true, isOwner: false, isAdmin: false })).toBe('public');
    expect(deliveryDecision({ isPublished: true, isOwner: false, isAdmin: false, isEvidence: true })).toBe('deny');
  });
  it('keeps legacy storage paths on the legacy delivery path', () => {
    const sid = '11111111-1111-1111-1111-111111111111';
    expect(isCloudinaryPath(`${sid}/abc`)).toBe(false);
    expect(isCloudinaryPath(cloudinaryStoragePath(sid, 'openmarkets/x/1'))).toBe(true);
  });
  it('refuses cleanup while referenced', () => {
    expect(referenceAwareDeleteAllowed(1)).toBe(false);
    expect(referenceAwareDeleteAllowed(0)).toBe(true);
  });
  it('uses automatic format and quality', () => { expect(transformation('image', 'thumb')).toBe('c_limit,w_320,f_auto,q_auto'); });
});

describe('secret isolation', () => {
  it('never references the API secret from client-reachable modules', () => {
    const files: string[] = [];
    const walk = (d: string) => readdirSync(d).forEach(n => { const p = join(d, n); statSync(p).isDirectory() ? walk(p) : files.push(p); });
    walk('src');
    const offenders = files.filter(f => /\.(ts|tsx)$/.test(f) && !f.replace(/\\/g, '/').includes('/test/') && !f.endsWith('.server.ts') && readFileSync(f, 'utf8').includes('CLOUDINARY_API_SECRET'));
    expect(offenders).toEqual([]);
  });
  it('has no secret name in built client assets', () => {
    const dir = 'dist/client';
    if (!existsSync(dir)) return;
    const files: string[] = [];
    const walk = (d: string) => readdirSync(d).forEach(n => { const p = join(d, n); statSync(p).isDirectory() ? walk(p) : files.push(p); });
    walk(dir);
    expect(files.filter(f => f.endsWith('.js') && readFileSync(f, 'utf8').includes('CLOUDINARY_API_SECRET'))).toEqual([]);
  });
});
