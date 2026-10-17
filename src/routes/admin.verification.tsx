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

export const Route = createFileRoute('/admin/verification')({
  head: () => pageHead('Verification management', 'Review seller verification requests.', { noindex: true }),
  component: VerificationPage,
});

function VerificationPage() {
  const [state, setState] = useState('submitted'); const [page, setPage] = useState(0);
  const { data, error } = useQuery({
    queryKey: ['admin-verification', state, page], placeholderData: keepPreviousData,
    queryFn: async () => {
      let r = supabase.from('verification_requests').select('id,seller_id,evidence,status,workflow_state,review_note,created_at,reviewed_at,seller:sellers(storefronts(display_name,slug))', { count: 'exact' });
      if (state) r = r.eq('workflow_state', state);
      const res = await r.order('created_at', { ascending: false }).range(page * PAGE_SIZE, page * PAGE_SIZE + PAGE_SIZE - 1);
      if (res.error) throw res.error; return { rows: res.data as any[], total: res.count ?? 0 };
    },
  });
  return (
    <main>
      <AdminHeader title="Verification Management" description="Approve, reject or request changes. Decisions are written to immutable verification history and notify the seller." />
      <select aria-label="Workflow state" className={`${adminSelect} mb-4`} value={state} onChange={e => { setState(e.target.value); setPage(0); }}>
        <option value="">All</option><option value="submitted">Submitted</option><option value="changes_requested">Changes requested</option><option value="approved">Approved</option><option value="rejected">Rejected</option>
      </select>
      {error && <p role="alert" className="text-sm text-destructive">{parseDbError(error).message}</p>}
      <ul className="divide-y rounded-xl border bg-card">
        {data?.rows.map(r => <Row key={r.id} r={r} />)}
        {data && !data.rows.length && <li className="px-4 py-8 text-center text-sm text-muted-foreground">No verification requests in this state.</li>}
      </ul>
      {data && <Pager page={page} total={data.total} size={PAGE_SIZE} onPage={setPage} />}
    </main>
  );
}

function Row({ r }: { r: any }) {
  const qc = useQueryClient(); const [reason, setReason] = useState(''); const [busy, setBusy] = useState(false); const [err, setErr] = useState('');
  const decide = async (d: string) => {
    setBusy(true); setErr(''); const res = await supabase.rpc('review_verification', { p_request: r.id, p_decision: d, p_reason: reason }); setBusy(false);
    if (res.error) setErr(parseDbError(res.error).message); else void qc.invalidateQueries({ queryKey: ['admin-verification'] });
  };
  return (
    <li className="space-y-2 px-4 py-3 text-sm">
      <p className="font-semibold">{r.seller?.storefronts?.display_name ?? r.seller_id} <span className="text-xs text-muted-foreground">· {r.workflow_state} · {fmtDate(r.created_at)}</span></p>
      <pre className="max-h-32 overflow-auto rounded bg-secondary p-2 text-xs">{JSON.stringify(r.evidence, null, 2)}</pre>
      {r.review_note && <p className="text-xs text-muted-foreground">Last note: {r.review_note}</p>}
      {!['approved', 'rejected'].includes(r.workflow_state) && <>
        <Input aria-label="Decision reason" placeholder="Reason (required)" value={reason} onChange={e => setReason(e.target.value)} />
        <div className="flex flex-wrap gap-2">
          <Button size="sm" disabled={busy} onClick={() => void decide('approved')}>Approve</Button>
          <Button size="sm" variant="outline" disabled={busy} onClick={() => void decide('changes_requested')}>Request changes</Button>
          <Button size="sm" variant="outline" disabled={busy} onClick={() => void decide('rejected')}>Reject</Button>
        </div>
      </>}
      {err && <p role="alert" className="text-sm text-destructive">{err}</p>}
    </li>
  );
}
