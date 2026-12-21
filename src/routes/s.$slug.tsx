import { createFileRoute, isNotFound, isRedirect, Link, notFound, redirect, useNavigate } from '@tanstack/react-router';
import { useEffect, useState } from 'react';
import { trackPageView, trackWhatsAppInquiry, trackTelephoneInquiry } from '@/lib/telemetry';
import { queryOptions, useInfiniteQuery, useQuery, useSuspenseQuery } from '@tanstack/react-query';
import { BadgeCheck, Calendar, Globe, MapPin, MessageCircle, Phone } from 'lucide-react';
import { getShowroomFn, getShowroomListingsFn, getOwnerInactiveShowroomListingsFn, SHOWROOM_PAGE } from '@/lib/public.functions';
import { buildSeoHead, unavailableHead } from '@/lib/seo';
import { buildShowroomJsonLd, buildBreadcrumbJsonLd } from '@/lib/structured-data';
import { ListingCard } from '@/components/ListingCard';
import { ServiceCard } from '@/components/ServiceCard';
import { Button } from '@/components/ui/button';
import { ShowroomProfileEditor } from '@/components/ShowroomProfileEditor';
import { OwnerProductMenu, type OwnerProductMetrics } from '@/components/OwnerProductMenu';
import { ShowroomVisitorsControl, useSellerAnalytics } from '@/components/ShowroomVisitorsControl';
import { useAuth } from '@/lib/auth';
import { useMySeller } from '@/lib/seller';
import { publicMediaUrl, whatsappLink, normalizeInternationalPhone } from '@/lib/format';

function SocialPlatformIcon({platform}:{platform:'facebook'|'instagram'|'tiktok'|'youtube'}) {
 const p={className:'size-5 shrink-0',viewBox:'0 0 24 24',xmlns:'http://www.w3.org/2000/svg','aria-hidden':true as const};
 if(platform==='facebook') return <svg {...p} viewBox="0 0 24 24" fill="currentColor"><path d="M13.35 21v-8.2h2.76l.41-3.2h-3.17V7.56c0-.93.26-1.56 1.59-1.56h1.7V3.14c-.29-.04-1.3-.14-2.48-.14-2.46 0-4.15 1.5-4.15 4.25V9.6H7.22v3.2h2.79V21h3.34Z"/></svg>;
 if(platform==='instagram') return <svg {...p} fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><rect x="3" y="3" width="18" height="18" rx="5"/><circle cx="12" cy="12" r="4"/><circle cx="17.5" cy="6.5" r="1" fill="currentColor" stroke="none"/></svg>;
 if(platform==='tiktok') return <svg {...p} viewBox="0 0 24 24" fill="currentColor"><path d="M19.6 7.1a6.7 6.7 0 0 1-4.1-4.2V2h-3.7v13.2a2.8 2.8 0 1 1-2.8-2.8c.4 0 .8.1 1.1.2V8.8a6.5 6.5 0 1 0 5.4 6.4V9a10.2 10.2 0 0 0 5 1.3V6.7c-.3.1-.6.2-.9.4Z"/></svg>;
 return <svg {...p} viewBox="0 0 24 24" fill="currentColor"><path d="M23.5 6.2a3 3 0 0 0-2.1-2.1C19.5 3.6 12 3.6 12 3.6s-7.5 0-9.4.5A3 3 0 0 0 .5 6.2 31 31 0 0 0 0 12a31 31 0 0 0 .5 5.8 3 3 0 0 0 2.1 2.1c1.9.5 9.4.5 9.4.5s7.5 0 9.4-.5a3 3 0 0 0 2.1-2.1A31 31 0 0 0 24 12a31 31 0 0 0-.5-5.8Z"/><path fill="#FF0033" d="m9.6 15.5 6.2-3.5-6.2-3.5v7Z"/></svg>;
}
function socialButtonClass(platform:'facebook'|'instagram'|'tiktok'|'youtube') {
 const classes={facebook:'border-transparent bg-[#1877F2] text-white hover:bg-[#166FE5]',instagram:'border-transparent bg-gradient-to-tr from-[#FEDA75] via-[#D62976] to-[#4F5BD5] text-white hover:brightness-95',tiktok:'border-transparent bg-[#010101] text-white hover:bg-[#171717]',youtube:'border-transparent bg-[#FF0033] text-white hover:bg-[#E6002E]'};
 return classes[platform];
}
function CameraPencilIcon({ className = 'size-4' }: { className?: string }) {
  return (
    <svg
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth={2}
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
      className={className}
    >
      {/* Camera body & lens */}
      <path d="M13.5 21H5a2 2 0 0 1-2-2V9a2 2 0 0 1 2-2h2l1.6-2.4A1.5 1.5 0 0 1 9.85 4h3.3a1.5 1.5 0 0 1 1.25.67L15.3 6" />
      <circle cx="10.5" cy="13.5" r="3" />
      {/* Combined pencil badge */}
      <path d="M18.3 13.7a1.5 1.5 0 0 1 2.12 2.12l-3.92 3.93-2.5.45.45-2.5 3.85-4Z" />
    </svg>
  );
}

