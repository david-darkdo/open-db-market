import { createFileRoute, Link, useNavigate } from '@tanstack/react-router';
import { useEffect, useRef, useState } from 'react';
import { queryOptions, useQuery, useQueryClient, useSuspenseQuery } from '@tanstack/react-query';
import {
  ArrowLeft,
  CheckCircle2,
  Clock,
  Headset,
  MessageCircle,
  PhoneCall,
  Plus,
  Send,
} from 'lucide-react';
import { toast } from 'sonner';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/lib/auth';
import { useMySeller } from '@/lib/seller';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { buildSeoHead } from '@/lib/seo';
import { getTelemetrySessionId } from '@/lib/telemetry';
import {
  SUPPORT_TOPIC_CHIPS,
  getSupportPublicContentFn,
} from '@/lib/support.functions';

const supportPublicMetaQuery = () =>
  queryOptions({
    queryKey: ['support-public-content'],
    queryFn: () => getSupportPublicContentFn(),
    staleTime: 60_000,
  });

export const Route = createFileRoute('/support_/chat')({
  validateSearch: (s: Record<string, unknown>): { caseId?: string } => ({
    caseId: typeof s['caseId'] === 'string' && s['caseId'] ? s['caseId'] : undefined,
  }),
  loader: ({ context }) => context.queryClient.ensureQueryData(supportPublicMetaQuery()),
  head: () =>
    buildSeoHead({
      title: 'Support Conversation | Customer Support Centre',
      description: 'Chat with Zitro Market Support, continue on WhatsApp, or request a callback.',
      path: '/support/chat',
      noindex: true,
    }),
  component: SupportConversationPage,
});

interface ConversationCaseSummary {
  id: string;
  reference_code: string;
  category: string;
  subject: string | null;
  initial_message: string;
  status: string;
  preferred_contact_method: string | null;
  callback_requested: boolean;
  callback_phone?: string | null;
  callback_context?: string | null;
  callback_completed_at?: string | null;
  whatsapp_escalated_at?: string | null;
  contact_phone?: string | null;
  created_at: string;
  updated_at: string;
}

interface ConversationMessageRow {
  id: string;
  case_id: string;
  sender_type: 'customer' | 'support_agent' | 'system';
  is_internal_note: boolean;
  body: string;
  created_at: string;
}

