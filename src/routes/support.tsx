import { createFileRoute, Link } from '@tanstack/react-router';
import { queryOptions, useQuery, useQueryClient, useSuspenseQuery } from '@tanstack/react-query';
import { useState } from 'react';
import {
  BookOpen,
  CheckCircle2,
  ChevronDown,
  ChevronRight,
  Clock,
  HeadphonesIcon,
  HelpCircle,
  MessageCircle,
  PhoneCall,
  Search,
  Send,
  ShieldCheck,
} from 'lucide-react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Textarea } from '@/components/ui/textarea';
import { Label } from '@/components/ui/label';
import { buildSeoHead } from '@/lib/seo';
import { buildBreadcrumbJsonLd } from '@/lib/structured-data';
import {
  FAQ_CATEGORIES,
  GUIDE_CATEGORIES,
  getSupportPublicContentFn,
  type SupportGuideRow,
} from '@/lib/support.functions';
import { useAuth } from '@/lib/auth';
import { useMySeller } from '@/lib/seller';
import { supabase } from '@/integrations/supabase/client';
import { getTelemetrySessionId } from '@/lib/telemetry';
import { fmtDate } from '@/lib/admin';

const supportPublicQuery = queryOptions({
  queryKey: ['support-public-content'],
  queryFn: () => getSupportPublicContentFn(),
  staleTime: 60_000,
});

export const Route = createFileRoute('/support')({
  loader: ({ context }) => context.queryClient.ensureQueryData(supportPublicQuery),
  head: ({ loaderData }) => {
    const faqs = loaderData?.faqs ?? [];
    const faqJsonLd =
      faqs.length > 0
        ? {
            '@context': 'https://schema.org',
            '@type': 'FAQPage',
            mainEntity: faqs.slice(0, 30).map((f) => ({
              '@type': 'Question',
              name: f.question,
              acceptedAnswer: {
                '@type': 'Answer',
                text: f.answer,
              },
            })),
          }
        : null;

    const breadcrumbs = buildBreadcrumbJsonLd([
      { name: 'Home', path: '/' },
      { name: 'Customer Support & Marketplace Guide', path: '/support' },
    ]);

    return buildSeoHead({
      title: 'Customer Support Centre & Marketplace Guide',
      description:
        'Get help on Zitro Market. Browse Frequently Asked Questions, read the Marketplace Guide for buyers, product sellers, and service providers, or start a support conversation.',
      path: '/support',
      jsonLd: [...(faqJsonLd ? [faqJsonLd] : []), ...(breadcrumbs ? [breadcrumbs] : [])],
    });
  },
  component: CustomerSupportPage,
});