const showroomQuery = (slug: string) => queryOptions({
  queryKey: ['showroom', slug],
  queryFn: async () => {
    const r = await getShowroomFn({ data: { slug } });
    if (!r) throw notFound();
    if ('redirectToSlug' in r) {
      throw redirect({ to: '/s/$slug', params: { slug: r.redirectToSlug }, statusCode: 301 });
    }
    return r;
  },
  retry: (attempt, error) => !isRedirect(error) && !isNotFound(error) && attempt < 2,
  retryDelay: (attempt) => Math.min(500 * 2 ** attempt, 2_000),
});

export const Route = createFileRoute('/s/$slug')({
  loader: ({ context, params }) => context.queryClient.ensureQueryData(showroomQuery(params.slug)),
  head: ({ loaderData, params }) => {
    if (!loaderData) return unavailableHead('Showroom unavailable');
    if ('lifecycleStatus' in loaderData && loaderData.lifecycleStatus === 'gone') {
      return buildSeoHead({
        title: loaderData.entity?.title ? `${loaderData.entity.title} — Closed` : 'Showroom Closed',
        description: 'This business showroom is permanently closed on Zitro Market.',
        noindex: true,
        follow: true,
      });
    }
    if ('redirectToSlug' in loaderData || !('store' in loaderData)) {
      return unavailableHead('Showroom unavailable');
    }
    const isService = loaderData.seller?.mode === 'service';
    const isEmptyOrInactive = Boolean(loaderData.isEmptyOrInactive);
    const store = loaderData.store;
    const loc = [store.city, store.state].filter(Boolean).join(', ');
    const facetNames = Array.from(
      new Set((loaderData.facets ?? []).map((f: any) => f.category_name).filter(Boolean))
    ).slice(0, 4);
    const fallbackBio = isService
      ? `${store.display_name} is a professional service provider${loc ? ` in ${loc}` : ''} on Zitro Market. Explore portfolio offerings and enquire directly on WhatsApp.`
      : `${store.display_name} is a${loaderData.seller?.is_verified ? ' verified' : ''} business showroom${loc ? ` in ${loc}` : ''} on Zitro Market${facetNames.length ? ` supplying ${facetNames.join(', ')}` : ''}. Browse ${loaderData.productCount || 'published'} products and enquire directly on WhatsApp.`;
    const effectiveBio = store.bio && store.bio.trim().length >= 30 ? store.bio : (store.bio ? `${store.bio} — ${fallbackBio}` : fallbackBio);

    const showroomJsonLd = buildShowroomJsonLd({
      slug: params.slug,
      name: store.display_name,
      description: effectiveBio,
      tagline: store.tagline,
      avatarPath: store.avatar?.storage_path,
      coverPath: store.cover?.storage_path,
      city: store.city,
      state: store.state,
      countryCode: store.country_code || undefined,
    });

    const breadcrumbs = buildBreadcrumbJsonLd([
      { name: 'Home', path: '/' },
      { name: isService ? 'Service Providers' : 'Global Map & Showrooms', path: isService ? '/services' : '/map' },
      { name: store.display_name, path: `/s/${params.slug}` },
    ]);

    return buildSeoHead({
      title: store.display_name,
      description: effectiveBio,
      path: `/s/${params.slug}`,
      image: publicMediaUrl(store.cover?.storage_path ?? store.avatar?.storage_path, 'detail'),
      type: 'profile',
      noindex: isEmptyOrInactive,
      follow: true,
      jsonLd: isEmptyOrInactive ? [] : [showroomJsonLd, ...(breadcrumbs ? [breadcrumbs] : [])],
    });
  },
  pendingComponent: ShowroomSkeleton,
  errorComponent: () => <p role="alert" className="p-10 text-muted-foreground">This page could not load. Please check back shortly.</p>,
  notFoundComponent: () => <p className="p-10">Showroom not found.</p>,
  component: Showroom,
});

