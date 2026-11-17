import { createFileRoute, useNavigate, Navigate } from '@tanstack/react-router';
import { useEffect, useState } from 'react';
import { Eye, EyeOff, CheckCircle2, RotateCw, Mail, Gift, AlertCircle, Briefcase } from 'lucide-react';
import { toast } from 'sonner';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/lib/auth';
import { pageHead } from '@/lib/seo';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import {
  captureReferralFromCurrentUrl,
  getStoredReferralAttribution,
  normalizeReferralCodeInput,
  storeReferralAttribution,
  syncPendingReferralAttribution,
  validateReferralCode,
} from '@/lib/referrals';
import {
  captureMarketerFromCurrentUrl,
  getStoredMarketerCapture,
  normalizeMarketerCodeInput,
  storeMarketerCapture,
  syncPendingMarketerAttribution,
  validateMarketerCode,
} from '@/lib/marketers';

export const Route = createFileRoute('/auth')({
  validateSearch: (s: Record<string, unknown>): { redirect?: string; ref?: string; mkt?: string; mode?: 'in' | 'up' } => {
    const out: { redirect?: string; ref?: string; mkt?: string; mode?: 'in' | 'up' } = {};
    if (typeof s['redirect'] === 'string' && s['redirect']) out.redirect = s['redirect'];
    if (typeof s['ref'] === 'string' && s['ref']) out.ref = normalizeReferralCodeInput(s['ref']);
    if (typeof s['mkt'] === 'string' && s['mkt']) out.mkt = normalizeMarketerCodeInput(s['mkt']);
    if (s['mode'] === 'up' || s['mode'] === 'in') out.mode = s['mode'] as 'in' | 'up';
    return out;
  },
  head: () => pageHead('Sign in', 'Sign in or create your Zitro Market account to save items and sell.', { noindex: true }),
  component: AuthPage,
});

