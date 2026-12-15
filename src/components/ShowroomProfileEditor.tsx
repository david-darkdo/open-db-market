import { useRef, useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { LocationSelector, type LocationValue } from '@/components/LocationSelector';
import { InternationalPhoneInput } from '@/components/InternationalPhoneInput';
import { ImageEditor } from '@/components/ImageEditor';
import { supabase } from '@/integrations/supabase/client';
import { normalizeInternationalPhone, publicMediaUrl } from '@/lib/format';
import { uploadMedia, validateImage, IMAGE_ACCEPT, MAX_IMAGE_BYTES } from '@/lib/seller';
import { parseDbError } from '@/lib/db-errors';
import { FileDropzone } from '@/components/FileDropzone';
import { SellerLocationPinPicker } from '@/components/map/SellerLocationPinPicker';

const SPECS = {
  avatar: { label: 'Profile photo', aspect: 1, round: true, out: 800 },
  cover: { label: 'Cover photo', aspect: 3, round: false, out: 1800 },
} as const;

export interface ShowroomProfileUpdateResult {
  seller_id?: string;
  display_name?: string;
  previous_slug?: string;
  slug?: string;
  slug_changed?: boolean;
  slug_preserved_for_seo?: boolean;
  redirect_created?: boolean;
}

export function ShowroomProfileEditor({
  sellerId,
  slug,
  onDone,
}: {
  sellerId: string;
  slug: string;
  onDone: (result?: ShowroomProfileUpdateResult) => void;
}) {
  const qc = useQueryClient();
  const [busy, setBusy] = useState(false); const [error, setError] = useState(''); const [progress, setProgress] = useState<number | null>(null);
  const photoLock = useRef(false);
  const editingLock = useRef(false);
  const [location, setLocation] = useState<LocationValue | null>(null);
  const [phone, setPhone] = useState<string | null>(null);
  const [callPhone, setCallPhone] = useState<string | null>(null);
  const [editing, setEditing] = useState<{ role: 'avatar' | 'cover'; file: File } | null>(null);
  const [fieldErr, setFieldErr] = useState<Record<string, string>>({});
  const { data, isLoading } = useQuery({ queryKey: ['owner-profile', sellerId], queryFn: async () => {
    const [store, seller] = await Promise.all([
      (supabase as any).from('storefronts').select('display_name,bio,country_code,region_id,city_id,city,address_line,latitude,longitude,location_precision,city_ref:cities(region_id),avatar:media_assets!storefronts_avatar_media_id_fkey(storage_path),cover:media_assets!storefronts_cover_media_id_fkey(storage_path)').eq('seller_id', sellerId).single(),
      (supabase as any).from('sellers').select('whatsapp_e164,call_phone_e164,niche:niches(name)').eq('id', sellerId).single(),
    ]);
    if (store.error) throw store.error; if (seller.error) throw seller.error;
    return { store: store.data, seller: seller.data };
  } });
  if (isLoading) return <p className="py-5 text-muted-foreground">Loading profile…</p>;
  if (!data) return <p role="alert">Your profile could not load.</p>;
  const loc = location ?? { country: data.store.country_code, city: data.store.city_id ?? '', region: data.store.region_id ?? data.store.city_ref?.region_id ?? '' };
  const currentAvatarUrl = publicMediaUrl(data.store.avatar?.storage_path, 'thumb');
  const currentCoverUrl = publicMediaUrl(data.store.cover?.storage_path, 'card');
  const savePhoto = async (role: 'avatar' | 'cover', file: File) => {
    if (photoLock.current) return;
    photoLock.current = true;
    setBusy(true); setError(''); setProgress(0);
    try { await uploadMedia({ target: { kind: 'showroom', id: sellerId }, file, role, onProgress: setProgress }); await qc.invalidateQueries({ predicate: q => ['showroom', 'owner-profile', 'my-seller', 'public-feed', 'public-search'].includes(String(q.queryKey[0])) }); editingLock.current = false; setEditing(null); }
    catch (x) { setError(parseDbError(x).message); } finally { photoLock.current = false; setBusy(false); setProgress(null); }
  };
  return <form noValidate className="mt-5 max-w-xl space-y-4 border-t py-5" onSubmit={async e => {
    e.preventDefault(); const f = new FormData(e.currentTarget); const errs: Record<string, string> = {};
    const name = String(f.get('name') ?? '').trim(); if (name.length < 2) errs['name'] = 'Enter a showroom name.';
    const phone = normalizeInternationalPhone(String(f.get('phone') ?? '')); if (!phone) errs['phone'] = 'Use + and the country calling code, e.g. +234 803 000 0000.';
    const rawCallPhone = String(f.get('callPhone') ?? '').trim();
    const normalizedCallPhone = rawCallPhone ? normalizeInternationalPhone(rawCallPhone) : null;
    if (rawCallPhone && !normalizedCallPhone) errs['callPhone'] = 'Enter a valid international phone number or leave it empty to use the WhatsApp number.';
    if (!loc.country) errs['location'] = 'Choose a country.';
    else if (!loc.region) errs['location'] = 'Choose your state / province / region.';
    else if (!loc.city) errs['location'] = 'Choose your city.';
    setFieldErr(errs); if (Object.keys(errs).length) return;
    setBusy(true); setError('');
    try {
      const r = await (supabase as any).rpc('update_showroom_profile', { p_seller: sellerId, p_name: name, p_bio: String(f.get('bio') ?? ''), p_whatsapp: phone!, p_country: loc.country, p_call_phone: normalizedCallPhone, p_city: loc.city || null, p_region: loc.region || null, p_adapt_slug: true });
      if (r.error) throw r.error;
      const result = (r.data ?? undefined) as ShowroomProfileUpdateResult | undefined;
      const nextSlug = result?.slug || slug;
      const a = await (supabase as any).from('storefronts').update({ address_line: String(f.get('address') ?? '').trim() || null }).eq('seller_id', sellerId); if (a.error) throw a.error;
      await Promise.all([
        qc.invalidateQueries({ queryKey: ['showroom', slug] }),
        ...(nextSlug !== slug ? [qc.invalidateQueries({ queryKey: ['showroom', nextSlug] })] : []),
        qc.invalidateQueries({ queryKey: ['my-seller'] }),
        qc.invalidateQueries({ queryKey: ['owner-profile'] }),
      ]);
      onDone(result);
    } catch (x) { setError(parseDbError(x).message); } finally { setBusy(false); }
  }}>
    <div className="flex items-center justify-between gap-2">
      <h2 className="font-bold">Edit showroom profile</h2>
      <Button type="button" variant="ghost" size="sm" disabled={busy} onClick={() => onDone()}>Close</Button>
    </div>
    <div className="grid gap-3 sm:grid-cols-2">
      {(['avatar', 'cover'] as const).map(role => {
        const currentUrl = role === 'avatar' ? currentAvatarUrl : currentCoverUrl;
        return (
          <div key={role} className="space-y-2">
            <div className="flex items-center gap-2.5 rounded-lg border bg-card/60 px-3 py-2">
              {role === 'avatar' ? (
                <span className="grid size-10 shrink-0 place-items-center overflow-hidden rounded-full border bg-secondary text-xs font-bold text-primary">
                  {currentUrl ? <img src={currentUrl} alt="Current profile photo" className="h-full w-full object-cover" /> : (data.store.display_name ?? '').slice(0, 2).toUpperCase()}
                </span>
              ) : (
                <span className="grid h-10 w-16 shrink-0 place-items-center overflow-hidden rounded border bg-secondary text-[10px] font-semibold text-muted-foreground">
                  {currentUrl ? <img src={currentUrl} alt="Current cover photo" className="h-full w-full object-cover" /> : 'No cover'}
                </span>
              )}
              <div className="min-w-0 flex-1">
                <p className="text-xs font-semibold text-foreground">{SPECS[role].label}</p>
                <p className="text-[11px] text-muted-foreground">{currentUrl ? 'Current image active' : 'No image uploaded yet'}</p>
              </div>
            </div>
            <FileDropzone
              title={`Drop a ${SPECS[role].label.toLowerCase()} here`}
              mobileTitle={`Tap to select ${SPECS[role].label.toLowerCase()}`}
              guidance={`JPG, PNG, WebP, GIF, BMP, TIFF, AVIF, HEIC, JXL · up to ${MAX_IMAGE_BYTES / 1024 / 1024} MB · one photo`}
              accept={IMAGE_ACCEPT}
              disabled={busy || editing !== null}
              validate={validateImage}
              onFiles={(files, report) => {
                const file = files[0]; if (!file || editingLock.current) return;
                editingLock.current = true;
                setError(''); report(file, { state: 'selected' }); setEditing({ role, file });
              }}
            />
          </div>
        );
      })}
    </div>
    {editing && <ImageEditor file={editing.file} aspect={SPECS[editing.role].aspect} round={SPECS[editing.role].round} outWidth={SPECS[editing.role].out} busy={busy} feedback={<>
      {progress !== null && <progress aria-label="Photo upload progress" value={progress} max={100} className="w-full accent-primary" />}
      {error && <p role="alert" className="text-sm text-destructive">{error}</p>}
    </>} onCancel={() => { editingLock.current = false; setEditing(null); setError(''); }} onConfirm={f => savePhoto(editing.role, f)} />}
    {progress !== null && <progress aria-label="Photo upload progress" value={progress} max={100} className="w-full" />}
    <div><Label htmlFor="profile-name">Showroom name</Label><Input id="profile-name" name="name" defaultValue={data.store.display_name} aria-invalid={!!fieldErr['name']} />{fieldErr['name'] && <p className="text-sm text-destructive">{fieldErr['name']}</p>}</div>
    <div><Label htmlFor="profile-bio">Description</Label><textarea id="profile-bio" name="bio" defaultValue={data.store.bio ?? ''} maxLength={600} className="min-h-24 w-full rounded-md border bg-card p-3" /></div>
    <div><Label htmlFor="profile-phone">WhatsApp number</Label><InternationalPhoneInput id="profile-phone" name="phone" value={phone ?? data.seller.whatsapp_e164 ?? ''} onChange={setPhone} countryCode={loc.country} aria-invalid={!!fieldErr['phone']} />{fieldErr['phone'] && <p className="text-sm text-destructive">{fieldErr['phone']}</p>}</div>
    <div><Label htmlFor="profile-call-phone">Call contact (optional)</Label><InternationalPhoneInput id="profile-call-phone" name="callPhone" value={callPhone ?? data.seller.call_phone_e164 ?? ""} onChange={setCallPhone} countryCode={loc.country} aria-invalid={!!fieldErr["callPhone"]} />{fieldErr["callPhone"] && <p className="text-sm text-destructive">{fieldErr["callPhone"]}</p>}<p className="mt-1 text-xs text-muted-foreground">Leave empty to use the WhatsApp number for calls.</p></div>
    <LocationSelector value={loc} onChange={setLocation} {...(fieldErr['location'] ? { error: fieldErr['location'] } : {})} />
    <div><Label htmlFor="profile-address">Address (optional)</Label><Input id="profile-address" name="address" defaultValue={data.store.address_line ?? ''} maxLength={200} /></div>
    <SellerLocationPinPicker
      countryCode={loc.country}
      cityName={typeof data.store.city === 'string' ? data.store.city : null}
      initialLat={data.store.latitude ?? null}
      initialLng={data.store.longitude ?? null}
      initialPrecision={data.store.location_precision ?? null}
      onSaved={() => {
        void qc.invalidateQueries({ queryKey: ['owner-profile', sellerId] });
        void qc.invalidateQueries({ queryKey: ['showroom', slug] });
      }}
    />
    <p className="text-sm text-muted-foreground">Niche: {data.seller.niche?.name} · locked</p>
    <Button type="submit" disabled={busy}>{busy ? 'Saving…' : 'Save profile'}</Button>
    {error && <p role="alert" className="text-sm text-destructive">{error}</p>}
  </form>;
}
