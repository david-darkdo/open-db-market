import { createFileRoute, Link, notFound } from '@tanstack/react-router';
import { queryOptions, useQueryClient, useSuspenseQuery } from '@tanstack/react-query';
import { BadgeCheck, Heart, MapPin, ShoppingCart } from 'lucide-react';
import { useState } from 'react';
import { toast } from 'sonner';
import { getListingFn } from '@/lib/public.functions';
import { toggleSavedFn } from '@/lib/cart.functions';
import { useCartMembership } from '@/lib/cart';
import { buildSeoHead, unavailableHead } from '@/lib/seo';
import { buildBreadcrumbJsonLd, buildProductJsonLd } from '@/lib/structured-data';
import { priceLabel, whatsappLink } from '@/lib/format';
import { Button } from '@/components/ui/button';
import { ListingCard } from '@/components/ListingCard';
import { ProductGallery } from '@/components/ProductGallery';
import { ProductLike } from '@/components/ProductLike';
import { useMySeller } from '@/lib/seller';
import { useAuth } from '@/lib/auth';
import { publicMediaUrl } from '@/lib/format';

const productQuery = (slug: string) => queryOptions({
  queryKey: ['public-product', slug],
  queryFn: async () => { const r = await getListingFn({ data: { slug } }); if (!r) throw notFound(); return r; },
});

export const Route = createFileRoute('/p/$slug')({
  loader: ({ context, params }) => context.queryClient.ensureQueryData(productQuery(params.slug)),
  head: ({ loaderData, params }) => {
    if (!loaderData) return unavailableHead('Product unavailable');
    const primary = loaderData.media.find((m) => m.role === 'primary');
    const l = loaderData.listing as any;
    const cat = l.category as { name?: string; slug?: string } | null;
    const sub = l.subcategory as { name?: string; slug?: string } | null;
    const productLd = buildProductJsonLd({
      id: l.id,
      slug: params.slug,
      title: l.title,
      description: l.description,
      images: loaderData.media.filter((m) => (m.kind ?? 'image') === 'image').map((m) => m.path),
      amount: l.amount,
      currencyCode: l.currency_code,
      categoryName: cat?.name,
      subcategoryName: sub?.name,
      sellerName: loaderData.store?.display_name,
      sellerSlug: loaderData.store?.slug,
    });
    const breadcrumbLd = buildBreadcrumbJsonLd([
      { name: 'Home', path: '/' },
      ...(cat?.name && cat?.slug ? [{ name: cat.name, path: `/c/${cat.slug}` }] : []),
      ...(cat?.slug && sub?.name && sub?.slug ? [{ name: sub.name, path: `/c/${cat.slug}/${sub.slug}` }] : []),
      { name: l.title, path: `/p/${params.slug}` },
    ]);
    return buildSeoHead({
      title: loaderData.listing.title,
      description: loaderData.listing.description,
      path: `/p/${params.slug}`,
      image: publicMediaUrl(primary?.path, 'detail'),
      type: 'product',
      jsonLd: [productLd, ...(breadcrumbLd ? [breadcrumbLd] : [])],
    });
  },
  errorComponent: () => <p role="alert" className="p-10">Product could not load.</p>,
  notFoundComponent: () => <p className="p-10">Product not found.</p>,
  component: Product,
});

function Product() {
  const { slug } = Route.useParams();
  const { data } = useSuspenseQuery(productQuery(slug));
  const { user } = useAuth();
  const { data: seller } = useMySeller(user?.id);
  const l = data.listing;
  const primary = data.media.find(m => m.role === 'primary');
  return (
    <main className="mx-auto max-w-6xl px-4 pb-24 pt-6">
      <div className="grid gap-8 md:grid-cols-2">
        <div>
          <ProductGallery
            originalProduct={{
              id: l.id,
              title: l.title,
              price: priceLabel(l),
              primaryPath: primary?.path ?? null,
              galleryMedia: data.media.map(m => ({
                path: m.path,
                role: m.role,
                caption: m.caption,
              })),
            }}
            childProducts={data.related.map(r => ({
              id: r.id,
              slug: r.slug,
              title: r.title,
              price: priceLabel(r),
              primaryPath: r.primary_path,
            }))}
          />
        </div>
        <div>
          {((l as any).category?.slug || (l as any).subcategory?.slug) && (
            <nav aria-label="Breadcrumb" className="mb-2 flex flex-wrap items-center gap-1.5 text-xs text-muted-foreground">
              <Link to="/" className="hover:text-primary">Home</Link>
              {(l as any).category?.slug && (
                <>
                  <span aria-hidden="true">/</span>
                  <a href={`/c/${(l as any).category.slug}`} className="font-medium hover:text-primary">{(l as any).category.name}</a>
                </>
              )}
              {(l as any).category?.slug && (l as any).subcategory?.slug && (
                <>
                  <span aria-hidden="true">/</span>
                  <a href={`/c/${(l as any).category.slug}/${(l as any).subcategory.slug}`} className="font-medium hover:text-primary">{(l as any).subcategory.name}</a>
                </>
              )}
            </nav>
          )}
          <h1 className="font-display text-2xl font-extrabold md:text-3xl">{l.title}</h1>
          <p className="my-4 font-display text-2xl font-extrabold text-primary">{priceLabel(l)}</p>
          {(l.city || l.state) && <p className="flex items-center gap-1 text-sm text-muted-foreground"><MapPin className="size-4" />{[l.city, l.state].filter(Boolean).join(', ')}</p>}
          <p className="my-6 whitespace-pre-wrap text-sm leading-relaxed">{l.description}</p>
          {data.store && (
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
              {data.seller?.is_verified && <BadgeCheck className="size-4 shrink-0 text-primary" aria-label="Verified seller" />}
            </Link>
          )}
          {data.specs.length > 0 && (
            <dl className="my-6 divide-y divide-border rounded-xl border bg-card px-4">
              {data.specs.map(s => (
                <div key={s.label} className="flex justify-between gap-4 py-3 text-sm"><dt className="text-muted-foreground">{s.label}</dt><dd className="font-semibold">{s.value}</dd></div>
              ))}
            </dl>
          )}
          <ProductLike listingId={l.id} isOwner={seller?.id === l.seller_id} />
          <ProductActions listingId={l.id} slug={slug} />
          {data.seller && data.store && (
            <Button asChild variant="whatsapp" className="mt-3 w-full">
              <a target="_blank" rel="noopener noreferrer" href={whatsappLink(data.seller.whatsapp_e164, data.store.display_name, [{ title: l.title, quantity: 1, url: typeof window === 'undefined' ? `/p/${slug}` : window.location.href, price: priceLabel(l) }])}>
                Enquire on WhatsApp
              </a>
            </Button>
          )}
        </div>
      </div>
      {data.related.length > 0 && (
        <section className="mt-12">
          <h2 className="mb-5 font-display text-xl font-bold">More from this seller's {((data.listing as any).catalogue_family?.name) ?? data.listing.family?.name ?? 'collection'}</h2>
          <div className="grid grid-cols-2 gap-3 md:grid-cols-4">{data.related.map(l => <ListingCard key={l.id} l={l} />)}</div>
        </section>
      )}
      {data.recommended.length > 0 && (
        <section className="mt-12" aria-label="Recommended products">
          <h2 className="mb-5 font-display text-xl font-bold">Recommended for you</h2>
          <div className="grid grid-cols-2 gap-3 md:grid-cols-4">{data.recommended.map(l => <ListingCard key={l.id} l={l} />)}</div>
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
