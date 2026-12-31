import { useEffect, useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  AlertTriangle,
  ArrowLeft,
  CalendarClock,
  CheckCircle2,
  Clock,
  Coins,
  Copy,
  ExternalLink,
  Flag,
  History,
  Lock,
  MessageCircle,
  MessageSquarePlus,
  Phone,
  ShieldAlert,
  Sparkles,
  Store,
  X,
  XCircle,
} from 'lucide-react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Textarea } from '@/components/ui/textarea';
import {
  ATTENTION_META,
  CS_ESCALATION_CATEGORIES,
  CS_FEEDBACK_CATEGORIES,
  CS_TEMPLATES,
  INTERACTION_CHANNEL_OPTIONS,
  INTERACTION_OUTCOME_OPTIONS,
  LIFECYCLE_STAGE_META,
  completeCsFollowUp,
  fetchCsCustomerDossier,
  formatAttentionTiming,
  friendlyCsError,
  logCsContactLaunch,
  markCsProfileOpened,
  raiseCsEscalation,
  recordCsInteraction,
  telUrl,
  updateCsSupportCase,
  whatsappChatUrl,
  type InteractionChannel,
  type InteractionOutcome,
} from '@/lib/customer-service';

interface CsCustomerProfileDrawerProps {
  targetUserId: string | null;
  csDisplayName?: string | null;
  onClose: () => void;
  onMutated: () => void;
}

