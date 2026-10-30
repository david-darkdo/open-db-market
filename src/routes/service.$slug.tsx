import { createFileRoute, Link, notFound } from '@tanstack/react-router';
import { queryOptions, useSuspenseQuery } from '@tanstack/react-query';
import { BadgeCheck, MapPin, MessageCircle } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { priceLabel, publicMediaUrl, whatsappLink } from '@/lib/format';
import { getServiceFn } from '@/lib/public.functions';
import { buildSeoHead, unavailableHead } from '@/lib/seo';
import { buildBreadcrumbJsonLd, buildServiceJsonLd } from '@/lib/structured-data';
import { useAuth } from '@/lib/auth';
import { useMySeller } from '@/lib/seller';
import { ListingMediaGallery, type MediaGalleryItem } from '@/components/ListingMediaGallery';

const serviceQuery = (slug: string) =>
  queryOptions({
    queryKey: ['public-service-detail', slug],
    queryFn: async () => {
      const res = await getServiceFn({ data: { slug } });
      if (!res) throw notFound();
      return res;
    },
    staleTime: 60_000,
  });

export const Route = createFileRoute('/service/$slug')({
  loader: ({ context, params }) => context.queryClient.ensureQueryData(serviceQuery(params.slug)),
  head: ({ loaderData, params }) => {
    if (!loaderData) return unavailableHead('Service unavailable');
    const img = (loaderData.media ?? []).find((m: any) => (m.kind ?? 'image') === 'image') as any;
    const svc = loaderData.service as any;
    const cat = svc.category as { name?: string; slug?: string } | null;
    const sub = svc.subcategory as { name?: string; slug?: string } | null;
    const serviceLd = buildServiceJsonLd({
      slug: params.slug,
      title: svc.title,
      description: svc.description,
      images: (loaderData.media ?? []).filter((m: any) => (m.kind ?? 'image') === 'image').map((m: any) => m.storage_path),
      startingPrice: svc.amount,
      currencyCode: svc.currency_code,
      categoryName: cat?.name,
      subcategoryName: sub?.name,
      providerName: loaderData.store?.display_name,
      providerSlug: loaderData.store?.slug,
      city: svc.city,
      state: svc.state,
      countryCode: svc.country_code,
    });
    const breadcrumbLd = buildBreadcrumbJsonLd([
      { name: 'Home', path: '/' },
      { name: 'Services', path: '/services' },
      ...(cat?.name && cat?.slug ? [{ name: cat.name, path: `/c/${cat.slug}` }] : []),
      ...(cat?.slug && sub?.name && sub?.slug ? [{ name: sub.name, path: `/c/${cat.slug}/${sub.slug}` }] : []),
      { name: svc.title, path: `/service/${params.slug}` },
    ]);
    return buildSeoHead({
      title: loaderData.service.title,
      description: loaderData.service.description,
      path: `/service/${params.slug}`,
      image: publicMediaUrl(img?.storage_path, 'detail'),
      jsonLd: [serviceLd, ...(breadcrumbLd ? [breadcrumbLd] : [])],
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
  const { user } = useAuth();
  const { data: mySeller } = useMySeller(user?.id);

  const s = data.service;
  const store = data.store;
  const media = data.media;
  const attrs = data.attributes ?? [];
  const isOwner = mySeller?.id === s.seller_id;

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
          <nav aria-label="Breadcrumb" className="mb-2 flex flex-wrap items-center gap-1.5 text-xs text-muted-foreground">
            <Link to="/" className="hover:text-primary">Home</Link>
            <span aria-hidden="true">/</span>
            <Link to="/services" className="hover:text-primary">Services</Link>
            {(s as any).category?.slug && (
              <>
                <span aria-hidden="true">/</span>
                <a href={`/c/${(s as any).category.slug}`} className="font-medium hover:text-primary">{(s as any).category.name}</a>
              </>
            )}
            {(s as any).category?.slug && (s as any).subcategory?.slug && (
              <>
                <span aria-hidden="true">/</span>
                <a href={`/c/${(s as any).category.slug}/${(s as any).subcategory.slug}`} className="font-medium hover:text-primary">{(s as any).subcategory.name}</a>
              </>
            )}
          </nav>
          <h1 className="font-display text-2xl font-extrabold md:text-3xl">{s.title}</h1>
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
              {s.seller?.is_verified && (
                <BadgeCheck className="size-4 shrink-0 text-primary" aria-label="Verified provider" />
              )}
            </Link>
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
              <a target="_blank" rel="noopener noreferrer" href={waUrl}>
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
    </main>
  );
}
