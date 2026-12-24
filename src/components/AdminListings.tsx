import { useState } from 'react';
import { keepPreviousData, useQuery, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { parseDbError } from '@/lib/db-errors';
import { signedUrls } from '@/lib/seller';
import { formatMoney } from '@/lib/format';
import { PAGE_SIZE, fmtDate } from '@/lib/admin';
import { Pager, adminSelect } from '@/components/AdminUI';

type Kind = 'listing' | 'service';
const STATUSES = ['', 'draft', 'published', 'archived', 'rejected'] as const;

export function AdminListings({ kind }: { kind: Kind }) {
  const table = kind === 'listing' ? 'listings' : 'services';
  const sellerFk = kind === 'listing' ? 'listings_seller_id_fkey' : 'services_seller_id_fkey';
  const [q, setQ] = useState(''); const [seller, setSeller] = useState(''); const [city, setCity] = useState('');
  const [status, setStatus] = useState(''); const [category, setCategory] = useState(''); const [page, setPage] = useState(0);
  const [open, setOpen] = useState<string | null>(null);
  const { data: cats = [] } = useQuery({ queryKey: ['admin-cats', kind], queryFn: async () => (await supabase.from('categories').select('id,name,niche:niches!inner(mode)').eq('niche.mode', kind === 'listing' ? 'product' : 'service').order('name')).data ?? [] });
  const key = ['admin-listings', kind, q, seller, city, status, category, page];
  const { data, isLoading, error } = useQuery({
    queryKey: key, placeholderData: keepPreviousData,
    queryFn: async () => {
      let r = supabase.from(table).select(`id,title,slug,status,amount,currency_code,city,created_at,updated_at,published_at,moderation_note,category:categories(name),seller:sellers!${sellerFk}!inner(id,status,storefronts!inner(display_name,slug))`, { count: 'exact' });
      if (q) r = r.ilike('title', `%${q}%`);
      if (seller) r = r.ilike('seller.storefronts.display_name', `%${seller}%`);
      if (city) r = r.ilike('city', `%${city}%`);
      if (status) r = r.eq('status', status as 'draft');
      if (category) r = r.eq('category_id', category);
      const res = await r.order('updated_at', { ascending: false }).range(page * PAGE_SIZE, page * PAGE_SIZE + PAGE_SIZE - 1);
      if (res.error) throw res.error;
      return { rows: (res.data ?? []) as any[], total: res.count ?? 0 };
    },
  });
  const reset = (fn: () => void) => { fn(); setPage(0); };
  return (
    <div>
      <div className="mb-4 grid gap-2 sm:grid-cols-5">
        <Input aria-label="Search title" placeholder={kind === 'listing' ? 'Product name' : 'Service name'} value={q} onChange={e => reset(() => setQ(e.target.value))} />
        <Input aria-label="Search seller" placeholder="Seller" value={seller} onChange={e => reset(() => setSeller(e.target.value))} />
        <Input aria-label="Search location" placeholder="City" value={city} onChange={e => reset(() => setCity(e.target.value))} />
        <select aria-label="Category" className={adminSelect} value={category} onChange={e => reset(() => setCategory(e.target.value))}><option value="">All categories</option>{cats.map((c: any) => <option key={c.id} value={c.id}>{c.name}</option>)}</select>
        <select aria-label="Status" className={adminSelect} value={status} onChange={e => reset(() => setStatus(e.target.value))}>{STATUSES.map(s => <option key={s} value={s}>{s || 'All statuses'}</option>)}</select>
      </div>
      {isLoading && <p className="text-sm text-muted-foreground">Loading…</p>}
      {error && <p role="alert" className="text-sm text-destructive">{parseDbError(error).message}</p>}
      <ul className="divide-y rounded-xl border bg-card">
        {data?.rows.map(r => (
          <li key={r.id} className="px-4 py-3 text-sm">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div className="min-w-0">
                <p className="truncate font-semibold">{r.title}</p>
                <p className="text-xs text-muted-foreground">{r.seller?.storefronts?.display_name ?? '—'}{r.seller?.status === 'suspended' ? ' (seller suspended)' : ''} · {r.category?.name} · {r.city ?? 'No city'} · {r.amount != null ? formatMoney(r.amount, r.currency_code) : 'No price'}</p>
                <p className="text-xs text-muted-foreground">Created {fmtDate(r.created_at)} · Updated {fmtDate(r.updated_at)}</p>
              </div>
              <div className="flex items-center gap-2"><span className="rounded-full bg-secondary px-2 py-0.5 text-xs font-semibold">{r.status}</span><Button size="sm" variant="outline" onClick={() => setOpen(open === r.id ? null : r.id)}>{open === r.id ? 'Close' : 'Inspect'}</Button></div>
            </div>
            {open === r.id && <Detail kind={kind} row={r} />}
          </li>
        ))}
        {data && !data.rows.length && <li className="px-4 py-8 text-center text-sm text-muted-foreground">No matching {kind === 'listing' ? 'products' : 'services'}.</li>}
      </ul>
      {data && <Pager page={page} total={data.total} size={PAGE_SIZE} onPage={setPage} />}
    </div>
  );
}

function Detail({ kind, row }: { kind: Kind; row: any }) {
  const qc = useQueryClient();
  const [note, setNote] = useState(row.moderation_note ?? ''); const [busy, setBusy] = useState(false); const [msg, setMsg] = useState(''); const [err, setErr] = useState('');
  const { data } = useQuery({
    queryKey: ['admin-listing-detail', kind, row.id],
    queryFn: async () => {
      const [attrs, media] = kind === 'listing'
        ? await Promise.all([
          supabase.from('listing_attribute_values').select('value_text,value_number,value_bool,attr:attribute_definitions(label,unit)').eq('listing_id', row.id),
          supabase.from('listing_media').select('role,position,media:media_assets(storage_path,kind)').eq('listing_id', row.id).order('position'),
        ])
        : await Promise.all([
          supabase.from('service_attribute_values').select('value_text,value_number,value_bool,attr:attribute_definitions(label,unit)').eq('service_id', row.id),
          supabase.from('service_media').select('position,media:media_assets(storage_path,kind)').eq('service_id', row.id).order('position'),
        ]);
      const m = (media.data ?? []) as any[];
      const urls = await signedUrls(m.map(x => x.media?.storage_path ?? '').filter(Boolean));
      return { attrs: (attrs.data ?? []) as any[], media: m.map(x => ({ ...x, url: urls[x.media?.storage_path ?? ''] })) };
    },
  });
  const act = async (action: string) => {
    setBusy(true); setErr(''); setMsg('');
    const r = await supabase.rpc('admin_moderate', { p_kind: kind, p_id: row.id, p_action: action, p_note: note });
    setBusy(false);
    if (r.error) setErr(parseDbError(r.error).message); else { setMsg(`Status is now ${r.data}`); void qc.invalidateQueries({ queryKey: ['admin-listings', kind] }); }
  };
  return (
    <div className="mt-3 space-y-3 rounded-lg border p-3">
      <div className="flex flex-wrap gap-2">{data?.media.map((m, i) => m.url ? (m.media?.kind === 'video' ? <video key={i} src={m.url} className="h-20 w-28 rounded object-cover" muted /> : <img key={i} src={m.url} alt={m.role ?? 'media'} className="h-20 w-20 rounded object-cover" />) : <span key={i} className="grid h-20 w-20 place-items-center rounded bg-secondary text-[10px] text-muted-foreground">legacy</span>)}{data && !data.media.length && <span className="text-xs text-muted-foreground">No media attached.</span>}</div>
      <dl className="grid grid-cols-2 gap-x-4 gap-y-1 text-xs">{data?.attrs.map((a, i) => <div key={i} className="contents"><dt className="text-muted-foreground">{a.attr?.label}</dt><dd>{a.value_text?.split('|').join(', ') ?? (a.value_number != null ? `${a.value_number}${a.attr?.unit ? ' ' + a.attr.unit : ''}` : a.value_bool ? 'Yes' : 'No')}</dd></div>)}</dl>
      <Input aria-label="Moderation reason" placeholder="Reason (required to reject or suspend)" value={note} onChange={e => setNote(e.target.value)} />
      <div className="flex flex-wrap gap-2">
        {row.status !== 'published' && <Button size="sm" disabled={busy} onClick={() => void act(row.status === 'archived' ? 'restore' : 'approve')}>{row.status === 'archived' ? 'Restore' : 'Approve & publish'}</Button>}
        {row.status !== 'rejected' && <Button size="sm" variant="outline" disabled={busy} onClick={() => void act('reject')}>Reject</Button>}
        {row.status === 'published' && <Button size="sm" variant="outline" disabled={busy} onClick={() => void act('suspend')}>Suspend</Button>}
        {row.status !== 'draft' && <Button size="sm" variant="ghost" disabled={busy} onClick={() => void act('revert_draft')}>Return to draft</Button>}
      </div>
      {err && <p role="alert" className="text-sm text-destructive">{err}</p>}
      {msg && <p role="status" className="text-sm text-primary">{msg}</p>}
    </div>
  );
}
