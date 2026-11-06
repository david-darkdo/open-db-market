import { createFileRoute, Link } from '@tanstack/react-router';
import { useState } from 'react';
import { keepPreviousData, useQuery, useQueryClient } from '@tanstack/react-query';
import { BadgeCheck, Building2, Clock, ExternalLink, FileText, ShieldAlert } from 'lucide-react';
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

const STATE_META: Record<string, { label: string; badgeClass: string }> = {
  pending: { label: 'Pending review', badgeClass: 'bg-amber-500/15 text-amber-700 border-amber-500/30' },
  changes_requested: { label: 'Requires resubmission', badgeClass: 'bg-amber-500/20 text-amber-800 border-amber-500/40' },
  approved: { label: 'Approved', badgeClass: 'bg-emerald-500/15 text-emerald-700 border-emerald-500/30' },
  rejected: { label: 'Rejected', badgeClass: 'bg-destructive/15 text-destructive border-destructive/30' },
};

function VerificationPage() {
  const [state, setState] = useState('pending');
  const [page, setPage] = useState(0);
  const { data, error } = useQuery({
    queryKey: ['admin-verification', state, page],
    placeholderData: keepPreviousData,
    queryFn: async () => {
      let r = supabase
        .from('verification_requests')
        .select(
          'id,seller_id,evidence,status,workflow_state,review_note,created_at,reviewed_at,seller:sellers(mode,whatsapp_e164,is_verified,storefronts(display_name,slug,city,state))',
          { count: 'exact' }
        );
      if (state) r = r.eq('workflow_state', state);
      const res = await r
        .order('created_at', { ascending: false })
        .range(page * PAGE_SIZE, page * PAGE_SIZE + PAGE_SIZE - 1);
      if (res.error) throw res.error;
      return { rows: res.data as any[], total: res.count ?? 0 };
    },
  });

  return (
    <main className="space-y-4">
      <AdminHeader
        title="Verification & Trust Queue"
        description="Review seller business verification evidence, approve qualified merchants, request resubmission, or reject invalid applications. Every decision writes an immutable audit trail."
      />

      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex flex-wrap items-center gap-2">
          {(['pending', 'changes_requested', 'approved', 'rejected', ''] as const).map((s) => (
            <button
              key={s || 'all'}
              type="button"
              onClick={() => {
                setState(s);
                setPage(0);
              }}
              className={`rounded-full px-3.5 py-1.5 text-xs font-semibold transition ${
                state === s
                  ? 'bg-primary text-primary-foreground shadow-2xs'
                  : 'border bg-card text-muted-foreground hover:text-foreground'
              }`}
            >
              {s === ''
                ? 'All Requests'
                : s === 'pending'
                  ? 'Pending Review'
                  : s === 'changes_requested'
                    ? 'Requires Resubmission'
                    : s === 'approved'
                      ? 'Approved'
                      : 'Rejected'}
            </button>
          ))}
        </div>

        <select
          aria-label="Workflow state"
          className={adminSelect}
          value={state}
          onChange={(e) => {
            setState(e.target.value);
            setPage(0);
          }}
        >
          <option value="">All statuses</option>
          <option value="pending">Pending review</option>
          <option value="changes_requested">Requires resubmission</option>
          <option value="approved">Approved</option>
          <option value="rejected">Rejected</option>
        </select>
      </div>

      {error && <p role="alert" className="text-sm text-destructive">{parseDbError(error).message}</p>}

      <ul className="space-y-3">
        {data?.rows.map((r) => (
          <Row key={r.id} r={r} />
        ))}
        {data && !data.rows.length && (
          <li className="rounded-xl border bg-card px-4 py-10 text-center text-sm text-muted-foreground">
            No verification requests in this workflow state.
          </li>
        )}
      </ul>

      {data && <Pager page={page} total={data.total} size={PAGE_SIZE} onPage={setPage} />}
    </main>
  );
}

