import { createFileRoute, Link } from '@tanstack/react-router';
import { useState } from 'react';
import { queryOptions, useQuery, useSuspenseQuery } from '@tanstack/react-query';
import {
  ArrowRight,
  BookOpen,
  ChevronDown,
  Headset,
  HelpCircle,
  MessageSquare,
} from 'lucide-react';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/lib/auth';
import { Button } from '@/components/ui/button';
import { buildSeoHead } from '@/lib/seo';
import { getTelemetrySessionId } from '@/lib/telemetry';
import {
  FAQ_CATEGORIES,
  GUIDE_CATEGORIES,
  getSupportPublicContentFn,
  type SupportGuideRow,
} from '@/lib/support.functions';

const supportContentQuery = () =>
  queryOptions({
    queryKey: ['support-public-content'],
    queryFn: () => getSupportPublicContentFn(),
    staleTime: 60_000,
  });

export const Route = createFileRoute('/support')({
  loader: ({ context }) => context.queryClient.ensureQueryData(supportContentQuery()),
  head: () =>
    buildSeoHead({
      title: 'Customer Support Centre & Marketplace Guide',
      description:
        'Start a support conversation with Zitro Market, explore the Marketplace Guide & Policies, or browse Frequently Asked Questions.',
      path: '/support',
    }),
  component: SupportLandingPage,
});

