import { createFileRoute, Link, notFound } from '@tanstack/react-router';
import { queryOptions, useInfiniteQuery, useQuery, useSuspenseQuery } from '@tanstack/react-query';
import { BadgeCheck, CreditCard, MapPin, MessageCircle, Pencil, Plus, Store } from 'lucide-react';
import { useState } from 'react';
import { getShowroomFn, getShowroomListingsFn, getOwnerInactiveShowroomListingsFn, SHOWROOM_PAGE } from '@/lib/public.functions';
import { pageHead } from '@/lib/seo';
import { ListingCard } from '@/components/ListingCard';
import { Button } from '@/components/ui/button';
import { ShowroomProfileEditor } from '@/components/ShowroomProfileEditor';
import { OwnerProductMenu } from '@/components/OwnerProductMenu';
import { ShowroomFollow } from '@/components/ShowroomFollow';
import { useAuth } from '@/lib/auth';
import { useMySeller } from '@/lib/seller';
import { formatMoney, publicMediaUrl, whatsappLink } from '@/lib/format';

const showroomQuery = (slug: string) => queryOptions({
  queryKey: ['showroom', slug],
  queryFn: async () => { const r = await getShowroomFn({ data: { slug } }); if (!r) throw notFound(); return r; },
  retry: 2,
  retryDelay: (attempt) => Math.min(500 * 2 ** attempt, 2_000),
});

