import { useEffect, useMemo, useRef, useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { Link, useNavigate } from '@tanstack/react-router';
import {
  AlertCircle,
  ArrowLeft,
  ArrowRight,
  Check,
  ChevronLeft,
  ChevronRight,
  Crop,
  Maximize2,
  Pencil,
  RefreshCw,
  Star,
  Trash2,
  X,
} from 'lucide-react';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { parseDbError } from '@/lib/db-errors';
import { formatMoney } from '@/lib/format';
import {
  MAX_IMAGE_BYTES,
  PRODUCT_MEDIA_ACCEPT,
  signedUrls,
  uploadListingPhoto,
  type MySeller,
  type ProductMediaRole,
} from '@/lib/seller';
import { fetchSellerEnrichmentProgress } from '@/lib/coins';
import {
  MEDIA_LIMITS,
  PHOTO_FORMATS_ERROR,
  resolveMediaMime,
  resourceTypeForMime,
} from '@/lib/media-policy';
import { consumePendingProductMediaFiles, subscribePendingProductMediaFiles } from '@/lib/pending-product-media';
import { ImageEditor } from '@/components/ImageEditor';
import { ValidationNotice } from '@/components/ValidationNotice';
import { createSafePreview, runUploadBatch, selectionKey, type UploadReporter } from '@/lib/upload-batch';
import { applicableAttributes, attributeError, attributeValueColumns, fetchAllPages, validFamily } from '@/lib/catalogue';
import { LocationSelector, locationNames, useLocationReference, type LocationValue } from '@/components/LocationSelector';
import type { Database } from '@/integrations/supabase/types';

type Listing = Omit<Database['public']['Tables']['listings']['Row'], 'search_text' | 'search_tsv'>;
type AttributeRow = Database['public']['Tables']['attribute_definitions']['Row'];

const selectClass =
  'h-11 w-full rounded-lg border border-input bg-card px-3 text-sm text-foreground transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring disabled:opacity-60';

export const PRODUCT_CREATION_STEPS = [
  'Media',
  'Category',
  'Subcategory',
  'Specifications',
  'Details',
  'Review',
] as const;

export const SINGLE_PRODUCT_MEDIA_INSTRUCTION =
  'Upload one product type at a time. You can add multiple photos and videos of that same product.';

const UNITS = [
  '',
  'piece',
  'set',
  'pair',
  'carton',
  'box',
  'pack',
  'sqm',
  'm',
  'kg',
  'tonne',
  'litre',
  'bag',
  'roll',
  'sheet',
];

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

type CropTarget =
  | { kind: 'staged'; id: string; file: File }
  | { kind: 'persisted'; mediaRowId: string; role: ProductMediaRole; position: number; file: File };

type InspectTarget = {
  id: string;
  url: string;
  resourceType: 'image' | 'video';
  label: string;
  isPrimary: boolean;
  canCrop: boolean;
  canMakePrimary: boolean;
  onCrop?: () => void;
  onMakePrimary?: () => void;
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
  const [familyStash, setFamilyStash] = useState<Record<string, Record<string, string>>>({});
  const [familyChangeNotice, setFamilyChangeNotice] = useState('');
  const [errs, setErrs] = useState<Record<string, string>>({});
  const [busy, setBusy] = useState(false);
  const [busyStage, setBusyStage] = useState('');
  const [error, setError] = useState('');
  const [message, setMessage] = useState('');

  const uploadLock = useRef(false);
  const publishLock = useRef(false);
  const replaceInputRef = useRef<HTMLInputElement>(null);
  const [replaceTargetId, setReplaceTargetId] = useState<string | null>(null);
  const [current, setCurrent] = useState<Listing | null>(listing);
  const [stagedMedia, setStagedMedia] = useState<StagedProductMediaItem[]>([]);
  const [cropTarget, setCropTarget] = useState<CropTarget | null>(null);
  const [cropBusy, setCropBusy] = useState(false);
  const [inspectItem, setInspectItem] = useState<InspectTarget | null>(null);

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
  const attrs = useMemo(() => {
    const resolved = applicableAttributes(attributePool, category, sub, family);
    if (category !== '54b20531-ec59-4dfd-a329-d42e690ae717') return resolved;

    // Door listings always use the same seven category-level specifications,
    // regardless of the selected door subcategory or family.
    const doorKeys = ['material', 'width_cm', 'height_cm', 'locking_system', 'opening_direction', 'brand', 'color'];
    const categoryDoorAttrs = attributePool.filter(
      attribute =>
        attribute.category_id === category &&
        attribute.is_active &&
        !attribute.subcategory_id &&
        !attribute.family_id &&
        doorKeys.includes(attribute.key ?? ''),
    );
    const byKey = new Map(categoryDoorAttrs.map(attribute => [attribute.key, attribute]));
    for (const attribute of resolved) {
      if (doorKeys.includes(attribute.key ?? '') && !byKey.has(attribute.key)) {
        byKey.set(attribute.key, attribute);
      }
    }
    return doorKeys.map(key => byKey.get(key)).filter((attribute): attribute is AttributeRow => Boolean(attribute));
  }, [attributePool, category, sub, family]);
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

  const adaptValuesForScope = (prevValues: Record<string, string>, nextAttrs: AttributeRow[], prevFamilyId: string, nextFamilyId: string) => {
    // Stash current values under the previous family key so switching back preserves everything intact
    const stashSnapshot = { ...familyStash };
    if (prevFamilyId && Object.keys(prevValues).length > 0) {
      stashSnapshot[prevFamilyId] = { ...prevValues };
    }
    const restoredFromStash = nextFamilyId ? stashSnapshot[nextFamilyId] ?? {} : {};
    const prevByKey = new Map<string, string>();
    for (const [attrId, val] of Object.entries(prevValues)) {
      if (!val) continue;
      const def = attributePool.find(a => a.id === attrId);
      if (def?.key) prevByKey.set(def.key, val);
    }

    const nextValues: Record<string, string> = {};
    let preservedIncompatible = 0;
    const nextAttrIdSet = new Set(nextAttrs.map(a => a.id));

    for (const [k, v] of Object.entries(prevValues)) {
      if (v && !nextAttrIdSet.has(k)) preservedIncompatible++;
    }

    for (const targetAttr of nextAttrs) {
      if (restoredFromStash[targetAttr.id] !== undefined) {
        nextValues[targetAttr.id] = restoredFromStash[targetAttr.id]!;
        continue;
      }
      if (prevValues[targetAttr.id] !== undefined) {
        const val = prevValues[targetAttr.id]!;
        if (!val || attributeError(targetAttr, val) === null) {
          nextValues[targetAttr.id] = val;
        }
        continue;
      }
      const keyMatchVal = prevByKey.get(targetAttr.key);
      if (keyMatchVal && attributeError(targetAttr, keyMatchVal) === null) {
        nextValues[targetAttr.id] = keyMatchVal;
      }
    }

    setFamilyStash(stashSnapshot);
    setFamilyChangeNotice(
      preservedIncompatible > 0 && nextFamilyId !== prevFamilyId
        ? 'Specification fields updated for the selected family. Any values from the previous family are preserved in case you switch back.'
        : '',
    );
    return nextValues;
  };

  const handleCategoryChange = (nextCategory: string) => {
    setCategory(nextCategory);
    setSub('');
    setFamily('');
    setValues({});
    setFamilyChangeNotice('');
    setErrs(prev => clearAttrErrors(prev, { category: '', subcategory: '', family: '' }));
  };

  const handleSubcategoryChange = (nextSub: string) => {
    const prevFamily = family;
    setSub(nextSub);
    setFamily('');
    const nextAttrs = applicableAttributes(attributePool, category, nextSub, '');
    setValues(prev => adaptValuesForScope(prev, nextAttrs, prevFamily, ''));
    setErrs(prev => clearAttrErrors(prev, { subcategory: '', family: '' }));
  };

  const handleFamilyChange = (nextFamily: string) => {
    const prevFamily = family;
    setFamily(nextFamily);
    const nextAttrs = applicableAttributes(attributePool, category, sub, nextFamily);
    setValues(prev => adaptValuesForScope(prev, nextAttrs, prevFamily, nextFamily));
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

  const stageOrUploadFiles = async (files: File[], report?: UploadReporter) => {
    if (!files.length) return;
    setError('');
    setMessage('');
    setErrs(prev => ({ ...prev, media: '' }));

    if (current) {
      await uploadToPersistedListing(current, files, report);
      return;
    }

    const currentImgCount = totalImagesCount;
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
      const assignedRole: ProductMediaRole = rt === 'video' ? 'gallery' : !hasPrimary ? 'primary' : 'gallery';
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
      const next: StagedProductMediaItem[] = prev.map(item => ({
        ...item,
        role: (item.id === id ? 'primary' : item.role === 'primary' ? 'gallery' : item.role) as ProductMediaRole,
      }));
      // Put primary item at index 0 so the hero/first tile matches primary
      const picked = next.find(item => item.id === id);
      return picked ? [picked, ...next.filter(item => item.id !== id)] : next;
    });
  };

  const moveStaged = (index: number, delta: -1 | 1) => {
    setStagedMedia(prev => {
      const targetIdx = index + delta;
      if (targetIdx < 0 || targetIdx >= prev.length) return prev;
      const a = prev[index]!;
      const b = prev[targetIdx]!;
      if ((targetIdx === 0 && a.resourceType === 'video') || (index === 0 && b.resourceType === 'video')) {
        setError('A product photo must remain first before videos.');
        return prev;
      }
      const copy = [...prev];
      copy[index] = b;
      copy[targetIdx] = a;
      return copy;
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

  const openPersistedCrop = async (m: any) => {
    if (!m?.url) return;
    if (m.role === 'primary' && current?.status === 'published') {
      setError('Unpublish (save as draft) before editing the primary photo, or edit gallery photos directly.');
      return;
    }
    setBusy(true);
    setError('');
    try {
      const res = await fetch(m.url);
      if (!res.ok) throw new Error('Could not load the image for editing.');
      const blob = await res.blob();
      const mime = blob.type || 'image/jpeg';
      const file = new File([blob], `product-photo-${m.position ?? 0}.jpg`, { type: mime });
      setCropTarget({
        kind: 'persisted',
        mediaRowId: m.id,
        role: m.role as ProductMediaRole,
        position: m.position ?? 0,
        file,
      });
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Could not open the photo editor.');
    } finally {
      setBusy(false);
    }
  };

  const handleCropConfirm = async (editedFile: File) => {
    if (!cropTarget) return;
    if (cropTarget.kind === 'staged') {
      replaceStagedItem(cropTarget.id, editedFile);
      setCropTarget(null);
      setMessage('Edited photo saved.');
      return;
    }
    if (!current) return;
    setCropBusy(true);
    setError('');
    try {
      const fin = await uploadListingPhoto({
        sellerId: seller.id,
        listingId: current.id,
        file: editedFile,
        role: cropTarget.role === 'primary' ? 'gallery' : cropTarget.role,
        position: cropTarget.position,
      });
      if (cropTarget.role === 'primary') {
        const demote = await supabase.from('listing_media').update({ role: 'gallery' }).eq('id', cropTarget.mediaRowId);
        if (demote.error) throw demote.error;
        if ((fin as any)?.mediaId) {
          const promote = await supabase
            .from('listing_media')
            .update({ role: 'primary', position: 0 })
            .eq('listing_id', current.id)
            .eq('media_id', (fin as any).mediaId);
          if (promote.error) throw promote.error;
        }
      }
      const del = await supabase.from('listing_media').delete().eq('id', cropTarget.mediaRowId);
      if (del.error) throw del.error;
      await qc.invalidateQueries({ queryKey: mediaKey });
      setCropTarget(null);
      setMessage('Edited photo saved.');
    } catch (e) {
      setError(parseDbError(e).message);
    } finally {
      setCropBusy(false);
    }
  };

  // Six pages: 0 Media, 1 Category, 2 Subcategory, 3 Specifications, 4 Details, 5 Review
  const stepForErrorKey = (key: string): number => {
    if (key === 'media') return 0;
    if (key === 'category') return 1;
    if (key === 'subcategory') return 2;
    if (key === 'family' || key.startsWith('attr:')) return 3;
    return 4; // title, price, currency, location, origin -> Details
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
      for (const a of attrs) {
        const v = values[a.id] ?? '';
        const optionalDoorBrand = category === '54b20531-ec59-4dfd-a329-d42e690ae717' && a.key === 'brand';
        const bad = attributeError(a, v);
        if (bad) e[`attr:${a.id}`] = bad;
        else if (a.is_required && !optionalDoorBrand && !v) e[`attr:${a.id}`] = `"${a.label}" is required.`;
      }
    }
    if (s >= 4) {
      if (title.trim().length < 3) e['title'] = 'Enter a product name (at least 3 characters).';
      if (price !== '' && (!Number.isFinite(Number(price)) || Number(price) < 0)) e['price'] = 'Enter a valid price.';
      if (forPublish && price === '') e['price'] = 'A price is required to publish.';
      if (!currency) e['currency'] = 'Choose a currency.';
      if (!location.country) e['location'] = 'Choose a country.';
      if (origin && !/^[A-Za-z]{2}$/.test(origin)) e['origin'] = 'Use a two-letter country code, e.g. CN.';
    }
    return { ok: Object.keys(e).length === 0, errors: e };
  };

  const firstBadStep = (e: Record<string, string>) => {
    const keys = Object.keys(e);
    if (!keys.length) return 4;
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

      let plannedVideos = existingVideoCount;
      const plannedPrimaryIndex = !hasExistingPrimary
        ? orderedFiles.findIndex(f => {
            const rt = resourceTypeForMime(resolveMediaMime(f) ?? '');
            const stagedMatch = stagedMedia.find(s => s.file === f);
            const desiredRole = stagedMatch?.role ?? 'gallery';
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
    const check = computeValidation(4);
    setErrs(check.errors);
    if (!check.ok) {
      setStep(firstBadStep(check.errors));
      setError('Complete the highlighted fields before saving your product.');
      return null;
    }
    setBusy(true);
    setBusyStage('Saving product…');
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

      const pendingFiles = stagedMedia.filter(item => !item.uploaded).map(item => item.file);
      if (pendingFiles.length > 0) {
        setBusyStage(`Uploading ${pendingFiles.length} file${pendingFiles.length === 1 ? '' : 's'}…`);
        const uploaded = await uploadToPersistedListing(r.data, pendingFiles);
        if (uploaded !== pendingFiles.length) {
          setError('Your draft is saved, but one or more media files failed to upload. Retry the failed files from Media; successful uploads have been retained.');
          return null;
        }
      }

      if (options.notifyParent) void onSaved(r.data);
      return r.data;
    } catch (x) {
      setError(parseDbError(x, labels).message);
      return null;
    } finally {
      setBusy(false);
      setBusyStage('');
    }
  }

  const goToStep = (nextStep: number) => {
    setError('');
    setMessage('');
    setStep(Math.max(0, Math.min(PRODUCT_CREATION_STEPS.length - 1, nextStep)));
    if (typeof window !== 'undefined' && typeof window.scrollTo === 'function') {
      window.scrollTo({ top: 0, behavior: 'smooth' });
    }
  };

  const handlePrimaryNext = async () => {
    const check = computeValidation(step);
    setErrs(check.errors);
    if (!check.ok) {
      setError('Complete the highlighted details to continue.');
      return;
    }
    setError('');
    setMessage('');

    // Page 1 (Media) & Page 4 (Specifications) sync persisted listing when already created
    if (step === 0 && current) {
      const pendingFiles = stagedMedia.filter(item => !item.uploaded).map(item => item.file);
      if (pendingFiles.length > 0) {
        const uploaded = await uploadToPersistedListing(current, pendingFiles);
        if (uploaded !== pendingFiles.length) return;
      }
    }

    // Page 4 (Specifications): persist attributes if listing already exists and Details are valid
    if (step === 3 && current && computeValidation(4).ok) {
      const savedOk = await saveDraft({ notifyParent: false });
      if (!savedOk) return;
    }

    // Page 5 (Details): explicit Save & Next persists listing + media before Review
    if (step === 4) {
      const l = await saveDraft({ notifyParent: true });
      if (!l) return;
    }

    goToStep(step + 1);
  };

  async function publish() {
    if (publishLock.current || busy) return;
    publishLock.current = true;
    try {
      const check = computeValidation(5, true);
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
      setBusyStage(current?.status === 'published' ? 'Updating showroom product…' : 'Publishing product…');
      setError('');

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

      const publishedRow =
        l.status === 'published'
          ? l
          : await (async () => {
              const r = await supabase.from('listings').update({ status: 'published' }).eq('id', l.id).select().single();
              if (r.error) throw r.error;
              return r.data;
            })();

      setCurrent(publishedRow);
      await onSaved(publishedRow);
      const storeSlug = seller.store?.slug;
      if (!storeSlug) throw new Error('Your store page is not available yet.');
      await navigate({ to: '/s/$slug', params: { slug: storeSlug }, replace: true });
    } catch (x) {
      setError(parseDbError(x, labels).message);
    } finally {
      publishLock.current = false;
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
    if (
      (i + d === 0 && aIsVideo) ||
      (i === 0 && bIsVideo) ||
      (b.role === 'primary' && aIsVideo) ||
      (a.role === 'primary' && bIsVideo && d === 1)
    ) {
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
  const names = locationNames(ref.data, location);

  // Unified gallery representation on Media & Review pages
  const combinedMedia = useMemo(() => {
    const persisted = media.map((m: any, idx: number) => ({
      key: `p-${m.id}`,
      kind: 'persisted' as const,
      id: m.id as string,
      index: idx,
      url: m.url as string | undefined,
      resourceType: (m.media_assets?.resource_type === 'video' ? 'video' : 'image') as 'image' | 'video',
      role: m.role as ProductMediaRole,
      label: (m.media_assets?.resource_type === 'video' ? 'Video' : m.role === 'primary' ? 'Primary' : m.role === 'installation' ? 'Installation' : 'Gallery'),
      raw: m,
    }));
    const staged = unuploadedStagedMedia.map((item, idx) => ({
      key: `s-${item.id}`,
      kind: 'staged' as const,
      id: item.id,
      index: idx,
      url: item.previewUrl ?? undefined,
      resourceType: item.resourceType,
      role: item.role,
      label: item.resourceType === 'video' ? 'Video' : item.role === 'primary' ? 'Primary' : item.role === 'installation' ? 'Installation' : 'Photo',
      raw: item,
    }));
    const combined = [...persisted, ...staged];
    const firstImageIndex = combined.findIndex(item => item.resourceType === 'image');
    return combined.map((item, index) => ({
      ...item,
      role: index === firstImageIndex ? 'primary' : 'gallery',
    }));
  }, [media, unuploadedStagedMedia]);

  const primaryActionLabel = (() => {
    if (step === 0) return busy ? busyStage || 'SAVING…' : 'SAVE & NEXT';
    if (step === 1 || step === 2) return 'NEXT';
    if (step === 3 || step === 4) return busy ? busyStage || 'SAVING…' : 'SAVE & NEXT';
    return '';
  })();

  return (
    <div className="mx-auto max-w-2xl pb-[calc(9rem+env(safe-area-inset-bottom))] sm:pb-24">
      {/* Minimal focused header */}
      <header className="sticky top-14 z-30 -mx-4 mb-5 flex items-center justify-between gap-3 border-b bg-background px-4 py-3 shadow-sm">
        <div className="flex min-w-0 items-center gap-3">
          <button
            type="button"
            disabled={busy}
            onClick={step > 0 ? () => goToStep(step - 1) : onBack}
            aria-label={step > 0 ? `Back to ${PRODUCT_CREATION_STEPS[step - 1]}` : 'Back'}
            className="grid size-9 shrink-0 place-items-center rounded-full border bg-card text-foreground transition-colors hover:border-primary/50 hover:text-primary focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring disabled:opacity-50"
          >
            <ArrowLeft className="size-4" />
          </button>
          <h1 className="truncate font-display text-lg font-extrabold tracking-tight text-foreground sm:text-xl">
            {PRODUCT_CREATION_STEPS[step]}
          </h1>
        </div>
        <div className="flex shrink-0 items-center gap-2">
          {current && (
            <span className="rounded-full border bg-secondary px-2.5 py-0.5 text-[10px] font-bold uppercase tracking-wide text-muted-foreground">
              {current.status}
            </span>
          )}
          <span className="rounded-full bg-secondary/70 px-2.5 py-1 text-xs font-semibold tabular-nums text-muted-foreground">
            {step + 1} / {PRODUCT_CREATION_STEPS.length}
          </span>
        </div>
      </header>

      {taxonomyError && (
        <ValidationNotice
          className="mb-4"
          title="Product categories or specifications could not load."
          message="Check your network connection and retry."
          action={{
            label: 'Retry loading categories',
            onClick: () => {
              void refetchTax();
              if (category) void refetchCategoryAttrs();
            },
          }}
        />
      )}

      <div key={step}>
        {/* PAGE 1 — Media */}
        {step === 0 && (
          <section aria-label="Media" className="space-y-5">
            {/* Minimal media count. New media is added from the persistent Upload navigation action. */}
            <div className="flex items-center justify-start">
              <span className="text-sm font-semibold text-foreground" aria-live="polite">
                {totalMediaCount} {totalMediaCount === 1 ? 'item' : 'items'} selected
              </span>
            </div>

            <Err m={errs['media']} />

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

            {/* Selected / Uploaded Media Gallery */}
            {combinedMedia.length > 0 && (
              <div className="space-y-3">
                <div className="grid grid-cols-2 gap-3 sm:grid-cols-3">
                  {combinedMedia.map(entry => {
                    const isPrimary = entry.role === 'primary';
                    const isVideo = entry.resourceType === 'video';
                    const canCrop = !isVideo && !(entry.kind === 'persisted' && isPrimary && current?.status === 'published');
                    const openInspector = () => {
                      if (!entry.url) return;
                      setInspectItem({
                        id: entry.key,
                        url: entry.url,
                        resourceType: entry.resourceType,
                        label: entry.label,
                        isPrimary,
                        canCrop,
                        canMakePrimary: !isVideo && !isPrimary,
                        onCrop: canCrop
                          ? () => {
                              setInspectItem(null);
                              if (entry.kind === 'staged') {
                                setCropTarget({ kind: 'staged', id: entry.id, file: entry.raw.file });
                              } else {
                                void openPersistedCrop(entry.raw);
                              }
                            }
                          : undefined,
                        onMakePrimary:
                          !isVideo && !isPrimary
                            ? () => {
                                setInspectItem(null);
                                if (entry.kind === 'staged') makeStagedPrimary(entry.id);
                                else makePrimary(entry.id);
                              }
                            : undefined,
                      });
                    };

                    return (
                      <div
                        key={entry.key}
                        className={`group relative overflow-hidden rounded-xl border bg-card transition ${
                          isPrimary ? 'col-span-2 border-primary ring-1 ring-primary/30 sm:col-span-1' : 'border-border'
                        }`}
                      >
                        <div className={`relative bg-secondary/40 ${isPrimary ? 'aspect-[4/3] sm:aspect-square' : 'aspect-square'}`}>
                          {isVideo && entry.url ? (
                            <video src={entry.url} controls playsInline muted preload="metadata" className="h-full w-full object-cover bg-ink" />
                          ) : entry.url ? (
                            <button
                              type="button"
                              onClick={openInspector}
                              aria-label={`Inspect ${entry.label.toLowerCase()} image`}
                              className="block h-full w-full focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"
                            >
                              <img src={entry.url} alt={`${entry.label} product media`} className="h-full w-full object-cover" />
                            </button>
                          ) : (
                            <div className="grid h-full w-full place-items-center px-3 text-center text-xs text-muted-foreground">
                              {entry.kind === 'staged' ? entry.raw.file.name : 'Preview unavailable'}
                            </div>
                          )}

                          {/* Primary or role pill */}
                          <span
                            className={`absolute left-2 top-2 rounded-full px-2.5 py-0.5 text-[10px] font-bold uppercase tracking-wide shadow-xs ${
                              isPrimary
                                ? 'bg-primary text-primary-foreground'
                                : 'bg-ink/80 text-ink-foreground backdrop-blur-xs'
                            }`}
                          >
                            {isPrimary ? 'Primary' : entry.label}
                          </span>

                          {!isVideo && entry.url && (
                            <button
                              type="button"
                              onClick={openInspector}
                              aria-label="Open full preview"
                              className="absolute right-2 top-2 grid size-8 place-items-center rounded-full bg-ink/75 text-ink-foreground backdrop-blur-xs transition hover:bg-ink"
                            >
                              <Maximize2 className="size-3.5" />
                            </button>
                          )}
                        </div>

                        {entry.kind === 'staged' && entry.raw.error && (
                          <p role="alert" className="bg-primary/10 px-2 py-1 text-center text-[11px] font-medium text-amber-800 dark:text-amber-300">
                            {entry.raw.error}
                          </p>
                        )}

                        {/* Clean accessible card toolbar */}
                        <div className="flex items-center justify-between gap-1 border-t px-2 py-1.5">
                          <div className="flex items-center gap-0.5">
                            {!isVideo && (
                              <Button
                                type="button"
                                size="icon"
                                variant="ghost"
                                className="size-8"
                                aria-label="Make primary"
                                disabled={busy || isPrimary}
                                onClick={() => (entry.kind === 'staged' ? makeStagedPrimary(entry.id) : makePrimary(entry.id))}
                              >
                                <Star className={`size-4 ${isPrimary ? 'fill-primary text-primary' : ''}`} />
                              </Button>
                            )}
                            {canCrop && (
                              <Button
                                type="button"
                                size="icon"
                                variant="ghost"
                                className="size-8"
                                aria-label="Crop and reposition photo"
                                disabled={busy}
                                onClick={() => {
                                  if (entry.kind === 'staged') {
                                    setCropTarget({ kind: 'staged', id: entry.id, file: entry.raw.file });
                                  } else {
                                    void openPersistedCrop(entry.raw);
                                  }
                                }}
                              >
                                <Crop className="size-4" />
                              </Button>
                            )}
                            {entry.kind === 'staged' && !isPrimary && (
                              <Button
                                type="button"
                                size="icon"
                                variant="ghost"
                                className="size-8 text-muted-foreground hover:text-destructive"
                                aria-label="Delete selected photo"
                                disabled={busy}
                                onClick={() => removeStagedItem(entry.id)}
                              >
                                <Trash2 className="size-4" />
                              </Button>
                            )}
                          </div>

                          <div className="flex items-center gap-0.5">
                            <Button
                              type="button"
                              size="icon"
                              variant="ghost"
                              className="size-8"
                              aria-label="Move earlier"
                              disabled={busy || entry.index === 0}
                              onClick={() => (entry.kind === 'staged' ? moveStaged(entry.index, -1) : move(entry.index, -1))}
                            >
                              <ChevronLeft className="size-4" />
                            </Button>
                            <Button
                              type="button"
                              size="icon"
                              variant="ghost"
                              className="size-8"
                              aria-label="Move later"
                              disabled={busy || entry.index === (entry.kind === 'staged' ? unuploadedStagedMedia.length : media.length) - 1}
                              onClick={() => (entry.kind === 'staged' ? moveStaged(entry.index, 1) : move(entry.index, 1))}
                            >
                              <ChevronRight className="size-4" />
                            </Button>
                            <Button
                              type="button"
                              size="icon"
                              variant="ghost"
                              className="size-8 text-muted-foreground hover:text-destructive"
                              aria-label="Remove media"
                              disabled={busy}
                              onClick={() => {
                                if (entry.kind === 'staged') removeStagedItem(entry.id);
                                else void mediaAction(() => [supabase.from('listing_media').delete().eq('id', entry.id)]);
                              }}
                            >
                              <Trash2 className="size-4" />
                            </Button>
                          </div>
                        </div>
                      </div>
                    );
                  })}
                </div>
              </div>
            )}
          </section>
        )}

        {/* PAGE 2 — Category */}
        {step === 1 && (
          <section aria-label="Category" className="space-y-4">
            {isTaxonomyLoading && !tax?.categories?.length ? (
              <p className="py-6 text-sm text-muted-foreground">Loading categories…</p>
            ) : (
              <div className="grid grid-cols-1 gap-2.5 sm:grid-cols-2" role="group" aria-label="Category options">
                {tax?.categories.map(c => {
                  const selected = category === c.id;
                  const count = catCounts.get(c.id) ?? 0;
                  return (
                    <button
                      key={c.id}
                      type="button"
                      aria-pressed={selected}
                      onClick={() => handleCategoryChange(c.id)}
                      className={`flex min-h-14 items-center justify-between gap-3 rounded-xl border px-4 py-3 text-left transition ${
                        selected
                          ? 'border-primary bg-primary/10 text-foreground ring-1 ring-primary/30'
                          : 'bg-card text-foreground hover:border-primary/50'
                      }`}
                    >
                      <span className={`text-sm font-bold ${selected ? 'text-primary' : ''}`}>{c.name}</span>
                      <span className="flex shrink-0 items-center gap-2">
                        {count > 0 && (
                          <span className="rounded-full bg-secondary px-2 py-0.5 text-[11px] font-semibold text-muted-foreground">
                            {count}
                          </span>
                        )}
                        <span
                          className={`grid size-5 place-items-center rounded-full border ${
                            selected ? 'border-primary bg-primary text-primary-foreground' : 'border-border'
                          }`}
                        >
                          {selected && <Check className="size-3" />}
                        </span>
                      </span>
                    </button>
                  );
                })}
              </div>
            )}
            <Err m={errs['category']} />
          </section>
        )}

        {/* PAGE 3 — Subcategory */}
        {step === 2 && (
          <section aria-label="Subcategory" className="space-y-4">
            {categorySubs.length > 0 ? (
              <div className="grid grid-cols-1 gap-2.5 sm:grid-cols-2" role="group" aria-label="Subcategory options">
                {categorySubs.map(s => {
                  const selected = sub === s.id;
                  const count = subCounts.get(s.id) ?? 0;
                  return (
                    <button
                      key={s.id}
                      type="button"
                      aria-pressed={selected}
                      onClick={() => handleSubcategoryChange(s.id)}
                      className={`flex min-h-14 items-center justify-between gap-3 rounded-xl border px-4 py-3 text-left transition ${
                        selected
                          ? 'border-primary bg-primary/10 text-foreground ring-1 ring-primary/30'
                          : 'bg-card text-foreground hover:border-primary/50'
                      }`}
                    >
                      <span className={`text-sm font-bold ${selected ? 'text-primary' : ''}`}>{s.name}</span>
                      <span className="flex shrink-0 items-center gap-2">
                        {count > 0 && (
                          <span className="rounded-full bg-secondary px-2 py-0.5 text-[11px] font-semibold text-muted-foreground">
                            {count}
                          </span>
                        )}
                        <span
                          className={`grid size-5 place-items-center rounded-full border ${
                            selected ? 'border-primary bg-primary text-primary-foreground' : 'border-border'
                          }`}
                        >
                          {selected && <Check className="size-3" />}
                        </span>
                      </span>
                    </button>
                  );
                })}
              </div>
            ) : (
              <div className="rounded-xl border bg-card p-4 text-sm text-muted-foreground">
                No subcategory is required for {catName || 'this category'}. Tap Next to continue.
              </div>
            )}
            <Err m={errs['subcategory']} />
          </section>
        )}

        {/* PAGE 4 — Specifications (Product Family + Dynamic Specification Fields) */}
        {step === 3 && (
          <section aria-label="Specifications" className="space-y-5">
            {families.length > 0 && (
              <div className="rounded-xl border bg-card p-4">
                <Label htmlFor="w-family" className="mb-1.5 block text-sm font-bold">
                  Product Family{requiresFamily && <span className="text-primary"> *</span>}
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
                {familyChangeNotice && (
                  <p role="status" className="mt-2 text-xs text-muted-foreground">
                    {familyChangeNotice}
                  </p>
                )}
              </div>
            )}

            {isTaxonomyLoading ? (
              <p className="py-4 text-sm text-muted-foreground">Loading specifications…</p>
            ) : !attrs.length ? (
              <div className="rounded-xl border bg-card p-4 text-sm text-muted-foreground">
                {families.length > 0 && !family
                  ? 'Select a Product Family above to load its specifications.'
                  : 'No additional specifications are defined for this selection.'}
              </div>
            ) : (
              <div className="space-y-4 rounded-xl border bg-card p-4">
                {familyMatchedSize && sizeAttr && (
                  <div className="rounded-lg border border-primary/30 bg-primary/5 px-3 py-2 text-xs text-foreground">
                    <span className="font-semibold text-primary">{sizeAttr.label}:</span>{' '}
                    <span className="font-bold">{selectedFamilyObj?.name}</span>
                  </div>
                )}
                {attrs
                  .filter(a => !(familyMatchedSize && sizeAttr && a.id === sizeAttr.id))
                  .map(a => {
                    const id = `attr:${a.id}`;
                    const v = values[a.id] ?? '';
                    const set = (x: string) => {
                      setValues(s => ({ ...s, [a.id]: x }));
                      setErrs(prev => ({ ...prev, [id]: '' }));
                    };
                    return (
                      <div key={a.id}>
                        <Label htmlFor={id} className="mb-1.5 block text-sm font-semibold">
                          {a.label}
                          {a.unit ? ` (${a.unit})` : ''}
                          {a.is_required && !(category === '54b20531-ec59-4dfd-a329-d42e690ae717' && a.key === 'brand') && <span className="text-primary"> *</span>}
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
                                  className={`rounded-full border px-3 py-1.5 text-xs font-semibold transition ${
                                    on
                                      ? 'border-primary bg-primary/15 text-primary'
                                      : 'bg-background text-foreground hover:border-primary/40'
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
                            className="h-11"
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
                            inputMode={
                              ['decimal', 'measurement'].includes(a.data_type)
                                ? 'decimal'
                                : a.data_type === 'number'
                                  ? 'numeric'
                                  : undefined
                            }
                            {...(a.min_value != null ? { min: a.min_value } : {})}
                            {...(a.max_value != null ? { max: a.max_value } : {})}
                          />
                        )}
                        {a.help_text && <p className="mt-1 text-xs text-muted-foreground">{a.help_text}</p>}
                        <Err m={errs[id]} />
                      </div>
                    );
                  })}
              </div>
            )}
          </section>
        )}

        {/* PAGE 5 — Details (Name, Description, Price & Currency/Unit, Location) */}
        {step === 4 && (
          <section aria-label="Details" className="space-y-4">
            <div className="space-y-4 rounded-xl border bg-card p-4">
              <div>
                <Label htmlFor="w-title" className="mb-1.5 block text-sm font-semibold">
                  Product name <span className="text-primary">*</span>
                </Label>
                <Input
                  id="w-title"
                  className="h-11"
                  placeholder="e.g. Executive Matte Black Concealed Rain Shower Set"
                  value={title}
                  maxLength={140}
                  onChange={e => {
                    setTitle(e.target.value);
                    setErrs(prev => ({ ...prev, title: '' }));
                  }}
                  aria-invalid={!!errs['title']}
                />
                <Err m={errs['title']} />
              </div>

              <div>
                <Label htmlFor="w-desc" className="mb-1.5 block text-sm font-semibold">
                  Description
                </Label>
                <textarea
                  id="w-desc"
                  rows={5}
                  placeholder="Describe material, key features, dimensions, and intended use..."
                  value={description}
                  maxLength={5000}
                  onChange={e => setDescription(e.target.value)}
                  className="min-h-28 w-full rounded-lg border border-input bg-card p-3 text-sm text-foreground focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"
                />
              </div>
            </div>

            <div className="space-y-4 rounded-xl border bg-card p-4">
              <div className="grid gap-3 sm:grid-cols-3">
                <div>
                  <Label htmlFor="w-price" className="mb-1.5 block text-sm font-semibold">
                    Price <span className="text-primary">*</span>
                  </Label>
                  <Input
                    id="w-price"
                    className="h-11"
                    type="number"
                    min={0}
                    step="any"
                    inputMode="decimal"
                    placeholder="0.00"
                    value={price}
                    onChange={e => {
                      setPrice(e.target.value);
                      setErrs(prev => ({ ...prev, price: '' }));
                    }}
                    aria-invalid={!!errs['price']}
                  />
                  <Err m={errs['price']} />
                </div>
                <div>
                  <Label htmlFor="w-currency" className="mb-1.5 block text-sm font-semibold">
                    Currency <span className="text-primary">*</span>
                  </Label>
                  <select
                    id="w-currency"
                    className={selectClass}
                    value={currency}
                    onChange={e => {
                      setCurrency(e.target.value);
                      setErrs(prev => ({ ...prev, currency: '' }));
                    }}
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
                  <Label htmlFor="w-unit" className="mb-1.5 block text-sm font-semibold">
                    Unit
                  </Label>
                  <select id="w-unit" className={selectClass} value={unit} onChange={e => setUnit(e.target.value)}>
                    {UNITS.map(u => (
                      <option key={u} value={u}>
                        {u ? `per ${u}` : 'No unit'}
                      </option>
                    ))}
                  </select>
                </div>
              </div>
              <label className="flex items-center gap-2.5 text-sm font-medium text-foreground">
                <input
                  type="checkbox"
                  checked={starting}
                  onChange={e => setStarting(e.target.checked)}
                  className="size-4 accent-primary"
                />
                <span>Show as a starting price</span>
              </label>
            </div>

            <div className="space-y-4 rounded-xl border bg-card p-4">
              <LocationSelector
                value={location}
                onChange={nextLoc => {
                  setLocation(nextLoc);
                  setErrs(prev => ({ ...prev, location: '' }));
                }}
                {...(errs['location'] ? { error: errs['location'] } : {})}
              />
              <div className="grid gap-3 sm:grid-cols-2">
                <div>
                  <Label htmlFor="w-address" className="mb-1.5 block text-sm font-semibold">
                    Pickup address or area (optional)
                  </Label>
                  <Input
                    id="w-address"
                    className="h-11"
                    value={address}
                    maxLength={200}
                    onChange={e => setAddress(e.target.value)}
                  />
                </div>
                <div>
                  <Label htmlFor="w-origin" className="mb-1.5 block text-sm font-semibold">
                    Made in (country code, optional)
                  </Label>
                  <Input
                    id="w-origin"
                    className="h-11"
                    value={origin}
                    maxLength={2}
                    onChange={e => {
                      setOrigin(e.target.value);
                      setErrs(prev => ({ ...prev, origin: '' }));
                    }}
                    placeholder="CN"
                    aria-invalid={!!errs['origin']}
                  />
                  <Err m={errs['origin']} />
                </div>
              </div>
            </div>
          </section>
        )}

        {/* PAGE 6 — Review & Single-Action Publish */}
        {step === 5 && (
          <section aria-label="Review" className="space-y-4">
            {/* Media summary */}
            <div className="rounded-xl border bg-card p-4">
              <div className="mb-3 flex items-center justify-between gap-2">
                <h2 className="font-display text-sm font-bold uppercase tracking-wide text-muted-foreground">Media</h2>
                <button
                  type="button"
                  onClick={() => goToStep(0)}
                  className="inline-flex items-center gap-1 text-xs font-bold text-primary hover:underline"
                >
                  <Pencil className="size-3" />Edit
                </button>
              </div>
              {combinedMedia.length > 0 ? (
                <div className="grid grid-cols-3 gap-2.5 sm:grid-cols-4">
                  {combinedMedia.map(m => (
                    <div key={m.key} className="relative overflow-hidden rounded-lg border bg-secondary/30">
                      {m.resourceType === 'video' && m.url ? (
                        <video src={m.url} controls playsInline muted className="aspect-square w-full object-cover bg-ink" />
                      ) : m.url ? (
                        <img src={m.url} alt={`${m.label} product media`} className="aspect-square w-full object-cover" />
                      ) : (
                        <div className="grid aspect-square place-items-center text-[11px] text-muted-foreground">Media</div>
                      )}
                      {m.role === 'primary' && (
                        <span className="absolute left-1.5 top-1.5 rounded-full bg-primary px-2 py-0.5 text-[9px] font-bold uppercase text-primary-foreground">
                          Primary
                        </span>
                      )}
                    </div>
                  ))}
                </div>
              ) : (
                <p className="text-sm text-muted-foreground">No media selected.</p>
              )}
            </div>

            {/* Category & Subcategory summary */}
            <div className="rounded-xl border bg-card p-4">
              <div className="mb-2.5 flex items-center justify-between gap-2">
                <h2 className="font-display text-sm font-bold uppercase tracking-wide text-muted-foreground">
                  Category & Subcategory
                </h2>
                <div className="flex items-center gap-3">
                  <button
                    type="button"
                    onClick={() => goToStep(1)}
                    className="inline-flex items-center gap-1 text-xs font-bold text-primary hover:underline"
                  >
                    <Pencil className="size-3" />Category
                  </button>
                  <button
                    type="button"
                    onClick={() => goToStep(2)}
                    className="inline-flex items-center gap-1 text-xs font-bold text-primary hover:underline"
                  >
                    <Pencil className="size-3" />Subcategory
                  </button>
                </div>
              </div>
              <dl className="grid gap-2 text-sm sm:grid-cols-2">
                <div>
                  <dt className="text-xs font-medium text-muted-foreground">Category</dt>
                  <dd className="font-semibold">{catName || '—'}</dd>
                </div>
                <div>
                  <dt className="text-xs font-medium text-muted-foreground">Subcategory</dt>
                  <dd className="font-semibold">{subName || '—'}</dd>
                </div>
              </dl>
            </div>

            {/* Family & Specifications summary */}
            <div className="rounded-xl border bg-card p-4">
              <div className="mb-2.5 flex items-center justify-between gap-2">
                <h2 className="font-display text-sm font-bold uppercase tracking-wide text-muted-foreground">
                  Specifications
                </h2>
                <button
                  type="button"
                  onClick={() => goToStep(3)}
                  className="inline-flex items-center gap-1 text-xs font-bold text-primary hover:underline"
                >
                  <Pencil className="size-3" />Edit
                </button>
              </div>
              <div className="mb-2 text-sm">
                <span className="text-xs font-medium text-muted-foreground">Product family: </span>
                <span className="font-semibold">{famName || '—'}</span>
              </div>
              {attrs.filter(a => values[a.id]).length > 0 ? (
                <dl className="grid gap-2 border-t pt-2.5 text-sm sm:grid-cols-2">
                  {attrs
                    .filter(a => values[a.id])
                    .map(a => (
                      <div key={a.id}>
                        <dt className="text-xs font-medium text-muted-foreground">{a.label}</dt>
                        <dd className="font-semibold">
                          {values[a.id] === 'true' ? 'Yes' : values[a.id] === 'false' ? 'No' : values[a.id]}
                          {a.unit ? ` ${a.unit}` : ''}
                        </dd>
                      </div>
                    ))}
                </dl>
              ) : (
                <p className="text-xs text-muted-foreground">No additional specifications entered.</p>
              )}
            </div>

            {/* Details, Price & Location summary */}
            <div className="rounded-xl border bg-card p-4">
              <div className="mb-2.5 flex items-center justify-between gap-2">
                <h2 className="font-display text-sm font-bold uppercase tracking-wide text-muted-foreground">
                  Details, Price & Location
                </h2>
                <button
                  type="button"
                  onClick={() => goToStep(4)}
                  className="inline-flex items-center gap-1 text-xs font-bold text-primary hover:underline"
                >
                  <Pencil className="size-3" />Edit
                </button>
              </div>
              <h3 className="font-display text-base font-bold text-foreground">{title || 'Untitled product'}</h3>
              <p className="mt-1.5 font-display text-lg font-extrabold text-primary">
                {price !== ''
                  ? `${starting ? 'From ' : ''}${formatMoney(Number(price), currency)}${unit ? ` / ${unit}` : ''}`
                  : 'Price required before publishing'}
              </p>
              {description ? (
                <p className="mt-2.5 whitespace-pre-wrap text-sm leading-relaxed text-muted-foreground">{description}</p>
              ) : (
                <p className="mt-2 text-xs text-muted-foreground">No description provided.</p>
              )}
              <dl className="mt-3 grid gap-2 border-t pt-3 text-sm sm:grid-cols-2">
                <div>
                  <dt className="text-xs font-medium text-muted-foreground">Location</dt>
                  <dd className="font-semibold">{[names.city, names.region, location.country].filter(Boolean).join(', ') || '—'}</dd>
                </div>
                {address && (
                  <div>
                    <dt className="text-xs font-medium text-muted-foreground">Pickup area</dt>
                    <dd className="font-semibold">{address}</dd>
                  </div>
                )}
                {origin && (
                  <div>
                    <dt className="text-xs font-medium text-muted-foreground">Made in</dt>
                    <dd className="font-semibold">{origin.toUpperCase()}</dd>
                  </div>
                )}
              </dl>
            </div>
          </section>
        )}
      </div>

      {error && (
        <ValidationNotice
          className="mt-5"
          title={Object.keys(errs).length > 0 ? 'Check highlighted details' : 'Notice'}
          message={error}
          items={Object.entries(errs)
            .filter(([, msg]) => Boolean(msg))
            .map(([key, msg]) => {
              const targetStep = stepForErrorKey(key);
              return {
                label: msg,
                step: targetStep,
                onJump: targetStep !== step ? () => goToStep(targetStep) : undefined,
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
        <p role="status" className="mt-4 text-xs font-semibold text-primary">
          {message}
        </p>
      )}

      {/* Single predictable primary action bar */}
      <div className="fixed inset-x-0 bottom-[calc(3.5rem+env(safe-area-inset-bottom))] z-40 mx-auto grid w-full max-w-2xl grid-cols-[minmax(0,1fr)_4.5rem_minmax(0,1fr)] items-center gap-2 border-t bg-background px-3 py-2 shadow-[0_-8px_24px_rgba(0,0,0,0.12)] sm:bottom-4 sm:rounded-xl sm:border sm:px-4">
        {step > 0 ? (
          <Button
            type="button"
            variant="outline"
            size="lg"
            disabled={busy}
            onClick={() => goToStep(step - 1)}
            className="h-9 w-full min-w-0 px-2 text-xs sm:w-auto sm:px-4 sm:text-sm"
          >
            <ArrowLeft className="size-4" />
            <span>Back</span>
          </Button>
        ) : (
          <Button type="button" variant="outline" size="sm" disabled={busy} onClick={onBack} className="h-9 w-full min-w-0 px-2 text-xs sm:w-auto sm:px-4 sm:text-sm">
            <ArrowLeft className="size-4" /><span>Back</span>
          </Button>
        )}

        <div className="col-start-3 row-start-1 flex min-w-0 justify-end">
          {step < PRODUCT_CREATION_STEPS.length - 1 ? (
            <Button
              type="button"
              size="lg"
              disabled={busy || isTaxonomyLoading}
              onClick={() => void handlePrimaryNext()}
              className="h-9 w-full min-w-0 px-2 text-xs font-display font-bold tracking-wide sm:w-auto sm:min-w-36 sm:px-4 sm:text-sm"
            >
              <span>{primaryActionLabel}</span>
              <ArrowRight className="size-4" />
            </Button>
          ) : (
            <Button
              type="button"
              size="lg"
              disabled={busy || isTaxonomyLoading}
              onClick={() => void publish()}
              className="h-9 w-full min-w-0 px-2 text-xs font-display font-extrabold tracking-wider sm:w-auto sm:min-w-44 sm:px-4 sm:text-sm"
            >
              <Check className="size-4" />
              <span>{busy ? busyStage || 'PUBLISHING…' : 'PUBLISH PRODUCT'}</span>
            </Button>
          )}
        </div>

        {current?.status === 'published' && step === PRODUCT_CREATION_STEPS.length - 1 && (
          <div className="text-center">
            <Link to="/p/$slug" params={{ slug: current.slug }} className="text-xs font-semibold text-sky-600 dark:text-sky-400 hover:underline">
              View live product
            </Link>
          </div>
        )}
      </div>

      {/* Product Image Cropper (zoom, crop, reposition, preview, save — no rotation/flipping controls) */}
      {cropTarget && (
        <ImageEditor
          file={cropTarget.file}
          aspect={1}
          outWidth={1200}
          busy={cropBusy}
          allowTransformControls={false}
          confirmLabel="Save"
          onCancel={() => setCropTarget(null)}
          onConfirm={handleCropConfirm}
        />
      )}

      {/* Full-resolution Media Inspector */}
      {inspectItem && (
        <div
          role="dialog"
          aria-modal="true"
          aria-label="Inspect product media"
          className="fixed inset-0 z-50 flex flex-col bg-ink/95 p-4 text-ink-foreground"
        >
          <div className="flex items-center justify-between gap-3 pb-3">
            <span className="rounded-full bg-ink-border px-3 py-1 text-xs font-bold uppercase tracking-wide">
              {inspectItem.isPrimary ? 'Primary Photo' : inspectItem.label}
            </span>
            <button
              type="button"
              aria-label="Close image preview"
              onClick={() => setInspectItem(null)}
              className="grid size-9 place-items-center rounded-full bg-ink-border text-ink-foreground hover:bg-primary hover:text-primary-foreground"
            >
              <X className="size-5" />
            </button>
          </div>
          <div className="flex min-h-0 flex-1 items-center justify-center">
            {inspectItem.resourceType === 'video' ? (
              <video src={inspectItem.url} controls autoPlay className="max-h-full max-w-full rounded-lg" />
            ) : (
              <img src={inspectItem.url} alt={inspectItem.label} className="max-h-full max-w-full rounded-lg object-contain" />
            )}
          </div>
          <div className="mt-4 flex flex-wrap items-center justify-center gap-2.5">
            {inspectItem.canCrop && inspectItem.onCrop && (
              <Button type="button" onClick={inspectItem.onCrop}>
                <Crop className="size-4" />
                <span>Crop photo</span>
              </Button>
            )}
            {inspectItem.canMakePrimary && inspectItem.onMakePrimary && (
              <Button type="button" variant="secondary" onClick={inspectItem.onMakePrimary}>
                <Star className="size-4" />
                <span>Set as Primary</span>
              </Button>
            )}
            <Button type="button" variant="outline" onClick={() => setInspectItem(null)} className="border-ink-border bg-transparent text-ink-foreground hover:bg-ink-border">
              Close
            </Button>
          </div>
        </div>
      )}
    </div>
  );
}
