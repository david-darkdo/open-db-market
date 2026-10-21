import { createFileRoute, Link, useNavigate, Navigate } from '@tanstack/react-router';
import { useState } from 'react';
import { Eye, EyeOff } from 'lucide-react';
import { toast } from 'sonner';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/lib/auth';
import { pageHead } from '@/lib/seo';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';

export const Route = createFileRoute('/auth')({
  validateSearch: (s: Record<string, unknown>): { redirect?: string } => (typeof s['redirect'] === 'string' ? { redirect: s['redirect'] } : {}),
  head: () => pageHead('Sign in', 'Sign in or create your Zitro Market account to save items and sell.', { noindex: true }),
  component: AuthPage,
});

function AuthPage() {
  const { redirect } = Route.useSearch();
  const { user } = useAuth();
  const navigate = useNavigate();
  const postAuthTarget = (redirect && redirect.startsWith('/') && !redirect.startsWith('//')) ? redirect : '/';
  const postAuthNavigate = () => {
    const isRoot = postAuthTarget === '/';
    if (isRoot) {
      navigate({ to: '/', search: { category: '' }, replace: true });
    } else {
      navigate({ to: postAuthTarget as any, replace: true });
    }
  };
  const [mode, setMode] = useState<'in' | 'up' | 'code'>('in');
  const [email, setEmail] = useState('');
  const [code, setCode] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [showConfirmPassword, setShowConfirmPassword] = useState(false);
  const [confirmPassword, setConfirmPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState('');
  const [info, setInfo] = useState('');

  async function submit(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const password = String(f.get('password') ?? '');
    const confirm = String(f.get('confirmPassword') ?? '');
    if (mode === 'up' && password !== confirm) {
      setErr('Passwords do not match. Please verify both passwords.');
      return;
    }
    setErr(''); setInfo(''); setBusy(true);
    try {
      if (mode === 'up') {
        const { data, error } = await supabase.auth.signUp({ email, password, options: { emailRedirectTo: window.location.origin + '/', data: { display_name: String(f.get('name') ?? '') } } });
        if (error) throw error;
        if (!data.session) { setMode('code'); setInfo(`We sent a verification code to ${email}.`); return; }
        toast.success('Account created');
        postAuthNavigate();
        return;
      } else {
        const { data, error } = await supabase.auth.signInWithPassword({ email, password });
        if (error) { if (/confirm/i.test(error.message)) { setMode('code'); setInfo('Your email is not verified yet. Enter the code we sent, or request a new one.'); return; } throw error; }
      }
      toast.success('Signed in');
      postAuthNavigate();
    } catch (x) { setErr((x as Error).message); } finally { setBusy(false); }
  }

  async function verify(e: React.FormEvent) {
    e.preventDefault(); setErr(''); setBusy(true);
    const { data, error } = await supabase.auth.verifyOtp({ email, token: code.trim(), type: 'email' });
    setBusy(false);
    if (error) { setErr(/expired|invalid/i.test(error.message) ? 'That code is invalid or has expired. Request a new one.' : error.message); return; }
    toast.success('Email verified');
    navigate({ to: '/', search: { category: '' }, replace: true });
  }
  async function resend() {
    setErr(''); setInfo(''); setBusy(true);
    const { error } = await supabase.auth.resend({ type: 'signup', email, options: { emailRedirectTo: window.location.origin + '/' } });
    setBusy(false);
    if (error) setErr(error.message); else setInfo(`A new code was sent to ${email}.`);
  }

  if (user && mode !== 'code') return <Navigate to={postAuthTarget as any} search={postAuthTarget === '/' ? { category: '' } : undefined} replace />;

  return <main className="mx-auto min-h-[70vh] max-w-md px-5 py-14">
    <div className="mb-4 flex items-center gap-2.5">
      <img src="/logo.png" alt="Zitro Market logo" width={40} height={40} className="size-10 shrink-0 object-contain" />
      <span className="text-xs font-bold uppercase tracking-wider text-primary">Zitro Market Account</span>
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
      <div>
        <Label htmlFor="password">Password</Label>
        <div className="relative">
          <Input
            id="password"
            name="password"
            type={showPassword ? 'text' : 'password'}
            required
            minLength={8}
            autoComplete={mode === 'in' ? 'current-password' : 'new-password'}
            className="pr-10"
          />
          <button
            type="button"
            aria-label={showPassword ? 'Hide password' : 'Show password'}
            onClick={() => setShowPassword(p => !p)}
            className="absolute right-2.5 top-1/2 -translate-y-1/2 text-muted-foreground hover:text-foreground"
          >
            {showPassword ? <EyeOff className="size-4" /> : <Eye className="size-4" />}
          </button>
        </div>
      </div>
      {mode === 'up' && (
        <div>
          <Label htmlFor="confirm-password">Confirm Password</Label>
          <div className="relative">
            <Input
              id="confirm-password"
              name="confirmPassword"
              type={showConfirmPassword ? 'text' : 'password'}
              required
              minLength={8}
              autoComplete="new-password"
              value={confirmPassword}
              onChange={e => setConfirmPassword(e.target.value)}
              className="pr-10"
            />
            <button
              type="button"
              aria-label={showConfirmPassword ? 'Hide confirm password' : 'Show confirm password'}
              onClick={() => setShowConfirmPassword(p => !p)}
              className="absolute right-2.5 top-1/2 -translate-y-1/2 text-muted-foreground hover:text-foreground"
            >
              {showConfirmPassword ? <EyeOff className="size-4" /> : <Eye className="size-4" />}
            </button>
          </div>
        </div>
      )}
      {err && <p role="alert" className="text-sm text-destructive">{err}</p>}
      <Button type="submit" className="w-full" disabled={busy}>{busy ? 'Please wait…' : mode === 'in' ? 'Sign in' : 'Create account'}</Button>
      <button type="button" className="w-full text-sm text-muted-foreground underline underline-offset-4" onClick={() => { setMode(mode === 'in' ? 'up' : 'in'); setErr(''); }}>{mode === 'in' ? 'New here? Create an account' : 'Have an account? Sign in'}</button>
      {mode === 'in' && email && <button type="button" className="w-full text-sm text-primary" onClick={() => { setMode('code'); setInfo('Enter the code from your verification email, or request a new one.'); }}>I have a verification code</button>}
    </form>}
  </main>;
}