function CustomerSupportPage() {
  const { data } = useSuspenseQuery(supportPublicQuery);
  const { user } = useAuth();
  const { data: mySeller } = useMySeller(user?.id);

  const [activeArea, setActiveArea] = useState<'faq' | 'guide' | 'contact'>('faq');
  const [searchFilter, setSearchFilter] = useState('');
  const [selectedFaqCat, setSelectedFaqCat] = useState<string>('all');
  const [openFaqId, setOpenFaqId] = useState<string | null>(data.faqs[0]?.id ?? null);
  const [selectedGuide, setSelectedGuide] = useState<SupportGuideRow | null>(data.guides[0] ?? null);

  // Support conversation state
  const [conversationStarted, setConversationStarted] = useState(false);
  const [topic, setTopic] = useState('general');
  const [subject, setSubject] = useState('');
  const [initialMessage, setInitialMessage] = useState('');
  const [contactName, setContactName] = useState('');
  const [contactEmail, setContactEmail] = useState(user?.email ?? '');
  const [contactPhone, setContactPhone] = useState(mySeller?.whatsapp_e164 ?? '');
  const [submittingCase, setSubmittingCase] = useState(false);

  // Active created case state
  const [activeCase, setActiveCase] = useState<{
    id: string;
    reference_code: string;
    initial_message: string;
    preferred_contact_method: string;
    status: string;
  } | null>(null);
  const [showCallbackForm, setShowCallbackForm] = useState(false);
  const [callbackPhone, setCallbackPhone] = useState(mySeller?.whatsapp_e164 ?? '');
  const [callbackName, setCallbackName] = useState(mySeller?.store?.display_name ?? '');
  const [callbackNotes, setCallbackNotes] = useState('');
  const [callbackConfirmed, setCallbackConfirmed] = useState(false);
  const [whatsappUnavailableNotice, setWhatsappUnavailableNotice] = useState(false);
  const [busyPref, setBusyPref] = useState(false);

  const qc = useQueryClient();

  const normalizedSearch = searchFilter.trim().toLowerCase();

  const filteredFaqs = data.faqs.filter((f) => {
    if (selectedFaqCat !== 'all' && f.category !== selectedFaqCat) return false;
    if (!normalizedSearch) return true;
    return (
      f.question.toLowerCase().includes(normalizedSearch) ||
      f.answer.toLowerCase().includes(normalizedSearch)
    );
  });

  const filteredGuides = data.guides.filter((g) => {
    if (!normalizedSearch) return true;
    return (
      g.heading.toLowerCase().includes(normalizedSearch) ||
      (g.short_description ?? '').toLowerCase().includes(normalizedSearch) ||
      g.body_content.toLowerCase().includes(normalizedSearch)
    );
  });

  const handleStartConversation = () => {
    setActiveArea('contact');
    setConversationStarted(true);
    setActiveCase(null);
    setCallbackConfirmed(false);
    setShowCallbackForm(false);
    setWhatsappUnavailableNotice(false);
  };

  const handleCreateSupportCase = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!initialMessage.trim()) {
      toast.error('Please enter your support message.');
      return;
    }
    setSubmittingCase(true);
    try {
      const sessionId = getTelemetrySessionId();
      const { data: res, error } = await (supabase.rpc as any)('create_support_case', {
        p_message: initialMessage.trim(),
        p_category: topic,
        p_subject: subject.trim() || null,
        p_contact_name: (contactName.trim() || mySeller?.store?.display_name) ?? null,
        p_contact_email: (contactEmail.trim() || user?.email) ?? null,
        p_contact_phone: (contactPhone.trim() || mySeller?.whatsapp_e164) ?? null,
        p_session_id: sessionId,
      });
      if (error) throw error;
      setActiveCase({
        id: res.id,
        reference_code: res.reference_code,
        initial_message: initialMessage.trim(),
        preferred_contact_method: 'in_app',
        status: res.status,
      });
      if (res.contact_phone && !callbackPhone) {
        setCallbackPhone(res.contact_phone);
      }
      if (res.contact_name && !callbackName) {
        setCallbackName(res.contact_name);
      }
      if (user) {
        void qc.invalidateQueries({ queryKey: ['my-support-cases', user.id] });
      }
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Could not create support request');
    } finally {
      setSubmittingCase(false);
    }
  };

  const handleContinueOnWhatsApp = async () => {
    if (!activeCase) return;
    setBusyPref(true);
    setWhatsappUnavailableNotice(false);
    try {
      const sessionId = getTelemetrySessionId();
      const { data: prefRes } = await (supabase.rpc as any)('update_support_case_preference', {
        p_case_id: activeCase.id,
        p_method: 'whatsapp',
        p_session_id: sessionId,
      });
      setActiveCase((prev) => (prev ? { ...prev, preferred_contact_method: 'whatsapp' } : prev));
      if (user) {
        void qc.invalidateQueries({ queryKey: ['my-support-cases', user.id] });
      }

      const configuredWa = prefRes?.support_whatsapp_e164 || data.supportWhatsappE164;
      if (configuredWa && /^\+?[1-9]\d{7,14}$/.test(String(configuredWa).replace(/[\s().-]/g, ''))) {
        const cleanPhone = String(configuredWa).replace(/[^\d]/g, '');
        const text = [
          `Hello Zitro Market Support,`,
          `Support Reference: ${activeCase.reference_code}`,
          `Topic: ${topic}`,
          `Message: ${activeCase.initial_message}`,
        ].join('\n');
        window.open(`https://wa.me/${cleanPhone}?text=${encodeURIComponent(text)}`, '_blank', 'noopener,noreferrer');
      } else {
        setWhatsappUnavailableNotice(true);
      }
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Could not update preference');
    } finally {
      setBusyPref(false);
    }
  };

  const handleRequestCallbackSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!activeCase) return;
    if (!callbackPhone.trim()) {
      toast.error('Please enter a valid phone number so our support team can call you.');
      return;
    }
    setBusyPref(true);
    try {
      const sessionId = getTelemetrySessionId();
      const { error } = await (supabase.rpc as any)('update_support_case_preference', {
        p_case_id: activeCase.id,
        p_method: 'callback',
        p_session_id: sessionId,
        p_callback_phone: callbackPhone.trim(),
        p_callback_name: callbackName.trim() || null,
        p_callback_context: callbackNotes.trim() || null,
      });
      if (error) throw error;
      setCallbackConfirmed(true);
      setActiveCase((prev) =>
        prev ? { ...prev, preferred_contact_method: 'callback', status: 'awaiting_support' } : prev
      );
      if (user) {
        void qc.invalidateQueries({ queryKey: ['my-support-cases', user.id] });
      }
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Could not submit callback request');
    } finally {
      setBusyPref(false);
    }
  };

  return (
    <main className="mx-auto max-w-5xl px-4 pb-24 pt-6">
      {/* Support Centre Hero Header */}
      <section className="rounded-3xl border bg-card p-6 shadow-xs md:p-8">
        <div className="flex flex-col gap-4 md:flex-row md:items-center md:justify-between">
          <div className="space-y-2">
            <span className="inline-flex items-center gap-1.5 rounded-full bg-primary/10 px-3 py-1 text-xs font-bold text-primary">
              <HeadphonesIcon className="size-3.5" />
              <span>Zitro Market Customer Support Centre</span>
            </span>
            <h1 className="font-display text-2xl font-extrabold md:text-3xl">
              How can we help you on Zitro Market?
            </h1>
            <p className="max-w-2xl text-sm text-muted-foreground">
              Find clear answers on buying, selling, service provider profiles, subscriptions, and business verification — or start a support conversation with our team.
            </p>
          </div>
          <div className="shrink-0">
            <Button onClick={handleStartConversation} className="gap-2 font-bold">
              <MessageCircle className="size-4" />
              <span>Start a Support Conversation</span>
            </Button>
          </div>
        </div>

        {/* Search Filter Input */}
        <div className="relative mt-5 max-w-xl">
          <Search className="absolute left-3.5 top-1/2 -translate-y-1/2 size-4 text-muted-foreground" />
          <Input
            value={searchFilter}
            onChange={(e) => setSearchFilter(e.target.value)}
            placeholder="Search FAQs and Marketplace Guides (e.g. showroom, WhatsApp, subscription, verification)…"
            aria-label="Search Customer Support"
            className="h-11 rounded-full pl-10 pr-4 text-sm"
          />
        </div>

        {/* 3 Support Area Navigation Tabs */}
        <div className="mt-6 flex flex-wrap gap-2 border-t pt-5">
          <button
            type="button"
            onClick={() => setActiveArea('faq')}
            className={`inline-flex items-center gap-2 rounded-full px-4 py-2 text-xs font-bold transition ${
              activeArea === 'faq'
                ? 'bg-primary text-primary-foreground shadow-xs'
                : 'bg-secondary text-muted-foreground hover:text-foreground'
            }`}
          >
            <HelpCircle className="size-4" />
            <span>1. Frequently Asked Questions ({data.faqs.length})</span>
          </button>

          <button
            type="button"
            onClick={() => setActiveArea('guide')}
            className={`inline-flex items-center gap-2 rounded-full px-4 py-2 text-xs font-bold transition ${
              activeArea === 'guide'
                ? 'bg-primary text-primary-foreground shadow-xs'
                : 'bg-secondary text-muted-foreground hover:text-foreground'
            }`}
          >
            <BookOpen className="size-4" />
            <span>2. Marketplace Guide &amp; Policies ({data.guides.length})</span>
          </button>

          <button
            type="button"
            onClick={() => {
              setActiveArea('contact');
              setConversationStarted(true);
            }}
            className={`inline-flex items-center gap-2 rounded-full px-4 py-2 text-xs font-bold transition ${
              activeArea === 'contact'
                ? 'bg-primary text-primary-foreground shadow-xs'
                : 'bg-secondary text-muted-foreground hover:text-foreground'
            }`}
          >
            <HeadphonesIcon className="size-4" />
            <span>3. Contact Support</span>
          </button>
        </div>
      </section>

      {/* ==================================================================== */}
      {/* AREA 1: FREQUENTLY ASKED QUESTIONS                                   */}
      {/* ==================================================================== */}
      {activeArea === 'faq' && (
        <section aria-label="Frequently Asked Questions" className="mt-6 space-y-5">
          {/* Category Filter Chips */}
          <div className="flex flex-wrap gap-1.5">
            <button
              type="button"
              onClick={() => setSelectedFaqCat('all')}
              className={`rounded-full px-3 py-1.5 text-xs font-semibold transition ${
                selectedFaqCat === 'all'
                  ? 'bg-primary text-primary-foreground'
                  : 'bg-card border text-muted-foreground hover:text-foreground'
              }`}
            >
              All Topics ({data.faqs.length})
            </button>
            {FAQ_CATEGORIES.map((cat) => {
              const count = data.faqs.filter((f) => f.category === cat.key).length;
              return (
                <button
                  key={cat.key}
                  type="button"
                  onClick={() => setSelectedFaqCat(cat.key)}
                  className={`rounded-full px-3 py-1.5 text-xs font-semibold transition ${
                    selectedFaqCat === cat.key
                      ? 'bg-primary text-primary-foreground'
                      : 'bg-card border text-muted-foreground hover:text-foreground'
                  }`}
                >
                  {cat.label} ({count})
                </button>
              );
            })}
          </div>

          {/* Grouped FAQ Sections */}
          {FAQ_CATEGORIES.filter((cat) => selectedFaqCat === 'all' || selectedFaqCat === cat.key).map((cat) => {
            const catFaqs = filteredFaqs.filter((f) => f.category === cat.key);
            if (catFaqs.length === 0) return null;
            return (
              <div key={cat.key} className="rounded-2xl border bg-card p-5 shadow-2xs">
                <div className="mb-3 border-b pb-3">
                  <h2 className="font-display text-lg font-extrabold">{cat.label}</h2>
                  <p className="text-xs text-muted-foreground">{cat.description}</p>
                </div>
                <div className="divide-y">
                  {catFaqs.map((faq) => {
                    const isOpen = openFaqId === faq.id;
                    return (
                      <div key={faq.id} className="py-3">
                        <button
                          type="button"
                          aria-expanded={isOpen}
                          onClick={() => setOpenFaqId(isOpen ? null : faq.id)}
                          className="flex w-full items-center justify-between gap-3 text-left text-sm font-bold text-foreground hover:text-primary"
                        >
                          <span>{faq.question}</span>
                          {isOpen ? (
                            <ChevronDown className="size-4 shrink-0 text-primary" />
                          ) : (
                            <ChevronRight className="size-4 shrink-0 text-muted-foreground" />
                          )}
                        </button>
                        {isOpen && (
                          <p className="mt-2.5 whitespace-pre-wrap text-sm leading-relaxed text-muted-foreground">
                            {faq.answer}
                          </p>
                        )}
                      </div>
                    );
                  })}
                </div>
              </div>
            );
          })}

          {filteredFaqs.length === 0 && (
            <div className="rounded-2xl border bg-card p-10 text-center">
              <p className="font-semibold">No FAQ entries match "{searchFilter}"</p>
              <p className="mt-1 text-xs text-muted-foreground">
                Try clearing your filter or start a support conversation with our team.
              </p>
              <Button variant="outline" size="sm" className="mt-4" onClick={handleStartConversation}>
                Start a Support Conversation
              </Button>
            </div>
          )}
        </section>
      )}

      {/* ==================================================================== */}
      {/* AREA 2: MARKETPLACE GUIDE & PLATFORM POLICIES                        */}
      {/* ==================================================================== */}
      {activeArea === 'guide' && (
        <section aria-label="Marketplace Guide and Policies" className="mt-6 grid gap-6 md:grid-cols-12">
          {/* Guide Sidebar */}
          <div className="space-y-2 md:col-span-5">
            <h2 className="px-1 text-xs font-bold uppercase tracking-wider text-muted-foreground">
              Official Platform Guides ({filteredGuides.length})
            </h2>
            {filteredGuides.map((g) => {
              const isSelected = selectedGuide?.id === g.id;
              const catLabel =
                GUIDE_CATEGORIES.find((c) => c.key === g.category)?.label ?? g.category;
              return (
                <button
                  key={g.id}
                  type="button"
                  onClick={() => setSelectedGuide(g)}
                  className={`w-full rounded-xl border p-4 text-left transition ${
                    isSelected
                      ? 'border-primary bg-primary/5 shadow-xs'
                      : 'bg-card hover:border-primary/40'
                  }`}
                >
                  <span className="inline-block rounded bg-secondary px-2 py-0.5 text-[10px] font-bold uppercase text-muted-foreground">
                    {catLabel}
                  </span>
                  <h3 className="mt-1.5 font-display text-sm font-bold text-foreground">{g.heading}</h3>
                  {g.short_description && (
                    <p className="mt-1 line-clamp-2 text-xs text-muted-foreground">{g.short_description}</p>
                  )}
                </button>
              );
            })}
          </div>

          {/* Guide Reader */}
          <div className="md:col-span-7">
            {selectedGuide ? (
              <article className="rounded-2xl border bg-card p-6 shadow-2xs">
                <span className="inline-block rounded-full bg-primary/10 px-3 py-0.5 text-xs font-bold text-primary">
                  {GUIDE_CATEGORIES.find((c) => c.key === selectedGuide.category)?.label ??
                    selectedGuide.category}
                </span>
                <h2 className="mt-2 font-display text-xl font-extrabold md:text-2xl">
                  {selectedGuide.heading}
                </h2>
                {selectedGuide.short_description && (
                  <p className="mt-2 border-b pb-4 text-sm font-medium text-muted-foreground">
                    {selectedGuide.short_description}
                  </p>
                )}
                <div className="mt-4 space-y-3 whitespace-pre-wrap text-sm leading-relaxed text-foreground/90">
                  {selectedGuide.body_content}
                </div>
                <div className="mt-6 flex flex-wrap items-center justify-between gap-3 border-t pt-4">
                  <span className="text-xs text-muted-foreground">
                    Need additional assistance with this topic?
                  </span>
                  <Button size="sm" variant="outline" onClick={handleStartConversation}>
                    Contact Support
                  </Button>
                </div>
              </article>
            ) : (
              <div className="rounded-2xl border bg-card p-10 text-center text-sm text-muted-foreground">
                Select a guide from the list to read.
              </div>
            )}
          </div>
        </section>
      )}

      {/* ==================================================================== */}
      {/* AREA 3: CONTACT SUPPORT & CONVERSATION FLOW                          */}
      {/* ==================================================================== */}
      {activeArea === 'contact' && (
        <section aria-label="Contact Support" className="mt-6 grid gap-6 md:grid-cols-12">
          <div className="space-y-6 md:col-span-7">
            <div className="rounded-2xl border bg-card p-6 shadow-2xs">
              <div className="flex items-center gap-2.5 border-b pb-4">
                <div className="grid size-10 place-items-center rounded-full bg-primary/15 text-primary">
                  <HeadphonesIcon className="size-5" />
                </div>
                <div>
                  <h2 className="font-display text-lg font-extrabold">Zitro Market Support Desk</h2>
                  <p className="text-xs text-muted-foreground">
                    Every support conversation creates a tracked support case for our team.
                  </p>
                </div>
              </div>

              {!conversationStarted ? (
                <div className="py-8 text-center space-y-4">
                  <p className="text-sm text-muted-foreground">
                    Click below to start a conversation with Zitro Market Support.
                  </p>
                  <Button onClick={() => setConversationStarted(true)} className="gap-2 font-bold">
                    <MessageCircle className="size-4" />
                    <span>Start a Support Conversation</span>
                  </Button>
                </div>
              ) : (
                <div className="mt-5 space-y-5">
                  {/* Step 2: Automated Support Greeting Bubble */}
                  <div className="rounded-2xl rounded-tl-xs border bg-secondary/50 p-4 text-sm">
                    <p className="text-xs font-bold text-primary mb-1">Zitro Market Support</p>
                    <p className="font-medium text-foreground">
                      Hello! Welcome to Zitro Market Support. How can we help you today?
                    </p>
                  </div>

                  {/* Step 3: Initial Message Form (before case is created) */}
                  {!activeCase ? (
                    <form onSubmit={handleCreateSupportCase} className="space-y-4">
                      <div className="grid gap-3 sm:grid-cols-2">
                        <div className="space-y-1.5">
                          <Label htmlFor="support-topic">Topic</Label>
                          <select
                            id="support-topic"
                            value={topic}
                            onChange={(e) => setTopic(e.target.value)}
                            className="h-10 w-full rounded-md border border-input bg-background px-3 text-sm"
                          >
                            <option value="general">General Inquiry</option>
                            <option value="buying">Buying &amp; Orders</option>
                            <option value="selling">Selling &amp; Showrooms</option>
                            <option value="subscription">Subscriptions &amp; Receipts</option>
                            <option value="verification">Business Verification</option>
                            <option value="report_issue">Report a Listing or Seller</option>
                            <option value="technical">Technical Issue</option>
                          </select>
                        </div>
                        <div className="space-y-1.5">
                          <Label htmlFor="support-subject">Subject (optional)</Label>
                          <Input
                            id="support-subject"
                            value={subject}
                            onChange={(e) => setSubject(e.target.value)}
                            placeholder="Brief summary of your question"
                          />
                        </div>
                      </div>

                      {!user && (
                        <div className="grid gap-3 sm:grid-cols-3">
                          <div className="space-y-1.5">
                            <Label htmlFor="support-name">Your Name</Label>
                            <Input
                              id="support-name"
                              value={contactName}
                              onChange={(e) => setContactName(e.target.value)}
                              placeholder="Full name"
                              required
                            />
                          </div>
                          <div className="space-y-1.5">
                            <Label htmlFor="support-email">Email Address</Label>
                            <Input
                              id="support-email"
                              type="email"
                              value={contactEmail}
                              onChange={(e) => setContactEmail(e.target.value)}
                              placeholder="you@example.com"
                            />
                          </div>
                          <div className="space-y-1.5">
                            <Label htmlFor="support-phone">Phone / WhatsApp</Label>
                            <Input
                              id="support-phone"
                              value={contactPhone}
                              onChange={(e) => setContactPhone(e.target.value)}
                              placeholder="+234..."
                            />
                          </div>
                        </div>
                      )}

                      <div className="space-y-1.5">
                        <Label htmlFor="support-message">Your Message</Label>
                        <Textarea
                          id="support-message"
                          rows={4}
                          value={initialMessage}
                          onChange={(e) => setInitialMessage(e.target.value)}
                          placeholder="Tell us how we can help you today..."
                          required
                        />
                      </div>

                      <Button type="submit" disabled={submittingCase} className="w-full gap-2 font-bold">
                        <Send className="size-4" />
                        <span>{submittingCase ? 'Creating Support Case…' : 'Send Message'}</span>
                      </Button>
                    </form>
                  ) : (
                    /* Step 4 & 5: Case Created + Follow-up Assistance Options */
                    <div className="space-y-4">
                      {/* User's Sent Message Bubble */}
                      <div className="ml-auto max-w-[90%] rounded-2xl rounded-tr-xs bg-primary p-4 text-sm text-primary-foreground">
                        <div className="flex items-center justify-between gap-2 text-[11px] opacity-85 mb-1">
                          <span>You</span>
                          <span className="font-mono font-bold">Case #{activeCase.reference_code}</span>
                        </div>
                        <p className="whitespace-pre-wrap">{activeCase.initial_message}</p>
                      </div>

                      {/* Automated Follow-up Prompt */}
                      <div className="rounded-2xl rounded-tl-xs border bg-secondary/50 p-4 text-sm space-y-3">
                        <p className="text-xs font-bold text-primary">Zitro Market Support</p>
                        <p className="font-medium text-foreground">
                          Your support case <strong>{activeCase.reference_code}</strong> has been recorded. How would you prefer us to assist you?
                        </p>

                        {/* Two Assistance Options */}
                        <div className="grid gap-2.5 pt-1 sm:grid-cols-2">
                          <Button
                            type="button"
                            variant="whatsapp"
                            disabled={busyPref}
                            onClick={() => void handleContinueOnWhatsApp()}
                            className="w-full gap-2 font-bold"
                          >
                            <MessageCircle className="size-4" />
                            <span>Continue on WhatsApp</span>
                          </Button>

                          <Button
                            type="button"
                            variant={showCallbackForm ? 'default' : 'outline'}
                            disabled={busyPref}
                            onClick={() => {
                              setShowCallbackForm(true);
                              setWhatsappUnavailableNotice(false);
                            }}
                            className="w-full gap-2 font-bold"
                          >
                            <PhoneCall className="size-4" />
                            <span>Request a Callback</span>
                          </Button>
                        </div>
                      </div>

                      {/* Clean Fallback Notice if Support WhatsApp is Not Configured */}
                      {whatsappUnavailableNotice && (
                        <div
                          role="status"
                          className="rounded-xl border border-amber-500/30 bg-amber-500/10 p-4 text-xs space-y-2"
                        >
                          <p className="font-bold text-amber-700">
                            Live WhatsApp handoff is currently offline
                          </p>
                          <p className="text-muted-foreground">
                            Your support case <strong>{activeCase.reference_code}</strong> is safely recorded in the Zitro Market Support Command Center and our team will respond directly. You can also click <strong>Request a Callback</strong> above to leave your phone number for a direct call.
                          </p>
                        </div>
                      )}

                      {/* Option B: Callback Request Form & Confirmation */}
                      {showCallbackForm && !callbackConfirmed && (
                        <form
                          onSubmit={handleRequestCallbackSubmit}
                          className="rounded-xl border bg-muted/20 p-4 space-y-3"
                        >
                          <h3 className="font-display text-sm font-bold flex items-center gap-1.5">
                            <PhoneCall className="size-4 text-primary" />
                            <span>Request a Support Callback (Case #{activeCase.reference_code})</span>
                          </h3>
                          <div className="grid gap-3 sm:grid-cols-2">
                            <div className="space-y-1">
                              <Label htmlFor="cb-phone">Phone Number (required)</Label>
                              <Input
                                id="cb-phone"
                                value={callbackPhone}
                                onChange={(e) => setCallbackPhone(e.target.value)}
                                placeholder="+234 800 000 0000"
                                required
                              />
                            </div>
                            <div className="space-y-1">
                              <Label htmlFor="cb-name">Your Name</Label>
                              <Input
                                id="cb-name"
                                value={callbackName}
                                onChange={(e) => setCallbackName(e.target.value)}
                                placeholder="Your name"
                              />
                            </div>
                          </div>
                          <div className="space-y-1">
                            <Label htmlFor="cb-notes">Preferred Time or Additional Notes (optional)</Label>
                            <Input
                              id="cb-notes"
                              value={callbackNotes}
                              onChange={(e) => setCallbackNotes(e.target.value)}
                              placeholder="e.g. Weekdays between 10am and 4pm WAT"
                            />
                          </div>
                          <Button type="submit" disabled={busyPref} className="w-full gap-2 font-bold">
                            <PhoneCall className="size-4" />
                            <span>{busyPref ? 'Submitting…' : 'Confirm Callback Request'}</span>
                          </Button>
                        </form>
                      )}

                      {callbackConfirmed && (
                        <div
                          role="status"
                          className="flex items-start gap-2.5 rounded-xl border border-emerald-500/30 bg-emerald-500/10 p-4 text-sm text-emerald-800"
                        >
                          <CheckCircle2 className="mt-0.5 size-5 shrink-0 text-emerald-600" />
                          <div>
                            <p className="font-bold">
                              Your callback request has been received. Our support team will contact you soon.
                            </p>
                            <p className="mt-1 text-xs text-muted-foreground">
                              Reference: <strong>{activeCase.reference_code}</strong> · Phone: <strong>{callbackPhone}</strong>
                            </p>
                          </div>
                        </div>
                      )}

                      <div className="pt-2 text-right">
                        <Button
                          variant="ghost"
                          size="sm"
                          onClick={() => {
                            setActiveCase(null);
                            setInitialMessage('');
                            setSubject('');
                            setCallbackConfirmed(false);
                            setShowCallbackForm(false);
                            setWhatsappUnavailableNotice(false);
                          }}
                        >
                          Start another conversation
                        </Button>
                      </div>
                    </div>
                  )}
                </div>
              )}
            </div>
          </div>

          {/* Right Column: Authenticated User's Support Cases & Quick Info */}
          <div className="space-y-5 md:col-span-5">
            {user ? (
              <MySupportCasesPanel userId={user.id} />
            ) : (
              <div className="rounded-2xl border bg-card p-5 space-y-3">
                <h3 className="font-display text-base font-bold">Track Your Support Cases</h3>
                <p className="text-xs text-muted-foreground">
                  Sign in to view your past support conversations, read replies from our support team, and send follow-up messages.
                </p>
                <Button asChild variant="outline" size="sm">
                  <Link to="/auth" search={{ redirect: '/support' }}>
                    Sign in to view cases
                  </Link>
                </Button>
              </div>
            )}

            <div className="rounded-2xl border bg-card p-5 space-y-3 text-xs text-muted-foreground">
              <div className="flex items-center gap-2 font-bold text-foreground">
                <ShieldCheck className="size-4 text-primary" />
                <span>Zitro Market Safety Reminder</span>
              </div>
              <p>
                Zitro Market support representatives will never ask for your account password or private banking PIN. Always verify seller details and keep order communications documented.
              </p>
            </div>
          </div>
        </section>
      )}
    </main>
  );
}

