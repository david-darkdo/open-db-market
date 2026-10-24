import { useState } from 'react';
import { createFileRoute, Link, notFound } from '@tanstack/react-router';
import { queryOptions, useSuspenseQuery } from '@tanstack/react-query';
import { BadgeCheck, Briefcase, ExternalLink, MapPin, MessageCircle, Play, Video, Wrench } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { formatMoney, priceLabel, publicMediaUrl, whatsappLink } from '@/lib/format';
import { getServiceFn } from '@/lib/public.functions';
import { pageHead } from '@/lib/seo';
import { useAuth } from '@/lib/auth';
import { useMySeller } from '@/lib/seller';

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
  head: ({ loaderData }) =>
    pageHead(
      loaderData?.service.title ? `${loaderData.service.title} — Zitro Market` : 'Service Offering — Zitro Market',
      loaderData?.service.description ?? 'View verified service offerings and portfolio work on Zitro Market.'
    ),
  errorComponent: () => (
    <main className="mx-auto max-w-4xl px-4 py-16 text-center">
      <p role="alert" className="text-base font-semibold text-foreground">Service could not load.</p>
      <p className="mt-1 text-xs text-muted-foreground">It may be unavailable or under review.</p>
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
  const attrs = data.attributes;
  const isOwner = mySeller?.id === s.seller_id;

  const [activeMediaIdx, setActiveMediaIdx] = useState(0);
  const activeMedia = media[activeMediaIdx] ?? media[0] ?? null;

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
        {/* Gallery / Media Column */}
        <div className="space-y-3">
          <div className="relative aspect-4/3 w-full overflow-hidden rounded-2xl border bg-black/90">
            {activeMedia ? (
              activeMedia.kind === 'video' ? (
                <video
                  controls
                  playsInline
                  src={publicMediaUrl(activeMedia.storage_path) ?? ''}
                  className="size-full object-contain"
                />
              ) : (
                <img
                  src={publicMediaUrl(activeMedia.storage_path, 'detail') ?? ''}
                  alt={activeMedia.caption || s.title}
                  className="size-full object-cover"
                />
              )
            ) : (
              <div className="grid size-full place-items-center text-xs text-muted-foreground">
                <Briefcase className="size-10 opacity-30 mb-2" />
                <span>No portfolio media provided</span>
              </div>
            )}
            {activeMedia?.caption && (
              <div className="absolute inset-x-0 bottom-0 bg-black/60 p-2 text-center text-xs text-white backdrop-blur-xs">
                {activeMedia.caption}
              </div>
            )}
          </div>

          {/* Thumbnail list */}
          {media.length > 1 && (
            <div className="flex gap-2 overflow-x-auto pb-1 scrollbar-none">
              {media.map((m: any, idx: number) => {
                const isSelected = idx === activeMediaIdx;
                const thumbUrl = publicMediaUrl(m.storage_path, 'thumb');
                return (
                  <button
                    key={m.id || idx}
                    type="button"
                    onClick={() => setActiveMediaIdx(idx)}
                    className={`relative size-16 shrink-0 overflow-hidden rounded-lg border-2 transition ${
                      isSelected ? 'border-primary ring-2 ring-primary ring-offset-2' : 'border-border opacity-70 hover:opacity-100'
                    }`}
                  >
                    {m.kind === 'video' ? (
                      <div className="grid size-full place-items-center bg-black/90 text-white">
                        <Video className="size-5" />
                      </div>
                    ) : (
                      <img src={thumbUrl ?? ''} alt="" className="size-full object-cover" />
                    )}
                  </button>
                );
              })}
            </div>
          )}
        </div>

        {/* Details & Enquire Column */}
        <div>
          <div className="flex flex-wrap items-center gap-2">
            {s.category?.name && (
              <span className="rounded-full bg-primary/10 px-3 py-1 text-xs font-bold uppercase tracking-wider text-primary">
                {s.category.name}
              </span>
            )}
            {s.subcategory?.name && (
              <span className="rounded-full bg-secondary px-3 py-1 text-xs font-medium text-foreground">
                {s.subcategory.name}
              </span>
            )}
          </div>

          <h1 className="mt-3 font-display text-2xl font-extrabold tracking-tight md:text-3xl text-foreground">
            {s.title}
          </h1>

          <div className="my-4 flex items-baseline gap-2">
            <span className="font-display text-2xl font-extrabold text-primary">
              {priceLabel(s)}
            </span>
          </div>

          {(s.city || s.state) && (
            <p className="flex items-center gap-1.5 text-sm text-muted-foreground">
              <MapPin className="size-4 shrink-0 text-primary" />
              <span>Service Coverage: {[s.city, s.state, s.country_code].filter(Boolean).join(', ')}</span>
            </p>
          )}

          {/* Provider / Showroom Link */}
          {store && (
            <div className="my-6 rounded-2xl border bg-card p-4">
              <div className="flex items-center justify-between gap-3">
                <Link
                  to="/s/$slug"
                  params={{ slug: store.slug }}
                  className="flex min-w-0 items-center gap-3 hover:text-primary transition"
                >
                  <span className="grid size-11 shrink-0 place-items-center overflow-hidden rounded-full border bg-secondary font-display text-sm font-bold text-primary">
                    {publicMediaUrl((store as any).avatar?.storage_path, 'thumb') ? (
                      <img
                        src={publicMediaUrl((store as any).avatar?.storage_path, 'thumb')!}
                        alt={store.display_name}
                        className="size-full object-cover"
                      />
                    ) : (
                      store.display_name.slice(0, 2).toUpperCase()
                    )}
                  </span>
                  <div className="min-w-0">
                    <p className="flex items-center gap-1 font-bold text-sm truncate">
                      <span>{store.display_name}</span>
                      {s.seller?.is_verified && <BadgeCheck className="size-4 shrink-0 text-primary" aria-label="Verified provider" />}
                    </p>
                    <p className="text-xs text-muted-foreground truncate">{store.tagline || 'Verified Zitro Market Provider'}</p>
                  </div>
                </Link>

                <Button asChild size="sm" variant="outline">
                  <Link to="/s/$slug" params={{ slug: store.slug }}>
                    Showroom <ExternalLink className="ml-1.5 size-3" />
                  </Link>
                </Button>
              </div>
            </div>
          )}

          {/* Service Description */}
          <div className="my-6 space-y-2">
            <h2 className="text-sm font-bold uppercase tracking-wider text-muted-foreground">About This Service</h2>
            <p className="whitespace-pre-wrap text-sm leading-relaxed text-foreground/90">{s.description}</p>
          </div>

          {/* Capabilities & Specifications */}
          {attrs.length > 0 && (
            <div className="my-6 space-y-2">
              <h2 className="text-sm font-bold uppercase tracking-wider text-muted-foreground">Capabilities & Specifications</h2>
              <dl className="divide-y divide-border rounded-xl border bg-card px-4">
                {attrs.map((a: any) => (
                  <div key={a.label} className="flex justify-between gap-4 py-3 text-sm">
                    <dt className="text-muted-foreground">{a.label}</dt>
                    <dd className="font-semibold text-foreground text-right">{a.value}</dd>
                  </div>
                ))}
              </dl>
            </div>
          )}

          {/* Actions */}
          <div className="mt-8 space-y-3">
            {waUrl && (
              <Button asChild size="lg" variant="whatsapp" className="w-full text-base font-bold shadow-sm">
                <a target="_blank" rel="noopener noreferrer" href={waUrl}>
                  <MessageCircle className="mr-2 size-5" /> Enquire on WhatsApp
                </a>
              </Button>
            )}

            {isOwner && (
              <Button asChild variant="outline" className="w-full">
                <Link to="/sell">Manage Service in Seller Studio</Link>
              </Button>
            )}
          </div>
        </div>
      </div>
    </main>
  );
}
