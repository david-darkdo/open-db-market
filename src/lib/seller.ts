import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { isCloudinaryPath } from '@/lib/media-policy';
import { finalizeMediaUpload, ownerMediaUrls, signMediaUpload } from '@/lib/media.functions';

export const BUCKET = 'listing-media';
export const MAX_IMAGE_BYTES = 10 * 1024 * 1024;
export const IMAGE_TYPES = ['image/jpeg', 'image/png', 'image/webp'];
export const ROLE_LIMITS = { primary: 1, gallery: 8, installation: 8 } as const;
export type ProductMediaRole = keyof typeof ROLE_LIMITS;

export function slugify(t: string) {
  return t.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 60);
}

/** Client-side check mirroring the bucket rules; the database and storage policies remain authoritative. */
export function validateImage(file: { type: string; size: number }): string | null {
  if (!IMAGE_TYPES.includes(file.type)) return 'Use a JPG, PNG or WebP photo.';
  if (file.size > MAX_IMAGE_BYTES) return 'Photo must be 10 MB or smaller.';
  return null;
}

export type MySeller = {
  id: string; mode: 'product' | 'service'; niche_id: string; whatsapp_e164: string; status: string; is_verified: boolean; plan_id: string | null;
  niche: { name: string; slug: string } | null;
  store: { display_name: string; slug: string; city: string | null; state: string | null; tagline: string | null; identity_type: string } | null;
};

export function useMySeller(userId: string | undefined) {
  return useQuery({
    queryKey: ['my-seller', userId],
    enabled: !!userId,
    queryFn: async (): Promise<MySeller | null> => {
      const { data, error } = await supabase
        .from('sellers')
        .select('id,mode,niche_id,whatsapp_e164,status,is_verified,plan_id,niche:niches(name,slug),storefronts(display_name,slug,city,state,tagline,identity_type)')
        .eq('owner_id', userId ?? '')
        .maybeSingle();
      if (error) throw error;
      if (!data) return null;
      const sf = (data as any).storefronts;
      return { ...(data as any), store: Array.isArray(sf) ? sf[0] ?? null : sf ?? null };
    },
  });
}

/** Upload with real progress through the storage REST endpoint, scoped by storage RLS to the seller's folder. */
export async function uploadWithProgress(path: string, file: File, onProgress: (pct: number) => void): Promise<void> {
  const { data } = await supabase.auth.getSession();
  const token = data.session?.access_token;
  if (!token) throw new Error('Your session expired. Sign in again.');
  const base = import.meta.env['VITE_SUPABASE_URL'] as string;
  const key = import.meta.env['VITE_SUPABASE_PUBLISHABLE_KEY'] as string;
  await new Promise<void>((resolve, reject) => {
    const xhr = new XMLHttpRequest();
    xhr.open('POST', `${base}/storage/v1/object/${BUCKET}/${path}`);
    xhr.setRequestHeader('Authorization', `Bearer ${token}`);
    xhr.setRequestHeader('apikey', key);
    xhr.setRequestHeader('x-upsert', 'false');
    xhr.setRequestHeader('content-type', file.type);
    xhr.upload.onprogress = (e) => e.lengthComputable && onProgress(Math.round((e.loaded / e.total) * 100));
    xhr.onload = () => (xhr.status < 300 ? resolve() : reject(new Error(`Upload failed (${xhr.status})`)));
    xhr.onerror = () => reject(new Error('Network error during upload'));
    xhr.send(file);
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

/**
 * Uploads one product photo. Cloudinary (signed, private) is used when configured;
 * while setup is pending the existing private storage path keeps working unchanged.
 */
export async function uploadListingPhoto(o: { sellerId: string; listingId: string; file: File; role: ProductMediaRole; position: number }) {
  const target = { kind: 'listing' as const, id: o.listingId };
  const signed = await signMediaUpload({ data: { target, mime: o.file.type, size: o.file.size } });
  if (signed.ok) {
    const body = new FormData();
    Object.entries(signed.fields).forEach(([k, v]) => body.append(k, String(v)));
    body.append('file', o.file);
    const res = await fetch(signed.uploadUrl, { method: 'POST', body });
    if (!res.ok) throw new Error(`Upload failed (${res.status})`);
    const result = await res.json();
    const fin = await finalizeMediaUpload({ data: { target, mime: o.file.type, role: o.role, position: o.position, result } });
    if (!fin.ok) throw new Error(fin.message);
    return;
  }
  if (signed.code !== 'setup_required') throw new Error(signed.message);
  const path = `${o.sellerId}/${crypto.randomUUID()}`;
  const upload = await supabase.storage.from(BUCKET).upload(path, o.file, { contentType: o.file.type });
  if (upload.error) throw upload.error;
  const asset = await supabase.from('media_assets').insert({ seller_id: o.sellerId, storage_path: path, kind: 'image', mime_type: o.file.type, size_bytes: o.file.size }).select('id').single();
  if (asset.error) throw asset.error;
  const link = await supabase.from('listing_media').insert({ listing_id: o.listingId, media_id: asset.data.id, role: o.role, position: o.position });
  if (link.error) throw link.error;
}
