import { createFileRoute, Link } from '@tanstack/react-router';
import { useState } from 'react';
import { keepPreviousData, useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Check, ExternalLink, HeadphonesIcon, MapPin, MessageCircle, Phone, Search, X } from 'lucide-react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { pageHead } from '@/lib/seo';
import { parseDbError } from '@/lib/db-errors';
import {
  CS_DIRECTORIES, CS_OUTCOMES, CS_TEMPLATES, completeness, fetchContactHistory, fetchDirectory, inspectionChecklist,
  logContact, regionLabel, telUrl, useMyCustomerServiceAccess, whatsappChatUrl,
  type CsChannel, type CsDirectory, type CsDirectoryRow, type CsOutcome,
} from '@/lib/customer-service';

export const Route = createFileRoute('/_authenticated/customer-service')({
  head: () => pageHead('Customer Service', 'Customer Service workspace.', { noindex: true }),
  component: CustomerServicePage,
});

const LIMIT = 30;

function CustomerServicePage() {
  const access = useMyCustomerServiceAccess();
  const [dir, setDir] = useState<CsDirectory>('service_provider');
  const [q, setQ] = useState('');
  const [page, setPage] = useState(0);
  const [openId, setOpenId] = useState<string | null>(null);

  const list = useQuery({
    queryKey: ['cs-directory', dir, q, page],
    enabled: !!access.data?.is_agent,
    placeholderData: keepPreviousData,
    queryFn: () => fetchDirectory(dir, q.trim(), LIMIT, page * LIMIT),
  });

  if (access.isLoading) return <main className="mx-auto max-w-3xl p-4 text-sm text-muted-foreground">Loading…</main>;
  if (!access.data?.is_agent) {
    return (
      <main className="mx-auto max-w-3xl p-6 text-center">
        <HeadphonesIcon className="mx-auto size-8 text-muted-foreground" />
        <h1 className="mt-3 text-lg font-bold">Customer Service access required</h1>
        <p className="mt-1 text-sm text-muted-foreground">An administrator must assign you as a Customer Service agent.</p>
      </main>
    );
  }

  const rows = list.data ?? [];
  const total = rows[0]?.total_count ?? 0;
  const scope = [...access.data.city_names, ...access.data.region_names];

  return (
    <main className="mx-auto max-w-3xl space-y-4 p-4 pb-16">
      <header>
        <h1 className="flex items-center gap-2 text-xl font-bold"><HeadphonesIcon className="size-5 text-primary" />Customer Service</h1>
        <p className="mt-1 flex flex-wrap items-center gap-1 text-xs text-muted-foreground">
          <MapPin className="size-3.5" />Coverage: {access.data.country_codes.join(', ')}
          {scope.length > 0 ? ` · ${scope.join(', ')}` : ' · whole country'}
        </p>
      </header>

      <div role="tablist" className="grid grid-cols-3 gap-1 rounded-xl bg-secondary p-1">
        {CS_DIRECTORIES.map((d) => (
          <button key={d.id} role="tab" aria-selected={dir === d.id} type="button"
            onClick={() => { setDir(d.id); setPage(0); setOpenId(null); }}
            className={`rounded-lg px-2 py-2 text-xs font-semibold transition ${dir === d.id ? 'bg-background text-foreground shadow-xs' : 'text-muted-foreground'}`}>
            {d.label}
          </button>
        ))}
      </div>

      <div className="relative">
        <Search className="absolute left-3 top-1/2 size-4 -translate-y-1/2 text-muted-foreground" />
        <Input aria-label="Search directory" placeholder="Search name, email, showroom or city" value={q}
          onChange={(e) => { setQ(e.target.value); setPage(0); }} className="pl-9" />
      </div>

      {list.error && <p role="alert" className="text-sm text-destructive">{parseDbError(list.error).message}</p>}
      {list.isLoading && <p className="text-sm text-muted-foreground">Loading accounts…</p>}

      <ul className="divide-y rounded-xl border bg-card">
        {rows.map((r) => (
          <DirectoryRow key={r.user_id} r={r} open={openId === r.user_id} onToggle={() => setOpenId(openId === r.user_id ? null : r.user_id)} />
        ))}
        {!list.isLoading && rows.length === 0 && !list.error && (
          <li className="px-4 py-10 text-center text-sm text-muted-foreground">No accounts in your coverage area match.</li>
        )}
      </ul>

      {total > LIMIT && (
        <div className="flex items-center justify-between text-xs text-muted-foreground">
          <Button size="sm" variant="outline" disabled={page === 0} onClick={() => setPage(page - 1)}>Previous</Button>
          <span>Page {page + 1} of {Math.ceil(total / LIMIT)}</span>
          <Button size="sm" variant="outline" disabled={(page + 1) * LIMIT >= total} onClick={() => setPage(page + 1)}>Next</Button>
        </div>
      )}
    </main>
  );
}

