import { useEffect, useMemo, useRef, useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { Link } from '@tanstack/react-router';
import { ArrowLeft, ArrowRight, Check, Star } from 'lucide-react';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { parseDbError } from '@/lib/db-errors';
import { formatMoney } from '@/lib/format';
import { MAX_IMAGE_BYTES, PRODUCT_MEDIA_ACCEPT, signedUrls, uploadListingPhoto, type MySeller, type ProductMediaRole } from '@/lib/seller';
import { resolveMediaMime, resourceTypeForMime, MEDIA_LIMITS, PHOTO_FORMATS_ERROR } from '@/lib/media-policy';
import { FileDropzone } from '@/components/FileDropzone';
import { runUploadBatch, type UploadReporter } from '@/lib/upload-batch';
import { applicableAttributes, attributeError, attributeValueColumns, fetchAllPages, validFamily } from '@/lib/catalogue';
import { LocationSelector, locationNames, useLocationReference, type LocationValue } from '@/components/LocationSelector';
import type { Database } from '@/integrations/supabase/types';

type Listing = Database['public']['Tables']['listings']['Row'];
type AttributeRow = Database['public']['Tables']['attribute_definitions']['Row'];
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
  const [busy, setBusy] = useState(false); const [error, setError] = useState(''); const [message, setMessage] = useState('');
  const uploadLock = useRef(false);
  const [role, setRole] = useState<ProductMediaRole>('gallery');
  const [isDragging, setIsDragging] = useState(false);
  const [current, setCurrent] = useState<Listing | null>(listing);
  const ref = useLocationReference();

  const {
    data: tax,
    isLoading: taxLoading,
    error: taxError,
    refetch: refetchTax,
  } = useQuery({
    queryKey: ['studio-taxonomy', seller.id, seller.niche_id],
    queryFn: async () => {
      const c = await supabase
        .from('categories')
        .select('*')
        .eq('niche_id', seller.niche_id)
        .eq('is_active', true)
        .order('sort_order')
        .order('id');
      if (c.error) throw c.error;
      const categories = c.data ?? [];
      const categoryIds = categories.map(cat => cat.id);
      if (categoryIds.length === 0) {
        return { categories: [], subs: [], attrs: [] as AttributeRow[], families: [] };
      }
      const [subs, attrs, families] = await Promise.all([
        fetchAllPages((from, to) =>
          supabase
            .from('subcategories')
            .select('*')
            .in('category_id', categoryIds)
            .eq('is_active', true)
            .order('sort_order')
            .order('id')
            .range(from, to),
        ),
        fetchAllPages((from, to) =>
          supabase
            .from('attribute_definitions')
            .select('*')
            .in('category_id', categoryIds)
            .eq('is_active', true)
            .order('sort_order')
            .order('id')
            .range(from, to),
        ),
        fetchAllPages((from, to) =>
          supabase
            .from('catalogue_families')
            .select('*')
            .in('category_id', categoryIds)
            .eq('is_active', true)
            .order('sort_order')
            .order('id')
            .range(from, to),
        ),
      ]);
      return { categories, subs, attrs, families };
    },
  });

  const {
    data: categoryScopedAttrs,
    isLoading: categoryAttrsLoading,
    error: categoryAttrsError,
    refetch: refetchCategoryAttrs,
  } = useQuery({
    queryKey: ['studio-category-attributes', category],
    enabled: Boolean(category),
    queryFn: async () =>
      fetchAllPages((from, to) =>
        supabase
          .from('attribute_definitions')
          .select('*')
          .eq('category_id', category)
          .eq('is_active', true)
          .order('sort_order')
          .order('id')
          .range(from, to),
      ),
  });

  const attributePool = useMemo(() => {
    const merged = new Map<string, AttributeRow>();
    for (const a of tax?.attrs ?? []) merged.set(a.id, a);
    for (const a of categoryScopedAttrs ?? []) merged.set(a.id, a);
    return Array.from(merged.values());
  }, [tax?.attrs, categoryScopedAttrs]);

  const isTaxonomyLoading = taxLoading || (Boolean(category) && categoryAttrsLoading && !attributePool.some(a => a.category_id === category));
  const taxonomyError = taxError ?? categoryAttrsError;

  const { data: currencies = [] } = useQuery({ queryKey: ['currencies'], queryFn: async () => (await supabase.from('currencies').select('code,name').order('code')).data ?? [] });
  const { data: saved = [] } = useQuery({ queryKey: ['editor-values', current?.id], enabled: !!current, queryFn: async () => { const r = await supabase.from('listing_attribute_values').select('*').eq('listing_id', current?.id ?? ''); if (r.error) throw r.error; return r.data; } });
  useEffect(() => { if (!currency && location.country) { const c = ref.data?.countries.find(x => x.code === location.country)?.currency_code; if (c) setCurrency(c); } }, [location.country, ref.data, currency]);
  const { data: catUsage } = useQuery({
    queryKey: ['seller-category-usage', seller.id],
    queryFn: async () => {
      const { data, error } = await supabase.rpc('get_seller_category_usage' as any, { p_seller_id: seller.id });
      if (error) return null;
      return data as {
        mode: string;
        key: string;
        limit: number;
        used_count: number;
        used_category_ids: string[];
        remaining: number;
        is_at_limit: boolean;
      };
    },
  });

  const { data: subcatUsage } = useQuery({
    queryKey: ['seller-subcategory-usage', seller.id],
    queryFn: async () => {
      const { data, error } = await supabase.rpc('get_seller_subcategory_usage' as any, { p_seller_id: seller.id });
      if (error) return null;
      return data as {
        mode: string;
        key: string;
        limit: number;
        used_count: number;
        used_subcategory_ids: string[];
        remaining: number;
        is_at_limit: boolean;
      };
    },
  });

  const mediaKey = ['editor-media', current?.id];
  const { data: media = [] } = useQuery({ queryKey: mediaKey, enabled: !!current, queryFn: async () => { const r = await supabase.from('listing_media').select('id,role,position,media_id,media_assets(storage_path,resource_type,mime_type)').eq('listing_id', current?.id ?? '').order('position'); if (r.error) throw r.error; const urls = await signedUrls((r.data ?? []).map(m => (m.media_assets as any)?.storage_path ?? '')); return (r.data ?? []).map(m => ({ ...m, url: urls[(m.media_assets as any)?.storage_path ?? ''] })); } });

  const categorySubs = useMemo(() => (tax?.subs ?? []).filter(s => s.category_id === category), [tax?.subs, category]);
  const families = useMemo(() => (tax?.families ?? []).filter(f => validFamily(f, category, sub)), [tax?.families, category, sub]);
  const attrs = useMemo(() => applicableAttributes(attributePool, category, sub, family), [attributePool, category, sub, family]);
  const labels = Object.fromEntries(attrs.map(a => [a.key, a.label]));

  const categoryHasFamilySpecs = useMemo(
    () => attributePool.some(a => a.is_active && a.category_id === category && Boolean(a.family_id)),
    [attributePool, category],
  );
  const subFamiliesHaveSpecs = useMemo(
    () => families.some(f => attributePool.some(a => a.is_active && a.family_id === f.id)),
    [families, attributePool],
  );
  const categoryHasGenericSpecs = useMemo(
    () => attributePool.some(a => a.is_active && a.category_id === category && !a.family_id),
    [attributePool, category],
  );
  const requiresSubcategory = Boolean(category) && categorySubs.length > 0 && categoryHasFamilySpecs;
  const requiresFamily = Boolean(category) && families.length > 0 && (subFamiliesHaveSpecs || (categoryHasFamilySpecs && !categoryHasGenericSpecs));

  useEffect(() => {
    if (!saved.length || isTaxonomyLoading) return;
    const allowedIds = new Set(attrs.map(a => a.id));
    const hydrated = Object.fromEntries(
      saved
        .filter(s => allowedIds.size === 0 || allowedIds.has(s.attribute_id))
        .map(s => [s.attribute_id, String(s.value_text ?? s.value_number ?? s.value_bool ?? '').split('|').join(', ')]),
    );
    setValues(v => ({ ...hydrated, ...v }));
  }, [saved, attrs, isTaxonomyLoading]);

  // Keep attribute values isolated to the currently applicable specification schema when switching families or categories
  useEffect(() => {
    if (isTaxonomyLoading || !category) return;
    const allowedIds = new Set(attrs.map(a => a.id));
    setValues(prev => {
      const nextEntries = Object.entries(prev).filter(([k]) => allowedIds.has(k));
      return nextEntries.length === Object.keys(prev).length ? prev : Object.fromEntries(nextEntries);
    });
  }, [attrs, category, sub, family, isTaxonomyLoading]);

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

  const clearAttrErrors = (prevErrs: Record<string, string>, extraClear: Record<string, string> = {}) => {
    const next = Object.fromEntries(Object.entries(prevErrs).filter(([k]) => !k.startsWith('attr:')));
    return { ...next, ...extraClear };
  };

  const handleCategoryChange = (nextCategory: string) => {
    setCategory(nextCategory);
    setSub('');
    setFamily('');
    setValues({});
    setErrs(prev => clearAttrErrors(prev, { category: '', subcategory: '', family: '' }));
  };

  const handleSubcategoryChange = (nextSub: string) => {
    setSub(nextSub);
    setFamily('');
    const nextAttrs = applicableAttributes(attributePool, category, nextSub, '');
    const allowedIds = new Set(nextAttrs.map(a => a.id));
    setValues(prev => Object.fromEntries(Object.entries(prev).filter(([k]) => allowedIds.has(k))));
    setErrs(prev => clearAttrErrors(prev, { subcategory: '', family: '' }));
  };

  const handleFamilyChange = (nextFamily: string) => {
    setFamily(nextFamily);
    const nextAttrs = applicableAttributes(attributePool, category, sub, nextFamily);
    const allowedIds = new Set(nextAttrs.map(a => a.id));
    setValues(prev => Object.fromEntries(Object.entries(prev).filter(([k]) => allowedIds.has(k))));
    setErrs(prev => clearAttrErrors(prev, { family: '' }));
  };

  const validate = (s: number, forPublish = false) => {
    const e: Record<string, string> = {};
    if (s >= 0) {
      if (!category) {
        e['category'] = 'Choose a category.';
      } else if (isTaxonomyLoading) {
        e['category'] = 'Please wait while category specifications load.';
      } else if (taxonomyError) {
        e['category'] = 'Specifications could not be loaded. Please retry.';
      } else if (requiresSubcategory && !sub) {
        e['subcategory'] = 'Choose a subcategory.';
      } else if (requiresFamily && !family) {
        e['family'] = 'Choose a product family so the correct specifications can load.';
      } else if (catUsage && catUsage.limit > 0) {
        const isAlreadyUsed = (catUsage.used_category_ids || []).includes(category);
        const isCurrentListingCat = listing?.category_id === category;
        if (catUsage.is_at_limit && !isAlreadyUsed && !isCurrentListingCat) {
          e['category'] = `Your plan allows up to ${catUsage.limit} distinct categories. You are currently using ${catUsage.used_count}. Upgrade your plan to post in new categories.`;
        }
      }
      if (sub && subcatUsage && subcatUsage.limit > 0) {
        const isAlreadyUsedSub = (subcatUsage.used_subcategory_ids || []).includes(sub);
        const isCurrentListingSub = listing?.subcategory_id === sub;
        if (subcatUsage.is_at_limit && !isAlreadyUsedSub && !isCurrentListingSub) {
          e['subcategory'] = `Your plan allows up to ${subcatUsage.limit} distinct subcategories. You are currently using ${subcatUsage.used_count}. Upgrade your plan to post in new subcategories.`;
        }
      }
    }
    if (s >= 1) for (const a of attrs) { const v = values[a.id] ?? ''; const bad = attributeError(a, v); if (bad) e[`attr:${a.id}`] = bad; else if (forPublish && a.is_required && !v) e[`attr:${a.id}`] = 'Required to publish.'; }
    if (s >= 2) { if (title.trim().length < 3) e['title'] = 'Enter a product name (at least 3 characters).'; if (price !== '' && (!Number.isFinite(Number(price)) || Number(price) < 0)) e['price'] = 'Enter a valid price.'; if (forPublish && price === '') e['price'] = 'A price is required to publish.'; if (!currency) e['currency'] = 'Choose a currency.'; }
    if (s >= 3) { if (!location.country) e['location'] = 'Choose a country.'; if (origin && !/^[A-Za-z]{2}$/.test(origin)) e['origin'] = 'Use a two-letter country code, e.g. CN.'; }
    setErrs(e); return Object.keys(e).length === 0;
  };
  const firstBadStep = (e: Record<string, string>) => (e['category'] || e['subcategory'] || e['family']) ? 0 : Object.keys(e).some(k => k.startsWith('attr:')) ? 1 : (e['title'] || e['price'] || e['currency']) ? 2 : 3;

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
    const targetItem = media.find(m => m.id === id);
    if ((targetItem as any)?.media_assets?.resource_type === 'video') {
      setError('A product cannot have a video as its primary image. The primary asset must be an image.');
      return;
    }
    if (current?.status === 'published') { setError('Unpublish (save as draft) before changing the primary photo.'); return; }
    const old = media.find(m => m.role === 'primary');
    void mediaAction(() => [...(old ? [supabase.from('listing_media').update({ role: 'gallery' }).eq('id', old.id)] : []), supabase.from('listing_media').update({ role: 'primary', position: 0 }).eq('id', id)]);
  };
  const move = (i: number, d: -1 | 1) => { const a = media[i], b = media[i + d]; if (!a || !b) return; void mediaAction(() => [supabase.from('listing_media').update({ position: b.position === a.position ? a.position + d : b.position }).eq('id', a.id), supabase.from('listing_media').update({ position: a.position }).eq('id', b.id)]); };

  const validateProductFile = (file: { type?: string; name?: string; size: number }): string | null => {
    const mime = resolveMediaMime(file);
    const rt = mime ? resourceTypeForMime(mime) : null;
    if (!mime || !rt) return PHOTO_FORMATS_ERROR;
    const existingImages = media.filter(m => (m as any).media_assets?.resource_type === 'image' || m.role === 'primary');
    if (rt === 'video') {
      if (existingImages.length === 0) {
        return 'A valid product image must be uploaded before adding a video. The first product asset must be an image.';
      }
      if (file.size > MEDIA_LIMITS.video.maxBytes) return 'Video must be 100 MB or smaller.';
    } else {
      if (file.size > MAX_IMAGE_BYTES) return 'Photo must be 10 MB or smaller.';
    }
    return null;
  };

  const upload = async (files: File[], report: UploadReporter) => {
    if (!files.length || !current || busy || uploadLock.current) return;
    uploadLock.current = true; setBusy(true); setError(''); setMessage('');
    try {
      let pos = media.length;
      let hasPrimary = media.some(m => m.role === 'primary');
      const existingImages = media.filter(m => (m as any).media_assets?.resource_type === 'image' || m.role === 'primary');
      let imageCount = existingImages.length;

      // Verify that if no images exist, the first file in batch MUST be an image
      const firstFile = files[0];
      const firstMime = firstFile ? resolveMediaMime(firstFile) : null;
      const firstRt = firstMime ? resourceTypeForMime(firstMime) : null;
      if (imageCount === 0 && firstRt === 'video') {
        throw new Error('A valid product image must be uploaded before adding a video. The first product asset must be an image.');
      }

      const successful = await runUploadBatch(files, async (file, onProgress) => {
        const mime = resolveMediaMime(file);
        const rt = mime ? resourceTypeForMime(mime) : null;
        if (!mime || !rt) throw new Error(PHOTO_FORMATS_ERROR);

        if (rt === 'video') {
          if (imageCount === 0) {
            throw new Error('A valid product image must be uploaded before adding a video. The first product asset must be an image.');
          }
          if (file.size > MEDIA_LIMITS.video.maxBytes) throw new Error('Video must be 100 MB or smaller.');
        } else {
          if (file.size > MAX_IMAGE_BYTES) throw new Error('Photo must be 10 MB or smaller.');
        }

        const isVideo = rt === 'video';
        const r: ProductMediaRole = isVideo
          ? (role === 'installation' ? 'installation' : 'gallery')
          : (!hasPrimary && role !== 'installation' ? 'primary' : role);

        await uploadListingPhoto({ sellerId: seller.id, listingId: current.id, file, role: r, position: pos, onProgress });
        pos++;
        if (r === 'primary') hasPrimary = true;
        if (rt === 'image') imageCount++;
      }, report, x => parseDbError(x).message);

      if (successful) {
        await qc.invalidateQueries({ predicate: q => ['editor-media', 'showroom', 'showroom-listings', 'public-feed', 'public-search', 'public-product', 'seller-subscription-state'].includes(String(q.queryKey[0])) });
        setMessage(`${successful} asset${successful === 1 ? '' : 's'} uploaded.`);
      }
    } catch (x) { setError(parseDbError(x).message); } finally { uploadLock.current = false; setBusy(false); }
  };

  const catName = tax?.categories.find(c => c.id === category)?.name; const subName = tax?.subs.find(s => s.id === sub)?.name; const famName = families.find(f => f.id === family)?.name;
  const primaryUrl = media.find(m => m.role === 'primary')?.url;
  const names = locationNames(ref.data, location);

  return <div className="mt-6 max-w-3xl">

    <div className="mb-4">
      <div className="flex items-center justify-between">
        <h1 className="font-display text-xl font-black tracking-wider uppercase text-foreground">
          {listing ? 'EDIT PRODUCT' : 'NEW PRODUCTS'}
          {current && <span className="ml-2 align-middle text-xs font-semibold uppercase text-muted-foreground">{current.status}</span>}
        </h1>
        {onBack && (
          <Button variant="ghost" size="sm" disabled={busy} onClick={onBack} className="text-xs text-muted-foreground hover:text-foreground">
            Cancel
          </Button>
        )}
      </div>
      <p className="mt-1 text-sm font-semibold text-primary">
        Step {step + 1} of {STEPS.length}: {STEPS[step]}
      </p>
    </div>
    <ol className="mb-6 flex gap-1 overflow-x-auto pb-1" aria-label="Steps">
      {STEPS.map((s, i) => <li key={s}><button type="button" disabled={busy || isTaxonomyLoading || (i > 3 && !current)} aria-current={i === step ? 'step' : undefined} onClick={() => { if (i <= step) { setStep(i); } else if (current && validate(Math.min(i - 1, 3))) { setStep(i); } }} className={`shrink-0 rounded-full px-3 py-1.5 text-xs font-semibold ${i === step ? 'bg-primary text-primary-foreground' : i < step ? 'bg-secondary text-foreground' : 'bg-card text-muted-foreground'} disabled:opacity-50`}>{i + 1}. {s}</button></li>)}
    </ol>

    {taxonomyError && (
      <div role="alert" className="mb-4 rounded-xl border border-destructive/30 bg-destructive/10 p-4 text-xs text-destructive">
        <p className="font-semibold">Product taxonomy or specifications could not load.</p>
        <Button type="button" size="sm" variant="outline" className="mt-2" onClick={() => { void refetchTax(); if (category) void refetchCategoryAttrs(); }}>
          Retry loading specifications
        </Button>
      </div>
    )}

    {step === 0 && <section className="space-y-4">
      {catUsage && catUsage.limit > 0 && (
        <div className="flex items-center justify-between rounded-lg border border-primary/20 bg-primary/5 px-3 py-2 text-xs">
          <span className="font-semibold text-foreground">
            Category Allowance: <span className="text-primary font-bold">{catUsage.used_count}</span> of <span className="text-primary font-bold">{catUsage.limit}</span> categories used
          </span>
          <span className={`rounded px-1.5 py-0.5 text-[10px] font-bold uppercase tracking-wider ${catUsage.is_at_limit ? 'bg-amber-500/10 text-amber-600 border border-amber-500/30' : 'bg-emerald-500/10 text-emerald-600 border border-emerald-500/30'}`}>
            {catUsage.is_at_limit ? 'Plan Limit Reached' : `${catUsage.remaining} remaining`}
          </span>
        </div>
      )}
      <div>
        <Label htmlFor="w-category">Category</Label>
        <select
          id="w-category"
          className={selectClass}
          value={category}
          aria-invalid={!!errs['category']}
          onChange={e => handleCategoryChange(e.target.value)}
        >
          <option value="">Select category</option>
          {tax?.categories.map(c => {
            const isUsed = Boolean(catUsage?.used_category_ids?.includes(c.id));
            const isBlocked = Boolean(catUsage?.is_at_limit && !isUsed && category !== c.id && listing?.category_id !== c.id);
            return (
              <option key={c.id} value={c.id} disabled={isBlocked}>
                {c.name}{isUsed ? ' ✓ (In Your Plan)' : isBlocked ? ' (Limit reached)' : ''}
              </option>
            );
          })}
        </select>
        <Err m={errs['category']} />
      </div>
      {subcatUsage && subcatUsage.limit > 0 && category && (
        <div className="flex items-center justify-between rounded-lg border border-primary/20 bg-primary/5 px-3 py-2 text-xs">
          <span className="font-semibold text-foreground">
            Subcategory Allowance: <span className="text-primary font-bold">{subcatUsage.used_count}</span> of <span className="text-primary font-bold">{subcatUsage.limit}</span> subcategories used
          </span>
          <span className={`rounded px-1.5 py-0.5 text-[10px] font-bold uppercase tracking-wider ${subcatUsage.is_at_limit ? 'bg-amber-500/10 text-amber-600 border border-amber-500/30' : 'bg-emerald-500/10 text-emerald-600 border border-emerald-500/30'}`}>
            {subcatUsage.is_at_limit ? 'Plan Limit Reached' : `${subcatUsage.remaining} remaining`}
          </span>
        </div>
      )}
      <div>
        <Label htmlFor="w-sub">Subcategory{requiresSubcategory && <span className="text-primary"> *</span>}</Label>
        <select
          id="w-sub"
          className={selectClass}
          value={sub}
          aria-invalid={!!errs['subcategory']}
          disabled={!category || isTaxonomyLoading}
          onChange={e => handleSubcategoryChange(e.target.value)}
        >
          <option value="">Select subcategory</option>
          {categorySubs.map(s => {
            const isUsed = Boolean(subcatUsage?.used_subcategory_ids?.includes(s.id));
            const isBlocked = Boolean(subcatUsage?.is_at_limit && !isUsed && sub !== s.id && listing?.subcategory_id !== s.id);
            return (
              <option key={s.id} value={s.id} disabled={isBlocked}>
                {s.name}{isUsed ? ' ✓ (In Your Plan)' : isBlocked ? ' (Limit reached)' : ''}
              </option>
            );
          })}
        </select>
        <Err m={errs['subcategory']} />
      </div>
      <div><Label htmlFor="w-family">Product family{requiresFamily && <span className="text-primary"> *</span>}</Label><select id="w-family" className={selectClass} value={family} aria-invalid={!!errs['family']} disabled={!category || isTaxonomyLoading || (categorySubs.length > 0 && !sub)} onChange={e => handleFamilyChange(e.target.value)}><option value="">Select product family</option>{families.map(f => <option key={f.id} value={f.id}>{f.name}</option>)}</select><Err m={errs['family']} /><p className="mt-1 text-xs text-muted-foreground">Products in the same family appear together as related products and load family-specific technical specifications.</p></div>
      {isTaxonomyLoading && category && (
        <p className="text-xs text-muted-foreground">Loading specifications for selected category…</p>
      )}
    </section>}

    {step === 1 && <section className="space-y-4">
      {isTaxonomyLoading ? (
        <p className="text-sm text-muted-foreground">Loading product specifications…</p>
      ) : !attrs.length ? (
        <p className="text-sm text-muted-foreground">No specifications are defined for this selection. Continue to the next step.</p>
      ) : (
        <>
          {(famName || subName || catName) && (
            <div className="rounded-lg border border-border bg-secondary/40 px-3 py-2 text-xs text-muted-foreground">
              Showing <span className="font-semibold text-foreground">{attrs.length}</span> technical specification{attrs.length === 1 ? '' : 's'} for <span className="font-semibold text-foreground">{[catName, subName, famName].filter(Boolean).join(' › ')}</span>
            </div>
          )}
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
        </>
      )}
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
      <div className="mb-5 grid grid-cols-3 gap-3 sm:grid-cols-4">{media.map((m: any, i) => <div key={m.id} className="rounded-md border p-1">
        {m.media_assets?.resource_type === 'video' ? (
          <video src={m.url} playsInline muted loop className="aspect-square w-full rounded object-cover" />
        ) : m.url ? (
          <img src={m.url} alt={`${m.role} product photo`} loading="lazy" className="aspect-square w-full rounded object-cover" />
        ) : (
          <div className="grid aspect-square place-items-center bg-secondary text-xs text-muted-foreground">Legacy media</div>
        )}
        <p className="mt-1 text-center text-[11px] font-semibold uppercase">{m.media_assets?.resource_type === 'video' ? 'Video' : m.role}</p>
        <div className="flex justify-center gap-1">
          <Button size="icon" variant="ghost" aria-label="Move earlier" disabled={busy || i === 0} onClick={() => move(i, -1)}>‹</Button>
          <Button size="icon" variant="ghost" aria-label="Make primary" disabled={busy || m.role === 'primary' || m.media_assets?.resource_type === 'video'} onClick={() => makePrimary(m.id)}><Star className={`size-4 ${m.role === 'primary' ? 'fill-primary text-primary' : ''}`} /></Button>
          <Button size="icon" variant="ghost" aria-label="Move later" disabled={busy || i === media.length - 1} onClick={() => move(i, 1)}>›</Button>
        </div>
        <Button size="sm" variant="ghost" className="w-full text-xs" disabled={busy} onClick={() => void mediaAction(() => [supabase.from('listing_media').delete().eq('id', m.id)])}>Remove</Button>
      </div>)}</div>
      <div className="space-y-4">
        <div className="max-w-xs"><Label htmlFor="w-role">Media role</Label><select id="w-role" disabled={busy} className={selectClass} value={role} onChange={e => setRole(e.target.value as ProductMediaRole)}><option value="gallery">Product photo / video</option><option value="installation">Installation photo / video</option></select></div>
        <FileDropzone title={role === 'installation' ? 'Drop installation media here' : 'Drop product media here'} guidance="JPG, PNG, WebP, GIF, BMP, TIFF, AVIF, HEIC · MP4, WebM up to 100MB (Photo required first)" accept={PRODUCT_MEDIA_ACCEPT} multiple disabled={busy} validate={validateProductFile} onFiles={upload} />
      </div>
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
      {step < STEPS.length - 1 && <Button disabled={busy || isTaxonomyLoading || (step === 4 && !current)} onClick={() => void next()}>{step === 3 ? (busy ? 'Saving…' : 'Save & add photos') : 'Next'}<ArrowRight className="size-4" /></Button>}
      {step >= 2 && <Button variant="secondary" disabled={busy || isTaxonomyLoading} onClick={() => void saveDraft()}>{current?.status === 'published' ? 'Save changes' : 'Save draft'}</Button>}
      {step === 5 && current?.status !== 'published' && <Button disabled={busy || isTaxonomyLoading} onClick={() => void publish()}><Check className="size-4" />Publish</Button>}
      {current?.status === 'published' && <Button asChild variant="outline"><Link to="/p/$slug" params={{ slug: current.slug }}>View live product</Link></Button>}
    </div>
  </div>;
}
