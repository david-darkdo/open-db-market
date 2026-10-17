import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { parseDbError } from '@/lib/db-errors';
import { slugify } from '@/lib/seller';

const selectClass = 'h-10 w-full rounded-md border bg-card px-3 text-sm';

type Tab = 'niches' | 'categories' | 'subcategories' | 'families' | 'attributes';
const TABS: { id: Tab; label: string }[] = [
  { id: 'niches', label: 'Niches' },
  { id: 'categories', label: 'Categories' },
  { id: 'subcategories', label: 'Subcategories' },
  { id: 'families', label: 'Product families' },
  { id: 'attributes', label: 'Attributes' },
];

function useTaxonomy() {
  return useQuery({
    queryKey: ['admin-taxonomy'],
    queryFn: async () => {
      const [n, c, s, f, a, sellers] = await Promise.all([
        supabase.from('niches').select('*').order('sort_order'),
        supabase.from('categories').select('*').order('sort_order'),
        supabase.from('subcategories').select('*').order('sort_order'),
        supabase.from('product_families').select('*').order('name'),
        supabase.from('attribute_definitions').select('*').order('sort_order'),
        supabase.from('sellers').select('id, storefronts(display_name)'),
      ]);
      for (const r of [n, c, s, f, a, sellers]) if (r.error) throw r.error;
      return { niches: n.data ?? [], categories: c.data ?? [], subcategories: s.data ?? [], families: f.data ?? [], attributes: a.data ?? [], sellers: sellers.data ?? [] };
    },
  });
}

export function AdminTaxonomy() {
  const [tab, setTab] = useState<Tab>('niches');
  const { data, isLoading, error } = useTaxonomy();
  const qc = useQueryClient();
  const refresh = () => qc.invalidateQueries({ queryKey: ['admin-taxonomy'] });

  if (isLoading) return <p className="py-8 text-sm text-muted-foreground">Loading taxonomy…</p>;
  if (error || !data) return <p role="alert" className="py-8 text-sm text-destructive">Taxonomy could not load.</p>;

  return (
    <section aria-label="Product management" className="mt-8">
      <h2 className="mb-3 font-display text-lg font-extrabold">Product Management</h2>
      <div className="flex gap-2 overflow-x-auto pb-2" role="tablist" aria-label="Taxonomy sections">
        {TABS.map(t => (
          <button key={t.id} role="tab" aria-selected={tab === t.id} onClick={() => setTab(t.id)}
            className={`shrink-0 rounded-full px-4 py-1.5 text-xs font-semibold ${tab === t.id ? 'bg-primary text-primary-foreground' : 'bg-card text-muted-foreground'}`}>
            {t.label}
          </button>
        ))}
      </div>
      {tab === 'niches' && <NichesPanel data={data} refresh={refresh} />}
      {tab === 'categories' && <CategoriesPanel data={data} refresh={refresh} />}
      {tab === 'subcategories' && <SubcategoriesPanel data={data} refresh={refresh} />}
      {tab === 'families' && <FamiliesPanel data={data} refresh={refresh} />}
      {tab === 'attributes' && <AttributesPanel data={data} refresh={refresh} />}
    </section>
  );
}

type TaxData = NonNullable<ReturnType<typeof useTaxonomy>['data']>;

function Panel({ title, children, onSubmit, busy, error, message, submitLabel }: {
  title: string; children: React.ReactNode; onSubmit: (f: FormData) => Promise<void>; busy: boolean; error: string; message: string; submitLabel: string;
}) {
  return (
    <form className="mt-4 max-w-xl space-y-4 rounded-xl border bg-card p-5" onSubmit={async (e) => { e.preventDefault(); await onSubmit(new FormData(e.currentTarget)); }}>
      <h3 className="text-sm font-bold">{title}</h3>
      {children}
      <Button disabled={busy} type="submit" size="sm">{busy ? 'Saving…' : submitLabel}</Button>
      {error && <p role="alert" className="text-sm text-destructive">{error}</p>}
      {message && <p role="status" className="text-sm text-primary">{message}</p>}
    </form>
  );
}

function usePanelAction(action: (f: FormData) => Promise<void>, refresh: () => void) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [message, setMessage] = useState('');
  const run = async (f: FormData) => {
    setBusy(true); setError(''); setMessage('');
    try { await action(f); setMessage('Saved'); refresh(); } catch (x) { setError(parseDbError(x).message); } finally { setBusy(false); }
  };
  return { busy, error, message, run };
}

