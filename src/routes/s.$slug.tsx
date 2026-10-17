import { createFileRoute, Link, notFound } from '@tanstack/react-router';
import { queryOptions, useQueryClient, useSuspenseQuery } from '@tanstack/react-query';
import { BadgeCheck, MapPin, MessageCircle, Pencil, Plus, Store } from 'lucide-react';
import { useState } from 'react';
import { getShowroomFn } from '@/lib/public.functions';
import { pageHead } from '@/lib/seo';
import { ListingCard } from '@/components/ListingCard';
import { Button } from '@/components/ui/button';
import { ShowroomProfileEditor } from '@/components/ShowroomProfileEditor';
import { OwnerProductMenu } from '@/components/OwnerProductMenu';
import { ShowroomFollow } from '@/components/ShowroomFollow';
import { Label } from '@/components/ui/label';
import { useAuth } from '@/lib/auth';
import { useMySeller } from '@/lib/seller';
import { publicMediaUrl, whatsappLink } from '@/lib/format';
import { supabase } from '@/integrations/supabase/client';
import { parseDbError } from '@/lib/db-errors';

const showroomQuery = (slug: string) => queryOptions({
  queryKey: ['showroom', slug],
  queryFn: async () => { const r = await getShowroomFn({ data: { slug } }); if (!r) throw notFound(); return r; },
});

export const Route = createFileRoute('/s/$slug')({
  loader: ({ context, params }) => context.queryClient.ensureQueryData(showroomQuery(params.slug)),
  head: ({ loaderData }) => pageHead(loaderData?.store.display_name ?? 'Showroom unavailable', loaderData?.store.bio ?? 'Explore this Open Markets seller showroom.'),
  errorComponent: () => <p role="alert" className="p-10">Showroom could not load.</p>,
  notFoundComponent: () => <p className="p-10">Showroom not found.</p>,
  component: Showroom,
});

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
  const avatar = publicMediaUrl(store.avatar?.storage_path);
  const location = [store.city, store.state].filter(Boolean).join(', ');

  return (
    <main className="mx-auto max-w-4xl pb-24">
      {/* Cover */}
      <div className="relative h-40 w-full overflow-hidden bg-secondary md:h-56">
        {cover ? (
          <img src={publicMediaUrl(cover) ?? ''} alt="" className="h-full w-full object-cover" />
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
        <p className="text-sm text-muted-foreground">@{store.slug}</p>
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
          <span className="text-xs text-muted-foreground">{data.items.length} published product{data.items.length === 1 ? '' : 's'}</span>
        </div>

        {/* Actions: owner vs visitor */}
        <div className="mt-4 flex flex-wrap gap-2">
          {isOwner ? (
            <>
              <Button onClick={() => setEditing(e => !e)}><Pencil className="size-4" />{editing ? 'Close editor' : 'Edit Profile'}</Button>
              {seller.mode === 'product' && <Button asChild variant="outline"><Link to="/create"><Plus className="size-4" />Add Product</Link></Button>}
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
        {seller.mode === 'service' && <section aria-label="Service portfolio" className="space-y-6">{data.services.map(s=><article key={s.id} className="border-b pb-5"><h2 className="text-lg font-bold">{s.title}</h2><p className="my-2 text-sm">{s.description}</p><div className="grid grid-cols-2 gap-3">{s.service_media.map((m,i)=>m.media?.kind==='video' ? <video key={i} controls className="col-span-2 w-full" src={publicMediaUrl(m.media.storage_path) ?? ''} /> : m.media && <img key={i} alt={s.title} className="aspect-square w-full object-cover" src={publicMediaUrl(m.media.storage_path) ?? ''} />)}</div><Button asChild variant="whatsapp" className="mt-3"><a href={whatsappLink(seller.whatsapp_e164,s.title,[])} target="_blank" rel="noopener noreferrer"><MessageCircle className="size-4" />Enquire on WhatsApp</a></Button></article>)}{!data.services.length && <p className="py-8 text-muted-foreground">No published services yet.</p>}</section>}
        {seller.mode === 'product' && <section aria-label={`${store.display_name} products`}>
          <h2 className="mb-4 flex items-center gap-2 text-sm font-bold"><Store className="size-4 text-primary" />Products</h2>
          <div className="grid grid-cols-2 gap-3 md:grid-cols-3">
            {data.items.map(l => <div key={l.id} className="relative"><ListingCard l={l} />{isOwner && <OwnerProductMenu id={l.id} slug={l.slug} />}</div>)}
          </div>
          {!data.items.length && <p className="py-12 text-center text-sm text-muted-foreground">No published products yet.</p>}
        </section>}
      </div>
    </main>
  );
}

