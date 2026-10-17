import { createFileRoute } from '@tanstack/react-router';
import { useState } from 'react';
import { keepPreviousData, useQuery, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { AdminHeader, Pager, adminSelect } from '@/components/AdminUI';
import { PAGE_SIZE, fmtDate } from '@/lib/admin';
import { parseDbError } from '@/lib/db-errors';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/admin/users')({
  head: () => pageHead('Users and sellers', 'Manage accounts, sellers and plans.', { noindex: true }),
  component: UsersPage,
});

function UsersPage() {
  const [q, setQ] = useState(''); const [page, setPage] = useState(0);
  const { data, error } = useQuery({
    queryKey: ['admin-accounts', q, page], placeholderData: keepPreviousData,
    queryFn: async () => { const r = await supabase.rpc('admin_list_accounts', { p_q: q, p_limit: PAGE_SIZE, p_offset: page * PAGE_SIZE }); if (r.error) throw r.error; return r.data ?? []; },
  });
  const { data: plans = [] } = useQuery({ queryKey: ['admin-plans-active'], queryFn: async () => (await supabase.from('plans').select('id,name').eq('is_active', true).order('sort_order')).data ?? [] });
  return (
    <main>
      <AdminHeader title="User and Seller Management" description="Accounts, seller identities, status and plan assignment. Suspensions and plan changes require a reason and are audited." />
      <Input aria-label="Search accounts" placeholder="Search email, name or showroom" value={q} onChange={e => { setQ(e.target.value); setPage(0); }} className="mb-4 max-w-sm" />
      {error && <p role="alert" className="text-sm text-destructive">{parseDbError(error).message}</p>}
      <ul className="divide-y rounded-xl border bg-card">
        {data?.map(u => <AccountRow key={u.user_id} u={u} plans={plans} />)}
        {data && !data.length && <li className="px-4 py-8 text-center text-sm text-muted-foreground">No accounts found.</li>}
      </ul>
      {data && <Pager page={page} total={Number(data[0]?.total_count ?? 0)} size={PAGE_SIZE} onPage={setPage} />}
    </main>
  );
}

function AccountRow({ u, plans }: { u: any; plans: { id: string; name: string }[] }) {
  const qc = useQueryClient();
  const [reason, setReason] = useState(''); const [plan, setPlan] = useState(''); const [months, setMonths] = useState('12');
  const [busy, setBusy] = useState(false); const [err, setErr] = useState(''); const [msg, setMsg] = useState(''); const [open, setOpen] = useState(false);
  const run = async (fn: () => PromiseLike<{ error: unknown }>, done: string) => {
    setBusy(true); setErr(''); setMsg(''); const r = await fn(); setBusy(false);
    if (r.error) setErr(parseDbError(r.error).message); else { setMsg(done); void qc.invalidateQueries({ queryKey: ['admin-accounts'] }); }
  };
  const expires = () => { const d = new Date(); d.setMonth(d.getMonth() + Math.max(1, Number(months) || 1)); return d.toISOString(); };
  return (
    <li className="px-4 py-3 text-sm">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="min-w-0">
          <p className="truncate font-semibold">{u.display_name || u.email} {u.is_admin && <span className="text-xs text-primary">· admin</span>}</p>
          <p className="truncate text-xs text-muted-foreground">{u.email} · joined {fmtDate(u.created_at)}</p>
          <p className="text-xs text-muted-foreground">{u.seller_id ? `${u.mode === 'service' ? 'Service provider' : 'Product seller'} · ${u.store_name ?? 'no showroom'} · ${u.seller_status} · plan: ${u.plan_name ?? 'default'}` : 'Buyer account'}</p>
        </div>
        {u.seller_id && <Button size="sm" variant="outline" onClick={() => setOpen(!open)}>{open ? 'Close' : 'Manage'}</Button>}
      </div>
      {open && u.seller_id && (
        <div className="mt-3 space-y-3 rounded-lg border p-3">
          <Input aria-label="Reason" placeholder="Reason (required)" value={reason} onChange={e => setReason(e.target.value)} />
          <div className="flex flex-wrap gap-2">
            {u.seller_status === 'active'
              ? <Button size="sm" variant="outline" disabled={busy} onClick={() => void run(() => supabase.rpc('admin_set_seller_status', { p_seller: u.seller_id, p_status: 'suspended', p_reason: reason }), 'Seller suspended')}>Suspend seller</Button>
              : <Button size="sm" disabled={busy} onClick={() => void run(() => supabase.rpc('admin_set_seller_status', { p_seller: u.seller_id, p_status: 'active', p_reason: reason }), 'Seller reactivated')}>Reactivate seller</Button>}
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <select aria-label="Plan" className={adminSelect} value={plan} onChange={e => setPlan(e.target.value)}><option value="">Choose plan</option>{plans.map(p => <option key={p.id} value={p.id}>{p.name}</option>)}</select>
            <Input aria-label="Months" type="number" min={1} className="w-24" value={months} onChange={e => setMonths(e.target.value)} />
            <span className="text-xs text-muted-foreground">months</span>
            <Button size="sm" disabled={busy || !plan} onClick={() => void run(() => supabase.rpc('admin_subscription_change', { p_seller: u.seller_id, p_plan: plan, p_expires: expires(), p_reason: reason }), 'Plan assigned')}>Assign plan</Button>
          </div>
          {err && <p role="alert" className="text-sm text-destructive">{err}</p>}
          {msg && <p role="status" className="text-sm text-primary">{msg}</p>}
        </div>
      )}
    </li>
  );
}