function RowList({ items, onToggle }: { items: { id: string; label: string; detail?: string | undefined; is_active: boolean }[]; onToggle: (id: string, next: boolean) => void }) {
  return (
    <ul className="mt-4 divide-y rounded-xl border bg-card">
      {items.map(i => (
        <li key={i.id} className="flex items-center justify-between gap-3 px-4 py-3 text-sm">
          <span className="min-w-0">
            <span className={`block truncate font-semibold ${i.is_active ? '' : 'text-muted-foreground line-through'}`}>{i.label}</span>
            {i.detail && <span className="block truncate text-xs text-muted-foreground">{i.detail}</span>}
          </span>
          <Button size="sm" variant="outline" onClick={() => onToggle(i.id, !i.is_active)}>{i.is_active ? 'Deactivate' : 'Activate'}</Button>
        </li>
      ))}
      {!items.length && <li className="px-4 py-6 text-center text-sm text-muted-foreground">None yet.</li>}
    </ul>
  );
}

const get = (f: FormData, k: string) => String(f.get(k) ?? '').trim();

function NichesPanel({ data, refresh }: { data: TaxData; refresh: () => void }) {
  const { busy, error, message, run } = usePanelAction(async (f) => {
    const r = await supabase.from('niches').insert({ name: get(f, 'name'), slug: slugify(get(f, 'name')), mode: get(f, 'mode') as 'product' | 'service', description: get(f, 'description') || null, sort_order: data.niches.length + 1 });
    if (r.error) throw r.error;
  }, refresh);
  const toggle = async (id: string, next: boolean) => { await supabase.from('niches').update({ is_active: next }).eq('id', id); refresh(); };
  return (
    <>
      <Panel title="Create niche" onSubmit={run} busy={busy} error={error} message={message} submitLabel="Create niche">
        <div><Label htmlFor="name">Name</Label><Input id="name" name="name" required /></div>
        <div><Label htmlFor="mode">Seller vertical</Label><select id="mode" name="mode" className={selectClass}><option value="product">Products</option><option value="service">Services</option></select></div>
        <div><Label htmlFor="description">Description</Label><Input id="description" name="description" /></div>
      </Panel>
      <RowList items={data.niches.map(n => ({ id: n.id, label: n.name, detail: `${n.mode} · ${data.categories.filter(c => c.niche_id === n.id).length} categories`, is_active: n.is_active }))} onToggle={toggle} />
    </>
  );
}

function CategoriesPanel({ data, refresh }: { data: TaxData; refresh: () => void }) {
  const { busy, error, message, run } = usePanelAction(async (f) => {
    const r = await supabase.from('categories').insert({ niche_id: get(f, 'niche_id'), name: get(f, 'name'), slug: slugify(get(f, 'name')), sort_order: data.categories.length + 1 });
    if (r.error) throw r.error;
  }, refresh);
  const toggle = async (id: string, next: boolean) => { await supabase.from('categories').update({ is_active: next }).eq('id', id); refresh(); };
  return (
    <>
      <Panel title="Create category" onSubmit={run} busy={busy} error={error} message={message} submitLabel="Create category">
        <div><Label htmlFor="niche_id">Niche</Label><select id="niche_id" name="niche_id" required className={selectClass}><option value="">Select niche</option>{data.niches.map(n => <option key={n.id} value={n.id}>{n.name} ({n.mode})</option>)}</select></div>
        <div><Label htmlFor="name">Name</Label><Input id="name" name="name" required /></div>
      </Panel>
      <RowList items={data.categories.map(c => ({ id: c.id, label: c.name, detail: data.niches.find(n => n.id === c.niche_id)?.name, is_active: c.is_active }))} onToggle={toggle} />
    </>
  );
}

function SubcategoriesPanel({ data, refresh }: { data: TaxData; refresh: () => void }) {
  const { busy, error, message, run } = usePanelAction(async (f) => {
    const r = await supabase.from('subcategories').insert({ category_id: get(f, 'category_id'), name: get(f, 'name'), slug: slugify(get(f, 'name')), sort_order: data.subcategories.length + 1 });
    if (r.error) throw r.error;
  }, refresh);
  const toggle = async (id: string, next: boolean) => { await supabase.from('subcategories').update({ is_active: next }).eq('id', id); refresh(); };
  return (
    <>
      <Panel title="Create subcategory / product type" onSubmit={run} busy={busy} error={error} message={message} submitLabel="Create subcategory">
        <div><Label htmlFor="category_id">Category</Label><select id="category_id" name="category_id" required className={selectClass}><option value="">Select category</option>{data.categories.map(c => <option key={c.id} value={c.id}>{data.niches.find(n => n.id === c.niche_id)?.name} → {c.name}</option>)}</select></div>
        <div><Label htmlFor="name">Name</Label><Input id="name" name="name" required /></div>
      </Panel>
      <RowList items={data.subcategories.map(s => ({ id: s.id, label: s.name, detail: data.categories.find(c => c.id === s.category_id)?.name, is_active: s.is_active }))} onToggle={toggle} />
    </>
  );
}

