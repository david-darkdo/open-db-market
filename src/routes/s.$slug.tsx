import { createFileRoute, Link, notFound } from '@tanstack/react-router';
import { queryOptions, useQueryClient, useSuspenseQuery } from '@tanstack/react-query';
import { BadgeCheck, MapPin, MessageCircle, Pencil, Plus, Store } from 'lucide-react';
import { useState } from 'react';
import { getShowroomFn } from '@/lib/public.functions';
import { pageHead } from '@/lib/seo';
import { ListingCard } from '@/components/ListingCard';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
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
  const cover = data.items.find(i => i.primary_path)?.primary_path;
  const avatar = store.logo_path ? publicMediaUrl(store.logo_path) : null;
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
        <div className="-mt-12 mb-3 flex items-end justify-between">
          <span className="grid size-24 shrink-0 place-items-center overflow-hidden rounded-full border-4 border-background bg-secondary font-display text-2xl font-extrabold text-primary md:size-28">
            {avatar ? <img src={avatar} alt={`${store.display_name} logo`} className="h-full w-full object-cover" /> : store.display_name.slice(0, 2).toUpperCase()}
          </span>
        </div>
        <h1 className="flex items-center gap-2 font-display text-2xl font-extrabold">
          {store.display_name}
          {seller.is_verified && <BadgeCheck className="size-5 text-primary" aria-label="Verified seller" />}
        </h1>
        <p className="text-sm text-muted-foreground">@{store.slug}</p>
        {(store.city || store.state) && (
          <p className="mt-1 flex items-center gap-1 text-xs text-muted-foreground"><MapPin className="size-3.5" />{[store.city, store.state].filter(Boolean).join(', ')}</p>
        )}
        <p className="mt-1 text-xs text-muted-foreground">{data.items.length} published product{data.items.length === 1 ? '' : 's'}</p>
        {store.bio && <p className="mt-3 max-w-xl text-sm leading-relaxed">{store.bio}</p>}

        {/* Fixed seller attributes */}
        <dl className="mt-4 grid grid-cols-2 gap-2 text-xs sm:grid-cols-4">
          {niche && <div className="rounded-lg border bg-card p-3"><dt className="text-muted-foreground">Niche</dt><dd className="mt-0.5 font-semibold">{niche.name}</dd></div>}
          <div className="rounded-lg border bg-card p-3"><dt className="text-muted-foreground">Vertical</dt><dd className="mt-0.5 font-semibold">{seller.mode === 'product' ? 'Products' : 'Services'}</dd></div>
          {(store.city || store.state) && <div className="rounded-lg border bg-card p-3"><dt className="text-muted-foreground">Location</dt><dd className="mt-0.5 font-semibold">{[store.city, store.state].filter(Boolean).join(', ')}</dd></div>}
          <div className="rounded-lg border bg-card p-3"><dt className="text-muted-foreground">Status</dt><dd className="mt-0.5 font-semibold">{seller.is_verified ? 'Verified seller' : 'Open Markets seller'}</dd></div>
        </dl>

        {/* Actions: owner vs visitor */}
        <div className="mt-4 flex flex-wrap gap-2">
          {isOwner ? (
            <>
              <Button asChild><Link to="/sell"><Pencil className="size-4" />Edit Profile</Link></Button>
              <Button asChild variant="outline"><Link to="/sell"><Plus className="size-4" />Add Product</Link></Button>
            </>
          ) : (
            <Button asChild variant="whatsapp">
              <a target="_blank" rel="noopener noreferrer" href={whatsappLink(seller.whatsapp_e164, store.display_name, [])}>
                <MessageCircle className="size-4" />Message on WhatsApp
              </a>
            </Button>
          )}
        </div>

        <hr className="my-6 border-border" />

        {/* Showroom grid */}
        <section aria-label={`${store.display_name} products`}>
          <h2 className="mb-4 flex items-center gap-2 text-sm font-bold"><Store className="size-4 text-primary" />Products</h2>
          <div className="grid grid-cols-2 gap-3 md:grid-cols-3">
            {data.items.map(l => <ListingCard key={l.id} l={l} />)}
          </div>
          {!data.items.length && <p className="py-12 text-center text-sm text-muted-foreground">No published products yet.</p>}
        </section>
      </div>
    </main>
  );
}