function Row({ r }: { r: any }) {
  const qc = useQueryClient();
  const [reason, setReason] = useState('');
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState('');

  const sfRaw = r.seller?.storefronts;
  const sf = Array.isArray(sfRaw) ? sfRaw[0] : sfRaw;
  const displayName = sf?.display_name ?? r.seller_id;
  const slug = sf?.slug;
  const location = [sf?.city, sf?.state].filter(Boolean).join(', ');
  const ev = (r.evidence && typeof r.evidence === 'object' ? r.evidence : {}) as Record<string, any>;
  const meta = STATE_META[r.workflow_state] ?? {
    label: r.workflow_state,
    badgeClass: 'bg-secondary text-muted-foreground',
  };

  const decide = async (d: string) => {
    if (!reason.trim()) {
      setErr('Please provide a decision reason for the verification log.');
      return;
    }
    setBusy(true);
    setErr('');
    const res = await supabase.rpc('review_verification', {
      p_request: r.id,
      p_decision: d,
      p_reason: reason.trim(),
    });
    setBusy(false);
    if (res.error) setErr(parseDbError(res.error).message);
    else {
      setReason('');
      void qc.invalidateQueries({ queryKey: ['admin-verification'] });
    }
  };

  return (
    <li className="rounded-xl border bg-card p-5 text-sm shadow-2xs space-y-3">
      <div className="flex flex-wrap items-start justify-between gap-2">
        <div>
          <div className="flex flex-wrap items-center gap-2">
            <Building2 className="size-4 text-primary" />
            <span className="font-display text-base font-bold">{displayName}</span>
            {r.seller?.mode && (
              <span className="rounded-full bg-secondary px-2 py-0.5 text-[10px] font-semibold uppercase">
                {r.seller.mode === 'service' ? 'Service Provider' : 'Product Seller'}
              </span>
            )}
            <span className={`inline-flex items-center gap-1 rounded-full border px-2.5 py-0.5 text-xs font-semibold ${meta.badgeClass}`}>
              {r.workflow_state === 'approved' && <BadgeCheck className="size-3" />}
              {r.workflow_state === 'pending' && <Clock className="size-3" />}
              {r.workflow_state === 'rejected' && <ShieldAlert className="size-3" />}
              <span>{meta.label}</span>
            </span>
          </div>
          <p className="mt-1 text-xs text-muted-foreground">
            Submitted {fmtDate(r.created_at)}
            {location ? ` · Location: ${location}` : ''}
            {r.seller?.whatsapp_e164 ? ` · WhatsApp: ${r.seller.whatsapp_e164}` : ''}
          </p>
        </div>

        {slug && (
          <Button asChild variant="outline" size="sm">
            <Link to="/s/$slug" params={{ slug }} target="_blank">
              <ExternalLink className="size-3.5" />
              <span>Inspect Showroom</span>
            </Link>
          </Button>
        )}
      </div>

      {/* Structured Evidence Display */}
      <div className="grid gap-3 rounded-xl border bg-muted/25 p-3.5 text-xs sm:grid-cols-3">
        <div>
          <span className="font-semibold text-muted-foreground">Business Structure / Type</span>
          <p className="mt-0.5 font-medium text-foreground">{ev.business_type || 'Not specified'}</p>
        </div>
        <div>
          <span className="font-semibold text-muted-foreground">Registration / CAC / Trade ID</span>
          <p className="mt-0.5 font-mono font-medium text-foreground">{ev.registration_no || 'None provided'}</p>
        </div>
        <div>
          <span className="font-semibold text-muted-foreground">Reviewed At</span>
          <p className="mt-0.5 font-medium text-foreground">{r.reviewed_at ? fmtDate(r.reviewed_at) : 'Awaiting review'}</p>
        </div>
        {ev.notes && (
          <div className="sm:col-span-3 border-t pt-2.5">
            <span className="flex items-center gap-1 font-semibold text-muted-foreground">
              <FileText className="size-3.5 text-primary" />
              <span>Submitted Verification Notes &amp; Address</span>
            </span>
            <p className="mt-1 whitespace-pre-line text-foreground leading-relaxed">{ev.notes}</p>
          </div>
        )}
      </div>

      {r.review_note && (
        <div className="rounded-lg border bg-secondary/40 px-3 py-2 text-xs">
          <span className="font-bold text-muted-foreground">Last Admin Review Note: </span>
          <span className="text-foreground">{r.review_note}</span>
        </div>
      )}

      {!['approved', 'rejected'].includes(r.workflow_state) && (
        <div className="flex flex-col gap-2 border-t pt-3 sm:flex-row sm:items-center">
          <Input
            aria-label="Decision reason"
            placeholder="Enter review note / decision reason (required)..."
            value={reason}
            onChange={(e) => setReason(e.target.value)}
            className="flex-1"
          />
          <div className="flex flex-wrap gap-2">
            <Button size="sm" disabled={busy} onClick={() => void decide('approved')}>
              Approve &amp; Grant Badge
            </Button>
            <Button size="sm" variant="outline" disabled={busy} onClick={() => void decide('changes_requested')}>
              Request Resubmission
            </Button>
            <Button size="sm" variant="outline" disabled={busy} onClick={() => void decide('rejected')}>
              Reject
            </Button>
          </div>
        </div>
      )}
      {err && <p role="alert" className="text-xs font-medium text-destructive">{err}</p>}
    </li>
  );
}
