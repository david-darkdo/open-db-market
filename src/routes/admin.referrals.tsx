import { createFileRoute } from '@tanstack/react-router';
import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import {
  AlertTriangle,
  CheckCircle2,
  Coins,
  Edit2,
  FileText,
  Gift,
  History,
  Package,
  RefreshCw,
  RotateCcw,
  Save,
  Search,
  ShieldAlert,
  ShieldCheck,
  Sliders,
  TrendingUp,
  UserCheck,
  Users,
  X,
} from 'lucide-react';
import { toast } from 'sonner';
import { AdminHeader } from '@/components/AdminUI';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { pageHead } from '@/lib/seo';
import {
  adminFetchReferralOverview,
  adminReverseReferralReward,
  adminReviewReferralReward,
  adminSetReferralCodeStatus,
  adminUpdateReferralRewardRule,
  adminUpdateReferralRiskStatus,
  formatMilestoneLabel,
  type AdminReferralAttributionRow,
  type AdminReferralRewardRow,
  type AdminReferralRewardRule,
  type ReferralRiskClassification,
} from '@/lib/referrals';

export const Route = createFileRoute('/admin/referrals')({
  head: () =>
    pageHead(
      'Referrals & Onboarding Governance',
      'Configure referral reward rules, monitor onboarding funnel conversion, and review referral fraud signals.',
      { noindex: true }
    ),
  component: AdminReferralsPage,
});

