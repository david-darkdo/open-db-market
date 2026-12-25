import { useEffect, useMemo, useRef, useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { Link, useNavigate } from '@tanstack/react-router';
import { AlertCircle, ArrowLeft, ArrowRight, Check, RefreshCw, Star, Trash2 } from 'lucide-react';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { parseDbError } from '@/lib/db-errors';
import { formatMoney } from '@/lib/format';
import { MAX_IMAGE_BYTES, PRODUCT_MEDIA_ACCEPT, signedUrls, uploadListingPhoto, type MySeller, type ProductMediaRole } from '@/lib/seller';
import { fetchSellerEnrichmentProgress } from '@/lib/coins';
import { resolveMediaMime, resourceTypeForMime, MEDIA_LIMITS, PHOTO_FORMATS_ERROR } from '@/lib/media-policy';
import { consumePendingProductMediaFiles, subscribePendingProductMediaFiles } from '@/lib/pending-product-media';
import { FileDropzone } from '@/components/FileDropzone';
import { ValidationNotice } from '@/components/ValidationNotice';
import { createSafePreview, runUploadBatch, selectionKey, type UploadReporter } from '@/lib/upload-batch';
import { applicableAttributes, attributeError, attributeValueColumns, fetchAllPages, validFamily } from '@/lib/catalogue';
import { LocationSelector, locationNames, useLocationReference, type LocationValue } from '@/components/LocationSelector';
import type { Database } from '@/integrations/supabase/types';

type Listing = Omit<Database['public']['Tables']['listings']['Row'], 'search_text' | 'search_tsv'>;
type AttributeRow = Database['public']['Tables']['attribute_definitions']['Row'];
const selectClass = 'h-10 w-full rounded-md border bg-card px-3 text-sm';

export const PRODUCT_CREATION_STEPS = [
  'Select Media',
  'Select Category',
  'Select Subcategory',
  'Select Product Family',
  'Enter Product Specifications',
  'Enter Product Details and Description',
  'Enter Location and Other Required Information',
  'Review Product',
  'Publish',
] as const;

export const SINGLE_PRODUCT_MEDIA_INSTRUCTION =
  'Upload one product type at a time. You can add multiple photos and videos of that same product.';

const UNITS = ['', 'piece', 'set', 'pair', 'carton', 'box', 'pack', 'sqm', 'm', 'kg', 'tonne', 'litre', 'bag', 'roll', 'sheet'];

export type StagedProductMediaItem = {
  id: string;
  file: File;
  previewUrl: string | null;
  resourceType: 'image' | 'video';
  role: ProductMediaRole;
  uploaded: boolean;
  progress: number | null;
  error: string | null;
};

function Err({ m }: { m?: string | undefined }) {
  return m ? (
    <p role="alert" className="mt-1.5 flex items-center gap-1.5 text-xs font-medium text-amber-800 dark:text-amber-300">
      <AlertCircle className="size-3.5 shrink-0 text-primary" aria-hidden="true" />
      <span>{m}</span>
    </p>
  ) : null;
}

export function ListingWizard({
  seller,
  listing,
  onSaved,
  onBack,
}: {
  seller: MySeller;
  listing: Listing | null;
  onSaved: (l: Listing) => void | Promise<void>;
  onBack: () => void;
}) {
  const qc = useQueryClient();
  const navigate = useNavigate();
  const [step, setStep] = useState(0);
  const [category, setCategory] = useState(listing?.category_id ?? '');
  const [sub, setSub] = useState(listing?.subcategory_id ?? '');
  const [family, setFamily] = useState(listing?.catalogue_family_id ?? '');
  const [title, setTitle] = useState(listing?.title ?? '');
  const [description, setDescription] = useState(listing?.description ?? '');
  const [price, setPrice] = useState(listing?.amount?.toString() ?? '');
  const [currency, setCurrency] = useState(listing?.currency_code ?? '');
  const [unit, setUnit] = useState(listing?.price_unit ?? '');
  const [starting, setStarting] = useState(listing?.is_starting_price ?? false);
  const [location, setLocation] = useState<LocationValue>({
    country: listing?.location_country ?? seller.store?.country_code ?? seller.country_code,
    region: (listing as any)?.location_region_id ?? seller.store?.region_id ?? seller.region_id ?? '',
    city: listing?.location_city_id ?? seller.store?.city_id ?? '',
  });
  const [address, setAddress] = useState(listing?.address_line ?? '');
  const [origin, setOrigin] = useState(listing?.origin_country ?? '');
  const [values, setValues] = useState<Record<string, string>>({});
  const [errs, setErrs] = useState<Record<string, string>>({});
  const [busy, setBusy] = useState(false);
  const [busyStage, setBusyStage] = useState('');
  const [error, setError] = useState('');
  const [message, setMessage] = useState('');
  const uploadLock = useRef(false);
  const replaceInputRef = useRef<HTMLInputElement>(null);
  const [replaceTargetId, setReplaceTargetId] = useState<string | null>(null);
  const [role, setRole] = useState<ProductMediaRole>('gallery');
  const [current, setCurrent] = useState<Listing | null>(listing);
  const [stagedMedia, setStagedMedia] = useState<StagedProductMediaItem[]>([]);
  const ref = useLocationReference(location.country);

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

  const isTaxonomyLoading =
    taxLoading || (Boolean(category) && categoryAttrsLoading && !attributePool.some(a => a.category_id === category));
  const taxonomyError = taxError ?? categoryAttrsError;

  const { data: currencies = [] } = useQuery({
    queryKey: ['currencies'],
    queryFn: async () => (await supabase.from('currencies').select('code,name').order('code')).data ?? [],
  });
  const { data: saved = [] } = useQuery({
    queryKey: ['editor-values', current?.id],
    enabled: !!current,
    queryFn: async () => {
      const r = await supabase.from('listing_attribute_values').select('*').eq('listing_id', current?.id ?? '');
      if (r.error) throw r.error;
      return r.data;
    },
  });

  useEffect(() => {
    if (!currency && location.country) {
      const c = ref.data?.countries.find(x => x.code === location.country)?.currency_code;
      if (c) setCurrency(c);
    }
  }, [location.country, ref.data, currency]);

  const { data: enrichment } = useQuery({
    queryKey: ['seller-enrichment-progress', seller.id],
    queryFn: () => fetchSellerEnrichmentProgress(seller.id),
  });

  const catCounts = new Map<string, number>((enrichment?.categories ?? []).map(c => [c.category_id, c.published_count]));
  const subCounts = new Map<string, number>((enrichment?.subcategories ?? []).map(s => [s.subcategory_id, s.published_count]));
  const incompleteCats = (enrichment?.categories ?? []).filter(c => !c.is_complete);
  const subsInSelectedCat = (enrichment?.subcategories ?? []).filter(s => s.category_id === category);
  const incompleteSubsInCat = subsInSelectedCat.filter(s => !s.is_complete);
  const canUnlockNewSubInCat = subsInSelectedCat.length < 4 || incompleteSubsInCat.length === 0;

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
  const { data: media = [] } = useQuery({
    queryKey: mediaKey,
    enabled: !!current,
    queryFn: async () => {
      const r = await supabase
        .from('listing_media')
        .select('id,role,position,media_id,media_assets(storage_path,resource_type,mime_type)')
        .eq('listing_id', current?.id ?? '')
        .order('position');
      if (r.error) throw r.error;
      const urls = await signedUrls((r.data ?? []).map(m => (m.media_assets as any)?.storage_path ?? ''));
      return (r.data ?? []).map(m => ({ ...m, url: urls[(m.media_assets as any)?.storage_path ?? ''] }));
    },
  });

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
  const requiresFamily =
    Boolean(category) && families.length > 0 && (subFamiliesHaveSpecs || (categoryHasFamilySpecs && !categoryHasGenericSpecs));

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

  useEffect(() => {
    if (isTaxonomyLoading || !category) return;
    const allowedIds = new Set(attrs.map(a => a.id));
    setValues(prev => {
      const nextEntries = Object.entries(prev).filter(([k]) => allowedIds.has(k));
      return nextEntries.length === Object.keys(prev).length ? prev : Object.fromEntries(nextEntries);
    });
  }, [attrs, category, sub, family, isTaxonomyLoading]);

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

  const persistedImagesCount = useMemo(
    () => media.filter(m => (m as any).media_assets?.resource_type === 'image' || m.role === 'primary').length,
    [media],
  );
  const stagedImagesCount = useMemo(
    () => stagedMedia.filter(m => !m.uploaded && m.resourceType === 'image').length,
    [stagedMedia],
  );
  const MAX_PRODUCT_VIDEOS = 2;
  const persistedVideosCount = useMemo(
    () => media.filter(m => (m as any).media_assets?.resource_type === 'video').length,
    [media],
  );
  const stagedVideosCount = useMemo(
    () => stagedMedia.filter(m => !m.uploaded && m.resourceType === 'video').length,
    [stagedMedia],
  );
  const totalVideosCount = persistedVideosCount + stagedVideosCount;
  const totalImagesCount = persistedImagesCount + stagedImagesCount;
  const unuploadedStagedMedia = useMemo(() => stagedMedia.filter(m => !m.uploaded), [stagedMedia]);
  const totalMediaCount = media.length + unuploadedStagedMedia.length;

  const validateProductFile = (file: { type?: string; name?: string; size: number }): string | null => {
    const mime = resolveMediaMime(file);
    const rt = mime ? resourceTypeForMime(mime) : null;
    if (!mime || !rt) return PHOTO_FORMATS_ERROR;
    if (rt === 'video') {
      if (file.size > MEDIA_LIMITS.video.maxBytes) return 'Video must be 100 MB or smaller.';
    } else {
      if (file.size > MAX_IMAGE_BYTES) return 'Photo must be 10 MB or smaller.';
    }
    return null;
  };

  // Stage files when no persisted listing exists yet, or upload immediately if a persisted listing already exists
  const stageOrUploadFiles = async (files: File[], report?: UploadReporter) => {
    if (!files.length) return;
    setError('');
    setMessage('');
    setErrs(prev => ({ ...prev, media: '' }));

    if (current) {
      await uploadToPersistedListing(current, files, report);
      return;
    }

    let currentImgCount = totalImagesCount;
    const batchImages = files.filter(f => {
      const m = resolveMediaMime(f);
      return m && resourceTypeForMime(m) === 'image';
    }).length;

    if (currentImgCount + batchImages === 0) {
      const msg = 'A valid product image must be uploaded before adding a video. The first product asset must be an image.';
      setError(msg);
      if (report && files[0]) report(files[0], { state: 'error', message: msg });
      return;
    }

    const existingKeys = new Set(stagedMedia.map(p => selectionKey(p.file)));
    let hasPrimary = stagedMedia.some(p => p.role === 'primary') || media.some(m => m.role === 'primary');
    let nextVideoCount = totalVideosCount;
    const additions: StagedProductMediaItem[] = [];
    let firstRejectMessage = '';

    for (const file of files) {
      const key = selectionKey(file);
      if (existingKeys.has(key)) {
        report?.(file, { state: 'error', message: 'Duplicate selection skipped.' });
        continue;
      }
      const err = validateProductFile(file);
      if (err) {
        if (!firstRejectMessage) firstRejectMessage = err;
        report?.(file, { state: 'error', message: err });
        continue;
      }
      const mime = resolveMediaMime(file)!;
      const rt = resourceTypeForMime(mime) as 'image' | 'video';
      if (rt === 'video' && nextVideoCount >= MAX_PRODUCT_VIDEOS) {
        const msg = `Maximum ${MAX_PRODUCT_VIDEOS} videos allowed per product.`;
        if (!firstRejectMessage) firstRejectMessage = msg;
        report?.(file, { state: 'error', message: msg });
        continue;
      }
      const assignedRole: ProductMediaRole =
        rt === 'video'
          ? role === 'installation'
            ? 'installation'
            : 'gallery'
          : !hasPrimary && role !== 'installation'
            ? 'primary'
            : role;
      if (assignedRole === 'primary') hasPrimary = true;
      if (rt === 'video') nextVideoCount++;
      existingKeys.add(key);
      additions.push({
        id: `${key}-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`,
        file,
        previewUrl: createSafePreview(file),
        resourceType: rt,
        role: assignedRole,
        uploaded: false,
        progress: null,
        error: null,
      });
      report?.(file, { state: 'uploaded', message: 'Selected' });
    }

    if (firstRejectMessage) setError(firstRejectMessage);
    if (additions.length > 0) {
      setStagedMedia(prev => [...prev, ...additions]);
    }
  };

  // Consume any files selected from the bottom navigation Create (+) native picker
  useEffect(() => {
    const consume = () => {
      const incoming = consumePendingProductMediaFiles();
      if (incoming.length > 0) {
        void stageOrUploadFiles(incoming);
      }
    };
    consume();
    return subscribePendingProductMediaFiles(consume);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [current?.id]);

  const removeStagedItem = (id: string) => {
    setStagedMedia(prev => {
      const filtered = prev.filter(item => item.id !== id);
      const hasPrimary = filtered.some(item => item.role === 'primary') || media.some(m => m.role === 'primary');
      if (!hasPrimary) {
        const firstImgIdx = filtered.findIndex(item => item.resourceType === 'image');
        if (firstImgIdx >= 0) {
          return filtered.map((item, idx) => (idx === firstImgIdx ? { ...item, role: 'primary' } : item));
        }
      }
      return filtered;
    });
  };

  const makeStagedPrimary = (id: string) => {
    setStagedMedia(prev => {
      const target = prev.find(item => item.id === id);
      if (!target) return prev;
      if (target.resourceType === 'video') {
        setError('A product cannot have a video as its primary image. The primary asset must be an image.');
        return prev;
      }
      return prev.map(item => ({
        ...item,
        role: item.id === id ? 'primary' : item.role === 'primary' ? 'gallery' : item.role,
      }));
    });
  };

  const replaceStagedItem = (id: string, replacementFile: File) => {
    const bad = validateProductFile(replacementFile);
    if (bad) {
      setError(bad);
      return;
    }
    const mime = resolveMediaMime(replacementFile);
    const rt = (mime ? resourceTypeForMime(mime) : 'image') as 'image' | 'video';
    const existingItem = stagedMedia.find(item => item.id === id);
    if (rt === 'video') {
      const remainingImages =
        totalImagesCount - (existingItem && !existingItem.uploaded && existingItem.resourceType === 'image' ? 1 : 0);
      if (remainingImages <= 0) {
        setError('A valid product image must be uploaded before adding a video. The first product asset must be an image.');
        return;
      }
      const resultingVideos =
        totalVideosCount + (existingItem && !existingItem.uploaded && existingItem.resourceType === 'video' ? 0 : 1);
      if (resultingVideos > MAX_PRODUCT_VIDEOS) {
        setError(`Maximum ${MAX_PRODUCT_VIDEOS} videos allowed per product.`);
        return;
      }
    }
    setStagedMedia(prev =>
      prev.map(item =>
        item.id === id
          ? {
              ...item,
              file: replacementFile,
              previewUrl: createSafePreview(replacementFile),
              resourceType: rt,
              role: rt === 'video' && item.role === 'primary' ? 'gallery' : item.role,
              uploaded: false,
              progress: null,
              error: null,
            }
          : item,
      ),
    );
  };

  const stepForErrorKey = (key: string): number => {
    if (key === 'media') return 0;
    if (key === 'category') return 1;
    if (key === 'subcategory') return 2;
    if (key === 'family') return 3;
    if (key.startsWith('attr:')) return 4;
    if (key === 'title' || key === 'price' || key === 'currency') return 5;
    return 6;
  };

  const computeValidation = (s: number, forPublish = false): { ok: boolean; errors: Record<string, string> } => {
    const e: Record<string, string> = {};
    if (s >= 0) {
      if (totalMediaCount === 0) {
        e['media'] = 'Select at least one product photo to continue.';
      } else if (totalImagesCount === 0) {
        e['media'] = 'A valid product image must be selected. The primary product asset must be an image.';
      }
    }
    if (s >= 1) {
      if (!category) {
        e['category'] = 'Choose a category.';
      } else if (isTaxonomyLoading) {
        e['category'] = 'Please wait while category specifications load.';
      } else if (taxonomyError) {
        e['category'] = 'Specifications could not be loaded. Please retry.';
      } else if (forPublish && enrichment && !enrichment.can_activate_new_category) {
        const isAlreadyUsed = catCounts.has(category);
        const isCurrentListingCat = listing?.category_id === category;
        if (!isAlreadyUsed && !isCurrentListingCat) {
          const firstIncomplete = incompleteCats[0];
          e['category'] = firstIncomplete
            ? `Publish ${firstIncomplete.remaining_to_unlock} more qualifying item(s) in "${firstIncomplete.name}" (${firstIncomplete.published_count}/6) before publishing in another category. You can still save drafts.`
            : 'Reach 6 published items in every active category before publishing in a new category.';
        }
      }
    }
    if (s >= 2) {
      if (requiresSubcategory && !sub) {
        e['subcategory'] = 'Choose a subcategory.';
      } else if (forPublish && sub && enrichment && !canUnlockNewSubInCat) {
        const isAlreadyUsedSub = subCounts.has(sub);
        const isCurrentListingSub = listing?.subcategory_id === sub;
        if (!isAlreadyUsedSub && !isCurrentListingSub) {
          const firstIncompleteSub = incompleteSubsInCat[0];
          e['subcategory'] = firstIncompleteSub
            ? `Publish ${firstIncompleteSub.remaining_to_unlock} more item(s) in "${firstIncompleteSub.name}" (${firstIncompleteSub.published_count}/3) before publishing a 5th subcategory here.`
            : 'Reach 3 published items in each active subcategory under this category before unlocking another subcategory.';
        }
      }
    }
    if (s >= 3) {
      if (requiresFamily && !family) {
        e['family'] = 'Choose a product family so the correct specifications can load.';
      }
    }
    if (s >= 4) {
      for (const a of attrs) {
        const v = values[a.id] ?? '';
        const bad = attributeError(a, v);
        if (bad) e[`attr:${a.id}`] = bad;
        else if (forPublish && a.is_required && !v) e[`attr:${a.id}`] = `"${a.label}" is required to publish.`;
      }
    }
    if (s >= 5) {
      if (title.trim().length < 3) e['title'] = 'Enter a product name (at least 3 characters).';
      if (price !== '' && (!Number.isFinite(Number(price)) || Number(price) < 0)) e['price'] = 'Enter a valid price.';
      if (forPublish && price === '') e['price'] = 'A price is required to publish.';
      if (!currency) e['currency'] = 'Choose a currency.';
    }
    if (s >= 6) {
      if (!location.country) e['location'] = 'Choose a country.';
      if (origin && !/^[A-Za-z]{2}$/.test(origin)) e['origin'] = 'Use a two-letter country code, e.g. CN.';
    }
    return { ok: Object.keys(e).length === 0, errors: e };
  };

  const validate = (s: number, forPublish = false) => {
    const result = computeValidation(s, forPublish);
    setErrs(result.errors);
    return result.ok;
  };

  const firstBadStep = (e: Record<string, string>) => {
    const keys = Object.keys(e);
    if (!keys.length) return 6;
    return Math.min(...keys.map(stepForErrorKey));
  };

  async function uploadToPersistedListing(targetListing: Listing, files: File[], report?: UploadReporter): Promise<number> {
    if (!files.length || uploadLock.current) return 0;
    uploadLock.current = true;
    setBusy(true);
    setBusyStage('Uploading media…');
    setError('');
    try {
      const startPos = media.length;
      const hasExistingPrimary = media.some(m => m.role === 'primary');
      const existingImages = media.filter(m => (m as any).media_assets?.resource_type === 'image' || m.role === 'primary');
      const existingImageCount = existingImages.length;
      const existingVideoCount = media.filter(m => (m as any).media_assets?.resource_type === 'video').length;

      // Sort so images always upload before videos when both are selected in one batch
      const orderedFiles = [...files].sort((a, b) => {
        const rtA = resourceTypeForMime(resolveMediaMime(a) ?? '') === 'video' ? 1 : 0;
        const rtB = resourceTypeForMime(resolveMediaMime(b) ?? '') === 'video' ? 1 : 0;
        return rtA - rtB;
      });

      const firstFile = orderedFiles[0];
      const firstMime = firstFile ? resolveMediaMime(firstFile) : null;
      const firstRt = firstMime ? resourceTypeForMime(firstMime) : null;
      if (existingImageCount === 0 && firstRt === 'video') {
        throw new Error('A valid product image must be uploaded before adding a video. The first product asset must be an image.');
      }

      // Pre-assign deterministic positions and primary assignment to stay race-free under concurrency 2
      let plannedVideos = existingVideoCount;
      const plannedPrimaryIndex = !hasExistingPrimary
        ? orderedFiles.findIndex((f) => {
            const rt = resourceTypeForMime(resolveMediaMime(f) ?? '');
            const stagedMatch = stagedMedia.find(s => s.file === f);
            const desiredRole = stagedMatch?.role ?? role;
            return rt === 'image' && desiredRole !== 'installation';
          })
        : -1;
      const planByFile = new Map<File, { position: number; resolvedRole: ProductMediaRole; isVideo: boolean }>();
      for (let i = 0; i < orderedFiles.length; i++) {
        const f = orderedFiles[i]!;
        const mime = resolveMediaMime(f);
        const rt = mime ? resourceTypeForMime(mime) : null;
        if (!mime || !rt) throw new Error(PHOTO_FORMATS_ERROR);
        const isVideo = rt === 'video';
        if (isVideo) {
          plannedVideos++;
          if (plannedVideos > MAX_PRODUCT_VIDEOS) {
            throw new Error(`Maximum ${MAX_PRODUCT_VIDEOS} videos allowed per product.`);
          }
          if (f.size > MEDIA_LIMITS.video.maxBytes) throw new Error('Video must be 100 MB or smaller.');
        } else {
          if (f.size > MAX_IMAGE_BYTES) throw new Error('Photo must be 10 MB or smaller.');
        }
        const stagedMatch = stagedMedia.find(s => s.file === f);
        const desiredRole = stagedMatch?.role ?? role;
        const resolvedRole: ProductMediaRole = isVideo
          ? desiredRole === 'installation'
            ? 'installation'
            : 'gallery'
          : i === plannedPrimaryIndex
            ? 'primary'
            : desiredRole;
        planByFile.set(f, { position: startPos + i, resolvedRole, isVideo });
      }

      const batchReporter: UploadReporter = (file, status) => {
        report?.(file, status);
        const key = selectionKey(file);
        setStagedMedia(prev =>
          prev.map(item =>
            selectionKey(item.file) === key
              ? {
                  ...item,
                  progress: status.progress ?? (status.state === 'uploaded' ? 100 : item.progress),
                  uploaded: status.state === 'uploaded' ? true : item.uploaded,
                  error:
                    status.state === 'error'
                      ? status.message ?? 'Upload failed.'
                      : status.state === 'uploaded'
                        ? null
                        : item.error,
                }
              : item,
          ),
        );
      };

      const uploadSingleFile = async (file: File, onProgress: (pct: number) => void) => {
        const plan = planByFile.get(file);
        if (!plan) throw new Error(PHOTO_FORMATS_ERROR);
        const stagedMatch = stagedMedia.find(s => s.file === file);
        await uploadListingPhoto({
          sellerId: seller.id,
          listingId: targetListing.id,
          file,
          role: plan.resolvedRole,
          position: plan.position,
          onProgress: pct => {
            onProgress(pct);
            if (stagedMatch) {
              setStagedMedia(prev => prev.map(item => (item.id === stagedMatch.id ? { ...item, progress: pct } : item)));
            }
          },
        });
        if (stagedMatch) {
          setStagedMedia(prev =>
            prev.map(item => (item.id === stagedMatch.id ? { ...item, uploaded: true, progress: 100, error: null } : item)),
          );
        }
      };

      // Upload primary image first if none is persisted yet, then upload remaining assets concurrently (2x faster)
      let successful = 0;
      const mustLeadPrimary = existingImageCount === 0 && orderedFiles.length > 1;
      const leadBatch = mustLeadPrimary ? [orderedFiles[0]!] : [];
      const parallelBatch = mustLeadPrimary ? orderedFiles.slice(1) : orderedFiles;

      if (leadBatch.length > 0) {
        successful += await runUploadBatch(
          leadBatch,
          uploadSingleFile,
          batchReporter,
          x => parseDbError(x).message,
          { concurrency: 1 },
        );
        if (successful === 0) return 0;
      }

      if (parallelBatch.length > 0) {
        successful += await runUploadBatch(
          parallelBatch,
          uploadSingleFile,
          batchReporter,
          x => parseDbError(x).message,
          { concurrency: 2 },
        );
      }

      if (successful) {
        void qc.invalidateQueries({
          predicate: q =>
            [
              'editor-media',
              'showroom',
              'showroom-listings',
              'public-feed',
              'public-search',
              'public-product',
              'seller-subscription-state',
            ].includes(String(q.queryKey[0])),
        });
        setMessage(`${successful} asset${successful === 1 ? '' : 's'} uploaded.`);
      }
      return successful;
    } catch (x) {
      setError(parseDbError(x).message);
      return 0;
    } finally {
      uploadLock.current = false;
      setBusy(false);
      setBusyStage('');
    }
  }

  async function saveDraft(options: { notifyParent?: boolean } = {}): Promise<Listing | null> {
    const check = computeValidation(6);
    setErrs(check.errors);
    if (!check.ok) {
      setStep(firstBadStep(check.errors));
      setError('Complete the highlighted fields before saving your product.');
      return null;
    }
    setBusy(true);
    setBusyStage('Saving product details…');
    setError('');
    setMessage('');
    try {
      const names = locationNames(ref.data, location);
      const payload = {
        seller_id: seller.id,
        title: title.trim(),
        description: description.trim(),
        category_id: category,
        subcategory_id: sub || null,
        catalogue_family_id: family || null,
        location_country: location.country || null,
        location_city_id: location.city || null,
        city: location.city ? null : names.city || null,
        state: location.city ? null : names.region || null,
        address_line: address.trim() || null,
        origin_country: origin ? origin.toUpperCase() : null,
        currency_code: currency,
        amount: price === '' ? null : Number(price),
        price_unit: unit || null,
        is_starting_price: starting,
        ...(current?.status === 'published' ? {} : { status: 'draft' as const }),
      };
      const rows = attrs
        .filter(a => values[a.id] !== undefined && values[a.id] !== '')
        .map(a => ({ attribute_id: a.id, ...attributeValueColumns(a, values[a.id]!) }));
      const r = await supabase.rpc('save_listing_with_attributes' as any, {
        p_listing_id: current?.id ?? null,
        p_payload: payload,
        p_attributes: rows,
      } as any);
      if (r.error) throw r.error;
      const savedListing = r.data as unknown as Listing;
      if (!savedListing?.id) throw new Error('The listing save did not return the saved product.');
      setCurrent(savedListing);
      void qc.invalidateQueries({ queryKey: ['editor-values', savedListing.id] });

      // Upload any staged media that has not been uploaded yet (idempotent: already uploaded files are skipped)
      const pendingFiles = stagedMedia.filter(item => !item.uploaded).map(item => item.file);
      if (pendingFiles.length > 0) {
        setBusyStage(`Uploading ${pendingFiles.length} file${pendingFiles.length === 1 ? '' : 's'}…`);
        const uploaded = await uploadToPersistedListing(r.data, pendingFiles);
        if (uploaded !== pendingFiles.length) {
          setError('Your draft is saved, but one or more media files failed to upload. Retry the failed files from the media step; successful uploads have been retained.');
          return null;
        }
      }

      if (options.notifyParent) void onSaved(r.data);
      setMessage('Draft saved');
      return r.data;
    } catch (x) {
      setError(parseDbError(x, labels).message);
      return null;
    } finally {
      setBusy(false);
      setBusyStage('');
    }
  }

  const next = async () => {
    const check = computeValidation(step);
    setErrs(check.errors);
    if (!check.ok) {
      setError('Complete the highlighted step details to continue.');
      return;
    }
    setError('');
    if (step === 6) {
      const l = await saveDraft();
      if (!l) return;
    }
    setStep(s => Math.min(PRODUCT_CREATION_STEPS.length - 1, s + 1));
  };

  async function publish() {
    const check = computeValidation(6, true);
    setErrs(check.errors);
    if (!check.ok) {
      const targetStep = firstBadStep(check.errors);
      setStep(targetStep);
      setError('Some details are missing before publishing. Check the items below.');
      return;
    }
    const l = await saveDraft();
    if (!l) return;

    setBusy(true);
    setBusyStage('Publishing to showroom…');
    setError('');
    try {
      if (!media.some(m => m.role === 'primary')) {
        const latestMedia = await supabase
          .from('listing_media')
          .select('id,role')
          .eq('listing_id', l.id)
          .eq('role', 'primary')
          .limit(1);
        if (!latestMedia.data?.length) {
          setStep(0);
          setError('Choose a primary photo before publishing.');
          return;
        }
      }

      const r = await supabase.from('listings').update({ status: 'published' }).eq('id', l.id).select().single();
      if (r.error) throw r.error;
      setCurrent(r.data);
      void onSaved(r.data);
      const storeSlug = seller.store?.slug;
      if (!storeSlug) throw new Error('Your store page is not available yet.');
      await navigate({ to: '/s/$slug', params: { slug: storeSlug }, replace: true });
    } catch (x) {
      setError(parseDbError(x, labels).message);
    } finally {
      setBusy(false);
      setBusyStage('');
    }
  }

  const mediaAction = async (fn: () => PromiseLike<{ error: unknown }>[]) => {
    setBusy(true);
    setError('');
    try {
      for (const p of fn()) {
        const r = await p;
        if (r.error) throw r.error;
      }
      await qc.invalidateQueries({ queryKey: mediaKey });
    } catch (x) {
      setError(parseDbError(x).message);
    } finally {
      setBusy(false);
    }
  };

  const makePrimary = (id: string) => {
    const targetItem = media.find(m => m.id === id);
    if ((targetItem as any)?.media_assets?.resource_type === 'video') {
      setError('A product cannot have a video as its primary image. The primary asset must be an image.');
      return;
    }
    if (current?.status === 'published') {
      setError('Unpublish (save as draft) before changing the primary photo.');
      return;
    }
    const old = media.find(m => m.role === 'primary');
    void mediaAction(() => [
      ...(old ? [supabase.from('listing_media').update({ role: 'gallery' }).eq('id', old.id)] : []),
      supabase.from('listing_media').update({ role: 'primary', position: 0 }).eq('id', id),
    ]);
  };

  const move = (i: number, d: -1 | 1) => {
    const a = media[i];
    const b = media[i + d];
    if (!a || !b) return;
    const aIsVideo = (a as any)?.media_assets?.resource_type === 'video';
    const bIsVideo = (b as any)?.media_assets?.resource_type === 'video';
    if ((i + d === 0 && aIsVideo) || (i === 0 && bIsVideo) || (b.role === 'primary' && aIsVideo) || (a.role === 'primary' && bIsVideo && d === 1)) {
      setError('A product photo must remain first before videos.');
      return;
    }
    void mediaAction(() => [
      supabase.from('listing_media').update({ position: b.position === a.position ? a.position + d : b.position }).eq('id', a.id),
      supabase.from('listing_media').update({ position: a.position }).eq('id', b.id),
    ]);
  };

  const catName = tax?.categories.find(c => c.id === category)?.name;
  const subName = tax?.subs.find(s => s.id === sub)?.name;
  const famName = families.find(f => f.id === family)?.name;
  const primaryUrl =
    media.find(m => m.role === 'primary')?.url ??
    unuploadedStagedMedia.find(m => m.role === 'primary')?.previewUrl ??
    unuploadedStagedMedia.find(m => m.resourceType === 'image')?.previewUrl;
  const names = locationNames(ref.data, location);

  return (
    <div className="max-w-3xl">
      {/* Compact step header — no decorative hero banner */}
      <div className="mb-3 flex flex-wrap items-center justify-between gap-2 border-b pb-2.5">
        <div className="flex flex-wrap items-center gap-2">
          <span className="rounded bg-primary/10 px-2 py-0.5 text-xs font-extrabold uppercase tracking-wider text-primary">
            Step {step + 1} of {PRODUCT_CREATION_STEPS.length}
          </span>
          <h1 className="font-display text-base font-extrabold tracking-tight text-foreground sm:text-lg">
            {PRODUCT_CREATION_STEPS[step]}
          </h1>
          {current && (
            <span className="rounded-full border px-2 py-0.5 text-[10px] font-semibold uppercase text-muted-foreground">
              {current.status}
            </span>
          )}
        </div>
        {onBack && (
          <Button variant="ghost" size="sm" disabled={busy} onClick={onBack} className="h-7 px-2 text-xs text-muted-foreground hover:text-foreground">
            Cancel
          </Button>
        )}
      </div>

      {/* Compact step pills */}
      <ol className="mb-4 flex gap-1 overflow-x-auto pb-1" aria-label="Product creation steps">
        {PRODUCT_CREATION_STEPS.map((s, i) => (
          <li key={s}>
            <button
              type="button"
              disabled={busy || isTaxonomyLoading}
              aria-current={i === step ? 'step' : undefined}
              onClick={() => {
                if (i <= step) {
                  setStep(i);
                } else if (validate(i - 1)) {
                  setStep(i);
                }
              }}
              className={`shrink-0 rounded-full px-2.5 py-1 text-[11px] font-semibold transition ${
                i === step
                  ? 'bg-primary text-primary-foreground'
                  : i < step
                    ? 'bg-secondary text-foreground'
                    : 'bg-card text-muted-foreground'
              } disabled:opacity-50`}
            >
              {i + 1}. {s}
            </button>
          </li>
        ))}
      </ol>

      {taxonomyError && (
        <ValidationNotice
          className="mb-4"
          title="Product taxonomy or specifications could not load."
          message="Check your network connection and retry loading the category list."
          action={{
            label: 'Retry loading specifications',
            onClick: () => {
              void refetchTax();
              if (category) void refetchCategoryAttrs();
            },
          }}
        />
      )}

      {/* STEP 1 — Select Media */}
      {step === 0 && (
        <section aria-label="Step 1: Select Media" className="space-y-4">
          <div className="rounded-xl border border-primary/25 bg-primary/5 px-3.5 py-2.5 text-xs font-semibold text-foreground">
            {SINGLE_PRODUCT_MEDIA_INSTRUCTION}
          </div>

          <div className="space-y-3">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div className="max-w-xs flex-1">
                <Label htmlFor="w-role" className="text-xs">Media role</Label>
                <select
                  id="w-role"
                  disabled={busy}
                  className={selectClass}
                  value={role}
                  onChange={e => setRole(e.target.value as ProductMediaRole)}
                >
                  <option value="gallery">Product photo / video</option>
                  <option value="installation">Installation photo / video</option>
                </select>
              </div>
              <span className="rounded-full border bg-secondary/60 px-3 py-1 text-xs font-bold text-foreground">
                {totalMediaCount} media item{totalMediaCount === 1 ? '' : 's'} selected
              </span>
            </div>

            <FileDropzone
              title={role === 'installation' ? 'Drop installation media here' : 'Drop product photos and videos here'}
              mobileTitle={role === 'installation' ? 'Tap to select installation photos or videos' : 'Tap to select product photos and videos'}
              guidance="JPG, PNG, WebP, GIF, BMP, TIFF, AVIF, HEIC · MP4, WebM, MOV up to 100MB (max 2 videos · photo required first)"
              accept={PRODUCT_MEDIA_ACCEPT}
              multiple
              disabled={busy}
              validate={validateProductFile}
              onFiles={stageOrUploadFiles}
            />
            <Err m={errs['media']} />
          </div>

          <input
            ref={replaceInputRef}
            type="file"
            accept={PRODUCT_MEDIA_ACCEPT}
            className="hidden"
            aria-label="Replace selected media file"
            onChange={e => {
              const f = e.target.files?.[0];
              e.target.value = '';
              if (f && replaceTargetId) {
                replaceStagedItem(replaceTargetId, f);
                setReplaceTargetId(null);
              }
            }}
          />

          {current && stagedMedia.some(item => !item.uploaded) && (
            <Button
              type="button"
              size="sm"
              variant="outline"
              disabled={busy}
              onClick={() => void uploadToPersistedListing(current, stagedMedia.filter(item => !item.uploaded).map(item => item.file))}
            >
              Retry failed media uploads
            </Button>
          )}

          {/* Selected / Uploaded Media Previews */}
          {(media.length > 0 || unuploadedStagedMedia.length > 0) && (
            <div className="space-y-2">
              <p className="text-xs text-muted-foreground">
                The first product photo becomes the primary image. Tap the star to set the primary image, replace, or remove individual items.
              </p>
              <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
                {media.map((m: any, i) => (
                  <div key={m.id} className="rounded-lg border bg-card p-1.5">
                    {m.media_assets?.resource_type === 'video' ? (
                      <video src={m.url} controls playsInline muted preload="metadata" className="aspect-square w-full rounded object-cover bg-black" />
                    ) : m.url ? (
                      <img src={m.url} alt={`${m.role} product photo`} loading="lazy" className="aspect-square w-full rounded object-cover" />
                    ) : (
                      <div className="grid aspect-square place-items-center bg-secondary text-xs text-muted-foreground">Media</div>
                    )}
                    <p className="mt-1 text-center text-[11px] font-semibold uppercase">
                      {m.media_assets?.resource_type === 'video' ? 'Video' : m.role}
                    </p>
                    <div className="flex justify-center gap-1">
                      <Button size="icon" variant="ghost" aria-label="Move earlier" disabled={busy || i === 0} onClick={() => move(i, -1)}>‹</Button>
                      <Button
                        size="icon"
                        variant="ghost"
                        aria-label="Make primary"
                        disabled={busy || m.role === 'primary' || m.media_assets?.resource_type === 'video'}
                        onClick={() => makePrimary(m.id)}
                      >
                        <Star className={`size-4 ${m.role === 'primary' ? 'fill-primary text-primary' : ''}`} />
                      </Button>
                      <Button size="icon" variant="ghost" aria-label="Move later" disabled={busy || i === media.length - 1} onClick={() => move(i, 1)}>›</Button>
                    </div>
                    <Button
                      size="sm"
                      variant="ghost"
                      className="w-full text-xs text-destructive hover:text-destructive"
                      disabled={busy}
                      onClick={() => void mediaAction(() => [supabase.from('listing_media').delete().eq('id', m.id)])}
                    >
                      <Trash2 className="mr-1 size-3.5" />Remove
                    </Button>
                  </div>
                ))}

                {unuploadedStagedMedia.map(item => (
                  <div key={item.id} className="rounded-lg border bg-card p-1.5">
                    {item.resourceType === 'video' && item.previewUrl ? (
                      <video src={item.previewUrl} controls playsInline muted preload="metadata" className="aspect-square w-full rounded object-cover bg-black" />
                    ) : item.previewUrl ? (
                      <img src={item.previewUrl} alt={item.file.name} className="aspect-square w-full rounded object-cover" />
                    ) : (
                      <div className="grid aspect-square place-items-center rounded bg-secondary px-2 text-center text-xs text-muted-foreground">
                        {item.file.name}
                      </div>
                    )}
                    <p className="mt-1 truncate text-center text-[11px] font-semibold uppercase">
                      {item.resourceType === 'video' ? 'Video' : item.role}
                    </p>
                    {item.error && <p role="alert" className="px-1 text-center text-[10px] font-medium text-amber-800 dark:text-amber-300">{item.error}</p>}
                    <div className="mt-1 flex items-center justify-center gap-1">
                      <Button
                        type="button"
                        size="icon"
                        variant="ghost"
                        aria-label="Make primary"
                        disabled={busy || item.role === 'primary' || item.resourceType === 'video'}
                        onClick={() => makeStagedPrimary(item.id)}
                      >
                        <Star className={`size-4 ${item.role === 'primary' ? 'fill-primary text-primary' : ''}`} />
                      </Button>
                      <Button
                        type="button"
                        size="sm"
                        variant="ghost"
                        className="h-7 px-2 text-xs"
                        disabled={busy}
                        onClick={() => {
                          setReplaceTargetId(item.id);
                          replaceInputRef.current?.click();
                        }}
                      >
                        <RefreshCw className="mr-1 size-3" />Replace
                      </Button>
                    </div>
                    <Button
                      type="button"
                      size="sm"
                      variant="ghost"
                      className="h-7 w-full text-xs text-destructive hover:text-destructive"
                      disabled={busy}
                      onClick={() => removeStagedItem(item.id)}
                    >
                      <Trash2 className="mr-1 size-3" />Remove
                    </Button>
                  </div>
                ))}
              </div>
            </div>
          )}
        </section>
      )}

      {/* STEP 2 — Select Category */}
      {step === 1 && (
        <section aria-label="Step 2: Select Category" className="space-y-3">
          {enrichment && (
            <p className="text-xs text-muted-foreground">
              Categories: {enrichment.active_categories_count} active ·{' '}
              {enrichment.can_activate_new_category
                ? 'New category unlocked'
                : `${incompleteCats[0]?.remaining_to_unlock ?? 6} more needed in ${incompleteCats[0]?.name ?? 'active category'}`}
            </p>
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
                const count = catCounts.get(c.id) ?? 0;
                const isActive = count > 0;
                return (
                  <option key={c.id} value={c.id}>
                    {c.name}
                    {isActive ? ` (${count}/6 published)` : ''}
                  </option>
                );
              })}
            </select>
            <Err m={errs['category']} />
          </div>
          {tax?.categories && tax.categories.length > 0 && (
            <div className="grid grid-cols-1 gap-2 sm:grid-cols-2" role="group" aria-label="Category options">
              {tax.categories.map(c => {
                const count = catCounts.get(c.id) ?? 0;
                const isActive = count > 0;
                const selected = category === c.id;
                return (
                  <button
                    key={c.id}
                    type="button"
                    aria-pressed={selected}
                    onClick={() => handleCategoryChange(c.id)}
                    className={`flex items-center justify-between rounded-lg border px-3.5 py-2.5 text-left text-sm font-semibold transition ${
                      selected
                        ? 'border-primary bg-primary/10 text-primary'
                        : 'bg-card text-foreground hover:border-primary/50'
                    }`}
                  >
                    <span>{c.name}</span>
                    {isActive && <span className={`text-[10px] font-bold ${count >= 6 ? 'text-emerald-600' : 'text-amber-600'}`}>{count}/6</span>}
                  </button>
                );
              })}
            </div>
          )}
        </section>
      )}

      {/* STEP 3 — Select Subcategory */}
      {step === 2 && (
        <section aria-label="Step 3: Select Subcategory" className="space-y-3">
          {enrichment && category && (
            <p className="text-xs text-muted-foreground">
              Subcategories: {subsInSelectedCat.length} active ·{' '}
              {canUnlockNewSubInCat
                ? subsInSelectedCat.length < 4
                  ? `${4 - subsInSelectedCat.length} open slot${4 - subsInSelectedCat.length === 1 ? '' : 's'} remaining`
                  : 'Next subcategory unlocked'
                : `Reach 3 published in ${incompleteSubsInCat[0]?.name ?? 'active subcategories'}`}
            </p>
          )}
          <div>
            <Label htmlFor="w-sub">
              Subcategory{requiresSubcategory && <span className="text-primary"> *</span>}
            </Label>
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
                const count = subCounts.get(s.id) ?? 0;
                return (
                  <option key={s.id} value={s.id}>
                    {s.name}
                    {count > 0 ? ` (${count}/3 published)` : ''}
                  </option>
                );
              })}
            </select>
            <Err m={errs['subcategory']} />
          </div>
          {categorySubs.length > 0 ? (
            <div className="grid grid-cols-1 gap-2 sm:grid-cols-2" role="group" aria-label="Subcategory options">
              {categorySubs.map(s => {
                const count = subCounts.get(s.id) ?? 0;
                const selected = sub === s.id;
                return (
                  <button
                    key={s.id}
                    type="button"
                    aria-pressed={selected}
                    onClick={() => handleSubcategoryChange(s.id)}
                    className={`flex items-center justify-between rounded-lg border px-3.5 py-2.5 text-left text-sm font-semibold transition ${
                      selected
                        ? 'border-primary bg-primary/10 text-primary'
                        : 'bg-card text-foreground hover:border-primary/50'
                    }`}
                  >
                    <span>{s.name}</span>
                    {count > 0 && <span className={`text-[10px] font-bold ${count >= 3 ? 'text-emerald-600' : 'text-amber-600'}`}>{count}/3</span>}
                  </button>
                );
              })}
            </div>
          ) : (
            <p className="text-xs text-muted-foreground">No subcategories apply to this category. Continue to the next step.</p>
          )}
        </section>
      )}

      {/* STEP 4 — Select Product Family */}
      {step === 3 && (
        <section aria-label="Step 4: Select Product Family" className="space-y-3">
          <div>
            <Label htmlFor="w-family">
              Product family{requiresFamily && <span className="text-primary"> *</span>}
            </Label>
            <select
              id="w-family"
              className={selectClass}
              value={family}
              aria-invalid={!!errs['family']}
              disabled={!category || isTaxonomyLoading}
              onChange={e => handleFamilyChange(e.target.value)}
            >
              <option value="">Select product family</option>
              {families.map(f => (
                <option key={f.id} value={f.id}>
                  {f.name}
                </option>
              ))}
            </select>
            <Err m={errs['family']} />
          </div>
          {families.length > 0 ? (
            <div className="grid grid-cols-1 gap-2 sm:grid-cols-2" role="group" aria-label="Product family options">
              {families.map(f => {
                const selected = family === f.id;
                return (
                  <button
                    key={f.id}
                    type="button"
                    aria-pressed={selected}
                    onClick={() => handleFamilyChange(f.id)}
                    className={`flex items-center justify-between rounded-lg border px-3.5 py-2.5 text-left text-sm font-semibold transition ${
                      selected
                        ? 'border-primary bg-primary/10 text-primary'
                        : 'bg-card text-foreground hover:border-primary/50'
                    }`}
                  >
                    <span>{f.name}</span>
                  </button>
                );
              })}
            </div>
          ) : (
            <p className="text-xs text-muted-foreground">
              No specific product family is required for this selection. Continue to product specifications.
            </p>
          )}
        </section>
      )}

      {/* STEP 5 — Enter Product Specifications */}
      {step === 4 && (
        <section aria-label="Step 5: Enter Product Specifications" className="space-y-3">
          {isTaxonomyLoading ? (
            <p className="text-sm text-muted-foreground">Loading product specifications…</p>
          ) : !attrs.length ? (
            <p className="text-sm text-muted-foreground">
              No specifications are defined for this selection. Continue to the next step.
            </p>
          ) : (
            <>
              {familyMatchedSize && sizeAttr && (
                <div className="rounded-lg border border-primary/30 bg-primary/5 px-3 py-2 text-xs text-foreground">
                  <span className="font-semibold text-primary">{sizeAttr.label}:</span> Locked to{' '}
                  <span className="font-bold">{selectedFamilyObj?.name}</span> from your selected product family.
                </div>
              )}
              {attrs
                .filter(a => !(familyMatchedSize && sizeAttr && a.id === sizeAttr.id))
                .map(a => {
                  const id = `attr:${a.id}`;
                  const v = values[a.id] ?? '';
                  const set = (x: string) => setValues(s => ({ ...s, [a.id]: x }));
                  return (
                    <div key={a.id}>
                      <Label htmlFor={id}>
                        {a.label}
                        {a.unit ? ` (${a.unit})` : ''}
                        {a.is_required && <span className="text-primary"> *</span>}
                      </Label>
                      {a.data_type === 'select' || a.data_type === 'boolean' ? (
                        <select
                          id={id}
                          className={selectClass}
                          value={v}
                          onChange={e => set(e.target.value)}
                          aria-invalid={!!errs[id]}
                        >
                          <option value="">Not specified</option>
                          {(a.data_type === 'boolean'
                            ? [
                                ['true', 'Yes'],
                                ['false', 'No'],
                              ]
                            : (a.options ?? []).map(o => [o, o])
                          ).map(([k, l]) => (
                            <option key={k} value={k}>
                              {l}
                            </option>
                          ))}
                        </select>
                      ) : a.data_type === 'multiselect' ? (
                        <div className="flex flex-wrap gap-2" role="group" aria-label={a.label}>
                          {(a.options ?? []).map(o => {
                            const on = v
                              .split(/[|,]/)
                              .map(x => x.trim())
                              .includes(o);
                            return (
                              <button
                                type="button"
                                key={o}
                                aria-pressed={on}
                                onClick={() => {
                                  const cur = v
                                    .split(/[|,]/)
                                    .map(x => x.trim())
                                    .filter(Boolean);
                                  set((on ? cur.filter(x => x !== o) : [...cur, o]).join(', '));
                                }}
                                className={`rounded-full border px-3 py-1 text-sm ${
                                  on ? 'border-primary bg-primary/15 text-primary' : ''
                                }`}
                              >
                                {o}
                              </button>
                            );
                          })}
                        </div>
                      ) : (
                        <Input
                          id={id}
                          value={v}
                          onChange={e => set(e.target.value)}
                          aria-invalid={!!errs[id]}
                          type={
                            ['number', 'decimal', 'measurement'].includes(a.data_type)
                              ? 'number'
                              : a.data_type === 'date'
                                ? 'date'
                                : 'text'
                          }
                          step={a.data_type === 'number' ? '1' : 'any'}
                          inputMode={['decimal', 'measurement'].includes(a.data_type) ? 'decimal' : a.data_type === 'number' ? 'numeric' : undefined}
                          {...(a.min_value != null ? { min: a.min_value } : {})}
                          {...(a.max_value != null ? { max: a.max_value } : {})}
                        />
                      )}
                      {a.help_text && <p className="mt-1 text-xs text-muted-foreground">{a.help_text}</p>}
                      <Err m={errs[id]} />
                    </div>
                  );
                })}
            </>
          )}
        </section>
      )}

      {/* STEP 6 — Enter Product Details and Description */}
      {step === 5 && (
        <section aria-label="Step 6: Enter Product Details and Description" className="space-y-4">
          <div>
            <Label htmlFor="w-title">Product name</Label>
            <Input
              id="w-title"
              value={title}
              maxLength={140}
              onChange={e => setTitle(e.target.value)}
              aria-invalid={!!errs['title']}
            />
            <Err m={errs['title']} />
          </div>
          <div>
            <Label htmlFor="w-desc">Description</Label>
            <textarea
              id="w-desc"
              value={description}
              maxLength={5000}
              onChange={e => setDescription(e.target.value)}
              className="min-h-28 w-full rounded-md border bg-card p-3"
            />
          </div>
          <div className="grid gap-3 sm:grid-cols-3">
            <div>
              <Label htmlFor="w-price">Price</Label>
              <Input
                id="w-price"
                type="number"
                min={0}
                step="any"
                inputMode="decimal"
                value={price}
                onChange={e => setPrice(e.target.value)}
                aria-invalid={!!errs['price']}
              />
              <Err m={errs['price']} />
            </div>
            <div>
              <Label htmlFor="w-currency">Currency</Label>
              <select
                id="w-currency"
                className={selectClass}
                value={currency}
                onChange={e => setCurrency(e.target.value)}
                aria-invalid={!!errs['currency']}
              >
                <option value="">Select</option>
                {currencies.map(c => (
                  <option key={c.code} value={c.code}>
                    {c.code} · {c.name}
                  </option>
                ))}
              </select>
              <Err m={errs['currency']} />
            </div>
            <div>
              <Label htmlFor="w-unit">Unit</Label>
              <select id="w-unit" className={selectClass} value={unit} onChange={e => setUnit(e.target.value)}>
                {UNITS.map(u => (
                  <option key={u} value={u}>
                    {u ? `per ${u}` : 'No unit'}
                  </option>
                ))}
              </select>
            </div>
          </div>
          <label className="flex items-center gap-2 text-sm">
            <input type="checkbox" checked={starting} onChange={e => setStarting(e.target.checked)} />
            Show as a starting price
          </label>
        </section>
      )}

      {/* STEP 7 — Enter Location and Other Required Information */}
      {step === 6 && (
        <section aria-label="Step 7: Enter Location and Other Required Information" className="space-y-4">
          <LocationSelector value={location} onChange={setLocation} {...(errs['location'] ? { error: errs['location'] } : {})} />
          <div>
            <Label htmlFor="w-address">Address or pickup area (optional)</Label>
            <Input id="w-address" value={address} maxLength={200} onChange={e => setAddress(e.target.value)} />
          </div>
          <div>
            <Label htmlFor="w-origin">Made in (country code, optional)</Label>
            <Input
              id="w-origin"
              value={origin}
              maxLength={2}
              onChange={e => setOrigin(e.target.value)}
              placeholder="CN"
              aria-invalid={!!errs['origin']}
            />
            <Err m={errs['origin']} />
          </div>
        </section>
      )}

      {/* STEP 8 — Review Product & STEP 9 — Publish */}
      {(step === 7 || step === 8) && (
        <section aria-label="Listing review" className="space-y-4">
          <div className="flex items-center justify-between gap-3">
            <h2 className="text-lg font-bold">Review your product</h2>
            <span className="text-xs text-muted-foreground">{step === 8 ? 'Ready to publish' : 'Check everything before publishing'}</span>
          </div>

          <section className="rounded-xl border bg-card p-3">
            <div className="mb-3 flex items-center justify-between gap-2">
              <h3 className="font-semibold">Product media</h3>
              <Button type="button" size="sm" variant="outline" onClick={() => setStep(0)}>Edit media</Button>
            </div>
            {media.length ? (
              <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
                {media.map((m: any) => (
                  <div key={m.id} className="overflow-hidden rounded-lg border">
                    {m.media_assets?.resource_type === 'video' ? (
                      <video src={m.url} controls playsInline className="aspect-square w-full object-cover" />
                    ) : m.url ? (
                      <img src={m.url} alt={`${m.role} product media`} className="aspect-square w-full object-cover" />
                    ) : (
                      <div className="grid aspect-square place-items-center text-xs text-muted-foreground">Media preview unavailable</div>
                    )}
                    <p className="p-1 text-center text-[11px] font-semibold uppercase">{m.role}</p>
                  </div>
                ))}
              </div>
            ) : (
              <p className="text-sm text-muted-foreground">No uploaded media is available.</p>
            )}
          </section>

          <section className="rounded-xl border bg-card p-3">
            <div className="mb-2 flex items-center justify-between gap-2">
              <h3 className="font-semibold">Category and specifications</h3>
              <Button type="button" size="sm" variant="outline" onClick={() => setStep(1)}>Edit category</Button>
            </div>
            <dl className="grid gap-2 text-sm sm:grid-cols-2">
              <div><dt className="text-xs font-semibold text-muted-foreground">Category</dt><dd>{catName || '—'}</dd></div>
              <div><dt className="text-xs font-semibold text-muted-foreground">Subcategory</dt><dd>{subName || '—'}</dd></div>
              <div><dt className="text-xs font-semibold text-muted-foreground">Product family</dt><dd>{famName || '—'}</dd></div>
            </dl>
            {attrs.filter(a => values[a.id]).length > 0 && (
              <dl className="mt-3 grid gap-2 border-t pt-3 text-sm sm:grid-cols-2">
                {attrs.filter(a => values[a.id]).map(a => (
                  <div key={a.id}>
                    <dt className="text-xs font-semibold text-muted-foreground">{a.label}</dt>
                    <dd>{values[a.id] === 'true' ? 'Yes' : values[a.id] === 'false' ? 'No' : values[a.id]}{a.unit ? ` ${a.unit}` : ''}</dd>
                  </div>
                ))}
              </dl>
            )}
            <div className="mt-3 flex flex-wrap gap-2">
              <Button type="button" size="sm" variant="outline" onClick={() => setStep(2)}>Edit subcategory</Button>
              <Button type="button" size="sm" variant="outline" onClick={() => setStep(3)}>Edit family</Button>
              <Button type="button" size="sm" variant="outline" onClick={() => setStep(4)}>Edit specifications</Button>
            </div>
          </section>

          <section className="rounded-xl border bg-card p-3">
            <div className="mb-2 flex items-center justify-between gap-2">
              <h3 className="font-semibold">Product details and price</h3>
              <Button type="button" size="sm" variant="outline" onClick={() => setStep(5)}>Edit details</Button>
            </div>
            <h4 className="font-semibold">{title || 'Untitled product'}</h4>
            {description ? <p className="mt-2 whitespace-pre-wrap text-sm text-muted-foreground">{description}</p> : <p className="mt-2 text-sm text-muted-foreground">No description provided.</p>}
            <p className="mt-3 font-display text-lg font-bold">
              {price ? `${starting ? 'From ' : ''}${formatMoney(Number(price), currency)}${unit ? ` / ${unit}` : ''}` : 'Price on request'}
            </p>
          </section>

          <section className="rounded-xl border bg-card p-3">
            <div className="mb-2 flex items-center justify-between gap-2">
              <h3 className="font-semibold">Location and other information</h3>
              <Button type="button" size="sm" variant="outline" onClick={() => setStep(6)}>Edit location</Button>
            </div>
            <dl className="grid gap-2 text-sm sm:grid-cols-2">
              <div><dt className="text-xs font-semibold text-muted-foreground">Location</dt><dd>{[names.city, names.region, location.country].filter(Boolean).join(', ') || '—'}</dd></div>
              <div><dt className="text-xs font-semibold text-muted-foreground">Pickup address / area</dt><dd>{address || 'Not provided'}</dd></div>
              <div><dt className="text-xs font-semibold text-muted-foreground">Made in</dt><dd>{origin || 'Not specified'}</dd></div>
              <div><dt className="text-xs font-semibold text-muted-foreground">Seller</dt><dd>{seller.store?.display_name || '—'}</dd></div>
            </dl>
          </section>
        </section>
      )}

      {error && (
        <ValidationNotice
          className="mt-5"
          title={Object.keys(errs).length > 0 ? 'Missing or incomplete details' : 'Notice'}
          message={error}
          items={Object.entries(errs).map(([key, msg]) => {
            const targetStep = stepForErrorKey(key);
            return {
              label: msg,
              step: targetStep,
              onJump: targetStep !== step ? () => setStep(targetStep) : undefined,
            };
          })}
          action={
            error.includes('Coin') || error.includes('ENRICHMENT') || error.includes('published items')
              ? { label: 'Open Zitro Wallet', onClick: () => void navigate({ to: '/wallet' }) }
              : undefined
          }
        />
      )}
      {message && (
        <p role="status" className="mt-5 text-sm font-semibold text-primary">
          {message}
        </p>
      )}

      <div className="mt-6 flex flex-wrap gap-3">
        {step > 0 && (
          <Button variant="outline" disabled={busy} onClick={() => setStep(s => s - 1)}>
            <ArrowLeft className="size-4" />
            Back
          </Button>
        )}
        {step < PRODUCT_CREATION_STEPS.length - 1 && (
          <Button disabled={busy || isTaxonomyLoading} onClick={() => void next()}>
            {step === 6 ? (busy ? (busyStage || 'Saving…') : 'Review Product') : step === 7 ? 'Proceed to Publish' : 'Next'}
            <ArrowRight className="size-4" />
          </Button>
        )}
        {step >= 5 && (
          <Button variant="secondary" disabled={busy || isTaxonomyLoading} onClick={() => void saveDraft({ notifyParent: true })}>
            {busy ? (busyStage || 'Saving…') : current?.status === 'published' ? 'Save changes' : 'Save draft'}
          </Button>
        )}
        {(step === 7 || step === 8) && current?.status !== 'published' && (
          <Button disabled={busy || isTaxonomyLoading} onClick={() => void publish()}>
            <Check className="size-4" />
            {busy ? (busyStage || 'Publishing…') : 'Publish Product'}
          </Button>
        )}
        {current?.status === 'published' && (
          <Button asChild variant="outline">
            <Link to="/p/$slug" params={{ slug: current.slug }}>
              View live product
            </Link>
          </Button>
        )}
      </div>
    </div>
  );
}
