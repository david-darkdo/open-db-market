import { createFileRoute, Link, notFound, redirect, useNavigate } from '@tanstack/react-router';
import { queryOptions, useQueryClient, useSuspenseQuery } from '@tanstack/react-query';
import { BadgeCheck, Calendar, Heart, MapPin, ShoppingCart } from 'lucide-react';
import { useState, useEffect } from 'react';
import { trackPageView, trackWhatsAppInquiry } from '@/lib/telemetry';
import { toast } from 'sonner';
import { getListingFn } from '@/lib/public.functions';
import { toggleSavedFn } from '@/lib/cart.functions';
import { useCartMembership } from '@/lib/cart';
import { buildSeoHead, unavailableHead } from '@/lib/seo';
import { formatProductSeo } from '@/lib/product-seo';
import { formatCanonicalPlaceLabel } from '@/lib/geo-contract';
import { buildProductJsonLd, buildBreadcrumbJsonLd } from '@/lib/structured-data';
import { businessTenureLabel, priceLabel, publicMediaUrl, whatsappLink } from '@/lib/format';
import { Button } from '@/components/ui/button';
import { ListingCard } from '@/components/ListingCard';
import { ProductGallery } from '@/components/ProductGallery';
import { ProductLike } from '@/components/ProductLike';
import { ProductBreadcrumb, ProductLocationLinks } from '@/components/ProductNavigation';
import { ShareListingButton } from '@/components/ShareListingButton';
import { PageErrorState } from '@/components/PageErrorState';
import { ListingCommentsSection } from '@/components/ListingCommentsSection';
import { PlanIcon } from '@/components/PlanIcon';
import { useMySeller } from '@/lib/seller';
import { useAuth } from '@/lib/auth';

const productQuery = (slug: string) => queryOptions({
  queryKey: ['public-product', slug],
  queryFn: async () => {
    const r = await getListingFn({ data: { slug } });
    if (!r) throw notFound();
    if (r.lifecycleStatus === 'redirect') {
      throw redirect({ href: r.targetPath, statusCode: r.redirectStatus === 302 ? 302 : 301 });
    }
    return r;
  },
});

