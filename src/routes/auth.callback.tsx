import { createFileRoute, useNavigate } from '@tanstack/react-router';
import { useEffect, useState } from 'react';
import { Loader2 } from 'lucide-react';
import { supabase } from '@/integrations/supabase/client';
import { syncPendingReferralAttribution } from '@/lib/referrals';
import { syncPendingMarketerAttribution } from '@/lib/marketers';
import { toast } from 'sonner';

export const Route = createFileRoute('/auth/callback')({
  component: AuthCallbackPage,
});

function AuthCallbackPage() {
  const navigate = useNavigate();
  const [error, setError] = useState('');

  useEffect(() => {
    async function handleAuthCallback() {
      try {
        // Check for OAuth cancellation or error params in URL query or hash
        const params = new URLSearchParams(window.location.search);
        const hashParams = new URLSearchParams(window.location.hash.replace(/^#/, ''));
        const errorParam = params.get('error') || hashParams.get('error');
        const errorDesc = params.get('error_description') || hashParams.get('error_description');

        if (errorParam) {
          if (errorParam === 'access_denied' || (errorDesc && errorDesc.toLowerCase().includes('cancel'))) {
            toast.info('Sign-in with Google was cancelled.');
            navigate({ to: '/auth', replace: true });
            return;
          }
          throw new Error(errorDesc || errorParam || 'Authentication could not be completed.');
        }

        const resolveDestination = () => {
          const redirectTarget = sessionStorage.getItem('postAuthRedirect');
          if (redirectTarget) sessionStorage.removeItem('postAuthRedirect');
          return (redirectTarget && redirectTarget.startsWith('/') && !redirectTarget.startsWith('//'))
            ? redirectTarget
            : '/';
        };

        const { data, error: sessionErr } = await supabase.auth.getSession();
        if (sessionErr) throw sessionErr;

        if (data.session) {
          await Promise.all([
            syncPendingReferralAttribution(data.session.user?.id),
            syncPendingMarketerAttribution(data.session.user?.id),
          ]);
          toast.success('Welcome to Zitro Market!');
          const dest = resolveDestination();
          if (dest === '/') {
            navigate({ to: '/', search: { category: '' }, replace: true });
          } else {
            navigate({ to: dest as any, replace: true });
          }
          return;
        }

        // Check if there is an auth code in the query params to exchange
        const code = params.get('code');
        if (code) {
          const { data: exData, error: exchangeErr } = await supabase.auth.exchangeCodeForSession(code);
          if (exchangeErr) throw exchangeErr;
          await Promise.all([
            syncPendingReferralAttribution(exData?.session?.user?.id),
            syncPendingMarketerAttribution(exData?.session?.user?.id),
          ]);
          toast.success('Welcome to Zitro Market!');
          const dest = resolveDestination();
          if (dest === '/') {
            navigate({ to: '/', search: { category: '' }, replace: true });
          } else {
            navigate({ to: dest as any, replace: true });
          }
          return;
        }

        // Check if there is a token_hash in query params
        const tokenHash = params.get('token_hash');
        const type = params.get('type');
        if (tokenHash && type) {
          const { data: otpData, error: otpErr } = await supabase.auth.verifyOtp({
            token_hash: tokenHash,
            type: type as any,
          });
          if (otpErr) throw otpErr;
          await Promise.all([
            syncPendingReferralAttribution(otpData?.user?.id),
            syncPendingMarketerAttribution(otpData?.user?.id),
          ]);
          toast.success('Account verified!');
          const dest = resolveDestination();
          if (dest === '/') {
            navigate({ to: '/', search: { category: '' }, replace: true });
          } else {
            navigate({ to: dest as any, replace: true });
          }
          return;
        }

        // If no active session or code, redirect to auth sign in
        navigate({ to: '/auth', replace: true });
      } catch (err: any) {
        setError(err?.message || 'Verification could not be completed.');
      }
    }

    void handleAuthCallback();
  }, [navigate]);

  if (error) {
    return (
      <main className="mx-auto min-h-[60vh] max-w-md px-5 py-20 text-center">
        <h1 className="text-2xl font-bold text-destructive">Verification Error</h1>
        <p className="mt-3 text-sm text-muted-foreground">{error}</p>
        <button
          type="button"
          onClick={() => navigate({ to: '/auth', replace: true })}
          className="mt-6 inline-flex items-center justify-center rounded-md bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground hover:bg-primary/90"
        >
          Return to Sign In
        </button>
      </main>
    );
  }

  return (
    <main className="mx-auto min-h-[60vh] max-w-md px-5 py-20 text-center">
      <Loader2 className="mx-auto size-8 animate-spin text-primary" />
      <h1 className="mt-4 text-xl font-bold">Verifying your account…</h1>
      <p className="mt-2 text-xs text-muted-foreground">Please wait while we establish your secure session.</p>
    </main>
  );
}