function DirectoryRow({ r, open, onToggle }: { r: CsDirectoryRow; open: boolean; onToggle: () => void }) {
  const checks = inspectionChecklist(r);
  const pct = completeness(checks);
  const name = r.store_name || r.display_name || r.email || 'Unnamed account';
  return (
    <li>
      <button type="button" onClick={onToggle} aria-expanded={open} className="flex w-full items-center gap-3 px-4 py-3 text-left">
        <div className="min-w-0 flex-1">
          <p className="truncate text-sm font-semibold">{name}</p>
          <p className="truncate text-xs text-muted-foreground">{regionLabel(r)}{r.email ? ` · ${r.email}` : ''}</p>
          {r.last_contact_at && (
            <p className="text-[11px] text-muted-foreground">Last contact {new Date(r.last_contact_at).toLocaleDateString()} · {CS_OUTCOMES.find((o) => o.id === r.last_outcome)?.label ?? r.last_outcome}</p>
          )}
        </div>
        <div className="w-14 text-right">
          <span className={`text-xs font-bold ${pct >= 80 ? 'text-success' : pct >= 50 ? 'text-primary' : 'text-destructive'}`}>{pct}%</span>
          <div className="mt-1 h-1.5 rounded-full bg-secondary"><div className="h-1.5 rounded-full bg-primary" style={{ width: `${pct}%` }} /></div>
        </div>
      </button>
      {open && <ContactPanel r={r} name={r.display_name || name} checks={checks} />}
    </li>
  );
}

