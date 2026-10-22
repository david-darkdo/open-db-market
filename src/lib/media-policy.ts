// Client-safe media rules shared by the browser and the server-only Cloudinary adapter.
// Contains no credentials; the server re-applies every check before associating media.

export type MediaTarget = 'listing' | 'service' | 'showroom' | 'category' | 'attribute' | 'receipt';
export type ResourceType = 'image' | 'video';

export const SUPPORTED_IMAGE_MIMES = [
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
] as const;

export const SUPPORTED_IMAGE_EXTENSIONS = [
  'jpg',
  'jpeg',
  'jfif',
  'jfi',
  'png',
  'webp',
  'gif',
  'bmp',
  'tiff',
  'tif',
  'avif',
  'heic',
  'heif',
] as const;

export const SUPPORTED_VIDEO_MIMES = [
  'video/mp4',
  'video/webm',
  'video/quicktime',
] as const;

export const SUPPORTED_VIDEO_EXTENSIONS = [
  'mp4',
  'webm',
  'mov',
] as const;

export const EXTENSION_TO_IMAGE_MIME: Record<string, string> = {
  jpg: 'image/jpeg',
  jpeg: 'image/jpeg',
  jfif: 'image/jpeg',
  jfi: 'image/jpeg',
  png: 'image/png',
  webp: 'image/webp',
  gif: 'image/gif',
  bmp: 'image/bmp',
  tiff: 'image/tiff',
  tif: 'image/tiff',
  avif: 'image/avif',
  heic: 'image/heic',
  heif: 'image/heif',
};

/** HTML accept string matching both MIME types and extensions for cross-browser & OS file pickers */
export const IMAGE_ACCEPT = 'image/jpeg,image/png,image/webp,image/gif,image/bmp,image/tiff,image/avif,image/heic,image/heif,.jpg,.jpeg,.jfif,.jfi,.png,.webp,.gif,.bmp,.tiff,.tif,.avif,.heic,.heif';
export const SERVICE_MEDIA_ACCEPT = `${IMAGE_ACCEPT},video/mp4,video/webm,video/quicktime,.mp4,.webm,.mov`;

export const PHOTO_FORMATS_ERROR = 'Use a JPG, PNG, WebP, GIF, BMP, TIFF, AVIF, or HEIC photo.';
export const SERVICE_MEDIA_ERROR = 'Use a JPG, PNG, WebP, GIF, BMP, TIFF, AVIF, or HEIC photo or MP4/WebM/MOV video.';

export const MEDIA_LIMITS = {
  image: {
    mimes: SUPPORTED_IMAGE_MIMES,
    maxBytes: 10 * 1024 * 1024,
    maxPixels: 8000,
    minPixels: 200,
  },
  video: {
    mimes: SUPPORTED_VIDEO_MIMES,
    maxBytes: 100 * 1024 * 1024,
    maxSeconds: 120,
  },
} as const;

/** Resolves canonical MIME type from explicit type or file extension (case-insensitive) */
export function resolveMediaMime(file: { type?: string; name?: string }): string | null {
  const rawType = (file.type || '').trim().toLowerCase();
  const name = file.name || '';
  const ext = name.includes('.') ? name.split('.').pop()!.trim().toLowerCase() : '';

  if (rawType && (SUPPORTED_IMAGE_MIMES as readonly string[]).includes(rawType as any)) {
    if (rawType === 'image/pjpeg' || rawType === 'image/jfif') return 'image/jpeg';
    if (rawType === 'image/x-ms-bmp') return 'image/bmp';
    if (rawType === 'image/x-tiff') return 'image/tiff';
    return rawType;
  }

  if (rawType && (SUPPORTED_VIDEO_MIMES as readonly string[]).includes(rawType as any)) {
    return rawType;
  }

  if (ext && ext in EXTENSION_TO_IMAGE_MIME) {
    return EXTENSION_TO_IMAGE_MIME[ext];
  }
  if (ext && ['mp4', 'webm', 'mov'].includes(ext)) {
    return ext === 'mov' ? 'video/quicktime' : `video/${ext}`;
  }

  return rawType || null;
}

/** Binary header (magic bytes) validation to detect corrupt files or binaries disguised as images */
export function validateImageMagicBytes(bytes: Uint8Array): boolean {
  if (!bytes || bytes.length < 4) return false;
  // JPEG / JFIF
  if (bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) return true;
  // PNG
  if (bytes.length >= 8 &&
      bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47 &&
      bytes[4] === 0x0d && bytes[5] === 0x0a && bytes[6] === 0x1a && bytes[7] === 0x0a) {
    return true;
  }
  // GIF
  if (bytes.length >= 6 &&
      bytes[0] === 0x47 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x38 &&
      (bytes[4] === 0x37 || bytes[4] === 0x39) && bytes[5] === 0x61) {
    return true;
  }
  // BMP
  if (bytes[0] === 0x42 && bytes[1] === 0x4d) return true;
  // TIFF (little-endian II or big-endian MM)
  if ((bytes[0] === 0x49 && bytes[1] === 0x49 && bytes[2] === 0x2a && bytes[3] === 0x00) ||
      (bytes[0] === 0x4d && bytes[1] === 0x4d && bytes[2] === 0x00 && bytes[3] === 0x2a)) {
    return true;
  }
  // WebP: RIFF at 0..3, WEBP at 8..11
  if (bytes.length >= 12 &&
      bytes[0] === 0x52 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x46 &&
      bytes[8] === 0x57 && bytes[9] === 0x42 && bytes[10] === 0x45 && bytes[11] === 0x50) {
    return true;
  }
  // AVIF / HEIC / HEIF (ISOBMFF with ftyp box)
  if (bytes.length >= 12 &&
      bytes[4] === 0x66 && bytes[5] === 0x74 && bytes[6] === 0x79 && bytes[7] === 0x70) {
    const str = Array.from(bytes.slice(8, Math.min(bytes.length, 64)))
      .map(b => String.fromCharCode(b))
      .join('')
      .toLowerCase();
    const isAvif = str.includes('avif') || str.includes('avis');
    const isHeic = str.includes('heic') || str.includes('heix') || str.includes('hevc') || str.includes('hevx') || str.includes('mif1') || str.includes('msf1');
    if (isAvif || isHeic) return true;
  }
  return false;
}

