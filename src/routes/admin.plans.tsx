import { createFileRoute } from '@tanstack/react-router';
import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { RefreshCw } from 'lucide-react';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { AdminHeader, adminSelect } from '@/components/AdminUI';
import { FEATURE_FLAGS, PRODUCT_ENTITLEMENT_KEYS, SERVICE_ENTITLEMENT_KEYS } from '@/lib/admin';
import { parseDbError } from '@/lib/db-errors';
import { formatMoney } from '@/lib/format';
import { slugify } from '@/lib/seller';
import { pageHead } from '@/lib/seo';
import { PRODUCT_PLAN_ICONS, SERVICE_PLAN_ICONS, PlanIcon } from '@/components/PlanIcon';
import {
  PROMOTIONAL_RING_STYLES,
  RingPreviewCard,
  MetallicCardWrapper,
  getRingStyle,
} from '@/components/MetallicPromotionRing';
import { Sparkles } from 'lucide-react';

export const Route = createFileRoute('/admin/plans')({
  head: () => pageHead('Subscription plans', 'Create plans and their enforced limits.', { noindex: true }),
  component: PlansPage,
});

type TargetMode = 'product' | 'service';

type Draft = {
  id?: string;
  code: string;
  name: string;
  description: string;
  amount: string;
  promoAmount: string;
  isPromoActive: boolean;
  promoRingKey: string;
  currency: string;
  targetMode: TargetMode;
  countryCode: string;
  active: boolean;
  isDefault: boolean;
  benefits: string;
  limits: Record<string, string>;
  features: Record<string, boolean>;
  iconKey: string;
};

const createEmptyDraft = (mode: TargetMode): Draft => ({
  code: '',
  name: '',
  description: '',
  amount: '0',
  promoAmount: '',
  isPromoActive: false,
  promoRingKey: '',
  currency: 'NGN',
  targetMode: mode,
  countryCode: '',
  active: true,
  isDefault: false,
  benefits: '',
  limits: {
    auto_refresh_interval_hours: '48',
  },
  features: {},
  iconKey: mode === 'service' ? 'wrench' : 'package',
});

