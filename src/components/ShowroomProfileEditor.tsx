import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { Camera } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { LocationSelector, type LocationValue } from '@/components/LocationSelector';
import { ImageEditor } from '@/components/ImageEditor';
import { supabase } from '@/integrations/supabase/client';
import { normalizeInternationalPhone } from '@/lib/format';
import { uploadMedia, validateImage, IMAGE_ACCEPT } from '@/lib/seller';
import { parseDbError } from '@/lib/db-errors';

const SPECS = { avatar: { label: 'Profile photo', aspect: 1, round: true, out: 800 }, cover: { label: 'Cover photo', aspect: 3, round: false, out: 1800 } } as const;

export function ShowroomProfileEditor({ sellerId, slug, onDone }: { sellerId: string; slug: string; onDone: () => void }) {
  const qc = useQueryClient();
  const [busy, setBusy] = useState(false); const [error, setError] = useState(''); const [progress, setProgress] = useState<number | null>(null);
  const [location, setLocation] = useState<LocationValue | null>(null);
  const [editing, setEditing] = useState<{ role: 'avatar' | 'cover'; file: File } | null>(null);
  const [dragRole, setDragRole] = useState<'avatar' | 'cover' | null>(null);
  const [fieldErr, setFieldErr] = useState<Record<string, string>>({});
  const { data, isLoading } = useQuery({ queryKey: ['owner-profile', sellerId], queryFn: async () => {
    const [store, seller] = await Promise.all([supabase.from('storefronts').select('display_name,bio,country_code,region_id,city_id,address_line,city:cities(region_id)').eq('seller_id', sellerId).single(), supabase.from('sellers').select('whatsapp_e164,niche:niches(name)').eq('id', sellerId).single()]);
    if (store.error) throw store.error; if (seller.error) throw seller.error;
    return { store: store.data, seller: seller.data };
  } });
  if (isLoading) return <p className="py-5 text-muted-foreground">Loading profile…</p>;
  if (!data) return <p role="alert">Your profile could not load.</p>;
  const loc = location ?? { country: data.store.country_code, city: data.store.city_id ?? '', region: data.store.region_id ?? data.store.city?.region_id ?? '' };
  const savePhoto = async (role: 'avatar' | 'cover', file: File) => {
    setBusy(true); setError(''); setProgress(0);
    try { await uploadMedia({ target: { kind: 'showroom', id: sellerId }, file, role, onProgress: setProgress }); await qc.invalidateQueries({ queryKey: ['showroom', slug] }); setEditing(null); }
    catch (x) { setError(parseDbError(x).message); } finally { setBusy(false); setProgress(null); }
  };
  return <form noValidate className="mt-5 max-w-xl space-y-4 border-t py-5" onSubmit={async e => {
    e.preventDefault(); const f = new FormData(e.currentTarget); const errs: Record<string, string> = {};
    const name = String(f.get('name') ?? '').trim(); if (name.length < 2) errs['name'] = 'Enter a showroom name.';
    const phone = normalizeInternationalPhone(String(f.get('phone') ?? '')); if (!phone) errs['phone'] = 'Use + and the country calling code, e.g. +234 803 000 0000.';
    if (!loc.country) errs['location'] = 'Choose a country.';
    else if (!loc.region) errs['location'] = 'Choose your state / province / region.';
    else if (!loc.city) errs['location'] = 'Choose your city.';
    setFieldErr(errs); if (Object.keys(errs).length) return;
    setBusy(true); setError('');
    try {
      const r = await supabase.rpc('update_showroom_profile', { p_seller: sellerId, p_name: name, p_bio: String(f.get('bio') ?? ''), p_whatsapp: phone!, p_country: loc.country, ...(loc.city ? { p_city: loc.city } : {}), ...(loc.region ? { p_region: loc.region } : {}) });
      if (r.error) throw r.error;
      const a = await supabase.from('storefronts').update({ address_line: String(f.get('address') ?? '').trim() || null }).eq('seller_id', sellerId); if (a.error) throw a.error;
      await Promise.all([qc.invalidateQueries({ queryKey: ['showroom', slug] }), qc.invalidateQueries({ queryKey: ['my-seller'] }), qc.invalidateQueries({ queryKey: ['owner-profile'] })]); onDone();
    } catch (x) { setError(parseDbError(x).message); } finally { setBusy(false); }
  }}>
    <h2 className="font-bold">Edit showroom profile</h2>
    <div className="space-y-1.5">
      <div className="flex flex-wrap gap-3">
        {(['avatar', 'cover'] as const).map(role => (
          <label
            key={role}
            onDragOver={(e) => { e.preventDefault(); e.stopPropagation(); setDragRole(role); }}
            onDragEnter={(e) => { e.preventDefault(); e.stopPropagation(); setDragRole(role); }}
            onDragLeave={(e) => { e.preventDefault(); e.stopPropagation(); if (dragRole === role) setDragRole(null); }}
            onDrop={(e) => {
              e.preventDefault();
              e.stopPropagation();
              setDragRole(null);
              const file = e.dataTransfer?.files?.[0];
              if (!file) return;
              const bad = validateImage(file);
              if (bad) { setError(bad); return; }
              setError('');
              setEditing({ role, file });
            }}
            className={`inline-flex cursor-pointer items-center gap-2 rounded-md border px-3 py-2 text-sm font-semibold transition-colors ${
              dragRole === role ? 'border-primary bg-primary/10' : 'hover:bg-secondary'
            }`}
          >
            <Camera className="size-4 text-primary" />
            Upload {SPECS[role].label.toLowerCase()}
            <input
              type="file"
              className="sr-only"
              accept={IMAGE_ACCEPT}
              disabled={busy}
              onChange={e => {
                const file = e.target.files?.[0];
                e.target.value = '';
                if (!file) return;
                const bad = validateImage(file);
                if (bad) { setError(bad); return; }
                setError('');
                setEditing({ role, file });
              }}
            />
          </label>
        ))}
      </div>
      <p className="text-xs text-muted-foreground">
        Drag and drop or browse photos. Supports JPG, JFIF, PNG, WebP, GIF, BMP, TIFF, AVIF, HEIC (up to 10MB)
      </p>
    </div>
    {editing && <ImageEditor file={editing.file} aspect={SPECS[editing.role].aspect} round={SPECS[editing.role].round} outWidth={SPECS[editing.role].out} busy={busy} onCancel={() => setEditing(null)} onConfirm={f => void savePhoto(editing.role, f)} />}
    {progress !== null && <progress aria-label="Photo upload progress" value={progress} max={100} className="w-full" />}
    <div><Label htmlFor="profile-name">Showroom name</Label><Input id="profile-name" name="name" defaultValue={data.store.display_name} aria-invalid={!!fieldErr['name']} />{fieldErr['name'] && <p className="text-sm text-destructive">{fieldErr['name']}</p>}</div>
    <div><Label htmlFor="profile-bio">Description</Label><textarea id="profile-bio" name="bio" defaultValue={data.store.bio ?? ''} maxLength={600} className="min-h-24 w-full rounded-md border bg-card p-3" /></div>
    <div><Label htmlFor="profile-phone">WhatsApp number</Label><Input id="profile-phone" name="phone" defaultValue={data.seller.whatsapp_e164} aria-invalid={!!fieldErr['phone']} />{fieldErr['phone'] && <p className="text-sm text-destructive">{fieldErr['phone']}</p>}</div>
    <LocationSelector value={loc} onChange={setLocation} {...(fieldErr['location'] ? { error: fieldErr['location'] } : {})} />
    <div><Label htmlFor="profile-address">Address (optional)</Label><Input id="profile-address" name="address" defaultValue={data.store.address_line ?? ''} maxLength={200} /></div>
    <p className="text-sm text-muted-foreground">Niche: {data.seller.niche?.name} · locked</p>
    <Button type="submit" disabled={busy}>{busy ? 'Saving…' : 'Save profile'}</Button>
    {error && <p role="alert" className="text-sm text-destructive">{error}</p>}
  </form>;
}
