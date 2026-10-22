import { useEffect, useMemo, useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { Link } from '@tanstack/react-router';
import { ArrowLeft, ArrowRight, Check, ImagePlus, Star } from 'lucide-react';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { parseDbError } from '@/lib/db-errors';
import { formatMoney } from '@/lib/format';
import { IMAGE_ACCEPT, signedUrls, uploadListingPhoto, validateImage, type MySeller, type ProductMediaRole } from '@/lib/seller';
import { applicableAttributes, attributeError, attributeValueColumns, validFamily } from '@/lib/catalogue';
import { LocationSelector, locationNames, useLocationReference, type LocationValue } from '@/components/LocationSelector';
import type { Database } from '@/integrations/supabase/types';

type Listing = Database['public']['Tables']['listings']['Row'];
const selectClass = 'h-10 w-full rounded-md border bg-card px-3 text-sm';
const STEPS = ['Category', 'Specifications', 'Details', 'Location', 'Photos', 'Preview'] as const;
const UNITS = ['', 'piece', 'set', 'pair', 'carton', 'box', 'pack', 'sqm', 'm', 'kg', 'tonne', 'litre', 'bag', 'roll', 'sheet'];

function Err({ m }: { m?: string | undefined }) { return m ? <p className="mt-1 text-sm text-destructive">{m}</p> : null; }

export function ListingWizard({ seller, listing, onSaved, onBack }: { seller: MySeller; listing: Listing | null; onSaved: (l: Listing) => void | Promise<void>; onBack: () => void }) {
  const qc = useQueryClient();
  const [step, setStep] = useState(listing ? 4 : 0);
  const [category, setCategory] = useState(listing?.category_id ?? ''); const [sub, setSub] = useState(listing?.subcategory_id ?? ''); const [family, setFamily] = useState(listing?.catalogue_family_id ?? '');
  const [title, setTitle] = useState(listing?.title ?? ''); const [description, setDescription] = useState(listing?.description ?? '');
  const [price, setPrice] = useState(listing?.amount?.toString() ?? ''); const [currency, setCurrency] = useState(listing?.currency_code ?? '');
  const [unit, setUnit] = useState(listing?.price_unit ?? ''); const [starting, setStarting] = useState(listing?.is_starting_price ?? false);
  const [location, setLocation] = useState<LocationValue>({ country: listing?.location_country ?? seller.store?.country_code ?? seller.country_code, region: (listing as any)?.location_region_id ?? seller.store?.region_id ?? seller.region_id ?? '', city: listing?.location_city_id ?? seller.store?.city_id ?? '' });
  const [address, setAddress] = useState(listing?.address_line ?? ''); const [origin, setOrigin] = useState(listing?.origin_country ?? '');
  const [values, setValues] = useState<Record<string, string>>({}); const [errs, setErrs] = useState<Record<string, string>>({});
  const [busy, setBusy] = useState(false); const [error, setError] = useState(''); const [message, setMessage] = useState(''); const [progress, setProgress] = useState<number | null>(null);
  const [role, setRole] = useState<ProductMediaRole>('gallery');
  const [isDragging, setIsDragging] = useState(false);
  const [current, setCurrent] = useState<Listing | null>(listing);
  const ref = useLocationReference();

  const { data: tax } = useQuery({ queryKey: ['studio-taxonomy', seller.id], queryFn: async () => {
    const [c, s, a, f] = await Promise.all([supabase.from('categories').select('*').eq('niche_id', seller.niche_id).eq('is_active', true).order('sort_order'), supabase.from('subcategories').select('*').eq('is_active', true).order('sort_order'), supabase.from('attribute_definitions').select('*').eq('is_active', true).order('sort_order'), supabase.from('catalogue_families').select('*').eq('is_active', true).order('sort_order')]);
    for (const r of [c, s, a, f]) if (r.error) throw r.error; return { categories: c.data ?? [], subs: s.data ?? [], attrs: a.data ?? [], families: f.data ?? [] };
  } });
  const { data: currencies = [] } = useQuery({ queryKey: ['currencies'], queryFn: async () => (await supabase.from('currencies').select('code,name').order('code')).data ?? [] });
  const { data: saved = [] } = useQuery({ queryKey: ['editor-values', current?.id], enabled: !!current, queryFn: async () => { const r = await supabase.from('listing_attribute_values').select('*').eq('listing_id', current?.id ?? ''); if (r.error) throw r.error; return r.data; } });
  useEffect(() => { if (saved.length) setValues(v => ({ ...Object.fromEntries(saved.map(s => [s.attribute_id, String(s.value_text ?? s.value_number ?? s.value_bool ?? '').split('|').join(', ')])), ...v })); }, [saved]);
  useEffect(() => { if (!currency && location.country) { const c = ref.data?.countries.find(x => x.code === location.country)?.currency_code; if (c) setCurrency(c); } }, [location.country, ref.data, currency]);
  const mediaKey = ['editor-media', current?.id];
  const { data: media = [] } = useQuery({ queryKey: mediaKey, enabled: !!current, queryFn: async () => { const r = await supabase.from('listing_media').select('id,role,position,media_id,media_assets(storage_path)').eq('listing_id', current?.id ?? '').order('position'); if (r.error) throw r.error; const urls = await signedUrls((r.data ?? []).map(m => m.media_assets?.storage_path ?? '')); return (r.data ?? []).map(m => ({ ...m, url: urls[m.media_assets?.storage_path ?? ''] })); } });

  const attrs = useMemo(() => applicableAttributes(tax?.attrs ?? [], category, sub, family), [tax, category, sub, family]);
  const families = (tax?.families ?? []).filter(f => validFamily(f, category, sub));
  const labels = Object.fromEntries(attrs.map(a => [a.key, a.label]));

  // Auto-sync dimensional family (e.g., "60 × 60" / slug "60x60") to the "size" attribute when present
  const selectedFamilyObj = families.find(f => f.id === family);
  const sizeAttr = attrs.find(a => a.key === 'size' && a.data_type === 'select');
  const familyMatchedSize = useMemo(() => {
    if (!selectedFamilyObj || !sizeAttr?.options) return null;
    const norm = selectedFamilyObj.slug.replace(/[^0-9x]/gi, '').toLowerCase();
    return sizeAttr.options.find(o => o.toLowerCase() === norm) ?? null;
  }, [selectedFamilyObj, sizeAttr]);

  useEffect(() => {
    if (sizeAttr && familyMatchedSize && values[sizeAttr.id] !== familyMatchedSize) {
      setValues(prev => ({ ...prev, [sizeAttr.id]: familyMatchedSize }));
    }
  }, [sizeAttr, familyMatchedSize, values]);

  const validate = (s: number, forPublish = false) => {
    const e: Record<string, string> = {};
    if (s >= 0) { if (!category) e['category'] = 'Choose a category.'; }
    if (s >= 1) for (const a of attrs) { const v = values[a.id] ?? ''; const bad = attributeError(a, v); if (bad) e[`attr:${a.id}`] = bad; else if (forPublish && a.is_required && !v) e[`attr:${a.id}`] = 'Required to publish.'; }
    if (s >= 2) { if (title.trim().length < 3) e['title'] = 'Enter a product name (at least 3 characters).'; if (price !== '' && (!Number.isFinite(Number(price)) || Number(price) < 0)) e['price'] = 'Enter a valid price.'; if (forPublish && price === '') e['price'] = 'A price is required to publish.'; if (!currency) e['currency'] = 'Choose a currency.'; }
    if (s >= 3) { if (!location.country) e['location'] = 'Choose a country.'; if (origin && !/^[A-Za-z]{2}$/.test(origin)) e['origin'] = 'Use a two-letter country code, e.g. CN.'; }
    setErrs(e); return Object.keys(e).length === 0;
  };
  const firstBadStep = (e: Record<string, string>) => e['category'] ? 0 : Object.keys(e).some(k => k.startsWith('attr:')) ? 1 : (e['title'] || e['price'] || e['currency']) ? 2 : 3;

  async function saveDraft(): Promise<Listing | null> {
    if (!validate(3)) { setStep(s => Math.min(s, 3)); return null; }
    setBusy(true); setError(''); setMessage('');
    try {
      const names = locationNames(ref.data, location);
      const payload = { seller_id: seller.id, title: title.trim(), description: description.trim(), category_id: category, subcategory_id: sub || null, catalogue_family_id: family || null, location_country: location.country || null, location_city_id: location.city || null, city: location.city ? null : names.city || null, state: location.city ? null : names.region || null, address_line: address.trim() || null, origin_country: origin ? origin.toUpperCase() : null, currency_code: currency, amount: price === '' ? null : Number(price), price_unit: unit || null, is_starting_price: starting, ...(current?.status === 'published' ? {} : { status: 'draft' as const }) };
      const r = current ? await supabase.from('listings').update(payload).eq('id', current.id).select().single() : await supabase.from('listings').insert({ ...payload, slug: '' }).select().single();
      if (r.error) throw r.error;
      const stale = saved.filter(v => !attrs.some(a => a.id === v.attribute_id) || !values[v.attribute_id]);
      if (stale.length) { const d = await supabase.from('listing_attribute_values').delete().in('id', stale.map(v => v.id)); if (d.error) throw d.error; }
      const rows = attrs.filter(a => values[a.id]).map(a => ({ listing_id: r.data.id, attribute_id: a.id, ...attributeValueColumns(a, values[a.id]!) }));
      if (rows.length) { const u = await supabase.from('listing_attribute_values').upsert(rows, { onConflict: 'listing_id,attribute_id' }); if (u.error) throw u.error; }
      setCurrent(r.data); await qc.invalidateQueries({ queryKey: ['editor-values', r.data.id] }); await onSaved(r.data); setMessage('Draft saved'); return r.data;
    } catch (x) { setError(parseDbError(x, labels).message); return null; } finally { setBusy(false); }
  }

  const next = async () => {
    if (!validate(step)) return;
    if (step === 3) { const l = await saveDraft(); if (!l) return; }
    setStep(s => Math.min(STEPS.length - 1, s + 1));
  };

  async function publish() {
    if (!validate(3, true)) { setStep(firstBadStep(errs)); setError('Some details need attention before publishing.'); return; }
    if (!media.some(m => m.role === 'primary')) { setStep(4); setError('Choose a primary photo before publishing.'); return; }
    const l = await saveDraft(); if (!l) return;
    setBusy(true); setError('');
    try { const r = await supabase.from('listings').update({ status: 'published' }).eq('id', l.id).select().single(); if (r.error) throw r.error; setCurrent(r.data); await onSaved(r.data); setMessage('Published — your product is live.'); }
    catch (x) { setError(parseDbError(x, labels).message); } finally { setBusy(false); }
  }

  const mediaAction = async (fn: () => PromiseLike<{ error: unknown }>[]) => {
    setBusy(true); setError('');
    try { for (const p of fn()) { const r = await p; if (r.error) throw r.error; } await qc.invalidateQueries({ queryKey: mediaKey }); }
    catch (x) { setError(parseDbError(x).message); } finally { setBusy(false); }
  };
  const makePrimary = (id: string) => {
    if (current?.status === 'published') { setError('Unpublish (save as draft) before changing the primary photo.'); return; }
    const old = media.find(m => m.role === 'primary');
    void mediaAction(() => [...(old ? [supabase.from('listing_media').update({ role: 'gallery' }).eq('id', old.id)] : []), supabase.from('listing_media').update({ role: 'primary', position: 0 }).eq('id', id)]);
  };
  const move = (i: number, d: -1 | 1) => { const a = media[i], b = media[i + d]; if (!a || !b) return; void mediaAction(() => [supabase.from('listing_media').update({ position: b.position === a.position ? a.position + d : b.position }).eq('id', a.id), supabase.from('listing_media').update({ position: a.position }).eq('id', b.id)]); };

  const upload = async (files: FileList | File[] | null) => {
    if (!files?.length || !current) return; setBusy(true); setError(''); setMessage('');
    try {
      let pos = media.length; let hasPrimary = media.some(m => m.role === 'primary');
      for (const file of Array.from(files)) {
        const bad = validateImage(file); if (bad) throw new Error(`${file.name}: ${bad}`);
        const r: ProductMediaRole = !hasPrimary && role !== 'installation' ? 'primary' : role;
        await uploadListingPhoto({ sellerId: seller.id, listingId: current.id, file, role: r, position: pos++, onProgress: setProgress });
        if (r === 'primary') hasPrimary = true;
      }
      await qc.invalidateQueries({ queryKey: mediaKey }); setMessage('Photos uploaded');
    } catch (x) { setError(parseDbError(x).message); } finally { setBusy(false); setProgress(null); }
  };

  const catName = tax?.categories.find(c => c.id === category)?.name; const subName = tax?.subs.find(s => s.id === sub)?.name; const famName = families.find(f => f.id === family)?.name;
  const primaryUrl = media.find(m => m.role === 'primary')?.url;
  const names = locationNames(ref.data, location);

  return <div className="mt-6 max-w-3xl">
    <Button variant="ghost" onClick={onBack}><ArrowLeft className="size-4" />All products</Button>
    <h2 className="my-4 text-2xl font-bold">{listing ? 'Edit product' : 'New product'}{current && <span className="ml-2 align-middle text-xs font-semibold uppercase text-muted-foreground">{current.status}</span>}</h2>
    <ol className="mb-6 flex gap-1 overflow-x-auto pb-1" aria-label="Steps">
      {STEPS.map((s, i) => <li key={s}><button type="button" disabled={i > 3 && !current} aria-current={i === step ? 'step' : undefined} onClick={() => { if (i <= step || current) setStep(i); }} className={`shrink-0 rounded-full px-3 py-1.5 text-xs font-semibold ${i === step ? 'bg-primary text-primary-foreground' : i < step ? 'bg-secondary text-foreground' : 'bg-card text-muted-foreground'} disabled:opacity-50`}>{i + 1}. {s}</button></li>)}
    </ol>

    {step === 0 && <section className="space-y-4">
      <div><Label htmlFor="w-category">Category</Label><select id="w-category" className={selectClass} value={category} aria-invalid={!!errs['category']} onChange={e => { setCategory(e.target.value); setSub(''); setFamily(''); }}><option value="">Select category</option>{tax?.categories.map(c => <option key={c.id} value={c.id}>{c.name}</option>)}</select><Err m={errs['category']} /></div>
      <div><Label htmlFor="w-sub">Subcategory</Label><select id="w-sub" className={selectClass} value={sub} disabled={!category} onChange={e => { setSub(e.target.value); setFamily(''); }}><option value="">None</option>{tax?.subs.filter(s => s.category_id === category).map(s => <option key={s.id} value={s.id}>{s.name}</option>)}</select></div>
      <div><Label htmlFor="w-family">Product family</Label><select id="w-family" className={selectClass} value={family} disabled={!category} onChange={e => setFamily(e.target.value)}><option value="">None</option>{families.map(f => <option key={f.id} value={f.id}>{f.name}</option>)}</select><p className="mt-1 text-xs text-muted-foreground">Products in the same family appear together as related products.</p></div>
    </section>}

    {step === 1 && <section className="space-y-4">
      {!attrs.length && <p className="text-sm text-muted-foreground">No specifications are defined for this selection. Continue to the next step.</p>}
      {familyMatchedSize && sizeAttr && (
        <div className="rounded-lg border border-primary/30 bg-primary/5 px-3 py-2 text-xs text-foreground">
          <span className="font-semibold text-primary">{sizeAttr.label}:</span> Locked to <span className="font-bold">{selectedFamilyObj?.name}</span> from your selected product family.
        </div>
      )}
      {attrs.filter(a => !(familyMatchedSize && sizeAttr && a.id === sizeAttr.id)).map(a => { const id = `attr:${a.id}`; const v = values[a.id] ?? ''; const set = (x: string) => setValues(s => ({ ...s, [a.id]: x }));
        return <div key={a.id}><Label htmlFor={id}>{a.label}{a.unit ? ` (${a.unit})` : ''}{a.is_required && <span className="text-primary"> *</span>}</Label>
          {a.data_type === 'select' || a.data_type === 'boolean' ? <select id={id} className={selectClass} value={v} onChange={e => set(e.target.value)} aria-invalid={!!errs[id]}><option value="">Not specified</option>{(a.data_type === 'boolean' ? [['true', 'Yes'], ['false', 'No']] : (a.options ?? []).map(o => [o, o])).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
          : a.data_type === 'multiselect' ? <div className="flex flex-wrap gap-2" role="group" aria-label={a.label}>{(a.options ?? []).map(o => { const on = v.split(/[|,]/).map(x => x.trim()).includes(o); return <button type="button" key={o} aria-pressed={on} onClick={() => { const cur = v.split(/[|,]/).map(x => x.trim()).filter(Boolean); set((on ? cur.filter(x => x !== o) : [...cur, o]).join(', ')); }} className={`rounded-full border px-3 py-1 text-sm ${on ? 'border-primary bg-primary/15 text-primary' : ''}`}>{o}</button>; })}</div>
          : <Input id={id} value={v} onChange={e => set(e.target.value)} aria-invalid={!!errs[id]} type={['number', 'decimal', 'measurement'].includes(a.data_type) ? 'number' : a.data_type === 'date' ? 'date' : 'text'} step={a.data_type === 'number' ? '1' : 'any'} {...(a.min_value != null ? { min: a.min_value } : {})} {...(a.max_value != null ? { max: a.max_value } : {})} />}
          {a.help_text && <p className="mt-1 text-xs text-muted-foreground">{a.help_text}</p>}<Err m={errs[id]} /></div>; })}
    </section>}

    {step === 2 && <section className="space-y-4">
      <div><Label htmlFor="w-title">Product name</Label><Input id="w-title" value={title} maxLength={140} onChange={e => setTitle(e.target.value)} aria-invalid={!!errs['title']} /><Err m={errs['title']} /></div>
      <div><Label htmlFor="w-desc">Description</Label><textarea id="w-desc" value={description} maxLength={5000} onChange={e => setDescription(e.target.value)} className="min-h-28 w-full rounded-md border bg-card p-3" /></div>
      <div className="grid gap-3 sm:grid-cols-3">
        <div><Label htmlFor="w-price">Price</Label><Input id="w-price" type="number" min={0} step="any" inputMode="decimal" value={price} onChange={e => setPrice(e.target.value)} aria-invalid={!!errs['price']} /><Err m={errs['price']} /></div>
        <div><Label htmlFor="w-currency">Currency</Label><select id="w-currency" className={selectClass} value={currency} onChange={e => setCurrency(e.target.value)} aria-invalid={!!errs['currency']}><option value="">Select</option>{currencies.map(c => <option key={c.code} value={c.code}>{c.code} · {c.name}</option>)}</select><Err m={errs['currency']} /></div>
        <div><Label htmlFor="w-unit">Unit</Label><select id="w-unit" className={selectClass} value={unit} onChange={e => setUnit(e.target.value)}>{UNITS.map(u => <option key={u} value={u}>{u ? `per ${u}` : 'No unit'}</option>)}</select></div>
      </div>
      <label className="flex items-center gap-2 text-sm"><input type="checkbox" checked={starting} onChange={e => setStarting(e.target.checked)} />Show as a starting price</label>
    </section>}

    {step === 3 && <section className="space-y-4">
      <LocationSelector value={location} onChange={setLocation} {...(errs['location'] ? { error: errs['location'] } : {})} />
      <div><Label htmlFor="w-address">Address or pickup area (optional)</Label><Input id="w-address" value={address} maxLength={200} onChange={e => setAddress(e.target.value)} /></div>
      <div><Label htmlFor="w-origin">Made in (country code, optional)</Label><Input id="w-origin" value={origin} maxLength={2} onChange={e => setOrigin(e.target.value)} placeholder="CN" aria-invalid={!!errs['origin']} /><Err m={errs['origin']} /></div>
    </section>}

    {step === 4 && current && <section>
      <p className="mb-3 text-sm text-muted-foreground">The first product photo becomes the primary image. Tap the star to change it and the arrows to reorder.</p>
      <div className="mb-5 grid grid-cols-3 gap-3 sm:grid-cols-4">{media.map((m, i) => <div key={m.id} className="rounded-md border p-1">
        {m.url ? <img src={m.url} alt={`${m.role} product photo`} loading="lazy" className="aspect-square w-full rounded object-cover" /> : <div className="grid aspect-square place-items-center bg-secondary text-xs text-muted-foreground">Legacy photo</div>}
        <p className="mt-1 text-center text-[11px] font-semibold uppercase">{m.role}</p>
        <div className="flex justify-center gap-1">
          <Button size="icon" variant="ghost" aria-label="Move earlier" disabled={busy || i === 0} onClick={() => move(i, -1)}>‹</Button>
          <Button size="icon" variant="ghost" aria-label="Make primary" disabled={busy || m.role === 'primary'} onClick={() => makePrimary(m.id)}><Star className={`size-4 ${m.role === 'primary' ? 'fill-primary text-primary' : ''}`} /></Button>
          <Button size="icon" variant="ghost" aria-label="Move later" disabled={busy || i === media.length - 1} onClick={() => move(i, 1)}>›</Button>
        </div>
        <Button size="sm" variant="ghost" className="w-full text-xs" disabled={busy} onClick={() => void mediaAction(() => [supabase.from('listing_media').delete().eq('id', m.id)])}>Remove</Button>
      </div>)}</div>
      <div className="flex flex-wrap items-end gap-3">
        <div><Label htmlFor="w-role">Upload role</Label><select id="w-role" className={selectClass} value={role} onChange={e => setRole(e.target.value as ProductMediaRole)}><option value="gallery">Product photo</option><option value="installation">Installation photo</option></select></div>
        <label className="inline-flex cursor-pointer items-center gap-2 rounded-md bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground"><ImagePlus className="size-4" />Add photos<input type="file" multiple className="sr-only" accept={IMAGE_ACCEPT} disabled={busy} onChange={e => { void upload(e.target.files); e.target.value = ''; }} /></label>
      </div>
      <div
        onDragOver={(e) => { e.preventDefault(); e.stopPropagation(); setIsDragging(true); }}
        onDragEnter={(e) => { e.preventDefault(); e.stopPropagation(); setIsDragging(true); }}
        onDragLeave={(e) => { e.preventDefault(); e.stopPropagation(); setIsDragging(false); }}
        onDrop={(e) => {
          e.preventDefault();
          e.stopPropagation();
          setIsDragging(false);
          if (e.dataTransfer?.files?.length) {
            void upload(e.dataTransfer.files);
          }
        }}
        className={`mt-4 flex flex-col items-center justify-center rounded-xl border-2 border-dashed p-6 text-center transition-colors ${
          isDragging ? 'border-primary bg-primary/10' : 'border-border/80 bg-card/60 hover:bg-secondary/20'
        }`}
      >
        <ImagePlus className="size-8 text-primary mb-2" />
        <p className="text-sm font-bold">Drag & drop product photos here, or browse files</p>
        <p className="mt-1 text-xs text-muted-foreground">
          Supports JPG, JFIF, PNG, WebP, GIF, BMP, TIFF, AVIF, HEIC (up to 10MB each)
        </p>
        <label className="mt-3 inline-flex cursor-pointer items-center gap-2 rounded-md bg-secondary px-3 py-1.5 text-xs font-semibold hover:bg-secondary/80">
          <ImagePlus className="size-3.5 text-primary" />
          Choose Photos
          <input
            type="file"
            multiple
            className="sr-only"
            accept={IMAGE_ACCEPT}
            disabled={busy}
            onChange={(e) => {
              void upload(e.target.files);
              e.target.value = '';
            }}
          />
        </label>
      </div>
      {progress !== null && <progress aria-label="Photo upload progress" value={progress} max={100} className="mt-3 w-full" />}
    </section>}

    {step === 5 && current && <section aria-label="Listing preview" className="grid gap-5 sm:grid-cols-2">
      <div className="overflow-hidden rounded-lg border bg-card">{primaryUrl ? <img src={primaryUrl} alt={title} className="aspect-square w-full object-cover" /> : <div className="grid aspect-square place-items-center text-sm text-muted-foreground">No primary photo</div>}
        <div className="p-3"><p className="font-semibold">{title}</p><p className="font-display font-bold">{price ? `${starting ? 'From ' : ''}${formatMoney(Number(price), currency)}${unit ? ` / ${unit}` : ''}` : 'Price on request'}</p><p className="text-xs text-muted-foreground">{names.city || names.region || location.country} · {seller.store?.display_name}</p></div></div>
      <dl className="space-y-1 text-sm"><div><dt className="inline text-muted-foreground">Category: </dt><dd className="inline">{[catName, subName, famName].filter(Boolean).join(' › ')}</dd></div>
        {attrs.filter(a => values[a.id]).map(a => <div key={a.id}><dt className="inline text-muted-foreground">{a.label}: </dt><dd className="inline">{values[a.id] === 'true' ? 'Yes' : values[a.id] === 'false' ? 'No' : values[a.id]}{a.unit ? ` ${a.unit}` : ''}</dd></div>)}
        <p className="pt-2 text-muted-foreground">{description}</p></dl>
    </section>}

    {error && (
      <div className="mt-5 rounded-xl border border-destructive/30 bg-destructive/10 p-4 text-xs text-destructive">
        <p className="font-semibold">{error}</p>
        {(error.includes('upgrade') || error.includes('Plan limit') || error.includes('allows')) && (
          <Button asChild size="sm" className="mt-3">
            <Link to="/subscription">Upgrade Showroom Plan</Link>
          </Button>
        )}
      </div>
    )}{message && <p role="status" className="mt-5 text-primary">{message}</p>}
    <div className="mt-8 flex flex-wrap gap-3">
      {step > 0 && <Button variant="outline" disabled={busy} onClick={() => setStep(s => s - 1)}><ArrowLeft className="size-4" />Back</Button>}
      {step < STEPS.length - 1 && <Button disabled={busy || (step === 4 && !current)} onClick={() => void next()}>{step === 3 ? (busy ? 'Saving…' : 'Save & add photos') : 'Next'}<ArrowRight className="size-4" /></Button>}
      {step >= 2 && <Button variant="secondary" disabled={busy} onClick={() => void saveDraft()}>{current?.status === 'published' ? 'Save changes' : 'Save draft'}</Button>}
      {step === 5 && current?.status !== 'published' && <Button disabled={busy} onClick={() => void publish()}><Check className="size-4" />Publish</Button>}
      {current?.status === 'published' && <Button asChild variant="outline"><Link to="/p/$slug" params={{ slug: current.slug }}>View live product</Link></Button>}
    </div>
  </div>;
}