function MySupportCasesPanel({ userId }: { userId: string }) {
  const qc = useQueryClient();
  const [selectedCaseId, setSelectedCaseId] = useState<string | null>(null);
  const [replyText, setReplyText] = useState('');
  const [sendingReply, setSendingReply] = useState(false);

  const { data: cases = [], isLoading } = useQuery({
    queryKey: ['my-support-cases', userId],
    queryFn: async () => {
      const { data, error } = await (supabase.from as any)('support_cases')
        .select('id,reference_code,category,subject,status,preferred_contact_method,callback_requested,created_at,updated_at')
        .eq('user_id', userId)
        .order('created_at', { ascending: false })
        .limit(20);
      if (error) throw error;
      return data ?? [];
    },
  });

  const { data: messages = [] } = useQuery({
    queryKey: ['my-support-case-messages', selectedCaseId],
    enabled: Boolean(selectedCaseId),
    queryFn: async () => {
      const { data, error } = await (supabase.from as any)('support_case_messages')
        .select('id,sender_type,body,created_at')
        .eq('case_id', selectedCaseId)
        .eq('is_internal_note', false)
        .order('created_at', { ascending: true });
      if (error) throw error;
      return data ?? [];
    },
  });

  const handleSendReply = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!selectedCaseId || !replyText.trim()) return;
    setSendingReply(true);
    try {
      const { error } = await (supabase.rpc as any)('add_support_case_message', {
        p_case_id: selectedCaseId,
        p_body: replyText.trim(),
        p_is_internal_note: false,
      });
      if (error) throw error;
      setReplyText('');
      void qc.invalidateQueries({ queryKey: ['my-support-case-messages', selectedCaseId] });
      void qc.invalidateQueries({ queryKey: ['my-support-cases', userId] });
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Could not send message');
    } finally {
      setSendingReply(false);
    }
  };

  return (
    <div className="rounded-2xl border bg-card p-5 space-y-4">
      <div className="flex items-center justify-between">
        <h3 className="font-display text-base font-bold">My Support Cases ({cases.length})</h3>
        <Clock className="size-4 text-muted-foreground" />
      </div>

      {isLoading ? (
        <p className="text-xs text-muted-foreground">Loading your support cases…</p>
      ) : cases.length === 0 ? (
        <p className="text-xs text-muted-foreground">
          You have not opened any support cases yet.
        </p>
      ) : (
        <div className="space-y-2.5 max-h-96 overflow-y-auto">
          {cases.map((c: any) => {
            const isSelected = selectedCaseId === c.id;
            return (
              <div key={c.id} className="rounded-xl border p-3 text-xs space-y-2">
                <div className="flex items-center justify-between gap-2">
                  <button
                    type="button"
                    onClick={() => setSelectedCaseId(isSelected ? null : c.id)}
                    className="font-mono font-bold text-primary hover:underline"
                  >
                    {c.reference_code}
                  </button>
                  <span className="rounded-full bg-secondary px-2 py-0.5 text-[10px] font-bold uppercase">
                    {c.status.replace('_', ' ')}
                  </span>
                </div>
                <p className="font-medium text-foreground">
                  {c.subject || c.category} · <span className="text-muted-foreground">{fmtDate(c.created_at)}</span>
                </p>
                <Button
                  type="button"
                  variant="ghost"
                  size="sm"
                  className="h-7 px-2 text-xs"
                  onClick={() => setSelectedCaseId(isSelected ? null : c.id)}
                >
                  {isSelected ? 'Hide thread' : 'View conversation'}
                </Button>

                {isSelected && (
                  <div className="mt-2 space-y-2 border-t pt-2.5">
                    <div className="max-h-48 space-y-2 overflow-y-auto">
                      {messages.map((m: any) => (
                        <div
                          key={m.id}
                          className={`rounded-lg p-2 ${
                            m.sender_type === 'customer'
                              ? 'bg-primary/10 text-foreground'
                              : 'bg-muted text-foreground'
                          }`}
                        >
                          <div className="flex items-center justify-between text-[10px] font-bold text-muted-foreground">
                            <span className="uppercase">{m.sender_type.replace('_', ' ')}</span>
                            <span>{fmtDate(m.created_at)}</span>
                          </div>
                          <p className="mt-1 whitespace-pre-wrap">{m.body}</p>
                        </div>
                      ))}
                    </div>

                    {c.status !== 'closed' && (
                      <form onSubmit={handleSendReply} className="flex gap-1.5 pt-1">
                        <Input
                          value={replyText}
                          onChange={(e) => setReplyText(e.target.value)}
                          placeholder="Write a follow-up reply…"
                          className="h-8 text-xs"
                        />
                        <Button type="submit" size="sm" disabled={sendingReply} className="h-8 px-3 text-xs">
                          Reply
                        </Button>
                      </form>
                    )}
                  </div>
                )}
              </div>
            );
          })}
        </div>
      )}
    </div>
  );
}