function AdminReferralsPage() {
  const [activeTab, setActiveTab] = useState<
    'overview' | 'rules' | 'attributions' | 'rewards' | 'codes' | 'audit'
  >('overview');

  const [search, setSearch] = useState('');
  const [riskFilter, setRiskFilter] = useState<string>('all');

  const {
    data: overviewData,
    isLoading,
    isFetching,
    refetch,
  } = useQuery({
    queryKey: ['admin-referral-overview', search, riskFilter],
    queryFn: () =>
      adminFetchReferralOverview({
        search: search.trim() || undefined,
        riskFilter,
        limit: 100,
        offset: 0,
      }),
  });

  // Rule Editing Modal State
  const [editingRule, setEditingRule] = useState<AdminReferralRewardRule | null>(null);
  const [ruleCoinsInput, setRuleCoinsInput] = useState('0');
  const [ruleEnabledInput, setRuleEnabledInput] = useState(false);
  const [ruleThresholdInput, setRuleThresholdInput] = useState('6');
  const [ruleMinSubInput, setRuleMinSubInput] = useState('0');
  const [ruleManualReviewInput, setRuleManualReviewInput] = useState(false);
  const [ruleAutoHoldInput, setRuleAutoHoldInput] = useState(true);
  const [ruleNotesInput, setRuleNotesInput] = useState('');
  const [ruleReasonInput, setRuleReasonInput] = useState('');
  const [savingRule, setSavingRule] = useState(false);

  // Attribution Risk Review Modal State
  const [reviewingAttr, setReviewingAttr] = useState<AdminReferralAttributionRow | null>(null);
  const [attrRiskInput, setAttrRiskInput] = useState<ReferralRiskClassification>('normal');
  const [attrSuspendCodeInput, setAttrSuspendCodeInput] = useState(false);
  const [attrReasonInput, setAttrReasonInput] = useState('');
  const [savingAttrRisk, setSavingAttrRisk] = useState(false);

  // Reward Review / Reversal Modal State
  const [selectedReward, setSelectedReward] = useState<AdminReferralRewardRow | null>(null);
  const [rewardActionMode, setRewardActionMode] = useState<'approve' | 'reject' | 'reverse'>('approve');
  const [rewardReasonInput, setRewardReasonInput] = useState('');
  const [processingReward, setProcessingReward] = useState(false);

  const openEditRule = (rule: AdminReferralRewardRule) => {
    setEditingRule(rule);
    setRuleCoinsInput(String(rule.reward_coins ?? 0));
    setRuleEnabledInput(Boolean(rule.is_enabled));
    setRuleThresholdInput(String(rule.product_threshold ?? 6));
    setRuleMinSubInput(String(rule.min_subscription_amount ?? 0));
    setRuleManualReviewInput(Boolean(rule.requires_manual_review));
    setRuleAutoHoldInput(Boolean(rule.auto_hold_on_risk));
    setRuleNotesInput(rule.admin_notes ?? '');
    setRuleReasonInput('');
  };

  const handleSaveRule = async () => {
    if (!editingRule) return;
    const coins = parseInt(ruleCoinsInput, 10);
    const threshold = parseInt(ruleThresholdInput, 10);
    const minSub = parseFloat(ruleMinSubInput || '0');

    if (Number.isNaN(coins) || coins < 0) {
      toast.error('Reward coins must be zero or a positive integer.');
      return;
    }
    if (!ruleReasonInput.trim() || ruleReasonInput.trim().length < 3) {
      toast.error('Please enter a brief audit reason for this configuration change.');
      return;
    }

    setSavingRule(true);
    try {
      await adminUpdateReferralRewardRule({
        ruleId: editingRule.id,
        rewardCoins: coins,
        isEnabled: ruleEnabledInput,
        productThreshold: Number.isNaN(threshold) ? 6 : threshold,
        minSubscriptionAmount: Number.isNaN(minSub) ? 0 : minSub,
        requiresManualReview: ruleManualReviewInput,
        autoHoldOnRisk: ruleAutoHoldInput,
        adminNotes: ruleNotesInput.trim() || undefined,
        reason: ruleReasonInput.trim(),
      });
      toast.success(`Updated rule: ${editingRule.name}`);
      setEditingRule(null);
      await refetch();
    } catch (err: any) {
      toast.error(err?.message || 'Failed to update reward rule');
    } finally {
      setSavingRule(false);
    }
  };

  const handleSaveAttrRisk = async () => {
    if (!reviewingAttr) return;
    if (!attrReasonInput.trim() || attrReasonInput.trim().length < 3) {
      toast.error('Please provide a reason for updating the risk status.');
      return;
    }
    setSavingAttrRisk(true);
    try {
      await adminUpdateReferralRiskStatus({
        attributionId: reviewingAttr.id,
        riskClassification: attrRiskInput,
        reason: attrReasonInput.trim(),
        suspendReferrerCode: attrSuspendCodeInput,
      });
      toast.success('Updated referral risk classification.');
      setReviewingAttr(null);
      setAttrReasonInput('');
      await refetch();
    } catch (err: any) {
      toast.error(err?.message || 'Failed to update risk classification');
    } finally {
      setSavingAttrRisk(false);
    }
  };

  const handleExecuteRewardAction = async () => {
    if (!selectedReward) return;
    if (!rewardReasonInput.trim() || rewardReasonInput.trim().length < 5) {
      toast.error('Please provide a clear explanation (at least 5 characters).');
      return;
    }
    setProcessingReward(true);
    try {
      if (rewardActionMode === 'reverse') {
        await adminReverseReferralReward(selectedReward.id, rewardReasonInput.trim());
        toast.success('Reward reversed and compensating ledger entry posted.');
      } else {
        await adminReviewReferralReward(selectedReward.id, rewardActionMode, rewardReasonInput.trim());
        toast.success(
          rewardActionMode === 'approve'
            ? 'Reward approved and credited to wallet.'
            : 'Reward rejected.'
        );
      }
      setSelectedReward(null);
      setRewardReasonInput('');
      await refetch();
    } catch (err: any) {
      toast.error(err?.message || 'Reward operation failed');
    } finally {
      setProcessingReward(false);
    }
  };

  const handleToggleCodeStatus = async (codeId: string, currentStatus: 'active' | 'suspended') => {
    const nextStatus = currentStatus === 'active' ? 'suspended' : 'active';
    const reason = window.prompt(
      `Enter a reason to mark this referral code as ${nextStatus.toUpperCase()}:`,
      nextStatus === 'suspended' ? 'Suspended for administrative review' : 'Reactivated after review'
    );
    if (!reason || !reason.trim()) return;
    try {
      await adminSetReferralCodeStatus(codeId, nextStatus, reason.trim());
      toast.success(`Referral code marked ${nextStatus}.`);
      await refetch();
    } catch (err: any) {
      toast.error(err?.message || 'Failed to update code status');
    }
  };

  const summary = overviewData?.summary;
  const rules = overviewData?.rules ?? [];
  const attributions = overviewData?.attributions ?? [];
  const rewards = overviewData?.rewards ?? [];
  const codes = overviewData?.codes ?? [];
  const auditLogs = overviewData?.audit_logs ?? [];

  const riskBadgeClass = (risk: string) => {
    switch (risk) {
      case 'confirmed_fraud':
        return 'bg-destructive/15 text-destructive border-destructive/30';
      case 'high_risk':
        return 'bg-red-500/15 text-red-600 dark:text-red-400 border-red-500/30';
      case 'needs_review':
        return 'bg-amber-500/15 text-amber-600 dark:text-amber-400 border-amber-500/30';
      case 'low_risk':
        return 'bg-blue-500/15 text-blue-600 dark:text-blue-400 border-blue-500/30';
      default:
        return 'bg-emerald-500/15 text-emerald-600 dark:text-emerald-400 border-emerald-500/30';
    }
  };

  return (
    <main className="space-y-6 pb-16">
      <div className="flex flex-wrap items-center justify-between gap-4">
        <AdminHeader
          title="Referrals, Onboarding & Reward Governance"
          description="Manage commercial referral rules, track 6-product onboarding milestones, and review fraud signals."
        />
        <Button
          type="button"
          variant="outline"
          size="sm"
          onClick={() => void refetch()}
          disabled={isFetching}
        >
          <RefreshCw className={`size-3.5 mr-1.5 ${isFetching ? 'animate-spin' : ''}`} />
          Refresh Data
        </Button>
      </div>

      {/* Navigation Tabs */}
      <div className="flex flex-wrap gap-1.5 border-b pb-3">
        {[
          { id: 'overview', label: 'Funnel Overview', icon: TrendingUp },
          { id: 'rules', label: `Reward Rules (${rules.length})`, icon: Sliders },
          { id: 'attributions', label: `Referrals & Risk (${attributions.length})`, icon: Users },
          { id: 'rewards', label: `Rewards & Reversals (${rewards.length})`, icon: Coins },
          { id: 'codes', label: `Referral Codes (${codes.length})`, icon: Gift },
          { id: 'audit', label: 'Governance Audit Log', icon: History },
        ].map((t) => {
          const Icon = t.icon;
          const active = activeTab === t.id;
          return (
            <button
              key={t.id}
              type="button"
              onClick={() => setActiveTab(t.id as any)}
              className={`inline-flex items-center gap-1.5 rounded-xl px-3.5 py-2 text-xs font-bold transition ${
                active
                  ? 'bg-primary text-primary-foreground shadow-xs'
                  : 'bg-secondary/60 text-muted-foreground hover:bg-secondary hover:text-foreground'
              }`}
            >
              <Icon className="size-3.5" />
              <span>{t.label}</span>
            </button>
          );
        })}
      </div>

      {isLoading || !summary ? (
        <div className="rounded-2xl border bg-card p-10 text-center text-sm text-muted-foreground">
          Loading Referral Command Center…
        </div>
      ) : (
        <>
          {/* TAB 1: OVERVIEW */}
          {activeTab === 'overview' && (
            <div className="space-y-6">
              {/* Funnel & Financial Summary Grid */}
              <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-4">
                <div className="rounded-2xl border bg-card p-4 shadow-2xs">
                  <span className="text-[11px] font-bold uppercase text-muted-foreground">
                    Referral Codes &amp; Visits
                  </span>
                  <p className="mt-2 font-display text-2xl font-black text-foreground">
                    {summary.total_codes.toLocaleString()}
                  </p>
                  <p className="mt-1 text-xs text-muted-foreground">
                    {summary.total_visits.toLocaleString()} total link visits
                  </p>
                </div>

                <div className="rounded-2xl border bg-card p-4 shadow-2xs">
                  <span className="text-[11px] font-bold uppercase text-muted-foreground">
                    Registered Referrals
                  </span>
                  <p className="mt-2 font-display text-2xl font-black text-foreground">
                    {summary.registered_referrals.toLocaleString()}
                  </p>
                  <p className="mt-1 text-xs text-muted-foreground">
                    {summary.visit_to_register_rate}% visit-to-signup rate
                  </p>
                </div>

                <div className="rounded-2xl border bg-card p-4 shadow-2xs">
                  <span className="text-[11px] font-bold uppercase text-muted-foreground">
                    Profile Completed
                  </span>
                  <p className="mt-2 font-display text-2xl font-black text-foreground">
                    {summary.profile_completed_referrals.toLocaleString()}
                  </p>
                  <p className="mt-1 text-xs text-muted-foreground">Verified business profiles</p>
                </div>

                <div className="rounded-2xl border bg-card p-4 shadow-2xs">
                  <span className="text-[11px] font-bold uppercase text-muted-foreground">
                    6-Product Onboarding
                  </span>
                  <p className="mt-2 font-display text-2xl font-black text-foreground">
                    {summary.six_product_completions.toLocaleString()}
                  </p>
                  <p className="mt-1 text-xs text-muted-foreground">
                    Published 6+ active products
                  </p>
                </div>

                <div className="rounded-2xl border bg-card p-4 shadow-2xs">
                  <span className="text-[11px] font-bold uppercase text-muted-foreground">
                    Confirmed Paid Subscriptions
                  </span>
                  <p className="mt-2 font-display text-2xl font-black text-emerald-500">
                    {summary.confirmed_paid_subscriptions.toLocaleString()}
                  </p>
                  <p className="mt-1 text-xs text-muted-foreground">
                    {summary.register_to_subscribe_rate}% signup-to-paid conversion
                  </p>
                </div>

                <div className="rounded-2xl border bg-card p-4 shadow-2xs">
                  <span className="text-[11px] font-bold uppercase text-muted-foreground">
                    Total Referral Coins Credited
                  </span>
                  <p className="mt-2 font-display text-2xl font-black text-amber-500">
                    {summary.total_referral_coins_credited.toLocaleString()}
                  </p>
                  <p className="mt-1 text-xs text-muted-foreground">Settled into unified wallets</p>
                </div>

                <div className="rounded-2xl border bg-card p-4 shadow-2xs">
                  <span className="text-[11px] font-bold uppercase text-muted-foreground">
                    Pending / Held Rewards
                  </span>
                  <p className="mt-2 font-display text-2xl font-black text-foreground">
                    {summary.pending_rewards_count.toLocaleString()}
                  </p>
                  <p className="mt-1 text-xs text-muted-foreground">
                    {summary.pending_rewards_coins.toLocaleString()} Coins awaiting review
                  </p>
                </div>

                <div className="rounded-2xl border bg-card p-4 shadow-2xs">
                  <span className="text-[11px] font-bold uppercase text-muted-foreground">
                    Risk &amp; Reversals
                  </span>
                  <p className="mt-2 font-display text-2xl font-black text-foreground">
                    {summary.referrals_under_review.toLocaleString()} flagged
                  </p>
                  <p className="mt-1 text-xs text-muted-foreground">
                    {summary.reversed_rewards_count} reversed ({summary.reversed_rewards_coins.toLocaleString()} Coins)
                  </p>
                </div>
              </div>

              {/* Quick Status of Commercial Reward Rules */}
              <div className="rounded-2xl border bg-card p-5 shadow-2xs">
                <div className="flex flex-wrap items-center justify-between gap-2 mb-4">
                  <div>
                    <h2 className="font-display text-base font-extrabold text-foreground">
                      Active Commercial Reward Configuration
                    </h2>
                    <p className="text-xs text-muted-foreground">
                      Configure coin reward amounts, activation status, and review gates. Live amounts remain preserved across platform updates.
                    </p>
                  </div>
                  <Button size="sm" variant="outline" onClick={() => setActiveTab('rules')}>
                    <Sliders className="size-3.5 mr-1.5" />
                    Configure Rules
                  </Button>
                </div>

                <div className="grid gap-2.5 sm:grid-cols-2 lg:grid-cols-4">
                  {rules.map((r) => (
                    <div
                      key={r.id}
                      className={`rounded-xl border p-3.5 ${
                        r.is_enabled && r.reward_coins > 0
                          ? 'border-emerald-500/30 bg-emerald-500/5'
                          : 'border-border bg-secondary/20'
                      }`}
                    >
                      <div className="flex items-center justify-between gap-2">
                        <span className="text-[10px] font-bold uppercase tracking-wider text-muted-foreground">
                          {r.recipient_role === 'referrer' ? 'Referrer' : 'Referred User'}
                        </span>
                        <span
                          className={`rounded-full px-2 py-0.5 text-[10px] font-bold uppercase ${
                            r.is_enabled && r.reward_coins > 0
                              ? 'bg-emerald-500/15 text-emerald-600 dark:text-emerald-400'
                              : 'bg-muted text-muted-foreground'
                          }`}
                        >
                          {r.is_enabled ? 'Enabled' : 'Disabled'}
                        </span>
                      </div>
                      <p className="mt-1.5 text-xs font-bold text-foreground">
                        {formatMilestoneLabel(r.milestone_key)}
                      </p>
                      <p className="mt-1 font-mono text-base font-black text-amber-500">
                        {r.reward_coins.toLocaleString()} Coins
                      </p>
                    </div>
                  ))}
                </div>
              </div>
            </div>
          )}

          {/* TAB 2: REWARD RULES CONFIGURATION */}
          {activeTab === 'rules' && (
            <div className="rounded-2xl border bg-card p-5 shadow-2xs space-y-4">
              <div>
                <h2 className="font-display text-lg font-extrabold text-foreground">
                  Milestone Reward Rules &amp; Thresholds
                </h2>
                <p className="text-xs text-muted-foreground">
                  Independently configure coin rewards for the referrer and the referred user across all four milestones. Historical rewards retain their rule version snapshot when earned.
                </p>
              </div>

              <div className="overflow-x-auto">
                <table className="w-full text-left text-xs">
                  <thead>
                    <tr className="border-b text-[11px] font-bold uppercase tracking-wider text-muted-foreground">
                      <th className="pb-3 pr-4">Milestone &amp; Rule</th>
                      <th className="pb-3 px-3">Recipient</th>
                      <th className="pb-3 px-3">Coin Amount</th>
                      <th className="pb-3 px-3">Status</th>
                      <th className="pb-3 px-3">Conditions</th>
                      <th className="pb-3 px-3">Version</th>
                      <th className="pb-3 pl-3 text-right">Action</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y">
                    {rules.map((r) => (
                      <tr key={r.id} className="hover:bg-secondary/20">
                        <td className="py-3.5 pr-4">
                          <div className="font-bold text-foreground">{r.name}</div>
                          <div className="text-[11px] text-muted-foreground">{r.description}</div>
                          <div className="mt-0.5 font-mono text-[10px] text-muted-foreground">
                            Key: {r.rule_key}
                          </div>
                        </td>
                        <td className="py-3.5 px-3 capitalize font-semibold">
                          {r.recipient_role.replace('_', ' ')}
                        </td>
                        <td className="py-3.5 px-3 font-mono text-sm font-black text-amber-500">
                          {r.reward_coins.toLocaleString()} Coins
                        </td>
                        <td className="py-3.5 px-3">
                          <span
                            className={`inline-flex rounded-full px-2.5 py-0.5 text-[10px] font-bold uppercase ${
                              r.is_enabled
                                ? 'bg-emerald-500/15 text-emerald-600 dark:text-emerald-400'
                                : 'bg-secondary text-muted-foreground'
                            }`}
                          >
                            {r.is_enabled ? 'Enabled' : 'Disabled'}
                          </span>
                        </td>
                        <td className="py-3.5 px-3 text-[11px] text-muted-foreground">
                          {r.milestone_key === 'onboarding_6_products' && (
                            <div>Threshold: {r.product_threshold} active products</div>
                          )}
                          {r.milestone_key === 'subscription_confirmed' && (
                            <div>
                              Min Plan: ₦{Number(r.min_subscription_amount || 0).toLocaleString()} · First Paid Only
                            </div>
                          )}
                          <div>
                            {r.requires_manual_review ? 'Manual Approval Required' : 'Auto-settle if low risk'}
                          </div>
                        </td>
                        <td className="py-3.5 px-3 font-mono text-[11px]">v{r.config_version}</td>
                        <td className="py-3.5 pl-3 text-right">
                          <Button
                            type="button"
                            size="sm"
                            variant="outline"
                            onClick={() => openEditRule(r)}
                          >
                            <Edit2 className="size-3.5 mr-1" />
                            Configure
                          </Button>
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </div>
          )}

          {/* TAB 3: ATTRIBUTIONS & FRAUD RISK REVIEW */}
          {activeTab === 'attributions' && (
            <div className="rounded-2xl border bg-card p-5 shadow-2xs space-y-4">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div>
                  <h2 className="font-display text-lg font-extrabold text-foreground">
                    Referral Attributions &amp; Fraud Review
                  </h2>
                  <p className="text-xs text-muted-foreground">
                    Inspect referrer-to-referred relationships, milestone completion, and automated risk classifications.
                  </p>
                </div>

                <div className="flex flex-wrap items-center gap-2">
                  <div className="relative">
                    <Search className="size-3.5 absolute left-3 top-1/2 -translate-y-1/2 text-muted-foreground" />
                    <Input
                      value={search}
                      onChange={(e) => setSearch(e.target.value)}
                      placeholder="Search code, referrer, referred…"
                      className="h-9 pl-8 w-56 text-xs"
                    />
                  </div>
                  <select
                    value={riskFilter}
                    onChange={(e) => setRiskFilter(e.target.value)}
                    className="h-9 rounded-md border bg-background px-3 text-xs font-semibold"
                    aria-label="Filter by risk classification"
                  >
                    <option value="all">All Risk Levels</option>
                    <option value="normal">Normal</option>
                    <option value="low_risk">Low Risk</option>
                    <option value="needs_review">Needs Review</option>
                    <option value="high_risk">High Risk</option>
                    <option value="confirmed_fraud">Confirmed Fraud</option>
                  </select>
                </div>
              </div>

              {attributions.length === 0 ? (
                <div className="rounded-xl border border-dashed py-10 text-center text-xs text-muted-foreground">
                  No referral attributions match the current filter.
                </div>
              ) : (
                <div className="overflow-x-auto">
                  <table className="w-full text-left text-xs">
                    <thead>
                      <tr className="border-b text-[11px] font-bold uppercase tracking-wider text-muted-foreground">
                        <th className="pb-3 pr-3">Referred User</th>
                        <th className="pb-3 px-3">Referrer &amp; Code</th>
                        <th className="pb-3 px-3">Milestones</th>
                        <th className="pb-3 px-3">Risk Status</th>
                        <th className="pb-3 px-3">Coins Credited</th>
                        <th className="pb-3 pl-3 text-right">Review</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y">
                      {attributions.map((at) => (
                        <tr key={at.id} className="hover:bg-secondary/20">
                          <td className="py-3.5 pr-3">
                            <div className="font-bold text-foreground">{at.referred_display_name}</div>
                            <div className="text-[10px] text-muted-foreground">
                              Joined {new Date(at.registered_at).toLocaleDateString()} · via {at.attribution_method}
                            </div>
                          </td>
                          <td className="py-3.5 px-3">
                            <div className="font-semibold text-foreground">{at.referrer_display_name}</div>
                            <span className="font-mono text-[11px] text-primary font-bold">
                              {at.referral_code_used}
                            </span>
                          </td>
                          <td className="py-3.5 px-3">
                            <div className="flex flex-wrap gap-1">
                              <span className="rounded bg-emerald-500/15 px-1.5 py-0.5 text-[10px] font-bold text-emerald-600">
                                Reg
                              </span>
                              <span
                                className={`rounded px-1.5 py-0.5 text-[10px] font-bold ${
                                  at.profile_completed
                                    ? 'bg-emerald-500/15 text-emerald-600'
                                    : 'bg-secondary text-muted-foreground'
                                }`}
                              >
                                Profile
                              </span>
                              <span
                                className={`rounded px-1.5 py-0.5 text-[10px] font-bold ${
                                  at.six_products_completed
                                    ? 'bg-emerald-500/15 text-emerald-600'
                                    : 'bg-secondary text-muted-foreground'
                                }`}
                              >
                                Products ({at.product_progress}/6)
                              </span>
                              <span
                                className={`rounded px-1.5 py-0.5 text-[10px] font-bold ${
                                  at.subscription_confirmed
                                    ? 'bg-emerald-500/15 text-emerald-600'
                                    : 'bg-secondary text-muted-foreground'
                                }`}
                              >
                                Subscribed
                              </span>
                            </div>
                          </td>
                          <td className="py-3.5 px-3">
                            <span
                              className={`inline-flex rounded-full border px-2 py-0.5 text-[10px] font-bold uppercase ${riskBadgeClass(
                                at.risk_classification
                              )}`}
                            >
                              {at.risk_classification.replace('_', ' ')} ({at.risk_score})
                            </span>
                            {Array.isArray(at.risk_reasons) && at.risk_reasons.length > 0 && (
                              <div className="mt-1 text-[10px] text-amber-600 dark:text-amber-400">
                                Signals: {at.risk_reasons.join(', ')}
                              </div>
                            )}
                          </td>
                          <td className="py-3.5 px-3 font-mono font-bold text-amber-500">
                            {at.total_coins_credited.toLocaleString()} Coins
                          </td>
                          <td className="py-3.5 pl-3 text-right">
                            <Button
                              type="button"
                              size="sm"
                              variant="outline"
                              onClick={() => {
                                setReviewingAttr(at);
                                setAttrRiskInput(at.risk_classification);
                                setAttrSuspendCodeInput(false);
                                setAttrReasonInput(at.review_note || '');
                              }}
                            >
                              Review Risk
                            </Button>
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
            </div>
          )}

          {/* TAB 4: REWARDS & REVERSALS */}
          {activeTab === 'rewards' && (
            <div className="rounded-2xl border bg-card p-5 shadow-2xs space-y-4">
              <div>
                <h2 className="font-display text-lg font-extrabold text-foreground">
                  Referral Rewards, Pending Approvals &amp; Reversals
                </h2>
                <p className="text-xs text-muted-foreground">
                  Approve or reject rewards held for review, or execute an authorized compensating reversal for fraudulent rewards.
                </p>
              </div>

              {rewards.length === 0 ? (
                <div className="rounded-xl border border-dashed py-10 text-center text-xs text-muted-foreground">
                  No referral rewards have been generated yet.
                </div>
              ) : (
                <div className="overflow-x-auto">
                  <table className="w-full text-left text-xs">
                    <thead>
                      <tr className="border-b text-[11px] font-bold uppercase tracking-wider text-muted-foreground">
                        <th className="pb-3 pr-3">Date</th>
                        <th className="pb-3 px-3">Recipient</th>
                        <th className="pb-3 px-3">Milestone &amp; Rule</th>
                        <th className="pb-3 px-3">Coins</th>
                        <th className="pb-3 px-3">Status</th>
                        <th className="pb-3 px-3">Ledger / Reversal</th>
                        <th className="pb-3 pl-3 text-right">Actions</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y">
                      {rewards.map((rw) => (
                        <tr key={rw.id} className="hover:bg-secondary/20">
                          <td className="py-3.5 pr-3 text-muted-foreground whitespace-nowrap">
                            {new Date(rw.created_at).toLocaleString()}
                          </td>
                          <td className="py-3.5 px-3">
                            <div className="font-bold text-foreground">{rw.recipient_display_name}</div>
                            <span className="text-[10px] text-muted-foreground capitalize">
                              {rw.recipient_role.replace('_', ' ')} (from {rw.referred_display_name})
                            </span>
                          </td>
                          <td className="py-3.5 px-3">
                            <div className="font-semibold text-foreground">
                              {formatMilestoneLabel(rw.milestone_key)}
                            </div>
                            <span className="font-mono text-[10px] text-muted-foreground">
                              {rw.rule_key_snapshot} (v{rw.rule_version_snapshot})
                            </span>
                          </td>
                          <td className="py-3.5 px-3 font-mono font-bold text-amber-500">
                            {rw.coin_amount.toLocaleString()}
                          </td>
                          <td className="py-3.5 px-3">
                            <span
                              className={`inline-flex rounded-full px-2 py-0.5 text-[10px] font-bold uppercase ${
                                rw.status === 'credited'
                                  ? 'bg-emerald-500/15 text-emerald-600'
                                  : rw.status === 'reversed' || rw.status === 'rejected'
                                  ? 'bg-destructive/15 text-destructive'
                                  : 'bg-amber-500/15 text-amber-600'
                              }`}
                            >
                              {rw.status.replace('_', ' ')}
                            </span>
                            {rw.reversal_reason && (
                              <div className="mt-0.5 text-[10px] text-destructive">
                                Reversed: {rw.reversal_reason}
                              </div>
                            )}
                          </td>
                          <td className="py-3.5 px-3 font-mono text-[10px] text-muted-foreground">
                            {rw.wallet_transaction_id ? (
                              <div>Credit: {rw.wallet_transaction_id.slice(0, 8)}…</div>
                            ) : (
                              '—'
                            )}
                            {rw.reversal_transaction_id && (
                              <div className="text-destructive">
                                Rev: {rw.reversal_transaction_id.slice(0, 8)}…
                              </div>
                            )}
                          </td>
                          <td className="py-3.5 pl-3 text-right space-x-1.5 whitespace-nowrap">
                            {(rw.status === 'under_review' || rw.status === 'pending' || rw.status === 'failed') && (
                              <>
                                <Button
                                  type="button"
                                  size="sm"
                                  variant="outline"
                                  onClick={() => {
                                    setSelectedReward(rw);
                                    setRewardActionMode('approve');
                                    setRewardReasonInput('Verified milestone and approved reward');
                                  }}
                                >
                                  Approve
                                </Button>
                                <Button
                                  type="button"
                                  size="sm"
                                  variant="outline"
                                  onClick={() => {
                                    setSelectedReward(rw);
                                    setRewardActionMode('reject');
                                    setRewardReasonInput('');
                                  }}
                                >
                                  Reject
                                </Button>
                              </>
                            )}
                            {rw.status === 'credited' && (
                              <Button
                                type="button"
                                size="sm"
                                variant="outline"
                                className="border-destructive/40 text-destructive hover:bg-destructive/10"
                                onClick={() => {
                                  setSelectedReward(rw);
                                  setRewardActionMode('reverse');
                                  setRewardReasonInput('');
                                }}
                              >
                                <RotateCcw className="size-3.5 mr-1" />
                                Reverse
                              </Button>
                            )}
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
            </div>
          )}

          {/* TAB 5: REFERRAL CODES DIRECTORY */}
          {activeTab === 'codes' && (
            <div className="rounded-2xl border bg-card p-5 shadow-2xs space-y-4">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div>
                  <h2 className="font-display text-lg font-extrabold text-foreground">
                    Referral Codes Directory
                  </h2>
                  <p className="text-xs text-muted-foreground">
                    Search user referral identities, inspect visit and signup counts, and suspend or reactivate codes.
                  </p>
                </div>
                <div className="relative">
                  <Search className="size-3.5 absolute left-3 top-1/2 -translate-y-1/2 text-muted-foreground" />
                  <Input
                    value={search}
                    onChange={(e) => setSearch(e.target.value)}
                    placeholder="Search code or owner…"
                    className="h-9 pl-8 w-56 text-xs"
                  />
                </div>
              </div>

              <div className="overflow-x-auto">
                <table className="w-full text-left text-xs">
                  <thead>
                    <tr className="border-b text-[11px] font-bold uppercase tracking-wider text-muted-foreground">
                      <th className="pb-3 pr-4">Code</th>
                      <th className="pb-3 px-3">Owner</th>
                      <th className="pb-3 px-3">Visits</th>
                      <th className="pb-3 px-3">Registered Referrals</th>
                      <th className="pb-3 px-3">Status</th>
                      <th className="pb-3 pl-3 text-right">Action</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y">
                    {codes.map((cd) => (
                      <tr key={cd.id} className="hover:bg-secondary/20">
                        <td className="py-3 pr-4 font-mono font-bold text-primary">{cd.code}</td>
                        <td className="py-3 px-3 font-semibold text-foreground">{cd.owner_display_name}</td>
                        <td className="py-3 px-3 font-mono">{cd.visit_count.toLocaleString()}</td>
                        <td className="py-3 px-3 font-mono font-bold">{cd.total_attributions}</td>
                        <td className="py-3 px-3">
                          <span
                            className={`inline-flex rounded-full px-2 py-0.5 text-[10px] font-bold uppercase ${
                              cd.status === 'active'
                                ? 'bg-emerald-500/15 text-emerald-600'
                                : 'bg-destructive/15 text-destructive'
                            }`}
                          >
                            {cd.status}
                          </span>
                          {cd.suspension_reason && (
                            <div className="mt-0.5 text-[10px] text-destructive">{cd.suspension_reason}</div>
                          )}
                        </td>
                        <td className="py-3 pl-3 text-right">
                          <Button
                            type="button"
                            size="sm"
                            variant="outline"
                            onClick={() => void handleToggleCodeStatus(cd.id, cd.status)}
                          >
                            {cd.status === 'active' ? 'Suspend' : 'Reactivate'}
                          </Button>
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </div>
          )}

          {/* TAB 6: AUDIT LOG */}
          {activeTab === 'audit' && (
            <div className="rounded-2xl border bg-card p-5 shadow-2xs space-y-4">
              <div>
                <h2 className="font-display text-lg font-extrabold text-foreground">
                  Referral Governance Audit Trail
                </h2>
                <p className="text-xs text-muted-foreground">
                  Immutable log of all administrative rule updates, risk reviews, and reward reversals.
                </p>
              </div>

              {auditLogs.length === 0 ? (
                <div className="rounded-xl border border-dashed py-10 text-center text-xs text-muted-foreground">
                  No administrative referral actions recorded yet.
                </div>
              ) : (
                <div className="overflow-x-auto">
                  <table className="w-full text-left text-xs">
                    <thead>
                      <tr className="border-b text-[11px] font-bold uppercase tracking-wider text-muted-foreground">
                        <th className="pb-3 pr-4">Timestamp</th>
                        <th className="pb-3 px-3">Action</th>
                        <th className="pb-3 px-3">Target</th>
                        <th className="pb-3 px-3">Administrator</th>
                        <th className="pb-3 pl-3">Reason</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y">
                      {auditLogs.map((al) => (
                        <tr key={al.id} className="hover:bg-secondary/20">
                          <td className="py-3 pr-4 text-muted-foreground whitespace-nowrap">
                            {new Date(al.created_at).toLocaleString()}
                          </td>
                          <td className="py-3 px-3 font-mono font-bold text-foreground">{al.action}</td>
                          <td className="py-3 px-3 font-mono text-[11px] text-muted-foreground">
                            {al.target_type}: {al.target_id}
                          </td>
                          <td className="py-3 px-3 font-semibold">{al.actor_name}</td>
                          <td className="py-3 pl-3 text-muted-foreground">{al.reason}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
            </div>
          )}
        </>
      )}

      {/* MODAL 1: EDIT REWARD RULE */}
      {editingRule && (
        <div
          className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4"
          role="dialog"
          aria-modal="true"
          aria-label="Configure Referral Reward Rule"
        >
          <div className="w-full max-w-lg rounded-2xl border bg-card p-6 shadow-xl space-y-4">
            <div className="flex items-start justify-between">
              <div>
                <h3 className="font-display text-lg font-extrabold text-foreground">
                  Configure Reward Rule
                </h3>
                <p className="text-xs text-muted-foreground">{editingRule.name}</p>
              </div>
              <Button variant="ghost" size="icon" onClick={() => setEditingRule(null)}>
                <X className="size-4" />
              </Button>
            </div>

            <div className="grid gap-4 sm:grid-cols-2">
              <div>
                <Label htmlFor="rule-coins">Reward Amount (Zitro Coins)</Label>
                <Input
                  id="rule-coins"
                  type="number"
                  min={0}
                  value={ruleCoinsInput}
                  onChange={(e) => setRuleCoinsInput(e.target.value)}
                  className="font-mono"
                />
              </div>

              <div className="flex flex-col justify-end">
                <label className="flex items-center gap-2.5 rounded-xl border p-3 text-xs font-bold cursor-pointer">
                  <input
                    type="checkbox"
                    checked={ruleEnabledInput}
                    onChange={(e) => setRuleEnabledInput(e.target.checked)}
                    className="size-4"
                  />
                  <span>Enable this reward rule</span>
                </label>
              </div>
            </div>

            {editingRule.milestone_key === 'onboarding_6_products' && (
              <div>
                <Label htmlFor="rule-threshold">
                  Qualifying Active Products Threshold (Max Free Plan Allowance: 6)
                </Label>
                <Input
                  id="rule-threshold"
                  type="number"
                  min={1}
                  max={6}
                  value={ruleThresholdInput}
                  onChange={(e) => setRuleThresholdInput(e.target.value)}
                  className="font-mono"
                />
              </div>
            )}

            {editingRule.milestone_key === 'subscription_confirmed' && (
              <div>
                <Label htmlFor="rule-min-sub">Minimum Paid Plan Monthly Amount (NGN)</Label>
                <Input
                  id="rule-min-sub"
                  type="number"
                  min={0}
                  value={ruleMinSubInput}
                  onChange={(e) => setRuleMinSubInput(e.target.value)}
                  className="font-mono"
                />
              </div>
            )}

            <div className="grid gap-2 sm:grid-cols-2">
              <label className="flex items-center gap-2 rounded-lg border p-2.5 text-xs font-medium cursor-pointer">
                <input
                  type="checkbox"
                  checked={ruleManualReviewInput}
                  onChange={(e) => setRuleManualReviewInput(e.target.checked)}
                />
                <span>Require manual admin approval</span>
              </label>
              <label className="flex items-center gap-2 rounded-lg border p-2.5 text-xs font-medium cursor-pointer">
                <input
                  type="checkbox"
                  checked={ruleAutoHoldInput}
                  onChange={(e) => setRuleAutoHoldInput(e.target.checked)}
                />
                <span>Auto-hold on fraud risk flags</span>
              </label>
            </div>

            <div>
              <Label htmlFor="rule-notes">Administrative Notes (Optional)</Label>
              <Input
                id="rule-notes"
                value={ruleNotesInput}
                onChange={(e) => setRuleNotesInput(e.target.value)}
                placeholder="Commercial campaign notes…"
              />
            </div>

            <div>
              <Label htmlFor="rule-reason">Audit Reason (Required)</Label>
              <Input
                id="rule-reason"
                required
                value={ruleReasonInput}
                onChange={(e) => setRuleReasonInput(e.target.value)}
                placeholder="e.g. Activated Q4 merchant onboarding reward"
              />
            </div>

            <div className="flex justify-end gap-2 pt-2">
              <Button variant="outline" onClick={() => setEditingRule(null)}>
                Cancel
              </Button>
              <Button onClick={() => void handleSaveRule()} disabled={savingRule}>
                <Save className="size-4 mr-1.5" />
                {savingRule ? 'Saving…' : 'Save Configuration'}
              </Button>
            </div>
          </div>
        </div>
      )}

      {/* MODAL 2: ATTRIBUTION RISK REVIEW */}
      {reviewingAttr && (
        <div
          className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4"
          role="dialog"
          aria-modal="true"
          aria-label="Review Referral Risk"
        >
          <div className="w-full max-w-md rounded-2xl border bg-card p-6 shadow-xl space-y-4">
            <div className="flex items-start justify-between">
              <div>
                <h3 className="font-display text-lg font-extrabold text-foreground">
                  Review Referral Risk Classification
                </h3>
                <p className="text-xs text-muted-foreground">
                  Referred: {reviewingAttr.referred_display_name} · Code: {reviewingAttr.referral_code_used}
                </p>
              </div>
              <Button variant="ghost" size="icon" onClick={() => setReviewingAttr(null)}>
                <X className="size-4" />
              </Button>
            </div>

            <div>
              <Label htmlFor="attr-risk-select">Risk Classification</Label>
              <select
                id="attr-risk-select"
                value={attrRiskInput}
                onChange={(e) => setAttrRiskInput(e.target.value as ReferralRiskClassification)}
                className="mt-1 h-10 w-full rounded-md border bg-background px-3 text-sm font-semibold"
              >
                <option value="normal">Normal</option>
                <option value="low_risk">Low Risk</option>
                <option value="needs_review">Needs Review</option>
                <option value="high_risk">High Risk</option>
                <option value="confirmed_fraud">Confirmed Fraud (Rejects Pending Rewards)</option>
              </select>
            </div>

            <label className="flex items-center gap-2.5 rounded-xl border border-destructive/30 bg-destructive/5 p-3 text-xs font-semibold text-destructive cursor-pointer">
              <input
                type="checkbox"
                checked={attrSuspendCodeInput}
                onChange={(e) => setAttrSuspendCodeInput(e.target.checked)}
              />
              <span>Also suspend referrer code ({reviewingAttr.referral_code_used})</span>
            </label>

            <div>
              <Label htmlFor="attr-review-reason">Review Note / Audit Reason (Required)</Label>
              <Input
                id="attr-review-reason"
                value={attrReasonInput}
                onChange={(e) => setAttrReasonInput(e.target.value)}
                placeholder="Explain risk decision…"
              />
            </div>

            <div className="flex justify-end gap-2 pt-2">
              <Button variant="outline" onClick={() => setReviewingAttr(null)}>
                Cancel
              </Button>
              <Button onClick={() => void handleSaveAttrRisk()} disabled={savingAttrRisk}>
                {savingAttrRisk ? 'Updating…' : 'Update Risk Status'}
              </Button>
            </div>
          </div>
        </div>
      )}

      {/* MODAL 3: REWARD APPROVAL / REJECTION / REVERSAL */}
      {selectedReward && (
        <div
          className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4"
          role="dialog"
          aria-modal="true"
          aria-label="Process Referral Reward"
        >
          <div className="w-full max-w-md rounded-2xl border bg-card p-6 shadow-xl space-y-4">
            <div className="flex items-start justify-between">
              <div>
                <h3 className="font-display text-lg font-extrabold text-foreground capitalize">
                  {rewardActionMode} Referral Reward
                </h3>
                <p className="text-xs text-muted-foreground">
                  Recipient: {selectedReward.recipient_display_name} ·{' '}
                  {selectedReward.coin_amount.toLocaleString()} Coins
                </p>
              </div>
              <Button variant="ghost" size="icon" onClick={() => setSelectedReward(null)}>
                <X className="size-4" />
              </Button>
            </div>

            {rewardActionMode === 'reverse' && (
              <div className="rounded-xl border border-destructive/30 bg-destructive/10 p-3 text-xs text-destructive">
                Reversing this reward will post a compensating debit transaction of{' '}
                <strong>{selectedReward.coin_amount.toLocaleString()} Coins</strong> against the recipient&apos;s unified wallet while preserving the original ledger entry.
              </div>
            )}

            <div>
              <Label htmlFor="reward-action-reason">Audit Reason (Required, min 5 chars)</Label>
              <Input
                id="reward-action-reason"
                value={rewardReasonInput}
                onChange={(e) => setRewardReasonInput(e.target.value)}
                placeholder="Provide clear audit reason…"
              />
            </div>

            <div className="flex justify-end gap-2 pt-2">
              <Button variant="outline" onClick={() => setSelectedReward(null)}>
                Cancel
              </Button>
              <Button
                variant={rewardActionMode === 'reverse' || rewardActionMode === 'reject' ? 'destructive' : 'default'}
                onClick={() => void handleExecuteRewardAction()}
                disabled={processingReward}
              >
                {processingReward ? 'Processing…' : `Confirm ${rewardActionMode}`}
              </Button>
            </div>
          </div>
        </div>
      )}
    </main>
  );
}