function SupportConversationPage() {
  const { caseId: searchCaseId } = Route.useSearch();
  const navigate = useNavigate();
  const qc = useQueryClient();
  const { data: publicMeta } = useSuspenseQuery(supportPublicMetaQuery());
  const { user } = useAuth();
  const { data: mySeller } = useMySeller(user?.id);

  const [activeCaseId, setActiveCaseId] = useState<string | null>(searchCaseId ?? null);
  const [selectedTopicLabel, setSelectedTopicLabel] = useState<string | null>(null);
  const [selectedCategory, setSelectedCategory] = useState<string>('general');
  const [composerText, setComposerText] = useState('');
  const [sending, setSending] = useState(false);

  // Escalation Controls State
  const [showCallbackForm, setShowCallbackForm] = useState(false);
  const [callbackPhone, setCallbackPhone] = useState('');
  const [callbackName, setCallbackName] = useState('');
  const [callbackContext, setCallbackContext] = useState('');
  const [submittingCallback, setSubmittingCallback] = useState(false);
  const [whatsappNotice, setWhatsappNotice] = useState(false);

  const threadEndRef = useRef<HTMLDivElement | null>(null);

  // Pre-populate phone/name from authenticated seller profile if available
  useEffect(() => {
    if (mySeller?.whatsapp_e164 && !callbackPhone) {
      setCallbackPhone(mySeller.whatsapp_e164);
    }
    if (mySeller?.store?.display_name && !callbackName) {
      setCallbackName(mySeller.store.display_name);
    }
  }, [mySeller?.whatsapp_e164, mySeller?.store?.display_name, callbackPhone, callbackName]);

  useEffect(() => {
    if (searchCaseId) {
      setActiveCaseId(searchCaseId);
    }
  }, [searchCaseId]);

  // Load recent customer support cases for this user or session
  const { data: customerCases = [] } = useQuery({
    queryKey: ['customer-support-cases-list', user?.id ?? 'anon'],
    queryFn: async (): Promise<ConversationCaseSummary[]> => {
      const sessionId = typeof window !== 'undefined' ? getTelemetrySessionId() : '';
      const { data: rows, error } = await (supabase.rpc as any)('list_customer_support_cases', {
        p_session_id: sessionId,
      });
      if (error || !Array.isArray(rows)) return [];
      return rows as ConversationCaseSummary[];
    },
    refetchInterval: 20_000,
  });

  // Load the active conversation thread
  const { data: conversationData } = useQuery({
    queryKey: ['support-case-conversation', activeCaseId],
    enabled: Boolean(activeCaseId),
    queryFn: async (): Promise<{
      case: ConversationCaseSummary;
      messages: ConversationMessageRow[];
      support_whatsapp_e164: string | null;
    } | null> => {
      if (!activeCaseId) return null;
      const sessionId = typeof window !== 'undefined' ? getTelemetrySessionId() : '';
      const { data: res, error } = await (supabase.rpc as any)('get_support_case_conversation', {
        p_case_id: activeCaseId,
        p_session_id: sessionId,
      });
      if (error) throw error;
      return res;
    },
    refetchInterval: 10_000,
  });

  const activeCase = conversationData?.case ?? null;
  const messages = conversationData?.messages ?? [];
  const supportWhatsappE164 =
    conversationData?.support_whatsapp_e164 || publicMeta.supportWhatsappE164 || null;

  useEffect(() => {
    threadEndRef.current?.scrollIntoView({ behavior: 'smooth', block: 'end' });
  }, [messages.length, activeCase?.callback_requested, showCallbackForm]);

  const startConversationWithMessage = async (
    bodyText: string,
    categoryKey: string,
    topicLabel?: string
  ) => {
    const clean = bodyText.trim();
    if (clean.length < 3) {
      toast.error('Please enter a short message (at least 3 characters).');
      return;
    }
    setSending(true);
    try {
      const sessionId = typeof window !== 'undefined' ? getTelemetrySessionId() : '';
      const { data: res, error } = await (supabase.rpc as any)('create_support_case', {
        p_initial_message: clean,
        p_category: categoryKey || 'general',
        p_subject: topicLabel || clean.slice(0, 80),
        p_contact_name: callbackName.trim() || mySeller?.store?.display_name || null,
        p_contact_email: user?.email ?? null,
        p_contact_phone: callbackPhone.trim() || mySeller?.whatsapp_e164 || null,
        p_session_id: sessionId,
      });
      if (error) throw error;
      const newCaseId = res.id as string;
      setActiveCaseId(newCaseId);
      setComposerText('');
      void navigate({
        to: '/support/chat',
        search: { caseId: newCaseId },
        replace: true,
      });
      await qc.invalidateQueries({ queryKey: ['customer-support-cases-list'] });
      await qc.invalidateQueries({ queryKey: ['customer-support-cases-summary'] });
      await qc.invalidateQueries({ queryKey: ['support-case-conversation', newCaseId] });
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Could not start support conversation');
    } finally {
      setSending(false);
    }
  };

  const handleSelectTopicChip = async (chip: (typeof SUPPORT_TOPIC_CHIPS)[number]) => {
    if (sending) return;
    setSelectedTopicLabel(chip.label);
    setSelectedCategory(chip.category);
    await startConversationWithMessage(
      `${chip.label}: ${chip.promptText}`,
      chip.category,
      chip.label
    );
  };

  const handleSendComposerMessage = async (e: React.FormEvent) => {
    e.preventDefault();
    const clean = composerText.trim();
    if (!clean || sending) return;

    if (!activeCaseId) {
      await startConversationWithMessage(clean, selectedCategory, selectedTopicLabel ?? undefined);
      return;
    }

    setSending(true);
    try {
      const sessionId = typeof window !== 'undefined' ? getTelemetrySessionId() : '';
      const { error } = await (supabase.rpc as any)('add_support_case_message', {
        p_case_id: activeCaseId,
        p_body: clean,
        p_is_internal_note: false,
        p_session_id: sessionId,
      });
      if (error) throw error;
      setComposerText('');
      await qc.invalidateQueries({ queryKey: ['support-case-conversation', activeCaseId] });
      await qc.invalidateQueries({ queryKey: ['customer-support-cases-list'] });
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Could not send message');
    } finally {
      setSending(false);
    }
  };

  const handleContinueOnWhatsApp = async () => {
    if (!activeCase) return;
    try {
      const sessionId = typeof window !== 'undefined' ? getTelemetrySessionId() : '';
      await (supabase.rpc as any)('update_support_case_preference', {
        p_case_id: activeCase.id,
        p_method: 'whatsapp',
        p_session_id: sessionId,
      });
      await qc.invalidateQueries({ queryKey: ['support-case-conversation', activeCase.id] });
    } catch {
      // Non-blocking
    }

    if (supportWhatsappE164) {
      const cleanDigits = supportWhatsappE164.replace(/[^\d]/g, '');
      const text = [
        `Hello Zitro Market Support. I would like to continue my support conversation. My reference is ${activeCase.reference_code}.`,
        `Topic: ${activeCase.subject || activeCase.category}`,
        `Message: ${activeCase.initial_message.slice(0, 220)}`,
      ].join('\n');
      window.open(
        `https://wa.me/${cleanDigits}?text=${encodeURIComponent(text)}`,
        '_blank',
        'noopener,noreferrer'
      );
    } else {
      setWhatsappNotice(true);
    }
  };

  const handleRequestCallSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!activeCase || submittingCallback) return;
    const cleanPhone = callbackPhone.trim();
    if (cleanPhone.replace(/[^\d]/g, '').length < 7) {
      toast.error('Please enter a valid phone number so our team can reach you.');
      return;
    }

    setSubmittingCallback(true);
    try {
      const sessionId = typeof window !== 'undefined' ? getTelemetrySessionId() : '';
      const { error } = await (supabase.rpc as any)('update_support_case_preference', {
        p_case_id: activeCase.id,
        p_method: 'callback',
        p_session_id: sessionId,
        p_callback_phone: cleanPhone,
        p_callback_name: callbackName.trim() || null,
        p_callback_context: callbackContext.trim() || null,
      });
      if (error) throw error;
      setShowCallbackForm(false);
      await qc.invalidateQueries({ queryKey: ['support-case-conversation', activeCase.id] });
      await qc.invalidateQueries({ queryKey: ['customer-support-cases-list'] });
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Could not submit callback request');
    } finally {
      setSubmittingCallback(false);
    }
  };

  const handleStartNewConversation = () => {
    setActiveCaseId(null);
    setSelectedTopicLabel(null);
    setSelectedCategory('general');
    setShowCallbackForm(false);
    setWhatsappNotice(false);
    void navigate({
      to: '/support/chat',
      search: {},
      replace: true,
    });
  };

  return (
    <main className="mx-auto flex min-h-[calc(100vh-5rem)] max-w-4xl flex-col px-3 py-4 pb-20 md:px-6 md:py-6">
      {/* =====================================================================
          CONVERSATION PAGE HEADER
          ===================================================================== */}
      <header className="flex flex-wrap items-center justify-between gap-3 rounded-t-2xl border bg-card px-4 py-3.5 shadow-2xs">
        <div className="flex items-center gap-3">
          <Button asChild variant="ghost" size="sm" className="h-8 gap-1.5 px-2.5 text-xs">
            <Link to="/support">
              <ArrowLeft className="size-4" />
              <span>Support Centre</span>
            </Link>
          </Button>
          <div className="flex items-center gap-2.5 border-l pl-3">
            <div className="grid size-9 shrink-0 place-items-center rounded-full bg-primary/15 text-primary">
              <Headset className="size-4" />
            </div>
            <div>
              <h1 className="font-display text-sm font-extrabold text-foreground md:text-base">
                Support Conversation
              </h1>
              <p className="text-[11px] text-muted-foreground">
                Zitro Market Customer Support Team
              </p>
            </div>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          {activeCase && (
            <>
              <span className="rounded-full border border-primary/25 bg-primary/10 px-2.5 py-0.5 font-mono text-xs font-bold text-primary">
                {activeCase.reference_code}
              </span>
              <span className="rounded-full bg-secondary px-2.5 py-0.5 text-[11px] font-semibold uppercase text-muted-foreground">
                {activeCase.status.replace('_', ' ')}
              </span>
              <Button
                type="button"
                variant="outline"
                size="sm"
                className="h-7 gap-1 text-xs"
                onClick={handleStartNewConversation}
              >
                <Plus className="size-3" />
                <span>New</span>
              </Button>
            </>
          )}
        </div>
      </header>

      {/* Recent Conversations Bar (if customer has existing threads) */}
      {customerCases.length > 0 && (
        <div className="flex items-center gap-2 overflow-x-auto border-x border-b bg-muted/30 px-4 py-2 text-xs">
          <span className="shrink-0 font-semibold text-muted-foreground">Your cases:</span>
          {customerCases.slice(0, 5).map((c) => {
            const isCurrent = activeCaseId === c.id;
            return (
              <button
                key={c.id}
                type="button"
                onClick={() => {
                  setActiveCaseId(c.id);
                  setShowCallbackForm(false);
                  setWhatsappNotice(false);
                  void navigate({
                    to: '/support/chat',
                    search: { caseId: c.id },
                    replace: true,
                  });
                }}
                className={`shrink-0 rounded-full border px-2.5 py-1 font-mono text-[11px] font-semibold transition ${
                  isCurrent
                    ? 'border-primary bg-primary text-primary-foreground'
                    : 'bg-card text-foreground hover:border-primary/40'
                }`}
              >
                {c.reference_code} ({c.status.replace('_', ' ')})
              </button>
            );
          })}
        </div>
      )}

      {/* =====================================================================
          SCROLLABLE MESSAGE AREA
          ===================================================================== */}
      <div className="flex-1 space-y-4 overflow-y-auto border-x bg-card/60 p-4 md:p-6">
        {/* Introductory Support Message Bubble */}
        <div className="flex items-start gap-3">
          <div className="grid size-8 shrink-0 place-items-center rounded-full bg-primary text-primary-foreground shadow-2xs">
            <Headset className="size-4" />
          </div>
          <div className="max-w-xl space-y-3 rounded-2xl rounded-tl-xs border bg-card p-4 shadow-2xs">
            <div className="flex items-center justify-between gap-3 text-[11px] text-muted-foreground">
              <span className="font-bold text-primary">Zitro Market Support</span>
              <span>Automated Assistant</span>
            </div>
            <div className="space-y-1 text-sm">
              <p className="font-display font-bold text-foreground">
                Welcome to Zitro Market Support.
              </p>
              <p className="text-muted-foreground">
                What would you like help with today? Choose a topic below or type your question.
              </p>
            </div>

            {/* 8 Selectable Topic Chips (Shown before a conversation is started) */}
            {!activeCase && (
              <div className="pt-2">
                <p className="mb-2 text-[11px] font-semibold uppercase tracking-wider text-muted-foreground">
                  Select a Support Topic
                </p>
                <div className="flex flex-wrap gap-2">
                  {SUPPORT_TOPIC_CHIPS.map((chip) => (
                    <button
                      key={chip.label}
                      type="button"
                      disabled={sending}
                      onClick={() => void handleSelectTopicChip(chip)}
                      className="rounded-full border border-primary/25 bg-primary/5 px-3.5 py-1.5 text-xs font-semibold text-foreground transition hover:border-primary hover:bg-primary hover:text-primary-foreground disabled:opacity-50"
                    >
                      {chip.label}
                    </button>
                  ))}
                </div>
              </div>
            )}
          </div>
        </div>

        {/* Persisted Conversation Messages */}
        {activeCase &&
          messages.map((msg, idx) => {
            const isCustomer = msg.sender_type === 'customer';
            const isSystem = msg.sender_type === 'system';

            return (
              <div key={msg.id} className="space-y-4">
                {isSystem ? (
                  <div className="mx-auto max-w-md rounded-xl border bg-muted/40 px-3.5 py-2 text-center text-xs text-muted-foreground">
                    {msg.body}
                  </div>
                ) : isCustomer ? (
                  <div className="flex justify-end">
                    <div className="max-w-xl rounded-2xl rounded-tr-xs bg-primary px-4 py-3 text-sm text-primary-foreground shadow-2xs">
                      <div className="mb-1 flex items-center justify-between gap-4 text-[10px] opacity-80">
                        <span className="font-semibold">You</span>
                        <span>
                          {new Date(msg.created_at).toLocaleTimeString([], {
                            hour: '2-digit',
                            minute: '2-digit',
                          })}
                        </span>
                      </div>
                      <p className="whitespace-pre-wrap leading-relaxed">{msg.body}</p>
                    </div>
                  </div>
                ) : (
                  <div className="flex items-start gap-3">
                    <div className="grid size-8 shrink-0 place-items-center rounded-full bg-primary text-primary-foreground shadow-2xs">
                      <Headset className="size-4" />
                    </div>
                    <div className="max-w-xl rounded-2xl rounded-tl-xs border bg-card p-4 text-sm shadow-2xs">
                      <div className="mb-1 flex items-center justify-between gap-4 text-[11px] text-muted-foreground">
                        <span className="font-bold text-primary">Zitro Market Support</span>
                        <span>
                          {new Date(msg.created_at).toLocaleTimeString([], {
                            hour: '2-digit',
                            minute: '2-digit',
                          })}
                        </span>
                      </div>
                      <p className="whitespace-pre-wrap leading-relaxed text-foreground">
                        {msg.body}
                      </p>
                    </div>
                  </div>
                )}

                {/* Automated Support Response & Escalation Options after First Customer Message */}
                {idx === 0 && (
                  <div className="flex items-start gap-3">
                    <div className="grid size-8 shrink-0 place-items-center rounded-full bg-primary text-primary-foreground shadow-2xs">
                      <Headset className="size-4" />
                    </div>
                    <div className="max-w-xl space-y-3.5 rounded-2xl rounded-tl-xs border bg-card p-4 shadow-2xs">
                      <div className="flex items-center justify-between gap-3 text-[11px] text-muted-foreground">
                        <span className="font-bold text-primary">Zitro Market Support</span>
                        <span className="font-mono font-semibold text-foreground">
                          Ref: {activeCase.reference_code}
                        </span>
                      </div>
                      <div className="space-y-1 text-sm">
                        <p className="font-display font-bold text-foreground">
                          Thank you for contacting Zitro Market Support.
                        </p>
                        <p className="text-muted-foreground">
                          We&apos;ve received your message. How would you like to continue?
                        </p>
                      </div>

                      {/* Two Escalation Options (Revealed ONLY after first message) */}
                      <div className="flex flex-wrap gap-2.5 pt-1">
                        <Button
                          type="button"
                          variant="whatsapp"
                          size="sm"
                          className="gap-2 rounded-full"
                          onClick={() => void handleContinueOnWhatsApp()}
                        >
                          <MessageCircle className="size-4" />
                          <span>Continue on WhatsApp</span>
                        </Button>

                        <Button
                          type="button"
                          variant={activeCase.callback_requested ? 'secondary' : 'outline'}
                          size="sm"
                          className="gap-2 rounded-full"
                          onClick={() => setShowCallbackForm((prev) => !prev)}
                        >
                          <PhoneCall className="size-4 text-primary" />
                          <span>
                            {activeCase.callback_requested
                              ? 'Update Callback Number'
                              : 'Request a Call'}
                          </span>
                        </Button>
                      </div>

                      <p className="text-[11px] text-muted-foreground">
                        You can also continue typing below to chat directly in this support conversation.
                      </p>

                      {/* Clean WhatsApp Unavailable Notice if not configured */}
                      {whatsappNotice && !supportWhatsappE164 && (
                        <div className="rounded-xl border border-amber-500/30 bg-amber-500/10 p-3 text-xs text-amber-800 dark:text-amber-300">
                          Direct WhatsApp support handoff is currently offline. Your message has been logged under reference{' '}
                          <strong className="font-mono">{activeCase.reference_code}</strong>—please continue typing in this conversation or click{' '}
                          <strong>Request a Call</strong> and our support desk will reach out to you.
                        </div>
                      )}

                      {/* Callback Request Form */}
                      {showCallbackForm && (
                        <form
                          onSubmit={handleRequestCallSubmit}
                          className="space-y-3 rounded-xl border bg-muted/30 p-3.5 text-xs"
                        >
                          <p className="font-bold text-foreground">
                            Request a Support Phone Callback
                          </p>
                          <div className="grid gap-2.5 sm:grid-cols-2">
                            <div className="space-y-1">
                              <Label htmlFor="cb-phone" className="text-xs">
                                Phone Number *
                              </Label>
                              <Input
                                id="cb-phone"
                                type="tel"
                                value={callbackPhone}
                                onChange={(e) => setCallbackPhone(e.target.value)}
                                placeholder="+234 800 000 0000"
                                required
                                className="h-8 text-xs"
                              />
                            </div>
                            <div className="space-y-1">
                              <Label htmlFor="cb-name" className="text-xs">
                                Your Name (optional)
                              </Label>
                              <Input
                                id="cb-name"
                                value={callbackName}
                                onChange={(e) => setCallbackName(e.target.value)}
                                placeholder="Full name or business name"
                                className="h-8 text-xs"
                              />
                            </div>
                          </div>
                          <div className="space-y-1">
                            <Label htmlFor="cb-context" className="text-xs">
                              Best Time to Call / Short Note (optional)
                            </Label>
                            <Input
                              id="cb-context"
                              value={callbackContext}
                              onChange={(e) => setCallbackContext(e.target.value)}
                              placeholder="e.g. Available between 10am and 4pm"
                              className="h-8 text-xs"
                            />
                          </div>
                          <div className="flex items-center gap-2">
                            <Button type="submit" size="sm" disabled={submittingCallback}>
                              {submittingCallback ? 'Submitting…' : 'Confirm Callback Request'}
                            </Button>
                            <Button
                              type="button"
                              size="sm"
                              variant="ghost"
                              onClick={() => setShowCallbackForm(false)}
                            >
                              Cancel
                            </Button>
                          </div>
                        </form>
                      )}

                      {/* Callback Confirmation State */}
                      {activeCase.callback_requested && (
                        <div className="flex items-start gap-2.5 rounded-xl border border-emerald-500/30 bg-emerald-500/10 p-3.5 text-xs">
                          <CheckCircle2 className="mt-0.5 size-4 shrink-0 text-emerald-600" />
                          <div className="space-y-0.5">
                            <p className="font-bold text-foreground">
                              {activeCase.callback_completed_at
                                ? 'Callback completed by Zitro Market Support.'
                                : 'Your callback request has been received.'}
                            </p>
                            <p className="text-muted-foreground">
                              {activeCase.callback_completed_at
                                ? `Completed on ${new Date(activeCase.callback_completed_at).toLocaleString()}.`
                                : `Our team will contact you soon at ${activeCase.callback_phone || activeCase.contact_phone}.`}
                            </p>
                          </div>
                        </div>
                      )}
                    </div>
                  </div>
                )}
              </div>
            );
          })}

        <div ref={threadEndRef} />
      </div>

      {/* =====================================================================
          BOTTOM MESSAGE COMPOSER
          ===================================================================== */}
      <form
        onSubmit={handleSendComposerMessage}
        className="flex items-center gap-2 rounded-b-2xl border bg-card p-3 shadow-xs"
      >
        <Input
          aria-label="Type your message"
          value={composerText}
          onChange={(e) => setComposerText(e.target.value)}
          placeholder="Type your message..."
          disabled={sending || activeCase?.status === 'closed'}
          className="flex-1 text-sm"
        />
        <Button
          type="submit"
          disabled={sending || !composerText.trim() || activeCase?.status === 'closed'}
          className="gap-1.5 px-4"
        >
          <Send className="size-4" />
          <span>{sending ? 'Sending…' : 'Send'}</span>
        </Button>
      </form>

      {activeCase?.status === 'resolved' && (
        <p className="mt-2 flex items-center justify-center gap-1.5 text-center text-xs text-muted-foreground">
          <Clock className="size-3.5 text-primary" />
          <span>
            This support case is marked as resolved. Sending a follow-up message above will automatically reopen it.
          </span>
        </p>
      )}
    </main>
  );
}
