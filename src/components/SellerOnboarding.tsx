import { useEffect, useState } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { useQuery } from '@tanstack/react-query';
import { BriefcaseBusiness, Package, UserRound, Wrench } from 'lucide-react';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { useAuth } from '@/lib/auth';
import { normalizeInternationalPhone } from '@/lib/format';
import { InternationalPhoneInput } from '@/components/InternationalPhoneInput';
import { parseDbError } from '@/lib/db-errors';
import { ShowroomProfileEditor } from '@/components/ShowroomProfileEditor';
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
      clearOnboardingDraft(user?.id);
      setCreatedSeller({ id: r.data, slug: slugify(link || name) });
      await qc.invalidateQueries({ queryKey: ['my-seller'] });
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

  if (createdSeller) return <ShowroomProfileEditor sellerId={createdSeller.id} slug={createdSeller.slug} onDone={() => { void qc.invalidateQueries({ queryKey: ['my-seller'] }); onDone(); }} />;

  const canContinue = step === 0 ? !!identity : step === 1 ? !!mode : step === 2 ? !!niche : !busy;
  const nextStep = () => setStep((s) => Math.min(3, s + 1));

  return (
    <div className="relative -mx-4 flex min-h-[calc(100dvh-8rem)] flex-col bg-background sm:mx-0 sm:min-h-[620px] sm:rounded-2xl sm:border sm:bg-card">
      <header className="sticky top-0 z-20 border-b bg-background/95 px-4 py-4 backdrop-blur sm:rounded-t-2xl">
        <div className="mx-auto flex max-w-2xl items-center justify-between gap-3"><div><p className="text-[11px] font-semibold uppercase tracking-[0.16em] text-muted-foreground">SELLER SETUP</p><h2 className="mt-1 text-sm font-semibold">Step {step + 1} of 4</h2></div><div className="flex gap-1.5" aria-label={`Step ${step + 1} of 4`}>{[0,1,2,3].map((n)=><span key={n} className={`h-1.5 w-8 rounded-full ${n <= step ? 'bg-primary' : 'bg-muted'}`} />)}</div></div>
      </header>
      <div className="mx-auto w-full max-w-2xl flex-1 space-y-5 overflow-y-auto px-4 py-6 pb-28">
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
          <p className="text-sm text-muted-foreground">Add the details customers need to recognise you and get in touch. You can complete your photos, website and social links in the next profile setup screen.</p>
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
      <footer className="sticky bottom-0 z-20 border-t bg-background/95 px-4 py-3 pb-[max(0.75rem,env(safe-area-inset-bottom))] backdrop-blur sm:rounded-b-2xl"><div className="mx-auto flex max-w-2xl items-center justify-between gap-3"><Button type="button" variant="outline" disabled={step===0 || busy} onClick={() => setStep((s)=>Math.max(0,s-1))}>Back</Button>{step < 3 ? <Button type="button" disabled={!canContinue} onClick={nextStep}>Continue</Button> : <Button type="button" disabled={busy} onClick={() => void submit()}>{busy ? 'Creating showroom…' : 'Create showroom'}</Button>}</div>{error && <p role="alert" className="mx-auto mt-2 max-w-2xl text-sm text-destructive">{error}</p>}</footer>
    </div>
  );
}
