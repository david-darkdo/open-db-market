import { useEffect, useState } from 'react';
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
  Sparkles,
  Store,
  Trash2,
  UploadCloud,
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

type ServiceRow = {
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

const SERVICE_UNITS = [
  { value: 'project', label: 'per project' },
  { value: 'sqm', label: 'per square meter (sqm)' },
  { value: 'room', label: 'per room' },
  { value: 'day', label: 'per day' },
  { value: 'hour', label: 'per hour' },
  { value: 'unit', label: 'per unit / fixture' },
  { value: 'consultation', label: 'per consultation' },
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

  const refresh = async () => {
    await qc.invalidateQueries({
      predicate: (q) =>
        ['seller-services', 'showroom', 'public-feed', 'public-search', 'seller-subscription-state'].includes(
          String(q.queryKey[0])
        ),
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
            Manage your service offerings, portfolio media, and showcase what you deliver to clients.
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
            Add your professional services, describe your expertise, and upload photos or videos of completed projects so clients can discover and message you on WhatsApp.
          </p>
          <Button className="mt-6" onClick={() => setCreating(true)}>
            <Plus className="mr-1.5 size-4" /> Create Your First Service
          </Button>
        </div>
      ) : (
        <div className="mt-6 divide-y rounded-xl border bg-card">
          {services.map((s) => (
            <div key={s.id} className="flex flex-col gap-4 p-5 sm:flex-row sm:items-center sm:justify-between">
              <div className="space-y-1">
                <div className="flex items-center gap-2">
                  <h3 className="font-display text-base font-bold">{s.title}</h3>
                  <span
                    className={`rounded px-2 py-0.5 text-[10px] font-bold uppercase tracking-wider ${
                      s.status === 'published'
                        ? 'bg-emerald-500/10 text-emerald-600 border border-emerald-500/20'
                        : 'bg-amber-500/10 text-amber-500 border border-amber-500/20'
                    }`}
                  >
                    {s.status}
                  </span>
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
          ))}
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
  const [step, setStep] = useState<'details' | 'media' | 'preview'>('details');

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

  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [message, setMessage] = useState('');
  const [uploadProgress, setUploadProgress] = useState<number | null>(null);
  const [isDragging, setIsDragging] = useState(false);

  // Fetch categories in seller's niche
  const { data: categories = [] } = useQuery({
    queryKey: ['service-categories', seller.niche_id],
    queryFn: async () => {
      const { data, error } = await supabase
        .from('categories')
        .select('id, name, slug')
        .eq('niche_id', seller.niche_id)
        .eq('is_active', true)
        .order('sort_order');
      if (error) throw error;
      return data ?? [];
    },
  });

  // Fetch subcategories
  const { data: subcategories = [] } = useQuery({
    queryKey: ['service-subcategories', categoryId],
    enabled: !!categoryId,
    queryFn: async () => {
      const { data, error } = await supabase
        .from('subcategories')
        .select('id, name, slug')
        .eq('category_id', categoryId)
        .eq('is_active', true)
        .order('sort_order');
      if (error) throw error;
      return data ?? [];
    },
  });

  // Set default category if not set
  useEffect(() => {
    if (!categoryId && categories.length > 0) {
      setCategoryId(categories[0].id);
    }
  }, [categories, categoryId]);

  // Fetch Service Media
  const mediaKey = ['service-media', current?.id];
  const { data: mediaItems = [], refetch: refetchMedia } = useQuery({
    queryKey: mediaKey,
    enabled: !!current?.id,
    queryFn: async () => {
      const { data, error } = await supabase
        .from('service_media')
        .select('id, position, caption, media_id, media:media_assets(id, storage_path, kind, resource_type)')
        .eq('service_id', current!.id)
        .order('position', { ascending: true });
      if (error) throw error;
      return data ?? [];
    },
  });

  // Save Draft function
  const saveDraft = async (): Promise<ServiceRow | null> => {
    if (!title.trim()) {
      setError('Service title is required.');
      return null;
    }
    if (!categoryId) {
      setError('Please select a service category.');
      return null;
    }

    setBusy(true);
    setError('');
    setMessage('');

    try {
      const slugVal = current?.slug || `${slugify(title.trim())}-${Math.random().toString(36).substring(2, 7)}`;
      const payload = {
        seller_id: seller.id,
        category_id: categoryId,
        subcategory_id: subcategoryId || null,
        title: title.trim(),
        slug: slugVal,
        description: description.trim(),
        amount: amount ? Number(amount) : null,
        currency_code: currency,
        price_unit: unit || null,
        is_starting_price: isStartingPrice,
        city: city.trim() || null,
        state: state.trim() || null,
        country_code: seller.country_code || 'NG',
      };

      let saved: ServiceRow;
      if (current?.id) {
        const { data, error: upErr } = await supabase
          .from('services')
          .update(payload)
          .eq('id', current.id)
          .select()
          .single();
        if (upErr) throw upErr;
        saved = data as ServiceRow;
      } else {
        const { data, error: insErr } = await supabase
          .from('services')
          .insert({ ...payload, status: 'draft' })
          .select()
          .single();
        if (insErr) throw insErr;
        saved = data as ServiceRow;
      }

      setCurrent(saved);
      await onSaved(saved);
      setMessage('Service details saved.');
      return saved;
    } catch (e: any) {
      setError(parseDbError(e).message);
      return null;
    } finally {
      setBusy(false);
    }
  };

  // Publish Service
  const publishService = async () => {
    if (!title.trim() || !description.trim()) {
      setError('Title and description are required before publishing.');
      return;
    }

    const saved = await saveDraft();
    if (!saved) return;

    setBusy(true);
    setError('');
    try {
      const { data, error: pubErr } = await supabase
        .from('services')
        .update({ status: 'published' })
        .eq('id', saved.id)
        .select()
        .single();
      if (pubErr) throw pubErr;

      setCurrent(data as ServiceRow);
      await onSaved(data as ServiceRow);
      setMessage('Published! Your service is now live in your showroom.');
      setStep('preview');
    } catch (e: any) {
      const friendly = parseDbError(e);
      setError(friendly.message);
    } finally {
      setBusy(false);
    }
  };

  // Media Upload handler
  const processFiles = async (files: FileList | File[] | null) => {
    if (!files || !('length' in files) || files.length === 0) return;

    let targetService = current;
    if (!targetService) {
      targetService = await saveDraft();
      if (!targetService) return;
    }

    setBusy(true);
    setError('');
    setMessage('');

    try {
      let pos = mediaItems.length;
      for (const file of Array.from(files)) {
        await uploadMedia({
          target: { kind: 'service', id: targetService.id },
          file,
          position: pos++,
          onProgress: setUploadProgress,
        });
      }
      await refetchMedia();
      setMessage('Portfolio media uploaded successfully.');
    } catch (err: any) {
      setError(parseDbError(err).message);
    } finally {
      setBusy(false);
      setUploadProgress(null);
    }
  };

  const handleUploadMedia = async (e: React.ChangeEvent<HTMLInputElement>) => {
    await processFiles(e.target.files);
    e.target.value = '';
  };

  // Delete Media Item
  const handleDeleteMedia = async (mediaId: string) => {
    if (!confirm('Remove this photo/video from your service portfolio?')) return;
    setBusy(true);
    try {
      const { error } = await supabase.from('service_media').delete().eq('id', mediaId);
      if (error) throw error;
      await refetchMedia();
    } catch (err: any) {
      setError(err?.message ?? 'Failed to remove media.');
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="mx-auto max-w-3xl pb-20 pt-6">
      {/* Header & Step navigation */}
      <div className="flex items-center justify-between border-b pb-4">
        <button
          type="button"
          onClick={onBack}
          className="flex items-center gap-1.5 text-xs font-semibold text-muted-foreground hover:text-foreground"
        >
          <ArrowLeft className="size-4" /> Back to Services
        </button>
        <div className="flex items-center gap-1 text-xs font-semibold">
          <button
            type="button"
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
            2. Portfolio Media
          </button>
          <span>→</span>
          <button
            type="button"
            onClick={() => setStep('preview')}
            className={`rounded px-2.5 py-1 ${
              step === 'preview' ? 'bg-primary text-primary-foreground' : 'text-muted-foreground hover:text-foreground'
            }`}
          >
            3. Review & Live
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
                {categories.map((c) => (
                  <option key={c.id} value={c.id}>
                    {c.name}
                  </option>
                ))}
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
                {subcategories.map((s) => (
                  <option key={s.id} value={s.id}>
                    {s.name}
                  </option>
                ))}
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
                if (s) setStep('media');
              }}
            >
              Next: Upload Portfolio Media →
            </Button>
          </div>
        </div>
      )}

      {/* STEP 2: Portfolio Media */}
      {step === 'media' && (
        <div className="mt-6 space-y-6">
          <div>
            <h1 className="font-display text-xl font-bold">Portfolio Photos & Videos</h1>
            <p className="text-xs text-muted-foreground">
              Showcase photos and videos of your finished work, installations, and craftsmanship.
            </p>
          </div>

          {/* Upload Area */}
          <label
            onDragOver={(e) => { e.preventDefault(); e.stopPropagation(); setIsDragging(true); }}
            onDragEnter={(e) => { e.preventDefault(); e.stopPropagation(); setIsDragging(true); }}
            onDragLeave={(e) => { e.preventDefault(); e.stopPropagation(); setIsDragging(false); }}
            onDrop={(e) => {
              e.preventDefault();
              e.stopPropagation();
              setIsDragging(false);
              if (e.dataTransfer?.files?.length) {
                void processFiles(e.dataTransfer.files);
              }
            }}
            className={`flex flex-col items-center justify-center rounded-2xl border-2 border-dashed p-8 text-center cursor-pointer transition-colors ${
              isDragging ? 'border-primary bg-primary/15' : 'border-primary/40 bg-secondary/20 hover:bg-secondary/40'
            }`}
          >
            <UploadCloud className="size-10 text-primary mb-2" />
            <span className="text-sm font-bold">Drag and drop or click to upload photos or videos</span>
            <span className="text-xs text-muted-foreground mt-1">
              Supports JPG, JFIF, PNG, WebP, GIF, BMP, TIFF, AVIF, HEIC photos (up to 10MB) or MP4, WebM, MOV videos (up to 100MB)
            </span>
            <input
              type="file"
              multiple
              accept={SERVICE_MEDIA_ACCEPT}
              className="hidden"
              onChange={handleUploadMedia}
              disabled={busy}
            />
            {busy && (
              <div className="mt-3 flex items-center gap-2 text-xs font-bold text-primary animate-pulse">
                <Loader2 className="size-4 animate-spin" />
                <span>Uploading to Cloudinary… {uploadProgress ? `${uploadProgress}%` : ''}</span>
              </div>
            )}
          </label>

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
            <Button variant="outline" size="sm" onClick={() => setStep('details')}>
              ← Back to Details
            </Button>
            <Button size="sm" onClick={() => setStep('preview')}>
              Next: Review & Publish →
            </Button>
          </div>
        </div>
      )}

      {/* STEP 3: Preview & Publish */}
      {step === 'preview' && (
        <div className="mt-6 space-y-6">
          <div>
            <h1 className="font-display text-xl font-bold">Review & Showroom Visibility</h1>
            <p className="text-xs text-muted-foreground">
              Preview your service as clients will see it in your showroom.
            </p>
          </div>

          {/* Showroom Card Preview */}
          <article className="rounded-2xl border bg-card p-6 shadow-sm space-y-4">
            <div className="flex items-start justify-between gap-4">
              <div>
                <span className="rounded bg-primary/10 px-2.5 py-0.5 text-xs font-bold uppercase text-primary">
                  {categories.find((c) => c.id === categoryId)?.name ?? 'Service'}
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
                {busy ? 'Publishing…' : current?.status === 'published' ? 'Update Published Service' : 'Publish to Showroom'}
              </Button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
