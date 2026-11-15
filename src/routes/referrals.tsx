import { createFileRoute, Link } from '@tanstack/react-router';
import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import {
  Check,
  CheckCircle2,
  Circle,
  Clock,
  Coins,
  Copy,
  ExternalLink,
  Gift,
  MessageCircle,
  Package,
  RefreshCw,
  Share2,
  ShieldAlert,
  Sparkles,
  Store,
  TrendingUp,
  UserCheck,
  Users,
  Wallet,
} from 'lucide-react';
import { toast } from 'sonner';
import { useAuth } from '@/lib/auth';
import { pageHead } from '@/lib/seo';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import {
  buildReferralShareMessage,
  commitReferralAttribution,
  fetchMyReferralDashboard,
  formatMilestoneLabel,
  normalizeReferralCodeInput,
} from '@/lib/referrals';

export const Route = createFileRoute('/referrals')({
  head: () =>
    pageHead(
      'Referrals & Onboarding',
      'Invite businesses and individuals to Zitro Market, track onboarding milestones, and earn Zitro Coins.',
      { noindex: true }
    ),
  component: ReferralsPage,
});

function ReferralsPage() {
  const { user, loading: authLoading } = useAuth();
  const qc = useQueryClient();

  const [copiedCode, setCopiedCode] = useState(false);
  const [copiedLink, setCopiedLink] = useState(false);
  const [manualCode, setManualCode] = useState('');
  const [claimingCode, setClaimingCode] = useState(false);
  const [claimError, setClaimError] = useState('');

  const {
    data: dashboard,
    isLoading,
    error,
    refetch,
    isFetching,
  } = useQuery({
    queryKey: ['my-referral-dashboard', user?.id],
    enabled: !!user?.id,
    queryFn: () => fetchMyReferralDashboard(),
  });

  if (authLoading || (user && isLoading)) {
    return (
      <main className="mx-auto max-w-5xl px-4 py-12 text-center text-sm text-muted-foreground">
        Loading your Referral &amp; Onboarding Hub…
      </main>
    );
  }

  if (!user) {
    return (
      <main className="mx-auto max-w-md px-5 py-20 text-center">
        <div className="mx-auto grid size-16 place-items-center rounded-full bg-primary/10 text-primary">
          <Gift className="size-8" />
        </div>
        <h1 className="mt-4 font-display text-2xl font-extrabold">Referrals &amp; Onboarding</h1>
        <p className="mt-2 text-sm text-muted-foreground">
          Sign in to access your unique referral code, share your invite link, and track your onboarding milestones.
        </p>
        <Button asChild className="mt-6">
          <Link to="/auth" search={{ redirect: '/referrals' }}>
            Sign in to continue
          </Link>
        </Button>
      </main>
    );
  }

  if (error || !dashboard) {
    return (
      <main className="mx-auto max-w-xl px-4 py-16 text-center">
        <p className="text-sm font-medium text-destructive">
          {(error as any)?.message || 'Unable to load referral dashboard.'}
        </p>
        <Button variant="outline" size="sm" className="mt-4" onClick={() => void refetch()}>
          Retry
        </Button>
      </main>
    );
  }

  const { identity, stats, referred_users, reward_history, my_onboarding, enabled_rules } = dashboard;
  const sharePayload = buildReferralShareMessage(identity.referral_link, identity.code);

  const handleCopyCode = async () => {
    try {
      await navigator.clipboard.writeText(identity.code);
      setCopiedCode(true);
      toast.success('Referral code copied!');
      setTimeout(() => setCopiedCode(false), 2000);
    } catch {
      window.prompt('Copy your referral code:', identity.code);
    }
  };

  const handleCopyLink = async () => {
    try {
      await navigator.clipboard.writeText(identity.referral_link);
      setCopiedLink(true);
      toast.success('Referral link copied!');
      setTimeout(() => setCopiedLink(false), 2000);
    } catch {
      window.prompt('Copy your referral link:', identity.referral_link);
    }
  };

  const handleNativeShare = async () => {
    if (typeof navigator !== 'undefined' && navigator.share) {
      try {
        await navigator.share({
          title: 'Join Zitro Market',
          text: sharePayload.shareText,
          url: identity.referral_link,
        });
        return;
      } catch {
        // User cancelled or share failed; fall back to copy link
      }
    }
    await handleCopyLink();
  };

  const handleApplyManualCode = async (e: React.FormEvent) => {
    e.preventDefault();
    setClaimError('');
    const clean = normalizeReferralCodeInput(manualCode);
    if (!clean || clean.length < 4) {
      setClaimError('Please enter a valid referral code.');
      return;
    }
    setClaimingCode(true);
    try {
      await commitReferralAttribution(user.id, clean, 'manual_code');
      setManualCode('');
      toast.success('Referral code applied to your account!');
      await refetch();
      void qc.invalidateQueries({ queryKey: ['user-wallet-summary'] });
    } catch (err: any) {
      setClaimError(err?.message || 'Could not apply referral code.');
    } finally {
      setClaimingCode(false);
    }
  };

  // Map user's own milestones
  const milestoneMap = new Map(
    (my_onboarding.milestones || []).map((m) => [m.milestone_key, m])
  );
  const isProfileComplete =
    Boolean(my_onboarding.profile_completed_ok) ||
    ['completed', 'reward_pending', 'rewarded', 'under_review'].includes(
      milestoneMap.get('profile_completed')?.status ?? ''
    );
  const isSixProductsComplete = ['completed', 'reward_pending', 'rewarded', 'under_review'].includes(
    milestoneMap.get('onboarding_6_products')?.status ?? ''
  );
  const isSubConfirmed = ['completed', 'reward_pending', 'rewarded', 'under_review'].includes(
    milestoneMap.get('subscription_confirmed')?.status ?? ''
  );

  // Map enabled rules by milestone + recipient_role
  const getEnabledRewardFor = (milestoneKey: string, role: 'referrer' | 'referred_user') => {
    const found = (enabled_rules || []).find(
      (r) => r.milestone_key === milestoneKey && r.recipient_role === role && r.reward_coins > 0
    );
    return found ? found.reward_coins : 0;
  };

  const onboardingSteps = [
    {
      step: 1,
      key: 'registered',
      title: 'Create your Zitro Market account',
      description: 'Your account is active and connected to your unified Zitro Coin wallet.',
      completed: true,
      actionLabel: null,
      actionTo: null,
      rewardCoins: getEnabledRewardFor('registered', 'referred_user'),
    },
    {
      step: 2,
      key: 'profile_completed',
      title: 'Complete your profile & seller details',
      description: my_onboarding.has_display_name === false
        ? 'Add your display name in your account profile plus your business name, WhatsApp number, category, and location in Seller Studio.'
        : 'Ensure your account name, business description, niche category, location, and WhatsApp contact are complete so buyers trust and reach you.',
      completed: isProfileComplete,
      actionLabel: my_onboarding.has_seller ? 'Review Business Profile' : 'Open Seller Showroom',
      actionTo: '/sell',
      rewardCoins: getEnabledRewardFor('profile_completed', 'referred_user'),
    },
    {
      step: 3,
      key: 'showroom_setup',
      title: 'Set up your public showroom presence',
      description:
        'Your showroom gives your business a dedicated link to share with customers across WhatsApp and social media.',
      completed: my_onboarding.has_seller,
      actionLabel: my_onboarding.has_seller ? 'Open Studio' : 'Create Showroom',
      actionTo: '/sell',
      rewardCoins: 0,
    },
    {
      step: 4,
      key: 'onboarding_6_products',
      title: `Upload ${my_onboarding.product_threshold} active products (Free Starter Merchant allowance)`,
      description: `Use your free ${my_onboarding.free_plan_limit}-product Starter Merchant entitlement to publish ${my_onboarding.product_threshold} complete products with photos, pricing, and specifications (${my_onboarding.published_products_count}/${my_onboarding.product_threshold} published).`,
      completed: isSixProductsComplete,
      actionLabel: 'Upload Products',
      actionTo: '/sell',
      rewardCoins: getEnabledRewardFor('onboarding_6_products', 'referred_user'),
    },
    {
      step: 5,
      key: 'subscription_confirmed',
      title: 'Activate a paid subscription plan when ready',
      description:
        'Unlock higher product allowances, multiple categories/subcategories, video uploads, and priority marketplace discovery.',
      completed: isSubConfirmed,
      actionLabel: 'Explore Plans',
      actionTo: '/subscription',
      rewardCoins: getEnabledRewardFor('subscription_confirmed', 'referred_user'),
    },
  ];

  return (
    <main className="mx-auto max-w-5xl px-4 pb-24 pt-6 space-y-8">
      {/* Header */}
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div>
          <div className="inline-flex items-center gap-1.5 rounded-full bg-primary/10 px-3 py-1 text-xs font-bold text-primary">
            <Sparkles className="size-3.5" />
            <span>Zitro Growth &amp; Onboarding Engine</span>
          </div>
          <h1 className="mt-2 font-display text-2xl font-extrabold tracking-tight sm:text-3xl">
            Referrals &amp; Business Onboarding
          </h1>
          <p className="mt-1 text-sm text-muted-foreground max-w-2xl">
            Invite fellow merchants and buyers to Zitro Market, help them build their showroom presence, and track verified milestones in real time.
          </p>
        </div>

        <div className="flex items-center gap-2">
          <Button
            type="button"
            variant="outline"
            size="sm"
            onClick={() => void refetch()}
            disabled={isFetching}
          >
            <RefreshCw className={`size-3.5 mr-1.5 ${isFetching ? 'animate-spin' : ''}`} />
            Refresh
          </Button>
          <Button asChild variant="outline" size="sm">
            <Link to="/wallet">
              <Wallet className="size-3.5 mr-1.5 text-amber-500" />
              Zitro Wallet
            </Link>
          </Button>
        </div>
      </div>

      {/* Section A: Referral Identity Card */}
      <section
        aria-label="Your Referral Identity"
        className="rounded-2xl border bg-card p-5 shadow-xs sm:p-6"
      >
        <div className="flex flex-col gap-6 lg:flex-row lg:items-center lg:justify-between">
          <div className="space-y-2 max-w-xl">
            <h2 className="font-display text-lg font-extrabold text-foreground flex items-center gap-2">
              <Gift className="size-5 text-primary" />
              <span>Your Unique Referral Link &amp; Code</span>
            </h2>
            <p className="text-xs sm:text-sm text-muted-foreground leading-relaxed">
              Share your personal referral link or code: <em className="text-foreground font-medium">&ldquo;Join Zitro Market, create your business presence, upload your products, and grow your visibility.&rdquo;</em>
            </p>
            {!identity.is_active && (
              <div className="mt-2 inline-flex items-center gap-1.5 rounded-lg border border-destructive/30 bg-destructive/10 px-3 py-1.5 text-xs font-semibold text-destructive">
                <ShieldAlert className="size-4" />
                <span>Your referral code is currently suspended by administration.</span>
              </div>
            )}
          </div>

          <div className="flex flex-col gap-3 sm:flex-row sm:items-center">
            {/* Referral Code Pill */}
            <div className="flex items-center justify-between gap-3 rounded-xl border bg-secondary/50 px-4 py-2.5">
              <div>
                <span className="block text-[10px] font-bold uppercase tracking-wider text-muted-foreground">
                  Referral Code
                </span>
                <span
                  data-testid="referral-code-display"
                  className="font-mono text-lg font-black tracking-wider text-foreground"
                >
                  {identity.code}
                </span>
              </div>
              <Button
                type="button"
                size="sm"
                variant="secondary"
                onClick={() => void handleCopyCode()}
                aria-label="Copy referral code"
              >
                {copiedCode ? <Check className="size-4 text-emerald-500" /> : <Copy className="size-4" />}
                <span className="ml-1.5 text-xs font-semibold">{copiedCode ? 'Copied' : 'Copy Code'}</span>
              </Button>
            </div>
          </div>
        </div>

        {/* Shareable Link & Share Actions */}
        <div className="mt-5 flex flex-col gap-3 border-t pt-4 sm:flex-row sm:items-center">
          <div className="flex-1 min-w-0">
            <Label htmlFor="referral-link-input" className="sr-only">
              Referral Link
            </Label>
            <Input
              id="referral-link-input"
              readOnly
              value={identity.referral_link}
              className="font-mono text-xs bg-secondary/30"
            />
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <Button type="button" size="sm" onClick={() => void handleCopyLink()}>
              {copiedLink ? <Check className="size-4 mr-1.5" /> : <Copy className="size-4 mr-1.5" />}
              {copiedLink ? 'Link Copied' : 'Copy Link'}
            </Button>

            <Button
              asChild
              size="sm"
              variant="outline"
              className="border-emerald-500/30 bg-emerald-500/10 text-emerald-700 hover:bg-emerald-500/20 dark:text-emerald-300"
            >
              <a href={sharePayload.whatsappUrl} target="_blank" rel="noopener noreferrer">
                <MessageCircle className="size-4 mr-1.5" />
                Share on WhatsApp
              </a>
            </Button>

            <Button type="button" size="sm" variant="outline" onClick={() => void handleNativeShare()}>
              <Share2 className="size-4 mr-1.5" />
              Share
            </Button>
          </div>
        </div>
      </section>

      {/* Section B: Referral Performance Metrics */}
      <section aria-label="Referral Performance">
        <h2 className="mb-3 font-display text-base font-extrabold uppercase tracking-wider text-muted-foreground">
          Your Referral Impact
        </h2>
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-6">
          <div className="rounded-xl border bg-card p-4 shadow-2xs">
            <div className="flex items-center justify-between text-muted-foreground">
              <span className="text-[11px] font-bold uppercase">Registered</span>
              <Users className="size-4 text-primary" />
            </div>
            <p className="mt-2 font-display text-2xl font-black text-foreground">
              {stats.total_registered}
            </p>
            <p className="mt-0.5 text-[11px] text-muted-foreground">
              {stats.total_visits} link {stats.total_visits === 1 ? 'visit' : 'visits'}
            </p>
          </div>

          <div className="rounded-xl border bg-card p-4 shadow-2xs">
            <div className="flex items-center justify-between text-muted-foreground">
              <span className="text-[11px] font-bold uppercase">Profiles Done</span>
              <UserCheck className="size-4 text-primary" />
            </div>
            <p className="mt-2 font-display text-2xl font-black text-foreground">
              {stats.profile_completed_count}
            </p>
            <p className="mt-0.5 text-[11px] text-muted-foreground">Showrooms completed</p>
          </div>

          <div className="rounded-xl border bg-card p-4 shadow-2xs">
            <div className="flex items-center justify-between text-muted-foreground">
              <span className="text-[11px] font-bold uppercase">6 Products</span>
              <Package className="size-4 text-primary" />
            </div>
            <p className="mt-2 font-display text-2xl font-black text-foreground">
              {stats.six_products_count}
            </p>
            <p className="mt-0.5 text-[11px] text-muted-foreground">Active catalogues</p>
          </div>

          <div className="rounded-xl border bg-card p-4 shadow-2xs">
            <div className="flex items-center justify-between text-muted-foreground">
              <span className="text-[11px] font-bold uppercase">Subscribed</span>
              <TrendingUp className="size-4 text-emerald-500" />
            </div>
            <p className="mt-2 font-display text-2xl font-black text-foreground">
              {stats.subscribed_count}
            </p>
            <p className="mt-0.5 text-[11px] text-muted-foreground">Confirmed paid plans</p>
          </div>

          <div className="rounded-xl border bg-card p-4 shadow-2xs">
            <div className="flex items-center justify-between text-muted-foreground">
              <span className="text-[11px] font-bold uppercase">Coins Earned</span>
              <Coins className="size-4 text-amber-500" />
            </div>
            <p className="mt-2 font-display text-2xl font-black text-amber-500">
              {stats.total_coins_earned.toLocaleString()}
            </p>
            <p className="mt-0.5 text-[11px] text-muted-foreground">
              {stats.credited_rewards_count} credited {stats.credited_rewards_count === 1 ? 'reward' : 'rewards'}
            </p>
          </div>

          <div className="rounded-xl border bg-card p-4 shadow-2xs">
            <div className="flex items-center justify-between text-muted-foreground">
              <span className="text-[11px] font-bold uppercase">Pending / Under Review</span>
              <Clock className="size-4 text-muted-foreground" />
            </div>
            <p className="mt-2 font-display text-2xl font-black text-foreground">
              {stats.pending_rewards_coins.toLocaleString()}
            </p>
            <p className="mt-0.5 text-[11px] text-muted-foreground">Awaiting approval or settlement</p>
          </div>
        </div>
      </section>

      {/* Section E: New-User Onboarding Experience & Manual Referral Code Fallback */}
      <section
        aria-label="Your Onboarding Journey"
        className="rounded-2xl border bg-card p-5 shadow-xs sm:p-6"
      >
        <div className="flex flex-wrap items-start justify-between gap-4 border-b pb-4">
          <div>
            <h2 className="font-display text-lg font-extrabold text-foreground flex items-center gap-2">
              <Store className="size-5 text-primary" />
              <span>Your Business Onboarding Journey</span>
            </h2>
            <p className="mt-1 text-xs sm:text-sm text-muted-foreground">
              Complete each milestone below to establish your business presence and maximize your showroom discovery on Zitro Market.
            </p>
          </div>

          {my_onboarding.was_referred && (
            <div className="inline-flex items-center gap-2 rounded-xl border border-emerald-500/30 bg-emerald-500/10 px-3 py-1.5 text-xs font-semibold text-emerald-700 dark:text-emerald-300">
              <CheckCircle2 className="size-4 text-emerald-500" />
              <span>
                Referred by <strong>{my_onboarding.referrer_display_name}</strong> ({my_onboarding.referral_code_used})
              </span>
            </div>
          )}
        </div>

        {/* Optional Manual Referral Code Entry for newly registered unattributed users */}
        {!my_onboarding.was_referred && !my_onboarding.has_seller && (
          <form
            onSubmit={handleApplyManualCode}
            className="mt-4 flex flex-col gap-2 rounded-xl border border-dashed bg-secondary/30 p-3.5 sm:flex-row sm:items-center sm:justify-between"
          >
            <div className="space-y-0.5">
              <p className="text-xs font-bold text-foreground">Were you invited by a Zitro Market member?</p>
              <p className="text-[11px] text-muted-foreground">
                Enter their referral code before opening your seller showroom to link your account.
              </p>
              {claimError && <p className="text-xs font-medium text-destructive">{claimError}</p>}
            </div>
            <div className="flex items-center gap-2">
              <Input
                value={manualCode}
                onChange={(e) => setManualCode(normalizeReferralCodeInput(e.target.value))}
                placeholder="ZM-XXXXXX"
                className="h-9 w-36 font-mono text-xs uppercase"
              />
              <Button type="submit" size="sm" disabled={claimingCode || !manualCode}>
                {claimingCode ? 'Applying…' : 'Apply Code'}
              </Button>
            </div>
          </form>
        )}

        {/* 5-Step Onboarding Checklist */}
        <div className="mt-5 grid gap-3">
          {onboardingSteps.map((s) => (
            <div
              key={s.key}
              className={`flex flex-col justify-between gap-3 rounded-xl border p-4 transition sm:flex-row sm:items-center ${
                s.completed
                  ? 'border-emerald-500/25 bg-emerald-500/5'
                  : 'border-border bg-background hover:border-primary/40'
              }`}
            >
              <div className="flex items-start gap-3">
                <div className="mt-0.5">
                  {s.completed ? (
                    <CheckCircle2 className="size-5 text-emerald-500 shrink-0" />
                  ) : (
                    <Circle className="size-5 text-muted-foreground shrink-0" />
                  )}
                </div>
                <div>
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
                      Step {s.step}
                    </span>
                    <h3 className="text-sm font-bold text-foreground">{s.title}</h3>
                    {s.completed && (
                      <span className="rounded-full bg-emerald-500/15 px-2 py-0.5 text-[10px] font-bold text-emerald-600 dark:text-emerald-400">
                        Completed
                      </span>
                    )}
                    {s.rewardCoins > 0 && (
                      <span className="inline-flex items-center gap-1 rounded-full bg-amber-500/15 px-2 py-0.5 text-[10px] font-bold text-amber-500">
                        <Coins className="size-3" />+{s.rewardCoins} Coins
                      </span>
                    )}
                  </div>
                  <p className="mt-1 text-xs text-muted-foreground">{s.description}</p>
                </div>
              </div>

              {s.actionTo && s.actionLabel && (
                <Button
                  asChild
                  size="sm"
                  variant={s.completed ? 'outline' : 'default'}
                  className="shrink-0 self-start sm:self-center"
                >
                  <Link to={s.actionTo as any}>
                    <span>{s.actionLabel}</span>
                    <ExternalLink className="size-3.5 ml-1.5" />
                  </Link>
                </Button>
              )}
            </div>
          ))}
        </div>
      </section>

      {/* Section C: Referred Users Progress Table */}
      <section
        aria-label="Referred Users Progress"
        className="rounded-2xl border bg-card p-5 shadow-xs sm:p-6"
      >
        <div className="mb-4">
          <h2 className="font-display text-lg font-extrabold text-foreground">
            Your Referred Members &amp; Milestone Progress
          </h2>
          <p className="text-xs text-muted-foreground">
            Track the onboarding journey of businesses and individuals who registered with your referral link or code.
          </p>
        </div>

        {referred_users.length === 0 ? (
          <div className="rounded-xl border border-dashed py-10 text-center">
            <Users className="mx-auto size-8 text-muted-foreground/50" />
            <p className="mt-2 text-sm font-semibold text-foreground">No referred registrations yet</p>
            <p className="mt-1 text-xs text-muted-foreground max-w-md mx-auto">
              Share your referral link or code above. When someone creates an account using your invite, their onboarding milestones will appear here.
            </p>
          </div>
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-left text-xs">
              <thead>
                <tr className="border-b text-[11px] font-bold uppercase tracking-wider text-muted-foreground">
                  <th className="pb-3 pr-4">Member / Showroom</th>
                  <th className="pb-3 px-3">Joined</th>
                  <th className="pb-3 px-3">Current Milestone</th>
                  <th className="pb-3 px-3">6-Product Progress</th>
                  <th className="pb-3 px-3">Paid Plan</th>
                  <th className="pb-3 pl-3 text-right">Coins Earned</th>
                </tr>
              </thead>
              <tbody className="divide-y">
                {referred_users.map((u) => (
                  <tr key={u.attribution_id} className="hover:bg-secondary/20">
                    <td className="py-3.5 pr-4 font-semibold text-foreground">
                      <div>{u.display_name}</div>
                      <span className="text-[10px] font-normal text-muted-foreground capitalize">
                        {u.seller_mode ? `${u.seller_mode} business` : 'Registered account'} · via {u.attribution_method.replace('_', ' ')}
                      </span>
                    </td>
                    <td className="py-3.5 px-3 text-muted-foreground whitespace-nowrap">
                      {new Date(u.registered_at).toLocaleDateString()}
                    </td>
                    <td className="py-3.5 px-3">
                      <span className="inline-flex items-center gap-1 rounded-full bg-primary/10 px-2.5 py-0.5 text-[11px] font-semibold text-primary">
                        {formatMilestoneLabel(u.highest_milestone)}
                      </span>
                    </td>
                    <td className="py-3.5 px-3">
                      <div className="flex items-center gap-2">
                        <div className="h-2 w-20 overflow-hidden rounded-full bg-secondary">
                          <div
                            className="h-full bg-primary transition-all"
                            style={{
                              width: `${Math.min(
                                100,
                                Math.round((u.product_progress / Math.max(1, u.product_threshold)) * 100)
                              )}%`,
                            }}
                          />
                        </div>
                        <span className="font-mono text-[11px] font-semibold">
                          {u.product_progress}/{u.product_threshold}
                        </span>
                      </div>
                    </td>
                    <td className="py-3.5 px-3">
                      {u.subscription_confirmed ? (
                        <span className="inline-flex items-center gap-1 text-emerald-600 dark:text-emerald-400 font-bold">
                          <CheckCircle2 className="size-3.5" /> Confirmed
                        </span>
                      ) : (
                        <span className="text-muted-foreground">Not yet</span>
                      )}
                    </td>
                    <td className="py-3.5 pl-3 text-right font-mono font-bold text-amber-500">
                      {u.coins_earned > 0 ? `+${u.coins_earned.toLocaleString()}` : '—'}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>

      {/* Section D: Reward History */}
      <section
        aria-label="Referral Reward History"
        className="rounded-2xl border bg-card p-5 shadow-xs sm:p-6"
      >
        <div className="mb-4 flex items-center justify-between">
          <div>
            <h2 className="font-display text-lg font-extrabold text-foreground">
              Referral &amp; Onboarding Reward History
            </h2>
            <p className="text-xs text-muted-foreground">
              All credited rewards are deposited directly into your unified Zitro Coin Wallet.
            </p>
          </div>
          <Button asChild variant="ghost" size="sm" className="text-xs">
            <Link to="/wallet">View Full Wallet Ledger</Link>
          </Button>
        </div>

        {reward_history.length === 0 ? (
          <div className="rounded-xl border border-dashed py-8 text-center">
            <Coins className="mx-auto size-7 text-muted-foreground/50" />
            <p className="mt-2 text-xs text-muted-foreground">
              No referral or onboarding rewards have been issued to your account yet.
            </p>
          </div>
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-left text-xs">
              <thead>
                <tr className="border-b text-[11px] font-bold uppercase tracking-wider text-muted-foreground">
                  <th className="pb-3 pr-4">Date</th>
                  <th className="pb-3 px-3">Milestone</th>
                  <th className="pb-3 px-3">Role</th>
                  <th className="pb-3 px-3">Status</th>
                  <th className="pb-3 px-3">Ledger Ref</th>
                  <th className="pb-3 pl-3 text-right">Amount</th>
                </tr>
              </thead>
              <tbody className="divide-y">
                {reward_history.map((rw) => (
                  <tr key={rw.id} className="hover:bg-secondary/20">
                    <td className="py-3 pr-4 text-muted-foreground whitespace-nowrap">
                      {new Date(rw.created_at).toLocaleDateString()}
                    </td>
                    <td className="py-3 px-3">
                      <p className="font-semibold text-foreground">
                        {rw.rule_name || formatMilestoneLabel(rw.milestone_key)}
                      </p>
                      {rw.referred_display_name && (
                        <p className="text-[10px] text-muted-foreground">
                          For: {rw.referred_display_name}
                        </p>
                      )}
                    </td>
                    <td className="py-3 px-3 capitalize text-muted-foreground">
                      {rw.recipient_role.replace('_', ' ')}
                    </td>
                    <td className="py-3 px-3">
                      <span
                        className={`inline-flex rounded-full px-2 py-0.5 text-[10px] font-bold uppercase ${
                          rw.status === 'credited'
                            ? 'bg-emerald-500/15 text-emerald-600 dark:text-emerald-400'
                            : rw.status === 'reversed' || rw.status === 'rejected'
                            ? 'bg-destructive/15 text-destructive'
                            : 'bg-amber-500/15 text-amber-600 dark:text-amber-400'
                        }`}
                      >
                        {rw.status.replace('_', ' ')}
                      </span>
                      {rw.status_explanation && (
                        <p className="mt-0.5 text-[10px] text-muted-foreground">{rw.status_explanation}</p>
                      )}
                      {rw.reversal_reason && (
                        <p className="mt-0.5 text-[10px] text-destructive">Reason: {rw.reversal_reason}</p>
                      )}
                    </td>
                    <td className="py-3 px-3 font-mono text-[11px] text-muted-foreground">
                      {rw.wallet_transaction_id ? rw.wallet_transaction_id.slice(0, 8) + '…' : '—'}
                    </td>
                    <td
                      className={`py-3 pl-3 text-right font-mono font-bold ${
                        rw.status === 'reversed'
                          ? 'line-through text-muted-foreground'
                          : 'text-amber-500'
                      }`}
                    >
                      +{rw.coin_amount.toLocaleString()} Coins
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>
    </main>
  );
}
