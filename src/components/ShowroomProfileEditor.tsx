import { useRef, useState } from 'react';
import { Camera, ImagePlus, X } from 'lucide-react';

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

type SocialPlatform = 'facebook' | 'instagram' | 'tiktok' | 'youtube';
function normalizeExternalUrl(raw: string): string | null { const v=raw.trim(); if(!v)return null; if(v.length>300)throw new Error('URL must be 300 characters or fewer.'); if(/^[a-z][a-z0-9+.-]*:/i.test(v)&&!/^https?:\/\//i.test(v))throw new Error('Only http:// and https:// URLs are allowed.'); const candidate=/^https?:\/\//i.test(v)?v:'https://'+v; let u:URL; try{u=new URL(candidate);}catch{throw new Error('Enter a valid URL.');} if(!['http:','https:'].includes(u.protocol)||!u.hostname||u.username||u.password)throw new Error('Only http:// and https:// URLs are allowed.'); const n=u.toString(); if(n.length>300)throw new Error('URL must be 300 characters or fewer.'); return n; }
function normalizeSocialUrl(platform:SocialPlatform,raw:string):string { const n=normalizeExternalUrl(raw); if(!n)throw new Error('Enter a social profile URL.'); const h=new URL(n).hostname.toLowerCase(); const domains:Record<SocialPlatform,string[]>={facebook:['facebook.com','fb.com'],instagram:['instagram.com'],tiktok:['tiktok.com'],youtube:['youtube.com','youtu.be']}; if(!domains[platform]?.some(d=>h===d||h.endsWith('.'+d)))throw new Error('The URL domain does not match the selected social platform.'); return n; }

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
  const avatarInput = useRef<HTMLInputElement>(null);
  const coverInput = useRef<HTMLInputElement>(null);
  const editingLock = useRef(false);
  const [location, setLocation] = useState<LocationValue | null>(null);
  const [phone, setPhone] = useState<string | null>(null);
  const [callPhone, setCallPhone] = useState<string | null>(null);
  const [editing, setEditing] = useState<{ role: 'avatar' | 'cover'; file: File } | null>(null);
  const [fieldErr, setFieldErr] = useState<Record<string, string>>({});
  const { data, isLoading } = useQuery({ queryKey: ['owner-profile', sellerId], queryFn: async () => {
    const [store, seller] = await Promise.all([
      (supabase as any).from('storefronts').select('display_name,bio,country_code,region_id,city_id,city,address_line,latitude,longitude,location_precision,website_url,social_platform,social_url,city_ref:cities(region_id),avatar:media_assets!storefronts_avatar_media_id_fkey(storage_path),cover:media_assets!storefronts_cover_media_id_fkey(storage_path)').eq('seller_id', sellerId).single(),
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
  return <form noValidate className="fixed inset-0 z-[100] flex h-[100dvh] flex-col bg-background text-foreground animate-in slide-in-from-bottom duration-300" onSubmit={async e => {
    e.preventDefault(); const f = new FormData(e.currentTarget); const errs: Record<string, string> = {};
    const name = String(f.get('name') ?? '').trim(); if (name.length < 2) errs['name'] = 'Enter a showroom name.';
    const phone = normalizeInternationalPhone(String(f.get('phone') ?? '')); if (!phone) errs['phone'] = 'Use + and the country calling code, e.g. +234 803 000 0000.';
    let websiteUrl: string|null=null; let socialPlatform:SocialPlatform|null=null; let socialUrl:string|null=null;
    try { websiteUrl=normalizeExternalUrl(String(f.get('websiteUrl')??'')); } catch(x) { errs['websiteUrl']=x instanceof Error?x.message:'Invalid website URL.'; }
    const rawPlatform=String(f.get('socialPlatform')??'').trim(), rawSocial=String(f.get('socialUrl')??'');
    try { if(rawSocial.trim()){ if(!['facebook','instagram','tiktok','youtube'].includes(rawPlatform))throw new Error('Choose a social platform.'); socialPlatform=rawPlatform as SocialPlatform; socialUrl=normalizeSocialUrl(socialPlatform,rawSocial); } } catch(x) { errs['socialUrl']=x instanceof Error?x.message:'Invalid social URL.'; }
    const rawCallPhone = String(f.get('callPhone') ?? '').trim();
    const normalizedCallPhone = rawCallPhone ? normalizeInternationalPhone(rawCallPhone) : null;
    if (rawCallPhone && !normalizedCallPhone) errs['callPhone'] = 'Enter a valid international phone number or leave it empty to use the WhatsApp number.';
    if (!loc.country) errs['location'] = 'Choose a country.';
    else if (!loc.region) errs['location'] = 'Choose your state / province / region.';
    else if (!loc.city) errs['location'] = 'Choose your city.';
    setFieldErr(errs); if (Object.keys(errs).length) return;
    setBusy(true); setError('');
    try {
      const r = await (supabase as any).rpc('update_showroom_profile', { p_seller: sellerId, p_name: name, p_bio: String(f.get('bio') ?? ''), p_whatsapp: phone!, p_country: loc.country, p_call_phone: normalizedCallPhone, p_city: loc.city || null, p_region: loc.region || null, p_adapt_slug: true, p_website_url: websiteUrl, p_social_platform: socialPlatform, p_social_url: socialUrl });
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
      // Force the active storefront query to fetch the saved public profile before closing the editor.
      await qc.refetchQueries({ queryKey: ['showroom', slug], type: 'active' });
      if (nextSlug !== slug) {
        await qc.refetchQueries({ queryKey: ['showroom', nextSlug], type: 'active' });
      }
      onDone(result);
    } catch (x) { setError(parseDbError(x).message); } finally { setBusy(false); }
  }}>
    <div className="flex shrink-0 items-center justify-between border-b bg-background px-4 py-3 pt-[max(0.75rem,env(safe-area-inset-top))]">
      <div><p className="text-xs font-medium text-muted-foreground">SHOWROOM SETTINGS</p><h2 className="text-lg font-bold">Edit your profile</h2></div>
      <Button type="button" variant="ghost" size="icon" aria-label="Close profile editor" disabled={busy} onClick={() => onDone()}><X className="size-5" /></Button>
    </div>
    <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain"><div className="mx-auto max-w-2xl space-y-6 px-4 py-5 pb-8">
    <section className="space-y-3"><div><h3 className="font-semibold">Business photos</h3><p className="text-xs text-muted-foreground">Add a clear profile picture and a cover image for your showroom.</p></div>
      {(['avatar', 'cover'] as const).map(role => {
        const currentUrl = role === 'avatar' ? currentAvatarUrl : currentCoverUrl;
        const inputRef = role === 'avatar' ? avatarInput : coverInput;
        return <div key={role} className="flex items-center gap-4 rounded-xl border bg-card p-3">
          <span className="grid size-16 shrink-0 place-items-center overflow-hidden rounded-full border bg-secondary text-sm font-bold text-primary">
            {currentUrl ? <img src={currentUrl} alt={role === 'avatar' ? 'Current profile picture' : 'Current cover picture'} className="h-full w-full object-cover" /> : <ImagePlus className="size-6 text-muted-foreground" />}
          </span>
          <div className="min-w-0 flex-1"><p className="text-sm font-semibold">{SPECS[role].label}</p><p className="text-xs text-muted-foreground">{currentUrl ? 'Your current image' : 'No image uploaded'}</p>
            <input ref={inputRef} type="file" accept={IMAGE_ACCEPT} className="sr-only" disabled={busy || editing !== null} onChange={e => {
              const file=e.currentTarget.files?.[0]; e.currentTarget.value=''; if(!file)return;
              const invalid=validateImage(file); if(invalid){setError(invalid);return;}
              if(editingLock.current)return; editingLock.current=true; setError(''); setEditing({role,file});
            }} />
            <Button type="button" size="sm" variant="outline" className="mt-2 h-8" disabled={busy || editing !== null} onClick={() => inputRef.current?.click()}><Camera className="mr-1.5 size-3.5" />Upload / Replace</Button>
          </div>
        </div>;
      })}
    </section>
    {editing && <ImageEditor file={editing.file} aspect={SPECS[editing.role].aspect} round={SPECS[editing.role].round} outWidth={SPECS[editing.role].out} busy={busy} feedback={<>
      {progress !== null && <progress aria-label="Photo upload progress" value={progress} max={100} className="w-full accent-primary" />}
      {error && <p role="alert" className="text-sm text-destructive">{error}</p>}
    </>} onCancel={() => { editingLock.current = false; setEditing(null); setError(''); }} onConfirm={f => savePhoto(editing.role, f)} />}
    {progress !== null && <progress aria-label="Photo upload progress" value={progress} max={100} className="w-full" />}
    <section className="space-y-4 rounded-xl border p-4"><div><h3 className="font-semibold">Business details</h3><p className="text-xs text-muted-foreground">Tell customers who you are and what your business offers.</p></div>
    <div><Label htmlFor="profile-name">Showroom name</Label><Input id="profile-name" name="name" defaultValue={data.store.display_name} aria-invalid={!!fieldErr['name']} />{fieldErr['name'] && <p className="text-sm text-destructive">{fieldErr['name']}</p>}</div>
    <div><Label htmlFor="profile-bio">Description</Label><textarea id="profile-bio" name="bio" defaultValue={data.store.bio ?? ''} maxLength={600} className="min-h-24 w-full rounded-md border bg-card p-3" /></div>
    </section><section className="space-y-4 rounded-xl border p-4"><div><h3 className="font-semibold">Contact information</h3><p className="text-xs text-muted-foreground">Choose how customers can reach your business.</p></div>
    <div><Label htmlFor="profile-phone">WhatsApp number</Label><InternationalPhoneInput id="profile-phone" name="phone" value={phone ?? data.seller.whatsapp_e164 ?? ''} onChange={setPhone} countryCode={loc.country} aria-invalid={!!fieldErr['phone']} />{fieldErr['phone'] && <p className="text-sm text-destructive">{fieldErr['phone']}</p>}</div>
    <div><Label htmlFor="profile-call-phone">Call contact (optional)</Label><InternationalPhoneInput id="profile-call-phone" name="callPhone" value={callPhone ?? data.seller.call_phone_e164 ?? ""} onChange={setCallPhone} countryCode={loc.country} aria-invalid={!!fieldErr["callPhone"]} />{fieldErr["callPhone"] && <p className="text-sm text-destructive">{fieldErr["callPhone"]}</p>}<p className="mt-1 text-xs text-muted-foreground">Leave empty to use the WhatsApp number for calls.</p></div>
    </section><section className="space-y-4 rounded-xl border p-4"><div><h3 className="font-semibold">Online presence</h3><p className="text-xs text-muted-foreground">Add your website and one social media profile.</p></div>
    <div><Label htmlFor="profile-website-url">Website URL</Label><Input id="profile-website-url" name="websiteUrl" type="text" inputMode="url" maxLength={300} placeholder="https://example.com" defaultValue={data.store.website_url ?? ''} aria-invalid={!!fieldErr['websiteUrl']}/>{fieldErr['websiteUrl']&&<p className="text-sm text-destructive">{fieldErr['websiteUrl']}</p>}</div>
    <div className="space-y-2"><Label htmlFor="profile-social-platform">Add social media link</Label><select id="profile-social-platform" name="socialPlatform" defaultValue={data.store.social_platform ?? ''} className="h-10 w-full rounded-md border bg-card px-3 text-sm text-foreground" onChange={()=>{const input=document.getElementById('profile-social-url') as HTMLInputElement|null;if(input)input.value='';}}><option value="">Choose a platform</option><option value="facebook">Facebook</option><option value="instagram">Instagram</option><option value="tiktok">TikTok</option><option value="youtube">YouTube</option></select><Input id="profile-social-url" name="socialUrl" type="text" inputMode="url" maxLength={300} placeholder="Paste your profile or channel URL" defaultValue={data.store.social_url ?? ''} aria-invalid={!!fieldErr['socialUrl']}/>{fieldErr['socialUrl']&&<p className="text-sm text-destructive">{fieldErr['socialUrl']}</p>}<p className="text-xs text-muted-foreground">One social profile at a time. Changing platform replaces the previous one.</p></div>
    </section><section className="space-y-4 rounded-xl border p-4"><div><h3 className="font-semibold">Business location</h3><p className="text-xs text-muted-foreground">Set your business address and the area where customers can find you.</p></div>
    <LocationSelector value={loc} onChange={setLocation} {...(fieldErr['location'] ? { error: fieldErr['location'] } : {})} />
    <div><Label htmlFor="profile-address">Street address (optional)</Label><Input id="profile-address" name="address" defaultValue={data.store.address_line ?? ''} maxLength={200} /></div>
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
    <p className="text-xs text-muted-foreground">Business category: <span className="font-medium text-foreground">{data.seller.niche?.name ?? 'Not set'}</span> · cannot be changed here</p>
    </section>
    {error && <p role="alert" className="rounded-lg border border-destructive/30 bg-destructive/5 p-3 text-sm text-destructive">{error}</p>}
    </div></div>
    <div className="shrink-0 border-t bg-background px-4 py-3 pb-[max(0.75rem,env(safe-area-inset-bottom))]"><div className="mx-auto flex max-w-2xl items-center justify-between gap-3"><Button type="button" variant="outline" disabled={busy} onClick={() => onDone()}>Cancel</Button><Button type="submit" disabled={busy}>{busy ? 'Saving changes…' : 'Save changes'}</Button></div></div>
  </form>;
}
