import { createFileRoute, Link, useNavigate } from '@tanstack/react-router';
import { useState } from 'react';
import { toast } from 'sonner';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/lib/auth';
import { useMySeller } from '@/lib/seller';
import { pageHead } from '@/lib/seo';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';

async function resolvePostLoginRoute(userId: string, redirectParam?: string): Promise<string> {
  if (redirectParam && redirectParam.startsWith('/') && !redirectParam.startsWith('//')) {
    return redirectParam;
  }
  try {
    const { data: seller } = await supabase
      .from('sellers')
      .select('id, mode, status, storefronts(slug)')
      .eq('owner_id', userId)
      .maybeSingle();

    const sf = (seller as any)?.storefronts;
    const slug = Array.isArray(sf) ? sf[0]?.slug : sf?.slug;
    if (seller?.status === 'active' && slug) {
      return `/s/${slug}`;
    }
  } catch {}
  return '/sell';
}

export const Route = createFileRoute('/auth')({
  validateSearch: (s: Record<string, unknown>): { redirect?: string } => (typeof s['redirect'] === 'string' ? { redirect: s['redirect'] } : {}),
  head: () => pageHead('Sign in', 'Sign in or create your Open Markets account to save items and sell.', { noindex: true }),
  component: AuthPage,
});

function AuthPage() {
  const { redirect } = Route.useSearch();
  const { user } = useAuth();
  const navigate = useNavigate();
  const [mode, setMode] = useState<'in' | 'up' | 'code'>('in');
  const [email, setEmail] = useState('');
  const [code, setCode] = useState('');
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState('');
  const [info, setInfo] = useState('');

  async function submit(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const password = String(f.get('password') ?? '');
    setErr(''); setInfo(''); setBusy(true);
    try {
      if (mode === 'up') {
        const { data, error } = await supabase.auth.signUp({ email, password, options: { emailRedirectTo: window.location.origin + '/sell', data: { display_name: String(f.get('name') ?? '') } } });
        if (error) throw error;
        if (!data.session) { setMode('code'); setInfo(`We sent a verification code to ${email}.`); return; }
        toast.success('Account created');
        const target = await resolvePostLoginRoute(data.user?.id ?? '', redirect);
        navigate({ to: target as any });
        return;
      } else {
        const { data, error } = await supabase.auth.signInWithPassword({ email, password });
        if (error) { if (/confirm/i.test(error.message)) { setMode('code'); setInfo('Your email is not verified yet. Enter the code we sent, or request a new one.'); return; } throw error; }
      }
      toast.success('Signed in');
      const target = await resolvePostLoginRoute(data?.user?.id ?? '', redirect);
      navigate({ to: target as any });
    } catch (x) { setErr((x as Error).message); } finally { setBusy(false); }
  }

  async function verify(e: React.FormEvent) {
    e.preventDefault(); setErr(''); setBusy(true);
    const { data, error } = await supabase.auth.verifyOtp({ email, token: code.trim(), type: 'email' });
    setBusy(false);
    if (error) { setErr(/expired|invalid/i.test(error.message) ? 'That code is invalid or has expired. Request a new one.' : error.message); return; }
    toast.success('Email verified');
    const target = await resolvePostLoginRoute(data?.user?.id ?? '', redirect);
    navigate({ to: target as any });
  }
  async function resend() {
    setErr(''); setInfo(''); setBusy(true);
    const { error } = await supabase.auth.resend({ type: 'signup', email, options: { emailRedirectTo: window.location.origin + '/sell' } });
    setBusy(false);
    if (error) setErr(error.message); else setInfo(`A new code was sent to ${email}.`);
  }

  const { data: mySeller } = useMySeller(user?.id);

  if (user && mode !== 'code') return (
    <main className="mx-auto max-w-md px-5 py-20">
      <h1 className="text-3xl font-bold">You're signed in.</h1>
      <p className="mt-3 text-muted-foreground">{user.email}</p>
      <div className="mt-6 flex flex-wrap gap-3">
        {mySeller?.store && (
          <Button asChild>
            <Link to="/s/$slug" params={{ slug: mySeller.store.slug }}>Go to my showroom</Link>
          </Button>
        )}
        <Button asChild variant={mySeller?.store ? 'outline' : 'default'}>
          <Link to="/sell">{mySeller ? 'Seller Centre' : 'Become a Seller'}</Link>
        </Button>
        <Button asChild variant="outline">
          <Link to="/search" search={{ q: '', category: '', niche: '', city: '', scope: 'all' }}>Explore</Link>
        </Button>
      </div>
    </main>
  );

  return <main className="mx-auto min-h-[70vh] max-w-md px-5 py-14">
    <div className="mb-4 flex items-center gap-2.5">
      <img src="/logo.png" alt="OpenMarket logo" width={40} height={40} className="size-10 shrink-0 object-contain" />
      <span className="text-xs font-bold uppercase tracking-wider text-primary">OpenMarket Account</span>
    </div>
    <h1 className="text-3xl font-bold">{mode === 'in' ? 'Welcome back.' : mode === 'up' ? 'Create your account.' : 'Verify your email.'}</h1>
    <p className="mt-2 text-sm text-muted-foreground">{mode === 'code' ? 'Enter the 6-digit code from your email to continue.' : 'Browse freely as a guest. An account lets you open a seller showroom.'}</p>
    {mode === 'code' ? <form onSubmit={verify} className="mt-8 space-y-4">
      {info && <p role="status" className="rounded-md border bg-card p-3 text-sm">{info}</p>}
      <div><Label htmlFor="code">Verification code</Label><Input id="code" inputMode="numeric" autoComplete="one-time-code" pattern="[0-9]{6,10}" maxLength={10} required value={code} onChange={e => setCode(e.target.value.replace(/\D/g, ''))} className="text-center text-2xl tracking-[0.5em]" /></div>
      {err && <p role="alert" className="text-sm text-destructive">{err}</p>}
      <Button type="submit" className="w-full" disabled={busy || code.length < 6}>{busy ? 'Checking…' : 'Verify and continue'}</Button>
      <div className="flex justify-between text-sm"><button type="button" className="text-primary underline-offset-4 hover:underline" disabled={busy} onClick={() => void resend()}>Send a new code</button><button type="button" className="text-muted-foreground underline-offset-4 hover:underline" onClick={() => { setMode('in'); setErr(''); setInfo(''); }}>Back to sign in</button></div>
    </form> :
    <form onSubmit={submit} className="mt-8 space-y-4">
      {mode === 'up' && <div><Label htmlFor="name">Your name</Label><Input id="name" name="name" required minLength={2} autoComplete="name" /></div>}
      <div><Label htmlFor="email">Email</Label><Input id="email" name="email" type="email" required autoComplete="email" value={email} onChange={e => setEmail(e.target.value.trim())} /></div>
      <div><Label htmlFor="password">Password</Label><Input id="password" name="password" type="password" required minLength={8} autoComplete={mode === 'in' ? 'current-password' : 'new-password'} /></div>
      {err && <p role="alert" className="text-sm text-destructive">{err}</p>}
      <Button type="submit" className="w-full" disabled={busy}>{busy ? 'Please wait…' : mode === 'in' ? 'Sign in' : 'Create account'}</Button>
      <button type="button" className="w-full text-sm text-muted-foreground underline underline-offset-4" onClick={() => { setMode(mode === 'in' ? 'up' : 'in'); setErr(''); }}>{mode === 'in' ? 'New here? Create an account' : 'Have an account? Sign in'}</button>
      {mode === 'in' && email && <button type="button" className="w-full text-sm text-primary" onClick={() => { setMode('code'); setInfo('Enter the code from your verification email, or request a new one.'); }}>I have a verification code</button>}
    </form>}
  </main>;
}