export const Route = createFileRoute('/p/$slug')({
  loader: ({ context, params }) => context.queryClient.ensureQueryData(productQuery(params.slug)),
  head: ({ loaderData, params }) => {
    if (!loaderData) return unavailableHead('Product unavailable');
    if (loaderData.lifecycleStatus === 'temporarily_unavailable') {
      const entityTitle = (loaderData as { entity?: { title?: string } | null }).entity?.title;
      const title = entityTitle ? `${entityTitle} — Currently Unavailable` : 'Product Currently Unavailable';
      return buildSeoHead({
        title,
        description: 'This product is currently unavailable on Zitro Market. Explore related categories and active suppliers.',
        path: `/p/${params.slug}`,
        noindex: true,
        follow: true,
      });
    }
    if (loaderData.lifecycleStatus === 'gone') {
      const title = loaderData.entity?.title ? `${loaderData.entity.title} — Removed` : 'Listing Permanently Removed';
      return buildSeoHead({
        title,
        description: 'This product listing has been permanently removed from Zitro Market.',
        noindex: true,
        follow: true,
      });
    }
    if (loaderData.lifecycleStatus !== 'active') {
      return unavailableHead('Product unavailable');
    }
    const primary = loaderData.media.find((m) => m.role === 'primary');
    const l = loaderData.listing;
    const cat = l.category as { name: string; slug: string } | null;
    const sub = l.subcategory as { name: string; slug: string } | null;
    const brandSpec = loaderData.specs?.find((s: any) => s.label?.toLowerCase() === 'brand')?.value;
    const loc = [l.city, l.state].filter(Boolean).join(', ');
    const specsSummary = (loaderData.specs ?? [])
      .slice(0, 4)
      .map((s: any) => `${s.label}: ${s.value}`)
      .join(', ');
    const fallbackDesc = `${l.title}${sub ? ` in ${sub.name}` : cat ? ` in ${cat.name}` : ''}${loaderData.store?.display_name ? ` supplied by ${loaderData.store.display_name}` : ''}${loc ? ` (${loc})` : ''}.${specsSummary ? ` Specifications: ${specsSummary}.` : ''} Enquire directly on Zitro Market.`;
    const fullDescription =
      l.description && l.description.trim().length >= 50
        ? l.description
        : l.description
          ? `${l.description.trim()} — ${fallbackDesc}`
          : fallbackDesc;
    const shortDescription = (l.description || fallbackDesc).replace(/\\s+/g, ' ').trim().slice(0, 95);
    const shareDescription = [priceLabel(l), loaderData.store?.display_name ? `Seller: ${loaderData.store.display_name}` : null, shortDescription].filter(Boolean).join(' · ');

    const productJsonLd = buildProductJsonLd({
      id: l.id,
      slug: params.slug,
      title: l.title,
      description: fullDescription,
      images: loaderData.media.map((m: any) => m.path),
      amount: l.amount,
      currencyCode: l.currency_code,
      categoryName: cat?.name,
      subcategoryName: sub?.name,
      sellerName: loaderData.store?.display_name,
      sellerSlug: loaderData.store?.slug,
      brand: brandSpec || undefined,
    });

    const breadcrumbs = buildBreadcrumbJsonLd(
      loaderData.navigation?.breadcrumbs?.length
        ? loaderData.navigation.breadcrumbs.map((b) => ({ name: b.name, path: b.path }))
        : [
            { name: 'Home', path: '/' },
            ...(cat ? [{ name: cat.name, path: `/c/${cat.slug}` }] : []),
            ...(cat && sub ? [{ name: sub.name, path: `/c/${cat.slug}/${sub.slug}` }] : []),
            { name: l.title, path: `/p/${params.slug}` },
          ],
    );

    if (loaderData.geoSeoEnabled) {
      const geoSeo = formatProductSeo({
        title: l.title,
        description: l.description,
        amount: l.amount,
        currencyCode: l.currency_code,
        priceUnit: l.price_unit,
        isStartingPrice: l.is_starting_price,
        city: loaderData.geo?.cityName ?? l.city,
        metroCity: loaderData.geo?.metroCityName ?? null,
        region: loaderData.geo?.regionName ?? l.state,
        countryName: loaderData.geo?.countryName ?? null,
        countryCode: loaderData.geo?.countryCode ?? (l as any).location_country ?? null,
        locality: loaderData.geo?.localityName ?? null,
        categoryName: cat?.name ?? null,
        subcategoryName: sub?.name ?? null,
        sellerName: loaderData.store?.display_name ?? null,
        specs: loaderData.specs,
      });

      return buildSeoHead({
        title: geoSeo.title,
        rawTitle: true,
        description: geoSeo.description,
        path: `/p/${params.slug}`,
        image: publicMediaUrl(primary?.path, 'detail'),
        type: 'product',
        jsonLd: [productJsonLd, ...(breadcrumbs ? [breadcrumbs] : [])],
      });
    }

    return buildSeoHead({
      title: l.title,
      description: shareDescription,
      path: `/p/${params.slug}`,
      image: publicMediaUrl(primary?.path, 'detail'),
      type: 'product',
      jsonLd: [productJsonLd, ...(breadcrumbs ? [breadcrumbs] : [])],
    });
  },
  errorComponent: () => (
    <PageErrorState
      title="Product could not load."
      message="Check your connection and try again."
      buttonLabel="Reload page"
      secondaryHome
    />
  ),
  notFoundComponent: () => <p className="p-10">Product not found.</p>,
  component: Product,
});

