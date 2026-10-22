import { describe, expect, it, vi } from 'vitest';
import { readFileSync, readdirSync, statSync, existsSync } from 'node:fs';
import { join } from 'node:path';
import { createHash } from 'node:crypto';
import { readCloudinaryConfig, requireCloudinaryConfig, CloudinarySetupRequired, signParams, createSignedUpload, verifyUploadSignature, signedDeliveryUrl, destroyAsset } from '@/lib/cloudinary.server';
import {
  validateUploadRequest,
  validateUploadResult,
  deliveryDecision,
  isCloudinaryPath,
  cloudinaryStoragePath,
  referenceAwareDeleteAllowed,
  transformation,
  resourceTypeForMime,
  resolveMediaMime,
  validateImageMagicBytes,
  validateVideoMagicBytes,
  PHOTO_FORMATS_ERROR,
  SERVICE_MEDIA_ERROR,
} from '@/lib/media-policy';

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
  it('validates MIME and size per target with friendly format message', () => {
    expect(validateUploadRequest('listing', { type: 'video/mp4', size: 10 })).toBe(PHOTO_FORMATS_ERROR);
    expect(validateUploadRequest('service', { type: 'video/mp4', size: 10 })).toBeNull();
    expect(validateUploadRequest('listing', { type: 'image/png', size: 10 * 1024 * 1024 + 1 })).toBe('Photo must be 10 MB or smaller.');
    expect(validateUploadRequest('service', { type: 'video/mp4', size: 100 * 1024 * 1024 + 1 })).toBe('Video must be 100 MB or smaller.');
    expect(validateUploadRequest('listing', { type: 'image/jpeg', size: 0 })).toBe('The file is empty.');
  });

  it('accepts all required image formats across listings and services', () => {
    const formats = [
      'image/jpeg',
      'image/pjpeg',
      'image/jfif',
      'image/png',
      'image/webp',
      'image/gif',
      'image/bmp',
      'image/x-ms-bmp',
      'image/tiff',
      'image/x-tiff',
      'image/avif',
      'image/heic',
      'image/heif',
      'image/heic-sequence',
      'image/heif-sequence',
    ];
    for (const f of formats) {
      expect(resourceTypeForMime(f)).toBe('image');
      expect(validateUploadRequest('listing', { type: f, size: 1024 })).toBeNull();
      expect(validateUploadRequest('showroom', { type: f, size: 1024 })).toBeNull();
      expect(validateUploadRequest('receipt', { type: f, size: 1024 })).toBeNull();
    }
  });

  it('resolves canonical MIME types from case-insensitive file extensions', () => {
    expect(resolveMediaMime({ name: 'PHOTO.JPG' })).toBe('image/jpeg');
    expect(resolveMediaMime({ name: 'PHOTO.JPEG' })).toBe('image/jpeg');
    expect(resolveMediaMime({ name: 'photo.jfif' })).toBe('image/jpeg');
    expect(resolveMediaMime({ name: 'sample.jfi' })).toBe('image/jpeg');
    expect(resolveMediaMime({ name: 'graphic.png' })).toBe('image/png');
    expect(resolveMediaMime({ name: 'IMAGE.WEBP' })).toBe('image/webp');
    expect(resolveMediaMime({ name: 'anim.gif' })).toBe('image/gif');
    expect(resolveMediaMime({ name: 'bitmap.bmp' })).toBe('image/bmp');
    expect(resolveMediaMime({ name: 'scan.tiff' })).toBe('image/tiff');
    expect(resolveMediaMime({ name: 'scan.tif' })).toBe('image/tiff');
    expect(resolveMediaMime({ name: 'modern.avif' })).toBe('image/avif');
    expect(resolveMediaMime({ name: 'camera.heic' })).toBe('image/heic');
    expect(resolveMediaMime({ name: 'camera.heif' })).toBe('image/heif');
  });

  it('validates binary magic bytes for all supported image formats', () => {
    // 1. JPEG
    expect(validateImageMagicBytes(new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10]))).toBe(true);
    // 2. PNG
    expect(validateImageMagicBytes(new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]))).toBe(true);
    // 3. GIF
    expect(validateImageMagicBytes(new Uint8Array([0x47, 0x49, 0x46, 0x38, 0x39, 0x61]))).toBe(true);
    // 4. BMP
    expect(validateImageMagicBytes(new Uint8Array([0x42, 0x4d, 0x00, 0x00]))).toBe(true);
    // 5. TIFF Little-Endian & Big-Endian
    expect(validateImageMagicBytes(new Uint8Array([0x49, 0x49, 0x2a, 0x00]))).toBe(true);
    expect(validateImageMagicBytes(new Uint8Array([0x4d, 0x4d, 0x00, 0x2a]))).toBe(true);
    // 6. WebP
    const webp = new Uint8Array(12);
    webp.set([0x52, 0x49, 0x46, 0x46], 0);
    webp.set([0x57, 0x42, 0x45, 0x50], 8);
    expect(validateImageMagicBytes(webp)).toBe(true);
    // 7. AVIF
    const avif = new Uint8Array(16);
    avif.set([0x00, 0x00, 0x00, 0x1c], 0);
    avif.set([0x66, 0x74, 0x79, 0x70], 4);
    avif.set([0x61, 0x76, 0x69, 0x66], 8);
    expect(validateImageMagicBytes(avif)).toBe(true);
    // 8. HEIC
    const heic = new Uint8Array(16);
    heic.set([0x00, 0x00, 0x00, 0x18], 0);
    heic.set([0x66, 0x74, 0x79, 0x70], 4);
    heic.set([0x68, 0x65, 0x69, 0x63], 8);
    expect(validateImageMagicBytes(heic)).toBe(true);
    // 9. Disguised Windows Executable (MZ header)
    expect(validateImageMagicBytes(new Uint8Array([0x4d, 0x5a, 0x90, 0x00]))).toBe(false);
  });

  it('validates stored dimensions and duration', () => {
    expect(validateUploadResult('image', { resource_type: 'image', bytes: 100, width: 100, height: 900 })).toMatch(/dimensions/);
    expect(validateUploadResult('image', { resource_type: 'image', bytes: 100, width: 800, height: 900 })).toBeNull();
    expect(validateUploadResult('image', { resource_type: 'image', bytes: 100, width: 200, height: 200 })).toBeNull();
    expect(validateUploadResult('image', { resource_type: 'image', bytes: 100, width: 8000, height: 8000 })).toBeNull();
    expect(validateUploadResult('image', { resource_type: 'image', bytes: 100, width: 8001, height: 1000 })).toMatch(/dimensions/);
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

  it('uses automatic format and quality', () => {
    expect(transformation('image', 'thumb')).toBe('c_limit,w_320,f_auto,q_auto');
  });
});

describe('secret isolation', () => {
  it('never references the API secret from client-reachable modules', () => {
    const files: string[] = [];
    const walk = (d: string) => readdirSync(d).forEach(n => { const p = join(d, n); statSync(p).isDirectory() ? walk(p) : files.push(p); });
    walk('src');
    const offenders = files.filter(f => /\.(ts|tsx)$/.test(f) && !f.replace(/\\/g, '/').includes('/test/') && !f.endsWith('.server.ts') && readFileSync(f, 'utf8').includes('CLOUDINARY_API_SECRET'));
    expect(offenders).toEqual([]);
  }, 15000);
  it('has no secret name in built client assets', () => {
    const dir = 'dist/client';
    if (!existsSync(dir)) return;
    const files: string[] = [];
    const walk = (d: string) => readdirSync(d).forEach(n => { const p = join(d, n); statSync(p).isDirectory() ? walk(p) : files.push(p); });
    walk(dir);
    expect(files.filter(f => f.endsWith('.js') && readFileSync(f, 'utf8').includes('CLOUDINARY_API_SECRET'))).toEqual([]);
  });
});
