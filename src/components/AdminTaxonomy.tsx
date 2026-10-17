import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { parseDbError } from '@/lib/db-errors';
import { uploadMedia } from '@/lib/seller';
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
        supabase.from('catalogue_families').select('*').order('name'),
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
          <Button variant="ghost" key={t.id} role="tab" aria-selected={tab === t.id} onClick={() => setTab(t.id)}
            className={`shrink-0 rounded-full px-4 py-1.5 text-xs font-semibold ${tab === t.id ? 'bg-primary text-primary-foreground' : 'bg-card text-muted-foreground'}`}>
            {t.label}
          </Button>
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
  
  return (
    <>
      <Panel title="Create niche" onSubmit={run} busy={busy} error={error} message={message} submitLabel="Create niche">
        <div><Label htmlFor="name">Name</Label><Input id="name" name="name" required /></div>
        <div><Label htmlFor="mode">Seller vertical</Label><select id="mode" name="mode" className={selectClass}><option value="product">Products</option><option value="service">Services</option></select></div>
        <div><Label htmlFor="description">Description</Label><Input id="description" name="description" /></div>
      </Panel>
      <EditableRows table="niches" rows={data.niches} data={data} refresh={refresh} />
    </>
  );
}

function CategoriesPanel({ data, refresh }: { data: TaxData; refresh: () => void }) {
  const { busy, error, message, run } = usePanelAction(async (f) => {
    const r = await supabase.from('categories').insert({ niche_id: get(f, 'niche_id'), name: get(f, 'name'), slug: slugify(get(f, 'name')), sort_order: data.categories.length + 1 });
    if (r.error) throw r.error;
  }, refresh);
  
  return (
    <>
      <Panel title="Create category" onSubmit={run} busy={busy} error={error} message={message} submitLabel="Create category">
        <div><Label htmlFor="niche_id">Niche</Label><select id="niche_id" name="niche_id" required className={selectClass}><option value="">Select niche</option>{data.niches.map(n => <option key={n.id} value={n.id}>{n.name} ({n.mode})</option>)}</select></div>
        <div><Label htmlFor="name">Name</Label><Input id="name" name="name" required /></div>
      </Panel>
      <EditableRows table="categories" rows={data.categories} data={data} refresh={refresh} />
    </>
  );
}

function SubcategoriesPanel({ data, refresh }: { data: TaxData; refresh: () => void }) {
  const { busy, error, message, run } = usePanelAction(async (f) => {
    const r = await supabase.from('subcategories').insert({ category_id: get(f, 'category_id'), name: get(f, 'name'), slug: slugify(get(f, 'name')), sort_order: data.subcategories.length + 1 });
    if (r.error) throw r.error;
  }, refresh);
  
  return (
    <>
      <Panel title="Create subcategory / product type" onSubmit={run} busy={busy} error={error} message={message} submitLabel="Create subcategory">
        <div><Label htmlFor="category_id">Category</Label><select id="category_id" name="category_id" required className={selectClass}><option value="">Select category</option>{data.categories.map(c => <option key={c.id} value={c.id}>{data.niches.find(n => n.id === c.niche_id)?.name} → {c.name}</option>)}</select></div>
        <div><Label htmlFor="name">Name</Label><Input id="name" name="name" required /></div>
      </Panel>
      <EditableRows table="subcategories" rows={data.subcategories} data={data} refresh={refresh} />
    </>
  );
}