export const Route = createFileRoute('/s/$slug')({
  loader: ({ context, params }) => context.queryClient.ensureQueryData(showroomQuery(params.slug)),
  head: ({ loaderData }) => pageHead(loaderData?.store.display_name ?? (loaderData?.seller?.mode === 'service' ? 'Profile' : 'Showroom'), loaderData?.store.bio ?? (loaderData?.seller?.mode === 'service' ? 'Explore this Zitro Market professional service profile.' : 'Explore this Zitro Market seller showroom.')),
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
  const { user } = useAuth();
  const { data: mySeller } = useMySeller(user?.id);
  const isOwner = !!mySeller && mySeller.id === data.seller.id;
  const [editing, setEditing] = useState(false);
  const store = data.store;
  const seller = data.seller;
  const niche = (seller as { niche?: { name: string; slug: string } | null }).niche;
  const cover = store.cover?.storage_path;
  const avatar = publicMediaUrl(store.avatar?.storage_path, 'thumb');
  const location = [store.city, store.state].filter(Boolean).join(', ');
  const subscriptionActive = data.subscriptionActive !== false;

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
          <span className="grid size-24 shrink-0 place-items-center overflow-hidden rounded-full border-4 border-background bg-secondary font-display text-2xl font-extrabold text-primary md:size-28">
            {avatar ? <img src={avatar} alt={`${store.display_name} profile photo`} className="h-full w-full object-cover" /> : store.display_name.slice(0, 2).toUpperCase()}
          </span>
        </div>
        <h1 className="flex items-center gap-2 font-display text-2xl font-extrabold">
          {store.display_name}
          {seller.is_verified && <BadgeCheck className="size-5 text-primary" aria-label="Verified seller" />}
        </h1>
        {store.bio && <p className="mt-3 max-w-xl text-sm leading-relaxed">{store.bio}</p>}
        <div className="mt-2 flex flex-wrap items-center gap-x-4 gap-y-1 text-sm">
          {location && (
            <Link to="/search" search={{ q: '', category: '', niche: '', city: store.city ?? '', scope: 'all' }} className="flex items-center gap-1 font-semibold text-primary hover:underline">
              <MapPin className="size-3.5" />{location}
            </Link>
          )}
          {niche && (
            <Link to="/search" search={{ q: '', category: '', niche: niche.slug, city: '', scope: 'all' }} className="font-semibold text-primary hover:underline">{niche.name}</Link>
          )}
        </div>

        {!subscriptionActive && (
          <section role="status" className="my-4 rounded-xl border border-amber-500/30 bg-amber-500/10 p-4">
            <p className="font-semibold text-amber-600">{seller.mode === 'service' ? 'Profile inactive' : 'Showroom inactive'}</p>
            <p className="mt-1 text-sm text-muted-foreground">{seller.mode === 'service' ? 'This service provider’s subscription has expired. Services are hidden until a plan is activated.' : 'This seller’s subscription has expired. Products and services are hidden until a plan is activated.'}</p>
            {isOwner && <Button asChild size="sm" className="mt-3"><Link to="/subscription">Reactivate subscription</Link></Button>}
          </section>
        )}
        {/* Actions: owner vs visitor */}
        <div className="mt-4 flex flex-wrap gap-2">
          {isOwner ? (
            <>
              <Button onClick={() => setEditing(e => !e)}><Pencil className="size-4" />{editing ? 'Close editor' : 'Edit Profile'}</Button>
              {seller.mode === 'product' ? (
                <Button asChild variant="outline"><Link to={subscriptionActive ? '/create' : '/subscription'}><Plus className="size-4" />{subscriptionActive ? 'Add Product' : 'Choose a Plan'}</Link></Button>
              ) : (
                <Button asChild variant="outline"><Link to={subscriptionActive ? '/sell' : '/subscription'} search={subscriptionActive ? { new: true } : undefined}><Plus className="size-4" />{subscriptionActive ? 'Add Service' : 'Choose a Plan'}</Link></Button>
              )}
              <Button asChild variant="outline"><Link to="/sell"><Store className="size-4" />Seller Centre</Link></Button>
              <Button asChild variant="outline"><Link to="/subscription"><CreditCard className="size-4" />Subscription</Link></Button>
            </>
          ) : (
            <Button asChild variant="whatsapp">
              <a target="_blank" rel="noopener noreferrer" href={whatsappLink(seller.whatsapp_e164, store.display_name, [])}>
                <MessageCircle className="size-4" />Message on WhatsApp
              </a>
            </Button>
          )}
        </div>

        {isOwner && editing && <ShowroomProfileEditor sellerId={seller.id} slug={slug} onDone={() => setEditing(false)} />}

        <ShowroomFollow sellerId={seller.id} isOwner={isOwner} count={data.followerCount} />
        <hr className="my-6 border-border" />

        {/* Showroom grid */}
        {seller.mode === 'service' && subscriptionActive && (
          <section aria-label="Service portfolio" className="space-y-6">
            {data.services.map((s: any) => (
              <article key={s.id} className="rounded-2xl border bg-card p-6 shadow-sm space-y-4">
                <div className="flex flex-wrap items-start justify-between gap-4">
                  <div>
                    {s.category?.name && (
                      <span className="rounded bg-primary/10 px-2.5 py-0.5 text-xs font-bold uppercase text-primary">
                        {s.category.name}
                      </span>
                    )}
                    <h2 className="mt-2 font-display text-xl font-bold">{s.title}</h2>
                    {(s.city || s.state) && (
                      <p className="mt-0.5 text-xs text-muted-foreground">
                        Coverage: {[s.city, s.state].filter(Boolean).join(', ')}
                      </p>
                    )}
                  </div>
                  {s.amount !== null && (
                    <div className="text-right">
                      <span className="font-mono text-base font-bold text-primary">
                        {s.is_starting_price ? 'From ' : ''}
                        {formatMoney(Number(s.amount), s.currency_code)}
                      </span>
                      {s.price_unit && (
                        <p className="text-[11px] text-muted-foreground">/ {s.price_unit}</p>
                      )}
                    </div>
                  )}
                </div>

                <p className="text-sm leading-relaxed whitespace-pre-line text-foreground/90">
                  {s.description}
                </p>

                {/* Capabilities & Specifications */}
                {s.service_attribute_values && s.service_attribute_values.length > 0 && (
                  <div className="rounded-xl border bg-secondary/20 p-3.5 space-y-1.5">
                    <p className="text-[11px] font-bold uppercase tracking-wider text-muted-foreground">Capabilities & Specs</p>
                    <div className="flex flex-wrap gap-2 pt-1">
                      {s.service_attribute_values.map((v: any) => {
                        const val = v.value_text ?? (v.value_number !== null ? String(v.value_number) : v.value_bool ? 'Yes' : 'No');
                        if (!val) return null;
                        return (
                          <div key={v.id} className="rounded-lg border bg-background/80 px-2.5 py-1 text-xs">
                            <span className="text-muted-foreground font-medium">{v.attr?.label}: </span>
                            <span className="font-semibold text-foreground">{val}{v.attr?.unit ? ' ' + v.attr.unit : ''}</span>
                          </div>
                        );
                      })}
                    </div>
                  </div>
                )}

                {/* Media grid */}
                {s.service_media && s.service_media.length > 0 && (
                  <div className="grid grid-cols-2 gap-3 pt-1">
                    {s.service_media.map((m: any, i: number) =>
                      m.media?.kind === 'video' ? (
                        <video
                          key={i}
                          controls
                          className="col-span-2 aspect-video w-full rounded-xl bg-black object-contain"
                          src={publicMediaUrl(m.media.storage_path) ?? ''}
                        />
                      ) : (
                        m.media && (
                          <img
                            key={i}
                            alt={s.title}
                            className="aspect-square w-full rounded-xl object-cover border"
                            src={publicMediaUrl(m.media.storage_path) ?? ''}
                          />
                        )
                      )
                    )}
                  </div>
                )}

                <div className="mt-2 flex flex-wrap items-center gap-2 border-t pt-3">
                  <Button asChild variant="whatsapp">
                    <a href={whatsappLink(seller.whatsapp_e164, s.title, [])} target="_blank" rel="noopener noreferrer">
                      <MessageCircle className="size-4" /> Enquire on WhatsApp
                    </a>
                  </Button>
                  {isOwner && (
                    <Button asChild variant="outline" size="sm">
                      <Link to="/sell">Manage in Studio</Link>
                    </Button>
                  )}
                </div>
              </article>
            ))}
            {!data.services.length && <p className="py-8 text-muted-foreground">No published services yet.</p>}
          </section>
        )}
        {seller.mode === 'product' && subscriptionActive && <ShowroomProducts sellerId={seller.id} facets={data.facets} families={data.families ?? []} total={data.productCount} initialListings={data.initialListings} isOwner={isOwner} card={{ seller_name: store.display_name, seller_slug: store.slug, seller_avatar_path: store.avatar?.storage_path ?? null, seller_verified: seller.is_verified }} label={`${store.display_name} products`} />}
        {seller.mode === 'product' && !subscriptionActive && isOwner && (
          <ExpiredOwnerProducts
            sellerId={seller.id}
            card={{ seller_name: store.display_name, seller_slug: store.slug, seller_avatar_path: store.avatar?.storage_path ?? null, seller_verified: seller.is_verified }}
          />
        )}
      </div>
    </main>
  );
}


