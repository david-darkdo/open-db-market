import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';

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

export async function signedUrls(paths: string[]): Promise<Record<string, string>> {
  if (!paths.length) return {};
  const { data } = await supabase.storage.from(BUCKET).createSignedUrls(paths, 3600);
  const out: Record<string, string> = {};
  (data ?? []).forEach((d) => { if (d.path && d.signedUrl) out[d.path] = d.signedUrl; });
  return out;
}