function FamiliesPanel({ data, refresh }: { data: TaxData; refresh: () => void }) {
  const [categoryId,setCategoryId] = useState('');
  const { busy,error,message,run } = usePanelAction(async f => {
    const r = await supabase.from('catalogue_families').insert({ category_id:get(f,'category_id'), subcategory_id:get(f,'subcategory_id') || null, name:get(f,'name'), slug:slugify(get(f,'name')), sort_order:data.families.length+1 }); if(r.error) throw r.error;
  },refresh);
  return <><Panel title="Create catalogue family" onSubmit={run} busy={busy} error={error} message={message} submitLabel="Create family">
    <div><Label htmlFor="family-category">Category</Label><select id="family-category" name="category_id" required className={selectClass} value={categoryId} onChange={e=>setCategoryId(e.target.value)}><option value="">Select category</option>{data.categories.map(c=><option key={c.id} value={c.id}>{c.name}</option>)}</select></div>
    <div><Label htmlFor="family-subcategory">Subcategory</Label><select key={categoryId} id="family-subcategory" name="subcategory_id" className={selectClass}><option value="">Whole category</option>{data.subcategories.filter(c=>c.category_id===categoryId).map(c=><option key={c.id} value={c.id}>{c.name}</option>)}</select></div>
    <div><Label htmlFor="family-name">Family name</Label><Input id="family-name" name="name" required /></div>
  </Panel><EditableRows table="catalogue_families" rows={data.families} data={data} refresh={refresh} /></>;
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
      min_value: get(f,'min_value') ? Number(get(f,'min_value')) : null,
      max_value: get(f,'max_value') ? Number(get(f,'max_value')) : null,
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
        <div className="grid grid-cols-2 gap-3"><div><Label htmlFor="min-value">Minimum</Label><Input id="min-value" name="min_value" type="number" step="any" /></div><div><Label htmlFor="max-value">Maximum</Label><Input id="max-value" name="max_value" type="number" step="any" /></div></div>
        <label className="flex items-center gap-2 text-sm"><input type="checkbox" name="is_required" /> Required to publish</label>
        <label className="flex items-center gap-2 text-sm"><input type="checkbox" name="is_filterable" defaultChecked /> Filterable in search</label>
      </Panel>
      <EditableRows table="attribute_definitions" rows={attrs} data={data} refresh={refresh} />
    </>
  );
}