type Facet = { category_id: string; category_name: string; category_slug: string; subcategory_id: string | null; subcategory_name: string | null; listings: number };
type ShowroomFamily = { id: string; name: string; slug: string; category_id: string; listings: number };
type InitialShowroomItem = Awaited<ReturnType<typeof getShowroomListingsFn>>[number];
function ShowroomProducts({ sellerId, facets, families = [], total, initialListings, isOwner, card, label }: { sellerId: string; facets: Facet[]; families?: ShowroomFamily[]; total: number; initialListings?: InitialShowroomItem[]; isOwner: boolean; card: { seller_name: string; seller_slug: string; seller_avatar_path: string | null; seller_verified: boolean }; label: string }) {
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
      {items.map(l => <div key={l.id} className="relative"><ListingCard l={{ ...l, ...card }} />{isOwner && <OwnerProductMenu id={l.id} slug={l.slug} />}</div>)}
    </div>
    {q.isLoading && <p className="py-8 text-center text-sm text-muted-foreground">Loading products…</p>}
    {!q.isLoading && !items.length && <p className="py-12 text-center text-sm text-muted-foreground">No published products{cat ? ' in this selection' : ' yet'}.</p>}
    {q.hasNextPage && <div className="mt-6 text-center"><Button variant="outline" disabled={q.isFetchingNextPage} onClick={() => void q.fetchNextPage()}>{q.isFetchingNextPage ? 'Loading…' : 'Load more'}</Button></div>}
  </section>;
}


function ExpiredOwnerProducts({ sellerId, card }: {
  sellerId: string;
  card: { seller_name: string; seller_slug: string; seller_avatar_path: string | null; seller_verified: boolean };
}) {
  const { data = [], isLoading, error } = useQuery({
    queryKey: ['expired-owner-showroom-preview', sellerId],
    queryFn: () => getOwnerInactiveShowroomListingsFn({ data: { sellerId } }),
  });
  return (
    <section aria-label="Your inactive products" className="mt-6">
      <div className="mb-3 flex items-center justify-between gap-3">
        <div>
          <h2 className="font-display text-lg font-bold">Your saved products</h2>
          <p className="text-xs text-muted-foreground">Only you can see these while your subscription is inactive. Edit them in Seller Centre; they will not appear publicly until you reactivate.</p>
        </div>
        <Button asChild size="sm" variant="outline"><Link to="/sell">Edit products</Link></Button>
      </div>
      {isLoading ? <p className="py-6 text-sm text-muted-foreground">Loading your saved products…</p> : error ? (
        <p role="alert" className="py-6 text-sm text-destructive">Your saved products could not be loaded.</p>
      ) : data.length ? (
        <div className="grid grid-cols-2 gap-3 md:grid-cols-3">
          {data.map((l: any) => (
            <div key={l.id} className="relative opacity-45 grayscale">
              <ListingCard l={{ ...l, ...card }} />
              <OwnerProductMenu id={l.id} slug={l.slug} />
              {l.is_draft && <span className="absolute bottom-2 left-2 rounded bg-background/90 px-2 py-1 text-[10px] font-bold">DRAFT</span>}
            </div>
          ))}
        </div>
      ) : <p className="py-8 text-center text-sm text-muted-foreground">No saved products yet.</p>}
    </section>
  );
}