function ShowroomSkeleton() {
  return (
    <main className="mx-auto max-w-4xl pb-24" aria-busy="true" aria-label="Loading showroom">
      <div className="h-40 w-full animate-pulse bg-secondary md:h-56" />
      <div className="px-4">
        <div className="relative z-10 -mt-12 mb-3 flex items-end justify-center">
          <div className="size-24 animate-pulse rounded-full border-4 border-background bg-secondary md:size-28" />
        </div>
        <div className="h-7 w-56 animate-pulse rounded bg-secondary" />
        <div className="mt-3 h-4 w-80 max-w-full animate-pulse rounded bg-secondary/70" />
        <div className="mt-6 grid grid-cols-2 gap-3 md:grid-cols-3">
          {Array.from({ length: 4 }).map((_, i) => (
            <div key={i} className="aspect-square animate-pulse rounded-lg border bg-card" />
          ))}
        </div>
      </div>
    </main>
  );
}

function Showroom() {
  const { slug } = Route.useParams();
  const { data } = useSuspenseQuery(showroomQuery(slug));
  if ('lifecycleStatus' in data && data.lifecycleStatus === 'gone') {
    return (
      <main className="mx-auto max-w-3xl px-4 py-16 text-center">
        <h1 className="font-display text-2xl font-extrabold">Showroom Closed</h1>
        <p className="mt-2 text-sm text-muted-foreground">
          This storefront has been closed and is no longer accepting enquiries on Zitro Market.
        </p>
        <div className="mt-6 flex justify-center gap-3">
          <Button asChild variant="default"><Link to="/">Explore Marketplace</Link></Button>
          <Button asChild variant="outline"><Link to="/map">Browse Active Showrooms</Link></Button>
        </div>
      </main>
    );
  }
  if (!('store' in data)) return null;
  return <ActiveShowroomView data={data} slug={slug} />;
}

type ActiveShowroomData = Extract<Awaited<ReturnType<typeof getShowroomFn>>, { store: any }>;

