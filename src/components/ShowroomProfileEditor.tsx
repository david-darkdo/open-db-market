import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { LocationSelector, type LocationValue } from '@/components/LocationSelector';
import { supabase } from '@/integrations/supabase/client';
import { normalizeInternationalPhone } from '@/lib/format';
import { uploadMedia } from '@/lib/seller';
import { parseDbError } from '@/lib/db-errors';
export function ShowroomProfileEditor({ sellerId, slug, onDone }: { sellerId: string; slug: string; onDone: () => void }) {
  const qc = useQueryClient();
  const [busy, setBusy] = useState(false); const [error, setError] = useState(''); const [progress, setProgress] = useState<number | null>(null);
  const [location, setLocation] = useState<LocationValue | null>(null);
  const { data, isLoading } = useQuery({ queryKey: ['owner-profile', sellerId], queryFn: async () => {
    const [store, seller] = await Promise.all([supabase.from('storefronts').select('display_name,bio,country_code,city_id,city:cities(region_id)').eq('seller_id', sellerId).single(), supabase.from('sellers').select('whatsapp_e164,niche:niches(name)').eq('id', sellerId).single()]);
    if (store.error) throw store.error; if (seller.error) throw seller.error;
    return { store: store.data, seller: seller.data };
  } });
  if (isLoading) return <p className="py-5 text-muted-foreground">Loading profile…</p>;
  if (!data) return <p role="alert">Your profile could not load.</p>;
  const loc = location ?? { country: data.store.country_code, city: data.store.city_id ?? '', region: data.store.city?.region_id ?? '' };
  return <form className="mt-5 max-w-xl space-y-4 border-t py-5" onSubmit={async e => {
    e.preventDefault(); setBusy(true); setError(''); const f = new FormData(e.currentTarget);
    try {
      const phone = normalizeInternationalPhone(String(f.get('phone') ?? '')); if (!phone) throw new Error('Enter a WhatsApp number with + and the country calling code.');
      const r = await supabase.rpc('update_showroom_profile', { p_seller: sellerId, p_name: String(f.get('name') ?? ''), p_bio: String(f.get('bio') ?? ''), p_whatsapp: phone, p_country: loc.country, ...(loc.city ? { p_city: loc.city } : {}) });
      if (r.error) throw r.error;
      await Promise.all([qc.invalidateQueries({ queryKey: ['showroom', slug] }), qc.invalidateQueries({ queryKey: ['my-seller'] }), qc.invalidateQueries({ queryKey: ['owner-profile'] })]); onDone();
    } catch (x) { setError(parseDbError(x).message); } finally { setBusy(false); }
  }}>
    <h2 className="font-bold">Edit showroom profile</h2>
    {(['avatar', 'cover'] as const).map(role => <div key={role}><Label htmlFor={`profile-${role}`}>{role === 'avatar' ? 'Profile photo' : 'Cover photo'}</Label><Input id={`profile-${role}`} type="file" accept="image/jpeg,image/png,image/webp" disabled={busy} onChange={async e => { const file = e.target.files?.[0]; if (!file) return; setBusy(true); setError(''); setProgress(0); try { await uploadMedia({ target: { kind: 'showroom', id: sellerId }, file, role, onProgress: setProgress }); await qc.invalidateQueries({ queryKey: ['showroom', slug] }); } catch (x) { setError(parseDbError(x).message); } finally { setBusy(false); setProgress(null); e.target.value = ''; } }} /></div>)}
    {progress !== null && <progress aria-label="Photo upload progress" value={progress} max={100} className="w-full" />}
    <div><Label htmlFor="profile-name">Showroom name</Label><Input id="profile-name" name="name" defaultValue={data.store.display_name} required /></div>
    <div><Label htmlFor="profile-bio">Description</Label><textarea id="profile-bio" name="bio" defaultValue={data.store.bio ?? ''} className="min-h-24 w-full rounded-md border bg-card p-3" /></div>
    <div><Label htmlFor="profile-phone">WhatsApp number</Label><Input id="profile-phone" name="phone" defaultValue={data.seller.whatsapp_e164} required /></div>
    <LocationSelector value={loc} onChange={setLocation} />
    <p className="text-sm text-muted-foreground">Niche: {data.seller.niche?.name} · locked</p>
    <Button type="submit" disabled={busy}>{busy ? 'Saving…' : 'Save profile'}</Button>
    {error && <p role="alert" className="text-sm text-destructive">{error}</p>}
  </form>;
}