type EditableTable = 'niches' | 'categories' | 'subcategories' | 'catalogue_families' | 'attribute_definitions';
function EditableRows({ table,rows,data,refresh }: { table:EditableTable; rows:any[]; data:TaxData; refresh:()=>void }) {
 const [selected,setSelected] = useState<any>(null); const [error,setError]=useState(''); const [busy,setBusy]=useState(false);
 const update = async (id:string,payload:any) => { setBusy(true);setError('');try {const r=await supabase.from(table).update(payload).eq('id',id).select('id').single();if(r.error)throw r.error;refresh();}catch(x){setError(parseDbError(x).message);}finally{setBusy(false);} };
 return <div className="mt-4 space-y-3">
 {rows.map(r=><div key={r.id} className="flex flex-wrap items-center justify-between gap-2 border-b py-3"><div className="min-w-0"><p className="font-semibold">{r.name ?? r.label}</p><p className="text-xs text-muted-foreground">{r.category_id ? data.categories.find(c=>c.id===r.category_id)?.name : r.niche_id ? data.niches.find(n=>n.id===r.niche_id)?.name : r.mode} · {r.is_active ? 'Active' : 'Inactive'}</p></div><div className="flex gap-2"><Button size="sm" variant="outline" disabled={busy} onClick={()=>setSelected(r)}>Edit</Button><Button size="sm" variant="ghost" disabled={busy} onClick={()=>void update(r.id,{is_active:!r.is_active})}>{r.is_active ? 'Deactivate' : 'Activate'}</Button></div></div>)}
 {!rows.length && <p className="text-sm text-muted-foreground">None yet.</p>}
 {selected && <form key={selected.id} className="space-y-3 border-t py-4" onSubmit={async e=>{
 e.preventDefault();const f=new FormData(e.currentTarget);const payload:any={is_active:f.get('active')==='on',sort_order:Number(get(f,'order'))};
 if(table==='attribute_definitions') Object.assign(payload,{label:get(f,'name'),key:get(f,'key'),data_type:get(f,'type'),is_required:f.get('required')==='on',is_filterable:f.get('filterable')==='on',options:get(f,'options') ? get(f,'options').split(',').map(v=>v.trim()).filter(Boolean):null,unit:get(f,'unit') || null,min_value:get(f,'min') ? Number(get(f,'min')):null,max_value:get(f,'max') ? Number(get(f,'max')):null});
 else Object.assign(payload,{name:get(f,'name'),slug:get(f,'slug')});
 if(table==='niches') Object.assign(payload,{mode:get(f,'mode'),description:get(f,'description') || null});
 if(table==='categories') payload.niche_id=get(f,'parent');
 if(table==='subcategories' || table==='catalogue_families' || table==='attribute_definitions') payload.category_id=get(f,'parent');
 if(table==='catalogue_families' || table==='attribute_definitions') payload.subcategory_id=get(f,'sub') || null;
 await update(selected.id,payload);
 }}>
 <h3 className="font-bold">Edit {selected.name ?? selected.label}</h3><div><Label htmlFor="edit-name">Name</Label><Input id="edit-name" name="name" defaultValue={selected.name ?? selected.label} required /></div>
 {table!=='attribute_definitions' && <div><Label htmlFor="edit-slug">Unique slug</Label><Input id="edit-slug" name="slug" defaultValue={selected.slug} required /></div>}
 {table==='niches' && <><Label htmlFor="edit-mode">Mode</Label><select id="edit-mode" name="mode" defaultValue={selected.mode} className={selectClass}><option value="product">Products</option><option value="service">Services</option></select><Label htmlFor="edit-description">Description</Label><Input id="edit-description" name="description" defaultValue={selected.description ?? ''} /></>}
 {table!=='niches' && <><Label htmlFor="edit-parent">{table==='categories' ? 'Niche' : 'Category'}</Label><select id="edit-parent" name="parent" className={selectClass} required value={selected.niche_id ?? selected.category_id} onChange={e=>setSelected({...selected,...(table==='categories' ? {niche_id:e.target.value} : {category_id:e.target.value,subcategory_id:null})})}>{(table==='categories' ? data.niches : data.categories).map(c=><option key={c.id} value={c.id}>{c.name}</option>)}</select></>}
 {(table==='catalogue_families' || table==='attribute_definitions') && <><Label htmlFor="edit-sub">Subcategory</Label><select id="edit-sub" name="sub" className={selectClass} value={selected.subcategory_id ?? ''} onChange={e=>setSelected({...selected,subcategory_id:e.target.value})}><option value="">Whole category</option>{data.subcategories.filter(c=>c.category_id===selected.category_id).map(c=><option key={c.id} value={c.id}>{c.name}</option>)}</select></>}
 {table==='attribute_definitions' && <><Label htmlFor="edit-key">Stable key</Label><Input id="edit-key" name="key" defaultValue={selected.key} required /><Label htmlFor="edit-type">Input type</Label><select id="edit-type" name="type" className={selectClass} defaultValue={selected.data_type}>{ATTR_TYPES.map(t=><option key={t}>{t}</option>)}</select><Label htmlFor="edit-options">Options</Label><Input id="edit-options" name="options" defaultValue={selected.options?.join(', ') ?? ''} /><Label htmlFor="edit-unit">Unit</Label><Input id="edit-unit" name="unit" defaultValue={selected.unit ?? ''} /><div className="grid grid-cols-2 gap-3"><Input aria-label="Minimum" name="min" type="number" step="any" defaultValue={selected.min_value ?? ''} /><Input aria-label="Maximum" name="max" type="number" step="any" defaultValue={selected.max_value ?? ''} /></div><label className="flex items-center gap-2 text-sm"><input name="required" type="checkbox" defaultChecked={selected.is_required} />Required to publish</label><label className="flex items-center gap-2 text-sm"><input name="filterable" type="checkbox" defaultChecked={selected.is_filterable} />Filterable</label></>}
 <Label htmlFor="edit-order">Display order</Label><Input id="edit-order" name="order" type="number" defaultValue={selected.sort_order} /><label className="flex items-center gap-2 text-sm"><input name="active" type="checkbox" defaultChecked={selected.is_active} />Active</label>
 {(table==='categories' || table==='attribute_definitions') && <><Label htmlFor="catalogue-image">Catalogue image</Label><Input id="catalogue-image" type="file" accept="image/jpeg,image/png,image/webp" disabled={busy} onChange={async e=>{const file=e.target.files?.[0];if(!file)return;setBusy(true);setError('');try {await uploadMedia({target:{kind:table==='categories'?'category':'attribute',id:selected.id},file});refresh();}catch(x){setError(parseDbError(x).message);}finally{setBusy(false);e.target.value='';}}} /></>}
 <div className="flex gap-2"><Button type="submit" disabled={busy}>Save changes</Button><Button variant="ghost" type="button" onClick={()=>setSelected(null)}>Close editor</Button></div>
 </form>}
 {error && <p role="alert" className="text-sm text-destructive">{error}</p>}
 </div>;
}