function Product() {
  const { slug } = Route.useParams();
  const { data } = useSuspenseQuery(productQuery(slug));

  if (data.lifecycleStatus === 'temporarily_unavailable' || data.lifecycleStatus === 'gone') {
    const isGone = data.lifecycleStatus === 'gone';
    const ent = data.entity;
    return (
      <main className="mx-auto max-w-3xl px-4 py-16">
        <div className="rounded-2xl border bg-card p-8 text-center shadow-sm">
          <h1 className="font-display text-2xl font-extrabold">
            {ent?.title || (isGone ? 'Listing Permanently Removed' : 'Listing Temporarily Unavailable')}
          </h1>
          <p className="mx-auto mt-3 max-w-lg text-sm text-muted-foreground">
            {isGone
              ? 'This product listing has been permanently archived or removed and is no longer offered on Zitro Market.'
              : 'This listing is currently unavailable. Explore related categories and active suppliers below.'}
          </p>
          <div className="mt-6 flex flex-wrap justify-center gap-3">
            {ent?.category_slug && (
              <Button asChild variant="default">
                <Link to="/c/$category" params={{ category: ent.category_slug }}>
                  Browse {ent.category_name || 'Category'}
                </Link>
              </Button>
            )}
            {ent?.category_slug && ent?.subcategory_slug && (
              <Button asChild variant="outline">
                <Link to="/c/$category/$sub" params={{ category: ent.category_slug, sub: ent.subcategory_slug }}>
                  Browse {ent.subcategory_name || 'Subcategory'}
                </Link>
              </Button>
            )}
            {ent?.seller_slug && (
              <Button asChild variant="outline">
                <Link to="/s/$slug" params={{ slug: ent.seller_slug }}>
                  Visit {ent.seller_name || 'Showroom'}
                </Link>
              </Button>
            )}
            <Button asChild variant="ghost">
              <Link to="/">Explore Zitro Market</Link>
            </Button>
          </div>
        </div>
      </main>
    );
  }

  if (data.lifecycleStatus !== 'active') return null;

  return <ActiveProductView data={data} slug={slug} />;
}

type ActiveProductData = Extract<Awaited<ReturnType<typeof getListingFn>>, { lifecycleStatus: 'active' }>;

