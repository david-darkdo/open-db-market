import { useEffect, useMemo, useRef, useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { Link } from '@tanstack/react-router';
import {
  ArrowLeft,
  ArrowRight,
  Briefcase,
  Check,
  CheckCircle2,
  Clock,
  ExternalLink,
  ImagePlus,
  Loader2,
  MapPin,
  Plus,
  RefreshCw,
  SlidersHorizontal,
  Sparkles,
  Store,
  Trash2,
  Video,
  X,
} from 'lucide-react';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { formatMoney, publicMediaUrl } from '@/lib/format';
import { uploadMedia, type MySeller, slugify, SERVICE_MEDIA_ACCEPT } from '@/lib/seller';
import { parseDbError } from '@/lib/db-errors';
import { FileDropzone } from '@/components/FileDropzone';
import { MEDIA_LIMITS, validateUploadRequest } from '@/lib/media-policy';
import { runUploadBatch, type UploadReporter } from '@/lib/upload-batch';
import { attributeError, attributeValueColumns, fetchAllPages } from '@/lib/catalogue';

export type ServiceRow = {
  id: string;
  seller_id: string;
  category_id: string;
  subcategory_id: string | null;
  title: string;
  slug: string;
  description: string;
  amount: number | null;
  currency_code: string;
  price_unit: string | null;
  is_starting_price: boolean;
  status: 'draft' | 'published' | 'rejected';
  city: string | null;
  state: string | null;
  country_code: string | null;
  created_at: string;
  updated_at: string;
};

type RefreshScheduleRow = {
  service_id: string | null;
  item_kind: 'product' | 'service';
  interval_hours: number;
  last_refresh_at: string;
  next_refresh_at: string;
  refresh_count: number;
  refresh_status: 'active' | 'paused' | 'suspended';
};

function formatNextRefreshLabel(schedule: RefreshScheduleRow | undefined): string {
  if (!schedule || schedule.refresh_status !== 'active') return '';
  const target = new Date(schedule.next_refresh_at).getTime();
  if (isNaN(target)) return `Auto-refreshes every ${schedule.interval_hours}h`;
  const diffMs = target - Date.now();
  if (diffMs <= 0) {
    return `Every ${schedule.interval_hours}h · Next refresh due now`;
  }
  const totalMinutes = Math.max(1, Math.round(diffMs / 60000));
  const hours = Math.floor(totalMinutes / 60);
  const mins = totalMinutes % 60;
  const countdown = hours > 0 ? `${hours}h ${mins}m` : `${mins}m`;
  return `Auto-refresh every ${schedule.interval_hours}h · Next in ${countdown}`;
}

export const SERVICE_UNITS = [
  { value: 'project', label: 'per project' },
  { value: 'sqm', label: 'per square meter (sqm)' },
  { value: 'room', label: 'per room' },
  { value: 'day', label: 'per day (daily artisan rate)' },
  { value: 'hour', label: 'per hour' },
  { value: 'point', label: 'per point / fixture' },
  { value: 'consultation', label: 'per consultation / site inspection' },
  { value: 'flat', label: 'per apartment / flat' },
  { value: 'custom', label: 'custom quotation' },
];

export function ServiceStudio({ seller, initialNew = false }: { seller: MySeller; initialNew?: boolean }) {
  const qc = useQueryClient();
  const [selected, setSelected] = useState<ServiceRow | null>(null);
  const [creating, setCreating] = useState(initialNew);

  const { data: services = [], isLoading } = useQuery({
    queryKey: ['seller-services', seller.id],
    queryFn: async (): Promise<ServiceRow[]> => {
      const { data, error } = await supabase
        .from('services')
        .select('*')
        .eq('seller_id', seller.id)
        .order('created_at', { ascending: false });
      if (error) throw error;
      return (data ?? []) as ServiceRow[];
    },
  });

  const { data: refreshSchedules = [] } = useQuery({
    queryKey: ['seller-refresh-schedules', seller.id, 'service'],
    queryFn: async (): Promise<RefreshScheduleRow[]> => {
      const { data, error } = await supabase
        .from('listing_refresh_schedules' as any)
        .select('service_id, item_kind, interval_hours, last_refresh_at, next_refresh_at, refresh_count, refresh_status')
        .eq('seller_id', seller.id)
        .eq('item_kind', 'service');
      if (error) return [];
      return (data ?? []) as unknown as RefreshScheduleRow[];
    },
  });

  const scheduleByItemId = new Map(refreshSchedules.filter((s) => s.service_id).map((s) => [s.service_id!, s]));

  const refresh = async () => {
    await qc.invalidateQueries({
      predicate: (q) =>
        [
          'seller-services',
          'seller-refresh-schedules',
          'showroom',
          'public-feed',
          'public-search',
          'seller-subscription-state',
        ].includes(String(q.queryKey[0])),
    });
  };

  if (creating || selected) {
    return (
      <ServiceWizard
        seller={seller}
        service={selected}
        onSaved={async (s) => {
          setSelected(s);
          setCreating(false);
          await refresh();
        }}
        onBack={() => {
          setSelected(null);
          setCreating(false);
        }}
      />
    );
  }

  return (
    <div className="mt-8">
      {/* Top action row */}
      <div className="flex flex-wrap items-center justify-between gap-4 border-b pb-6">
        <div>
          <h2 className="font-display text-xl font-bold">Your Services Portfolio</h2>
          <p className="text-xs text-muted-foreground">
            Manage your service offerings, capabilities, portfolio media, and showcase what you deliver to clients.
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-3">
          <Button onClick={() => setCreating(true)}>
            <Plus className="mr-1.5 size-4" /> Add Service
          </Button>
          {seller.store && (
            <Button asChild variant="outline">
              <Link to="/s/$slug" params={{ slug: seller.store.slug }}>
                <Store className="mr-1.5 size-4" /> View Showroom
              </Link>
            </Button>
          )}
          <Button asChild variant="outline">
            <Link to="/subscription">
              <Sparkles className="mr-1.5 size-4" /> Subscription Plans
            </Link>
          </Button>
        </div>
      </div>

      {isLoading ? (
        <div className="py-12 text-center text-sm text-muted-foreground">Loading your services…</div>
      ) : services.length === 0 ? (
        <div className="mt-8 rounded-2xl border border-dashed p-12 text-center">
          <Briefcase className="mx-auto size-12 text-muted-foreground" />
          <h3 className="mt-3 font-display text-lg font-bold">No Services Added Yet</h3>
          <p className="mx-auto mt-1 max-w-md text-xs text-muted-foreground">
            Add your professional services, describe your expertise, specify your technical capabilities, and upload photos or videos of completed projects so clients can discover and message you on WhatsApp.
          </p>
          <Button className="mt-6" onClick={() => setCreating(true)}>
            <Plus className="mr-1.5 size-4" /> Create Your First Service
          </Button>
        </div>
      ) : (
        <div className="mt-6 divide-y rounded-xl border bg-card">
          {services.map((s) => {
            const isQuotaPaused = s.status === 'published' && Boolean((s as any).quota_paused_at);
            const sched = scheduleByItemId.get(s.id);
            const refreshText = s.status === 'published' && !isQuotaPaused ? formatNextRefreshLabel(sched) : '';
            return (
              <div key={s.id} className="flex flex-col gap-4 p-5 sm:flex-row sm:items-center sm:justify-between">
                <div className="space-y-1">
                  <div className="flex flex-wrap items-center gap-2">
                    <h3 className="font-display text-base font-bold">{s.title}</h3>
                    <span
                      className={`rounded px-2 py-0.5 text-[10px] font-bold uppercase tracking-wider ${
                        s.status === 'published' && !isQuotaPaused
                          ? 'bg-emerald-500/10 text-emerald-600 border border-emerald-500/20'
                          : 'bg-amber-500/10 text-amber-600 border border-amber-500/20'
                      }`}
                    >
                      {isQuotaPaused ? 'Paused (Plan Quota)' : s.status}
                    </span>
                    {isQuotaPaused && (
                      <Link to="/subscription" className="text-[11px] font-semibold text-primary hover:underline">
                        Renew / upgrade to restore
                      </Link>
                    )}
                    {refreshText && (
                      <span className="inline-flex items-center gap-1 rounded-full bg-primary/10 px-2.5 py-0.5 text-[11px] font-semibold text-primary">
                        <RefreshCw className="size-3" />
                        {refreshText}
                      </span>
                    )}
                  </div>
                  <p className="line-clamp-2 text-xs text-muted-foreground">{s.description || 'No description provided.'}</p>
                  <div className="flex flex-wrap items-center gap-x-4 gap-y-1 text-xs text-muted-foreground">
                    {s.amount !== null && (
                      <span className="font-semibold text-foreground">
                        {s.is_starting_price ? 'From ' : ''}
                        {formatMoney(Number(s.amount), s.currency_code)}
                        {s.price_unit ? ` / ${s.price_unit}` : ''}
                      </span>
                    )}
                    {s.city && (
                      <span className="flex items-center gap-1">
                        <MapPin className="size-3 text-muted-foreground" /> {s.city}, {s.state}
                      </span>
                    )}
                  </div>
                </div>

                <div className="flex items-center gap-2">
                  <Button variant="outline" size="sm" onClick={() => setSelected(s)}>
                    Edit / Manage Media
                  </Button>
                </div>
              </div>
            );
          })}
        </div>
      )}
    </div>
  );
}

function ServiceWizard({
  seller,
  service,
  onSaved,
  onBack,
}: {
  seller: MySeller;
  service: ServiceRow | null;
  onSaved: (s: ServiceRow) => void | Promise<void>;
  onBack: () => void;
}) {
  const qc = useQueryClient();
  const [step, setStep] = useState<'details' | 'specifications' | 'media' | 'preview'>('details');

  // Form fields
  const [current, setCurrent] = useState<ServiceRow | null>(service);
  const [title, setTitle] = useState(service?.title ?? '');
  const [categoryId, setCategoryId] = useState(service?.category_id ?? '');
  const [subcategoryId, setSubcategoryId] = useState(service?.subcategory_id ?? '');
  const [description, setDescription] = useState(service?.description ?? '');
  const [amount, setAmount] = useState(service?.amount?.toString() ?? '');
  const [currency, setCurrency] = useState(service?.currency_code ?? 'NGN');
  const [unit, setUnit] = useState(service?.price_unit ?? 'project');
  const [isStartingPrice, setIsStartingPrice] = useState(service?.is_starting_price ?? true);
  const [city, setCity] = useState(service?.city ?? seller.store?.city ?? '');
  const [state, setState] = useState(service?.state ?? seller.store?.state ?? '');

  // Specifications
  const [attrValues, setAttrValues] = useState<Record<string, string>>({});

  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [message, setMessage] = useState('');
  const uploadLock = useRef(false);

  // Category Usage Query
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

  // Subcategory Usage Query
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

  // Taxonomy queries
  const { data: tax } = useQuery({
    queryKey: ['service-taxonomy', seller.id],
    queryFn: async () => {
      const c = await supabase
        .from('categories')
        .select('*, niche:niches!inner(mode)')
        .eq('niche.mode', 'service')
        .eq('is_active', true)
        .order('sort_order')
        .order('id');
      if (c.error) throw c.error;
      const categories = c.data ?? [];
      const categoryIds = categories.map((cat) => cat.id);
      if (categoryIds.length === 0) {
        return { categories: [], subs: [], attrs: [] };
      }
      const [subs, attrs] = await Promise.all([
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
      ]);
      return {
        categories,
        subs,
        attrs,
      };
    },
  });

  const categories = tax?.categories ?? [];
  const subcategories = (tax?.subs ?? []).filter((s) => s.category_id === categoryId);

  // Default category
  useEffect(() => {
    if (!categoryId && categories.length > 0) {
      setCategoryId(categories[0].id);
    }
  }, [categoryId, categories]);

  // Applicable attributes for this service category & subcategory
  const applicableAttrs = useMemo(() => {
    if (!categoryId) return [];
    return (tax?.attrs ?? []).filter(
      (a) => a.category_id === categoryId && (!a.subcategory_id || a.subcategory_id === subcategoryId)
    );
  }, [tax, categoryId, subcategoryId]);

  // Saved attribute values for this service
  const { data: savedAttrs = [] } = useQuery({
    queryKey: ['service-attr-values', current?.id],
    enabled: !!current?.id,
    queryFn: async () => {
      const { data, error } = await supabase
        .from('service_attribute_values')
        .select('*')
        .eq('service_id', current!.id);
      if (error) throw error;
      return data ?? [];
    },
  });

  useEffect(() => {
    if (savedAttrs.length) {
      setAttrValues((prev) => ({
        ...Object.fromEntries(
          savedAttrs.map((s) => [s.attribute_id, String(s.value_text ?? s.value_number ?? s.value_bool ?? '').split('|').join(', ')])
        ),
        ...prev,
      }));
    }
  }, [savedAttrs]);

  // Service Media Query
  const { data: mediaItems = [], refetch: refetchMedia } = useQuery({
    queryKey: ['service-media', current?.id],
    enabled: !!current?.id,
    queryFn: async () => {
      const { data, error } = await supabase
        .from('service_media')
        .select('id, position, role, media:media_assets(storage_path, kind)')
        .eq('service_id', current!.id)
        .order('position');
      if (error) throw error;
      return data ?? [];
    },
  });

  // Save Service Draft
  const saveDraft = async (): Promise<ServiceRow | null> => {
    if (!title.trim()) {
      setError('Service title is required.');
      return null;
    }
    if (!categoryId) {
      setError('Service category is required.');
      return null;
    }

    if (catUsage && catUsage.limit > 0) {
      const isUsed = Boolean(catUsage?.used_category_ids?.includes(categoryId));
      const isCurrentServiceCat = service?.category_id === categoryId;
      if (catUsage.is_at_limit && !isUsed && !isCurrentServiceCat) {
        setError(`Your service plan allows up to ${catUsage.limit} distinct categories. You are currently offering services in ${catUsage.used_count} categories. Upgrade your plan to offer services in new categories.`);
        return null;
      }
    }

    if (subcategoryId && subcatUsage && subcatUsage.limit > 0) {
      const isUsedSub = Boolean(subcatUsage?.used_subcategory_ids?.includes(subcategoryId));
      const isCurrentServiceSub = service?.subcategory_id === subcategoryId;
      if (subcatUsage.is_at_limit && !isUsedSub && !isCurrentServiceSub) {
        setError(`Your service plan allows up to ${subcatUsage.limit} distinct subcategories. You are currently offering services in ${subcatUsage.used_count} subcategories. Upgrade your plan to offer services in new subcategories.`);
        return null;
      }
    }

    setBusy(true);
    setError('');
    setMessage('');

    try {
      const payload = {
        seller_id: seller.id,
        category_id: categoryId,
        subcategory_id: subcategoryId || null,
        title: title.trim(),
        description: description.trim(),
        amount: amount === '' ? null : Number(amount),
        currency_code: currency,
        price_unit: unit || null,
        is_starting_price: isStartingPrice,
        city: city.trim() || null,
        state: state.trim() || null,
        country_code: seller.country_code || 'NG',
        ...(current?.status === 'published' ? {} : { status: 'draft' as const }),
      };

      let saved: ServiceRow;
      if (current) {
        const { data, error: err } = await supabase
          .from('services')
          .update(payload)
          .eq('id', current.id)
          .select()
          .single();
        if (err) throw err;
        saved = data as ServiceRow;
      } else {
        const slug = slugify(title);
        const { data, error: err } = await supabase
          .from('services')
          .insert({ ...payload, slug })
          .select()
          .single();
        if (err) throw err;
        saved = data as ServiceRow;
      }

      // Save attribute values
      const applicableIds = new Set(applicableAttrs.map((a) => a.id));
      const stale = savedAttrs.filter((v) => !applicableIds.has(v.attribute_id) || !attrValues[v.attribute_id]);
      if (stale.length) {
        const { error: delErr } = await supabase
          .from('service_attribute_values')
          .delete()
          .in('id', stale.map((v) => v.id));
        if (delErr) throw delErr;
      }

      const rows = applicableAttrs
        .filter((a) => attrValues[a.id])
        .map((a) => ({
          service_id: saved.id,
          attribute_id: a.id,
          ...attributeValueColumns(a, attrValues[a.id]!),
        }));

      if (rows.length) {
        const { error: upErr } = await supabase
          .from('service_attribute_values')
          .upsert(rows, { onConflict: 'service_id,attribute_id' });
        if (upErr) throw upErr;
      }

      setCurrent(saved);
      await qc.invalidateQueries({ queryKey: ['service-attr-values', saved.id] });
      await onSaved(saved);
      setMessage('Service draft saved successfully.');
      return saved;
    } catch (err: any) {
      setError(parseDbError(err).message);
      return null;
    } finally {
      setBusy(false);
    }
  };

  // Publish Service
  const publishService = async () => {
    if (!title.trim() || !description.trim()) {
      setError('Title and description are required to publish.');
      return;
    }

    // Check required attributes
    for (const a of applicableAttrs) {
      if (a.is_required && !attrValues[a.id]) {
        setStep('specifications');
        setError(`"${a.label}" is required before publishing.`);
        return;
      }
    }

    const s = await saveDraft();
    if (!s) return;

    setBusy(true);
    setError('');

    try {
      const { data, error: pubErr } = await supabase
        .from('services')
        .update({ status: 'published' })
        .eq('id', s.id)
        .select()
        .single();

      if (pubErr) throw pubErr;
      setCurrent(data as ServiceRow);
      await onSaved(data as ServiceRow);
      setMessage('Published! Your service is live on your showroom and in search.');
    } catch (err: any) {
      setError(parseDbError(err).message);
    } finally {
      setBusy(false);
    }
  };

  const handleUploadMedia = async (files: File[], report: UploadReporter) => {
    if (!files.length || busy || uploadLock.current) return;
    uploadLock.current = true;
    try {
      let targetService = current;
      if (!targetService) {
        targetService = await saveDraft();
        if (!targetService) throw new Error('Save service details before uploading portfolio media.');
      }
      const serviceId = targetService.id;
      setBusy(true);
      setError('');
      setMessage('');
      let pos = mediaItems.length;
      const successful = await runUploadBatch(
        files,
        async (file, onProgress) => {
          const bad = validateUploadRequest('service', file);
          if (bad) throw new Error(bad);
          await uploadMedia({
            target: { kind: 'service', id: serviceId },
            file,
            position: pos,
            onProgress,
          });
          pos++;
        },
        report,
        (err) => parseDbError(err).message
      );
      if (successful) {
        await qc.invalidateQueries({
          predicate: (q) =>
            ['service-media', 'seller-services', 'showroom', 'public-feed', 'public-search', 'seller-subscription-state'].includes(
              String(q.queryKey[0])
            ),
        });
        setMessage(`${successful} portfolio file${successful === 1 ? '' : 's'} uploaded.`);
      }
    } catch (err) {
      setError(parseDbError(err).message);
      throw err;
    } finally {
      uploadLock.current = false;
      setBusy(false);
    }
  };

  // Delete Media Item
  const handleDeleteMedia = async (mediaId: string) => {
    if (!confirm('Remove this photo/video from your service portfolio?')) return;
    setBusy(true);
    try {
      const { error: err } = await supabase.from('service_media').delete().eq('id', mediaId);
      if (err) throw err;
      await refetchMedia();
    } catch (err: any) {
      setError(err?.message ?? 'Failed to remove media.');
    } finally {
      setBusy(false);
    }
  };

  const currentCategoryName = categories.find((c) => c.id === categoryId)?.name ?? 'Service';

  return (
    <div className="mx-auto max-w-3xl pb-20 pt-6">
      {/* Header & Step navigation */}
      <div className="flex items-center justify-between border-b pb-4">
        <button
          type="button"
          disabled={busy}
          onClick={onBack}
          className="flex items-center gap-1.5 text-xs font-semibold text-muted-foreground hover:text-foreground"
        >
          <ArrowLeft className="size-4" /> Back to Services
        </button>
        <div className="flex items-center gap-1 text-xs font-semibold">
          <button
            type="button"
            disabled={busy}
            onClick={() => setStep('details')}
            className={`rounded px-2.5 py-1 ${
              step === 'details' ? 'bg-primary text-primary-foreground' : 'text-muted-foreground hover:text-foreground'
            }`}
          >
            1. Details
          </button>
          <span>→</span>
          <button
            type="button"
            disabled={busy}
            onClick={async () => {
              if (!current) {
                const s = await saveDraft();
                if (s) setStep('specifications');
              } else {
                setStep('specifications');
              }
            }}
            className={`rounded px-2.5 py-1 ${
              step === 'specifications'
                ? 'bg-primary text-primary-foreground'
                : 'text-muted-foreground hover:text-foreground'
            }`}
          >
            2. Specifications
          </button>
          <span>→</span>
          <button
            type="button"
            disabled={busy}
            onClick={async () => {
              if (!current) {
                const s = await saveDraft();
                if (s) setStep('media');
              } else {
                setStep('media');
              }
            }}
            className={`rounded px-2.5 py-1 ${
              step === 'media' ? 'bg-primary text-primary-foreground' : 'text-muted-foreground hover:text-foreground'
            }`}
          >
            3. Portfolio Media
          </button>
          <span>→</span>
          <button
            type="button"
            disabled={busy}
            onClick={() => setStep('preview')}
            className={`rounded px-2.5 py-1 ${
              step === 'preview' ? 'bg-primary text-primary-foreground' : 'text-muted-foreground hover:text-foreground'
            }`}
          >
            4. Review & Live
          </button>
        </div>
      </div>

      {/* Notifications */}
      {error && (
        <div className="mt-4 rounded-xl border border-destructive/30 bg-destructive/10 p-3.5 text-xs text-destructive">
          <p className="font-semibold">{error}</p>
          {error.includes('upgrade') || error.includes('Plan limit') ? (
            <Button asChild size="sm" variant="outline" className="mt-2 text-xs">
              <Link to="/subscription">Upgrade Subscription Plan</Link>
            </Button>
          ) : null}
        </div>
      )}
      {message && (
        <div className="mt-4 flex items-center gap-2 rounded-xl border border-emerald-500/30 bg-emerald-500/10 p-3 text-xs text-emerald-600">
          <CheckCircle2 className="size-4 shrink-0" />
          <span>{message}</span>
        </div>
      )}

      {/* STEP 1: Details */}
      {step === 'details' && (
        <div className="mt-6 space-y-5">
          <div>
            <h1 className="font-display text-xl font-bold">Service Details</h1>
            <p className="text-xs text-muted-foreground">
              Define the service you offer, the category it belongs to, and your baseline pricing.
            </p>
          </div>

          <div>
            <Label htmlFor="srv-title" className="text-xs font-bold">
              Service Title *
            </Label>
            <Input
              id="srv-title"
              placeholder="e.g. Master Floor & Wall Tiling Installation"
              value={title}
              onChange={(e) => setTitle(e.target.value)}
              className="mt-1"
            />
          </div>

          {catUsage && catUsage.limit > 0 && (
            <div className="flex items-center justify-between rounded-lg border border-primary/20 bg-primary/5 px-3 py-2 text-xs">
              <span className="font-semibold text-foreground">
                Service Category Allowance: <span className="text-primary font-bold">{catUsage.used_count}</span> of <span className="text-primary font-bold">{catUsage.limit}</span> categories used
              </span>
              <span className={`rounded px-1.5 py-0.5 text-[10px] font-bold uppercase tracking-wider ${catUsage.is_at_limit ? 'bg-amber-500/10 text-amber-600 border border-amber-500/30' : 'bg-emerald-500/10 text-emerald-600 border border-emerald-500/30'}`}>
                {catUsage.is_at_limit ? 'Category Limit Reached' : `${catUsage.remaining} remaining`}
              </span>
            </div>
          )}

          {subcatUsage && subcatUsage.limit > 0 && categoryId && (
            <div className="flex items-center justify-between rounded-lg border border-primary/20 bg-primary/5 px-3 py-2 text-xs">
              <span className="font-semibold text-foreground">
                Service Subcategory Allowance: <span className="text-primary font-bold">{subcatUsage.used_count}</span> of <span className="text-primary font-bold">{subcatUsage.limit}</span> subcategories used
              </span>
              <span className={`rounded px-1.5 py-0.5 text-[10px] font-bold uppercase tracking-wider ${subcatUsage.is_at_limit ? 'bg-amber-500/10 text-amber-600 border border-amber-500/30' : 'bg-emerald-500/10 text-emerald-600 border border-emerald-500/30'}`}>
                {subcatUsage.is_at_limit ? 'Subcategory Limit Reached' : `${subcatUsage.remaining} remaining`}
              </span>
            </div>
          )}

          <div className="grid gap-4 sm:grid-cols-2">
            <div>
              <Label htmlFor="srv-category" className="text-xs font-bold">
                Category *
              </Label>
              <select
                id="srv-category"
                value={categoryId}
                onChange={(e) => {
                  setCategoryId(e.target.value);
                  setSubcategoryId('');
                }}
                className="mt-1 h-10 w-full rounded-md border bg-card px-3 text-xs"
              >
                <option value="">Select category</option>
                {categories.map((c) => {
                  const isUsed = Boolean(catUsage?.used_category_ids?.includes(c.id));
                  const isBlocked = Boolean(catUsage?.is_at_limit && !isUsed && categoryId !== c.id && service?.category_id !== c.id);
                  return (
                    <option key={c.id} value={c.id} disabled={isBlocked}>
                      {c.name}{isUsed ? ' ✓ (Active)' : isBlocked ? ' (Limit reached)' : ''}
                    </option>
                  );
                })}
              </select>
            </div>

            <div>
              <Label htmlFor="srv-subcategory" className="text-xs font-bold">
                Subcategory (Optional)
              </Label>
              <select
                id="srv-subcategory"
                value={subcategoryId}
                onChange={(e) => setSubcategoryId(e.target.value)}
                className="mt-1 h-10 w-full rounded-md border bg-card px-3 text-xs"
                disabled={!subcategories.length}
              >
                <option value="">General / None</option>
                {subcategories.map((s) => {
                  const isUsed = Boolean(subcatUsage?.used_subcategory_ids?.includes(s.id));
                  const isBlocked = Boolean(subcatUsage?.is_at_limit && !isUsed && subcategoryId !== s.id && service?.subcategory_id !== s.id);
                  return (
                    <option key={s.id} value={s.id} disabled={isBlocked}>
                      {s.name}{isUsed ? ' ✓ (Active)' : isBlocked ? ' (Limit reached)' : ''}
                    </option>
                  );
                })}
              </select>
            </div>
          </div>

          <div>
            <Label htmlFor="srv-desc" className="text-xs font-bold">
              Description & Scope of Work *
            </Label>
            <textarea
              id="srv-desc"
              rows={4}
              placeholder="Explain your expertise, the equipment and materials you provide, warranty, past experience, and what is included in your service…"
              value={description}
              onChange={(e) => setDescription(e.target.value)}
              className="mt-1 w-full rounded-md border bg-card p-3 text-xs"
            />
          </div>

          <div className="rounded-xl border bg-secondary/30 p-4 space-y-4">
            <h3 className="font-display text-sm font-bold">Pricing & Rate Structure</h3>
            <div className="grid gap-3 sm:grid-cols-3">
              <div>
                <Label htmlFor="srv-amount" className="text-xs font-semibold">
                  Amount
                </Label>
                <Input
                  id="srv-amount"
                  type="number"
                  placeholder="e.g. 25000"
                  value={amount}
                  onChange={(e) => setAmount(e.target.value)}
                  className="mt-1 text-xs"
                />
              </div>

              <div>
                <Label htmlFor="srv-currency" className="text-xs font-semibold">
                  Currency
                </Label>
                <select
                  id="srv-currency"
                  value={currency}
                  onChange={(e) => setCurrency(e.target.value)}
                  className="mt-1 h-10 w-full rounded-md border bg-card px-3 text-xs"
                >
                  <option value="NGN">NGN (₦)</option>
                  <option value="USD">USD ($)</option>
                  <option value="GBP">GBP (£)</option>
                  <option value="EUR">EUR (€)</option>
                </select>
              </div>

              <div>
                <Label htmlFor="srv-unit" className="text-xs font-semibold">
                  Rate Unit
                </Label>
                <select
                  id="srv-unit"
                  value={unit}
                  onChange={(e) => setUnit(e.target.value)}
                  className="mt-1 h-10 w-full rounded-md border bg-card px-3 text-xs"
                >
                  {SERVICE_UNITS.map((u) => (
                    <option key={u.value} value={u.value}>
                      {u.label}
                    </option>
                  ))}
                </select>
              </div>
            </div>

            <label className="flex items-center gap-2 cursor-pointer text-xs">
              <input
                type="checkbox"
                checked={isStartingPrice}
                onChange={(e) => setIsStartingPrice(e.target.checked)}
                className="size-4 rounded border-border"
              />
              <span>Mark as starting rate (e.g. "From ₦25,000 / project")</span>
            </label>
          </div>

          <div className="grid gap-3 sm:grid-cols-2">
            <div>
              <Label htmlFor="srv-city" className="text-xs font-bold">
                City / Coverage Area
              </Label>
              <Input
                id="srv-city"
                placeholder="e.g. Abuja"
                value={city}
                onChange={(e) => setCity(e.target.value)}
                className="mt-1 text-xs"
              />
            </div>
            <div>
              <Label htmlFor="srv-state" className="text-xs font-bold">
                State / Region
              </Label>
              <Input
                id="srv-state"
                placeholder="e.g. FCT"
                value={state}
                onChange={(e) => setState(e.target.value)}
                className="mt-1 text-xs"
              />
            </div>
          </div>

          <div className="flex items-center justify-between border-t pt-4">
            <Button variant="outline" size="sm" disabled={busy} onClick={saveDraft}>
              {busy ? 'Saving…' : 'Save Draft'}
            </Button>
            <Button
              size="sm"
              disabled={busy}
              onClick={async () => {
                const s = await saveDraft();
                if (s) setStep('specifications');
              }}
            >
              Next: Specifications & Capabilities →
            </Button>
          </div>
        </div>
      )}

      {/* STEP 2: Specifications & Capabilities */}
      {step === 'specifications' && (
        <div className="mt-6 space-y-6">
          <div>
            <h1 className="font-display text-xl font-bold">Specifications & Capabilities</h1>
            <p className="text-xs text-muted-foreground">
              Define the specialized materials, equipment models, warranties, and scope options for {currentCategoryName}.
            </p>
          </div>

          {applicableAttrs.length === 0 ? (
            <div className="rounded-xl border border-dashed p-8 text-center text-xs text-muted-foreground">
              <SlidersHorizontal className="mx-auto size-8 text-muted-foreground/60 mb-2" />
              <p>No predefined specifications required for this service category.</p>
              <p className="mt-1">You can continue to portfolio media upload.</p>
            </div>
          ) : (
            <div className="space-y-4">
              {applicableAttrs.map((a) => {
                const val = attrValues[a.id] ?? '';
                const setVal = (v: string) => setAttrValues((prev) => ({ ...prev, [a.id]: v }));

                return (
                  <div key={a.id} className="rounded-xl border bg-card p-4 space-y-2">
                    <div className="flex items-center justify-between">
                      <Label className="text-xs font-bold">
                        {a.label} {a.unit ? `(${a.unit})` : ''}
                        {a.is_required && <span className="text-primary ml-1">*</span>}
                      </Label>
                      {a.data_type === 'multiselect' && (
                        <span className="text-[10px] text-muted-foreground uppercase font-semibold">Select all that apply</span>
                      )}
                    </div>

                    {a.data_type === 'select' ? (
                      <select
                        value={val}
                        onChange={(e) => setVal(e.target.value)}
                        className="h-10 w-full rounded-md border bg-card px-3 text-xs"
                      >
                        <option value="">Not specified</option>
                        {(a.options ?? []).map((opt) => (
                          <option key={opt} value={opt}>
                            {opt}
                          </option>
                        ))}
                      </select>
                    ) : a.data_type === 'multiselect' ? (
                      <div className="flex flex-wrap gap-2 pt-1">
                        {(a.options ?? []).map((opt) => {
                          const parts = val.split(/[|,]/).map((x) => x.trim()).filter(Boolean);
                          const isSelected = parts.includes(opt);
                          return (
                            <button
                              type="button"
                              key={opt}
                              onClick={() => {
                                const next = isSelected ? parts.filter((x) => x !== opt) : [...parts, opt];
                                setVal(next.join(', '));
                              }}
                              className={`rounded-full border px-3 py-1 text-xs transition ${
                                isSelected
                                  ? 'border-primary bg-primary/10 text-primary font-bold shadow-sm'
                                  : 'border-border bg-secondary/50 text-foreground hover:bg-secondary'
                              }`}
                            >
                              {opt}
                            </button>
                          );
                        })}
                      </div>
                    ) : a.data_type === 'boolean' ? (
                      <select
                        value={val}
                        onChange={(e) => setVal(e.target.value)}
                        className="h-10 w-full rounded-md border bg-card px-3 text-xs"
                      >
                        <option value="">Not specified</option>
                        <option value="true">Yes / Included</option>
                        <option value="false">No / Excluded</option>
                      </select>
                    ) : (
                      <Input
                        type={['number', 'decimal', 'measurement'].includes(a.data_type) ? 'number' : 'text'}
                        value={val}
                        onChange={(e) => setVal(e.target.value)}
                        className="text-xs"
                        placeholder={`Enter ${a.label.toLowerCase()}…`}
                      />
                    )}

                    {a.help_text && <p className="text-[11px] text-muted-foreground">{a.help_text}</p>}
                  </div>
                );
              })}
            </div>
          )}

          <div className="flex items-center justify-between border-t pt-4">
            <Button variant="outline" size="sm" disabled={busy} onClick={() => setStep('details')}>
              ← Back to Details
            </Button>
            <Button
              size="sm"
              disabled={busy}
              onClick={async () => {
                const s = await saveDraft();
                if (s) setStep('media');
              }}
            >
              Next: Upload Portfolio Media →
            </Button>
          </div>
        </div>
      )}

      {/* STEP 3: Portfolio Media */}
      {step === 'media' && (
        <div className="mt-6 space-y-6">
          <div>
            <h1 className="font-display text-xl font-bold">Portfolio Photos & Videos</h1>
            <p className="text-xs text-muted-foreground">
              Showcase photos and videos of your finished work, installations, and craftsmanship.
            </p>
          </div>

          {/* Upload Area */}
          <FileDropzone
            title="Drop portfolio photos or videos here"
            guidance={`JPG, PNG, WebP, GIF, BMP, TIFF, AVIF, HEIC, JXL · ${MEDIA_LIMITS.image.maxBytes / 1024 / 1024} MB per photo. MP4, WebM, MOV · ${MEDIA_LIMITS.video.maxBytes / 1024 / 1024} MB per video · up to ${MEDIA_LIMITS.video.maxSeconds} seconds.`}
            accept={SERVICE_MEDIA_ACCEPT}
            multiple
            disabled={busy}
            validate={(file) => validateUploadRequest('service', file)}
            onFiles={handleUploadMedia}
          />

          {/* Media Grid */}
          <div>
            <h3 className="font-display text-sm font-bold">
              Uploaded Media ({mediaItems.length})
            </h3>
            {mediaItems.length === 0 ? (
              <p className="mt-2 text-xs italic text-muted-foreground">No media uploaded yet.</p>
            ) : (
              <div className="mt-3 grid grid-cols-2 gap-3 sm:grid-cols-3">
                {mediaItems.map((m: any) => {
                  const path = m.media?.storage_path;
                  const isVideo = m.media?.kind === 'video';
                  const url = path ? publicMediaUrl(path) : null;

                  return (
                    <div key={m.id} className="group relative aspect-square overflow-hidden rounded-xl border bg-black/5">
                      {isVideo ? (
                        <div className="relative size-full bg-black/80">
                          <video src={url ?? ''} className="size-full object-cover" />
                          <div className="absolute inset-0 grid place-items-center bg-black/30 pointer-events-none">
                            <Video className="size-8 text-white drop-shadow" />
                          </div>
                        </div>
                      ) : (
                        <img src={url ?? ''} alt="Service portfolio" className="size-full object-cover" />
                      )}

                      <button
                        type="button"
                        disabled={busy}
                        onClick={() => handleDeleteMedia(m.id)}
                        className="absolute right-2 top-2 grid size-7 place-items-center rounded-full bg-black/70 text-white opacity-0 transition-opacity group-hover:opacity-100 hover:bg-destructive"
                        title="Delete photo/video"
                      >
                        <Trash2 className="size-3.5" />
                      </button>
                    </div>
                  );
                })}
              </div>
            )}
          </div>

          <div className="flex items-center justify-between border-t pt-4">
            <Button variant="outline" size="sm" disabled={busy} onClick={() => setStep('specifications')}>
              ← Back to Specifications
            </Button>
            <Button size="sm" disabled={busy} onClick={() => setStep('preview')}>
              Next: Review & Publish →
            </Button>
          </div>
        </div>
      )}

      {/* STEP 4: Review & Publish */}
      {step === 'preview' && (
        <div className="mt-6 space-y-6">
          <div>
            <h1 className="font-display text-xl font-bold">Review & Showroom Visibility</h1>
            <p className="text-xs text-muted-foreground">
              Preview your service as clients will see it in your showroom and in directory search.
            </p>
          </div>

          {/* Showroom Card Preview */}
          <article className="rounded-2xl border bg-card p-6 shadow-sm space-y-4">
            <div className="flex items-start justify-between gap-4">
              <div>
                <span className="rounded bg-primary/10 px-2.5 py-0.5 text-xs font-bold uppercase text-primary">
                  {currentCategoryName}
                </span>
                <h2 className="mt-2 font-display text-2xl font-extrabold">{title || 'Service Title'}</h2>
                <p className="mt-1 text-xs text-muted-foreground">
                  By {seller.store?.display_name ?? 'Your Showroom'} {city ? `· ${city}, ${state}` : ''}
                </p>
              </div>

              {amount && (
                <div className="text-right">
                  <p className="font-mono text-xl font-extrabold text-primary">
                    {isStartingPrice ? 'From ' : ''}
                    {formatMoney(Number(amount), currency)}
                  </p>
                  <p className="text-[10px] text-muted-foreground">/ {unit}</p>
                </div>
              )}
            </div>

            <p className="text-sm leading-relaxed whitespace-pre-line text-foreground/90">
              {description || 'No description provided.'}
            </p>

            {/* Specifications Pill List */}
            {applicableAttrs.some((a) => attrValues[a.id]) && (
              <div className="rounded-xl border bg-secondary/20 p-4 space-y-2">
                <h4 className="text-xs font-bold uppercase tracking-wider text-muted-foreground">Capabilities & Specs</h4>
                <div className="grid gap-2 sm:grid-cols-2">
                  {applicableAttrs
                    .filter((a) => attrValues[a.id])
                    .map((a) => (
                      <div key={a.id} className="text-xs">
                        <span className="text-muted-foreground font-medium">{a.label}: </span>
                        <span className="font-semibold text-foreground">
                          {attrValues[a.id] === 'true'
                            ? 'Yes'
                            : attrValues[a.id] === 'false'
                            ? 'No'
                            : attrValues[a.id]}
                          {a.unit ? ` ${a.unit}` : ''}
                        </span>
                      </div>
                    ))}
                </div>
              </div>
            )}

            {/* Media Carousel / Grid */}
            {mediaItems.length > 0 && (
              <div className="grid grid-cols-2 gap-3 pt-2">
                {mediaItems.map((m: any, i: number) => {
                  const url = m.media?.storage_path ? publicMediaUrl(m.media.storage_path) : null;
                  if (m.media?.kind === 'video') {
                    return (
                      <video
                        key={i}
                        controls
                        className="col-span-2 aspect-video w-full rounded-xl bg-black object-contain"
                        src={url ?? ''}
                      />
                    );
                  }
                  return (
                    <img
                      key={i}
                      alt={title}
                      className="aspect-square w-full rounded-xl object-cover border"
                      src={url ?? ''}
                    />
                  );
                })}
              </div>
            )}

            <div className="border-t pt-4 flex flex-wrap items-center justify-between gap-3">
              <span className="text-xs text-muted-foreground">
                Current Status:{' '}
                <strong
                  className={`uppercase ${
                    current?.status === 'published' ? 'text-emerald-600' : 'text-amber-500'
                  }`}
                >
                  {current?.status ?? 'Draft'}
                </strong>
              </span>

              {seller.store && (
                <Button asChild variant="outline" size="sm">
                  <Link to="/s/$slug" params={{ slug: seller.store.slug }}>
                    <ExternalLink className="mr-1.5 size-3.5" /> View on Showroom
                  </Link>
                </Button>
              )}
            </div>
          </article>

          {/* Action Buttons */}
          <div className="flex flex-wrap items-center justify-between gap-3 border-t pt-4">
            <Button variant="outline" size="sm" onClick={() => setStep('media')}>
              ← Back to Media
            </Button>
            <div className="flex items-center gap-2">
              <Button variant="outline" size="sm" disabled={busy} onClick={saveDraft}>
                {busy ? 'Saving…' : 'Save as Draft'}
              </Button>
              <Button size="sm" disabled={busy} onClick={publishService}>
                {busy
                  ? 'Publishing…'
                  : current?.status === 'published'
                  ? 'Update Published Service'
                  : 'Publish to Showroom'}
              </Button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
