import { createFileRoute } from '@tanstack/react-router';
import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useServerFn } from '@tanstack/react-start';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { AdminHeader } from '@/components/AdminUI';
import { cloudinaryStatus } from '@/lib/media.functions';
import { parseDbError } from '@/lib/db-errors';
import { fmtDate } from '@/lib/admin';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/admin/settings')({
  head: () => pageHead('System settings', 'Platform configuration.', { noindex: true }),
  component: SettingsPage,
});

function SettingsPage() {
  const qc = useQueryClient();
  const status = useServerFn(cloudinaryStatus);
  const { data: media } = useQuery({ queryKey: ['cloudinary-status'], queryFn: () => status() });
  const { data: rows = [] } = useQuery({
    queryKey: ['app-settings'],
    queryFn: async () => {
      const r = await supabase.from('app_settings').select('*').order('key');
      if (r.error) throw r.error;
      return r.data;
    },
  });
  const [key, setKey] = useState('');
  const [value, setValue] = useState('');
  const [desc, setDesc] = useState('');
  const [err, setErr] = useState('');
  const [msg, setMsg] = useState('');

  const save = async () => {
    setErr('');
    setMsg('');
    let parsed: unknown;
    try {
      parsed = JSON.parse(value);
    } catch {
      parsed = value;
    }
    const { data: u } = await supabase.auth.getUser();
    const r = await supabase.from('app_settings').upsert({
      key: key.trim(),
      value: parsed as never,
      description: desc || null,
      updated_at: new Date().toISOString(),
      updated_by: u.user?.id ?? null,
    });
    if (r.error) setErr(parseDbError(r.error).message);
    else {
      setMsg('Saved');
      void qc.invalidateQueries({ queryKey: ['app-settings'] });
    }
  };

  return (
    <main className="space-y-6">
      <AdminHeader
        title="System Settings"
        description="Non-secret platform configuration. API keys and secrets live only in the project's secure environment store, never in database rows."
      />
      <section className="rounded-xl border bg-card p-4 text-sm space-y-1.5">
        <h2 className="mb-2 font-bold">Platform Integrations &amp; Operational Mode</h2>
        <p>
          Media (Cloudinary):{' '}
          <span className={media?.configured ? 'font-semibold text-primary' : 'font-semibold text-destructive'}>
            {media ? (media.configured ? 'Configured & Active' : 'Not configured — add credentials in project secrets') : 'Checking…'}
          </span>
        </p>
        <p>
          Subscription Payments:{' '}
          <span className="font-semibold text-primary">
            Manual bank-transfer receipt verification active
          </span>{' '}
          <span className="text-xs text-muted-foreground">
            (Managed under Payment Submissions &amp; Receiving Accounts)
          </span>
        </p>
      </section>

      <form
        className="space-y-3 rounded-xl border bg-card p-4"
        onSubmit={(e) => {
          e.preventDefault();
          void save();
        }}
      >
        <h2 className="font-bold">Add or update setting</h2>
        <div className="grid gap-3 sm:grid-cols-3">
          <div>
            <Label htmlFor="s-key">Key</Label>
            <Input
              id="s-key"
              required
              value={key}
              onChange={(e) => setKey(e.target.value)}
              placeholder="support_whatsapp_e164"
            />
          </div>
          <div>
            <Label htmlFor="s-value">Value (text or JSON)</Label>
            <Input id="s-value" required value={value} onChange={(e) => setValue(e.target.value)} />
          </div>
          <div>
            <Label htmlFor="s-desc">Description</Label>
            <Input id="s-desc" value={desc} onChange={(e) => setDesc(e.target.value)} />
          </div>
        </div>
        <Button type="submit">Save setting</Button>
        {err && <p role="alert" className="text-sm text-destructive">{err}</p>}
        {msg && <p role="status" className="text-sm text-primary">{msg}</p>}
      </form>

      <ul className="divide-y rounded-xl border bg-card text-sm">
        {rows.map((r) => (
          <li key={r.key} className="flex flex-wrap justify-between gap-2 px-4 py-2.5">
            <button
              type="button"
              className="text-left"
              onClick={() => {
                setKey(r.key);
                setValue(typeof r.value === 'string' ? r.value : JSON.stringify(r.value));
                setDesc(r.description ?? '');
              }}
            >
              <span className="font-semibold">{r.key}</span>{' '}
              <span className="text-muted-foreground">= {JSON.stringify(r.value)}</span>
            </button>
            <span className="text-xs text-muted-foreground">{fmtDate(r.updated_at)}</span>
          </li>
        ))}
        {!rows.length && <li className="px-4 py-6 text-center text-muted-foreground">No settings yet.</li>}
      </ul>
    </main>
  );
}