function AuthPage() {
  const { redirect, ref: urlRef, mkt: urlMkt, mode: urlMode } = Route.useSearch();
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

  const [mode, setMode] = useState<'in' | 'up' | 'confirm_sent' | 'code'>(() => (urlMode || (urlRef || urlMkt ? 'up' : 'in')));
  const [name, setName] = useState('');
  const [email, setEmail] = useState('');
  const [code, setCode] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [showConfirmPassword, setShowConfirmPassword] = useState(false);
  const [password, setPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState('');
  const [info, setInfo] = useState('');
  const [resendCooldown, setResendCooldown] = useState(0);

  // Referral & Marketer acquisition state
  const [referralInput, setReferralInput] = useState('');
  const [referralMethod, setReferralMethod] = useState<'link' | 'manual_code'>('manual_code');
  const [referrerDisplayName, setReferrerDisplayName] = useState<string | null>(null);
  const [referralError, setReferralError] = useState('');
  const [validatingRef, setValidatingRef] = useState(false);
  const [marketerCode, setMarketerCode] = useState('');
  const [marketerLabel, setMarketerLabel] = useState<string | null>(null);

  interface SignupCodeValidationResult {
    valid: boolean;
    type?: 'marketer' | 'referral';
    code?: string;
    display_name?: string;
    marketer_label?: string;
    is_collision?: boolean;
    message?: string;
  }

  // Unified dual validator for marketer acquisition & referral codes
  async function checkSignupCode(raw: string): Promise<SignupCodeValidationResult> {
    const clean = normalizeReferralCodeInput(raw);
    if (!clean || clean.length < 3) return { valid: false };
    try {
      const { data, error } = await (supabase as any).rpc('validate_signup_code', { p_code: clean });
      if (error || !data) return { valid: false, message: error?.message || 'Invalid code' };
      return data as SignupCodeValidationResult;
    } catch (e: any) {
      return { valid: false, message: e?.message || 'Validation error' };
    }
  }

  // Capture referral & marketer codes from URL or localStorage on mount
  useEffect(() => {
    async function initAttribution() {
      // 1. Check explicit marketer param (?mkt=...)
      if (urlMkt) {
        const check = await checkSignupCode(urlMkt);
        if (check.valid && check.type === 'marketer' && check.code) {
          setMarketerCode(check.code);
          setMarketerLabel(check.marketer_label || `Marketer ${check.display_name}`);
          storeMarketerCapture(check.code, 'link', '/auth');
          setMode('up');
        }
      }

      // 2. Check referral/marketer param (?ref=...)
      if (urlRef) {
        const check = await checkSignupCode(urlRef);
        if (check.valid && check.code) {
          setReferralInput(check.code);
          setReferralMethod('link');
          setMode('up');
          if (check.type === 'marketer') {
            setMarketerCode(check.code);
            setMarketerLabel(check.marketer_label || `Marketer ${check.display_name}`);
            setReferrerDisplayName(null);
            storeMarketerCapture(check.code, 'link', '/auth');
          } else {
            setReferrerDisplayName(check.display_name ?? 'Zitro Market Member');
            setMarketerCode('');
            setMarketerLabel(null);
            storeReferralAttribution(check.code, 'link', '/auth');
          }
        }
      } else {
        // Fallback to stored referral/marketer captures in localStorage
        const storedMkt = getStoredMarketerCapture();
        if (storedMkt?.code) {
          setMarketerCode(storedMkt.code);
        }
        const storedRef = getStoredReferralAttribution();
        if (storedRef?.code) {
          setReferralInput(storedRef.code);
          setReferralMethod(storedRef.method || 'manual_code');
        }
      }
    }
    void initAttribution();
  }, [urlRef, urlMkt]);

  // 60-second cooldown timer for resend OTP
  useEffect(() => {
    if (resendCooldown <= 0) return;
    const interval = setInterval(() => {
      setResendCooldown(prev => Math.max(0, prev - 1));
    }, 1000);
    return () => clearInterval(interval);
  }, [resendCooldown]);

  // Check URL hash/search for verification tokens on mount and listen for real-time auth events
  useEffect(() => {
    supabase.auth.getSession().then(async ({ data: { session } }) => {
      if (session) {
        await Promise.all([
          syncPendingReferralAttribution(session.user?.id),
          syncPendingMarketerAttribution(session.user?.id),
        ]);
        postAuthNavigate();
      }
    });

    const { data: { subscription } } = supabase.auth.onAuthStateChange(async (event, session) => {
      if (session && (event === 'SIGNED_IN' || event === 'USER_UPDATED' || event === 'TOKEN_REFRESHED')) {
        await Promise.all([
          syncPendingReferralAttribution(session.user?.id),
          syncPendingMarketerAttribution(session.user?.id),
        ]);
        postAuthNavigate();
      }
    });

    return () => {
      subscription.unsubscribe();
    };
  }, []);

  async function handleCheckManualReferralCode(rawVal: string) {
    const clean = normalizeReferralCodeInput(rawVal);
    setReferralInput(clean);
    setReferralMethod('manual_code');
    setReferralError('');
    setReferrerDisplayName(null);
    setMarketerCode('');
    setMarketerLabel(null);
    if (!clean || clean.length < 3) return;

    try {
      setValidatingRef(true);
      const res = await checkSignupCode(clean);
      if (res.valid && res.code) {
        if (res.type === 'marketer') {
          setMarketerCode(res.code);
          setMarketerLabel(res.marketer_label || `Marketer ${res.display_name}`);
          setReferrerDisplayName(null);
          storeMarketerCapture(res.code, 'manual_code', '/auth');
        } else {
          setReferrerDisplayName(res.display_name ?? 'Zitro Market Member');
          setMarketerCode('');
          setMarketerLabel(null);
          storeReferralAttribution(res.code, 'manual_code', '/auth');
        }
      } else {
        setReferralError(res.message || 'The code entered is invalid or inactive.');
      }
    } catch {
      // non-blocking
    } finally {
      setValidatingRef(false);
    }
  }

  async function submit(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setErr('');
    setInfo('');

    const cleanReferral = normalizeReferralCodeInput(referralInput || getStoredReferralAttribution()?.code || '');
    const activeMktCode = normalizeMarketerCodeInput(marketerCode || getStoredMarketerCapture()?.code || '');

    if (mode === 'up') {
      const trimmedName = name.trim();
      if (!trimmedName || trimmedName.length < 2) {
        setErr('Please provide your full name (at least 2 characters).');
        return;
      }
      if (password.length < 8) {
        setErr('Password must be at least 8 characters long.');
        return;
      }
      if (password !== confirmPassword) {
        setErr('Passwords do not match. Please verify both passwords.');
        return;
      }
      if (cleanReferral) {
        try {
          const check = await checkSignupCode(cleanReferral);
          if (check.valid && check.code) {
            if (check.type === 'marketer') {
              storeMarketerCapture(check.code, referralMethod, '/auth');
            } else {
              storeReferralAttribution(check.code, referralMethod, '/auth');
            }
          }
        } catch {
          // Allow server trigger to handle validation if offline
        }
      }
    }

    setBusy(true);
    try {
      if (mode === 'up') {
        const callbackUrl = `${window.location.origin}/auth/callback`;
        const { data, error } = await supabase.auth.signUp({
          email: email.trim(),
          password,
          options: {
            emailRedirectTo: callbackUrl,
            data: {
              display_name: name.trim(),
              full_name: name.trim(),
              ...(cleanReferral && !marketerCode
                ? {
                    referral_code: cleanReferral,
                    referral_method: referralMethod,
                  }
                : {}),
              ...(activeMktCode || (cleanReferral && marketerCode)
                ? {
                    marketer_code: activeMktCode || cleanReferral,
                    marketer_source: 'link',
                  }
                : {}),
            },
          },
        });
        if (error) throw error;

        if (!data.session) {
          setMode('confirm_sent');
          setInfo('Please check your email and click the confirmation link to verify your account.');
          setResendCooldown(60);
          return;
        }

        if (data.session?.user?.id) {
          await Promise.all([
            syncPendingReferralAttribution(data.session.user.id),
            syncPendingMarketerAttribution(data.session.user.id),
          ]);
        }

        toast.success('Account created successfully');
        postAuthNavigate();
        return;
      } else {
        const { data, error } = await supabase.auth.signInWithPassword({
          email: email.trim(),
          password,
        });
        if (error) {
          if (/confirm/i.test(error.message)) {
            setMode('confirm_sent');
            setInfo('Your email is not verified yet. Please check your email and click the confirmation link to verify your account.');
            setResendCooldown(30);
            return;
          }
          throw error;
        }
        if (data.session?.user?.id) {
          await Promise.all([
            syncPendingReferralAttribution(data.session.user.id),
            syncPendingMarketerAttribution(data.session.user.id),
          ]);
        }
      }
      toast.success('Signed in successfully');
      postAuthNavigate();
    } catch (x: any) {
      setErr(x?.message || 'Authentication failed. Please try again.');
    } finally {
      setBusy(false);
    }
  }

  async function verify(e: React.FormEvent) {
    e.preventDefault();
    setErr('');
    setBusy(true);

    const token = code.trim();
    if (!token || token.length < 6) {
      setErr('Please enter the full 6-digit verification code.');
      setBusy(false);
      return;
    }

    try {
      const { data, error } = await supabase.auth.verifyOtp({
        email: email.trim(),
        token,
        type: 'signup',
      });

      if (error) {
        if (/already|confirmed/i.test(error.message)) {
          toast.success('Your account is already verified.');
          postAuthNavigate();
          return;
        }
        setErr(
          /expired|invalid/i.test(error.message)
            ? 'That verification code is invalid or has expired. Please check your email or request a new code.'
            : error.message
        );
        return;
      }

      if (data?.user) {
        if (name.trim()) {
          try {
            await supabase.from('profiles').upsert({ id: data.user.id, display_name: name.trim() });
          } catch {
            // Non-blocking
          }
        }
        await Promise.all([
          syncPendingReferralAttribution(data.user.id),
          syncPendingMarketerAttribution(data.user.id),
        ]);
      }

      toast.success('Email verified successfully!');
      postAuthNavigate();
    } catch (x: any) {
      setErr(x?.message || 'Verification failed. Please try again.');
    } finally {
      setBusy(false);
    }
  }

  async function resend() {
    if (resendCooldown > 0 || busy || !email) return;
    setErr('');
    setInfo('');
    setBusy(true);

    try {
      const callbackUrl = `${window.location.origin}/auth/callback`;
      const { error } = await supabase.auth.resend({
        type: 'signup',
        email: email.trim(),
        options: { emailRedirectTo: callbackUrl },
      });

      if (error) {
        const fb = await supabase.auth.resend({
          type: 'email_change',
          email: email.trim(),
          options: { emailRedirectTo: callbackUrl },
        });
        if (fb.error) throw error;
      }

      setInfo(`A new confirmation email has been sent to ${email}.`);
      toast.success('Confirmation email sent! Please check your inbox.');
      setResendCooldown(60);
    } catch (err: any) {
      setErr(err?.message || 'Could not resend confirmation email. Please try again later.');
    } finally {
      setBusy(false);
    }
  }

  if (user && mode !== 'code' && mode !== 'confirm_sent') {
    return <Navigate to={postAuthTarget as any} search={(postAuthTarget === '/' ? { category: '' } : undefined) as any} replace />;
  }

  return (
    <main className="mx-auto min-h-[70vh] max-w-md px-5 py-14">
      <div className="mb-4 flex items-center gap-2.5">
        <img src="/logo.png" alt="Zitro Market logo" width={40} height={40} className="size-10 shrink-0 object-contain" />
        <span className="text-xs font-bold uppercase tracking-wider text-primary">Zitro Market Account</span>
      </div>

      <h1 className="text-3xl font-bold tracking-tight">
        {mode === 'in' ? 'Welcome back.' : mode === 'up' ? 'Create your account.' : mode === 'confirm_sent' ? 'Check your email.' : 'Verify your email.'}
      </h1>
      <p className="mt-2 text-sm text-muted-foreground">
        {mode === 'confirm_sent'
          ? 'Please check your email and click the confirmation link to verify your account.'
          : mode === 'code'
          ? 'Enter the 6-digit numerical code sent to your email to verify your account.'
          : 'Browse freely as a guest. An account lets you open a seller showroom, manage listings, and save items.'}
      </p>

      {referrerDisplayName && mode === 'up' && (
        <div className="mt-4 flex items-center gap-2.5 rounded-xl border border-emerald-500/30 bg-emerald-500/10 px-3.5 py-2.5 text-xs font-semibold text-emerald-700 dark:text-emerald-300">
          <Gift className="size-4 shrink-0 text-emerald-500" />
          <span>
            Invited by <strong className="font-extrabold">{referrerDisplayName}</strong> ({referralInput})
          </span>
        </div>
      )}

      {marketerCode && mode === 'up' && (
        <div className="mt-3 flex flex-col gap-1 rounded-xl border border-emerald-500/30 bg-emerald-500/10 px-3.5 py-2.5 text-xs font-semibold text-emerald-800 dark:text-emerald-200">
          <div className="flex items-center gap-2">
            <Briefcase className="size-4 shrink-0 text-emerald-600 dark:text-emerald-400" />
            <span>
              Official Marketer: <strong className="font-extrabold">{marketerLabel || 'David Darkdo'}</strong> ({marketerCode}) • Partner Referral Active
            </span>
          </div>
          <span className="text-[11px] font-normal text-emerald-700 dark:text-emerald-300 pl-6">
            +100 bonus Zitro Coins on completed onboarding
          </span>
        </div>
      )}

      {mode === 'confirm_sent' ? (
        <div className="mt-8 space-y-6">
          <div className="rounded-2xl border border-primary/20 bg-primary/5 p-6 text-center space-y-4">
            <div className="mx-auto grid size-16 place-items-center rounded-full bg-primary/10 text-primary">
              <Mail className="size-8" />
            </div>
            <div>
              <h2 className="font-display text-xl font-bold text-foreground">Confirm your registration</h2>
              <p className="mt-2 text-sm text-muted-foreground">
                Please check your email and click the confirmation link to verify your account.
              </p>
              {email && (
                <p className="mt-2 font-mono text-xs font-semibold text-primary break-all">
                  {email}
                </p>
              )}
            </div>
            <p className="text-xs text-muted-foreground border-t border-border/50 pt-3">
              Once you click the link in your email, your account will be activated and you will be signed in automatically.
            </p>
          </div>

          {err && <p role="alert" className="text-sm font-medium text-destructive text-center">{err}</p>}

          <div className="space-y-3">
            <Button
              type="button"
              variant="outline"
              disabled={busy || resendCooldown > 0}
              className="w-full h-11 text-sm font-semibold"
              onClick={() => void resend()}
            >
              <RotateCw className={`size-4 mr-2 ${busy ? 'animate-spin' : ''}`} />
              {resendCooldown > 0 ? `Resend email in ${resendCooldown}s` : 'Resend confirmation email'}
            </Button>

            <Button
              type="button"
              variant="ghost"
              className="w-full text-xs text-muted-foreground hover:text-foreground"
              onClick={() => {
                setMode('in');
                setErr('');
                setInfo('');
              }}
            >
              Back to sign in
            </Button>
          </div>
        </div>
      ) : mode === 'code' ? (
        <form onSubmit={verify} className="mt-8 space-y-5">
          {info && (
            <div role="status" className="flex items-start gap-2.5 rounded-lg border border-primary/20 bg-primary/5 p-3.5 text-sm text-foreground">
              <CheckCircle2 className="mt-0.5 size-4 shrink-0 text-primary" />
              <span>{info}</span>
            </div>
          )}

          <div className="space-y-1.5">
            <Label htmlFor="code" className="text-sm font-semibold">6-Digit Verification Code</Label>
            <Input
              id="code"
              inputMode="numeric"
              autoComplete="one-time-code"
              pattern="[0-9]{6,10}"
              maxLength={8}
              required
              autoFocus
              placeholder="123456"
              value={code}
              onChange={e => setCode(e.target.value.replace(/\D/g, ''))}
              className="text-center font-mono text-2xl tracking-[0.5em] h-12"
            />
            <p className="text-xs text-muted-foreground">
              Check your inbox or spam folder for an email from Zitro Market.
            </p>
          </div>

          {err && <p role="alert" className="text-sm font-medium text-destructive">{err}</p>}

          <Button type="submit" className="w-full h-11 text-base font-semibold" disabled={busy || code.length < 6}>
            {busy ? 'Verifying code…' : 'Verify and continue'}
          </Button>

          <div className="flex items-center justify-between text-sm pt-2">
            <button
              type="button"
              disabled={busy || resendCooldown > 0}
              className="inline-flex items-center gap-1.5 font-medium text-primary underline-offset-4 hover:underline disabled:opacity-50 disabled:no-underline"
              onClick={() => void resend()}
            >
              <RotateCw className={`size-3.5 ${busy ? 'animate-spin' : ''}`} />
              {resendCooldown > 0 ? `Resend code in ${resendCooldown}s` : 'Resend code'}
            </button>
            <button
              type="button"
              className="text-muted-foreground underline-offset-4 hover:underline hover:text-foreground"
              onClick={() => {
                setMode('in');
                setErr('');
                setInfo('');
              }}
            >
              Back to sign in
            </button>
          </div>
        </form>
      ) : (
        <form onSubmit={submit} className="mt-8 space-y-4">
          {mode === 'up' && (
            <div>
              <Label htmlFor="name">Full Name</Label>
              <Input
                id="name"
                name="name"
                required
                minLength={2}
                autoComplete="name"
                value={name}
                onChange={e => setName(e.target.value)}
                placeholder="Jane Doe"
              />
            </div>
          )}

          <div>
            <Label htmlFor="email">Email</Label>
            <Input
              id="email"
              name="email"
              type="email"
              required
              autoComplete="email"
              value={email}
              onChange={e => setEmail(e.target.value.trim())}
              placeholder="you@example.com"
            />
          </div>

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
                value={password}
                onChange={e => setPassword(e.target.value)}
                placeholder="••••••••"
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
            <>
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
                    placeholder="••••••••"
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

              <div>
                <Label htmlFor="referral-code" className="flex items-center justify-between">
                  <span>Referral or Marketer Code (Optional)</span>
                  {validatingRef && <span className="text-[11px] text-muted-foreground">Checking code…</span>}
                </Label>
                <Input
                  id="referral-code"
                  name="referralCode"
                  value={referralInput}
                  onChange={e => void handleCheckManualReferralCode(e.target.value)}
                  placeholder="e.g. ZM-8K4P9X"
                  className="font-mono uppercase"
                />
                {referralError && (
                  <p className="mt-1 flex items-center gap-1 text-xs font-medium text-amber-600 dark:text-amber-400">
                    <AlertCircle className="size-3.5 shrink-0" />
                    <span>{referralError}</span>
                  </p>
                )}
              </div>
            </>
          )}

          {err && <p role="alert" className="text-sm font-medium text-destructive">{err}</p>}

          <Button type="submit" className="w-full h-11 text-base font-semibold" disabled={busy}>
            {busy ? 'Please wait…' : mode === 'in' ? 'Sign in' : 'Create account'}
          </Button>

          <button
            type="button"
            className="w-full text-center text-sm text-muted-foreground underline underline-offset-4 hover:text-foreground"
            onClick={() => {
              setMode(mode === 'in' ? 'up' : 'in');
              setErr('');
            }}
          >
            {mode === 'in' ? 'New to Zitro Market? Create an account' : 'Already have an account? Sign in'}
          </button>

          {mode === 'in' && email && (
            <button
              type="button"
              className="w-full text-center text-xs text-primary hover:underline"
              onClick={() => {
                setMode('code');
                setInfo('Enter the 6-digit code from your verification email, or request a new code.');
              }}
            >
              I have a verification code
            </button>
          )}
        </form>
      )}
    </main>
  );
}
