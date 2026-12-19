import { useEffect, useState } from 'react';
import { Link } from '@tanstack/react-router';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import {
  AlertTriangle,
  BadgeCheck,
  CheckCircle2,
  Clock,
  ExternalLink,
  History,
  Layers,
  Loader2,
  MapPin,
  RefreshCw,
  Shield,
  ShieldAlert,
  User,
  Wrench,
  X,
} from 'lucide-react';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import {
  Sheet,
  SheetContent,
  SheetDescription,
  SheetHeader,
  SheetTitle,
} from '@/components/ui/sheet';
import { fmtDate } from '@/lib/admin';
import { parseDbError } from '@/lib/db-errors';
import { formatMoney } from '@/lib/format';
import type { AdminAccountDetailDossier } from '@/lib/admin.functions';

interface Props {
  accountId: string | null;
  open: boolean;
  onOpenChange: (open: boolean) => void;
  onUpdated?: () => void;
}

type TabKey = 'overview' | 'niche_taxonomy' | 'subscription_refresh' | 'audit';

export function AdminAccountDetailDrawer({ accountId, open, onOpenChange, onUpdated }: Props) {
  const qc = useQueryClient();
  const [activeTab, setActiveTab] = useState<TabKey>('overview');
  const [busy, setBusy] = useState(false);
  const [errorMsg, setErrorMsg] = useState('');
  const [successMsg, setSuccessMsg] = useState('');

  // Form states for profile
  const [fullName, setFullName] = useState('');
  const [phoneE164, setPhoneE164] = useState('');
  const [city, setCity] = useState('');
  const [stateName, setStateName] = useState('');
  const [countryCode, setCountryCode] = useState('');
  const [storefrontName, setStorefrontName] = useState('');
  const [storefrontTagline, setStorefrontTagline] = useState('');
  const [storefrontBio, setStorefrontBio] = useState('');
  const [isVerified, setIsVerified] = useState(false);

  // Form states for niche
  const [selectedNicheId, setSelectedNicheId] = useState('');

  // Form states for taxonomy repair
  const [repairListingId, setRepairListingId] = useState<string | null>(null);
  const [repairCategoryId, setRepairCategoryId] = useState('');
  const [repairSubcategoryId, setRepairSubcategoryId] = useState('');
  const [repairReason, setRepairReason] = useState('Admin taxonomy correction');

  // Form states for subscription
  const [newPlanId, setNewPlanId] = useState('');
  const [newPlanMonths, setNewPlanMonths] = useState('12');
  const [subReason, setSubReason] = useState('');

  // Form states for refresh policy
  const [overrideHours, setOverrideHours] = useState('');
  const [manualRefreshEnabled, setManualRefreshEnabled] = useState(true);
  const [policyReason, setPolicyReason] = useState('');
  const [statusReason, setStatusReason] = useState('Admin account governance');

  // Form states for Existing Customer Protection (Keep Showroom Active)
  const [protectionEnabled, setProtectionEnabled] = useState(false);
  const [protectionPlanId, setProtectionPlanId] = useState('');
  const [protectionStdPrice, setProtectionStdPrice] = useState('');
  const [protectionDurationDays, setProtectionDurationDays] = useState('');
  const [protectionUntil, setProtectionUntil] = useState('');
  const [protectionReason, setProtectionReason] = useState('Existing customer protection — owner-approved showroom continuity arrangement.');

  const { data: dossier, isLoading } = useQuery<AdminAccountDetailDossier | null>({
    queryKey: ['admin-account-detail', accountId],
    enabled: Boolean(accountId && open),
    queryFn: async () => {
      const { data, error } = await (supabase as any).rpc('admin_get_account_detail', {
        p_user_id: accountId,
        p_account_id: accountId,
      });
      if (error) throw error;
      return data as AdminAccountDetailDossier;
    },
  });

  const { data: niches = [] } = useQuery({
    queryKey: ['admin-niches-all'],
    queryFn: async () => {
      const { data } = await supabase.from('niches').select('id,name,slug,mode').eq('is_active', true).order('sort_order');
      return data ?? [];
    },
  });

  const { data: categories = [] } = useQuery({
    queryKey: ['admin-categories-all'],
    queryFn: async () => {
      const { data } = await supabase.from('categories').select('id,name,slug,niche_id').eq('is_active', true).order('sort_order');
      return data ?? [];
    },
  });

  const { data: subcategories = [] } = useQuery({
    queryKey: ['admin-subcategories-all'],
    queryFn: async () => {
      const { data } = await supabase.from('subcategories').select('id,name,slug,category_id').eq('is_active', true).order('sort_order');
      return data ?? [];
    },
  });

  const { data: plans = [] } = useQuery({
    queryKey: ['admin-plans-all'],
    queryFn: async () => {
      const { data } = await (supabase.from('plans') as any)
        .select('id,name,target_mode,amount_monthly,currency_code')
        .eq('is_active', true)
        .order('sort_order');
      return (data as any[]) ?? [];
    },
  });

  useEffect(() => {
    if (dossier) {
      setFullName(dossier.account.full_name || '');
      setPhoneE164(dossier.account.phone_e164 || '');
      setCity(dossier.storefront?.city || dossier.account.city || '');
      setStateName(dossier.storefront?.state || dossier.account.state || '');
      setCountryCode(dossier.storefront?.country_code || dossier.account.country_code || 'NG');
      setStorefrontName(dossier.storefront?.display_name || '');
      setStorefrontTagline(dossier.storefront?.tagline || '');
      setStorefrontBio(dossier.storefront?.bio || '');
      setIsVerified(Boolean(dossier.seller?.is_verified));

      setSelectedNicheId(dossier.seller?.niche_id || '');
      setOverrideHours(
        dossier.refresh_policy?.override_hours != null
          ? String(dossier.refresh_policy.override_hours)
          : ''
      );
      setManualRefreshEnabled(dossier.refresh_policy?.manual_enabled ?? true);

      setProtectionEnabled(Boolean(dossier.seller?.keep_showroom_active));
      setProtectionPlanId(dossier.seller?.keep_showroom_active_plan_id || '');
      setProtectionStdPrice(
        dossier.seller?.keep_showroom_active_standard_price != null
          ? String(dossier.seller.keep_showroom_active_standard_price)
          : ''
      );
      setProtectionDurationDays(
        dossier.seller?.keep_showroom_active_standard_duration_days != null
          ? String(dossier.seller.keep_showroom_active_standard_duration_days)
          : ''
      );
      setProtectionUntil(
        dossier.seller?.keep_showroom_active_until
          ? new Date(dossier.seller.keep_showroom_active_until).toISOString().slice(0, 10)
          : ''
      );
      setProtectionReason(
        dossier.seller?.keep_showroom_active_reason ||
          'Existing customer protection — owner-approved showroom continuity arrangement.'
      );
    }
  }, [dossier]);

  const runAction = async (fn: () => Promise<any>, successText: string) => {
    setBusy(true);
    setErrorMsg('');
    setSuccessMsg('');
    try {
      await fn();
      setSuccessMsg(successText);
      void qc.invalidateQueries({ queryKey: ['admin-account-detail', accountId] });
      void qc.invalidateQueries({ queryKey: ['admin-accounts-v2'] });
      if (onUpdated) onUpdated();
    } catch (err: any) {
      console.error('Admin action error:', err);
      setErrorMsg(parseDbError(err).message);
    } finally {
      setBusy(false);
    }
  };

  const handleSaveProfile = () => {
    if (!accountId) return;
    void runAction(async () => {
      const { error } = await (supabase as any).rpc('admin_update_account_profile', {
        p_user_id: accountId,
        p_account_id: accountId,
        p_display_name: fullName.trim() || null,
        p_full_name: fullName.trim() || null,
        p_phone: phoneE164.trim() || null,
        p_phone_e164: phoneE164.trim() || null,
        p_city: city.trim() || null,
        p_state: stateName.trim() || null,
        p_country_code: countryCode.trim() || null,
        p_store_display_name: storefrontName.trim() || null,
        p_storefront_name: storefrontName.trim() || null,
        p_store_tagline: storefrontTagline.trim() || null,
        p_storefront_tagline: storefrontTagline.trim() || null,
        p_store_bio: storefrontBio.trim() || null,
        p_storefront_bio: storefrontBio.trim() || null,
        p_is_verified: isVerified,
        p_reason: statusReason.trim() || 'Admin profile update',
      });
      if (error) throw error;
    }, 'Account profile updated successfully');
  };

  const handleSetSellerStatus = (status: 'active' | 'suspended') => {
    if (!dossier?.seller?.id) return;
    void runAction(async () => {
      const { error } = await supabase.rpc('admin_set_seller_status', {
        p_seller: dossier.seller!.id,
        p_status: status as any,
        p_reason: statusReason.trim() || `Admin set seller status to ${status}`,
      });
      if (error) throw error;
    }, `Seller status changed to ${status}`);
  };

  const handleModerateListing = (listingId: string, itemKind: string, action: 'approve' | 'revert_draft' | 'suspend') => {
    void runAction(async () => {
      const { error } = await supabase.rpc('admin_moderate', {
        p_kind: itemKind === 'service' ? 'service' : 'listing',
        p_id: listingId,
        p_action: action,
        p_note: statusReason.trim() || `Admin manual ${action}`,
      });
      if (error) throw error;
    }, `Listing status updated: ${action}`);
  };

  const handleSaveNiche = () => {
    if (!dossier?.seller?.id || !selectedNicheId) return;
    void runAction(async () => {
      const { data, error } = await (supabase as any).rpc('admin_set_seller_niche', {
        p_seller_id: dossier.seller!.id,
        p_niche_id: selectedNicheId,
      });
      if (error) throw error;
      if (data?.mismatched_listings_count > 0) {
        setSuccessMsg(
          `Niche assigned. Note: ${data.mismatched_listings_count} listings are outside this niche's categories.`
        );
      }
    }, 'Seller niche updated');
  };

  const handleRepairTaxonomy = (listingId: string) => {
    if (!repairCategoryId) {
      setErrorMsg('Please select a valid category');
      return;
    }
    void runAction(async () => {
      const { error } = await (supabase as any).rpc('admin_update_listing_taxonomy', {
        p_listing_id: listingId,
        p_category_id: repairCategoryId,
        p_subcategory_id: repairSubcategoryId || null,
        p_reason: repairReason || 'Admin taxonomy correction',
      });
      if (error) throw error;
      setRepairListingId(null);
    }, 'Listing category reassigned successfully');
  };

  const handleAssignPlan = () => {
    if (!dossier?.seller?.id || !newPlanId) return;
    const expires = new Date();
    expires.setMonth(expires.getMonth() + Math.max(1, Number(newPlanMonths) || 1));

    void runAction(async () => {
      const { error } = await supabase.rpc('admin_subscription_change', {
        p_seller: dossier.seller!.id,
        p_plan: newPlanId,
        p_expires: expires.toISOString(),
        p_reason: subReason || 'Admin manual plan assignment',
      });
      if (error) throw error;
      setNewPlanId('');
    }, 'Subscription plan assigned successfully');
  };

  const handleCancelSubscription = (mode: 'immediate' | 'period_end') => {
    if (!dossier?.seller?.id) return;
    void runAction(async () => {
      const { error } = await (supabase as any).rpc('admin_cancel_seller_subscription', {
        p_seller_id: dossier.seller!.id,
        p_subscription_id: dossier.active_subscription?.id || null,
        p_mode: mode,
        p_reason: subReason || `Admin cancellation (${mode})`,
      });
      if (error) throw error;
    }, mode === 'immediate' ? 'Subscription terminated immediately' : 'Subscription set to cancel at period end');
  };

  const handleSaveRefreshPolicy = () => {
    if (!dossier?.seller?.id) return;
    const parsedHours = overrideHours.trim() ? parseInt(overrideHours, 10) : null;
    void runAction(async () => {
      const { error } = await (supabase as any).rpc('admin_set_seller_refresh_policy', {
        p_seller_id: dossier.seller!.id,
        p_override_hours: parsedHours,
        p_manual_refresh_enabled: manualRefreshEnabled,
        p_manual_enabled: manualRefreshEnabled,
        p_reason: policyReason || 'Admin policy update',
      });
      if (error) throw error;
    }, 'Discovery refresh policy updated');
  };

  const handleTriggerRefresh = () => {
    if (!dossier?.seller?.id) return;
    void runAction(async () => {
      const { data, error } = await (supabase as any).rpc('admin_trigger_seller_refresh', {
        p_seller_id: dossier.seller!.id,
        p_reason: policyReason || 'Admin manual listing refresh trigger',
      });
      if (error) throw error;
      setSuccessMsg(`Successfully refreshed ${data?.refreshed_listings_count ?? 0} listings`);
    }, 'Listings refreshed');
  };

  const handleSaveKeepShowroomActive = (nextEnabled: boolean) => {
    if (!dossier?.seller?.id) return;
    const cleanReason = protectionReason.trim();
    if (cleanReason.length < 5) {
      setErrorMsg('Enter a clear audit reason (minimum 5 characters) to update Keep Showroom Active.');
      return;
    }
    const parsedPrice = protectionStdPrice.trim() ? Number(protectionStdPrice) : null;
    const parsedDays = protectionDurationDays.trim() ? parseInt(protectionDurationDays, 10) : null;
    const untilIso = protectionUntil.trim()
      ? new Date(`${protectionUntil.trim()}T23:59:59Z`).toISOString()
      : null;

    void runAction(async () => {
      const { error } = await (supabase as any).rpc('admin_set_keep_showroom_active', {
        p_seller_id: dossier.seller!.id,
        p_enabled: nextEnabled,
        p_plan_id: protectionPlanId.trim() || null,
        p_until: untilIso,
        p_standard_price: parsedPrice,
        p_standard_duration_days: parsedDays,
        p_reason: cleanReason,
      });
      if (error) throw error;
      setProtectionEnabled(nextEnabled);
    }, nextEnabled ? 'Keep Showroom Active protection enabled (audited)' : 'Keep Showroom Active protection removed (audited)');
  };

  const eligibleCategoriesForRepair = categories.filter((c: any) =>
    selectedNicheId ? c.niche_id === selectedNicheId : true
  );

  const eligibleSubcategoriesForRepair = subcategories.filter(
    (s: any) => s.category_id === repairCategoryId
  );

  return (
    <Sheet open={open} onOpenChange={onOpenChange}>
      <SheetContent side="right" className="w-full sm:max-w-2xl overflow-y-auto p-6">
        <SheetHeader className="pb-4 border-b">
          <div className="flex items-center justify-between">
            <SheetTitle className="text-xl font-bold flex items-center gap-2">
              <User className="size-5 text-primary" />
              <span>Account Dossier</span>
            </SheetTitle>
          </div>
          <SheetDescription className="text-xs text-muted-foreground">
            Complete administration profile, seller taxonomy, subscription lifecycle & refresh control.
          </SheetDescription>
        </SheetHeader>

        {isLoading ? (
          <div className="py-20 text-center">
            <Loader2 className="mx-auto size-8 animate-spin text-primary" />
            <p className="mt-2 text-xs text-muted-foreground">Loading account dossier…</p>
          </div>
        ) : !dossier ? (
          <div className="py-20 text-center">
            <p className="text-sm font-semibold text-destructive">Account not found.</p>
          </div>
        ) : (
          <div className="mt-4 space-y-6">
            {/* Header Identity Bar */}
            <div className="rounded-xl border bg-card p-4 space-y-2">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div>
                  <h3 className="font-bold text-base text-foreground">
                    {dossier.storefront?.display_name || dossier.account.full_name || dossier.account.email}
                  </h3>
                  <p className="text-xs text-muted-foreground">{dossier.account.email}</p>
                </div>
                <div className="flex flex-wrap items-center gap-1.5">
                  {dossier.account.is_admin && (
                    <span className="rounded-full bg-primary/15 px-2.5 py-0.5 text-[10px] font-bold text-primary uppercase">
                      Admin
                    </span>
                  )}
                  {dossier.seller && (
                    <span className="rounded-full bg-secondary px-2.5 py-0.5 text-[10px] font-bold uppercase text-foreground">
                      {dossier.seller.mode === 'service' ? 'Service Provider' : 'Product Seller'}
                    </span>
                  )}
                  {dossier.seller?.is_verified && (
                    <span className="inline-flex items-center gap-1 rounded-full bg-emerald-500/15 px-2 py-0.5 text-[10px] font-bold text-emerald-700">
                      <BadgeCheck className="size-3" />
                      Verified
                    </span>
                  )}
                </div>
              </div>

              {dossier.storefront && (
                <div className="text-xs text-muted-foreground flex flex-wrap items-center gap-3 pt-1 border-t">
                  <span className="flex items-center gap-1">
                    <MapPin className="size-3 text-primary" />
                    {[dossier.storefront.city, dossier.storefront.state, dossier.storefront.country_code]
                      .filter(Boolean)
                      .join(', ') || 'Location not set'}
                  </span>
                  <Link
                    to="/s/$slug"
                    params={{ slug: dossier.storefront.slug }}
                    className="inline-flex items-center gap-1 text-primary font-semibold hover:underline"
                  >
                    <span>View Showroom</span>
                    <ExternalLink className="size-3" />
                  </Link>
                </div>
              )}
            </div>

            {/* Notification Messages */}
            {errorMsg && (
              <div className="rounded-lg bg-destructive/10 border border-destructive/20 p-3 text-xs text-destructive flex items-center gap-2">
                <AlertTriangle className="size-4 shrink-0" />
                <span>{errorMsg}</span>
              </div>
            )}
            {successMsg && (
              <div className="rounded-lg bg-emerald-500/10 border border-emerald-500/20 p-3 text-xs text-emerald-700 flex items-center gap-2">
                <CheckCircle2 className="size-4 shrink-0" />
                <span>{successMsg}</span>
              </div>
            )}

            {/* Navigation Tabs */}
            <div className="flex border-b overflow-x-auto scrollbar-none gap-2 text-xs">
              {[
                { id: 'overview', label: 'Overview & Profile' },
                {
                  id: 'niche_taxonomy',
                  label: `Niche & Taxonomy (${dossier.listings_summary?.total ?? dossier.listings?.length ?? 0})`,
                },
                { id: 'subscription_refresh', label: 'Subscription & Refresh' },
                {
                  id: 'audit',
                  label: `Audit Trail (${dossier.audit_trail?.length ?? 0})`,
                },
              ].map((tab) => (
                <button
                  key={tab.id}
                  type="button"
                  onClick={() => {
                    setActiveTab(tab.id as TabKey);
                    setErrorMsg('');
                    setSuccessMsg('');
                  }}
                  className={`pb-2.5 px-2 font-semibold border-b-2 whitespace-nowrap transition ${
                    activeTab === tab.id
                      ? 'border-primary text-primary'
                      : 'border-transparent text-muted-foreground hover:text-foreground'
                  }`}
                >
                  {tab.label}
                </button>
              ))}
            </div>

            {/* TAB 1: OVERVIEW & PROFILE */}
            {activeTab === 'overview' && (
              <div className="space-y-4">
                <div className="grid grid-cols-2 gap-3">
                  <div>
                    <Label className="text-xs">Full Name</Label>
                    <Input
                      value={fullName}
                      onChange={(e) => setFullName(e.target.value)}
                      placeholder="Account Full Name"
                      className="h-8 text-xs mt-1"
                    />
                  </div>
                  <div>
                    <Label className="text-xs">Phone (E.164)</Label>
                    <Input
                      value={phoneE164}
                      onChange={(e) => setPhoneE164(e.target.value)}
                      placeholder="+2348012345678"
                      className="h-8 text-xs mt-1 font-mono"
                    />
                  </div>
                </div>

                <div className="grid grid-cols-3 gap-2">
                  <div>
                    <Label className="text-xs">City</Label>
                    <Input
                      value={city}
                      onChange={(e) => setCity(e.target.value)}
                      placeholder="e.g. Abuja"
                      className="h-8 text-xs mt-1"
                    />
                  </div>
                  <div>
                    <Label className="text-xs">State / Region</Label>
                    <Input
                      value={stateName}
                      onChange={(e) => setStateName(e.target.value)}
                      placeholder="e.g. FCT"
                      className="h-8 text-xs mt-1"
                    />
                  </div>
                  <div>
                    <Label className="text-xs">Country Code</Label>
                    <Input
                      value={countryCode}
                      onChange={(e) => setCountryCode(e.target.value.toUpperCase())}
                      placeholder="NG, CN, DE..."
                      maxLength={2}
                      className="h-8 text-xs mt-1 uppercase font-mono"
                    />
                  </div>
                </div>

                {dossier.storefront && (
                  <div className="space-y-3 pt-2 border-t">
                    <Label className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
                      Storefront Details
                    </Label>
                    <div>
                      <Label className="text-xs">Display Name</Label>
                      <Input
                        value={storefrontName}
                        onChange={(e) => setStorefrontName(e.target.value)}
                        className="h-8 text-xs mt-1"
                      />
                    </div>
                    <div>
                      <Label className="text-xs">Tagline</Label>
                      <Input
                        value={storefrontTagline}
                        onChange={(e) => setStorefrontTagline(e.target.value)}
                        placeholder="Short storefront tagline"
                        className="h-8 text-xs mt-1"
                      />
                    </div>
                    <div>
                      <Label className="text-xs">Bio / Description</Label>
                      <textarea
                        value={storefrontBio}
                        onChange={(e) => setStorefrontBio(e.target.value)}
                        rows={3}
                        className="w-full rounded-md border bg-background p-2 text-xs outline-none focus:border-primary mt-1"
                      />
                    </div>
                  </div>
                )}

                {dossier.seller && (
                  <>
                    <div className="flex items-center gap-2 pt-2 border-t">
                      <input
                        type="checkbox"
                        id="verified_toggle"
                        checked={isVerified}
                        onChange={(e) => setIsVerified(e.target.checked)}
                        className="size-4 rounded border-input text-primary focus:ring-primary"
                      />
                      <label htmlFor="verified_toggle" className="text-xs font-semibold text-foreground cursor-pointer">
                        Verified Seller Badge (grants verified trust badge on storefront and cards)
                      </label>
                    </div>

                    <div className="space-y-2 pt-3 border-t">
                      <Label className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
                        Seller Operational Status Governance
                      </Label>
                      <div className="flex flex-wrap items-center justify-between gap-2 rounded-lg border bg-muted/20 p-3">
                        <div>
                          <p className="text-xs font-semibold">
                            Current Status: <span className={dossier.seller.status === 'active' ? 'text-emerald-600 font-bold uppercase' : 'text-destructive font-bold uppercase'}>{dossier.seller.status}</span>
                          </p>
                          <p className="text-[11px] text-muted-foreground">
                            {dossier.seller.status === 'active'
                              ? 'Seller is active and visible in marketplace discovery.'
                              : 'Seller is suspended. Showroom and listings are suppressed from discovery.'}
                          </p>
                        </div>
                        <div className="flex items-center gap-2">
                          {dossier.seller.status === 'active' ? (
                            <Button
                              size="sm"
                              variant="destructive"
                              onClick={() => handleSetSellerStatus('suspended')}
                              disabled={busy}
                              className="text-xs font-semibold"
                            >
                              Suspend Seller
                            </Button>
                          ) : (
                            <Button
                              size="sm"
                              variant="default"
                              onClick={() => handleSetSellerStatus('active')}
                              disabled={busy}
                              className="text-xs font-semibold bg-emerald-600 hover:bg-emerald-700 text-white"
                            >
                              Reactivate Seller
                            </Button>
                          )}
                        </div>
                      </div>
                    </div>
                  </>
                )}

                <div className="pt-2">
                  <Label className="text-xs">Audit Update Reason</Label>
                  <Input
                    value={statusReason}
                    onChange={(e) => setStatusReason(e.target.value)}
                    placeholder="Audit reason for changes"
                    className="h-8 text-xs mt-1"
                  />
                </div>

                <div className="pt-3 flex justify-end">
                  <Button size="sm" onClick={handleSaveProfile} disabled={busy} className="font-bold">
                    {busy ? <Loader2 className="size-3.5 animate-spin mr-1" /> : null}
                    Save Profile Changes
                  </Button>
                </div>
              </div>
            )}

            {/* TAB 2: NICHE & TAXONOMY */}
            {activeTab === 'niche_taxonomy' && (
              <div className="space-y-5">
                {dossier.seller ? (
                  <div className="rounded-xl border bg-muted/20 p-4 space-y-3">
                    <div className="flex items-center justify-between">
                      <Label className="text-xs font-bold uppercase tracking-wider text-foreground">
                        Assigned Commercial Niche
                      </Label>
                      {dossier.seller.niche_name && (
                        <span className="rounded-full bg-primary/10 px-2.5 py-0.5 text-xs font-bold text-primary">
                          Current: {dossier.seller.niche_name}
                        </span>
                      )}
                    </div>
                    <p className="text-xs text-muted-foreground">
                      A seller's niche restricts the categories they can publish under. Changing niche will flag any
                      listings that don't belong to the newly assigned niche.
                    </p>

                    <div className="flex items-center gap-2">
                      <select
                        value={selectedNicheId}
                        onChange={(e) => setSelectedNicheId(e.target.value)}
                        className="flex-1 rounded-md border bg-background px-3 py-1.5 text-xs outline-none focus:border-primary"
                      >
                        <option value="">Select commercial niche</option>
                        {niches
                          .filter((n: any) => n.mode === dossier.seller?.mode)
                          .map((n: any) => (
                            <option key={n.id} value={n.id}>
                              {n.name} ({n.mode})
                            </option>
                          ))}
                      </select>
                      <Button size="sm" onClick={handleSaveNiche} disabled={busy || !selectedNicheId}>
                        Update Niche
                      </Button>
                    </div>

                    {(dossier.listings_summary?.mismatched_niche_count ?? dossier.listings?.filter((l: any) => l.is_niche_mismatch || l.niche_mismatch).length ?? 0) > 0 && (
                      <div className="rounded-lg bg-amber-500/10 border border-amber-500/20 p-3 text-xs text-amber-800 flex items-start gap-2">
                        <AlertTriangle className="size-4 shrink-0 mt-0.5 text-amber-600" />
                        <div>
                          <p className="font-bold">Taxonomy Mismatch Alert</p>
                          <p>
                            {dossier.listings_summary?.mismatched_niche_count ?? dossier.listings?.filter((l: any) => l.is_niche_mismatch || l.niche_mismatch).length ?? 0} listing(s) have categories that do not
                            match this seller's assigned niche. Repair them below.
                          </p>
                        </div>
                      </div>
                    )}
                  </div>
                ) : (
                  <p className="text-xs text-muted-foreground">This account is a buyer with no seller niche.</p>
                )}

                {/* Listings List & Taxonomy Repair */}
                <div className="space-y-3">
                  <div className="flex items-center justify-between">
                    <Label className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
                      Listings & Taxonomy Health ({dossier.listings?.length ?? 0})
                    </Label>
                    <span className="text-[10px] text-muted-foreground">
                      {dossier.listings_summary?.published ?? dossier.listings?.filter((l: any) => l.status === 'published').length ?? 0} published · {dossier.listings_summary?.draft ?? dossier.listings?.filter((l: any) => l.status === 'draft').length ?? 0} draft
                    </span>
                  </div>

                  <ul className="divide-y rounded-xl border bg-card max-h-96 overflow-y-auto">
                    {(dossier.listings ?? []).map((l: any) => {
                      const isRepairing = repairListingId === l.id;
                      const itemKind = l.item_kind || (dossier.seller?.mode === 'service' ? 'service' : 'product');
                      return (
                        <li key={l.id} className="p-3 text-xs space-y-2">
                          <div className="flex items-start justify-between gap-2">
                            <div className="min-w-0">
                              <div className="flex items-center gap-2">
                                <p className="font-semibold text-foreground truncate">{l.title}</p>
                                <span className={`rounded px-1.5 py-0.2 text-[9px] font-bold uppercase ${
                                  l.status === 'published' ? 'bg-emerald-500/15 text-emerald-700' :
                                  l.status === 'draft' ? 'bg-amber-500/15 text-amber-800' :
                                  'bg-destructive/15 text-destructive'
                                }`}>
                                  {l.status}
                                </span>
                              </div>
                              <p className="text-muted-foreground text-[11px]">
                                {l.category_name || 'No Category'}
                                {l.subcategory_name ? ` · ${l.subcategory_name}` : ''}
                                {l.city ? ` · ${l.city}` : ' · (Missing City)'}
                              </p>
                            </div>
                            <div className="flex items-center gap-1.5 shrink-0">
                              {(l.is_niche_mismatch || l.niche_mismatch) && (
                                <span className="rounded bg-amber-500/15 text-amber-800 font-bold px-1.5 py-0.5 text-[10px]">
                                  Mismatch
                                </span>
                              )}
                              {l.status === 'published' ? (
                                <Button
                                  size="sm"
                                  variant="ghost"
                                  className="h-7 text-[10px] text-muted-foreground hover:text-foreground"
                                  onClick={() => handleModerateListing(l.id, itemKind, 'revert_draft')}
                                  disabled={busy}
                                >
                                  Unpublish
                                </Button>
                              ) : l.status === 'draft' ? (
                                <Button
                                  size="sm"
                                  variant="ghost"
                                  className="h-7 text-[10px] text-emerald-600 hover:text-emerald-700"
                                  onClick={() => handleModerateListing(l.id, itemKind, 'approve')}
                                  disabled={busy}
                                >
                                  Publish
                                </Button>
                              ) : null}
                              {l.slug && itemKind === 'product' && (
                                <Link
                                  to="/p/$slug"
                                  params={{ slug: l.slug }}
                                  target="_blank"
                                  className="inline-flex items-center gap-0.5 rounded border px-1.5 py-1 text-[10px] text-muted-foreground hover:text-foreground"
                                >
                                  <span>View</span>
                                  <ExternalLink className="size-2.5" />
                                </Link>
                              )}
                              <Button
                                size="sm"
                                variant="outline"
                                className="h-7 text-[11px]"
                                onClick={() => {
                                  if (isRepairing) {
                                    setRepairListingId(null);
                                  } else {
                                    setRepairListingId(l.id);
                                    setRepairCategoryId(l.category_id || '');
                                    setRepairSubcategoryId(l.subcategory_id || '');
                                  }
                                }}
                              >
                                {isRepairing ? 'Cancel' : 'Repair'}
                              </Button>
                            </div>
                          </div>

                          {isRepairing && (
                            <div className="rounded-lg border bg-muted/30 p-3 space-y-2.5 mt-2">
                              <p className="text-[11px] font-bold text-foreground">Reassign Category & Subcategory</p>
                              <div className="grid grid-cols-2 gap-2">
                                <select
                                  value={repairCategoryId}
                                  onChange={(e) => {
                                    setRepairCategoryId(e.target.value);
                                    setRepairSubcategoryId('');
                                  }}
                                  className="w-full rounded border bg-background px-2 py-1 text-xs"
                                >
                                  <option value="">Select new category</option>
                                  {eligibleCategoriesForRepair.map((c: any) => (
                                    <option key={c.id} value={c.id}>
                                      {c.name}
                                    </option>
                                  ))}
                                </select>

                                <select
                                  value={repairSubcategoryId}
                                  onChange={(e) => setRepairSubcategoryId(e.target.value)}
                                  className="w-full rounded border bg-background px-2 py-1 text-xs"
                                >
                                  <option value="">Select subcategory (optional)</option>
                                  {eligibleSubcategoriesForRepair.map((s: any) => (
                                    <option key={s.id} value={s.id}>
                                      {s.name}
                                    </option>
                                  ))}
                                </select>
                              </div>

                              <Input
                                value={repairReason}
                                onChange={(e) => setRepairReason(e.target.value)}
                                placeholder="Audit repair reason"
                                className="h-7 text-xs"
                              />

                              <div className="flex justify-end gap-2">
                                <Button size="sm" variant="ghost" onClick={() => setRepairListingId(null)}>
                                  Cancel
                                </Button>
                                <Button size="sm" onClick={() => handleRepairTaxonomy(l.id)} disabled={busy}>
                                  Confirm Reassignment
                                </Button>
                              </div>
                            </div>
                          )}
                        </li>
                      );
                    })}
                    {dossier.listings.length === 0 && (
                      <li className="p-4 text-center text-muted-foreground text-xs">No listings found.</li>
                    )}
                  </ul>
                </div>
              </div>
            )}

            {/* TAB 3: SUBSCRIPTION & REFRESH */}
            {activeTab === 'subscription_refresh' && (
              <div className="space-y-6">
                {/* Existing Customer Protection: Keep Showroom Active */}
                {dossier.seller && (
                  <div className="rounded-xl border border-amber-500/30 bg-amber-500/5 p-4 space-y-3">
                    <div className="flex flex-wrap items-center justify-between gap-2">
                      <div>
                        <Label className="text-xs font-bold uppercase tracking-wider text-amber-700 dark:text-amber-300">
                          Existing Customer Protection — Keep Showroom Active
                        </Label>
                        <p className="text-[11px] text-muted-foreground mt-0.5">
                          Maintains storefront visibility and listing capacity without crediting coins or granting free billable clicks.
                        </p>
                      </div>
                      <span
                        className={`rounded-full px-2.5 py-0.5 text-[11px] font-bold ${
                          dossier.seller.keep_showroom_active
                            ? 'bg-emerald-500/15 text-emerald-700 border border-emerald-500/30'
                            : 'bg-muted text-muted-foreground'
                        }`}
                      >
                        {dossier.seller.keep_showroom_active ? 'Protection Active' : 'Inactive'}
                      </span>
                    </div>

                    <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 text-xs">
                      <div>
                        <Label className="text-xs">Protected Entitlement Tier (Optional)</Label>
                        <select
                          value={protectionPlanId}
                          onChange={(e) => setProtectionPlanId(e.target.value)}
                          className="w-full rounded border bg-background px-2.5 py-1.5 text-xs mt-1"
                        >
                          <option value="">Use seller registered plan ({dossier.seller.plan_id ? 'Current' : 'Default'})</option>
                          {plans
                            .filter((p: any) => !p.target_mode || p.target_mode === dossier.seller?.mode)
                            .map((p: any) => (
                              <option key={p.id} value={p.id}>
                                {p.name} ({formatMoney(p.amount_monthly || 0, p.currency_code || 'NGN')})
                              </option>
                            ))}
                        </select>
                      </div>
                      <div>
                        <Label className="text-xs">Valid Until Date (Optional)</Label>
                        <Input
                          type="date"
                          value={protectionUntil}
                          onChange={(e) => setProtectionUntil(e.target.value)}
                          className="h-8 text-xs mt-1"
                        />
                      </div>
                      <div>
                        <Label className="text-xs">Standard Maintenance Reference (NGN)</Label>
                        <Input
                          type="number"
                          min={0}
                          placeholder="e.g. 16400"
                          value={protectionStdPrice}
                          onChange={(e) => setProtectionStdPrice(e.target.value)}
                          className="h-8 text-xs mt-1"
                        />
                      </div>
                      <div>
                        <Label className="text-xs">Standard Duration (Days)</Label>
                        <Input
                          type="number"
                          min={1}
                          placeholder="e.g. 30"
                          value={protectionDurationDays}
                          onChange={(e) => setProtectionDurationDays(e.target.value)}
                          className="h-8 text-xs mt-1"
                        />
                      </div>
                    </div>

                    <div>
                      <Label className="text-xs">Mandatory Audit Reason</Label>
                      <Input
                        value={protectionReason}
                        onChange={(e) => setProtectionReason(e.target.value)}
                        placeholder="e.g. Preserving paid storefront continuity during Zitro Coin transition"
                        className="h-8 text-xs mt-1"
                      />
                    </div>

                    <div className="flex flex-wrap items-center justify-end gap-2 pt-1">
                      {dossier.seller.keep_showroom_active && (
                        <Button
                          size="sm"
                          variant="outline"
                          disabled={busy}
                          onClick={() => handleSaveKeepShowroomActive(false)}
                          className="text-xs text-destructive border-destructive/40"
                        >
                          Remove Protection
                        </Button>
                      )}
                      <Button
                        size="sm"
                        disabled={busy}
                        onClick={() => handleSaveKeepShowroomActive(true)}
                        className="text-xs bg-amber-600 hover:bg-amber-700 text-white font-semibold"
                      >
                        {protectionEnabled ? 'Update Keep Showroom Active' : 'Enable Keep Showroom Active'}
                      </Button>
                    </div>
                  </div>
                )}

                {/* Active Subscription Dossier */}
                <div className="rounded-xl border bg-card p-4 space-y-3">
                  <div className="flex items-center justify-between">
                    <Label className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
                      Subscription Lifecycle
                    </Label>
                    {dossier.active_subscription ? (
                      <span className="rounded-full bg-emerald-500/15 text-emerald-700 font-bold px-2 py-0.5 text-xs">
                        Active: {dossier.active_subscription.plan_name}
                      </span>
                    ) : (
                      <span className="rounded-full bg-muted text-muted-foreground font-bold px-2 py-0.5 text-xs">
                        No Active Subscription
                      </span>
                    )}
                  </div>

                  {dossier.active_subscription && (
                    <div className="text-xs text-muted-foreground space-y-1">
                      <p>
                        Started: <strong>{fmtDate(dossier.active_subscription.starts_at)}</strong>
                      </p>
                      <p>
                        Expires: <strong>{fmtDate(dossier.active_subscription.expires_at)}</strong>
                      </p>
                      {dossier.active_subscription.cancel_at_period_end && (
                        <p className="text-amber-600 font-bold">
                          Cancellation scheduled: Access remains until{' '}
                          {fmtDate(dossier.active_subscription.expires_at)}.
                        </p>
                      )}
                    </div>
                  )}

                  {/* Plan Assignment & Cancellation Controls */}
                  <div className="pt-3 border-t space-y-3">
                    <p className="text-xs font-bold text-foreground">Assign or Renew Plan</p>
                    <div className="flex flex-wrap items-center gap-2">
                      <select
                        value={newPlanId}
                        onChange={(e) => setNewPlanId(e.target.value)}
                        className="flex-1 rounded border bg-background px-2.5 py-1.5 text-xs"
                      >
                        <option value="">Choose plan</option>
                        {plans
                          .filter((p: any) => !p.target_mode || p.target_mode === dossier.seller?.mode)
                          .map((p: any) => (
                            <option key={p.id} value={p.id}>
                              {p.name} ({formatMoney(p.amount_monthly || 0, p.currency_code || 'NGN')}/mo)
                            </option>
                          ))}
                      </select>
                      <Input
                        type="number"
                        min={1}
                        value={newPlanMonths}
                        onChange={(e) => setNewPlanMonths(e.target.value)}
                        className="w-20 h-8 text-xs"
                      />
                      <span className="text-xs text-muted-foreground">months</span>
                      <Button size="sm" onClick={handleAssignPlan} disabled={busy || !newPlanId}>
                        Assign
                      </Button>
                    </div>

                    {dossier.active_subscription && (
                      <div className="pt-2 border-t flex flex-wrap gap-2">
                        <Button
                          size="sm"
                          variant="outline"
                          onClick={() => handleCancelSubscription('period_end')}
                          disabled={busy || dossier.active_subscription.cancel_at_period_end}
                          className="text-xs"
                        >
                          Cancel at Period End
                        </Button>
                        <Button
                          size="sm"
                          variant="destructive"
                          onClick={() => handleCancelSubscription('immediate')}
                          disabled={busy}
                          className="text-xs"
                        >
                          Immediate Cancellation
                        </Button>
                      </div>
                    )}
                  </div>
                </div>

                {/* Active Entitlements Overview */}
                {dossier.seller && (
                  <div className="rounded-xl border bg-card p-4 space-y-3">
                    <Label className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
                      Active Seller Entitlements
                    </Label>
                    <div className="grid grid-cols-2 sm:grid-cols-3 gap-2 text-xs">
                      <div className="rounded-lg bg-muted/30 p-2.5">
                        <span className="text-[10px] text-muted-foreground block">Max Active Listings</span>
                        <span className="font-bold text-foreground text-sm">{String(dossier.entitlements?.['max_active_listings'] ?? 'Unlimited')}</span>
                      </div>
                      <div className="rounded-lg bg-muted/30 p-2.5">
                        <span className="text-[10px] text-muted-foreground block">Max Active Services</span>
                        <span className="font-bold text-foreground text-sm">{String(dossier.entitlements?.['max_active_services'] ?? 'Unlimited')}</span>
                      </div>
                      <div className="rounded-lg bg-muted/30 p-2.5">
                        <span className="text-[10px] text-muted-foreground block">Max Categories</span>
                        <span className="font-bold text-foreground text-sm">{String(dossier.entitlements?.['max_categories'] ?? 'Unlimited')}</span>
                      </div>
                      <div className="rounded-lg bg-muted/30 p-2.5">
                        <span className="text-[10px] text-muted-foreground block">Max Images / Listing</span>
                        <span className="font-bold text-foreground text-sm">{String(dossier.entitlements?.['max_images'] ?? '10')}</span>
                      </div>
                      <div className="rounded-lg bg-muted/30 p-2.5">
                        <span className="text-[10px] text-muted-foreground block">Max Videos / Listing</span>
                        <span className="font-bold text-foreground text-sm">{String(dossier.entitlements?.['max_videos'] ?? '0')}</span>
                      </div>
                      <div className="rounded-lg bg-muted/30 p-2.5">
                        <span className="text-[10px] text-muted-foreground block">Featured Slots</span>
                        <span className="font-bold text-foreground text-sm">{String(dossier.entitlements?.['featured_slots'] ?? '0')}</span>
                      </div>
                    </div>
                  </div>
                )}

                {/* Discovery Refresh Policy Engine */}
                <div className="rounded-xl border bg-card p-4 space-y-3">
                  <div className="flex items-center justify-between">
                    <Label className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
                      Discovery Refresh Policy Engine
                    </Label>
                    <span className="rounded-full bg-primary/10 text-primary font-bold px-2 py-0.5 text-xs">
                      {dossier.refresh_policy?.effective_interval_hours ?? 48} Hours Effective
                    </span>
                  </div>

                  <div className="rounded-lg bg-muted/30 p-3 text-xs space-y-1">
                    <p className="font-semibold text-foreground">Hierarchy Precedence:</p>
                    <p className="text-muted-foreground">
                      1. Admin Override:{' '}
                      <strong>
                        {dossier.refresh_policy?.override_hours != null
                          ? `${dossier.refresh_policy.override_hours} hrs`
                          : 'None'}
                      </strong>
                    </p>
                    <p className="text-muted-foreground">
                      2. Plan Entitlement:{' '}
                      <strong>
                        {dossier.entitlements['auto_refresh_interval_hours'] != null
                          ? `${dossier.entitlements['auto_refresh_interval_hours']} hrs`
                          : 'None'}
                      </strong>
                    </p>
                    <p className="text-muted-foreground">
                      3. Platform Default: <strong>48 hrs</strong>
                    </p>
                    <p className="text-primary font-semibold pt-1">
                      Active Tier Source: {dossier.refresh_policy?.source_tier ?? 'platform_default'}
                    </p>
                  </div>

                  <div className="space-y-3 pt-2">
                    <div className="grid grid-cols-2 gap-3">
                      <div>
                        <Label className="text-xs">Override Interval (hours)</Label>
                        <Input
                          type="number"
                          placeholder="e.g. 12 (leave blank for plan default)"
                          value={overrideHours}
                          onChange={(e) => setOverrideHours(e.target.value)}
                          className="h-8 text-xs mt-1"
                        />
                      </div>
                      <div className="flex items-center gap-2 pt-5">
                        <input
                          type="checkbox"
                          id="manual_refresh_toggle"
                          checked={manualRefreshEnabled}
                          onChange={(e) => setManualRefreshEnabled(e.target.checked)}
                          className="size-4 rounded border-input text-primary"
                        />
                        <label htmlFor="manual_refresh_toggle" className="text-xs font-medium cursor-pointer">
                          Allow seller manual refresh
                        </label>
                      </div>
                    </div>

                    <Input
                      value={policyReason}
                      onChange={(e) => setPolicyReason(e.target.value)}
                      placeholder="Audit reason for refresh policy change"
                      className="h-8 text-xs"
                    />

                    <div className="flex items-center justify-between pt-2">
                      <Button
                        size="sm"
                        variant="outline"
                        onClick={handleTriggerRefresh}
                        disabled={busy}
                        className="text-xs font-semibold flex items-center gap-1.5"
                      >
                        <RefreshCw className="size-3.5" />
                        <span>Trigger Instant Refresh Now</span>
                      </Button>

                      <Button size="sm" onClick={handleSaveRefreshPolicy} disabled={busy}>
                        Save Policy
                      </Button>
                    </div>
                  </div>
                </div>
              </div>
            )}

            {/* TAB 4: AUDIT TRAIL */}
            {activeTab === 'audit' && (
              <div className="space-y-3">
                <Label className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
                  Immutable Audit History ({dossier.audit_trail.length})
                </Label>
                <ul className="divide-y rounded-xl border bg-card max-h-96 overflow-y-auto">
                  {dossier.audit_trail.map((entry) => (
                    <li key={entry.id} className="p-3 text-xs space-y-1">
                      <div className="flex items-center justify-between">
                        <span className="font-bold font-mono text-primary uppercase text-[11px]">
                          {entry.action}
                        </span>
                        <span className="text-muted-foreground text-[10px]">{fmtDate(entry.created_at)}</span>
                      </div>
                      {entry.reason && <p className="text-foreground text-xs italic">"{entry.reason}"</p>}
                      <p className="text-[10px] text-muted-foreground">
                        Actor: {entry.actor_email || entry.actor_id || 'System Trigger'}
                      </p>
                    </li>
                  ))}
                  {dossier.audit_trail.length === 0 && (
                    <li className="p-4 text-center text-muted-foreground text-xs">No audit events logged.</li>
                  )}
                </ul>
              </div>
            )}
          </div>
        )}
      </SheetContent>
    </Sheet>
  );
}
