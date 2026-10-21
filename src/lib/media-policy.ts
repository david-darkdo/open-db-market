// Client-safe media rules shared by the browser and the server-only Cloudinary adapter.
// Contains no credentials; the server re-applies every check before associating media.

export type MediaTarget = 'listing' | 'service' | 'showroom' | 'category' | 'attribute' | 'receipt';
export type ResourceType = 'image' | 'video';

export const MEDIA_LIMITS = {
  image: { mimes: ['image/jpeg', 'image/png', 'image/webp'], maxBytes: 10 * 1024 * 1024, maxPixels: 8000, minPixels: 200 },
  video: { mimes: ['video/mp4', 'video/webm', 'video/quicktime'], maxBytes: 100 * 1024 * 1024, maxSeconds: 120 },
} as const;

/** Products are image-only; service portfolios accept images and videos. */
export function allowedResourceTypes(target: MediaTarget): ResourceType[] {
  return target === 'service' ? ['image', 'video'] : ['image'];
}

export function resourceTypeForMime(mime: string): ResourceType | null {
  if ((MEDIA_LIMITS.image.mimes as readonly string[]).includes(mime)) return 'image';
  if ((MEDIA_LIMITS.video.mimes as readonly string[]).includes(mime)) return 'video';
  return null;
}

export function validateUploadRequest(target: MediaTarget, file: { type: string; size: number }): string | null {
  const rt = resourceTypeForMime(file.type);
  if (!rt || !allowedResourceTypes(target).includes(rt)) return target === 'service' ? 'Use a JPG, PNG, WebP photo or MP4/WebM/MOV video.' : 'Use a JPG, PNG or WebP photo.';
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
