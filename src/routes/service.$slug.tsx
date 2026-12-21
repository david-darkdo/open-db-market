import { createFileRoute, Link, notFound, redirect, useNavigate } from '@tanstack/react-router';
import { useEffect } from 'react';
import { trackPageView, trackWhatsAppInquiry } from '@/lib/telemetry';
import { queryOptions, useSuspenseQuery } from '@tanstack/react-query';
import { BadgeCheck, Calendar, MapPin, MessageCircle } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { businessTenureLabel, priceLabel, publicMediaUrl, whatsappLink } from '@/lib/format';
import { getServiceFn } from '@/lib/public.functions';
import { buildSeoHead, unavailableHead } from '@/lib/seo';
import { buildServiceJsonLd, buildBreadcrumbJsonLd } from '@/lib/structured-data';
import { useAuth } from '@/lib/auth';
import { useMySeller } from '@/lib/seller';
import { ListingMediaGallery, type MediaGalleryItem } from '@/components/ListingMediaGallery';
import { ListingCommentsSection } from '@/components/ListingCommentsSection';
import { ShareListingButton } from '@/components/ShareListingButton';
import { PlanIcon } from '@/components/PlanIcon';

const serviceQuery = (slug: string) =>
  queryOptions({
    queryKey: ['public-service-detail', slug],
    queryFn: async () => {
      const res = await getServiceFn({ data: { slug } });
      if (!res) throw notFound();
      if (res.lifecycleStatus === 'redirect') {
        throw redirect({ href: res.targetPath, statusCode: res.redirectStatus === 302 ? 302 : 301 });
      }
      return res;
    },
    staleTime: 60_000,
  });

export const Route = createFileRoute('/service/$slug')({
  loader: ({ context, params }) => context.queryClient.ensureQueryData(serviceQuery(params.slug)),
  head: ({ loaderData, params }) => {
    if (!loaderData) return unavailableHead('Service unavailable');
    if (loaderData.lifecycleStatus === 'temporarily_unavailable') {
      return buildSeoHead({
        title: loaderData.entity?.title ? `${loaderData.entity.title} — Currently Unavailable` : 'Service Temporarily Unavailable',
        description: 'This service offering is temporarily paused while the provider updates their plan on Zitro Market.',
        path: `/service/${params.slug}`,
        noindex: true,
        follow: true,
      });
    }
    if (loaderData.lifecycleStatus === 'gone') {
      return buildSeoHead({
        title: loaderData.entity?.title ? `${loaderData.entity.title} — Removed` : 'Service Permanently Removed',
        description: 'This service listing has been permanently removed from Zitro Market.',
        noindex: true,
        follow: true,
      });
    }
    if (loaderData.lifecycleStatus !== 'active') {
      return unavailableHead('Service unavailable');
    }
    const s = loaderData.service;
    const store = loaderData.store;
    const cat = s.category as { name: string; slug: string } | null;
    const sub = s.subcategory as { name: string; slug: string } | null;
    const img = (loaderData.media ?? []).find((m: any) => (m.kind ?? 'image') === 'image') as any;

    const serviceJsonLd = buildServiceJsonLd({
      slug: params.slug,
      title: s.title,
      description: s.description,
      images: (loaderData.media ?? []).map((m: any) => m.storage_path),
      startingPrice: s.amount,
      currencyCode: s.currency_code,
      categoryName: cat?.name,
      subcategoryName: sub?.name,
      providerName: store?.display_name,
      providerSlug: store?.slug,
      city: s.city || store?.city,
      state: s.state || store?.state,
      countryCode: s.country_code || undefined,
    });

    const breadcrumbs = buildBreadcrumbJsonLd([
      { name: 'Home', path: '/' },
      { name: 'Services', path: '/services' },
      ...(cat ? [{ name: cat.name, path: `/services?category=${cat.slug}` }] : []),
      { name: s.title, path: `/service/${params.slug}` },
    ]);

    const shortDescription = (s.description || '').replace(/\\s+/g, ' ').trim().slice(0, 95);
    const shareDescription = [priceLabel(s), store?.display_name ? `Seller: ${store.display_name}` : null, shortDescription].filter(Boolean).join(' · ');

    return buildSeoHead({
      title: s.title,
      description: shareDescription,
      path: `/service/${params.slug}`,
      image: publicMediaUrl(img?.storage_path, 'detail'),
      jsonLd: [serviceJsonLd, ...(breadcrumbs ? [breadcrumbs] : [])],
    });
  },
  errorComponent: () => (
    <main className="mx-auto max-w-4xl px-4 py-16 text-center">
      <p role="alert" className="text-base font-semibold text-foreground">Service could not load.</p>
      <p className="mt-1 text-xs text-muted-foreground">Please refresh or explore the marketplace.</p>
      <Button asChild variant="outline" className="mt-4">
        <Link to="/">Back to Marketplace</Link>
      </Button>
    </main>
  ),
  notFoundComponent: () => (
    <main className="mx-auto max-w-4xl px-4 py-16 text-center">
      <p role="alert" className="text-base font-semibold text-foreground">Service not found.</p>
      <p className="mt-1 text-xs text-muted-foreground">This service offering is not available or has been removed.</p>
      <Button asChild variant="outline" className="mt-4">
        <Link to="/">Explore Marketplace</Link>
      </Button>
    </main>
  ),
  component: ServiceDetailPage,
});