function ActiveShowroomView({ data, slug }: { data: ActiveShowroomData; slug: string }) {
  const navigate = useNavigate();
  const [slugNotice, setSlugNotice] = useState<string | null>(null);
  const { user, loading: authLoading } = useAuth();
  const { data: mySeller, isLoading: sellerLoading } = useMySeller(user?.id);
  const isOwner = !!mySeller && mySeller.id === data.seller.id;
  // Only the actual showroom owner may see or open the profile editor.
  const canEditProfile = isOwner;
  const [editing, setEditing] = useState(false);
  const store = data.store as typeof data.store & { website_url?: string | null; social_platform?: string | null; social_url?: string | null };
  const seller = data.seller;
  const niche = (seller as { niche?: { name: string; slug: string } | null }).niche;
  const cover = store.cover?.storage_path;
  const avatar = publicMediaUrl(store.avatar?.storage_path, 'thumb');
  const location = [store.city, store.state].filter(Boolean).join(', ');
  const subscriptionActive = data.subscriptionActive !== false;

  const memberSinceYear = store.created_at ? new Date(store.created_at).getUTCFullYear() : null;
  const canTrackContact = !authLoading && !sellerLoading && !isOwner;
  const socialPlatform = store.social_platform as 'facebook' | 'instagram' | 'tiktok' | 'youtube' | null;
  const socialLabels = { facebook: 'Facebook', instagram: 'Instagram', tiktok: 'TikTok', youtube: 'YouTube' } as const;

  // Per-product showroom badges must use the same cumulative lifetime window as the visitor count.
  // The shared analytics query refreshes every 30 seconds so new card activity appears without a month reset.
  const { data: ownerAnalytics } = useSellerAnalytics(seller.id, 'lifetime', isOwner);

  // Track showroom visits for non-owners only
  useEffect(() => {
    if (authLoading || (user && sellerLoading)) return;
    if (isOwner) return;
    if (seller?.id) {
      trackPageView({
        entityType: 'showroom',
        entityId: seller.id,
        sellerId: seller.id,
      });
    }
  }, [authLoading, sellerLoading, isOwner, user, seller?.id]);

  return (
    <main className={`mx-auto max-w-4xl pb-24 ${subscriptionActive ? '' : 'grayscale-[0.35]'}`}>
      {/* Cover */}
      <div className="relative h-40 w-full overflow-hidden bg-secondary md:h-56">
        {cover ? (
          <img src={publicMediaUrl(cover, 'detail') ?? ''} alt="" className="h-full w-full object-cover" />
        ) : (
          <div className="h-full w-full bg-ink-glow" />
        )}
      </div>
      {/* Overlapping avatar + identity */}
      <div className="px-4">
        <div className="relative z-10 -mt-12 mb-3 flex items-end justify-center">
          <div className="relative inline-flex">
            <span className="grid size-24 shrink-0 place-items-center overflow-hidden rounded-full border-4 border-background bg-secondary font-display text-2xl font-extrabold text-primary md:size-28">
              {avatar ? <img src={avatar} alt={`${store.display_name} profile photo`} className="h-full w-full object-cover" /> : store.display_name.slice(0, 2).toUpperCase()}
            </span>
            {canEditProfile && (
              <button
                type="button"
                aria-label="Edit profile and profile picture"
                aria-expanded={editing}
                title="Edit profile"
                onClick={() => setEditing(e => !e)}
                className="absolute bottom-0 right-0 z-20 grid size-9 place-items-center rounded-full border-2 border-background bg-primary text-primary-foreground shadow-md transition hover:bg-primary/90 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"
              >
                <CameraPencilIcon className="size-4" />
              </button>
            )}
          </div>
        </div>
        <h1 className="flex items-center gap-2 font-display text-2xl font-extrabold">
          {store.display_name}
          {seller.is_verified && <BadgeCheck className="size-5 text-primary" aria-label="Verified seller" />}
        </h1>
        {store.bio ? (
          <p className="mt-3 max-w-xl text-sm leading-relaxed">{store.bio}</p>
        ) : (
          <p className="mt-3 max-w-xl text-sm leading-relaxed text-muted-foreground">
            {store.display_name} is a{seller.is_verified ? ' verified' : ''}{' '}
            {seller.mode === 'service' ? 'service provider' : 'business showroom'}
            {location ? ` based in ${location}` : ''} on Zitro Market
            {niche ? ` specializing in ${niche.name}` : ''}. Browse published catalogue offerings below and connect directly via WhatsApp for pricing, specifications, and delivery enquiries.
          </p>
        )}
        <div className="mt-2 flex flex-wrap items-center gap-x-4 gap-y-1 text-sm">
          {location && (
            <Link to="/search" rel="nofollow" search={{ q: '', category: '', niche: '', city: store.city ?? '', scope: 'all' }} className="flex items-center gap-1 font-semibold text-primary hover:underline">
              <MapPin className="size-3.5" />{location}
            </Link>
          )}
          {niche && (
            <Link to="/search" rel="nofollow" search={{ q: '', category: '', niche: niche.slug, city: '', scope: 'all' }} className="font-semibold text-primary hover:underline">{niche.name}</Link>
          )}
        </div>

        {/* Factual Buyer Trust & Business Credibility Signals */}
        <div className="mt-2.5 flex flex-wrap items-center gap-2 text-xs">
          {seller.is_verified && (
            <span className="inline-flex items-center gap-1 rounded-full border border-primary/25 bg-primary/10 px-2.5 py-0.5 font-semibold text-primary">
              <BadgeCheck className="size-3.5" />
              <span>Verified Business</span>
            </span>
          )}
          {!isOwner && memberSinceYear && (
            <span className="inline-flex items-center gap-1 rounded-full border bg-secondary/70 px-2.5 py-0.5 font-medium text-muted-foreground">
              <Calendar className="size-3" />
              <span>Member since {memberSinceYear}</span>
            </span>
          )}
        </div>

        {!subscriptionActive && (
          <section role="status" className="my-4 rounded-xl border border-amber-500/30 bg-amber-500/10 p-4">
            <p className="font-semibold text-amber-600">{seller.mode === 'service' ? 'Profile inactive' : 'Showroom inactive'}</p>
            <p className="mt-1 text-sm text-muted-foreground">{seller.mode === 'service' ? 'This service provider’s subscription has expired. Services are hidden until a plan is activated.' : 'This seller’s subscription has expired. Products and services are hidden until a plan is activated.'}</p>
            {isOwner && <Button asChild size="sm" className="mt-3"><Link to="/wallet">Open Zitro Wallet</Link></Button>}
          </section>
        )}

        {/* Owners see contact actions too, but owner taps are never recorded as leads/clicks. */}
        <div className="mt-4 grid max-w-md grid-cols-2 gap-2">
          <Button asChild variant="whatsapp" className="h-11 w-full"><a target="_blank" rel="noopener noreferrer nofollow" href={whatsappLink(seller.whatsapp_e164, store.display_name, [])} onClick={canTrackContact ? (event) => { const ref = trackWhatsAppInquiry({ entityType: 'showroom', entityId: seller.id, sellerId: seller.id, sourceComponent: 'showroom_profile', destinationNumber: seller.whatsapp_e164 }); if (ref) { const url = new URL(event.currentTarget.href); url.searchParams.set('text', (url.searchParams.get('text') ?? '') + '\nReference: ' + ref); event.currentTarget.href = url.toString(); } } : undefined}><MessageCircle className="size-4" />WhatsApp Contact</a></Button>
          <Button asChild variant="outline" className="h-11 w-full"><a href={'tel:' + (normalizeInternationalPhone(seller.call_phone_e164 || seller.whatsapp_e164) ?? seller.whatsapp_e164)} onClick={canTrackContact ? () => trackTelephoneInquiry({ entityType: 'showroom', entityId: seller.id, sellerId: seller.id, sourceComponent: 'showroom_profile_call', destinationNumber: seller.call_phone_e164 || seller.whatsapp_e164 }) : undefined}><Phone className="size-4" />Call Now</a></Button>
        </div>
        {(store.website_url || (store.social_url && store.social_platform)) && <div className={`mt-2 grid max-w-md gap-2 ${store.website_url && store.social_url && store.social_platform ? 'grid-cols-2' : 'grid-cols-1'}`}>
          {store.website_url && <Button asChild variant="outline" className="h-11 w-full justify-center gap-2"><a href={store.website_url} target="_blank" rel="noopener noreferrer nofollow"><Globe className="size-4"/>Website</a></Button>}
          {store.social_url && socialPlatform && <Button asChild className={`h-11 w-full justify-center gap-2 font-semibold shadow-sm ${socialButtonClass(socialPlatform)}`}><a href={store.social_url} target="_blank" rel="noopener noreferrer nofollow"><SocialPlatformIcon platform={socialPlatform}/><span>{socialLabels[socialPlatform]}</span></a></Button>}
        </div>}

        {slugNotice && (
          <div role="status" className="my-4 rounded-lg border border-border bg-secondary/40 px-4 py-3 text-sm text-foreground">
            {slugNotice}
          </div>
        )}
        {canEditProfile && editing && (
          <ShowroomProfileEditor
            sellerId={seller.id}
            slug={slug}
            onDone={(result) => {
              setEditing(false);
              if (result?.slug_changed && result.slug && result.slug !== slug) {
                setSlugNotice(null);
                navigate({ to: '/s/$slug', params: { slug: result.slug }, replace: true });
              } else if (result?.slug_preserved_for_seo) {
                setSlugNotice(
                  'Your business name was updated. Your existing showroom URL was preserved automatically to protect your Google indexing and existing links.'
                );
              }
            }}
          />
        )}

        {/* Owner-only Showroom Visitors Control (replaces retired public follower button) */}
        <ShowroomVisitorsControl sellerId={seller.id} isOwner={isOwner} />
        <hr className="my-6 border-border" />

        {/* Showroom grid */}
        {seller.mode === 'service' && subscriptionActive && (
          <section aria-label="Service portfolio" className="space-y-4">
            {data.services.length > 0 ? (
              <div className="grid grid-cols-2 gap-3 md:grid-cols-3">
                {data.services.map((s: any) => (
                  <ServiceCard
                    key={s.id}
                    sourceSurface="showroom"
                    s={{
                      id: s.id,
                      slug: s.slug,
                      title: s.title,
                      description: s.description,
                      amount: s.amount,
                      currency_code: s.currency_code,
                      price_unit: s.price_unit,
                      is_starting_price: s.is_starting_price,
                      city: s.city,
                      state: s.state,
                      primary_media_path: s.service_media?.[0]?.media?.storage_path ?? null,
                      primary_media_kind: s.service_media?.[0]?.media?.kind ?? 'image',
                      category_name: s.category?.name ?? null,
                      seller_id: seller.id,
                      seller_name: store.display_name,
                      seller_slug: store.slug,
                      seller_avatar_path: store.avatar?.storage_path ?? null,
                      seller_verified: seller.is_verified,
                      seller_whatsapp: seller.whatsapp_e164,
                    }}
                  />
                ))}
              </div>
            ) : (
              <p className="py-8 text-muted-foreground">No published services yet.</p>
            )}
          </section>
        )}
        {seller.mode === 'product' && subscriptionActive && (
          <ShowroomProducts
            sellerId={seller.id}
            facets={data.facets}
            families={data.families ?? []}
            total={data.productCount}
            initialListings={data.initialListings}
            isOwner={isOwner}
            productMetricsById={ownerAnalytics?.product_metrics_by_id}
            periodLabel={ownerAnalytics?.period_label}
            card={{ seller_id: seller.id, seller_name: store.display_name, seller_slug: store.slug, seller_avatar_path: store.avatar?.storage_path ?? null, seller_verified: seller.is_verified }}
            label={`${store.display_name} products`}
          />
        )}
        {seller.mode === 'product' && isOwner && (
          <OwnerDimmedProducts
            sellerId={seller.id}
            subscriptionActive={subscriptionActive}
            productMetricsById={ownerAnalytics?.product_metrics_by_id}
            periodLabel={ownerAnalytics?.period_label}
            card={{ seller_id: seller.id, seller_name: store.display_name, seller_slug: store.slug, seller_avatar_path: store.avatar?.storage_path ?? null, seller_verified: seller.is_verified }}
          />
        )}
      </div>
    </main>
  );
}