function ActiveProductView({ data, slug }: { data: ActiveProductData; slug: string }) {
  const navigate = useNavigate();
  const { user, loading: authLoading } = useAuth();
  const { data: seller, isLoading: sellerLoading } = useMySeller(user?.id);
  const l = data.listing;
  const cat = l.category as { name: string; slug: string } | null;
  const sub = l.subcategory as { name: string; slug: string } | null;
  const primary = data.media.find(m => m.role === 'primary');
  const isOwner = seller?.id === l.seller_id;
  const tenureLabel = businessTenureLabel((data.store as { created_at?: string | null } | null)?.created_at);
  const locationText =
    formatCanonicalPlaceLabel({
      locality: data.geo?.localityName,
      city: data.geo?.cityName ?? l.city,
      metro: data.geo?.metroCityName,
      region: data.geo?.regionName ?? l.state,
      country: data.geo?.countryName,
    }) || [l.city, l.state].filter(Boolean).join(', ');

  // Forward legacy Phase 4 ?comment= deep links directly into Dedicated Conversation Page
  useEffect(() => {
    if (typeof window === 'undefined') return;
    const commentId = new URLSearchParams(window.location.search).get('comment');
    if (commentId) {
      void navigate({
        to: '/conversation/$entityType/$slug',
        params: { entityType: 'product', slug },
        search: { comment: commentId },
        replace: true,
      });
    }
  }, [slug, navigate]);

  useEffect(() => {
    if (authLoading || (user && sellerLoading)) return;
    if (isOwner) return;
    if (l?.id) {
      trackPageView({
        entityType: 'product',
        entityId: l.id,
        sellerId: l.seller_id,
      });
    }
  }, [authLoading, sellerLoading, isOwner, user, l?.id, l?.seller_id]);

  return (
    <main className="mx-auto max-w-6xl px-4 pb-24 pt-6">
      {/* Crawlable HTML Breadcrumbs */}
      <ProductBreadcrumb
        navigation={data.navigation}
        categorySlug={cat?.slug ?? null}
        subcategorySlug={sub?.slug ?? null}
      />

      <div className="grid gap-8 md:grid-cols-2">
        <div>
          <ProductGallery
            originalProduct={{
              id: l.id,
              title: l.title,
              price: priceLabel(l),
              primaryPath: primary?.path,
              galleryMedia: data.media.map(m => ({
                path: m.path,
                role: m.role,
                caption: m.caption,
                kind: m.kind,
              })),
            }}
            childProducts={data.related.map((r: any) => ({
              id: r.id,
              slug: r.slug,
              title: r.title,
              price: priceLabel(r),
              primaryPath: r.primary_path,
            }))}
          />
        </div>
        <div>
          <h1 className="font-display text-2xl font-extrabold md:text-3xl">{l.title}</h1>
          <p className="my-4 font-display text-2xl font-extrabold text-primary">{priceLabel(l)}</p>
          {locationText && <p className="flex items-center gap-1 text-sm text-muted-foreground"><MapPin className="size-4" />{locationText}</p>}
          <ProductLocationLinks navigation={data.navigation} />
          {l.description && <p className="my-6 whitespace-pre-wrap text-sm leading-relaxed">{l.description}</p>}
          {(!l.description || l.description.trim().length < 60) && (
            <p className="my-4 text-xs leading-relaxed text-muted-foreground">
              {l.title} is available in{' '}
              {cat && sub ? `${sub.name} (${cat.name})` : cat ? cat.name : 'our catalogue'}
              {data.store ? ` from ${data.store.display_name}` : ''}
              {locationText ? ` in ${locationText}` : ''}. Inspect product specifications and gallery images on this page, or enquire directly with the seller via WhatsApp for availability, bulk pricing, and delivery options.
            </p>
          )}
          {data.store && (
            <div className="space-y-1.5">
              <Link
                to="/s/$slug"
                params={{ slug: data.store.slug }}
                aria-label={`Visit ${data.store.display_name}'s showroom`}
                className="flex min-w-0 items-center gap-2 text-sm font-bold hover:text-primary"
              >
                <span className="grid size-9 shrink-0 place-items-center overflow-hidden rounded-full border bg-secondary text-xs font-bold text-primary">
                  {publicMediaUrl((data.store as typeof data.store & { avatar?: { storage_path: string } | null }).avatar?.storage_path, 'thumb') ? (
                    <img
                      src={publicMediaUrl((data.store as typeof data.store & { avatar?: { storage_path: string } | null }).avatar?.storage_path, 'thumb')!}
                      alt={`${data.store.display_name} profile picture`}
                      className="h-full w-full object-cover"
                    />
                  ) : (
                    data.store.display_name.slice(0, 2).toUpperCase()
                  )}
                </span>
                <span className="truncate">{data.store.display_name}</span>
                {(data as any).sellerPlanMark?.icon_key && (
                  <span
                    title={`${(data as any).sellerPlanMark?.plan_name ?? 'Promoted'} active`}
                    aria-label={`${(data as any).sellerPlanMark?.plan_name ?? 'Promoted'} active`}
                    className="inline-flex shrink-0 items-center"
                  >
                    <PlanIcon iconKey={(data as any).sellerPlanMark.icon_key} className="size-4" />
                  </span>
                )}
                {data.seller?.is_verified && <BadgeCheck className="size-4 shrink-0 text-primary" aria-label="Verified seller" />}
              </Link>
              {tenureLabel && (
                <p className="flex items-center gap-1 pl-11 text-xs text-muted-foreground">
                  <Calendar className="size-3" />
                  <span>{tenureLabel}</span>
                </p>
              )}
            </div>
          )}
          {data.specs.length > 0 && (
            <dl className="my-6 divide-y divide-border rounded-xl border bg-card px-4">
              {data.specs.map(s => (
                <div key={s.label} className="flex justify-between gap-4 py-3 text-sm"><dt className="text-muted-foreground">{s.label}</dt><dd className="font-semibold">{s.value}</dd></div>
              ))}
            </dl>
          )}
          <div className="my-4 flex flex-wrap items-center gap-2"><ProductLike listingId={l.id} isOwner={isOwner} /><ShareListingButton title={l.title} path={`/p/${slug}`} /></div>
          <ProductActions listingId={l.id} slug={slug} />
          {data.seller && data.store && (() => {
            const sellerInfo = data.seller;
            const storeInfo = data.store;
            return (
              <Button asChild variant="whatsapp" className="mt-3 w-full">
                <a target="_blank" rel="noopener noreferrer" href={whatsappLink(sellerInfo.whatsapp_e164, storeInfo.display_name, [{ title: l.title, quantity: 1, url: typeof window === 'undefined' ? `/p/${slug}` : window.location.href, price: priceLabel(l) }])} onClick={(event) => { const ref = trackWhatsAppInquiry({ entityType: 'product', entityId: l.id, sellerId: l.seller_id, sourceComponent: 'product_detail', destinationNumber: sellerInfo.whatsapp_e164 }); if (ref) { const url = new URL(event.currentTarget.href); url.searchParams.set('text', `${url.searchParams.get('text') ?? ''}\nReference: ${ref}`); event.currentTarget.href = url.toString(); } }}>
                  Enquire on WhatsApp
                </a>
              </Button>
            );
          })()}
        </div>
      </div>

      <ListingCommentsSection
        entityType="product"
        entityId={l.id}
        listingSlug={slug}
        listingTitle={l.title}
        redirectPath={`/p/${slug}`}
      />

      {data.related.length > 0 && (
        <section className="mt-12">
          <h2 className="mb-5 font-display text-xl font-bold">More from this seller's {((data.listing as any).catalogue_family?.name) ?? data.listing.family?.name ?? 'collection'}</h2>
          <div className="grid grid-cols-2 gap-3 md:grid-cols-4">{data.related.map((relItem: any) => <ListingCard key={relItem.id} l={relItem} sourceSurface="product_related" />)}</div>
        </section>
      )}
      {data.recommended.length > 0 && (
        <section className="mt-12" aria-label="Recommended products">
          <h2 className="mb-5 font-display text-xl font-bold">Recommended for you</h2>
          <div className="grid grid-cols-2 gap-3 md:grid-cols-4">{data.recommended.map(l => <ListingCard key={l.id} l={l} sourceSurface="product_recommended" />)}</div>
        </section>
      )}
    </main>
  );
}