function ContactPanel({ r, name, checks }: { r: CsDirectoryRow; name: string; checks: ReturnType<typeof inspectionChecklist> }) {
  const qc = useQueryClient();
  const [template, setTemplate] = useState(CS_TEMPLATES[0]!.key);
  const [pending, setPending] = useState<CsChannel | null>(null);
  const [note, setNote] = useState('');
  const tpl = CS_TEMPLATES.find((t) => t.key === template) ?? CS_TEMPLATES[0]!;
  const text = tpl.body(name.split(' ')[0] || name);
  const wa = whatsappChatUrl(r.phone, text);
  const tel = telUrl(r.phone);

  const history = useQuery({ queryKey: ['cs-history', r.user_id], queryFn: () => fetchContactHistory(r.user_id) });
  const save = useMutation({
    mutationFn: (outcome: CsOutcome) => logContact({ target: r.user_id, channel: pending ?? 'other', outcome, template, note }),
    onSuccess: () => {
      toast.success('Contact logged');
      setPending(null); setNote('');
      void qc.invalidateQueries({ queryKey: ['cs-history', r.user_id] });
      void qc.invalidateQueries({ queryKey: ['cs-directory'] });
    },
    onError: (e) => toast.error(parseDbError(e).message),
  });

  return (
    <div className="space-y-4 border-t bg-secondary/30 px-4 py-4">
      <div className="flex flex-wrap gap-2">
        {r.store_slug ? (
          <Link to="/s/$slug" params={{ slug: r.store_slug }} target="_blank" className="inline-flex items-center gap-1 text-xs font-semibold text-primary">
            Open showroom <ExternalLink className="size-3.5" />
          </Link>
        ) : <span className="text-xs text-muted-foreground">Customer account — no public profile page</span>}
        {r.directory !== 'customer' && (
          <span className="text-xs text-muted-foreground">· {r.published_count} published · {r.draft_count} drafts · {r.rejected_count} rejected{r.is_verified ? ' · verified' : ''}</span>
        )}
      </div>

      <ul className="grid grid-cols-2 gap-1.5">
        {checks.map((c) => (
          <li key={c.label} className="flex items-center gap-1.5 text-xs">
            {c.ok ? <Check className="size-3.5 text-success" /> : <X className="size-3.5 text-destructive" />}{c.label}
          </li>
        ))}
      </ul>

      <div className="space-y-2">
        <label className="text-xs font-semibold" htmlFor={`tpl-${r.user_id}`}>Message template</label>
        <select id={`tpl-${r.user_id}`} value={template} onChange={(e) => setTemplate(e.target.value)} className="w-full rounded-md border bg-background px-2 py-2 text-sm">
          {CS_TEMPLATES.map((t) => <option key={t.key} value={t.key}>{t.label}</option>)}
        </select>
        <p className="rounded-md bg-background p-2 text-xs text-muted-foreground">{text}</p>
        <div className="grid grid-cols-2 gap-2">
          <Button asChild={!!wa} disabled={!wa} size="sm" onClick={() => setPending('whatsapp_chat')}>
            {wa ? <a href={wa} target="_blank" rel="noopener noreferrer"><MessageCircle className="size-4" />WhatsApp chat</a> : <span><MessageCircle className="size-4" />No WhatsApp</span>}
          </Button>
          <Button asChild={!!tel} disabled={!tel} size="sm" variant="outline" onClick={() => setPending('phone_call')}>
            {tel ? <a href={tel}><Phone className="size-4" />Call</a> : <span><Phone className="size-4" />No number</span>}
          </Button>
        </div>
        {!wa && r.phone && <p className="text-[11px] text-muted-foreground">Phone number is not in international format, so WhatsApp can't open it.</p>}
      </div>

      <div className="space-y-2 rounded-lg border bg-background p-3">
        <p className="text-xs font-semibold">{pending ? 'How did it go?' : 'Log an outcome'}</p>
        {!pending && (
          <div className="flex gap-1.5">
            {(['whatsapp_chat', 'phone_call', 'other'] as CsChannel[]).map((c) => (
              <button key={c} type="button" onClick={() => setPending(c)} className="rounded-full bg-secondary px-2.5 py-1 text-[11px] font-semibold">
                {c === 'whatsapp_chat' ? 'WhatsApp' : c === 'phone_call' ? 'Call' : 'Other'}
              </button>
            ))}
          </div>
        )}
        {pending && (
          <>
            <Input value={note} onChange={(e) => setNote(e.target.value)} maxLength={1000} placeholder="Optional note" className="h-8 text-xs" />
            <div className="flex flex-wrap gap-1.5">
              {CS_OUTCOMES.map((o) => (
                <Button key={o.id} type="button" size="sm" variant="outline" disabled={save.isPending} onClick={() => save.mutate(o.id)} className="h-7 text-[11px]">{o.label}</Button>
              ))}
              <Button type="button" size="sm" variant="ghost" onClick={() => setPending(null)} className="h-7 text-[11px]">Cancel</Button>
            </div>
          </>
        )}
      </div>

      <div>
        <p className="text-xs font-semibold">Contact history</p>
        {history.error && <p className="text-xs text-destructive">{parseDbError(history.error).message}</p>}
        <ul className="mt-1 space-y-1">
          {(history.data ?? []).map((h) => (
            <li key={h.id} className="text-[11px] text-muted-foreground">
              {new Date(h.created_at).toLocaleString()} · {h.agent_name ?? 'Agent'} · {h.channel.replace('_', ' ')} · {CS_OUTCOMES.find((o) => o.id === h.outcome)?.label ?? h.outcome}{h.template_key ? ` · ${h.template_key}` : ''}{h.note ? ` — ${h.note}` : ''}
            </li>
          ))}
          {history.data?.length === 0 && <li className="text-[11px] text-muted-foreground">No contact yet.</li>}
        </ul>
      </div>
    </div>
  );
}
