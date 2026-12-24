import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import {
  isCloudinaryPath,
  resolveMediaMime,
  resourceTypeForMime,
  validateImageMagicBytes,
  validateVideoMagicBytes,
  PHOTO_FORMATS_ERROR,
  SERVICE_MEDIA_ERROR,
  SUPPORTED_IMAGE_MIMES,
  IMAGE_ACCEPT,
  SERVICE_MEDIA_ACCEPT,
  PRODUCT_MEDIA_ACCEPT,
} from '@/lib/media-policy';
import { finalizeMediaUpload, ownerMediaUrls, signMediaUpload } from '@/lib/media.functions';

export { IMAGE_ACCEPT, SERVICE_MEDIA_ACCEPT, PRODUCT_MEDIA_ACCEPT };
export const BUCKET = 'listing-media';
export const MAX_IMAGE_BYTES = 10 * 1024 * 1024;
export const IMAGE_TYPES = [...SUPPORTED_IMAGE_MIMES];
export const ROLE_LIMITS = { primary: 1, gallery: 8, installation: 8 } as const;
export type ProductMediaRole = keyof typeof ROLE_LIMITS;

export function slugify(t: string) {
  return t.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 60);
}

/** Client-side check mirroring the bucket rules; the database and storage policies remain authoritative. */
export function validateImage(file: { type?: string; name?: string; size: number }): string | null {
  const mime = resolveMediaMime(file);
  if (!mime || resourceTypeForMime(mime) !== 'image') return PHOTO_FORMATS_ERROR;
  if (!Number.isFinite(file.size) || file.size <= 0) return 'The file is empty.';
  if (file.size > MAX_IMAGE_BYTES) return 'Photo must be 10 MB or smaller.';
  return null;
}

export type MySeller = {
  id: string; mode: 'product' | 'service'; niche_id: string; whatsapp_e164: string; status: string; is_verified: boolean; plan_id: string | null;
  niche: { name: string; slug: string } | null;
  country_code: string; region_id?: string | null; city_id?: string | null;
  store: { display_name: string; slug: string; bio?: string | null; city: string | null; state: string | null; region_id?: string | null; city_id: string | null; country_code: string; tagline: string | null; identity_type: string; avatar_media_id?: string | null; cover_media_id?: string | null; address_line?: string | null; created_at?: string | null } | null;
};

export function useMySeller(userId: string | undefined) {
  return useQuery({
    queryKey: ['my-seller', userId],
    enabled: !!userId,
    queryFn: async (): Promise<MySeller | null> => {
      const { data, error } = await supabase
        .from('sellers')
        .select('id,mode,niche_id,whatsapp_e164,status,is_verified,plan_id,country_code,region_id,city_id,niche:niches(name,slug),storefronts(display_name,slug,bio,city,state,region_id,city_id,country_code,tagline,identity_type,avatar_media_id,cover_media_id,address_line,created_at)')
        .eq('owner_id', userId ?? '')
        .maybeSingle();
      if (error) throw error;
      if (!data) return null;
      const sf = (data as any).storefronts;
      const res = { ...(data as any), store: Array.isArray(sf) ? sf[0] ?? null : sf ?? null };
      if (typeof window !== 'undefined' && userId && res.store?.slug) {
        try {
          localStorage.setItem(`om_seller_cache_${userId}`, JSON.stringify({ slug: res.store.slug, name: res.store.display_name, mode: res.mode, id: res.id }));
        } catch {}
      }
      return res;
    },
    initialData: () => {
      if (typeof window !== 'undefined' && userId) {
        try {
          const raw = localStorage.getItem(`om_seller_cache_${userId}`);
          if (raw) {
            const parsed = JSON.parse(raw);
            if (parsed?.slug) {
              return {
                id: parsed.id ?? '',
                mode: parsed.mode ?? 'product',
                niche_id: '',
                whatsapp_e164: '',
                status: 'active',
                is_verified: false,
                plan_id: null,
                niche: null,
                country_code: '',
                store: {
                  display_name: parsed.name ?? '',
                  slug: parsed.slug,
                  city: null,
                  state: null,
                  city_id: null,
                  country_code: '',
                  tagline: null,
                  identity_type: 'personal',
                },
              } as MySeller;
            }
          }
        } catch {}
      }
      return undefined;
    },
    initialDataUpdatedAt: 0,
    staleTime: 60_000,
  });
}

