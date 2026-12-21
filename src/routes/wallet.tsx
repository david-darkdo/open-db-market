import { createFileRoute, Link } from '@tanstack/react-router';
import { useEffect, useMemo, useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import {
  ArrowRight,
  CheckCircle2,
  ChevronDown,
  Coins,
  History,
  Info,
  Layers,
  MapPin,
  Megaphone,
  ShieldAlert,
  X,
} from 'lucide-react';
import { Button } from '@/components/ui/button';
import { PlanIcon } from '@/components/PlanIcon';
import { TunerSlider } from '@/components/TunerSlider';
import { pageHead } from '@/lib/seo';
import { formatMoney } from '@/lib/format';
import { supabase } from '@/integrations/supabase/client';
import {
  CampaignObjective,
  CoinCampaignQuoteResult,
  CoinPromotionTier,
  ListingPromotionRecord,
  SellerPromotionItem,
  activateListingPromotion,
  confirmWalletBillingCountry,
  createCampaignQuote,
  fetchMyCoinEligibility,
  fetchMyListingPromotions,
  fetchPromotionTunerConfig,
  fetchWalletSummary,
  launchCoinCampaign,
  pauseListingPromotion,
  resolvePromotionTierIconKey,
  saveListingPromotionConfig,
} from '@/lib/coins';

export const Route = createFileRoute('/wallet')({
  head: () =>
    pageHead('Zitro Wallet', 'Manage your Zitro Coin balance, promote listings, and launch campaigns.', {
      noindex: true,
    }),
  component: WalletPage,
});

function WalletPage() {
  const [breakdownOpen, setBreakdownOpen] = useState(false);
  const [confirmCountryInput, setConfirmCountryInput] = useState<string>('');
  const [isConfirmingCountry, setIsConfirmingCountry] = useState(false);
  const [walletNotice, setWalletNotice] = useState<{ type: 'success' | 'error'; text: string } | null>(null);

  // Promote Listing Tuner state (derived from backend tiers & saved promotion record)
  const [tunerStepIndex, setTunerStepIndex] = useState<number>(0);
  const [promoTargetId, setPromoTargetId] = useState<string>('');
  const [promoBudgetInput, setPromoBudgetInput] = useState<string>('20');
  const [promoBusy, setPromoBusy] = useState<'save' | 'activate' | 'pause' | null>(null);
  const [promoFeedback, setPromoFeedback] = useState<{ type: 'success' | 'error'; text: string } | null>(null);
  const [hasInitializedPromo, setHasInitializedPromo] = useState(false);

  // Campaign Studio drawer/modal state (hidden until "Create Campaign" is clicked)
  const [studioOpen, setStudioOpen] = useState(false);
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

  const {
    data: tunerConfig,
    isLoading: isLoadingTuner,
    isError: isErrorTuner,
    error: tunerError,
    refetch: refetchTuner,
  } = useQuery({
    queryKey: ['promotion-tuner-config', userId, billingCountry],
    enabled: !!userId,
    queryFn: () => fetchPromotionTunerConfig(billingCountry),
  });

  const {
    data: myPromotionsData,
    refetch: refetchMyPromotions,
  } = useQuery({
    queryKey: ['my-listing-promotions', userId],
    enabled: !!userId,
    queryFn: () => fetchMyListingPromotions(),
  });

  // Seller + published listings queried only when needed inside Campaign Studio creation modal
  const { data: sellerRecord } = useQuery({
    queryKey: ['wallet-seller-profile', userId],
    enabled: !!userId && studioOpen,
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

  const { data: sellerListingsData } = useQuery({
    queryKey: ['wallet-campaign-listings', sellerRecord?.id],
    enabled: !!sellerRecord?.id && studioOpen,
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
  const sellerListings = useMemo(() => sellerListingsData ?? [], [sellerListingsData]);

  const { data: countries = [] } = useQuery({
    queryKey: ['campaign-countries'],
    enabled: !!userId && studioOpen,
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
    enabled: !!userId && studioOpen && !!targetCountry,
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
    enabled: !!userId && studioOpen && !!targetCountry,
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
    enabled: !!userId && studioOpen && !!targetCityId,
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
    enabled: !!userId && studioOpen,
    queryFn: async () => {
      const { data } = await (supabase.from('categories') as any)
        .select('id, name, slug')
        .eq('is_active', true)
        .order('sort_order')
        .order('name');
      return (data || []) as Array<{ id: string; name: string; slug: string }>;
    },
  });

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

  const promoItems: SellerPromotionItem[] = myPromotionsData?.items || [];
  const promoRecords: ListingPromotionRecord[] = myPromotionsData?.promotions || [];

  const selectedPromoItem = useMemo(
    () => promoItems.find((item) => item.id === promoTargetId) || null,
    [promoItems, promoTargetId]
  );

  const selectedPromoRecord = useMemo(
    () =>
      promoRecords.find(
        (p) => (promoTargetId ? (p.listing_id === promoTargetId || p.service_id === promoTargetId) : false)
      ) || null,
    [promoRecords, promoTargetId]
  );

  useEffect(() => {
    if (hasInitializedPromo || !myPromotionsData) return;
    const initialPromo = promoRecords[0] || null;
    const initialTarget = initialPromo
      ? (initialPromo.listing_id || initialPromo.service_id || '')
      : (promoItems[0]?.id || '');
    if (initialTarget) {
      setPromoTargetId(initialTarget);
    }
    if (initialPromo && tunerTiers.length > 0) {
      const idx = tunerTiers.findIndex((t) => t.tuner_step_order === initialPromo.tuner_step_order);
      if (idx >= 0) setTunerStepIndex(idx);
      if (initialPromo.budget_coins > 0) {
        setPromoBudgetInput(String(initialPromo.budget_coins));
      }
    }
    if (myPromotionsData.has_seller || promoRecords.length > 0 || promoItems.length > 0) {
      setHasInitializedPromo(true);
    }
  }, [hasInitializedPromo, myPromotionsData, promoRecords, promoItems, tunerTiers]);

  const handlePromoTargetChange = (nextId: string) => {
    setPromoTargetId(nextId);
    setPromoFeedback(null);
    const existing = promoRecords.find((p) => p.listing_id === nextId || p.service_id === nextId);
    if (existing && tunerTiers.length > 0) {
      const idx = tunerTiers.findIndex((t) => t.tuner_step_order === existing.tuner_step_order);
      if (idx >= 0) setTunerStepIndex(idx);
      if (existing.budget_coins > 0) {
        setPromoBudgetInput(String(existing.budget_coins));
      }
    }
  };

  const handleSavePromotionConfig = async () => {
    if (!selectedTier) return;
    const targetItem = selectedPromoItem || promoItems[0] || null;
    if (!targetItem) {
      setPromoFeedback({ type: 'error', text: 'Select or publish a listing in Seller Centre before saving a promotion.' });
      return;
    }
    setPromoBusy('save');
    setPromoFeedback(null);
    try {
      const res = await saveListingPromotionConfig({
        listingId: targetItem.kind === 'product' ? targetItem.id : null,
        serviceId: targetItem.kind === 'service' ? targetItem.id : null,
        tunerStepOrder: selectedTier.tuner_step_order,
        countryCode: tunerConfig?.country_code || 'NG',
      });
      await refetchMyPromotions();
      setPromoFeedback({
        type: 'success',
        text: `Promotion saved for "${targetItem.title}" (Step ${res.promotion.tuner_step_order}, ${res.promotion.click_coin_cost} Coins/click) — 0 Coins deducted.`,
      });
    } catch (err: any) {
      setPromoFeedback({ type: 'error', text: err?.message || 'Could not save promotion settings.' });
    } finally {
      setPromoBusy(null);
    }
  };

  const handleActivatePromotion = async () => {
    if (!selectedTier) return;
    const targetItem = selectedPromoItem || promoItems[0] || null;
    if (!targetItem) {
      setPromoFeedback({ type: 'error', text: 'Select a listing first before activating promotion.' });
      return;
    }
    const budgetCoins = Math.floor(Number(promoBudgetInput));
    if (!Number.isFinite(budgetCoins) || budgetCoins < (selectedTier.click_coin_cost ?? selectedTier.tuner_step_order)) {
      setPromoFeedback({
        type: 'error',
        text: `Enter a coin budget of at least ${selectedTier.click_coin_cost ?? selectedTier.tuner_step_order} Coins.`,
      });
      return;
    }
    setPromoBusy('activate');
    setPromoFeedback(null);
    try {
      const saved = await saveListingPromotionConfig({
        listingId: targetItem.kind === 'product' ? targetItem.id : null,
        serviceId: targetItem.kind === 'service' ? targetItem.id : null,
        tunerStepOrder: selectedTier.tuner_step_order,
        countryCode: tunerConfig?.country_code || 'NG',
      });
      await activateListingPromotion(saved.promotion.id, budgetCoins);
      await Promise.all([refetchMyPromotions(), refetchWallet()]);
      setPromoFeedback({
        type: 'success',
        text: `Promotion is now LIVE for "${targetItem.title}" with a ${budgetCoins}-Coin budget.`,
      });
    } catch (err: any) {
      setPromoFeedback({ type: 'error', text: err?.message || 'Could not activate promotion.' });
    } finally {
      setPromoBusy(null);
    }
  };

  const handlePausePromotion = async () => {
    if (!selectedPromoRecord) return;
    setPromoBusy('pause');
    setPromoFeedback(null);
    try {
      await pauseListingPromotion(selectedPromoRecord.id);
      await refetchMyPromotions();
      setPromoFeedback({
        type: 'success',
        text: 'Promotion paused cleanly.',
      });
    } catch (err: any) {
      setPromoFeedback({ type: 'error', text: err?.message || 'Could not pause promotion.' });
    } finally {
      setPromoBusy(null);
    }
  };

  const selectedTier: CoinPromotionTier | null = tunerTiers[tunerStepIndex] || null;
  const selectedStepCoins = selectedTier ? selectedTier.tuner_step_order : 1;
  const selectedZoneIconKey = resolvePromotionTierIconKey(selectedTier?.tier_code);

  // Derive distinct icon zones directly from backend tuner configuration (excludes entry_promotion which has no icon/banner)
  const distinctIconZones = useMemo(() => {
    const seen = new Map<string, { tierCode: string; tierLabel: string; firstStepIdx: number; iconKey: string }>();
    tunerTiers.forEach((tier, idx) => {
      const iconKey = resolvePromotionTierIconKey(tier.tier_code);
      if (iconKey && !seen.has(tier.tier_code)) {
        seen.set(tier.tier_code, {
          tierCode: tier.tier_code,
          tierLabel: tier.tier_label,
          firstStepIdx: idx,
          iconKey,
        });
      }
    });
    return Array.from(seen.values());
  }, [tunerTiers]);

  const categoryListings = useMemo(() => {
    if (!targetCategoryId) return sellerListings;
    return sellerListings.filter((l) => l.category_id === targetCategoryId);
  }, [sellerListings, targetCategoryId]);

  useEffect(() => {
    setSelectedListingIds((prev) => {
      const next = prev.filter((id) => categoryListings.some((l) => l.id === id)).slice(0, productQuantity);
      if (next.length === prev.length && next.every((id, idx) => id === prev[idx])) {
        return prev;
      }
      return next;
    });
    setCampaignQuote((prev) => (prev === null ? prev : null));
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
      <div className="mx-auto max-w-3xl px-4 py-10 space-y-6">
        <div className="h-44 animate-pulse rounded-2xl bg-muted" />
        <div className="h-52 animate-pulse rounded-2xl bg-muted" />
      </div>
    );
  }

  if (!userId) {
    return (
      <div className="mx-auto max-w-md px-4 py-16 text-center space-y-4">
        <div className="mx-auto flex size-14 items-center justify-center rounded-2xl bg-orange-500/15 text-orange-500">
          <Coins className="size-7" />
        </div>
        <h1 className="font-display text-2xl font-extrabold text-foreground">Zitro Wallet</h1>
        <p className="text-sm text-muted-foreground">
          Sign in to view your Zitro Coin balance, configure listing promotions, and create discovery campaigns.
        </p>
        <Link to="/auth" search={{ redirect: '/wallet' }}>
          <Button size="lg" className="bg-orange-500 hover:bg-orange-600 text-white font-semibold">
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
  const expiredCoins = Number(wallet?.expired_coins ?? 0);

  return (
    <div className="mx-auto max-w-3xl px-4 py-8 pb-24 sm:px-6 space-y-6">
      {walletNotice && (
        <div
          className={`flex items-start gap-2 rounded-xl border p-3.5 text-xs ${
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
      {/* SECTION 1: ZITRO WALLET OVERVIEW                                */}
      {/* ================================================================ */}
      <section aria-labelledby="wallet-overview-heading" className="rounded-2xl border bg-card p-6 shadow-sm space-y-5">
        <div className="flex items-center justify-between gap-2">
          <h1 id="wallet-overview-heading" className="font-display text-lg font-bold tracking-tight text-foreground">
            Zitro Wallet
          </h1>
        </div>

        <div className="space-y-1">
          <p className="text-xs font-medium text-muted-foreground">Total Balance</p>
          <p className="font-display text-4xl font-extrabold tracking-tight tabular-nums text-foreground">
            {totalBalance.toLocaleString()} Coins
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-3">
          <Link to="/wallet/purchase">
            <Button className="bg-orange-500 hover:bg-orange-600 text-white font-bold gap-1.5 px-5">
              <Coins className="size-4" />
              Buy Coins
            </Button>
          </Link>
          <Link to="/activity">
            <Button variant="outline" className="font-semibold gap-1.5 px-5">
              <History className="size-4" />
              Activity
            </Button>
          </Link>
        </div>

        {eligibility?.requires_country_confirmation && (
          <div className="rounded-xl border border-orange-500/40 bg-orange-500/10 p-3.5 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
            <div className="space-y-0.5 text-xs">
              <p className="font-bold text-foreground">Confirm your billing country</p>
              <p className="text-muted-foreground">Select your active coin market before purchasing.</p>
            </div>
            <div className="flex items-center gap-2">
              <select
                value={confirmCountryInput}
                onChange={(e) => setConfirmCountryInput(e.target.value)}
                className="rounded-lg border bg-background px-2.5 py-1.5 text-xs font-semibold outline-none focus:border-orange-500"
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
                className="bg-orange-500 hover:bg-orange-600 text-white text-xs font-bold"
                disabled={isConfirmingCountry || !confirmCountryInput}
                onClick={handleConfirmCountry}
              >
                {isConfirmingCountry ? 'Saving...' : 'Confirm'}
              </Button>
            </div>
          </div>
        )}

        {/* Expandable Coin Breakdown Accordion (Collapsed by default) */}
        <div className="border-t pt-3">
          <button
            type="button"
            aria-expanded={breakdownOpen}
            onClick={() => setBreakdownOpen((v) => !v)}
            className="flex w-full items-center justify-between py-1 text-xs font-semibold text-muted-foreground hover:text-foreground transition"
          >
            <span>View Coin Breakdown</span>
            <ChevronDown
              className={`size-4 transition-transform duration-200 ${breakdownOpen ? 'rotate-180' : ''}`}
            />
          </button>

          {breakdownOpen && (
            <div className="mt-3 space-y-2 rounded-xl border bg-background/60 p-3.5 text-xs">
              <div className="flex items-center justify-between">
                <span className="text-muted-foreground">Available Balance</span>
                <span className="font-semibold tabular-nums text-emerald-500">
                  {availableCoins.toLocaleString()} Coins
                </span>
              </div>
              <div className="flex items-center justify-between">
                <span className="text-muted-foreground">Reserved Balance</span>
                <span className="font-semibold tabular-nums text-amber-500">
                  {reservedCoins.toLocaleString()} Coins
                </span>
              </div>
              <div className="flex items-center justify-between">
                <span className="text-muted-foreground">Purchased Coins</span>
                <span className="font-semibold tabular-nums text-foreground">
                  {purchasedCoins.toLocaleString()} Coins
                </span>
              </div>
              <div className="flex items-center justify-between">
                <span className="text-muted-foreground">Promotional / Reward Coins</span>
                <span className="font-semibold tabular-nums text-foreground">
                  {promoCoins.toLocaleString()} Coins
                </span>
              </div>
              <div className="flex items-center justify-between border-t pt-2">
                <span className="text-muted-foreground">Expired Coins</span>
                <span className="font-semibold tabular-nums text-muted-foreground">
                  {expiredCoins.toLocaleString()} Coins
                </span>
              </div>
            </div>
          )}
        </div>
      </section>

      {/* ================================================================ */}
      {/* SECTION 2: PROMOTE LISTING                                       */}
      {/* ================================================================ */}
      <section aria-labelledby="promote-listing-heading" className="rounded-2xl border bg-card p-6 shadow-sm space-y-5">
        <div className="flex items-center justify-between gap-2">
          <h2 id="promote-listing-heading" className="font-display text-base font-bold text-foreground">
            Promote Listing
          </h2>
          {selectedTier && !selectedTier.is_active && (
            <span className="rounded-full border border-orange-500/30 bg-orange-500/10 px-2.5 py-0.5 text-[10px] font-bold text-orange-400">
              Pending Owner Approval
            </span>
          )}
        </div>

        {isLoadingTuner ? (
          <div className="space-y-3" aria-label="Loading promotion tuner">
            <div className="h-10 animate-pulse rounded-xl bg-muted" />
            <div className="h-24 animate-pulse rounded-xl bg-muted" />
          </div>
        ) : isErrorTuner ? (
          <div className="rounded-xl border border-destructive/30 bg-destructive/10 p-4 text-xs text-destructive space-y-2">
            <p className="font-semibold">
              Could not load promotion tuner configuration
              {tunerError instanceof Error && tunerError.message ? `: ${tunerError.message}` : '.'}
            </p>
            <Button type="button" variant="outline" size="sm" onClick={() => refetchTuner()}>
              Retry
            </Button>
          </div>
        ) : tunerConfig?.requires_country_confirmation ? (
          <div className="rounded-xl border border-dashed p-5 text-center text-xs text-muted-foreground">
            Confirm your wallet billing country above to preview promotion levels.
          </div>
        ) : !tunerConfig?.promotions_enabled ? (
          <div className="rounded-xl border border-dashed p-5 text-center text-xs text-muted-foreground">
            Listing promotions are not yet active in {tunerConfig?.country_code || 'your region'}.
          </div>
        ) : tunerTiers.length === 0 ? (
          <div className="rounded-xl border border-dashed p-5 text-center text-xs text-muted-foreground">
            No promotion tiers configured for {tunerConfig.country_code}.
          </div>
        ) : (
          <div className="space-y-4">
            {/* Selected coin amount headline (green) & Step / Price (uncolored) */}
            <div className="flex flex-wrap items-baseline justify-between gap-2">
              <div>
                <p className="font-display text-2xl font-extrabold tabular-nums text-emerald-500">
                  {selectedStepCoins} {selectedStepCoins === 1 ? 'Coin' : 'Coins'} Selected
                </p>
                {selectedTier && (
                  <p className="text-[11px] font-medium text-muted-foreground tabular-nums">
                    Step {selectedTier.tuner_step_order} of {tunerTiers.length}
                  </p>
                )}
              </div>
              {selectedTier && (
                <span className="text-xs font-semibold text-foreground tabular-nums">
                  {formatMoney(selectedTier.click_price_fiat, tunerConfig.currency_code || 'NGN')} / click
                </span>
              )}
            </div>

            {/* Retained 4 non-starter promotion logos grouped cleanly in one section (₦300–₦1,000) */}
            {distinctIconZones.length > 0 && (
              <div className="rounded-xl border border-border/70 bg-zinc-950/40 p-2.5">
                <div className="grid grid-cols-4 gap-2.5" role="group" aria-label="Promotion zones">
                {distinctIconZones.map((zone) => {
                  const isSelectedZone = selectedTier?.tier_code === zone.tierCode;
                  return (
                    <button
                      key={zone.tierCode}
                      type="button"
                      title={zone.tierLabel}
                      aria-label={`Select promotion zone ${zone.tierLabel}`}
                      aria-pressed={isSelectedZone}
                      onClick={() => setTunerStepIndex(zone.firstStepIdx)}
                      className={`flex h-14 items-center justify-center rounded-xl border transition ${
                        isSelectedZone
                          ? 'border-orange-500 bg-orange-500/12 shadow-[0_0_16px_rgba(249,115,22,0.18)]'
                          : 'border-border bg-zinc-950/60 opacity-75 hover:opacity-100 hover:border-orange-500/40'
                      }`}
                    >
                      <PlanIcon iconKey={zone.iconKey} className="size-7" />
                    </button>
                  );
                })}
                </div>
              </div>
            )}

            {/* Orange progress slider across all 20 selectable steps (no numbered 1-20 grid) */}
            <div className="rounded-xl border border-white/10 bg-zinc-950/90 px-4 py-4">
              <TunerSlider
                ariaLabel="Select promotion coin level"
                min={0}
                max={Math.max(0, tunerTiers.length - 1)}
                step={1}
                value={tunerStepIndex}
                onValueChange={setTunerStepIndex}
                trackClassName="bg-white/15"
              />
            </div>

            {/* Compact refresh / promotion status line directly beneath tuner (uncolored) */}
            <div className="flex flex-wrap items-center justify-between gap-2 text-xs">
              <span className="text-muted-foreground">
                Refresh In:{' '}
                <strong className="text-foreground tabular-nums">
                  {selectedTier?.refresh_interval_hours != null
                    ? `${selectedTier.refresh_interval_hours} ${selectedTier.refresh_interval_hours === 1 ? 'Hour' : 'Hours'}`
                    : 'Pending Owner Config'}
                </strong>
              </span>
              <span className="text-muted-foreground">
                Cost:{' '}
                <strong className="text-foreground tabular-nums">
                  {selectedTier?.is_active && selectedTier.click_coin_cost != null
                    ? `${selectedTier.click_coin_cost} ${selectedTier.click_coin_cost === 1 ? 'Coin' : 'Coins'} / click`
                    : 'Inactive until approved'}
                </strong>
              </span>
            </div>

            {/* Listing Selection + Save (0 Coin Deduction) + Live CPC Activation Controls */}
            {myPromotionsData?.has_seller && (
              <div className="rounded-xl border bg-background/60 p-4 space-y-3">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <label htmlFor="promo-listing-select" className="text-xs font-bold text-foreground">
                    Target Listing / Service
                  </label>
                  {selectedPromoRecord && (
                    <span
                      data-testid="promo-lifecycle-status"
                      className={`rounded-full px-2.5 py-0.5 text-[10px] font-bold uppercase tracking-wider border ${
                        selectedPromoRecord.status === 'active'
                          ? 'bg-emerald-500/10 text-emerald-600 border-emerald-500/30'
                          : selectedPromoRecord.status === 'saved'
                            ? 'bg-sky-500/10 text-sky-600 border-sky-500/30'
                            : selectedPromoRecord.status === 'exhausted'
                              ? 'bg-destructive/10 text-destructive border-destructive/30'
                              : 'bg-muted text-muted-foreground border-border'
                      }`}
                    >
                      {selectedPromoRecord.status}
                    </span>
                  )}
                </div>

                {promoItems.length > 0 ? (
                  <>
                    <div className="flex flex-wrap items-center gap-2">
                      <select
                        id="promo-listing-select"
                        aria-label="Target listing for promotion"
                        value={promoTargetId}
                        onChange={(e) => handlePromoTargetChange(e.target.value)}
                        className="h-9 min-w-[200px] flex-1 rounded-md border bg-card px-3 text-xs"
                      >
                        {promoItems.map((it) => (
                          <option key={it.id} value={it.id}>
                            {it.title} ({it.status === 'published' ? (it.is_promoted ? 'Promoted Live' : it.is_public_active ? 'Public Active' : 'Dimmed') : it.status})
                          </option>
                        ))}
                      </select>

                      <Button
                        type="button"
                        disabled={promoBusy !== null || !selectedTier?.is_active}
                        onClick={handleSavePromotionConfig}
                        className="bg-emerald-600 hover:bg-emerald-700 text-white font-bold text-xs h-9 px-4"
                      >
                        {promoBusy === 'save' ? 'Saving...' : 'Save'}
                      </Button>
                    </div>

                    <div className="flex flex-wrap items-end gap-2 pt-1">
                      <div className="w-36">
                        <label htmlFor="promo-budget-coins" className="block text-[11px] text-muted-foreground mb-1">
                          Coin Budget (min {selectedStepCoins})
                        </label>
                        <input
                          id="promo-budget-coins"
                          type="number"
                          min={selectedStepCoins}
                          value={promoBudgetInput}
                          onChange={(e) => setPromoBudgetInput(e.target.value)}
                          className="h-8 w-full rounded-md border bg-card px-2.5 text-xs tabular-nums"
                        />
                      </div>
                      {selectedPromoRecord?.status === 'active' ? (
                        <Button
                          type="button"
                          variant="outline"
                          size="sm"
                          disabled={promoBusy !== null}
                          onClick={handlePausePromotion}
                          className="h-8 text-xs font-semibold"
                        >
                          {promoBusy === 'pause' ? 'Pausing...' : 'Pause Promotion'}
                        </Button>
                      ) : (
                        <Button
                          type="button"
                          size="sm"
                          disabled={promoBusy !== null || !selectedTier?.is_active}
                          onClick={handleActivatePromotion}
                          className="h-8 text-xs font-bold"
                        >
                          {promoBusy === 'activate' ? 'Activating...' : 'Activate with Budget'}
                        </Button>
                      )}
                      {selectedPromoRecord && (
                        <span className="text-[11px] text-muted-foreground tabular-nums ml-auto">
                          Spent {selectedPromoRecord.spent_coins} / {selectedPromoRecord.budget_coins} Coins · {selectedPromoRecord.clicks_charged_count} qualifying clicks
                        </span>
                      )}
                    </div>
                  </>
                ) : (
                  <p className="text-xs text-muted-foreground">
                    Publish a listing or service in Seller Centre to save and activate a promotion.
                  </p>
                )}

                {promoFeedback && (
                  <p
                    role={promoFeedback.type === 'error' ? 'alert' : 'status'}
                    className={`text-xs font-medium ${promoFeedback.type === 'error' ? 'text-destructive' : 'text-emerald-600'}`}
                  >
                    {promoFeedback.text}
                  </p>
                )}
              </div>
            )}

            {selectedTier && !selectedTier.is_active && (
              <p className="rounded-lg border border-orange-500/20 bg-orange-500/5 px-3 py-2 text-[11px] text-muted-foreground">
                This promotion tier is awaiting owner commercial activation. No live coin charge is available yet.
              </p>
            )}
          </div>
        )}
      </section>

      {/* ================================================================ */}
      {/* SECTION 3: CAMPAIGN STUDIO (MINIMAL ENTRY ONLY)                  */}
      {/* ================================================================ */}
      <section aria-labelledby="campaign-studio-heading" className="relative overflow-hidden rounded-2xl border border-orange-500/25 bg-gradient-to-br from-orange-500/12 via-zinc-950/90 to-card p-6 shadow-sm">
        <div className="space-y-4">
          <div className="space-y-1.5">
            <div className="inline-flex items-center gap-1.5 text-[11px] font-bold uppercase tracking-wider text-orange-400">
              <Megaphone className="size-3.5" />
              <span>Campaign Studio</span>
            </div>
            <h2 id="campaign-studio-heading" className="font-display text-lg font-extrabold text-foreground">
              Reach buyers in your target cities and categories
            </h2>
            <p className="text-xs leading-relaxed text-muted-foreground max-w-xl">
              Build focused showroom or product-card promotions backed by server-verified Zitro Coin budgets. Pay only when validated buyers click.
            </p>
          </div>

          <div>
            <Button
              type="button"
              onClick={() => setStudioOpen(true)}
              className="bg-orange-500 hover:bg-orange-600 text-white font-bold gap-2 px-5"
            >
              Create Campaign
              <ArrowRight className="size-4" />
            </Button>
          </div>
        </div>
      </section>

      {/* ================================================================ */}
      {/* CAMPAIGN CREATION MODAL (OPENED ONLY ON "Create Campaign")       */}
      {/* ================================================================ */}
      {studioOpen && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/70 backdrop-blur-xs p-4 overflow-y-auto">
          <div className="w-full max-w-2xl rounded-2xl border bg-card p-6 shadow-2xl space-y-5 my-auto max-h-[90vh] overflow-y-auto">
            <div className="flex items-start justify-between border-b pb-3">
              <div>
                <h3 className="font-display text-lg font-extrabold text-foreground">Create Campaign</h3>
                <p className="text-xs text-muted-foreground">
                  Configure your objective, target geography, category, and products for a server-verified starting balance quote.
                </p>
              </div>
              <button
                type="button"
                aria-label="Close Campaign Studio"
                onClick={() => setStudioOpen(false)}
                className="text-muted-foreground hover:text-foreground"
              >
                <X className="size-5" />
              </button>
            </div>

            {!sellerRecord ? (
              <div className="rounded-xl border border-dashed p-6 text-center space-y-2">
                <p className="text-sm font-bold text-foreground">Active Showroom Required</p>
                <p className="text-xs text-muted-foreground max-w-md mx-auto">
                  Create your merchant or service showroom first so Campaign Studio can target your published inventory.
                </p>
              </div>
            ) : (
              <div className="space-y-5">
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
                      className={`rounded-xl border p-3.5 text-left transition ${
                        objective === 'product_card_promotion'
                          ? 'border-orange-500 bg-orange-500/10 ring-1 ring-orange-500/40'
                          : 'border-border hover:border-orange-500/40'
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
                      className={`rounded-xl border p-3.5 text-left transition ${
                        objective === 'showroom_promotion'
                          ? 'border-orange-500 bg-orange-500/10 ring-1 ring-orange-500/40'
                          : 'border-border hover:border-orange-500/40'
                      }`}
                    >
                      <p className="text-sm font-bold text-foreground">Showroom Promotion</p>
                      <p className="text-xs text-muted-foreground mt-0.5">
                        Elevate your storefront across targeted regional discovery pages.
                      </p>
                    </button>
                  </div>
                </div>

                <div className="space-y-2">
                  <label className="text-xs font-bold uppercase tracking-wider text-muted-foreground flex items-center gap-1.5">
                    <MapPin className="size-3.5 text-orange-500" />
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
                        className="w-full rounded-xl border bg-background px-3 py-2 text-xs font-medium outline-none focus:border-orange-500"
                      >
                        {countries.map((c) => (
                          <option key={c.code} value={c.code}>
                            {c.name} ({c.code})
                          </option>
                        ))}
                      </select>
                    </div>

                    <div>
                      <span className="text-[11px] font-semibold text-muted-foreground block mb-1">State / Region</span>
                      <select
                        value={targetRegionId}
                        onChange={(e) => {
                          setTargetRegionId(e.target.value);
                          setTargetCityId('');
                          setTargetLocalityId('');
                          setCampaignQuote(null);
                        }}
                        className="w-full rounded-xl border bg-background px-3 py-2 text-xs font-medium outline-none focus:border-orange-500"
                      >
                        <option value="">All Regions in Country</option>
                        {regions.map((r) => (
                          <option key={r.id} value={r.id}>{r.name}</option>
                        ))}
                      </select>
                    </div>

                    <div>
                      <span className="text-[11px] font-semibold text-muted-foreground block mb-1">City / Metro</span>
                      <select
                        value={targetCityId}
                        onChange={(e) => {
                          setTargetCityId(e.target.value);
                          setTargetLocalityId('');
                          setCampaignQuote(null);
                        }}
                        className="w-full rounded-xl border bg-background px-3 py-2 text-xs font-medium outline-none focus:border-orange-500"
                      >
                        <option value="">All Cities in Scope</option>
                        {cities.map((c) => (
                          <option key={c.id} value={c.id}>{c.name}</option>
                        ))}
                      </select>
                    </div>

                    {localities.length > 0 && (
                      <div className="sm:col-span-3">
                        <span className="text-[11px] font-semibold text-muted-foreground block mb-1">District / Locality</span>
                        <select
                          value={targetLocalityId}
                          onChange={(e) => {
                            setTargetLocalityId(e.target.value);
                            setCampaignQuote(null);
                          }}
                          className="w-full sm:max-w-xs rounded-xl border bg-background px-3 py-2 text-xs font-medium outline-none focus:border-orange-500"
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

                <div className="grid gap-4 sm:grid-cols-2">
                  <div className="space-y-1.5">
                    <label className="text-xs font-bold uppercase tracking-wider text-muted-foreground flex items-center gap-1.5">
                      <Layers className="size-3.5 text-orange-500" />
                      3. Category
                    </label>
                    <select
                      value={targetCategoryId}
                      onChange={(e) => {
                        setTargetCategoryId(e.target.value);
                        setCampaignQuote(null);
                      }}
                      className="w-full rounded-xl border bg-background px-3 py-2 text-xs font-medium outline-none focus:border-orange-500"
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
                      4. Product Quantity ({selectedListingIds.length}/{productQuantity})
                    </label>
                    <input
                      type="number"
                      min={1}
                      max={Math.max(1, Math.min(25, categoryListings.length || 25))}
                      value={productQuantity}
                      onChange={(e) => setProductQuantity(Math.max(1, parseInt(e.target.value || '1', 10)))}
                      className="w-full rounded-xl border bg-background px-3 py-2 text-xs font-bold outline-none focus:border-orange-500"
                    />
                  </div>
                </div>

                <div className="space-y-2">
                  <p className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
                    5. Select {productQuantity} Published Product{productQuantity === 1 ? '' : 's'}
                  </p>
                  {categoryListings.length === 0 ? (
                    <div className="rounded-xl border border-dashed p-4 text-xs text-muted-foreground">
                      {targetCategoryId
                        ? 'You have no published products in this category yet.'
                        : 'Choose a category above to select matching published listings.'}
                    </div>
                  ) : (
                    <div className="grid sm:grid-cols-2 gap-2 max-h-52 overflow-y-auto pr-1">
                      {categoryListings.map((item) => {
                        const checked = selectedListingIds.includes(item.id);
                        return (
                          <button
                            key={item.id}
                            type="button"
                            onClick={() => handleToggleProductSelection(item.id)}
                            className={`rounded-xl border p-2.5 text-left text-xs transition flex items-start gap-2 ${
                              checked
                                ? 'border-orange-500 bg-orange-500/10 ring-1 ring-orange-500/30'
                                : 'border-border bg-background hover:border-orange-500/40'
                            }`}
                          >
                            <div
                              className={`mt-0.5 size-4 shrink-0 rounded border flex items-center justify-center ${
                                checked ? 'bg-orange-500 border-orange-500 text-white' : 'border-input'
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
                  <div className="flex items-start gap-2 rounded-xl border border-orange-500/40 bg-orange-500/10 p-3 text-xs text-orange-200">
                    <Info className="size-4 shrink-0 mt-0.5 text-orange-400" />
                    <span>{campaignError}</span>
                  </div>
                )}

                {campaignSuccess && (
                  <div className="flex items-start gap-2 rounded-xl border border-emerald-500/40 bg-emerald-500/10 p-3 text-xs text-emerald-200">
                    <CheckCircle2 className="size-4 shrink-0 mt-0.5 text-emerald-500" />
                    <span>{campaignSuccess}</span>
                  </div>
                )}

                {campaignQuote && (
                  <div className="rounded-xl border border-orange-500/40 bg-orange-500/5 p-4 space-y-3 text-xs">
                    <div className="flex flex-wrap items-center justify-between gap-2">
                      <div>
                        <span className="text-[10px] font-bold uppercase tracking-wider text-muted-foreground block">
                          Required Starting Balance
                        </span>
                        <span className="font-display text-2xl font-extrabold text-orange-400 tabular-nums">
                          {campaignQuote.required_starting_coins.toLocaleString()} Coins
                        </span>
                      </div>
                      <div className="text-right">
                        <span className="text-[10px] font-bold uppercase tracking-wider text-muted-foreground block">
                          Estimated Click Cost
                        </span>
                        <span className="font-display text-lg font-bold text-foreground tabular-nums">
                          {campaignQuote.estimated_click_coin_cost} Coins / click
                        </span>
                      </div>
                    </div>
                    <div className="flex flex-wrap items-center justify-between gap-2 border-t pt-3">
                      <span>
                        Available: <strong>{campaignQuote.spendable_balance.toLocaleString()} Coins</strong>
                      </span>
                      {campaignQuote.has_sufficient_coins ? (
                        <Button
                          size="sm"
                          disabled={isLaunching}
                          onClick={handleLaunchCampaign}
                          className="bg-orange-500 hover:bg-orange-600 text-white font-bold text-xs"
                        >
                          {isLaunching ? 'Validating...' : 'Launch Campaign'}
                        </Button>
                      ) : (
                        <Link to="/wallet/purchase">
                          <Button size="sm" className="bg-orange-500 hover:bg-orange-600 text-white font-bold text-xs gap-1">
                            Buy Coins <ArrowRight className="size-3.5" />
                          </Button>
                        </Link>
                      )}
                    </div>
                  </div>
                )}

                <div className="flex justify-end gap-2 pt-2 border-t">
                  <Button variant="outline" size="sm" onClick={() => setStudioOpen(false)}>
                    Close
                  </Button>
                  <Button
                    onClick={handleGenerateCampaignQuote}
                    disabled={isQuoting || !targetCategoryId || selectedListingIds.length !== productQuantity}
                    className="bg-orange-500 hover:bg-orange-600 text-white font-bold text-xs gap-1.5"
                  >
                    {isQuoting ? 'Calculating Quote...' : 'Calculate Required Starting Balance'}
                    <ArrowRight className="size-3.5" />
                  </Button>
                </div>
              </div>
            )}
          </div>
        </div>
      )}
    </div>
  );
}
