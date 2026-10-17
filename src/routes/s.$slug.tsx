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

        {isOwner && editing && <EditProfileForm sellerId={seller.id} store={store} slug={slug} onDone={() => setEditing(false)} />}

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

function EditProfileForm({ sellerId, store, slug, onDone }: { sellerId: string; store: { display_name: string; tagline: string | null; bio: string | null; city: string | null; state: string | null }; slug: string; onDone: () => void }) {
  const qc = useQueryClient();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [message, setMessage] = useState('');
  return (
    <form
      className="mt-5 max-w-xl space-y-4 rounded-xl border bg-card p-5"
      onSubmit={async (e) => {
        e.preventDefault();
        const f = new FormData(e.currentTarget);
        const get = (k: string) => String(f.get(k) ?? '').trim();
        setBusy(true); setError(''); setMessage('');
        try {
          const r = await supabase.from('storefronts').update({
            display_name: get('display_name'),
            tagline: get('tagline') || null,
            bio: get('bio') || null,
            city: get('city') || null,
            state: get('state') || null,
          }).eq('seller_id', sellerId);
          if (r.error) throw r.error;
          await qc.invalidateQueries({ queryKey: ['showroom', slug] });
          setMessage('Profile saved');
          onDone();
        } catch (x) { setError(parseDbError(x).message); } finally { setBusy(false); }
      }}
    >
      <h2 className="text-base font-bold">Edit showroom profile</h2>
      <div><Label htmlFor="display_name">Showroom name</Label><Input id="display_name" name="display_name" defaultValue={store.display_name} required /></div>
      <div><Label htmlFor="tagline">Tagline</Label><Input id="tagline" name="tagline" defaultValue={store.tagline ?? ''} /></div>
      <div><Label htmlFor="bio">Description</Label><textarea id="bio" name="bio" defaultValue={store.bio ?? ''} maxLength={1000} className="min-h-24 w-full rounded-md border bg-card p-3 text-sm" /></div>
      <div className="grid gap-4 sm:grid-cols-2">
        <div><Label htmlFor="city">City</Label><Input id="city" name="city" defaultValue={store.city ?? ''} /></div>
        <div><Label htmlFor="state">State / region</Label><Input id="state" name="state" defaultValue={store.state ?? ''} /></div>
      </div>
      <Button disabled={busy} type="submit">{busy ? 'Saving…' : 'Save profile'}</Button>
      {error && <p role="alert" className="text-sm text-destructive">{error}</p>}
      {message && <p role="status" className="text-sm text-primary">{message}</p>}
    </form>
  );
}