function ServiceDetailPage() {
  const { slug } = Route.useParams();
  const { data } = useSuspenseQuery(serviceQuery(slug));

  if (data.lifecycleStatus === 'temporarily_unavailable' || data.lifecycleStatus === 'gone') {
    const isGone = data.lifecycleStatus === 'gone';
    const ent = data.entity as any;
    return (
      <main className="mx-auto max-w-3xl px-4 py-16">
        <div className="rounded-2xl border bg-card p-8 text-center shadow-sm">
          <h1 className="font-display text-2xl font-extrabold">
            {ent?.title || (isGone ? 'Service Permanently Removed' : 'Service Temporarily Unavailable')}
          </h1>
          <p className="mx-auto mt-3 max-w-lg text-sm text-muted-foreground">
            {isGone
              ? 'This service listing has been permanently removed from Zitro Market.'
              : 'This service is temporarily paused while the provider updates their subscription or availability.'}
          </p>
          <div className="mt-6 flex flex-wrap justify-center gap-3">
            {ent?.category_slug && (
              <Button asChild variant="default">
                <Link to="/c/$category" params={{ category: ent.category_slug }}>
                  Browse {ent.category_name || 'Category'}
                </Link>
              </Button>
            )}
            <Button asChild variant="outline">
              <Link to="/services">Explore All Services</Link>
            </Button>
          </div>
        </div>
      </main>
    );
  }

  if (data.lifecycleStatus !== 'active') return null;

  return <ActiveServiceView data={data} slug={slug} />;
}

type ActiveServiceData = Extract<Awaited<ReturnType<typeof getServiceFn>>, { lifecycleStatus: 'active' }>;

