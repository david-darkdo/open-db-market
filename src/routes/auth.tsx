import { createFileRoute, Link, useNavigate } from '@tanstack/react-router';
import { useState } from 'react';
import { toast } from 'sonner';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/lib/auth';
import { pageHead } from '@/lib/seo';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';

const safePath = (p?: string) => (p && p.startsWith('/') && !p.startsWith('//') ? p : '/sell');

export const Route = createFileRoute('/auth')({
  validateSearch: (s: Record<string, unknown>): { redirect?: string } => (typeof s['redirect'] === 'string' ? { redirect: s['redirect'] } : {}),
  head: () => pageHead('Sign in', 'Sign in or create your Open Markets account to save items and sell.', { noindex: true }),
  component: AuthPage,
});

function AuthPage() {
  const { redirect } = Route.useSearch();
  const { user } = useAuth();
  const navigate = useNavigate();
  const [mode, setMode] = useState<'in' | 'up'>('in');
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState('');
  const [sent, setSent] = useState(false);

  async function submit(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const email = String(f.get('email') ?? '').trim();
    const password = String(f.get('password') ?? '');
    setErr(''); setBusy(true);
    try {
      if (mode === 'up') {
        const { data, error } = await supabase.auth.signUp({ email, password, options: { emailRedirectTo: window.location.origin + '/auth', data: { display_name: String(f.get('name') ?? '') } } });
        if (error) throw error;
        if (!data.session) { setSent(true); return; }
      } else {
        const { error } = await supabase.auth.signInWithPassword({ email, password });
        if (error) throw error;
      }
      toast.success('Signed in');
      navigate({ to: safePath(redirect) as '/sell' });
    } catch (x) { setErr((x as Error).message); } finally { setBusy(false); }
  }

  if (user && !sent) return <main className="mx-auto max-w-md px-5 py-20"><h1 className="text-3xl font-bold">You're signed in.</h1><p className="mt-3 text-muted-foreground">{user.email}</p><div className="mt-6 flex gap-3"><Button asChild><Link to="/sell">Seller centre</Link></Button><Button asChild variant="outline"><Link to="/search" search={{ q: '', category: '', niche: '', city: '', scope: 'all' }}>Explore</Link></Button></div></main>;

  return <main className="mx-auto min-h-[70vh] max-w-md px-5 py-14">
    <p className="mb-3 text-xs font-bold uppercase text-primary">Open Markets account</p>
    <h1 className="text-3xl font-bold">{mode === 'in' ? 'Welcome back.' : 'Create your account.'}</h1>
    <p className="mt-2 text-sm text-muted-foreground">Browse freely as a guest. An account lets you open a seller showroom.</p>
    {sent ? <div role="status" className="mt-8 rounded-lg border bg-card p-5"><p className="font-semibold">Check your inbox</p><p className="mt-1 text-sm text-muted-foreground">We sent a confirmation link. Open it, then sign in here.</p><Button variant="outline" className="mt-4" onClick={() => { setSent(false); setMode('in'); }}>Back to sign in</Button></div> :
    <form onSubmit={submit} className="mt-8 space-y-4">
      {mode === 'up' && <div><Label htmlFor="name">Your name</Label><Input id="name" name="name" required minLength={2} autoComplete="name" /></div>}
      <div><Label htmlFor="email">Email</Label><Input id="email" name="email" type="email" required autoComplete="email" /></div>
      <div><Label htmlFor="password">Password</Label><Input id="password" name="password" type="password" required minLength={8} autoComplete={mode === 'in' ? 'current-password' : 'new-password'} /></div>
      {err && <p role="alert" className="text-sm text-destructive">{err}</p>}
      <Button type="submit" className="w-full" disabled={busy}>{busy ? 'Please wait…' : mode === 'in' ? 'Sign in' : 'Create account'}</Button>
      <button type="button" className="w-full text-sm text-muted-foreground underline underline-offset-4" onClick={() => { setMode(mode === 'in' ? 'up' : 'in'); setErr(''); }}>{mode === 'in' ? 'New here? Create an account' : 'Have an account? Sign in'}</button>
    </form>}
  </main>;
}
