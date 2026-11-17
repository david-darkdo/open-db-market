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

  const [mode, setMode] = useState<'in' | 'up' | 'confirm_sent'>(() => (urlMode || (urlRef || urlMkt ? 'up' : 'in')));
  const [name, setName] = useState('');
  const [email, setEmail] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [showConfirmPassword, setShowConfirmPassword] = useState(false);
  const [password, setPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [googleBusy, setGoogleBusy] = useState(false);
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

  async function handleGoogleSignIn() {
    setErr('');
    setInfo('');
    setGoogleBusy(true);
    try {
      if (referralInput) {
        storeReferralAttribution(referralInput, referralMethod, '/auth');
      }
      if (marketerCode) {
        storeMarketerCapture(marketerCode, 'link', '/auth');
      }

      if (postAuthTarget && postAuthTarget !== '/') {
        sessionStorage.setItem('postAuthRedirect', postAuthTarget);
      } else {
        sessionStorage.removeItem('postAuthRedirect');
      }

      const redirectTo = `${window.location.origin}/auth/callback`;
      const { error } = await supabase.auth.signInWithOAuth({
        provider: 'google',
        options: {
          redirectTo,
          queryParams: {
            access_type: 'offline',
            prompt: 'select_account',
          },
        },
      });

      if (error) throw error;
    } catch (err: any) {
      setErr(err?.message || 'Google authentication could not be initiated.');
      setGoogleBusy(false);
    }
  }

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

      if (error) throw error;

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
        {mode === 'in' ? 'Welcome back.' : mode === 'up' ? 'Create your account.' : 'Check your email.'}
      </h1>
      <p className="mt-2 text-sm text-muted-foreground">
        {mode === 'confirm_sent'
          ? 'Please check your email and click the confirmation link to verify your account.'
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
      ) : (
        <div className="mt-8 space-y-5">
          <Button
            type="button"
            variant="outline"
            disabled={busy || googleBusy}
            onClick={() => void handleGoogleSignIn()}
            className="w-full h-11 text-sm font-semibold flex items-center justify-center gap-3 border-border/80 hover:bg-muted/50 transition-colors shadow-xs"
          >
            {googleBusy ? (
              <RotateCw className="size-4 animate-spin text-muted-foreground" />
            ) : (
              <svg className="size-4.5 shrink-0" viewBox="0 0 24 24" aria-hidden="true">
                <path
                  fill="#4285F4"
                  d="M23.745 12.27c0-.7-.06-1.4-.19-2.07H12v4.51h6.6c-.29 1.52-1.14 2.8-2.4 3.66v3.05h3.88c2.27-2.09 3.66-5.17 3.66-9.15z"
                />
                <path
                  fill="#34A853"
                  d="M12 24c3.24 0 5.95-1.08 7.93-2.91l-3.88-3.05c-1.08.72-2.45 1.16-4.05 1.16-3.12 0-5.77-2.1-6.72-4.93H1.25v3.15C3.26 21.36 7.34 24 12 24z"
                />
                <path
                  fill="#FBBC05"
                  d="M5.28 14.27c-.25-.72-.38-1.49-.38-2.27s.13-1.55.38-2.27V6.58H1.25C.45 8.18 0 10.03 0 12s.45 3.82 1.25 5.42l4.03-3.15z"
                />
                <path
                  fill="#EA4335"
                  d="M12 4.75c1.77 0 3.35.61 4.6 1.8l3.42-3.42C17.95 1.19 15.24 0 12 0 7.34 0 3.26 2.64 1.25 6.58l4.03 3.15c.95-2.83 3.6-4.98 6.72-4.98z"
                />
              </svg>
            )}
            <span>{googleBusy ? 'Connecting to Google…' : 'Continue with Google'}</span>
          </Button>

          <div className="relative flex items-center justify-center">
            <div className="absolute inset-0 flex items-center">
              <span className="w-full border-t border-border/60" />
            </div>
            <span className="relative bg-background px-3 text-xs uppercase text-muted-foreground font-medium">
              Or continue with email
            </span>
          </div>

          <form onSubmit={submit} className="space-y-4">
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
                  disabled={busy || googleBusy}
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
                disabled={busy || googleBusy}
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
                  disabled={busy || googleBusy}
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
                      disabled={busy || googleBusy}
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
                    disabled={busy || googleBusy}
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

            <Button type="submit" className="w-full h-11 text-base font-semibold" disabled={busy || googleBusy}>
              {busy ? 'Please wait…' : mode === 'in' ? 'Sign in' : 'Create account'}
            </Button>

            <button
              type="button"
              className="w-full text-center text-sm text-muted-foreground underline underline-offset-4 hover:text-foreground"
              disabled={busy || googleBusy}
              onClick={() => {
                setMode(mode === 'in' ? 'up' : 'in');
                setErr('');
              }}
            >
              {mode === 'in' ? 'New to Zitro Market? Create an account' : 'Already have an account? Sign in'}
            </button>
          </form>
        </div>
      )}
    </main>
  );
}