type Facet = { category_id: string; category_name: string; category_slug: string; subcategory_id: string | null; subcategory_name: string | null; listings: number };
type ShowroomFamily = { id: string; name: string; slug: string; category_id: string; listings: number };
type InitialShowroomItem = Awaited<ReturnType<typeof getShowroomListingsFn>>[number];
function ShowroomProducts({
  sellerId,
  facets,
  families = [],
  total,
  initialListings,
  isOwner,
  productMetricsById,
  periodLabel,
  card,
  label,
}: {
  sellerId: string;
  facets: Facet[];
  families?: ShowroomFamily[];
  total: number;
  initialListings?: InitialShowroomItem[];
  isOwner: boolean;
  productMetricsById?: Record<string, OwnerProductMetrics>;
  periodLabel?: string;
  card: { seller_id: string; seller_name: string; seller_slug: string; seller_avatar_path: string | null; seller_verified: boolean };
  label: string;
}) {
  const [cat, setCat] = useState(''); const [sub, setSub] = useState(''); const [fam, setFam] = useState('');
  const cats = [...new Map(facets.map(f => [f.category_id, { id: f.category_id, name: f.category_name, n: 0 }])).values()];
  for (const f of facets) { const c = cats.find(x => x.id === f.category_id); if (c) c.n += Number(f.listings); }
  const subs = facets.filter(f => f.category_id === cat && f.subcategory_id);
  const relevantFamilies = families.filter(f => !cat || f.category_id === cat);
  const isUnfiltered = !cat && !sub && !fam;
  const q = useInfiniteQuery({
    queryKey: ['showroom-listings', sellerId, cat, sub, fam],
    initialPageParam: 0,
    ...(isUnfiltered && initialListings ? { initialData: { pages: [initialListings], pageParams: [0] } } : {}),
    queryFn: ({ pageParam }) => getShowroomListingsFn({ data: { sellerId, category: cat, subcategory: sub, family: fam, offset: pageParam } }),
    getNextPageParam: (last, all) => (last.length === SHOWROOM_PAGE ? all.length * SHOWROOM_PAGE : undefined),
  });
  const items = q.data?.pages.flat() ?? [];
  const chip = (on: boolean) => `shrink-0 rounded-full px-3 py-1 text-xs font-semibold transition ${on ? 'bg-primary text-primary-foreground' : 'bg-secondary text-foreground hover:bg-secondary/70'}`;
  return <section aria-label={label}>
    {cats.length > 0 && <nav aria-label="Showroom categories" className="mb-2 flex gap-2 overflow-x-auto pb-1">
      <button type="button" className={chip(!cat)} aria-pressed={!cat} onClick={() => { setCat(''); setSub(''); setFam(''); }}>All · {total}</button>
      {cats.map(c => <button type="button" key={c.id} className={chip(cat === c.id)} aria-pressed={cat === c.id} onClick={() => { setCat(c.id); setSub(''); setFam(''); }}>{c.name} · {c.n}</button>)}
    </nav>}
    {subs.length > 0 && <nav aria-label="Subcategories" className="mb-2 flex gap-1.5 overflow-x-auto pb-1 text-xs">
      <button type="button" className={`shrink-0 rounded-full border px-2.5 py-0.5 ${!sub ? 'border-primary text-primary font-medium' : 'text-muted-foreground'}`} onClick={() => { setSub(''); setFam(''); }}>All subcategories</button>
      {subs.map(s => <button type="button" key={s.subcategory_id} className={`shrink-0 rounded-full border px-2.5 py-0.5 ${sub === s.subcategory_id ? 'border-primary text-primary font-semibold' : 'text-muted-foreground'}`} aria-pressed={sub === s.subcategory_id} onClick={() => { setSub(s.subcategory_id!); setFam(''); }}>{s.subcategory_name} · {s.listings}</button>)}
    </nav>}
    {relevantFamilies.length > 0 && <nav aria-label="Collections and product families" className="mb-3 flex items-center gap-1.5 overflow-x-auto pb-1 text-xs">
      <span className="shrink-0 text-[10px] font-bold text-muted-foreground uppercase tracking-wider mr-1">Collections:</span>
      <button type="button" className={`shrink-0 rounded-full border px-2.5 py-0.5 ${!fam ? 'border-primary bg-primary/10 text-primary font-medium' : 'text-muted-foreground'}`} onClick={() => setFam('')}>All</button>
      {relevantFamilies.map(f => <button type="button" key={f.id} className={`shrink-0 rounded-full border px-2.5 py-0.5 ${fam === f.id ? 'border-primary bg-primary/10 text-primary font-semibold' : 'text-muted-foreground hover:text-foreground'}`} aria-pressed={fam === f.id} onClick={() => setFam(f.id)}>{f.name} · {f.listings}</button>)}
    </nav>}
    <div className="grid grid-cols-2 gap-3 md:grid-cols-3">
      {items.map(l => (
        <div key={l.id} className="relative">
          <ListingCard l={{ ...l, ...card }} sourceSurface="showroom" />
          {isOwner && (
            <OwnerProductMenu
              id={l.id}
              slug={l.slug}
              metrics={productMetricsById?.[l.id]}
              periodLabel={periodLabel}
            />
          )}
        </div>
      ))}
    </div>
    {q.isLoading && <p className="py-8 text-center text-sm text-muted-foreground">Loading products…</p>}
    {!q.isLoading && !items.length && <p className="py-12 text-center text-sm text-muted-foreground">No published products{cat ? ' in this selection' : ' yet'}.</p>}
    {q.hasNextPage && <div className="mt-6 text-center"><Button variant="outline" disabled={q.isFetchingNextPage} onClick={() => void q.fetchNextPage()}>{q.isFetchingNextPage ? 'Loading…' : 'Load more'}</Button></div>}
  </section>;
}