export function validateVideoMagicBytes(bytes: Uint8Array): boolean {
  if (!bytes || bytes.length < 4) return false;
  if (bytes.length >= 12 &&
      bytes[4] === 0x66 && bytes[5] === 0x74 && bytes[6] === 0x79 && bytes[7] === 0x70) {
    const str = Array.from(bytes.slice(8, Math.min(bytes.length, 64)))
      .map(b => String.fromCharCode(b))
      .join('')
      .toLowerCase();
    if (str.includes('mp4') || str.includes('isom') || str.includes('qt  ') || str.includes('m4v')) return true;
  }
  if (bytes[0] === 0x1a && bytes[1] === 0x45 && bytes[2] === 0xdf && bytes[3] === 0xa3) return true;
  return false;
}

/** Products are image-only; service portfolios accept images and videos. */
export function allowedResourceTypes(target: MediaTarget): ResourceType[] {
  return target === 'service' ? ['image', 'video'] : ['image'];
}

export function resourceTypeForMime(mime: string): ResourceType | null {
  const norm = mime.toLowerCase();
  if ((MEDIA_LIMITS.image.mimes as readonly string[]).includes(norm as any)) return 'image';
  if ((MEDIA_LIMITS.video.mimes as readonly string[]).includes(norm as any)) return 'video';
  return null;
}

export function validateUploadRequest(target: MediaTarget, file: { type: string; name?: string; size: number }): string | null {
  const mime = resolveMediaMime(file) ?? file.type;
  const rt = resourceTypeForMime(mime);
  if (!rt || !allowedResourceTypes(target).includes(rt)) return target === 'service' ? SERVICE_MEDIA_ERROR : PHOTO_FORMATS_ERROR;
  if (!Number.isFinite(file.size) || file.size <= 0) return 'The file is empty.';
  if (file.size > MEDIA_LIMITS[rt].maxBytes) return rt === 'image' ? 'Photo must be 10 MB or smaller.' : 'Video must be 100 MB or smaller.';
  return null;
}

export type UploadResult = { resource_type: string; bytes: number; width?: number; height?: number; duration?: number; format?: string };

/** Validates what Cloudinary reports it actually stored, not what the browser claimed. */
export function validateUploadResult(expected: ResourceType, r: UploadResult): string | null {
  if (r.resource_type !== expected) return 'Uploaded file type does not match the request.';
  const lim = MEDIA_LIMITS[expected];
  if (!(r.bytes > 0) || r.bytes > lim.maxBytes) return 'Uploaded file size is outside the allowed range.';
  if (expected === 'image') {
    const { minPixels, maxPixels } = MEDIA_LIMITS.image;
    if (!r.width || !r.height || r.width < minPixels || r.height < minPixels || r.width > maxPixels || r.height > maxPixels) return `Photo dimensions must be between ${minPixels} and ${maxPixels} pixels.`;
  } else if (!(typeof r.duration === 'number' && r.duration > 0 && r.duration <= MEDIA_LIMITS.video.maxSeconds)) {
    return `Video must be ${MEDIA_LIMITS.video.maxSeconds} seconds or shorter.`;
  }
  return null;
}

export type DeliveryRequest = { isPublished: boolean; isOwner: boolean; isAdmin: boolean; isEvidence?: boolean };
export type DeliveryDecision = 'public' | 'owner' | 'deny';

/** Evidence is never public; other media is public only while publication rules expose it. */
export function deliveryDecision(r: DeliveryRequest): DeliveryDecision {
  if (r.isEvidence) return r.isOwner || r.isAdmin ? 'owner' : 'deny';
  if (r.isPublished) return 'public';
  return r.isOwner || r.isAdmin ? 'owner' : 'deny';
}

export const SIZES = { thumb: 320, card: 640, detail: 1280 } as const;
export type DeliverySize = keyof typeof SIZES;

export function transformation(rt: ResourceType, size: DeliverySize): string {
  const w = SIZES[size];
  return rt === 'image' ? `c_limit,w_${w},f_auto,q_auto` : `c_limit,w_${w},q_auto,vc_auto`;
}

/** Path stored in media_assets.storage_path for Cloudinary rows (keeps the seller-folder check). */
export function cloudinaryStoragePath(sellerId: string, publicId: string) {
  return `${sellerId}/cloudinary/${publicId}`;
}
export function isCloudinaryPath(path: string) {
  return /^[0-9a-f-]{36}\/cloudinary\//i.test(path);
}

export function referenceAwareDeleteAllowed(referenceCount: number) {
  return referenceCount === 0;
}