function ProductActions({ listingId, slug }: { listingId: string; slug: string }) {
  const { user } = useAuth();
  const qc = useQueryClient();
  const { inCart, quantity, pending, addOrIncrement } = useCartMembership(listingId);
  const [saving, setSaving] = useState(false);
  const needAuth = () => { toast.info('Sign in to use this feature.'); };
  const runSave = async () => {
    if (!user) return needAuth();
    setSaving(true);
    try {
      await toggleSavedFn({ data: { listingId } });
      toast.success('Saved list updated.');
      void qc.invalidateQueries({ queryKey: ['saved'] });
    } catch (e) {
      toast.error(e instanceof Error ? e.message : 'Action failed');
    } finally {
      setSaving(false);
    }
  };
  return (
    <div className="mt-6 flex gap-2">
      <Button
        className="flex-1"
        variant={inCart ? 'default' : 'default'}
        disabled={pending}
        onClick={() => void addOrIncrement()}
      >
        <ShoppingCart className="size-4" />
        {pending ? 'Adding…' : inCart ? `In cart (${quantity}) · Add more` : 'Add to cart'}
      </Button>
      <Button variant="outline" disabled={saving} aria-label="Save this product" onClick={() => void runSave()}>
        <Heart className="size-4" />Save
      </Button>
      <span className="sr-only">{slug}</span>
    </div>
  );
}
