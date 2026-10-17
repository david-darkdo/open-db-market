import { createFileRoute } from '@tanstack/react-router';
import { useState } from 'react';
import { keepPreviousData, useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { Input } from '@/components/ui/input';
import { AdminHeader, Pager, adminSelect } from '@/components/AdminUI';
import { PAGE_SIZE, fmtDate } from '@/lib/admin';
import { parseDbError } from '@/lib/db-errors';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/admin/audit')({
  head: () => pageHead('Activity and audit logs', 'Immutable record of marketplace and administrative actions.', { noindex: true }),
  component: AuditPage,
});

function AuditPage() {
  const [action, setAction] = useState(''); const [entity, setEntity] = useState(''); const [page, setPage] = useState(0);
  const { data, error } = useQuery({
    queryKey: ['admin-audit', action, entity, page], placeholderData: keepPreviousData,
    queryFn: async () => {
      let r = supabase.from('audit_log').select('id,actor_id,action,entity_type,entity_id,details,created_at', { count: 'exact' });
      if (action) r = r.ilike('action', `%${action}%`);
      if (entity) r = r.eq('entity_type', entity);
      const res = await r.order('created_at', { ascending: false }).range(page * PAGE_SIZE, page * PAGE_SIZE + PAGE_SIZE - 1);
      if (res.error) throw res.error; return { rows: res.data ?? [], total: res.count ?? 0 };
    },
  });
  return (
    <main>
      <AdminHeader title="Activity and Audit Logs" description="Written only by database triggers and authorized functions; no one can edit or delete entries." />
      <div className="mb-4 flex flex-wrap gap-2">
        <Input aria-label="Filter action" placeholder="Action contains… (e.g. published, admin)" value={action} onChange={e => { setAction(e.target.value); setPage(0); }} className="max-w-xs" />
        <select aria-label="Entity" className={adminSelect} value={entity} onChange={e => { setEntity(e.target.value); setPage(0); }}>
          {['', 'profile', 'seller', 'sellers', 'listings', 'listing', 'services', 'service', 'plans', 'plan_entitlements', 'seller_subscriptions', 'categories', 'niches', 'subcategories', 'catalogue_families', 'attribute_definitions', 'app_settings'].map(e => <option key={e} value={e}>{e || 'All entities'}</option>)}
        </select>
      </div>
      {error && <p role="alert" className="text-sm text-destructive">{parseDbError(error).message}</p>}
      <ul className="divide-y rounded-xl border bg-card text-sm">
        {data?.rows.map(r => (
          <li key={r.id} className="px-4 py-2">
            <div className="flex flex-wrap justify-between gap-2"><span className="font-semibold">{r.action}</span><span className="text-xs text-muted-foreground">{fmtDate(r.created_at)}</span></div>
            <p className="truncate text-xs text-muted-foreground">{r.entity_type} {r.entity_id?.slice(0, 8)} · actor {r.actor_id?.slice(0, 8) ?? 'system'} · {JSON.stringify(r.details)}</p>
          </li>
        ))}
        {data && !data.rows.length && <li className="px-4 py-8 text-center text-muted-foreground">No entries.</li>}
      </ul>
      {data && <Pager page={page} total={data.total} size={PAGE_SIZE} onPage={setPage} />}
    </main>
  );
}
