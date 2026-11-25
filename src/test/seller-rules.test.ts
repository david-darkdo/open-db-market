import { describe, expect, it } from 'vitest';
import { validateImage, MAX_IMAGE_BYTES, ROLE_LIMITS, IMAGE_ACCEPT, SERVICE_MEDIA_ACCEPT } from '@/lib/seller';
import { normalizeNgPhone, whatsappLink } from '@/lib/format';
import { PRODUCT_CREATION_STEPS, SINGLE_PRODUCT_MEDIA_INSTRUCTION } from '@/components/ListingWizard';
import { consumePendingProductMediaFiles, peekPendingProductMediaFiles, setPendingProductMediaFiles } from '@/lib/pending-product-media';

describe('product seller rules', () => {
  it('rejects video product uploads with friendly format error', () => {
    expect(validateImage({ type: 'video/mp4', size: 100 })).toBe(
      'Use a JPG, PNG, WebP, GIF, BMP, TIFF, AVIF, or HEIC photo.'
    );
  });

  it('accepts 10 MB images and rejects larger images', () => {
    expect(MAX_IMAGE_BYTES).toBe(10485760);
    expect(validateImage({ type: 'image/jpeg', size: 10485760 })).toBeNull();
    expect(validateImage({ type: 'image/jpeg', size: 10485761 })).toBe('Photo must be 10 MB or smaller.');
  });

  it('rejects empty or zero-byte files', () => {
    expect(validateImage({ type: 'image/jpeg', size: 0 })).toBe('The file is empty.');
    expect(validateImage({ type: 'image/png', size: -5 })).toBe('The file is empty.');
  });

  it('accepts all required image formats by MIME type', () => {
    const supportedMimes = [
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
    for (const mime of supportedMimes) {
      expect(validateImage({ type: mime, size: 500000 })).toBeNull();
    }
  });

  it('accepts all required formats by extension even if type is empty or generic', () => {
    const supportedFiles = [
      'product.jpg',
      'product.jpeg',
      'product.jfif',
      'product.jfi',
      'product.png',
      'product.webp',
      'product.gif',
      'product.bmp',
      'product.tiff',
      'product.tif',
      'product.avif',
      'product.heic',
      'product.heif',
      // Uppercase and mixed case extensions
      'PHOTO.JPG',
      'IMAGE.JPEG',
      'TILE.JFIF',
      'DOOR.PNG',
      'BATH.WEBP',
      'BANNER.GIF',
      'SPEC.BMP',
      'FLOOR.TIFF',
      'PLAN.TIF',
      'HERO.AVIF',
      'ROOM.HEIC',
      'SHOT.HEIF',
    ];
    for (const name of supportedFiles) {
      expect(validateImage({ type: '', name, size: 100000 })).toBeNull();
      expect(validateImage({ type: 'application/octet-stream', name, size: 100000 })).toBeNull();
    }
  });

  it('rejects unsupported extensions and non-image files', () => {
    expect(validateImage({ type: '', name: 'document.pdf', size: 1000 })).toBe(
      'Use a JPG, PNG, WebP, GIF, BMP, TIFF, AVIF, or HEIC photo.'
    );
    expect(validateImage({ type: '', name: 'program.exe', size: 1000 })).toBe(
      'Use a JPG, PNG, WebP, GIF, BMP, TIFF, AVIF, or HEIC photo.'
    );
    expect(validateImage({ type: '', name: 'notes.txt', size: 1000 })).toBe(
      'Use a JPG, PNG, WebP, GIF, BMP, TIFF, AVIF, or HEIC photo.'
    );
  });

  it('exports comprehensive HTML file picker accept strings for drag & drop and browse', () => {
    expect(IMAGE_ACCEPT).toContain('image/jpeg');
    expect(IMAGE_ACCEPT).toContain('image/png');
    expect(IMAGE_ACCEPT).toContain('image/webp');
    expect(IMAGE_ACCEPT).toContain('image/gif');
    expect(IMAGE_ACCEPT).toContain('image/bmp');
    expect(IMAGE_ACCEPT).toContain('image/tiff');
    expect(IMAGE_ACCEPT).toContain('image/avif');
    expect(IMAGE_ACCEPT).toContain('image/heic');
    expect(IMAGE_ACCEPT).toContain('.jfif');
    expect(IMAGE_ACCEPT).toContain('.heic');

    expect(SERVICE_MEDIA_ACCEPT).toContain(IMAGE_ACCEPT);
    expect(SERVICE_MEDIA_ACCEPT).toContain('video/mp4');
    expect(SERVICE_MEDIA_ACCEPT).toContain('video/webm');
    expect(SERVICE_MEDIA_ACCEPT).toContain('.mov');
  });

  it('uses one primary and eight photos per supplementary role', () => {
    expect(ROLE_LIMITS).toEqual({ primary: 1, gallery: 8, installation: 8 });
  });

  it('normalizes local seller phone numbers', () => {
    expect(normalizeNgPhone('08012345678')).toBe('+2348012345678');
  });

  it('contacts the supplied seller rather than a central number', () => {
    expect(whatsappLink('+2348012345678', 'Seller', [])).toMatch(/^https:\/\/wa.me\/2348012345678\?/);
  });

  it('enforces the 9-step media-first product creation sequence and single-product media instruction', () => {
    expect(PRODUCT_CREATION_STEPS).toEqual([
      'Select Media',
      'Select Category',
      'Select Subcategory',
      'Select Product Family',
      'Enter Product Specifications',
      'Enter Product Details and Description',
      'Enter Location and Other Required Information',
      'Review Product',
      'Publish',
    ]);
    expect(SINGLE_PRODUCT_MEDIA_INSTRUCTION).toBe(
      'Upload one product type at a time. You can add multiple photos and videos of that same product.'
    );
  });

  it('stages and consumes pending product media files selected from the Create (+) native picker', () => {
    const f1 = new File(['a'], 'p1.jpg', { type: 'image/jpeg' });
    const f2 = new File(['b'], 'p2.jpg', { type: 'image/jpeg' });
    setPendingProductMediaFiles([f1, f2]);
    expect(peekPendingProductMediaFiles()).toHaveLength(2);
    const consumed = consumePendingProductMediaFiles();
    expect(consumed).toEqual([f1, f2]);
    expect(peekPendingProductMediaFiles()).toHaveLength(0);
  });
});