function SupportLandingPage() {
  const { data } = useSuspenseQuery(supportContentQuery());
  const { user } = useAuth();

  // Check if customer has an existing active conversation to offer quick resume
  const { data: recentCases = [] } = useQuery({
    queryKey: ['customer-support-cases-summary', user?.id ?? 'anon'],
    queryFn: async () => {
      const sessionId = typeof window !== 'undefined' ? getTelemetrySessionId() : '';
      const { data: rows, error } = await (supabase.rpc as any)('list_customer_support_cases', {
        p_session_id: sessionId,
      });
      if (error || !Array.isArray(rows)) return [];
      return rows;
    },
    staleTime: 15_000,
  });

  const activeCase = recentCases.find((c: any) => c.status !== 'closed');

  // Section 2 State: Marketplace Guide & Policies
  const [selectedGuideCategory, setSelectedGuideCategory] = useState<string>('All');
  const [activeGuideId, setActiveGuideId] = useState<string | null>(
    data.guides[0]?.id ?? null
  );

  // Section 3 State: Frequently Asked Questions
  const [selectedFaqCategory, setSelectedFaqCategory] = useState<string>(
    FAQ_CATEGORIES[0]?.key ?? 'Buying & Orders'
  );
  const [openFaqId, setOpenFaqId] = useState<string | null>(null);

  const filteredGuides =
    selectedGuideCategory === 'All'
      ? data.guides
      : data.guides.filter((g) => g.category === selectedGuideCategory);

  const activeGuide: SupportGuideRow | undefined =
    filteredGuides.find((g) => g.id === activeGuideId) ?? filteredGuides[0];

  const filteredFaqs = data.faqs.filter((f) => f.category === selectedFaqCategory);

  return (
    <main className="mx-auto max-w-5xl px-4 py-8 pb-24 space-y-12">
      {/* =====================================================================
          ELEMENT 1: START A SUPPORT CONVERSATION (Dominant Primary Section)
          ===================================================================== */}
      <section
        aria-labelledby="support-hero-heading"
        className="relative overflow-hidden rounded-3xl border border-primary/25 bg-gradient-to-br from-primary/10 via-card to-card p-6 shadow-sm md:p-10"
      >
        <div className="mx-auto max-w-2xl text-center space-y-4">
          <div className="mx-auto inline-flex items-center gap-2 rounded-full border border-primary/20 bg-primary/10 px-3.5 py-1 text-xs font-bold uppercase tracking-wider text-primary">
            <Headset className="size-3.5" />
            <span>Zitro Market Customer Support Centre</span>
          </div>

          <h1
            id="support-hero-heading"
            className="font-display text-2xl font-extrabold tracking-tight text-foreground md:text-4xl"
          >
            Start a Support Conversation
          </h1>

          <p className="mx-auto max-w-xl text-sm leading-relaxed text-muted-foreground md:text-base">
            Need help with buying, selling, your account or using Zitro Market? Start a conversation with our support team and tell us how we can help.
          </p>

          <div className="pt-2 flex flex-col items-center justify-center gap-3 sm:flex-row">
            <Button
              asChild
              size="lg"
              className="group relative gap-2.5 rounded-full px-7 py-6 text-sm font-bold shadow-md transition-all duration-300 hover:-translate-y-0.5 hover:shadow-lg ring-4 ring-primary/15"
            >
              <Link to="/support/chat">
                <span className="relative flex size-2.5">
                  <span className="absolute inline-flex h-full w-full animate-ping rounded-full bg-primary-foreground/75 opacity-75 duration-1000" />
                  <span className="relative inline-flex size-2.5 rounded-full bg-primary-foreground" />
                </span>
                <MessageSquare className="size-4" />
                <span>Start a Support Conversation</span>
                <ArrowRight className="size-4 transition-transform duration-200 group-hover:translate-x-0.5" />
              </Link>
            </Button>

            {activeCase && (
              <Button
                asChild
                variant="outline"
                size="sm"
                className="rounded-full text-xs font-semibold"
              >
                <Link to="/support/chat" search={{ caseId: activeCase.id }}>
                  <span>
                    Resume Conversation ({activeCase.reference_code})
                  </span>
                </Link>
              </Button>
            )}
          </div>
        </div>
      </section>

      {/* =====================================================================
          ELEMENT 2: MARKETPLACE GUIDE & POLICIES
          ===================================================================== */}
      <section aria-labelledby="marketplace-guide-heading" className="space-y-5">
        <div className="flex flex-col gap-3 sm:flex-row sm:items-end sm:justify-between border-b pb-4">
          <div>
            <div className="flex items-center gap-2 text-primary">
              <BookOpen className="size-5" />
              <h2 id="marketplace-guide-heading" className="font-display text-xl font-extrabold text-foreground md:text-2xl">
                Marketplace Guide &amp; Policies
              </h2>
            </div>
            <p className="mt-1 text-xs text-muted-foreground md:text-sm">
              Step-by-step guides on how Zitro Market works, buying, showrooms, subscriptions, verification, and platform policies.
            </p>
          </div>

          <div className="flex flex-wrap gap-1.5">
            <button
              type="button"
              onClick={() => setSelectedGuideCategory('All')}
              className={`rounded-full px-3 py-1 text-xs font-semibold transition ${
                selectedGuideCategory === 'All'
                  ? 'bg-primary text-primary-foreground'
                  : 'bg-secondary text-muted-foreground hover:text-foreground'
              }`}
            >
              All Guides
            </button>
            {GUIDE_CATEGORIES.map((cat) => (
              <button
                key={cat.key}
                type="button"
                onClick={() => setSelectedGuideCategory(cat.key)}
                className={`rounded-full px-3 py-1 text-xs font-semibold transition ${
                  selectedGuideCategory === cat.key
                    ? 'bg-primary text-primary-foreground'
                    : 'bg-secondary text-muted-foreground hover:text-foreground'
                }`}
              >
                {cat.label}
              </button>
            ))}
          </div>
        </div>

        <div className="grid gap-5 md:grid-cols-12">
          {/* Guide Navigation List */}
          <div className="space-y-2 md:col-span-5">
            {filteredGuides.map((guide) => {
              const isSelected = activeGuide?.id === guide.id;
              return (
                <button
                  key={guide.id}
                  type="button"
                  onClick={() => setActiveGuideId(guide.id)}
                  className={`w-full rounded-xl border p-3.5 text-left transition ${
                    isSelected
                      ? 'border-primary bg-primary/5 shadow-2xs'
                      : 'bg-card hover:border-primary/40 hover:bg-muted/20'
                  }`}
                >
                  <span className="inline-block rounded-full bg-secondary px-2 py-0.5 text-[10px] font-bold uppercase tracking-wider text-muted-foreground">
                    {guide.category}
                  </span>
                  <h3 className="mt-1.5 font-display text-sm font-bold text-foreground">
                    {guide.heading}
                  </h3>
                  <p className="mt-1 line-clamp-2 text-xs text-muted-foreground">
                    {guide.short_description}
                  </p>
                </button>
              );
            })}
          </div>

          {/* Active Guide Reader */}
          <div className="md:col-span-7">
            {activeGuide ? (
              <article className="rounded-2xl border bg-card p-6 shadow-2xs space-y-4">
                <div className="border-b pb-4">
                  <span className="rounded-full bg-primary/10 px-2.5 py-0.5 text-xs font-bold text-primary">
                    {activeGuide.category}
                  </span>
                  <h3 className="mt-2 font-display text-xl font-extrabold text-foreground">
                    {activeGuide.heading}
                  </h3>
                  <p className="mt-1 text-xs text-muted-foreground">
                    {activeGuide.short_description}
                  </p>
                </div>

                {activeGuide.media_url && (
                  <img
                    src={activeGuide.media_url}
                    alt={activeGuide.heading}
                    className="max-h-64 w-full rounded-xl object-cover"
                  />
                )}

                <div className="prose prose-sm max-w-none space-y-3 text-sm leading-relaxed text-foreground">
                  {activeGuide.body_content.split('\n\n').map((para, idx) => (
                    <p key={idx} className="whitespace-pre-line">
                      {para}
                    </p>
                  ))}
                </div>
              </article>
            ) : (
              <div className="rounded-2xl border bg-card p-8 text-center text-sm text-muted-foreground">
                Select a guide topic to read full instructions.
              </div>
            )}
          </div>
        </div>
      </section>

      {/* =====================================================================
          ELEMENT 3: FREQUENTLY ASKED QUESTIONS
          ===================================================================== */}
      <section aria-labelledby="support-faq-heading" className="space-y-5">
        <div className="border-b pb-4">
          <div className="flex items-center gap-2 text-primary">
            <HelpCircle className="size-5" />
            <h2 id="support-faq-heading" className="font-display text-xl font-extrabold text-foreground md:text-2xl">
              Frequently Asked Questions
            </h2>
          </div>
          <p className="mt-1 text-xs text-muted-foreground md:text-sm">
            Select a category below to view answers to common questions about Zitro Market.
          </p>
        </div>

        {/* Category Selector */}
        <div className="grid gap-2.5 sm:grid-cols-2 md:grid-cols-3">
          {FAQ_CATEGORIES.map((cat) => {
            const active = selectedFaqCategory === cat.key;
            const count = data.faqs.filter((f) => f.category === cat.key).length;
            return (
              <button
                key={cat.key}
                type="button"
                onClick={() => {
                  setSelectedFaqCategory(cat.key);
                  setOpenFaqId(null);
                }}
                className={`rounded-xl border p-3.5 text-left transition ${
                  active
                    ? 'border-primary bg-primary/5 shadow-2xs'
                    : 'bg-card hover:border-primary/40 hover:bg-muted/20'
                }`}
              >
                <div className="flex items-center justify-between gap-2">
                  <span className="font-display text-sm font-bold text-foreground">
                    {cat.label}
                  </span>
                  <span className="rounded-full bg-secondary px-2 py-0.5 text-[11px] font-bold text-muted-foreground">
                    {count}
                  </span>
                </div>
                <p className="mt-1 line-clamp-2 text-xs text-muted-foreground">
                  {cat.description}
                </p>
              </button>
            );
          })}
        </div>

        {/* Expandable FAQ Accordion */}
        <div className="divide-y rounded-2xl border bg-card shadow-2xs">
          {filteredFaqs.length > 0 ? (
            filteredFaqs.map((faq) => {
              const isOpen = openFaqId === faq.id;
              return (
                <div key={faq.id} className="p-4">
                  <button
                    type="button"
                    aria-expanded={isOpen}
                    onClick={() => setOpenFaqId(isOpen ? null : faq.id)}
                    className="flex w-full items-center justify-between gap-4 text-left font-display text-sm font-bold text-foreground hover:text-primary"
                  >
                    <span>{faq.question}</span>
                    <ChevronDown
                      className={`size-4 shrink-0 text-muted-foreground transition-transform ${
                        isOpen ? 'rotate-180 text-primary' : ''
                      }`}
                    />
                  </button>
                  {isOpen && (
                    <p className="mt-3 text-sm leading-relaxed text-muted-foreground border-t pt-3">
                      {faq.answer}
                    </p>
                  )}
                </div>
              );
            })
          ) : (
            <p className="p-6 text-center text-sm text-muted-foreground">
              No FAQs published in this category yet.
            </p>
          )}
        </div>
      </section>
    </main>
  );
}