function PlansPage() {
  const qc = useQueryClient();
  const [filterMode, setFilterMode] = useState<'all' | 'product' | 'service'>('all');
  const { data: plans = [] as any[] } = useQuery<any[]>({
    queryKey: ['admin-plans'],
    queryFn: async () => {
      const r = await (supabase as any).from('plans').select('*, plan_entitlements(key,int_value)').order('sort_order');
      if (r.error) throw r.error;
      return r.data;
    },
  });
  const { data: currencies = [] as any[] } = useQuery<any[]>({
    queryKey: ['currencies'],
    queryFn: async () => (await (supabase as any).from('currencies').select('code,name').order('code')).data ?? [],
  });
  const { data: countries = [] as any[] } = useQuery<any[]>({
    queryKey: ['countries'],
    queryFn: async () => (await (supabase as any).from('countries').select('code,name').order('name')).data ?? [],
  });

  const [d, setD] = useState<Draft | null>(null);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState('');
  const [msg, setMsg] = useState('');

  const edit = (p: any) => {
    let benefitsText = '';
    if (Array.isArray(p.benefits)) {
      benefitsText = p.benefits.join('\n');
    } else if (typeof p.benefits === 'string') {
      try {
        const parsed = JSON.parse(p.benefits);
        benefitsText = Array.isArray(parsed) ? parsed.join('\n') : p.benefits;
      } catch {
        benefitsText = p.benefits;
      }
    }

    const limitsObj: Record<string, string> = {};
    const entitlements = Array.isArray(p.plan_entitlements) ? p.plan_entitlements : [];
    for (const e of entitlements) {
      if (e && e.key != null) {
        limitsObj[e.key] = String(e.int_value ?? '');
      }
    }

    setD({
      id: p.id,
      code: p.code,
      name: p.name,
      description: p.description ?? '',
      amount: String(p.amount_monthly ?? 0),
      promoAmount: p.promo_amount_monthly != null ? String(p.promo_amount_monthly) : '',
      isPromoActive: !!p.is_promo_active,
      promoRingKey: p.promo_ring_key ?? '',
      currency: p.currency_code ?? 'NGN',
      targetMode: (p.target_mode as TargetMode) || 'product',
      countryCode: p.country_code ?? '',
      active: !!p.is_active,
      isDefault: !!p.is_default,
      benefits: benefitsText,
      limits: limitsObj,
      features: typeof p.features === 'object' && p.features !== null ? p.features : {},
      iconKey: p.icon_key ?? ((p.target_mode as TargetMode) === 'service' ? 'wrench' : 'package'),
    });
  };

  const save = async () => {
    if (!d) return;
    setBusy(true);
    setErr('');
    setMsg('');
    try {
      const normalNum = Number(d.amount);
      if (isNaN(normalNum) || normalNum < 0) {
        setErr('Monthly price must be a valid non-negative number.');
        setBusy(false);
        return;
      }

      if (d.isPromoActive) {
        const promoNum = Number(d.promoAmount);
        if (!d.promoAmount || isNaN(promoNum) || promoNum < 0) {
          setErr('An active promotion requires a valid non-negative promotional price.');
          setBusy(false);
          return;
        }
        if (promoNum >= normalNum) {
          setErr(`Promotional price (${formatMoney(promoNum, d.currency)}) must be strictly lower than normal price (${formatMoney(normalNum, d.currency)}).`);
          setBusy(false);
          return;
        }
      }

      const row = {
        code: d.code || slugify(d.name).replace(/-/g, '_'),
        name: d.name,
        description: d.description || null,
        amount_monthly: normalNum,
        promo_amount_monthly: d.promoAmount !== '' ? Number(d.promoAmount) : null,
        is_promo_active: d.isPromoActive,
        promo_ring_key: d.promoRingKey || null,
        currency_code: d.currency,
        target_mode: d.targetMode,
        country_code: d.countryCode || null,
        is_active: d.active,
        is_default: d.isDefault,
        benefits: d.benefits.split('\n').map(s => s.trim()).filter(Boolean),
        features: d.features,
        icon_key: d.iconKey,
      };

      const r = d.id
        ? await (supabase as any).from('plans').update(row).eq('id', d.id).select('id').single()
        : await (supabase as any).from('plans').insert({ ...row, sort_order: plans.length + 1 }).select('id').single();

      if (r.error) throw r.error;

      // Filter limits to only applicable keys for this target mode
      const activeKeys = d.targetMode === 'product' ? PRODUCT_ENTITLEMENT_KEYS : SERVICE_ENTITLEMENT_KEYS;
      const ents = activeKeys
        .filter(k => d.limits[k.key] !== undefined && d.limits[k.key] !== '')
        .map(k => ({
          plan_id: r.data.id,
          key: k.key,
          int_value:
            k.key === 'auto_refresh_interval_hours'
              ? Math.max(1, Math.trunc(Number(d.limits[k.key])))
              : Math.max(0, Math.trunc(Number(d.limits[k.key]))),
        }));

      if (ents.length) {
        const e = await (supabase as any).from('plan_entitlements').upsert(ents, { onConflict: 'plan_id,key' });
        if (e.error) throw e.error;
      }

      setMsg(`${d.targetMode === 'product' ? 'Product' : 'Service'} plan saved successfully.`);
      setD({ ...d, id: r.data.id });
      void qc.invalidateQueries({ queryKey: ['admin-plans'] });
    } catch (x) {
      setErr(parseDbError(x).message);
    } finally {
      setBusy(false);
    }
  };

  const filteredPlans = plans.filter(p => (filterMode === 'all' ? true : p.target_mode === filterMode));
  const activeKeys = d?.targetMode === 'service' ? SERVICE_ENTITLEMENT_KEYS : PRODUCT_ENTITLEMENT_KEYS;

  return (
    <main>
      <AdminHeader
        title="Subscription Plans"
        description="Manage product and service subscription plans. The database strictly enforces these limits on published listings, portfolios, and automatic refresh schedules."
      />

      {/* Two separate creation buttons */}
      <div className="mb-6 flex flex-wrap items-center justify-between gap-3">
        <div className="flex flex-wrap gap-2">
          <Button
            onClick={() => {
              setD(createEmptyDraft('product'));
              setMsg('');
              setErr('');
            }}
          >
            + New Product Plan
          </Button>
          <Button
            variant="outline"
            className="border-primary/40 text-primary hover:bg-primary/10"
            onClick={() => {
              setD(createEmptyDraft('service'));
              setMsg('');
              setErr('');
            }}
          >
            + New Service Plan
          </Button>
        </div>

        {/* Filter Tabs */}
        <div className="flex rounded-lg border bg-secondary/50 p-1 text-xs font-semibold">
          <button
            type="button"
            onClick={() => setFilterMode('all')}
            className={`rounded px-3 py-1.5 ${filterMode === 'all' ? 'bg-primary text-primary-foreground shadow-sm' : 'text-muted-foreground'}`}
          >
            All Plans ({plans.length})
          </button>
          <button
            type="button"
            onClick={() => setFilterMode('product')}
            className={`rounded px-3 py-1.5 ${filterMode === 'product' ? 'bg-primary text-primary-foreground shadow-sm' : 'text-muted-foreground'}`}
          >
            Product ({plans.filter(p => p.target_mode === 'product').length})
          </button>
          <button
            type="button"
            onClick={() => setFilterMode('service')}
            className={`rounded px-3 py-1.5 ${filterMode === 'service' ? 'bg-primary text-primary-foreground shadow-sm' : 'text-muted-foreground'}`}
          >
            Service ({plans.filter(p => p.target_mode === 'service').length})
          </button>
        </div>
      </div>

      <div className="grid gap-3 sm:grid-cols-2">
        {filteredPlans.map(p => {
          const keys = p.target_mode === 'service' ? SERVICE_ENTITLEMENT_KEYS : PRODUCT_ENTITLEMENT_KEYS;
          const refreshEnt = (p.plan_entitlements ?? []).find((e: any) => e.key === 'auto_refresh_interval_hours');
          return (
            <button
              type="button"
              key={p.id}
              onClick={() => edit(p)}
              className="rounded-xl border bg-card p-4 text-left transition-colors hover:border-primary"
            >
              <div className="flex items-center justify-between gap-2">
                <p className="font-bold">
                  {p.name}{' '}
                  {p.is_default && <span className="text-xs text-primary">· default</span>}{' '}
                  {!p.is_active && <span className="text-xs text-muted-foreground">· inactive</span>}
                </p>
                <div className="flex items-center gap-1.5">
                  <span
                    className={`rounded px-1.5 py-0.5 text-[10px] font-bold uppercase tracking-wider ${
                      p.target_mode === 'service'
                        ? 'bg-blue-500/10 text-blue-500 border border-blue-500/20'
                        : 'bg-orange-500/10 text-orange-500 border border-orange-500/20'
                    }`}
                  >
                    {p.target_mode === 'service' ? 'Service' : 'Product'}
                  </span>
                  <span className="rounded bg-secondary px-1.5 py-0.5 text-[10px] font-medium text-muted-foreground">
                    {p.country_code ? p.country_code : 'Global'}
                  </span>
                </div>
              </div>
              {p.is_promo_active && p.promo_amount_monthly != null ? (
                <div className="mt-1 space-y-0.5">
                  <div className="flex flex-wrap items-baseline gap-1.5">
                    <span className="text-xs line-through text-muted-foreground">
                      {formatMoney(p.amount_monthly ?? 0, p.currency_code)}
                    </span>
                    <span className="text-sm font-extrabold text-amber-500">
                      {formatMoney(p.promo_amount_monthly, p.currency_code)} / month
                    </span>
                    <span className="rounded-full bg-amber-500/10 border border-amber-500/20 px-1.5 py-0.2 text-[10px] font-black text-amber-500">
                      {Math.max(1, Math.round(((p.amount_monthly - p.promo_amount_monthly) / p.amount_monthly) * 100))}% OFF
                    </span>
                  </div>
                  {p.promo_ring_key && (
                    <span className="inline-flex items-center gap-1 rounded bg-secondary px-1.5 py-0.5 text-[10px] font-bold text-foreground">
                      ✨ {p.promo_ring_key.replace(/_/g, ' ')}
                    </span>
                  )}
                </div>
              ) : (
                <p className="mt-1 text-sm font-semibold text-primary">
                  {formatMoney(p.amount_monthly ?? 0, p.currency_code)} / month
                </p>
              )}
              {refreshEnt && (
                <p className="mt-1 inline-flex items-center gap-1 rounded bg-primary/10 px-2 py-0.5 text-[11px] font-semibold text-primary">
                  <RefreshCw className="size-3" /> Automatic Listing Refresh: Every {refreshEnt.int_value} hours
                </p>
              )}
              <p className="mt-1.5 text-xs text-muted-foreground">
                {(p.plan_entitlements ?? [])
                  .filter((e: any) => e.key !== 'auto_refresh_interval_hours')
                  .map((e: any) => `${keys.find(k => k.key === e.key)?.label ?? e.key}: ${e.int_value}`)
                  .join(' · ')}
              </p>
            </button>
          );
        })}
      </div>

      {d && (
        <div className="mt-6 grid gap-6 lg:grid-cols-[1fr_300px]">
          <form
            className="space-y-4 rounded-xl border bg-card p-5"
            onSubmit={e => {
              e.preventDefault();
              void save();
            }}
          >
            <div className="flex items-center justify-between border-b pb-3">
              <div>
                <h2 className="font-display text-lg font-bold">
                  {d.id ? `Edit ${d.name}` : `Create ${d.targetMode === 'product' ? 'Product' : 'Service'} Plan`}
                </h2>
                <p className="text-xs text-muted-foreground">
                  Target market: <span className="font-semibold text-primary uppercase">{d.targetMode}</span>
                </p>
              </div>
              <Button type="button" variant="ghost" size="sm" onClick={() => setD(null)}>
                Cancel
              </Button>
            </div>

            <div className="grid gap-3 sm:grid-cols-2">
              <div>
                <Label htmlFor="plan-name">Plan Name</Label>
                <Input id="plan-name" required value={d.name} onChange={e => setD({ ...d, name: e.target.value })} />
              </div>
              <div>
                <Label htmlFor="plan-code">Plan Code</Label>
                <Input
                  id="plan-code"
                  value={d.code}
                  disabled={!!d.id}
                  placeholder="auto-generated from name"
                  onChange={e => setD({ ...d, code: e.target.value })}
                />
              </div>
              <div className="sm:col-span-2">
                <Label>Plan Icon</Label>
                <p className="mb-2 text-xs text-muted-foreground">
                  Choose one icon for this {d.targetMode === 'product' ? 'product' : 'service'} plan. It identifies active subscriptions in the menu and on product cards.
                </p>
                <div className="grid grid-cols-3 gap-2 sm:grid-cols-6">
                  {(d.targetMode === 'product' ? PRODUCT_PLAN_ICONS : SERVICE_PLAN_ICONS).map(({ key, label }) => (
                    <button
                      key={key}
                      type="button"
                      aria-pressed={d.iconKey === key}
                      onClick={() => setD({ ...d, iconKey: key })}
                      className={`flex flex-col items-center gap-1 rounded-lg border p-3 text-xs transition-colors ${d.iconKey === key ? 'border-primary bg-primary/10 text-primary ring-1 ring-primary' : 'border-border hover:border-primary/50'}`}
                    >
                      <PlanIcon iconKey={key} className="size-6" />
                      <span>{label}</span>
                    </button>
                  ))}
                </div>
              </div>

              <div className="sm:col-span-2">
                <Label htmlFor="plan-desc">Description</Label>
                <Input id="plan-desc" value={d.description} onChange={e => setD({ ...d, description: e.target.value })} />
              </div>

              {/* Country Availability */}
              <div>
                <Label htmlFor="plan-country">Country Availability</Label>
                <select
                  id="plan-country"
                  className={`${adminSelect} w-full`}
                  value={d.countryCode}
                  onChange={e => setD({ ...d, countryCode: e.target.value })}
                >
                  <option value="">Global Availability (All Countries)</option>
                  {countries.map(c => (
                    <option key={c.code} value={c.code}>
                      {c.name} ({c.code})
                    </option>
                  ))}
                </select>
              </div>

              <div>
                <Label htmlFor="plan-currency">Currency</Label>
                <select
                  id="plan-currency"
                  className={`${adminSelect} w-full`}
                  value={d.currency}
                  onChange={e => setD({ ...d, currency: e.target.value })}
                >
                  {currencies.map(c => (
                    <option key={c.code} value={c.code}>
                      {c.code} — {c.name}
                    </option>
                  ))}
                </select>
              </div>

              <div className="sm:col-span-2">
                <Label htmlFor="plan-amount">Normal Monthly Price</Label>
                <Input
                  id="plan-amount"
                  type="number"
                  min={0}
                  step="any"
                  value={d.amount}
                  onChange={e => setD({ ...d, amount: e.target.value })}
                />
              </div>

              {/* FEATURE A & B: Promotional Subscription Pricing & Selectable Metallic Ring */}
              <div className="sm:col-span-2 rounded-xl border-2 border-amber-500/30 bg-amber-500/5 p-4 space-y-4">
                <div className="flex flex-col gap-2 sm:flex-row sm:items-center sm:justify-between border-b border-amber-500/20 pb-3">
                  <div>
                    <h3 className="text-sm font-bold text-foreground flex items-center gap-1.5">
                      <Sparkles className="size-4 text-amber-500" />
                      Promotional Pricing & Metallic Ring
                    </h3>
                    <p className="text-xs text-muted-foreground">
                      Configure a discounted subscription price and an optional luxury metallic promotional ring.
                    </p>
                  </div>
                  <label className="flex items-center gap-2 text-xs font-bold cursor-pointer">
                    <input
                      type="checkbox"
                      checked={d.isPromoActive}
                      onChange={e => setD({ ...d, isPromoActive: e.target.checked })}
                      className="size-4 rounded border-amber-500 text-amber-500 focus:ring-amber-500"
                    />
                    <span className={d.isPromoActive ? 'text-amber-500 font-extrabold uppercase' : 'text-muted-foreground'}>
                      {d.isPromoActive ? 'Promotion Active (ON)' : 'Promotion Disabled (OFF)'}
                    </span>
                  </label>
                </div>

                <div className="grid gap-3 sm:grid-cols-2">
                  <div>
                    <Label htmlFor="plan-promo-amount" className="text-xs font-bold">
                      Promotional Monthly Price
                    </Label>
                    <Input
                      id="plan-promo-amount"
                      type="number"
                      min={0}
                      step="any"
                      placeholder="e.g. 24225"
                      value={d.promoAmount}
                      onChange={e => setD({ ...d, promoAmount: e.target.value })}
                    />
                  </div>
                  <div className="flex flex-col justify-end">
                    <div className="rounded-lg border bg-card p-2.5 flex items-center justify-between">
                      <div>
                        <p className="text-[10px] uppercase font-bold text-muted-foreground">Calculated Discount</p>
                        <p className="text-xs text-muted-foreground">
                          {(() => {
                            const n = Number(d.amount) || 0;
                            const p = Number(d.promoAmount) || 0;
                            if (n <= 0 || p <= 0) return 'Enter promo price';
                            if (p >= n) return 'Must be lower than normal';
                            const pct = Math.round(((n - p) / n) * 100);
                            return `${formatMoney(n, d.currency)} → ${formatMoney(p, d.currency)}`;
                          })()}
                        </p>
                      </div>
                      {(() => {
                        const n = Number(d.amount) || 0;
                        const p = Number(d.promoAmount) || 0;
                        if (n > 0 && p > 0 && p < n) {
                          const pct = Math.round(((n - p) / n) * 100);
                          return (
                            <span className="rounded-full bg-amber-500 px-2.5 py-1 text-xs font-black text-black shadow-sm animate-pulse">
                              {pct}% OFF
                            </span>
                          );
                        }
                        return null;
                      })()}
                    </div>
                  </div>
                </div>

                {/* Ring Selection Gallery */}
                <div className="border-t border-amber-500/20 pt-3">
                  <div className="flex items-center justify-between mb-2">
                    <div>
                      <Label className="text-xs font-bold">Promotional Ring Style (Optional)</Label>
                      <p className="text-[11px] text-muted-foreground">
                        Select a physical metallic frame to wrap around this plan's card when promotion is active.
                      </p>
                    </div>
                    {d.promoRingKey && (
                      <button
                        type="button"
                        onClick={() => setD({ ...d, promoRingKey: '' })}
                        className="text-[11px] font-semibold text-destructive hover:underline"
                      >
                        Remove Ring
                      </button>
                    )}
                  </div>

                  <div className="grid grid-cols-2 gap-2 sm:grid-cols-3">
                    <RingPreviewCard
                      ring={null}
                      isSelected={!d.promoRingKey}
                      onClick={() => setD({ ...d, promoRingKey: '' })}
                    />
                    {PROMOTIONAL_RING_STYLES.map(ring => (
                      <RingPreviewCard
                        key={ring.key}
                        ring={ring}
                        isSelected={d.promoRingKey === ring.key}
                        onClick={() => setD({ ...d, promoRingKey: ring.key })}
                      />
                    ))}
                  </div>
                </div>
              </div>
            </div>

            {/* Applicable limits strictly separated by mode */}
            <fieldset className="rounded-lg border p-4">
              <legend className="px-2 text-sm font-bold text-primary">
                {d.targetMode === 'product' ? 'Product Entitlements' : 'Service Entitlements'}
              </legend>
              <div className="grid gap-3 sm:grid-cols-2">
                {activeKeys.map(k => (
                  <div key={k.key}>
                    <Label htmlFor={`lim-${k.key}`} className="text-xs">
                      {k.label}
                      {!k.enforced && <span className="text-muted-foreground"> (stored)</span>}
                    </Label>
                    <Input
                      id={`lim-${k.key}`}
                      type="number"
                      min={k.key === 'auto_refresh_interval_hours' ? 1 : 0}
                      step={1}
                      value={d.limits[k.key] ?? ''}
                      onChange={e => setD({ ...d, limits: { ...d.limits, [k.key]: e.target.value } })}
                    />
                    {k.key === 'max_categories' && (
                      <p className="mt-0.5 text-[10px] text-muted-foreground">Top-level product categories seller can publish in.</p>
                    )}
                    {k.key === 'max_subcategories' && (
                      <p className="mt-0.5 text-[10px] text-muted-foreground">Distinct product subcategories seller can publish across.</p>
                    )}
                    {k.key === 'max_service_categories' && (
                      <p className="mt-0.5 text-[10px] text-muted-foreground">Top-level service categories seller can offer.</p>
                    )}
                    {k.key === 'max_service_subcategories' && (
                      <p className="mt-0.5 text-[10px] text-muted-foreground">Distinct service subcategories seller can offer.</p>
                    )}
                  </div>
                ))}
              </div>
            </fieldset>

            <fieldset className="rounded-lg border p-4">
              <legend className="px-2 text-sm font-bold text-primary">Features & Badges</legend>
              <div className="grid gap-2 sm:grid-cols-2">
                {FEATURE_FLAGS.map(f => (
                  <label key={f.key} className="flex items-center gap-2 text-sm">
                    <input
                      type="checkbox"
                      checked={!!d.features[f.key]}
                      onChange={e => setD({ ...d, features: { ...d.features, [f.key]: e.target.checked } })}
                    />
                    {f.label}
                  </label>
                ))}
              </div>
            </fieldset>

            <div>
              <Label htmlFor="plan-benefits">Benefits (one per line, shown on plan card)</Label>
              <textarea
                id="plan-benefits"
                className="min-h-20 w-full rounded-md border bg-card p-3 text-sm"
                value={d.benefits}
                onChange={e => setD({ ...d, benefits: e.target.value })}
              />
            </div>

            <div className="flex items-center gap-4">
              <label className="flex items-center gap-2 text-sm font-semibold">
                <input
                  type="checkbox"
                  checked={d.active}
                  onChange={e => setD({ ...d, active: e.target.checked })}
                />
                Active
              </label>
              <label className="flex items-center gap-2 text-sm font-semibold text-muted-foreground">
                <input
                  type="checkbox"
                  checked={d.isDefault}
                  onChange={e => setD({ ...d, isDefault: e.target.checked })}
                />
                Default Plan for {d.targetMode === 'product' ? 'Product Sellers' : 'Service Providers'}
              </label>
            </div>

            <Button type="submit" disabled={busy} className="w-full sm:w-auto">
              {busy ? 'Saving Plan…' : 'Save Plan'}
            </Button>
            {err && <p role="alert" className="text-sm font-semibold text-destructive">{err}</p>}
            {msg && <p role="status" className="text-sm font-semibold text-primary">{msg}</p>}
          </form>

          {/* Preview Box */}
          <MetallicCardWrapper ringKey={d.promoRingKey} isPromoActive={d.isPromoActive} className="h-fit">
            <aside aria-label="Plan preview" className="rounded-xl border-2 border-primary bg-card p-5 shadow-sm">
              <div className="flex items-center justify-between">
                <p className="text-xs font-semibold uppercase text-muted-foreground">Preview Card</p>
                <div className="flex items-center gap-1.5">
                  {d.isPromoActive && Number(d.promoAmount) > 0 && Number(d.amount) > Number(d.promoAmount) && (
                    <span className="rounded-full bg-amber-500 px-2 py-0.5 text-[10px] font-black text-black">
                      {Math.round(((Number(d.amount) - Number(d.promoAmount)) / Number(d.amount)) * 100)}% OFF
                    </span>
                  )}
                  <span
                    className={`rounded px-1.5 py-0.5 text-[10px] font-bold uppercase tracking-wider ${
                      d.targetMode === 'service'
                        ? 'bg-blue-500/10 text-blue-500 border border-blue-500/20'
                        : 'bg-orange-500/10 text-orange-500 border border-orange-500/20'
                    }`}
                  >
                    {d.targetMode}
                  </span>
                </div>
              </div>
              <div className="mt-3 flex items-center gap-3"><span className="grid size-11 place-items-center rounded-xl bg-primary/10 text-primary"><PlanIcon iconKey={d.iconKey} className="size-6" /></span><h3 className="font-display text-xl font-extrabold">{d.name || 'Plan name'}</h3></div>
              
              {d.isPromoActive && Number(d.promoAmount) > 0 ? (
                <div className="mt-1 space-y-0.5">
                  <p className="text-xs line-through text-muted-foreground font-semibold">
                    {formatMoney(Number(d.amount) || 0, d.currency)}
                  </p>
                  <p className="text-2xl font-black text-amber-500">
                    {formatMoney(Number(d.promoAmount) || 0, d.currency)}{' '}
                    <span className="text-xs font-normal text-muted-foreground">/ month</span>
                  </p>
                </div>
              ) : (
                <p className="text-xl font-bold text-primary">
                  {formatMoney(Number(d.amount) || 0, d.currency)}{' '}
                  <span className="text-xs font-normal text-muted-foreground">/ month</span>
                </p>
              )}
            <p className="mt-1 text-xs text-muted-foreground">
              {d.countryCode ? `For sellers in: ${d.countryCode}` : 'Available Globally'}
            </p>
            <p className="mt-2 text-sm text-muted-foreground">{d.description}</p>
            {d.limits.auto_refresh_interval_hours && (
              <div className="mt-3 rounded-lg border border-primary/20 bg-primary/5 p-2.5 text-xs">
                <p className="font-bold text-primary flex items-center gap-1.5">
                  <RefreshCw className="size-3.5" /> Automatic Listing Refresh
                </p>
                <p className="mt-0.5 text-foreground font-medium">
                  Every {d.limits.auto_refresh_interval_hours} hours
                </p>
              </div>
            )}
            <ul className="mt-4 space-y-1.5 border-t pt-3 text-xs">
              {activeKeys
                .filter(k => k.key !== 'auto_refresh_interval_hours' && d.limits[k.key])
                .map(k => (
                  <li key={k.key} className="flex items-center gap-1.5 font-medium">
                    <span className="text-primary font-bold">✓</span> {d.limits[k.key]} · {k.label}
                  </li>
                ))}
              {FEATURE_FLAGS.filter(f => d.features[f.key]).map(f => (
                <li key={f.key} className="flex items-center gap-1.5 font-medium">
                  <span className="text-primary font-bold">✓</span> {f.label}
                </li>
              ))}
              {d.benefits
                .split('\n')
                .filter(Boolean)
                .map((b, i) => (
                  <li key={i} className="flex items-center gap-1.5 font-medium">
                    <span className="text-primary font-bold">✓</span> {b}
                  </li>
                ))}
            </ul>
            </aside>
          </MetallicCardWrapper>
        </div>
      )}
    </main>
  );
}
