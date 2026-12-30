import { useEffect, useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { BriefcaseBusiness, Camera, Gift, ImagePlus, Package, UserRound, Wrench } from 'lucide-react';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { useAuth } from '@/lib/auth';
import { normalizeInternationalPhone } from '@/lib/format';
import { InternationalPhoneInput } from '@/components/InternationalPhoneInput';
import { parseDbError } from '@/lib/db-errors';
import { ImageEditor } from '@/components/ImageEditor';
import { uploadMedia, validateImage, IMAGE_ACCEPT } from '@/lib/seller';
import { slugify } from '@/lib/seller';
import {
  LocationSelector,
  locationNames,
  useLocationReference,
  useRegionCities,
  validateLocationSelection,
  type LocationValue,
} from '@/components/LocationSelector';

type Mode = 'product' | 'service';
type SocialPlatform = 'facebook' | 'instagram' | 'tiktok' | 'youtube';
const normalizeProfileUrl = (raw: string): string | null => { const value=raw.trim(); if(!value)return null; if(value.length>300)throw new Error('URL must be 300 characters or fewer.'); const candidate=/^https?:\\/\\//i.test(value)?value:'https://'+value; let url:URL; try{url=new URL(candidate);}catch{throw new Error('Enter a valid URL.');} if(!['http:','https:'].includes(url.protocol)||!url.hostname||url.username||url.password)throw new Error('Enter a valid website URL.'); return url.toString(); };
const normalizeProfileSocial = (platform:SocialPlatform,raw:string):string => { const url=normalizeProfileUrl(raw); if(!url)throw new Error('Enter a social profile URL.'); const host=new URL(url).hostname.toLowerCase(); const domains:Record<SocialPlatform,string[]>={facebook:['facebook.com','fb.com'],instagram:['instagram.com'],tiktok:['tiktok.com'],youtube:['youtube.com','youtu.be']}; if(!domains[platform].some(d=>host===d||host.endsWith('.'+d)))throw new Error('The URL domain does not match the selected platform.'); return url; };
const PHOTO_SPECS={avatar:{label:'Profile picture',aspect:1,round:true,out:800},cover:{label:'Cover picture',aspect:3,round:false,out:1800}} as const;
const choice = (on: boolean) =>
  `flex w-full items-start gap-3 rounded-xl border p-4 text-left transition ${
    on ? 'border-primary bg-primary/10' : 'bg-card hover:border-primary/50'
  }`;

type OnboardingDraft = {
  step: number;
  identity: 'personal' | 'business' | '';
  mode: Mode | '';
  niche: string;
  name: string;
  link: string;
  phone: string;
  callPhone: string;
  bio: string;
  loc: LocationValue;
};

const DRAFT_PREFIX = 'zitromarket:onboarding-draft:';
const LEGACY_DRAFT_PREFIX = 'openmarket:onboarding-draft:';

function readOnboardingDraft(userId?: string): OnboardingDraft | null {
  if (typeof window === 'undefined') return null;
  try {
    const raw = window.localStorage.getItem(`${DRAFT_PREFIX}${userId ?? 'anon'}`) ?? window.localStorage.getItem(`${LEGACY_DRAFT_PREFIX}${userId ?? 'anon'}`);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as Partial<OnboardingDraft>;
    return {
      step: typeof parsed.step === 'number' && parsed.step >= 0 && parsed.step <= 3 ? parsed.step : 0,
      identity: parsed.identity === 'personal' || parsed.identity === 'business' ? parsed.identity : '',
      mode: parsed.mode === 'product' || parsed.mode === 'service' ? parsed.mode : '',
      niche: typeof parsed.niche === 'string' ? parsed.niche : '',
      name: typeof parsed.name === 'string' ? parsed.name : '',
      link: typeof parsed.link === 'string' ? parsed.link : '',
      phone: typeof parsed.phone === 'string' ? parsed.phone : '',
      callPhone: typeof parsed.callPhone === 'string' ? parsed.callPhone : '',
      bio: typeof parsed.bio === 'string' ? parsed.bio : '',
      loc: {
        country: typeof parsed.loc?.country === 'string' ? parsed.loc.country : '',
        region: typeof parsed.loc?.region === 'string' ? parsed.loc.region : '',
        city: typeof parsed.loc?.city === 'string' ? parsed.loc.city : '',
      },
    };
  } catch {
    return null;
  }
}

function writeOnboardingDraft(userId: string | undefined, draft: OnboardingDraft) {
  if (typeof window === 'undefined') return;
  try {
    window.localStorage.setItem(`${DRAFT_PREFIX}${userId ?? 'anon'}`, JSON.stringify(draft));
  } catch {
    // ignore storage quota errors
  }
}

function clearOnboardingDraft(userId?: string) {
  if (typeof window === 'undefined') return;
  try {
    window.localStorage.removeItem(`${DRAFT_PREFIX}${userId ?? 'anon'}`);
  } catch {
    // ignore
  }
}

/** One seller identity per account; mode and niche are locked by the database after creation. */
export function SellerOnboarding({ onDone }: { onDone: () => void }) {
  const { user } = useAuth();
  const qc = useQueryClient();
  const [createdSeller, setCreatedSeller] = useState<{ id: string; slug: string } | null>(null);
  const initialDraft = readOnboardingDraft(user?.id);
  const [step, setStep] = useState(initialDraft?.step ?? 0);
  const [identity, setIdentity] = useState<'personal' | 'business' | ''>(initialDraft?.identity ?? '');
  const [mode, setMode] = useState<Mode | ''>(initialDraft?.mode ?? '');
  const [niche, setNiche] = useState(initialDraft?.niche ?? '');
  const [name, setName] = useState(initialDraft?.name ?? '');
  const [link, setLink] = useState(initialDraft?.link ?? '');
  const [phone, setPhone] = useState(initialDraft?.phone ?? '');
  const [callPhone, setCallPhone] = useState(initialDraft?.callPhone ?? '');
  const [bio, setBio] = useState(initialDraft?.bio ?? '');
  const [loc, setLoc] = useState<LocationValue>(
    initialDraft?.loc ?? { country: '', region: '', city: '' }
  );
  const [errs, setErrs] = useState<Record<string, string>>({});
  const [error, setError] = useState('');
  const [websiteUrl,setWebsiteUrl]=useState('');
  const [socialPlatform,setSocialPlatform]=useState<SocialPlatform|''>('');
  const [socialUrl,setSocialUrl]=useState('');
  const [photoFiles,setPhotoFiles]=useState<{avatar?:File;cover?:File}>({});
  const [editingPhoto,setEditingPhoto]=useState<{role:'avatar'|'cover';file:File}|null>(null);
  const [photoInputs] = useState({avatar:{current:null as HTMLInputElement|null},cover:{current:null as HTMLInputElement|null}});
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    const saved = readOnboardingDraft(user?.id);
    if (saved) {
      setStep(saved.step);
      setIdentity(saved.identity);
      setMode(saved.mode);
      setNiche(saved.niche);
      setName(saved.name);
      setLink(saved.link);
      setPhone(saved.phone);
      setCallPhone(saved.callPhone ?? '');
      setBio(saved.bio);
      setLoc(saved.loc);
    }
  }, [user?.id]);

  useEffect(() => {
    writeOnboardingDraft(user?.id, { step, identity, mode, niche, name, link, phone, callPhone, bio, loc });
  }, [user?.id, step, identity, mode, niche, name, link, phone, callPhone, bio, loc]);

  const ref = useLocationReference(loc.country);
  const { data: regionCities = [] } = useRegionCities(loc.region);
  const { data: niches = [] as any[] } = useQuery<any[]>({
    queryKey: ['onboarding-niches', mode],
    enabled: !!mode,
    queryFn: async () =>
      (
        await (supabase as any)
          .from('niches')
          .select('id,name,description')
          .eq('mode', mode as Mode)
          .eq('is_active', true)
          .order('sort_order')
      ).data ?? [],
  });

  const submit = async () => {
    const e: Record<string, string> = {};
    const wa = normalizeInternationalPhone(phone);
    const rawCallPhone = callPhone.trim();
    const normalizedCallPhone = rawCallPhone ? normalizeInternationalPhone(rawCallPhone) : null;
    if (name.trim().length < 2) e['name'] = 'Enter a showroom name.';
    if (slugify(link || name).length < 3) e['link'] = 'Use at least 3 letters or numbers.';
    if (!wa) e['phone'] = 'Enter a valid WhatsApp number with its country calling code.';
    if (rawCallPhone && !normalizedCallPhone) e['callPhone'] = 'Enter a valid phone number with its country calling code, or leave it empty.';
    let normalizedWebsite:string|null=null; let normalizedSocial:string|null=null;
    try { normalizedWebsite=normalizeProfileUrl(websiteUrl); } catch(x) { e['websiteUrl']=x instanceof Error?x.message:'Invalid website URL.'; }
    try { if(socialUrl.trim()){ if(!socialPlatform)throw new Error('Choose a social platform.'); normalizedSocial=normalizeProfileSocial(socialPlatform,socialUrl); } } catch(x) { e['socialUrl']=x instanceof Error?x.message:'Invalid social profile URL.'; }
    const locErr = validateLocationSelection(loc, ref.data, regionCities, true);
    if (locErr) e['location'] = locErr;
    setErrs(e);
    if (Object.keys(e).length) return;

    setBusy(true);
    setError('');
    try {
      const n = locationNames(ref.data, loc, regionCities);
      const r = await (supabase as any).rpc('create_global_seller_identity', {
        p_mode: mode as Mode,
        p_niche_id: niche,
        p_identity: identity,
        p_display_name: name.trim(),
        p_slug: slugify(link || name),
        p_whatsapp: wa!,
        p_call_phone: normalizedCallPhone,
        p_city: n.city,
        p_state: n.region,
        p_country: loc.country,
        p_tagline: '',
        p_bio: bio.trim(),
        p_region_id: loc.region,
        p_city_id: loc.city,
      });
      if (r.error) throw r.error;
      if (loc.city) {
        const u = await (supabase as any)
          .from('storefronts')
          .update({ region_id: loc.region, city_id: loc.city })
          .eq('seller_id', r.data);
        if (u.error) throw u.error;
      }
      if (normalizedWebsite !== null || normalizedSocial !== null || socialPlatform) {
        const profile = await (supabase as any).rpc('update_showroom_profile', { p_seller:r.data, p_name:name.trim(), p_bio:bio.trim(), p_whatsapp:wa!, p_country:loc.country, p_call_phone:normalizedCallPhone, p_city:loc.city || null, p_region:loc.region || null, p_adapt_slug:false, p_website_url:normalizedWebsite, p_social_platform:socialUrl.trim()?socialPlatform:null, p_social_url:normalizedSocial });
        if(profile.error) throw profile.error;
      }
      for (const role of ['avatar','cover'] as const) { const file=photoFiles[role]; if(file) await uploadMedia({target:{kind:'showroom',id:r.data},file,role}); }
      clearOnboardingDraft(user?.id);
      await qc.invalidateQueries({ queryKey: ['my-seller'] });
      onDone();
    } catch (x) {
      const parsed = parseDbError(x);
      setError(parsed.message);
      if (parsed.fields['location']) {
        setErrs((prev) => ({ ...prev, location: parsed.fields['location']! }));
      }
    } finally {
      setBusy(false);
    }
  };

  if (createdSeller) return null;

  const canContinue = step === 0 ? !!identity : step === 1 ? !!mode : step === 2 ? !!niche : !busy;
  const nextStep = () => setStep((s) => Math.min(3, s + 1));

  return (
    <div className="relative -mx-0 flex h-full min-h-0 flex-col overflow-hidden bg-background sm:rounded-2xl sm:border sm:bg-card">
      <header className="shrink-0 border-b bg-background px-4 py-3 sm:rounded-t-2xl">
        <div className="mx-auto flex max-w-2xl items-center justify-between gap-3"><div><p className="text-[11px] font-semibold uppercase tracking-[0.16em] text-muted-foreground">SELLER SETUP</p><h2 className="mt-1 text-sm font-semibold">Step {step + 1} of 4</h2></div><div className="flex gap-1.5" aria-label={`Step ${step + 1} of 4`}>{[0,1,2,3].map((n)=><span key={n} className={`h-1.5 w-8 rounded-full ${n <= step ? 'bg-primary' : 'bg-muted'}`} />)}</div></div>
      </header>
      <div className="mx-auto w-full min-h-0 max-w-2xl flex-1 space-y-5 overflow-y-auto overscroll-contain px-4 py-4">
      {step === 0 && (
        <section className="space-y-3">
          <h2 className="text-2xl font-semibold tracking-tight">Choose your seller identity</h2>
          <p className="text-sm text-muted-foreground">How would you like customers to see you on Zitro Market?</p>
          <button
            type="button"
            className={choice(identity === 'personal')}
            onClick={() => setIdentity('personal')}
          >
            <UserRound className="mt-0.5 size-5 text-primary" />
            <span>
              <span className="block font-semibold">Personal</span>
              <span className="text-sm text-muted-foreground">
                Sell under your own name. No company registration needed.
              </span>
            </span>
          </button>
          <button
            type="button"
            className={choice(identity === 'business')}
            onClick={() => setIdentity('business')}
          >
            <BriefcaseBusiness className="mt-0.5 size-5 text-primary" />
            <span>
              <span className="block font-semibold">Business</span>
              <span className="text-sm text-muted-foreground">Sell as a shop, brand or company.</span>
            </span>
          </button>
        </section>
      )}
      {step === 1 && (
        <section className="space-y-3">
          <h2 className="text-2xl font-semibold tracking-tight">What are you offering?</h2>
          <p className="text-sm text-muted-foreground">Choose what customers will find on your profile.</p>
          <button
            type="button"
            className={choice(mode === 'product')}
            onClick={() => {
              setMode('product');
              setNiche('');
            }}
          >
            <Package className="mt-0.5 size-5 text-primary" />
            <span>
              <span className="block font-semibold">Products</span>
              <span className="text-sm text-muted-foreground">Sell physical products.</span>
            </span>
          </button>
          <button
            type="button"
            className={choice(mode === 'service')}
            onClick={() => {
              setMode('service');
              setNiche('');
            }}
          >
            <Wrench className="mt-0.5 size-5 text-primary" />
            <span>
              <span className="block font-semibold">Services</span>
              <span className="text-sm text-muted-foreground">Offer professional services.</span>
            </span>
          </button>
        </section>
      )}
      {step === 2 && (
        <section className="space-y-3">
          <h2 className="text-2xl font-semibold tracking-tight">{mode === 'service' ? 'What type of services do you offer?' : 'What type of products do you sell?'}</h2>
          <p className="text-sm text-muted-foreground">Choose the category that best describes what you offer.</p>
          {niches.map((n) => (
            <button
              type="button"
              key={n.id}
              className={choice(niche === n.id)}
              onClick={() => setNiche(n.id)}
            >
              <span>
                <span className="block font-semibold">{n.name}</span>
                {n.description && <span className="text-sm text-muted-foreground">{n.description}</span>}
              </span>
            </button>
          ))}
          {!niches.length && <p className="text-sm text-muted-foreground">No {mode} niches are open yet.</p>}
        </section>
      )}
      {step === 3 && (
        <section className="space-y-4">
          <h2 className="text-2xl font-semibold tracking-tight">Set up your showroom</h2>
          <p className="text-sm text-muted-foreground">Add your showroom details, photos and online presence before creating your showroom.</p>
          <div>
            <Label htmlFor="ob-name">{identity === 'business' ? 'Business name' : 'Your name'}</Label>
            <Input
              id="ob-name"
              value={name}
              onChange={(e) => setName(e.target.value)}
              aria-invalid={!!errs['name']}
            />
            {errs['name'] && <p className="text-sm text-destructive">{errs['name']}</p>}
          </div>
          <div>
            <Label htmlFor="ob-link">Showroom link</Label>
            <Input
              id="ob-link"
              value={link}
              placeholder={slugify(name) || 'my-showroom'}
              onChange={(e) => setLink(e.target.value)}
              aria-invalid={!!errs['link']}
            />
            <p className="text-xs text-muted-foreground">/s/{slugify(link || name) || '…'}</p>
            {errs['link'] && <p className="text-sm text-destructive">{errs['link']}</p>}
          </div>
          <div>
            <Label htmlFor="ob-phone">WhatsApp number</Label>
            <InternationalPhoneInput id="ob-phone" value={phone} onChange={setPhone} countryCode={loc.country} aria-invalid={!!errs['phone']} />
            {errs['phone'] && <p className="text-sm text-destructive">{errs['phone']}</p>}
          </div>
          <div>
            <Label htmlFor="ob-call-phone">Phone call number (optional)</Label>
            <InternationalPhoneInput id="ob-call-phone" value={callPhone} onChange={setCallPhone} countryCode={loc.country} aria-invalid={!!errs['callPhone']} />
            {errs['callPhone'] && <p className="text-sm text-destructive">{errs['callPhone']}</p>}
            <p className="mt-1 text-xs text-muted-foreground">Customers can call this number. Leave it empty to use your WhatsApp number for calls.</p>
          </div>
          <LocationSelector
            value={loc}
            onChange={(nextLoc) => {
              setLoc(nextLoc);
              if (errs['location']) setErrs((prev) => ({ ...prev, location: '' }));
            }}
            {...(errs['location'] ? { error: errs['location'] } : {})}
          />
          <section className="space-y-3 rounded-xl border p-3">
            <div><h3 className="font-semibold">Business photos</h3><p className="text-xs text-muted-foreground">Upload a profile picture and a cover picture for your showroom.</p></div>
            {(['avatar','cover'] as const).map(role => <div key={role} className="flex items-center gap-3 rounded-lg bg-card p-2">
              <div className={role==='avatar'?'grid size-16 shrink-0 place-items-center overflow-hidden rounded-full border bg-secondary':'grid h-16 w-24 shrink-0 place-items-center overflow-hidden rounded-md border bg-secondary'}>
                {photoFiles[role] ? <span className="text-xs font-semibold text-primary">Selected</span> : <ImagePlus className="size-6 text-muted-foreground"/>}
              </div>
              <div className="min-w-0 flex-1"><p className="text-sm font-semibold">{PHOTO_SPECS[role].label}</p><p className="text-xs text-muted-foreground">{photoFiles[role]?'Ready to upload':'No image selected'}</p>
                <input type="file" accept={IMAGE_ACCEPT} className="sr-only" id={`ob-photo-${role}`} disabled={busy||!!editingPhoto} onChange={e=>{const file=e.currentTarget.files?.[0];e.currentTarget.value='';if(!file)return;const invalid=validateImage(file);if(invalid){setError(invalid);return;}setEditingPhoto({role,file});}}/>
                <Button type="button" size="sm" variant="outline" className="mt-1 h-8" disabled={busy||!!editingPhoto} onClick={()=>document.getElementById(`ob-photo-${role}`)?.click()}><Camera className="mr-1.5 size-3.5"/>Upload / Replace</Button>
              </div>
            </div>)}
            {editingPhoto && <ImageEditor file={editingPhoto.file} aspect={PHOTO_SPECS[editingPhoto.role].aspect} round={PHOTO_SPECS[editingPhoto.role].round} outWidth={PHOTO_SPECS[editingPhoto.role].out} busy={busy} onCancel={()=>setEditingPhoto(null)} onConfirm={file=>{setPhotoFiles(prev=>({...prev,[editingPhoto.role]:file}));setEditingPhoto(null);}}/>}
          </section>
          <section className="space-y-3 rounded-xl border p-3">
            <div><h3 className="font-semibold">Online presence</h3><p className="text-xs text-muted-foreground">Add your website and one social media profile.</p></div>
            <div><Label htmlFor="ob-website">Website URL</Label><Input id="ob-website" value={websiteUrl} onChange={e=>setWebsiteUrl(e.target.value)} inputMode="url" maxLength={300} placeholder="https://example.com" aria-invalid={!!errs.websiteUrl}/>{errs.websiteUrl&&<p className="text-xs text-destructive">{errs.websiteUrl}</p>}</div>
            <div><Label htmlFor="ob-social-platform">Social media platform</Label><select id="ob-social-platform" value={socialPlatform} onChange={e=>{setSocialPlatform(e.target.value as SocialPlatform|'');setSocialUrl('');}} className="h-10 w-full rounded-md border bg-card px-3 text-sm"><option value="">Choose a platform</option><option value="facebook">Facebook</option><option value="instagram">Instagram</option><option value="tiktok">TikTok</option><option value="youtube">YouTube</option></select></div>
            <div><Label htmlFor="ob-social-url">Social profile URL</Label><Input id="ob-social-url" value={socialUrl} onChange={e=>setSocialUrl(e.target.value)} inputMode="url" maxLength={300} placeholder="Paste your profile or channel URL" aria-invalid={!!errs.socialUrl}/>{errs.socialUrl&&<p className="text-xs text-destructive">{errs.socialUrl}</p>}</div>
          </section>
          <div>
            <Label htmlFor="ob-bio">Description (optional)</Label>
            <textarea
              id="ob-bio"
              value={bio}
              maxLength={600}
              onChange={(e) => setBio(e.target.value)}
              className="min-h-20 w-full rounded-md border bg-card p-3"
            />
          </div>
          {error && (
            <p role="alert" className="text-destructive">
              {error}
            </p>
          )}
        </section>
      )}
      </div>
      <footer className="z-20 shrink-0 border-t bg-background px-4 py-3 sm:rounded-b-2xl"><div className="mx-auto flex max-w-2xl items-center justify-between gap-3"><Button type="button" variant="outline" disabled={step===0 || busy} onClick={() => setStep((s)=>Math.max(0,s-1))}>Back</Button>{step < 3 ? <Button type="button" disabled={!canContinue} onClick={nextStep}>Continue</Button> : <Button type="button" disabled={busy} onClick={() => void submit()}>{busy ? 'Creating showroom…' : 'Create showroom'}</Button>}</div>{error && <p role="alert" className="mx-auto mt-2 max-w-2xl text-sm text-destructive">{error}</p>}</footer>
    </div>
  );
}