function OwnerDimmedProducts({
  sellerId,
  subscriptionActive,
  productMetricsById,
  periodLabel,
  card,
}: {
  sellerId: string;
  subscriptionActive: boolean;
  productMetricsById?: Record<string, OwnerProductMetrics>;
  periodLabel?: string;
  card: { seller_id: string; seller_name: string; seller_slug: string; seller_avatar_path: string | null; seller_verified: boolean };
}) {
  const { data = [], isLoading, error } = useQuery({
    queryKey: ['expired-owner-showroom-preview', sellerId],
    queryFn: () => getOwnerInactiveShowroomListingsFn({ data: { sellerId } }),
  });
  const hiddenItems = data.filter((l: any) => l.is_quota_paused || l.is_draft || !subscriptionActive);
  if (!isLoading && !error && hiddenItems.length === 0) return null;

  return (
    <section aria-label="Dimmed and draft inventory (owner view only)" className="mt-8 border-t pt-6">
      <div className="mb-3 flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 className="font-display text-lg font-bold">
            {subscriptionActive ? 'Inactive & Saved Products (Owner View Only)' : 'Your Saved & Dimmed Products'}
          </h2>
          <p className="text-xs text-muted-foreground">
            Only you can see dimmed items here. Visitors cannot see them until you promote them with Zitro Coins or manage active slots in Seller Centre.
          </p>
        </div>
        <div className="flex flex-wrap gap-2">
          <Button asChild size="sm" variant="default"><Link to="/wallet">Promote with Coins</Link></Button>
          <Button asChild size="sm" variant="outline"><Link to="/sell">Edit products</Link></Button>
        </div>
      </div>
      {isLoading ? <p className="py-6 text-sm text-muted-foreground">Loading your inventory…</p> : error ? (
        <p role="alert" className="py-6 text-sm text-destructive">Your inventory preview could not be loaded.</p>
      ) : (
        <div className="grid grid-cols-2 gap-3 md:grid-cols-3">
          {hiddenItems.map((l: any) => (
            <div key={l.id} className="relative opacity-50 grayscale transition hover:opacity-75">
              <ListingCard l={{ ...l, ...card }} sourceSurface="showroom_inactive" />
              <OwnerProductMenu
                id={l.id}
                slug={l.slug}
                metrics={productMetricsById?.[l.id]}
                periodLabel={periodLabel}
              />
              <span className="absolute bottom-2 left-2 rounded bg-background/95 px-2 py-0.5 text-[10px] font-bold uppercase tracking-wide border">
                {l.is_draft ? 'DRAFT' : 'Dimmed · Inactive Publicly'}
              </span>
            </div>
          ))}
        </div>
      )}
    </section>
  );
}
