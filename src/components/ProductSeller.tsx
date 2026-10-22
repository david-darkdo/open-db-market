import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { Link } from '@tanstack/react-router';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import type { MySeller } from '@/lib/seller';
import { ListingWizard } from '@/components/ListingWizard';
import type { Database } from '@/integrations/supabase/types';

type Listing = Database['public']['Tables']['listings']['Row'];

export function ProductStudio({
  seller,
  initialNew = false,
  listingId = '',
}: {
  seller: MySeller;
  initialNew?: boolean;
  listingId?: string;
}) {
  const qc = useQueryClient();
  const [selected, setSelected] = useState<Listing | null>(null);
  const [creating, setCreating] = useState(initialNew);
  const [dismissed, setDismissed] = useState(false);

  const { data: listings = [] } = useQuery({
    queryKey: ['seller-listings', seller.id],
    queryFn: async () => {
      const r = await supabase
        .from('listings')
        .select('*')
        .eq('seller_id', seller.id)
        .order('created_at', { ascending: false });
      if (r.error) throw r.error;
      return r.data;
    },
  });

  const refresh = async () => {
    await qc.invalidateQueries({
      predicate: q =>
        ['seller-listings', 'showroom', 'showroom-listings', 'public-feed', 'public-search', 'public-product'].includes(
          String(q.queryKey[0])
        ),
    });
  };

  const requested = listingId && !dismissed ? listings.find(l => l.id === listingId) ?? null : null;

  if (listingId && !dismissed && !requested && !selected) {
    return <p className="py-6 text-sm text-muted-foreground">Loading selected product…</p>;
  }

  // When creating or editing, render ListingWizard directly without the hero
  if (creating || selected || requested) {
    return (
      <ListingWizard
        key={requested?.id ?? selected?.id ?? 'new-listing'}
        seller={seller}
        listing={selected ?? requested}
        onSaved={async l => {
          setSelected(l);
          setCreating(false);
          await refresh();
        }}
        onBack={() => {
          setSelected(null);
          setCreating(false);
          setDismissed(true);
        }}
      />
    );
  }

  return (
    <div>
      <div className="mb-6 flex flex-wrap items-center justify-between gap-4">
        <div>
          <h1 className="font-display text-2xl font-black tracking-tight">{seller.store?.display_name}</h1>
          <p className="text-xs font-semibold uppercase text-muted-foreground">Seller Centre · Products</p>
        </div>
        <div className="flex flex-wrap gap-2">
          <Button onClick={() => setCreating(true)}>Create product</Button>
          {seller.store && (
            <Button asChild variant="outline">
              <Link to="/s/$slug" params={{ slug: seller.store.slug }}>View showroom</Link>
            </Button>
          )}
        </div>
      </div>

      <div className="divide-y rounded-xl border bg-card">
        {listings.map(l => (
          <div key={l.id} className="flex items-center justify-between gap-4 p-4">
            <div>
              <h2 className="text-sm font-bold">{l.title}</h2>
              <p className="text-xs text-muted-foreground capitalize">{l.status}</p>
            </div>
            <Button variant="outline" size="sm" onClick={() => setSelected(l)}>
              Edit / review
            </Button>
          </div>
        ))}
        {listings.length === 0 && (
          <div className="p-8 text-center text-sm text-muted-foreground">
            No products listed yet. Click &quot;Create product&quot; above to list your first item.
          </div>
        )}
      </div>
    </div>
  );
}