/** Owner preview URLs: legacy storage objects are signed here; Cloudinary assets through the server adapter. */
export async function signedUrls(paths: string[]): Promise<Record<string, string>> {
  const legacy = paths.filter(p => p && !isCloudinaryPath(p));
  const cloud = paths.filter(p => p && isCloudinaryPath(p));
  const out: Record<string, string> = {};
  if (legacy.length) {
    const { data } = await supabase.storage.from(BUCKET).createSignedUrls(legacy, 3600);
    (data ?? []).forEach((d) => { if (d.path && d.signedUrl) out[d.path] = d.signedUrl; });
  }
  if (cloud.length) Object.assign(out, await ownerMediaUrls({ data: { paths: cloud, size: 'card' } }));
  return out;
}

/** All new uploads use the single signed Cloudinary flow. */
export async function uploadMedia(o: {
  target: { kind: 'listing' | 'service' | 'showroom' | 'category' | 'attribute' | 'receipt'; id: string };
  file: File;
  role?: 'primary' | 'gallery' | 'installation' | 'avatar' | 'cover';
  position?: number;
  onProgress?: (pct: number) => void;
}) {
  const mime = resolveMediaMime(o.file);
  const expectedRt = mime ? resourceTypeForMime(mime) : null;
  if (!mime || !expectedRt) {
    throw new Error(o.target.kind === 'service' ? SERVICE_MEDIA_ERROR : PHOTO_FORMATS_ERROR);
  }

  // Pre-upload magic bytes check if available in environment
  if (typeof o.file.slice === 'function') {
    try {
      const chunk = await o.file.slice(0, 64).arrayBuffer();
      const bytes = new Uint8Array(chunk);
      if (expectedRt === 'image') {
        if (!validateImageMagicBytes(bytes)) {
          throw new Error('The selected file is not a valid or supported image file.');
        }
      } else if (expectedRt === 'video') {
        if (!validateVideoMagicBytes(bytes)) {
          throw new Error('The selected file is not a valid or supported video file.');
        }
      }
    } catch (e: any) {
      if (e?.message && e.message.includes('not a valid')) throw e;
    }
  }

  const signed = await signMediaUpload({ data: { target: o.target, mime, size: o.file.size } });
  if (!signed.ok) throw new Error(signed.message);
  const body = new FormData();
  Object.entries(signed.fields).forEach(([k, v]) => body.append(k, String(v)));
  body.append('file', o.file);
  const result = await new Promise<any>((resolve, reject) => {
    const xhr = new XMLHttpRequest();
    xhr.open('POST', signed.uploadUrl);
    xhr.timeout = 120_000;
    xhr.upload.onprogress = (e) => {
      if (e.lengthComputable) o.onProgress?.(Math.round((e.loaded / e.total) * 100));
    };
    xhr.onload = () => {
      if (xhr.status >= 300) {
        reject(new Error(`Upload failed (${xhr.status})`));
        return;
      }
      try {
        resolve(JSON.parse(xhr.responseText));
      } catch {
        reject(new Error('Invalid upload response.'));
      }
    };
    xhr.onerror = () => reject(new Error('Network error during upload.'));
    xhr.ontimeout = () => reject(new Error('Upload timed out. Check your connection and try again.'));
    xhr.send(body);
  });
  const fin = await finalizeMediaUpload({ data: { target: o.target, mime, role: o.role, position: o.position ?? 0, result } });
  if (!fin.ok) throw new Error(fin.message);
  return fin;
}

export async function uploadListingPhoto(o: { sellerId: string; listingId: string; file: File; role: ProductMediaRole; position: number; onProgress?: (pct: number) => void }) {
  return uploadMedia({ target: { kind: 'listing', id: o.listingId }, file: o.file, role: o.role, position: o.position, ...(o.onProgress ? { onProgress: o.onProgress } : {}) });
}