function ActiveServiceView({ data, slug }: { data: ActiveServiceData; slug: string }) {
  const navigate = useNavigate();
  const { user, loading: authLoading } = useAuth();
  const { data: mySeller, isLoading: sellerLoading } = useMySeller(user?.id);

  // Forward legacy Phase 4 ?comment= deep links directly into Dedicated Conversation Page
  useEffect(() => {
    if (typeof window === 'undefined') return;
    const commentId = new URLSearchParams(window.location.search).get('comment');
    if (commentId) {
      void navigate({
        to: '/conversation/$entityType/$slug',
        params: { entityType: 'service', slug },
        search: { comment: commentId },
        replace: true,
      });
    }
  }, [slug, navigate]);

  const s = data.service;
  const store = data.store;
  const media = data.media;
  const attrs = data.attributes ?? [];
  const isOwner = mySeller?.id === s.seller_id;
  const tenureLabel = businessTenureLabel((store as { created_at?: string | null } | null)?.created_at);

  const galleryItems: MediaGalleryItem[] = (media ?? []).map((m: any, idx: number) => ({
    id: m.id || String(idx),
    key: `media-${m.id || idx}`,
    path: m.storage_path,
    kind: m.kind ?? 'image',
    caption: m.caption,
    title: s.title,
    role: m.role || 'gallery',
  }));

  const avatarUrl = store?.avatar?.storage_path
    ? publicMediaUrl(store.avatar.storage_path, 'thumb')
    : null;

  useEffect(() => {
    if (authLoading || (user && sellerLoading)) return;
    if (isOwner) return;
    if (s?.id) {
      trackPageView({
        entityType: 'service',
        entityId: s.id,
        sellerId: s.seller_id,
      });
    }
  }, [authLoading, sellerLoading, isOwner, user, s?.id, s?.seller_id]);

  const waUrl = s.seller?.whatsapp_e164
    ? whatsappLink(
        s.seller.whatsapp_e164,
        store?.display_name ?? s.title,
        [
          {
            title: s.title,
            quantity: 1,
            url: typeof window === 'undefined' ? `/service/${s.slug}` : window.location.href,
            price: priceLabel(s),
          },
        ]
      )
    : null;

  return (
    <main className="mx-auto max-w-6xl px-4 pb-24 pt-6">
      <div className="grid gap-8 md:grid-cols-2">
        {/* Media Column — Shared Gallery with Fullscreen Lightbox */}
        <div>
          <ListingMediaGallery
            items={galleryItems}
            ariaLabel={`${s.title} media gallery`}
            autoRotate={false}
          />
        </div>

        {/* Details Column — Reusing Product Detail Architecture & Spacing */}
        <div>
          <div className="flex items-start justify-between gap-3"><h1 className="font-display text-2xl font-extrabold md:text-3xl">{s.title}</h1><ShareListingButton title={s.title} path={`/service/${slug}`} className="shrink-0" /></div>
          <p className="my-4 font-display text-2xl font-extrabold text-primary">
            {priceLabel(s)}
          </p>
          {(s.city || s.state) && (
            <p className="flex items-center gap-1 text-sm text-muted-foreground">
              <MapPin className="size-4 shrink-0" />
              {[s.city, s.state].filter(Boolean).join(', ')}
            </p>
          )}

          <p className="my-6 whitespace-pre-wrap text-sm leading-relaxed text-foreground/90">
            {s.description}
          </p>

          {/* Provider Storefront Badge */}
          {store && (
            <div className="space-y-1.5">
              <Link
                to="/s/$slug"
                params={{ slug: store.slug }}
                aria-label={`Visit ${store.display_name}'s showroom`}
                className="flex min-w-0 items-center gap-2 text-sm font-bold hover:text-primary transition"
              >
                <span className="grid size-9 shrink-0 place-items-center overflow-hidden rounded-full border bg-secondary text-xs font-bold text-primary">
                  {avatarUrl ? (
                    <img
                      src={avatarUrl}
                      alt={`${store.display_name} profile picture`}
                      className="h-full w-full object-cover"
                    />
                  ) : (
                    store.display_name.slice(0, 2).toUpperCase()
                  )}
                </span>
                <span className="truncate">{store.display_name}</span>
                {(data as any).sellerPlanMark?.icon_key && (
                  <span
                    title={`${(data as any).sellerPlanMark?.plan_name ?? 'Promoted'} active`}
                    aria-label={`${(data as any).sellerPlanMark?.plan_name ?? 'Promoted'} active`}
                    className="inline-flex shrink-0 items-center"
                  >
                    <PlanIcon iconKey={(data as any).sellerPlanMark.icon_key} className="size-4" />
                  </span>
                )}
                {s.seller?.is_verified && (
                  <BadgeCheck className="size-4 shrink-0 text-primary" aria-label="Verified provider" />
                )}
              </Link>
              {tenureLabel && (
                <p className="flex items-center gap-1 pl-11 text-xs text-muted-foreground">
                  <Calendar className="size-3" />
                  <span>{tenureLabel}</span>
                </p>
              )}
            </div>
          )}

          {/* Service Capabilities & Specifications List */}
          {attrs.length > 0 && (
            <dl className="my-6 divide-y divide-border rounded-xl border bg-card px-4">
              {attrs.map((a: any) => {
                const val =
                  a.value_text ??
                  (a.value_number !== null ? String(a.value_number) : a.value_bool ? 'Yes' : 'No');
                if (!val) return null;
                return (
                  <div key={a.id} className="flex justify-between gap-4 py-3 text-sm">
                    <dt className="text-muted-foreground">{a.attr?.label}</dt>
                    <dd className="font-semibold text-right">
                      {val}
                      {a.attr?.unit ? ' ' + a.attr.unit : ''}
                    </dd>
                  </div>
                );
              })}
            </dl>
          )}

          {/* Contact Provider Action */}
          {waUrl && (
            <Button asChild variant="whatsapp" className="mt-3 w-full">
              <a target="_blank" rel="noopener noreferrer" href={waUrl} onClick={(event) => { const ref = trackWhatsAppInquiry({ entityType: 'service', entityId: s.id, sellerId: s.seller_id, sourceComponent: 'service_detail', destinationNumber: s.seller?.whatsapp_e164 }); if (ref) { const url = new URL(event.currentTarget.href); url.searchParams.set('text', `${url.searchParams.get('text') ?? ''}\nReference: ${ref}`); event.currentTarget.href = url.toString(); } }}>
                <MessageCircle className="size-4 mr-2" /> Message on WhatsApp
              </a>
            </Button>
          )}

          {/* Owner controls */}
          {isOwner && (
            <div className="mt-4">
              <Button asChild variant="outline" className="w-full">
                <Link to="/sell">Manage in Studio</Link>
              </Button>
            </div>
          )}
        </div>
      </div>

      <ListingCommentsSection
        entityType="service"
        entityId={s.id}
        listingSlug={slug}
        listingTitle={s.title}
        redirectPath={`/service/${slug}`}
      />
    </main>
  );
}