export function CsCustomerProfileDrawer({
  targetUserId,
  csDisplayName,
  onClose,
  onMutated,
}: CsCustomerProfileDrawerProps) {
  const qc = useQueryClient();

  const [entryType, setEntryType] = useState<
    'customer_interaction' | 'customer_feedback' | 'internal_observation'
  >('customer_interaction');
  const [channel, setChannel] = useState<InteractionChannel>('whatsapp_chat');
  const [outcome, setOutcome] = useState<Exclude<InteractionOutcome, 'attempted' | 'logged'>>('reached');
  const [summary, setSummary] = useState('');
  const [includeFeedback, setIncludeFeedback] = useState(false);
  const [feedbackCategory, setFeedbackCategory] = useState('hesitation_reason');
  const [feedbackText, setFeedbackText] = useState('');
  const [followUpAt, setFollowUpAt] = useState('');
  const [followUpReason, setFollowUpReason] = useState('');
  const [optOut, setOptOut] = useState(false);
  const [correctsEntryId, setCorrectsEntryId] = useState<string | null>(null);

  const [escOpen, setEscOpen] = useState(false);
  const [escCategory, setEscCategory] = useState('technical_issue');
  const [escPriority, setEscPriority] = useState<'low' | 'medium' | 'high' | 'critical'>('medium');
  const [escTitle, setEscTitle] = useState('');
  const [escDesc, setEscDesc] = useState('');
  const [escTxRef, setEscTxRef] = useState('');

  const { data: dossier, isLoading, error, refetch } = useQuery({
    queryKey: ['cs-customer-dossier', targetUserId],
    enabled: Boolean(targetUserId),
    queryFn: () => fetchCsCustomerDossier(targetUserId!),
  });

  useEffect(() => {
    if (!targetUserId) return;
    markCsProfileOpened(targetUserId)
      .then(() => {
        qc.invalidateQueries({ queryKey: ['cs-workspace-summary'] });
        qc.invalidateQueries({ queryKey: ['cs-stage-directory'] });
      })
      .catch(() => {
        // Silent if access error is handled by main query
      });
  }, [targetUserId, qc]);

  const recordMutation = useMutation({
    mutationFn: async () => {
      if (!targetUserId) throw new Error('No customer selected');
      const isoFollowUp = followUpAt ? new Date(followUpAt).toISOString() : null;
      return recordCsInteraction({
        targetUserId,
        entryType,
        channel: entryType === 'internal_observation' ? null : channel,
        outcome: entryType === 'customer_interaction' ? outcome : null,
        summary,
        feedbackCategory:
          entryType === 'customer_feedback' || includeFeedback ? feedbackCategory : null,
        feedbackText:
          entryType === 'customer_feedback'
            ? summary
            : includeFeedback
              ? feedbackText
              : null,
        nextFollowUpAt: isoFollowUp,
        followUpReason: followUpReason || null,
        optOut,
        correctsEntryId,
        resetAttention: entryType !== 'internal_observation',
      });
    },
    onSuccess: () => {
      toast.success(
        correctsEntryId
          ? 'Correction addendum appended cleanly.'
          : 'Record saved to permanent customer timeline.',
      );
      setSummary('');
      setFeedbackText('');
      setIncludeFeedback(false);
      setFollowUpAt('');
      setFollowUpReason('');
      setOptOut(false);
      setCorrectsEntryId(null);
      refetch();
      onMutated();
    },
    onError: (err) => toast.error(friendlyCsError(err)),
  });

  const escalationMutation = useMutation({
    mutationFn: () =>
      raiseCsEscalation({
        targetUserId: targetUserId!,
        category: escCategory,
        priority: escPriority,
        title: escTitle,
        description: escDesc,
        transactionRef: escTxRef || null,
      }),
    onSuccess: (caseNumber) => {
      toast.success(`Escalation ${caseNumber} submitted.`);
      setEscOpen(false);
      setEscTitle('');
      setEscDesc('');
      setEscTxRef('');
      refetch();
      onMutated();
    },
    onError: (err) => toast.error(friendlyCsError(err)),
  });

  const completeFollowUpMutation = useMutation({
    mutationFn: ({ id, result }: { id: string; result: string }) =>
      completeCsFollowUp(id, result),
    onSuccess: () => {
      toast.success('Follow-up marked complete.');
      refetch();
      onMutated();
    },
    onError: (err) => toast.error(friendlyCsError(err)),
  });

  const supportCaseMutation = useMutation({
    mutationFn: ({ caseId, status, note }: { caseId: string; status: string; note?: string }) =>
      updateCsSupportCase(caseId, status, note),
    onSuccess: () => {
      toast.success('Support ticket updated.');
      refetch();
      onMutated();
    },
    onError: (err) => toast.error(friendlyCsError(err)),
  });

  const id = dossier?.identity;
  const sit = dossier?.situation;
  const metrics = dossier?.progress?.metrics ?? {};
  const stageMeta = sit
    ? LIFECYCLE_STAGE_META[sit.lifecycle_stage] ?? LIFECYCLE_STAGE_META.business_setup
    : LIFECYCLE_STAGE_META.business_setup;
  const attMeta = sit
    ? ATTENTION_META[sit.attention_state] ?? ATTENTION_META.on_track
    : ATTENTION_META.on_track;

  const template = sit
    ? CS_TEMPLATES[sit.lifecycle_stage] ?? CS_TEMPLATES.business_setup
    : CS_TEMPLATES.business_setup;
  const suggestedScript = id
    ? template.buildMessage(
        {
          display_name: id.display_name || 'Merchant',
          store_name: id.store_name,
          sleeping_count: Number(metrics.sleeping_count ?? 0),
          active_count: Number(metrics.active_count ?? 0),
          outstanding_requirements: sit?.outstanding_requirements ?? [],
          wallet_spendable: Number(metrics.wallet_spendable ?? 0),
        },
        csDisplayName || 'Customer Service',
      )
    : '';

  const activeAuth = id?.my_active_authorisation ?? null;
  const isDoNotTouch = Boolean(id?.is_protected);
  const canRecordAuthorisedOutreach = Boolean(
    !id?.customer_opted_out &&
      (!isDoNotTouch || (activeAuth && (activeAuth.status === 'active' || activeAuth.status === 'launched'))),
  );
  const canLaunchChannel = (ch: 'whatsapp_chat' | 'phone_call') => {
    if (id?.customer_opted_out) return false;
    if (!isDoNotTouch) return true;
    return Boolean(activeAuth && activeAuth.status === 'active' && activeAuth.allowed_channels.includes(ch));
  };

  useEffect(() => {
    if (!id) return;
    if (!canRecordAuthorisedOutreach) {
      setEntryType('internal_observation');
    } else if (
      isDoNotTouch &&
      activeAuth &&
      activeAuth.allowed_channels.length > 0 &&
      !activeAuth.allowed_channels.includes(channel)
    ) {
      setChannel(activeAuth.allowed_channels[0]);
    }
  }, [id?.user_id, id?.is_protected, id?.customer_opted_out, activeAuth?.id, activeAuth?.status]);

  // Keep every hook above this guard. Returning before the protection effect
  // runs on the initial null target caused a hook-order exception when a card
  // was selected, which bubbled to the root "This page didn't load" boundary.
  if (!targetUserId) return null;

  const phone = id?.phone || id?.whatsapp_e164 || id?.call_phone_e164;
  const waUrl = whatsappChatUrl(phone, suggestedScript);
  const dialUrl = telUrl(phone);

  const launchContact = async (
    ch: 'whatsapp_chat' | 'whatsapp_call' | 'phone_call',
    href: string | null,
  ) => {
    if (!href) {
      toast.error('No valid phone number available.');
      return;
    }
    if (id?.customer_opted_out) {
      toast.error('Outreach blocked: Customer opted out (Do Not Contact).');
      return;
    }
    if (isDoNotTouch && (!activeAuth || activeAuth.status !== 'active' || !activeAuth.allowed_channels.includes(ch))) {
      toast.error('Outreach blocked: Do Not Touch requires active Founder Contact Authorisation for this channel.');
      return;
    }
    try {
      await logCsContactLaunch(targetUserId, ch);
      refetch();
      onMutated();
    } catch (e) {
      toast.error(friendlyCsError(e));
      return;
    }
    window.open(href, '_blank', 'noopener,noreferrer');
  };

  return (
    <div
      className="fixed inset-0 z-50 flex justify-end bg-black/70 backdrop-blur-xs"
      role="dialog"
      aria-modal="true"
      aria-label="Customer Lifecycle Profile"
    >
      <div className="flex h-full w-full flex-col bg-background shadow-2xl sm:max-w-2xl sm:border-l sm:border-border">
        {/* Top Sticky Header */}
        <header className="flex items-center justify-between gap-2 border-b border-border bg-card px-4 py-3">
          <div className="flex min-w-0 items-center gap-2.5">
            <Button variant="ghost" size="icon" onClick={onClose} aria-label="Close drawer">
              <ArrowLeft className="size-4 sm:hidden" />
              <X className="hidden size-4 sm:inline" />
            </Button>
            <div className="min-w-0">
              <h2 className="truncate text-sm font-extrabold text-foreground">
                {id?.store_name || id?.display_name || 'Loading Profile…'}
              </h2>
              {sit && (
                <div className="mt-0.5 flex flex-wrap items-center gap-1.5 text-[11px]">
                  <span className={`rounded-full border px-2 py-0.5 font-semibold ${stageMeta.badgeClass}`}>
                    {sit.stage_label}
                  </span>
                  <span className={`rounded-full border px-2 py-0.5 font-semibold ${attMeta.badgeClass}`}>
                    {attMeta.label} • {formatAttentionTiming(sit.attention_state, sit.attention_due_at)}
                  </span>
                </div>
              )}
            </div>
          </div>

          <div className="flex shrink-0 items-center gap-1.5">
            {isDoNotTouch && !canLaunchChannel('whatsapp_chat') && !canLaunchChannel('phone_call') && (
              <span className="inline-flex items-center gap-1 rounded-full border border-rose-500/40 bg-rose-500/15 px-2.5 py-1 text-[11px] font-bold text-rose-300">
                <Lock className="size-3" /> {activeAuth?.status === 'launched' ? 'Log Call / Chat' : 'Do Not Touch'}
              </span>
            )}
            {waUrl && canLaunchChannel('whatsapp_chat') && (
              <Button
                size="sm"
                className="rounded-full bg-emerald-600 text-xs text-white hover:bg-emerald-700"
                onClick={() => launchContact('whatsapp_chat', waUrl)}
              >
                <MessageCircle className="size-3.5" /> WhatsApp
              </Button>
            )}
            {dialUrl && canLaunchChannel('phone_call') && (
              <Button
                size="sm"
                variant="outline"
                className="rounded-full text-xs"
                onClick={() => launchContact('phone_call', dialUrl)}
              >
                <Phone className="size-3.5" /> Call
              </Button>
            )}
          </div>
        </header>

        {/* Main Scroll Body */}
        <div className="flex-1 space-y-5 overflow-y-auto p-4 pb-16">
          {isLoading && (
            <div className="rounded-2xl border bg-card p-6 text-center text-xs text-muted-foreground">
              Loading full lifecycle dossier…
            </div>
          )}

          {error && (
            <div className="rounded-2xl border border-rose-500/30 bg-rose-500/10 p-4 text-xs text-rose-300">
              {friendlyCsError(error)}
            </div>
          )}

          {dossier && id && sit && (
            <>
              {/* Customer Opt-Out Banner (strictly distinct from Founder Do Not Touch) */}
              {id.customer_opted_out && (
                <div className="flex items-start gap-2.5 rounded-2xl border border-zinc-500/40 bg-zinc-500/10 p-3 text-xs">
                  <Lock className="mt-0.5 size-4 shrink-0 text-zinc-300" />
                  <div>
                    <p className="font-bold text-zinc-200">
                      Customer Opted Out — Do Not Contact Enforced
                    </p>
                    <p className="mt-0.5 text-muted-foreground">
                      This customer declined outreach. Direct contact is disabled; Internal Notes and Support Tickets remain available.
                    </p>
                  </div>
                </div>
              )}

              {/* Founder Do Not Touch Banner & Contact Authorisation State */}
              {id.is_protected && (
                <div className="space-y-2 rounded-2xl border border-rose-500/40 bg-rose-500/10 p-3 text-xs">
                  <div className="flex items-start gap-2.5">
                    <Lock className="mt-0.5 size-4 shrink-0 text-rose-400" />
                    <div className="min-w-0 flex-1">
                      <p className="font-extrabold text-rose-300">
                        Founder Restriction: Do Not Touch
                      </p>
                      <p className="mt-0.5 font-medium text-foreground">
                        {id.protected_reason || 'Founder restricted outreach for this account.'}
                      </p>
                      <p className="mt-1 text-[11px] text-muted-foreground">
                        Marked by {id.protected_by_name || 'Founder'}
                        {id.protected_at ? ` on ${new Date(id.protected_at).toLocaleString()}` : ''} •
                        Internal Notes, History &amp; Support/Escalations remain open.
                      </p>
                    </div>
                  </div>

                  {activeAuth && (
                    <div className="rounded-xl border border-emerald-500/40 bg-emerald-500/10 p-2.5 text-xs">
                      <p className="font-bold text-emerald-300">
                        Founder Contact Authorisation {activeAuth.status === 'launched' ? '— Launch Logged (Record Outcome Below)' : 'Active'}
                      </p>
                      <p className="mt-0.5 text-foreground">
                        {activeAuth.reason}
                      </p>
                      <p className="mt-1 text-[11px] text-muted-foreground">
                        Mode: {activeAuth.is_single_use ? 'Single-use outreach' : 'Time-window access'} •
                        Channels: {activeAuth.allowed_channels.map((c) => c.replace('_', ' ')).join(', ')} •
                        Expires {new Date(activeAuth.expires_at).toLocaleString()}
                      </p>
                      <p className="mt-0.5 text-[10px] font-semibold text-emerald-300/90">
                        Do Not Touch protection stays enabled after this authorised outreach completes.
                      </p>
                    </div>
                  )}
                </div>
              )}

              {/* SECTION A: CUSTOMER IDENTITY */}
              <section className="rounded-2xl border border-border bg-card p-3.5">
                <div className="mb-2 flex items-center justify-between">
                  <h3 className="text-xs font-extrabold uppercase tracking-wider text-muted-foreground">
                    A. Customer Identity
                  </h3>
                  {id.store_slug && (
                    <a
                      href={`/s/${id.store_slug}`}
                      target="_blank"
                      rel="noreferrer"
                      className="inline-flex items-center gap-1 text-xs font-semibold text-primary hover:underline"
                    >
                      Open Showroom <ExternalLink className="size-3" />
                    </a>
                  )}
                </div>

                <div className="grid grid-cols-1 gap-2 text-xs sm:grid-cols-2">
                  <div>
                    <span className="text-muted-foreground">Owner:</span>{' '}
                    <span className="font-semibold text-foreground">{id.display_name || 'Not set'}</span>
                  </div>
                  <div>
                    <span className="text-muted-foreground">Type:</span>{' '}
                    <span className="font-semibold text-foreground">
                      {id.subject_kind === 'service_provider'
                        ? 'Service Provider'
                        : id.subject_kind === 'customer'
                          ? 'Customer / Buyer'
                          : 'Product Merchant'}
                      {id.niche_name ? ` (${id.niche_name})` : ''}
                    </span>
                  </div>
                  <div>
                    <span className="text-muted-foreground">Phone / WA:</span>{' '}
                    <span className="font-semibold text-foreground">{phone || 'Missing'}</span>
                  </div>
                  <div>
                    <span className="text-muted-foreground">Email:</span>{' '}
                    <span className="font-semibold text-foreground">{id.email || '—'}</span>
                  </div>
                  <div className="sm:col-span-2">
                    <span className="text-muted-foreground">Location:</span>{' '}
                    <span className="font-semibold text-foreground">
                      {[id.locality_name, id.city_name, id.region_name, id.country_code]
                        .filter(Boolean)
                        .join(', ') || 'Unresolved'}
                    </span>
                    {id.location_source && (
                      <span className="ml-1.5 rounded bg-secondary px-1.5 py-0.5 text-[10px] text-muted-foreground">
                        via {id.location_source}
                      </span>
                    )}
                  </div>
                  <div>
                    <span className="text-muted-foreground">Assigned Rep:</span>{' '}
                    <span className="font-semibold text-foreground">
                      {id.assigned_agent_name || 'Unassigned Queue'}
                    </span>
                  </div>
                  <div>
                    <span className="text-muted-foreground">Marketer / Joined:</span>{' '}
                    <span className="font-semibold text-foreground">
                      {id.marketer_name || 'Organic'} • {new Date(id.joined_at).toLocaleDateString()}
                    </span>
                  </div>
                </div>
              </section>

              {/* SECTION B: MARKETPLACE PROGRESS (ZITRO COIN + INVENTORY TRUTH) */}
              {id.subject_kind !== 'customer' && (
                <section className="rounded-2xl border border-border bg-card p-3.5">
                  <h3 className="mb-2.5 text-xs font-extrabold uppercase tracking-wider text-muted-foreground">
                    B. Marketplace &amp; Economy Progress
                  </h3>

                  {/* Setup Checklist Badges */}
                  <div className="mb-3 flex flex-wrap gap-1.5 text-[11px]">
                    {[
                      ['Business Name', metrics.has_display_name],
                      ['Logo / Avatar', metrics.has_avatar],
                      ['Cover Banner', metrics.has_cover],
                      ['Bio', metrics.has_bio],
                      ['City / Location', metrics.has_location],
                      ['WhatsApp / Phone', metrics.has_phone],
                    ].map(([label, ok]) => (
                      <span
                        key={String(label)}
                        className={`inline-flex items-center gap-1 rounded-full border px-2 py-0.5 font-medium ${
                          ok
                            ? 'border-emerald-500/30 bg-emerald-500/10 text-emerald-300'
                            : 'border-rose-500/30 bg-rose-500/10 text-rose-300'
                        }`}
                      >
                        {ok ? <CheckCircle2 className="size-3" /> : <XCircle className="size-3" />}
                        {String(label)}
                      </span>
                    ))}
                  </div>

                  {/* Inventory vs Zitro Coin & Promo Cards */}
                  <div className="grid grid-cols-1 gap-2.5 sm:grid-cols-2">
                    <div className="rounded-xl border border-border/70 bg-secondary/40 p-2.5 text-xs">
                      <div className="flex items-center gap-1.5 font-bold text-foreground">
                        <Store className="size-3.5 text-primary" /> Catalogue Inventory
                      </div>
                      <div className="mt-1.5 grid grid-cols-2 gap-1 text-[11px]">
                        <div>
                          Active Visible:{' '}
                          <span className="font-bold text-emerald-400">
                            {Number(metrics.active_count ?? 0)}
                          </span>
                        </div>
                        <div>
                          Sleeping Stock:{' '}
                          <span className="font-bold text-amber-300">
                            {Number(metrics.sleeping_count ?? 0)}
                          </span>
                        </div>
                        <div>
                          Drafts: <span className="font-bold">{Number(metrics.draft_count ?? 0)}</span>
                        </div>
                        <div>
                          Target:{' '}
                          <span className="font-bold">
                            {Number(metrics.published_total ?? 0)}/{Number(metrics.catalogue_target ?? 12)}
                          </span>
                        </div>
                      </div>
                      {Number(metrics.sleeping_count ?? 0) > 0 && (
                        <p className="mt-1.5 text-[10px] text-amber-300/90">
                          Sleeping items count toward onboarding effort &amp; unlock live when Coin Promotion starts.
                        </p>
                      )}
                    </div>

                    <div className="rounded-xl border border-border/70 bg-secondary/40 p-2.5 text-xs">
                      <div className="flex items-center gap-1.5 font-bold text-foreground">
                        <Coins className="size-3.5 text-amber-400" /> Zitro Coins &amp; Visibility
                      </div>
                      <div className="mt-1.5 grid grid-cols-2 gap-1 text-[11px]">
                        <div>
                          Spendable:{' '}
                          <span className="font-bold text-amber-300">
                            {Number(metrics.wallet_spendable ?? 0)}c
                          </span>
                        </div>
                        <div>
                          Reserved:{' '}
                          <span className="font-bold">{Number(metrics.wallet_reserved ?? 0)}c</span>
                        </div>
                        <div>
                          Promo:{' '}
                          <span
                            className={`font-bold ${
                              metrics.has_active_promo ? 'text-emerald-400' : 'text-muted-foreground'
                            }`}
                          >
                            {metrics.has_active_promo
                              ? `Active (${dossier.progress.account_promo?.tier_label || 'PPC'})`
                              : metrics.has_paused_promo
                                ? 'Paused'
                                : 'Off'}
                          </span>
                        </div>
                        <div>
                          30d Clicks:{' '}
                          <span className="font-bold">{Number(metrics.clicks_30d ?? 0)}</span>
                        </div>
                      </div>
                      {metrics.pending_coin_order && (
                        <p className="mt-1.5 text-[10px] font-semibold text-orange-300">
                          Coin purchase order currently pending review/settlement.
                        </p>
                      )}
                    </div>
                  </div>
                </section>
              )}

              {/* SECTION C: CURRENT SITUATION */}
              <section className="rounded-2xl border border-border bg-card p-3.5">
                <h3 className="mb-2 text-xs font-extrabold uppercase tracking-wider text-muted-foreground">
                  C. Current Situation &amp; Attention Clock
                </h3>
                <div className="space-y-2 text-xs">
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="rounded-full bg-secondary px-2.5 py-0.5 font-bold text-foreground">
                      {sit.stage_group_label}
                    </span>
                    <span className="text-muted-foreground">
                      Entered stage {new Date(sit.stage_entered_at).toLocaleDateString()}
                    </span>
                  </div>
                  <p className="font-medium text-foreground">{sit.stage_reason}</p>
                  {sit.zitro_blocker && (
                    <p className="rounded-lg bg-rose-500/10 px-2.5 py-1.5 text-rose-300">
                      <AlertTriangle className="mr-1 inline size-3.5" />
                      <strong>Platform Blocker:</strong> {sit.zitro_blocker}
                    </p>
                  )}
                  <p className="rounded-lg bg-primary/10 px-2.5 py-1.5 text-foreground">
                    <Sparkles className="mr-1 inline size-3.5 text-primary" />
                    <strong>Recommended Next Step:</strong> {sit.next_recommended_action}
                  </p>
                  {sit.outstanding_requirements.length > 0 && (
                    <div className="text-[11px] text-muted-foreground">
                      <strong>Outstanding:</strong> {sit.outstanding_requirements.join(' • ')}
                    </div>
                  )}
                  <div className="flex flex-wrap gap-3 pt-1 text-[11px] text-muted-foreground">
                    <span>
                      <Clock className="mr-1 inline size-3" />
                      Last Action:{' '}
                      {sit.attention_last_action_at
                        ? new Date(sit.attention_last_action_at).toLocaleString()
                        : 'Initial baseline'}
                    </span>
                    {sit.attention_due_at && (
                      <span>
                        Deadline: {new Date(sit.attention_due_at).toLocaleDateString()}
                      </span>
                    )}
                  </div>
                </div>
              </section>

              {/* SECTION D: UNIFIED INTERACTION FORM + IMMUTABLE CHRONOLOGICAL TIMELINE */}
              <section className="rounded-2xl border border-border bg-card p-3.5">
                <div className="mb-3 flex flex-wrap items-center justify-between gap-2">
                  <h3 className="text-xs font-extrabold uppercase tracking-wider text-muted-foreground">
                    D. Record Interaction &amp; Timeline
                  </h3>
                  <Button
                    size="sm"
                    variant="outline"
                    onClick={() => setEscOpen((v) => !v)}
                    className="rounded-full text-[11px]"
                  >
                    <Flag className="size-3" /> {escOpen ? 'Hide Escalation' : 'Raise Escalation'}
                  </Button>
                </div>

                {/* Inline Escalation Form */}
                {escOpen && (
                  <div className="mb-4 space-y-2.5 rounded-xl border border-rose-500/30 bg-rose-500/5 p-3">
                    <p className="text-xs font-bold text-rose-300">Open Support / Admin Escalation</p>
                    <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
                      <select
                        value={escCategory}
                        onChange={(e) => setEscCategory(e.target.value)}
                        className="h-9 rounded-md border border-input bg-background px-2.5 text-xs"
                      >
                        {CS_ESCALATION_CATEGORIES.map((c) => (
                          <option key={c.value} value={c.value}>
                            {c.label}
                          </option>
                        ))}
                      </select>
                      <select
                        value={escPriority}
                        onChange={(e) => setEscPriority(e.target.value as any)}
                        className="h-9 rounded-md border border-input bg-background px-2.5 text-xs"
                      >
                        <option value="low">Low Priority</option>
                        <option value="medium">Medium Priority</option>
                        <option value="high">High Priority</option>
                        <option value="critical">Critical</option>
                      </select>
                    </div>
                    <Input
                      placeholder="Short issue summary"
                      value={escTitle}
                      onChange={(e) => setEscTitle(e.target.value)}
                      className="text-xs"
                    />
                    <Textarea
                      placeholder="Describe exact findings, screenshots or Coin/showroom issue details…"
                      value={escDesc}
                      onChange={(e) => setEscDesc(e.target.value)}
                      rows={3}
                      className="text-xs"
                    />
                    <Input
                      placeholder="Optional Coin purchase or transaction reference"
                      value={escTxRef}
                      onChange={(e) => setEscTxRef(e.target.value)}
                      className="text-xs"
                    />
                    <div className="flex justify-end gap-2">
                      <Button size="sm" variant="ghost" onClick={() => setEscOpen(false)}>
                        Cancel
                      </Button>
                      <Button
                        size="sm"
                        disabled={!escTitle.trim() || !escDesc.trim() || escalationMutation.isPending}
                        onClick={() => escalationMutation.mutate()}
                      >
                        {escalationMutation.isPending ? 'Submitting…' : 'Submit Escalation'}
                      </Button>
                    </div>
                  </div>
                )}

                {/* Stage WhatsApp Script Helper */}
                {suggestedScript && (
                  <div className="mb-3 rounded-xl border border-border/70 bg-secondary/40 p-2.5">
                    <div className="flex items-center justify-between gap-2">
                      <span className="text-[11px] font-bold text-foreground">
                        Suggested WhatsApp Message ({template.title})
                      </span>
                      <button
                        type="button"
                        onClick={() => {
                          navigator.clipboard?.writeText(suggestedScript);
                          toast.success('Copied message script');
                        }}
                        className="inline-flex items-center gap-1 text-[11px] font-semibold text-primary hover:underline"
                      >
                        <Copy className="size-3" /> Copy
                      </button>
                    </div>
                    <p className="mt-1 text-[11px] text-muted-foreground">{suggestedScript}</p>
                  </div>
                )}

                {/* Entry Type Selector */}
                <div className="mb-2.5 flex flex-wrap gap-1.5">
                  {(
                    [
                      ['customer_interaction', 'Log Interaction'],
                      ['customer_feedback', 'Log Feedback Only'],
                      ['internal_observation', 'Internal Note'],
                    ] as const
                  ).map(([val, lbl]) => {
                    const outreachBlockedForVal =
                      val !== 'internal_observation' && !canRecordAuthorisedOutreach && !correctsEntryId;
                    return (
                      <button
                        key={val}
                        type="button"
                        disabled={outreachBlockedForVal}
                        onClick={() => setEntryType(val)}
                        className={`inline-flex items-center gap-1 rounded-full border px-3 py-1 text-xs font-semibold transition ${
                          outreachBlockedForVal
                            ? 'cursor-not-allowed border-border/50 bg-secondary/30 text-muted-foreground/50'
                            : entryType === val
                              ? 'border-primary bg-primary text-primary-foreground'
                              : 'border-border bg-secondary/60 text-muted-foreground hover:text-foreground'
                        }`}
                      >
                        {outreachBlockedForVal && <Lock className="size-3" />}
                        <span>{lbl}</span>
                      </button>
                    );
                  })}
                </div>
                {!canRecordAuthorisedOutreach && !correctsEntryId && (
                  <p className="mb-2.5 rounded-lg border border-rose-500/30 bg-rose-500/5 px-2.5 py-1.5 text-[11px] text-rose-300">
                    Outreach logging is locked ({id.customer_opted_out ? 'Customer Opted Out' : 'Do Not Touch by Founder'}). Internal Notes remain active.
                  </p>
                )}

                {correctsEntryId && (
                  <div className="mb-2 flex items-center justify-between rounded-lg border border-sky-500/40 bg-sky-500/10 px-2.5 py-1.5 text-xs text-sky-300">
                    <span>Appending correction addendum to entry #{correctsEntryId.slice(0, 8)}</span>
                    <button
                      type="button"
                      onClick={() => setCorrectsEntryId(null)}
                      className="font-bold underline"
                    >
                      Cancel
                    </button>
                  </div>
                )}

                <div className="space-y-2.5">
                  {entryType !== 'internal_observation' && (
                    <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
                      <select
                        value={channel}
                        onChange={(e) => setChannel(e.target.value as InteractionChannel)}
                        className="h-9 rounded-md border border-input bg-background px-2.5 text-xs"
                      >
                        {INTERACTION_CHANNEL_OPTIONS.filter(
                          (c) =>
                            !isDoNotTouch ||
                            !activeAuth ||
                            activeAuth.status === 'launched' ||
                            activeAuth.allowed_channels.includes(c.value),
                        ).map((c) => (
                          <option key={c.value} value={c.value}>
                            {c.label}
                          </option>
                        ))}
                      </select>

                      {entryType === 'customer_interaction' && (
                        <select
                          value={outcome}
                          onChange={(e) => setOutcome(e.target.value as any)}
                          className="h-9 rounded-md border border-input bg-background px-2.5 text-xs"
                        >
                          {INTERACTION_OUTCOME_OPTIONS.map((o) => (
                            <option key={o.value} value={o.value}>
                              {o.label}
                            </option>
                          ))}
                        </select>
                      )}
                    </div>
                  )}

                  {(entryType === 'customer_feedback' || includeFeedback) && (
                    <select
                      value={feedbackCategory}
                      onChange={(e) => setFeedbackCategory(e.target.value)}
                      className="h-9 w-full rounded-md border border-input bg-background px-2.5 text-xs"
                    >
                      {CS_FEEDBACK_CATEGORIES.map((f) => (
                        <option key={f.value} value={f.value}>
                          Feedback Category: {f.label}
                        </option>
                      ))}
                    </select>
                  )}

                  <Textarea
                    placeholder={
                      entryType === 'internal_observation'
                        ? 'Private internal CS observation (does not reset outreach clock)…'
                        : entryType === 'customer_feedback'
                          ? 'What exact objection, upload issue or suggestion did the customer raise?'
                          : 'Summary of what you discussed, customer response, and next agreement…'
                    }
                    value={summary}
                    onChange={(e) => setSummary(e.target.value)}
                    rows={3}
                    className="text-xs"
                  />

                  {entryType === 'customer_interaction' && (
                    <>
                      <div className="flex flex-wrap items-center gap-4 text-xs">
                        <label className="flex items-center gap-1.5 text-muted-foreground">
                          <input
                            type="checkbox"
                            checked={includeFeedback}
                            onChange={(e) => setIncludeFeedback(e.target.checked)}
                          />
                          <span>Also log structured Feedback</span>
                        </label>
                        <label className="flex items-center gap-1.5 text-rose-300">
                          <input
                            type="checkbox"
                            checked={optOut}
                            onChange={(e) => setOptOut(e.target.checked)}
                          />
                          <span>Mark Customer Opted-Out (Do Not Contact)</span>
                        </label>
                      </div>

                      {includeFeedback && (
                        <Textarea
                          placeholder="Specific customer feedback note for management insights…"
                          value={feedbackText}
                          onChange={(e) => setFeedbackText(e.target.value)}
                          rows={2}
                          className="text-xs"
                        />
                      )}

                      <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
                        <div>
                          <label className="mb-1 block text-[10px] font-semibold uppercase text-muted-foreground">
                            Optional Follow-up Date &amp; Time
                          </label>
                          <Input
                            type="datetime-local"
                            value={followUpAt}
                            onChange={(e) => setFollowUpAt(e.target.value)}
                            className="h-9 text-xs"
                          />
                        </div>
                        <div>
                          <label className="mb-1 block text-[10px] font-semibold uppercase text-muted-foreground">
                            Follow-up Reason
                          </label>
                          <Input
                            placeholder="e.g. Check coin top-up after closing"
                            value={followUpReason}
                            onChange={(e) => setFollowUpReason(e.target.value)}
                            className="h-9 text-xs"
                          />
                        </div>
                      </div>
                    </>
                  )}

                  <div className="flex justify-end">
                    <Button
                      size="sm"
                      disabled={
                        !summary.trim() ||
                        recordMutation.isPending ||
                        (includeFeedback && entryType === 'customer_interaction' && !feedbackText.trim())
                      }
                      onClick={() => recordMutation.mutate()}
                    >
                      <MessageSquarePlus className="size-3.5" />
                      {recordMutation.isPending
                        ? 'Saving…'
                        : correctsEntryId
                          ? 'Save Correction'
                          : 'Save to Timeline'}
                    </Button>
                  </div>
                </div>

                {/* Chronological Timeline List */}
                <div className="mt-5 space-y-2 border-t border-border pt-4">
                  <p className="text-[11px] font-bold uppercase tracking-wider text-muted-foreground">
                    Immutable Chronological Timeline ({dossier.timeline.length})
                  </p>
                  {dossier.timeline.length === 0 ? (
                    <p className="py-3 text-xs text-muted-foreground">No interaction history recorded yet.</p>
                  ) : (
                    <div className="space-y-2">
                      {dossier.timeline.map((entry) => (
                        <div
                          key={entry.id}
                          className="rounded-xl border border-border/70 bg-secondary/35 p-2.5 text-xs"
                        >
                          <div className="flex flex-wrap items-center justify-between gap-1.5">
                            <div className="flex flex-wrap items-center gap-1.5">
                              <span
                                className={`rounded-full px-2 py-0.5 text-[10px] font-bold ${
                                  entry.entry_type === 'system_activity'
                                    ? 'bg-indigo-500/15 text-indigo-300'
                                    : entry.entry_type === 'admin_action'
                                      ? 'bg-rose-500/15 text-rose-300'
                                      : entry.entry_type === 'customer_feedback'
                                        ? 'bg-amber-500/15 text-amber-300'
                                        : entry.entry_type === 'internal_observation'
                                          ? 'bg-slate-500/20 text-slate-300'
                                          : 'bg-emerald-500/15 text-emerald-300'
                                }`}
                              >
                                {entry.entry_type.replace('_', ' ')}
                              </span>
                              <span className="font-semibold text-foreground">
                                {entry.actor_display_name}
                              </span>
                              {entry.outcome && entry.outcome !== 'logged' && (
                                <span className="rounded bg-background/80 px-1.5 py-0.5 text-[10px] text-muted-foreground">
                                  {entry.outcome.replace('_', ' ')}
                                </span>
                              )}
                              {entry.feedback_category && (
                                <span className="rounded bg-amber-500/10 px-1.5 py-0.5 text-[10px] text-amber-300">
                                  {entry.feedback_category.replace('_', ' ')}
                                </span>
                              )}
                            </div>

                            <div className="flex items-center gap-2 text-[10px] text-muted-foreground">
                              <span>{new Date(entry.created_at).toLocaleString()}</span>
                              <button
                                type="button"
                                onClick={() => {
                                  setCorrectsEntryId(entry.id);
                                  setEntryType('internal_observation');
                                }}
                                className="font-semibold text-primary hover:underline"
                              >
                                Add correction
                              </button>
                            </div>
                          </div>

                          <p className="mt-1 whitespace-pre-wrap text-foreground">{entry.summary}</p>
                          {entry.corrects_entry_id && (
                            <p className="mt-1 text-[10px] text-sky-300">
                              Correction addendum referencing entry #{entry.corrects_entry_id.slice(0, 8)}
                            </p>
                          )}
                        </div>
                      ))}
                    </div>
                  )}
                </div>
              </section>

              {/* SECTION E: FOLLOW-UPS, ESCALATIONS & SUPPORT CASES */}
              <section className="rounded-2xl border border-border bg-card p-3.5">
                <h3 className="mb-2.5 text-xs font-extrabold uppercase tracking-wider text-muted-foreground">
                  E. Follow-ups, Escalations &amp; Support Cases
                </h3>

                {/* Support Cases */}
                {dossier.support_cases.length > 0 && (
                  <div className="mb-3 space-y-2">
                    <p className="text-[11px] font-bold text-foreground">Support Cases</p>
                    {dossier.support_cases.map((sc) => (
                      <div key={sc.id} className="rounded-xl border border-border/70 bg-secondary/40 p-2.5 text-xs">
                        <div className="flex flex-wrap items-center justify-between gap-2">
                          <span className="font-bold text-foreground">
                            {sc.reference_code} • {sc.subject || sc.category}
                          </span>
                          <span className="rounded-full bg-rose-500/15 px-2 py-0.5 text-[10px] font-bold text-rose-300">
                            {sc.status}
                          </span>
                        </div>
                        <p className="mt-1 text-muted-foreground">{sc.initial_message}</p>
                        {!['resolved', 'closed'].includes(sc.status) && (
                          <div className="mt-2 flex flex-wrap gap-1.5">
                            <Button
                              size="sm"
                              variant="outline"
                              onClick={() =>
                                supportCaseMutation.mutate({ caseId: sc.id, status: 'in_progress' })
                              }
                            >
                              Mark In Progress
                            </Button>
                            <Button
                              size="sm"
                              onClick={() =>
                                supportCaseMutation.mutate({ caseId: sc.id, status: 'resolved' })
                              }
                            >
                              Resolve Ticket
                            </Button>
                          </div>
                        )}
                      </div>
                    ))}
                  </div>
                )}

                {/* Pending Follow-ups */}
                <div className="mb-3 space-y-2">
                  <p className="text-[11px] font-bold text-foreground">
                    Scheduled Follow-ups ({dossier.follow_ups.length})
                  </p>
                  {dossier.follow_ups.length === 0 ? (
                    <p className="text-xs text-muted-foreground">No follow-ups recorded.</p>
                  ) : (
                    dossier.follow_ups.map((fu) => (
                      <div
                        key={fu.id}
                        className="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-border/70 bg-secondary/30 p-2.5 text-xs"
                      >
                        <div>
                          <div className="flex items-center gap-1.5 font-semibold">
                            <CalendarClock className="size-3.5 text-primary" />
                            <span>{new Date(fu.scheduled_at).toLocaleString()}</span>
                            <span className="rounded bg-background px-1.5 py-0.5 text-[10px] text-muted-foreground">
                              {fu.status}
                            </span>
                          </div>
                          <p className="mt-0.5 text-muted-foreground">{fu.reason}</p>
                        </div>
                        {fu.status === 'pending' && (
                          <Button
                            size="sm"
                            variant="outline"
                            onClick={() =>
                              completeFollowUpMutation.mutate({ id: fu.id, result: 'reached' })
                            }
                          >
                            Mark Completed
                          </Button>
                        )}
                      </div>
                    ))
                  )}
                </div>

                {/* Escalations */}
                <div className="space-y-2">
                  <p className="text-[11px] font-bold text-foreground">
                    Escalations ({dossier.escalations.length})
                  </p>
                  {dossier.escalations.length === 0 ? (
                    <p className="text-xs text-muted-foreground">No escalations raised.</p>
                  ) : (
                    dossier.escalations.map((esc) => (
                      <div
                        key={esc.id}
                        className="rounded-xl border border-border/70 bg-secondary/30 p-2.5 text-xs"
                      >
                        <div className="flex items-center justify-between gap-2">
                          <span className="font-bold text-foreground">
                            <ShieldAlert className="mr-1 inline size-3.5 text-rose-400" />
                            {esc.case_number} • {esc.title}
                          </span>
                          <span className="rounded-full bg-rose-500/15 px-2 py-0.5 text-[10px] font-bold text-rose-300">
                            {esc.status}
                          </span>
                        </div>
                        <p className="mt-1 text-muted-foreground">{esc.description}</p>
                        {esc.resolution_notes && (
                          <p className="mt-1 text-[11px] text-emerald-300">
                            Resolution: {esc.resolution_notes}
                          </p>
                        )}
                      </div>
                    ))
                  )}
                </div>
              </section>

              {/* SECTION F: AUTOMATED LIFECYCLE HISTORY */}
              <section className="rounded-2xl border border-border bg-card p-3.5">
                <h3 className="mb-2.5 flex items-center gap-1.5 text-xs font-extrabold uppercase tracking-wider text-muted-foreground">
                  <History className="size-3.5" /> F. Automated Lifecycle History
                </h3>
                {dossier.stage_history.length === 0 ? (
                  <p className="text-xs text-muted-foreground">Initial baseline evaluation recorded.</p>
                ) : (
                  <div className="space-y-1.5 text-xs">
                    {dossier.stage_history.map((sh) => (
                      <div
                        key={sh.id}
                        className="flex flex-wrap items-center justify-between gap-2 rounded-lg bg-secondary/35 px-2.5 py-2"
                      >
                        <div>
                          <span className="font-bold text-foreground">
                            {sh.from_stage ? `${sh.from_stage.replace('_', ' ')} → ` : 'Initialized → '}
                            {sh.to_stage.replace('_', ' ')}
                          </span>
                          <p className="text-[11px] text-muted-foreground">{sh.reason}</p>
                        </div>
                        <span className="text-[10px] text-muted-foreground">
                          {new Date(sh.created_at).toLocaleString()}
                        </span>
                      </div>
                    ))}
                  </div>
                )}
              </section>
            </>
          )}
        </div>
      </div>
    </div>
  );
}
