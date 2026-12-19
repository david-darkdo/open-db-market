import { createFileRoute, Link } from '@tanstack/react-router';
import { useEffect, useMemo, useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import {
  ArrowRight,
  Building2,
  CheckCircle2,
  Clock,
  Coins,
  Globe2,
  History,
  Info,
  Layers,
  MapPin,
  Megaphone,
  ShieldAlert,
  Sparkles,
  User as UserIcon,
} from 'lucide-react';
import { Button } from '@/components/ui/button';
import { MetallicCardWrapper, getRingStyle } from '@/components/MetallicPromotionRing';
import { pageHead } from '@/lib/seo';
import { formatMoney } from '@/lib/format';
import { supabase } from '@/integrations/supabase/client';
import {
  CampaignObjective,
  CoinCampaignQuoteResult,
  confirmWalletBillingCountry,
  createCampaignQuote,
  fetchActiveClickPricing,
  fetchMyCoinEligibility,
  fetchPromotionTunerConfig,
  fetchWalletSummary,
  launchCoinCampaign,
} from '@/lib/coins';

export const Route = createFileRoute('/wallet')({
  head: () =>
    pageHead('Zitro Coins Wallet', 'Manage your Zitro Coin balance, promotion tuner, and campaign studio.', {
      noindex: true,
    }),
  component: WalletPage,
});

function WalletPage() {
  const [confirmCountryInput, setConfirmCountryInput] = useState<string>('');
  const [isConfirmingCountry, setIsConfirmingCountry] = useState(false);
  const [walletNotice, setWalletNotice] = useState<{ type: 'success' | 'error'; text: string } | null>(null);

  // Section 2: Listing Promotion Tuner state
  const [tunerStepIndex, setTunerStepIndex] = useState<number>(0);

  // Section 3: Campaign Studio state
  const [objective, setObjective] = useState<CampaignObjective>('product_card_promotion');
  const [targetCountry, setTargetCountry] = useState<string>('NG');
  const [targetRegionId, setTargetRegionId] = useState<string>('');
  const [targetCityId, setTargetCityId] = useState<string>('');
  const [targetLocalityId, setTargetLocalityId] = useState<string>('');
  const [targetCategoryId, setTargetCategoryId] = useState<string>('');
  const [productQuantity, setProductQuantity] = useState<number>(1);
  const [selectedListingIds, setSelectedListingIds] = useState<string[]>([]);
  const [campaignQuote, setCampaignQuote] = useState<CoinCampaignQuoteResult | null>(null);
  const [campaignError, setCampaignError] = useState<string | null>(null);
  const [campaignSuccess, setCampaignSuccess] = useState<string | null>(null);
  const [isQuoting, setIsQuoting] = useState(false);
  const [isLaunching, setIsLaunching] = useState(false);

  const { data: user, isLoading: isLoadingUser } = useQuery({
    queryKey: ['current-user'],
    queryFn: async () => {
      const { data } = await supabase.auth.getUser();
      return data.user;
    },
  });

  const userId = user?.id;

  const { data: wallet, refetch: refetchWallet } = useQuery({
    queryKey: ['user-wallet-summary', userId],
    enabled: !!userId,
    queryFn: () => fetchWalletSummary(userId!),
  });

  const { data: eligibility, refetch: refetchEligibility } = useQuery({
    queryKey: ['coin-eligibility', userId],
    enabled: !!userId,
    queryFn: () => fetchMyCoinEligibility(),
  });

  const billingCountry = eligibility?.billing_country_code ?? wallet?.billing_country_code ?? null;

  const { data: tunerConfig } = useQuery({
    queryKey: ['promotion-tuner-config', userId, billingCountry],
    enabled: !!userId,
    queryFn: () => fetchPromotionTunerConfig(billingCountry),
  });

  const { data: clickPricing = [] } = useQuery({
    queryKey: ['active-click-pricing', billingCountry],
    enabled: !!userId && !!billingCountry,
    queryFn: () => fetchActiveClickPricing(billingCountry!),
  });

  // Seller + published listings for Campaign Studio
  const { data: sellerRecord } = useQuery({
    queryKey: ['wallet-seller-profile', userId],
    enabled: !!userId,
    queryFn: async () => {
      const { data } = await (supabase.from('sellers') as any)
        .select('id, mode, status, country_code, storefronts(display_name, slug)')
        .eq('owner_id', userId)
        .maybeSingle();
      return data as {
        id: string;
        mode: string;
        status: string;
        country_code: string | null;
        storefronts?: { display_name?: string; slug?: string } | null;
      } | null;
    },
  });

  const { data: sellerListings = [] } = useQuery({
    queryKey: ['wallet-campaign-listings', sellerRecord?.id],
    enabled: !!sellerRecord?.id,
    queryFn: async () => {
      const { data } = await (supabase.from('listings') as any)
        .select('id, title, slug, category_id, city, state, status')
        .eq('seller_id', sellerRecord!.id)
        .eq('status', 'published')
        .order('updated_at', { ascending: false });
      return (data || []) as Array<{
        id: string;
        title: string;
        slug: string;
        category_id: string;
        city: string | null;
        state: string | null;
        status: string;
      }>;
    },
  });

  // Geographic taxonomy & active categories for Campaign Studio
  const { data: countries = [] } = useQuery({
    queryKey: ['campaign-countries'],
    enabled: !!userId,
    queryFn: async () => {
      const { data } = await (supabase.from('countries') as any)
        .select('code, name')
        .eq('is_active', true)
        .order('name');
      return (data || []) as Array<{ code: string; name: string }>;
    },
  });

  const { data: regions = [] } = useQuery({
    queryKey: ['campaign-regions', targetCountry],
    enabled: !!userId && !!targetCountry,
    queryFn: async () => {
      const { data } = await (supabase.from('regions') as any)
        .select('id, name, country_code')
        .eq('country_code', targetCountry)
        .eq('is_active', true)
        .order('name');
      return (data || []) as Array<{ id: string; name: string; country_code: string }>;
    },
  });

  const { data: cities = [] } = useQuery({
    queryKey: ['campaign-cities', targetCountry, targetRegionId],
    enabled: !!userId && !!targetCountry,
    queryFn: async () => {
      let q = (supabase.from('cities') as any)
        .select('id, name, region_id')
        .eq('country_code', targetCountry)
        .eq('is_active', true)
        .order('name')
        .limit(200);
      if (targetRegionId) {
        q = q.eq('region_id', targetRegionId);
      }
      const { data } = await q;
      return (data || []) as Array<{ id: string; name: string; region_id: string | null }>;
    },
  });

  const { data: localities = [] } = useQuery({
    queryKey: ['campaign-localities', targetCityId],
    enabled: !!userId && !!targetCityId,
    queryFn: async () => {
      const { data } = await (supabase.from('geo_localities' as any) as any)
        .select('id, name, city_id')
        .eq('city_id', targetCityId)
        .eq('is_active', true)
        .order('name');
      return (data || []) as Array<{ id: string; name: string; city_id: string }>;
    },
  });

  const { data: categories = [] } = useQuery({
    queryKey: ['campaign-categories'],
    enabled: !!userId,
    queryFn: async () => {
      const { data } = await (supabase.from('categories') as any)
        .select('id, name, slug')
        .eq('is_active', true)
        .order('sort_order')
        .order('name');
      return (data || []) as Array<{ id: string; name: string; slug: string }>;
    },
  });

  // Sync defaults cleanly
  useEffect(() => {
    const eligibleList = (eligibility?.eligible_countries || []).filter((c) => c.purchases_enabled);
    if (!confirmCountryInput && eligibleList.length > 0) {
      setConfirmCountryInput(eligibleList[0].country_code);
    }
    if (billingCountry) {
      setTargetCountry(billingCountry);
    }
  }, [eligibility, billingCountry, confirmCountryInput]);

  const tunerTiers = tunerConfig?.tiers || [];
  useEffect(() => {
    if (tunerTiers.length > 0 && tunerStepIndex >= tunerTiers.length) {
      setTunerStepIndex(0);
    }
  }, [tunerTiers.length, tunerStepIndex]);

  const selectedTier = tunerTiers[tunerStepIndex] || null;
  const selectedRingStyle = getRingStyle(selectedTier?.ring_key);
  const tunerPercent = tunerTiers.length > 1 ? (tunerStepIndex / (tunerTiers.length - 1)) * 100 : 0;

  const categoryListings = useMemo(() => {
    if (!targetCategoryId) return sellerListings;
    return sellerListings.filter((l) => l.category_id === targetCategoryId);
  }, [sellerListings, targetCategoryId]);

  useEffect(() => {
    // Keep selected listings valid when category or product quantity changes
    setSelectedListingIds((prev) =>
      prev.filter((id) => categoryListings.some((l) => l.id === id)).slice(0, productQuantity)
    );
    setCampaignQuote(null);
  }, [targetCategoryId, productQuantity, categoryListings]);

  const handleConfirmCountry = async () => {
    if (!confirmCountryInput) return;
    setIsConfirmingCountry(true);
    setWalletNotice(null);
    try {
      await confirmWalletBillingCountry(confirmCountryInput);
      await Promise.all([refetchEligibility(), refetchWallet()]);
      setWalletNotice({
        type: 'success',
        text: `Billing country confirmed (${confirmCountryInput}). Wallet features are unlocked for your region.`,
      });
    } catch (err: any) {
      setWalletNotice({ type: 'error', text: err.message || 'Could not confirm billing country.' });
    } finally {
      setIsConfirmingCountry(false);
    }
  };

  const handleToggleProductSelection = (listingId: string) => {
    setCampaignQuote(null);
    setCampaignError(null);
    setSelectedListingIds((prev) => {
      if (prev.includes(listingId)) {
        return prev.filter((id) => id !== listingId);
      }
      if (prev.length >= productQuantity) {
        return [...prev.slice(1), listingId];
      }
      return [...prev, listingId];
    });
  };

  const handleGenerateCampaignQuote = async () => {
    setCampaignError(null);
    setCampaignSuccess(null);
    if (!targetCategoryId) {
      setCampaignError('Select one target category before requesting a campaign quote.');
      return;
    }
    if (selectedListingIds.length !== productQuantity) {
      setCampaignError(`Select exactly ${productQuantity} published product${productQuantity === 1 ? '' : 's'} matching your quantity.`);
      return;
    }
    setIsQuoting(true);
    try {
      const quote = await createCampaignQuote({
        objective,
        targetCountryCode: targetCountry,
        targetRegionId: targetRegionId || null,
        targetCityId: targetCityId || null,
        targetLocalityId: targetLocalityId || null,
        targetCategoryId,
        productQuantity,
        selectedListingIds,
      });
      setCampaignQuote(quote);
    } catch (err: any) {
      setCampaignQuote(null);
      setCampaignError(err.message || 'Could not generate campaign quote.');
    } finally {
      setIsQuoting(false);
    }
  };

  const handleLaunchCampaign = async () => {
    if (!campaignQuote) return;
    setCampaignError(null);
    setCampaignSuccess(null);
    setIsLaunching(true);
    try {
      await launchCoinCampaign({
        quoteId: campaignQuote.quote_id,
        budgetCoins: campaignQuote.required_starting_coins,
      });
      setCampaignSuccess('Campaign launched.');
    } catch (err: any) {
      setCampaignError(err.message || 'Campaign execution awaits Package 4 click billing activation.');
    } finally {
      setIsLaunching(false);
    }
  };

  if (isLoadingUser) {
    return (
      <div className="mx-auto max-w-5xl px-4 py-12 space-y-6">
        <div className="h-44 animate-pulse rounded-2xl bg-muted" />
        <div className="h-64 animate-pulse rounded-2xl bg-muted" />
      </div>
    );
  }

  if (!userId) {
    return (
      <div className="mx-auto max-w-3xl px-4 py-16 text-center space-y-4">
        <div className="mx-auto flex size-16 items-center justify-center rounded-2xl bg-amber-500/15 text-amber-500">
          <Coins className="size-8" />
        </div>
        <h1 className="font-display text-3xl font-extrabold text-foreground">Zitro Coins Wallet</h1>
        <p className="mx-auto max-w-md text-sm text-muted-foreground">
          Sign in to view your Zitro Coin balance, tune listing promotion click intensity, and configure targeted marketplace campaigns.
        </p>
        <Link to="/auth" search={{ redirect: '/wallet' }}>
          <Button size="lg" className="bg-amber-600 hover:bg-amber-700 text-white font-semibold">
            Sign In to Open Wallet
          </Button>
        </Link>
      </div>
    );
  }

  const totalBalance = Number(wallet?.balance ?? 0);
  const availableCoins = Number(wallet?.spendable_balance ?? 0);
  const reservedCoins = Number(wallet?.reserved_balance ?? 0);
  const purchasedCoins = Number(wallet?.purchased_balance ?? 0);
  const promoCoins = Number(wallet?.free_balance ?? 0);
  const walletType = wallet?.wallet_type ?? eligibility?.wallet_type ?? 'personal';
  const showroomDisplayName = sellerRecord?.storefronts?.display_name || 'Your Promoted Showroom';

  return (
    <div className="mx-auto max-w-5xl px-4 py-8 pb-24 sm:px-6 space-y-8">
      {walletNotice && (
        <div
          className={`flex items-start gap-2 rounded-xl border p-4 text-xs ${
            walletNotice.type === 'success'
              ? 'border-emerald-500/30 bg-emerald-500/10 text-emerald-800 dark:text-emerald-200'
              : 'border-destructive/30 bg-destructive/10 text-destructive'
          }`}
        >
          {walletNotice.type === 'success' ? (
            <CheckCircle2 className="size-4 shrink-0 mt-0.5 text-emerald-600" />
          ) : (
            <ShieldAlert className="size-4 shrink-0 mt-0.5" />
          )}
          <span className="font-medium">{walletNotice.text}</span>
        </div>
      )}

      {/* ================================================================ */}
      {/* PRIMARY SECTION 1: WALLET OVERVIEW                              */}
      {/* ================================================================ */}
      <section aria-labelledby="wallet-overview-heading" className="rounded-2xl border bg-gradient-to-br from-amber-500/12 via-card to-card p-6 shadow-sm space-y-6">
        <div className="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-4">
          <div className="space-y-1.5">
            <div className="flex flex-wrap items-center gap-2">
              <span className="inline-flex items-center gap-1 rounded-full bg-amber-500/15 px-2.5 py-0.5 text-[11px] font-bold text-amber-700 dark:text-amber-300">
                <Coins className="size-3.5" /> Zitro Coins Wallet
              </span>
              <span className="inline-flex items-center gap-1 rounded-full border bg-background px-2.5 py-0.5 text-[11px] font-medium text-muted-foreground">
                {walletType === 'business' ? <Building2 className="size-3 text-amber-600" /> : <UserIcon className="size-3" />}
                {walletType === 'business' ? 'Business Account' : 'Personal Account'}
              </span>
              {billingCountry && (
                <span className="inline-flex items-center gap-1 rounded-full border bg-background px-2.5 py-0.5 text-[11px] font-semibold text-foreground">
                  <Globe2 className="size-3 text-primary" />
                  {billingCountry}
                </span>
              )}
            </div>
            <h1 id="wallet-overview-heading" className="font-display text-3xl sm:text-4xl font-extrabold tracking-tight text-foreground">
              {totalBalance.toLocaleString()} Coins
            </h1>
            <p className="text-xs text-muted-foreground">
              Power your listing visibility, qualifying clicks, and targeted campaigns across Zitro Market.
            </p>
          </div>

          <div className="flex flex-wrap items-center gap-2.5">
            <Link to="/wallet/purchase">
              <Button className="bg-amber-600 hover:bg-amber-700 text-white font-bold gap-1.5 shadow-sm">
                <Coins className="size-4" />
                Purchase Coins
              </Button>
            </Link>
            <Link to="/activity">
              <Button variant="outline" className="font-semibold gap-1.5">
                <History className="size-4" />
                Activity
              </Button>
            </Link>
          </div>
        </div>

        {/* Country confirmation banner ONLY for unconfirmed personal accounts */}
        {eligibility?.requires_country_confirmation && (
          <div className="rounded-xl border border-amber-500/40 bg-amber-500/10 p-4 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
            <div className="space-y-0.5 text-xs">
              <p className="font-bold text-foreground">Confirm your wallet billing country</p>
              <p className="text-muted-foreground">
                Select your active Zitro Coin country to unlock local pricing and purchases.
              </p>
            </div>
            <div className="flex items-center gap-2">
              <select
                value={confirmCountryInput}
                onChange={(e) => setConfirmCountryInput(e.target.value)}
                className="rounded-lg border bg-background px-3 py-1.5 text-xs font-semibold outline-none focus:border-amber-500"
              >
                {(eligibility.eligible_countries || [])
                  .filter((c) => c.purchases_enabled)
                  .map((c) => (
                    <option key={c.country_code} value={c.country_code}>
                      {c.country_name || c.country_code} ({formatMoney(Number(c.price_per_coin), c.currency_code)}/coin)
                    </option>
                  ))}
              </select>
              <Button
                size="sm"
                className="bg-amber-600 hover:bg-amber-700 text-white text-xs font-bold"
                disabled={isConfirmingCountry || !confirmCountryInput}
                onClick={handleConfirmCountry}
              >
                {isConfirmingCountry ? 'Saving...' : 'Confirm'}
              </Button>
            </div>
          </div>
        )}

        {/* Balance Breakdown Grid */}
        <div className="grid grid-cols-2 sm:grid-cols-5 gap-3">
          <div className="rounded-xl border bg-background/80 p-3.5">
            <span className="text-[11px] font-medium text-muted-foreground block">Available</span>
            <span className="font-display text-lg font-extrabold text-emerald-600">{availableCoins.toLocaleString()}</span>
          </div>
          <div className="rounded-xl border bg-background/80 p-3.5">
            <span className="text-[11px] font-medium text-muted-foreground block">Reserved</span>
            <span className="font-display text-lg font-bold text-amber-600">{reservedCoins.toLocaleString()}</span>
          </div>
          <div className="rounded-xl border bg-background/80 p-3.5">
            <span className="text-[11px] font-medium text-muted-foreground block">Purchased (No Expiry)</span>
            <span className="font-display text-lg font-bold text-foreground">{purchasedCoins.toLocaleString()}</span>
          </div>
          <div className="rounded-xl border bg-background/80 p-3.5">
            <span className="text-[11px] font-medium text-muted-foreground block">Promo / Reward</span>
            <span className="font-display text-lg font-bold text-foreground">{promoCoins.toLocaleString()}</span>
          </div>
          <div className="rounded-xl border bg-background/80 p-3.5 col-span-2 sm:col-span-1">
            <span className="text-[11px] font-medium text-muted-foreground block">Expiry Notice</span>
            {wallet?.next_expiring_coins && wallet.next_expiring_coins > 0 && wallet.next_expiring_at ? (
              <span className="text-xs font-bold text-amber-600 flex items-center gap-1 mt-0.5">
                <Clock className="size-3.5 shrink-0" />
                {wallet.next_expiring_coins} on {new Date(wallet.next_expiring_at).toLocaleDateString()}
              </span>
            ) : (
              <span className="text-xs font-semibold text-muted-foreground block mt-1">None expiring</span>
            )}
          </div>
        </div>
      </section>

      {/* ================================================================ */}
      {/* PRIMARY SECTION 2: LISTING PROMOTION TUNER                      */}
      {/* ================================================================ */}
      <section aria-labelledby="promotion-tuner-heading" className="rounded-2xl border bg-card p-6 shadow-sm space-y-6">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div className="space-y-1">
            <span className="inline-flex items-center gap-1.5 rounded-full bg-primary/10 px-2.5 py-0.5 text-[11px] font-bold text-primary">
              <Sparkles className="size-3.5" /> Pay-Per-Click Visibility
            </span>
            <h2 id="promotion-tuner-heading" className="font-display text-xl font-extrabold text-foreground">
              Listing Promotion Tuner
            </h2>
            <p className="text-xs text-muted-foreground max-w-2xl">
              Slide to choose your target qualifying-click level. Refreshes boost your listings at zero charge — you are billed coins only when a buyer triggers a validated click.
            </p>
          </div>
          {tunerConfig && tunerConfig.configured_active_count === 0 && (
            <span className="rounded-full border border-amber-500/40 bg-amber-500/10 px-3 py-1 text-[11px] font-bold text-amber-700 dark:text-amber-300">
              Pending Owner Click-Rate Activation
            </span>
          )}
        </div>

        {tunerConfig?.requires_country_confirmation ? (
          <div className="rounded-xl border border-dashed p-6 text-center text-xs text-muted-foreground">
            Confirm your wallet billing country above to inspect your country&apos;s promotion tuner tiers.
          </div>
        ) : !tunerConfig?.promotions_enabled ? (
          <div className="rounded-xl border border-dashed p-6 text-center space-y-1">
            <p className="text-sm font-bold text-foreground">
              Promotions Not Yet Active in {tunerConfig?.country_code || 'Your Region'}
            </p>
            <p className="text-xs text-muted-foreground">
              Listing promotion tiers will appear here once enabled for your market.
            </p>
          </div>
        ) : tunerTiers.length === 0 ? (
          <div className="rounded-xl border border-dashed p-6 text-center text-xs text-muted-foreground">
            No promotion tiers configured for {tunerConfig.country_code} yet.
          </div>
        ) : (
          <div className="grid gap-6 lg:grid-cols-12 items-start">
            {/* Tuner Controls */}
            <div className="lg:col-span-7 space-y-5">
              <div className="rounded-xl border bg-muted/20 p-5 space-y-4">
                <div className="flex flex-wrap items-baseline justify-between gap-2">
                  <div>
                    <span className="text-[11px] font-semibold uppercase tracking-wider text-muted-foreground block">
                      Selected Click Price Tier
                    </span>
                    <span className="font-display text-3xl font-extrabold text-foreground">
                      {selectedTier ? formatMoney(selectedTier.click_price_fiat, tunerConfig.currency_code || 'NGN') : '—'}
                    </span>
                    <span className="ml-2 text-xs font-semibold text-muted-foreground">per qualifying click</span>
                  </div>
                  <span className="rounded-full bg-background border px-3 py-1 text-xs font-bold text-foreground">
                    {selectedRingStyle?.name ?? 'Promoted Frame'}
                  </span>
                </div>

                <div className="space-y-2">
                  <input
                    type="range"
                    aria-label="Promotion tuner click price slider"
                    min={0}
                    max={Math.max(0, tunerTiers.length - 1)}
                    step={1}
                    value={tunerStepIndex}
                    onChange={(e) => setTunerStepIndex(Number(e.target.value))}
                    style={{
                      background: `linear-gradient(to right, rgb(217 119 6) 0%, rgb(245 158 11) ${tunerPercent}%, hsl(var(--muted)) ${tunerPercent}%, hsl(var(--muted)) 100%)`,
                    }}
                    className="h-3 w-full cursor-pointer appearance-none rounded-full outline-none accent-amber-500"
                  />
                  <div className="flex items-center justify-between text-[11px] font-semibold text-muted-foreground">
                    <span>{formatMoney(tunerTiers[0].click_price_fiat, tunerConfig.currency_code || 'NGN')} · 48h refresh</span>
                    <span>{formatMoney(tunerTiers[tunerTiers.length - 1].click_price_fiat, tunerConfig.currency_code || 'NGN')} · 1h refresh</span>
                  </div>
                </div>

                <div className="grid grid-cols-2 sm:grid-cols-3 gap-3 pt-1">
                  <div className="rounded-lg border bg-background p-3">
                    <span className="text-[10px] font-medium uppercase text-muted-foreground block">Auto-Refresh Interval</span>
                    <span className="font-display text-base font-bold text-foreground">
                      {selectedTier?.refresh_interval_hours != null
                        ? `Every ${selectedTier.refresh_interval_hours}h`
                        : 'Pending Owner Config'}
                    </span>
                    <span className="block text-[10px] text-emerald-600 font-semibold mt-0.5">₦0 refresh fee</span>
                  </div>
                  <div className="rounded-lg border bg-background p-3">
                    <span className="text-[10px] font-medium uppercase text-muted-foreground block">Coins / Qualifying Click</span>
                    <span className="font-display text-base font-bold text-foreground">
                      {selectedTier?.is_active && selectedTier.click_coin_cost != null
                        ? `${selectedTier.click_coin_cost} Coins`
                        : 'Pending Activation'}
                    </span>
                  </div>
                  <div className="rounded-lg border bg-background p-3 col-span-2 sm:col-span-1">
                    <span className="text-[10px] font-medium uppercase text-muted-foreground block">Discovery Frame</span>
                    <span className="text-xs font-bold text-foreground block mt-0.5">
                      {selectedTier?.banner_label || 'Promoted Listing'}
                    </span>
                  </div>
                </div>
              </div>

              {/* Action Click Pricing Transparency */}
              <div className="rounded-xl border bg-background p-4 space-y-2">
                <p className="text-xs font-bold text-foreground">Tracked Click Actions ({tunerConfig.country_code})</p>
                {clickPricing.length > 0 ? (
                  <div className="grid sm:grid-cols-3 gap-2">
                    {clickPricing.map((cp) => (
                      <div key={cp.id} className="rounded-lg border bg-muted/20 p-2.5 text-xs">
                        <span className="font-semibold block">{cp.display_name}</span>
                        <span className="font-display font-bold text-amber-600">{cp.coin_cost} Coins / click</span>
                      </div>
                    ))}
                  </div>
                ) : (
                  <p className="text-[11px] text-muted-foreground">
                    Action-specific click prices (WhatsApp contact, website, and social clicks) are configured in Command Center and remain inactive until approved for live click billing.
                  </p>
                )}
              </div>
            </div>

            {/* Live Card Visual Preview */}
            <div className="lg:col-span-5 space-y-3">
              <p className="text-xs font-bold uppercase tracking-wider text-muted-foreground">Live Promoted Card Preview</p>
              <MetallicCardWrapper ringKey={selectedTier?.ring_key} isPromoActive={true} className="rounded-2xl bg-card shadow-md">
                <div className="p-4 space-y-3">
                  <div className="flex items-center justify-between gap-2">
                    <span className="inline-flex items-center gap-1 rounded-full bg-amber-500/15 px-2.5 py-0.5 text-[10px] font-extrabold text-amber-700 dark:text-amber-300">
                      <Sparkles className="size-3" />
                      {selectedTier?.banner_label || 'Promoted Listing'}
                    </span>
                    <span className="text-[10px] font-semibold text-muted-foreground">
                      {selectedTier?.refresh_interval_hours != null ? `${selectedTier.refresh_interval_hours}h Refresh` : 'Custom Refresh'}
                    </span>
                  </div>
                  <div className="h-28 rounded-xl bg-gradient-to-br from-muted via-muted/60 to-amber-500/10 flex items-center justify-center border">
                    <div className="text-center px-3">
                      <p className="font-display text-sm font-bold text-foreground truncate max-w-[220px]">
                        {showroomDisplayName}
                      </p>
                      <p className="text-[11px] text-muted-foreground mt-0.5">
                        {selectedRingStyle?.name ?? 'Promoted Frame'} border treatment
                      </p>
                    </div>
                  </div>
                  <div className="flex items-center justify-between text-xs pt-1">
                    <span className="font-semibold text-foreground">Sample Promoted Item</span>
                    <span className="font-mono font-bold text-amber-600">
                      {selectedTier ? `${formatMoney(selectedTier.click_price_fiat, tunerConfig.currency_code || 'NGN')}/click tier` : ''}
                    </span>
                  </div>
                </div>
              </MetallicCardWrapper>
              <p className="text-[11px] text-muted-foreground">
                Live click charging activates across product cards in Packages 4–5 after certification.
              </p>
            </div>
          </div>
        )}
      </section>

      {/* ================================================================ */}
      {/* PRIMARY SECTION 3: CAMPAIGN STUDIO                              */}
      {/* ================================================================ */}
      <section aria-labelledby="campaign-studio-heading" className="rounded-2xl border bg-card p-6 shadow-sm space-y-6">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div className="space-y-1">
            <span className="inline-flex items-center gap-1.5 rounded-full bg-amber-500/15 px-2.5 py-0.5 text-[11px] font-bold text-amber-700 dark:text-amber-300">
              <Megaphone className="size-3.5" /> Targeted Discovery Campaigns
            </span>
            <h2 id="campaign-studio-heading" className="font-display text-xl font-extrabold text-foreground">
              Campaign Studio — Create a Campaign
            </h2>
            <p className="text-xs text-muted-foreground max-w-2xl">
              Choose your objective, geographic target, one category, and exact products to compute your server-verified starting coin balance.
            </p>
          </div>
        </div>

        {!sellerRecord ? (
          <div className="rounded-xl border border-dashed p-6 text-center space-y-2">
            <p className="text-sm font-bold text-foreground">Active Showroom Required for Campaigns</p>
            <p className="text-xs text-muted-foreground max-w-md mx-auto">
              Create your merchant or service showroom first so Campaign Studio can target your published inventory.
            </p>
          </div>
        ) : (
          <div className="space-y-5">
            {/* Step 1: Objective */}
            <div className="space-y-2">
              <label className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
                1. Campaign Objective
              </label>
              <div className="grid sm:grid-cols-2 gap-3">
                <button
                  type="button"
                  onClick={() => {
                    setObjective('product_card_promotion');
                    setCampaignQuote(null);
                  }}
                  className={`rounded-xl border p-4 text-left transition ${
                    objective === 'product_card_promotion'
                      ? 'border-amber-500 bg-amber-500/10 ring-1 ring-amber-500/40'
                      : 'border-border hover:border-amber-500/40'
                  }`}
                >
                  <p className="text-sm font-bold text-foreground">Product Card Promotion</p>
                  <p className="text-xs text-muted-foreground mt-0.5">
                    Boost individual published product cards inside category &amp; location search.
                  </p>
                </button>
                <button
                  type="button"
                  onClick={() => {
                    setObjective('showroom_promotion');
                    setCampaignQuote(null);
                  }}
                  className={`rounded-xl border p-4 text-left transition ${
                    objective === 'showroom_promotion'
                      ? 'border-amber-500 bg-amber-500/10 ring-1 ring-amber-500/40'
                      : 'border-border hover:border-amber-500/40'
                  }`}
                >
                  <p className="text-sm font-bold text-foreground">Showroom Promotion</p>
                  <p className="text-xs text-muted-foreground mt-0.5">
                    Elevate your entire showroom showcase across targeted regional discovery pages.
                  </p>
                </button>
              </div>
            </div>

            {/* Step 2: Geographic Audience Targeting */}
            <div className="space-y-2">
              <label className="text-xs font-bold uppercase tracking-wider text-muted-foreground flex items-center gap-1.5">
                <MapPin className="size-3.5 text-primary" />
                2. Target Geography
              </label>
              <div className="grid gap-3 sm:grid-cols-3">
                <div>
                  <span className="text-[11px] font-semibold text-muted-foreground block mb-1">Country</span>
                  <select
                    value={targetCountry}
                    onChange={(e) => {
                      setTargetCountry(e.target.value);
                      setTargetRegionId('');
                      setTargetCityId('');
                      setTargetLocalityId('');
                      setCampaignQuote(null);
                    }}
                    className="w-full rounded-xl border bg-background px-3 py-2 text-xs font-medium outline-none focus:border-primary"
                  >
                    {countries.map((c) => (
                      <option key={c.code} value={c.code}>
                        {c.name} ({c.code})
                      </option>
                    ))}
                  </select>
                </div>

                <div>
                  <span className="text-[11px] font-semibold text-muted-foreground block mb-1">State / Region (Optional)</span>
                  <select
                    value={targetRegionId}
                    onChange={(e) => {
                      setTargetRegionId(e.target.value);
                      setTargetCityId('');
                      setTargetLocalityId('');
                      setCampaignQuote(null);
                    }}
                    className="w-full rounded-xl border bg-background px-3 py-2 text-xs font-medium outline-none focus:border-primary"
                  >
                    <option value="">All Regions in Country</option>
                    {regions.map((r) => (
                      <option key={r.id} value={r.id}>{r.name}</option>
                    ))}
                  </select>
                </div>

                <div>
                  <span className="text-[11px] font-semibold text-muted-foreground block mb-1">City / Metro (Optional)</span>
                  <select
                    value={targetCityId}
                    onChange={(e) => {
                      setTargetCityId(e.target.value);
                      setTargetLocalityId('');
                      setCampaignQuote(null);
                    }}
                    className="w-full rounded-xl border bg-background px-3 py-2 text-xs font-medium outline-none focus:border-primary"
                  >
                    <option value="">All Cities in Scope</option>
                    {cities.map((c) => (
                      <option key={c.id} value={c.id}>{c.name}</option>
                    ))}
                  </select>
                </div>

                {localities.length > 0 && (
                  <div className="sm:col-span-3">
                    <span className="text-[11px] font-semibold text-muted-foreground block mb-1">District / Locality (Optional)</span>
                    <select
                      value={targetLocalityId}
                      onChange={(e) => {
                        setTargetLocalityId(e.target.value);
                        setCampaignQuote(null);
                      }}
                      className="w-full sm:max-w-xs rounded-xl border bg-background px-3 py-2 text-xs font-medium outline-none focus:border-primary"
                    >
                      <option value="">Entire Selected City</option>
                      {localities.map((loc) => (
                        <option key={loc.id} value={loc.id}>{loc.name}</option>
                      ))}
                    </select>
                  </div>
                )}
              </div>
            </div>

            {/* Step 3 & 4: Category (1 Category) + Product Quantity FIRST, then Exact Product Selection */}
            <div className="grid gap-4 sm:grid-cols-2">
              <div className="space-y-1.5">
                <label className="text-xs font-bold uppercase tracking-wider text-muted-foreground flex items-center gap-1.5">
                  <Layers className="size-3.5 text-primary" />
                  3. Select Category (1 Category)
                </label>
                <select
                  value={targetCategoryId}
                  onChange={(e) => {
                    setTargetCategoryId(e.target.value);
                    setCampaignQuote(null);
                  }}
                  className="w-full rounded-xl border bg-background px-3 py-2 text-xs font-medium outline-none focus:border-primary"
                >
                  <option value="">Choose one product category...</option>
                  {categories.map((cat) => (
                    <option key={cat.id} value={cat.id}>
                      {cat.name}
                    </option>
                  ))}
                </select>
              </div>

              <div className="space-y-1.5">
                <label className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
                  4. Number of Products First ({selectedListingIds.length}/{productQuantity} Selected)
                </label>
                <input
                  type="number"
                  min={1}
                  max={Math.max(1, Math.min(25, categoryListings.length || 25))}
                  value={productQuantity}
                  onChange={(e) => setProductQuantity(Math.max(1, parseInt(e.target.value || '1', 10)))}
                  className="w-full rounded-xl border bg-background px-3 py-2 text-xs font-bold outline-none focus:border-primary"
                />
              </div>
            </div>

            {/* Step 5: Exact Product Selection */}
            <div className="space-y-2">
              <p className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
                5. Choose {productQuantity} Published Product{productQuantity === 1 ? '' : 's'}
              </p>
              {categoryListings.length === 0 ? (
                <div className="rounded-xl border border-dashed p-4 text-xs text-muted-foreground">
                  {targetCategoryId
                    ? 'You have no published products in this selected category yet.'
                    : 'Choose a category above to select matching published listings.'}
                </div>
              ) : (
                <div className="grid sm:grid-cols-2 lg:grid-cols-3 gap-2.5 max-h-64 overflow-y-auto pr-1">
                  {categoryListings.map((item) => {
                    const checked = selectedListingIds.includes(item.id);
                    return (
                      <button
                        key={item.id}
                        type="button"
                        onClick={() => handleToggleProductSelection(item.id)}
                        className={`rounded-xl border p-3 text-left text-xs transition flex items-start gap-2.5 ${
                          checked
                            ? 'border-amber-500 bg-amber-500/10 ring-1 ring-amber-500/30'
                            : 'border-border bg-background hover:border-amber-500/40'
                        }`}
                      >
                        <div
                          className={`mt-0.5 size-4 shrink-0 rounded border flex items-center justify-center ${
                            checked ? 'bg-amber-600 border-amber-600 text-white' : 'border-input'
                          }`}
                        >
                          {checked && <CheckCircle2 className="size-3" />}
                        </div>
                        <div className="min-w-0">
                          <p className="font-semibold text-foreground truncate">{item.title}</p>
                          <p className="text-[11px] text-muted-foreground truncate">
                            {item.city || 'No city'} {item.state ? `· ${item.state}` : ''}
                          </p>
                        </div>
                      </button>
                    );
                  })}
                </div>
              )}
            </div>

            {campaignError && (
              <div className="flex items-start gap-2 rounded-xl border border-amber-500/40 bg-amber-500/10 p-3.5 text-xs text-amber-900 dark:text-amber-200">
                <Info className="size-4 shrink-0 mt-0.5 text-amber-600" />
                <span>{campaignError}</span>
              </div>
            )}

            {campaignSuccess && (
              <div className="flex items-start gap-2 rounded-xl border border-emerald-500/40 bg-emerald-500/10 p-3.5 text-xs text-emerald-800 dark:text-emerald-200">
                <CheckCircle2 className="size-4 shrink-0 mt-0.5 text-emerald-600" />
                <span>{campaignSuccess}</span>
              </div>
            )}

            {campaignQuote && (
              <div className="rounded-xl border border-amber-500/40 bg-amber-500/5 p-4 space-y-3 text-xs">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <div>
                    <span className="text-[10px] font-bold uppercase tracking-wider text-muted-foreground block">
                      Server-Verified Required Starting Balance
                    </span>
                    <span className="font-display text-2xl font-extrabold text-amber-600">
                      {campaignQuote.required_starting_coins.toLocaleString()} Coins
                    </span>
                  </div>
                  <div className="text-right">
                    <span className="text-[10px] font-bold uppercase tracking-wider text-muted-foreground block">
                      Estimated Qualifying Click Rate
                    </span>
                    <span className="font-display text-lg font-bold text-foreground">
                      {campaignQuote.estimated_click_coin_cost} Coins / click
                    </span>
                  </div>
                </div>
                <div className="flex flex-wrap items-center justify-between gap-2 border-t pt-3">
                  <span>
                    Available Wallet Balance: <strong>{campaignQuote.spendable_balance.toLocaleString()} Coins</strong>
                  </span>
                  {campaignQuote.has_sufficient_coins ? (
                    <Button
                      size="sm"
                      disabled={isLaunching}
                      onClick={handleLaunchCampaign}
                      className="bg-amber-600 hover:bg-amber-700 text-white font-bold text-xs"
                    >
                      {isLaunching ? 'Validating...' : 'Launch Campaign'}
                    </Button>
                  ) : (
                    <Link to="/wallet/purchase">
                      <Button size="sm" className="bg-amber-600 hover:bg-amber-700 text-white font-bold text-xs gap-1">
                        Purchase Coins to Meet Balance <ArrowRight className="size-3.5" />
                      </Button>
                    </Link>
                  )}
                </div>
              </div>
            )}

            <div className="flex flex-wrap items-center justify-between gap-3 pt-1">
              <p className="text-[11px] text-muted-foreground">
                Minimum starting coin balances are always calculated server-side from active Command Center rules.
              </p>
              <Button
                onClick={handleGenerateCampaignQuote}
                disabled={isQuoting || !targetCategoryId || selectedListingIds.length !== productQuantity}
                className="bg-primary hover:bg-primary/90 font-bold text-xs gap-1.5"
              >
                {isQuoting ? 'Calculating Server Quote...' : 'Calculate Required Starting Balance'}
                <ArrowRight className="size-3.5" />
              </Button>
            </div>
          </div>
        )}
      </section>
    </div>
  );
}
