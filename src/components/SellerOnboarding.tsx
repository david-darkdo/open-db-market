import { useEffect, useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { Briefcase, Package, User, Wrench } from 'lucide-react';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { useAuth } from '@/lib/auth';
import { normalizeInternationalPhone } from '@/lib/format';
import { InternationalPhoneInput } from '@/components/InternationalPhoneInput';
import { parseDbError } from '@/lib/db-errors';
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

  return (
    <div className="mt-8 max-w-2xl">
      <p className="mb-4 text-xs font-semibold uppercase text-muted-foreground">Step {step + 1} of 4</p>
      {step === 0 && (
        <section className="space-y-3">
          <h2 className="text-xl font-bold">Who is selling?</h2>
          <button
            type="button"
            className={choice(identity === 'personal')}
            onClick={() => setIdentity('personal')}
          >
            <User className="mt-0.5 size-5 text-primary" />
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
            <Briefcase className="mt-0.5 size-5 text-primary" />
            <span>
              <span className="block font-semibold">Business</span>
              <span className="text-sm text-muted-foreground">Sell as a shop, brand or company.</span>
            </span>
          </button>
          <Button disabled={!identity} onClick={() => setStep(1)}>
            Continue
          </Button>
        </section>
      )}
      {step === 1 && (
        <section className="space-y-3">
          <h2 className="text-xl font-bold">What will you offer?</h2>
          <p className="text-sm text-muted-foreground">Choose one. This cannot be changed later.</p>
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
              <span className="block font-semibold">Product seller</span>
              <span className="text-sm text-muted-foreground">List physical products in a showroom.</span>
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
              <span className="block font-semibold">Service provider</span>
              <span className="text-sm text-muted-foreground">
                Offer services with a portfolio, bookings and WhatsApp.
              </span>
            </span>
          </button>
          <div className="flex gap-2">
            <Button variant="outline" onClick={() => setStep(0)}>
              Back
            </Button>
            <Button disabled={!mode} onClick={() => setStep(2)}>
              Continue
            </Button>
          </div>
        </section>
      )}
      {step === 2 && (
        <section className="space-y-3">
          <h2 className="text-xl font-bold">Choose your niche</h2>
          <p className="text-sm text-muted-foreground">Your niche is locked after opening.</p>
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
          <div className="flex gap-2">
            <Button variant="outline" onClick={() => setStep(1)}>
              Back
            </Button>
            <Button disabled={!niche} onClick={() => setStep(3)}>
              Continue
            </Button>
          </div>
        </section>
      )}
      {step === 3 && (
        <section className="space-y-4">
          <h2 className="text-xl font-bold">Your showroom profile</h2>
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
          <div className="flex gap-2">
            <Button variant="outline" onClick={() => setStep(2)}>
              Back
            </Button>
            <Button disabled={busy} onClick={() => void submit()}>
              {busy ? 'Opening…' : 'Open showroom'}
            </Button>
          </div>
        </section>
      )}
    </div>
  );
}