function FamiliesPanel({ data, refresh }: { data: TaxData; refresh: () => void }) {
  const [sellerId, setSellerId] = useState('');
  const { busy, error, message, run } = usePanelAction(async (f) => {
    const r = await supabase.from('product_families').insert({ seller_id: get(f, 'seller_id'), name: get(f, 'name'), slug: slugify(get(f, 'name')) });
    if (r.error) throw r.error;
  }, refresh);
  const sellerName = (id: string) => { const s = data.sellers.find(x => x.id === id); const sf = s?.storefronts as { display_name: string }[] | { display_name: string } | null | undefined; return (Array.isArray(sf) ? sf[0] : sf)?.display_name ?? id.slice(0, 8); };
  const families = sellerId ? data.families.filter(f => f.seller_id === sellerId) : data.families;
  return (
    <>
      <p className="mt-2 max-w-xl text-xs text-muted-foreground">Families are seller-scoped: related products must share the same seller and the same manually assigned family. Select a seller to manage their families.</p>
      <Panel title="Create product family" onSubmit={run} busy={busy} error={error} message={message} submitLabel="Create family">
        <div><Label htmlFor="seller_id">Seller</Label><select id="seller_id" name="seller_id" required className={selectClass} value={sellerId} onChange={e => setSellerId(e.target.value)}><option value="">Select seller</option>{data.sellers.map(s => <option key={s.id} value={s.id}>{sellerName(s.id)}</option>)}</select></div>
        <div><Label htmlFor="name">Family name</Label><Input id="name" name="name" required /></div>
      </Panel>
      <RowList items={families.map(f => ({ id: f.id, label: f.name, detail: sellerName(f.seller_id), is_active: true }))} onToggle={() => {}} />
    </>
  );
}

const ATTR_TYPES = ['text', 'number', 'select', 'boolean'] as const;

function AttributesPanel({ data, refresh }: { data: TaxData; refresh: () => void }) {
  const [categoryId, setCategoryId] = useState('');
  const { busy, error, message, run } = usePanelAction(async (f) => {
    const options = get(f, 'options') ? get(f, 'options').split(',').map(o => o.trim()).filter(Boolean) : null;
    const r = await supabase.from('attribute_definitions').insert({
      category_id: get(f, 'category_id'),
      subcategory_id: get(f, 'subcategory_id') || null,
      key: slugify(get(f, 'label')).replace(/-/g, '_'),
      label: get(f, 'label'),
      data_type: get(f, 'data_type') as (typeof ATTR_TYPES)[number],
      is_required: f.get('is_required') === 'on',
      is_filterable: f.get('is_filterable') === 'on',
      options,
      unit: get(f, 'unit') || null,
      sort_order: data.attributes.length + 1,
    });
    if (r.error) throw r.error;
  }, refresh);
  const attrs = categoryId ? data.attributes.filter(a => a.category_id === categoryId) : data.attributes;
  return (
    <>
      <Panel title="Define attribute" onSubmit={run} busy={busy} error={error} message={message} submitLabel="Create attribute">
        <div><Label htmlFor="category_id">Category</Label><select id="category_id" name="category_id" required className={selectClass} value={categoryId} onChange={e => setCategoryId(e.target.value)}><option value="">Select category</option>{data.categories.map(c => <option key={c.id} value={c.id}>{data.niches.find(n => n.id === c.niche_id)?.name} → {c.name}</option>)}</select></div>
        <div><Label htmlFor="subcategory_id">Subcategory (optional)</Label><select id="subcategory_id" name="subcategory_id" className={selectClass}><option value="">Whole category</option>{data.subcategories.filter(s => s.category_id === categoryId).map(s => <option key={s.id} value={s.id}>{s.name}</option>)}</select></div>
        <div><Label htmlFor="label">Display name</Label><Input id="label" name="label" required /></div>
        <div><Label htmlFor="data_type">Input type</Label><select id="data_type" name="data_type" className={selectClass}>{ATTR_TYPES.map(t => <option key={t} value={t}>{t}</option>)}</select></div>
        <div><Label htmlFor="options">Options (select only, comma-separated)</Label><Input id="options" name="options" placeholder="Red, Blue, Green" /></div>
        <div><Label htmlFor="unit">Unit (optional)</Label><Input id="unit" name="unit" placeholder="mm, kg, GB…" /></div>
        <label className="flex items-center gap-2 text-sm"><input type="checkbox" name="is_required" /> Required to publish</label>
        <label className="flex items-center gap-2 text-sm"><input type="checkbox" name="is_filterable" defaultChecked /> Filterable in search</label>
      </Panel>
      <RowList items={attrs.map(a => ({ id: a.id, label: a.label, detail: `${data.categories.find(c => c.id === a.category_id)?.name ?? ''} · ${a.data_type}${a.is_required ? ' · required' : ''}`, is_active: true }))} onToggle={() => {}} />
    </>
  );
}
