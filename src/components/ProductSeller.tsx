import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { Link } from '@tanstack/react-router';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import type { MySeller } from '@/lib/seller';
import { ListingWizard } from '@/components/ListingWizard';
import type { Database } from '@/integrations/supabase/types';

type Listing = Database['public']['Tables']['listings']['Row'];
export function ProductStudio({ seller, initialNew = false, listingId = '' }: { seller: MySeller; initialNew?: boolean; listingId?: string }) {
  const qc = useQueryClient(); const [selected, setSelected] = useState<Listing | null>(null); const [creating, setCreating] = useState(initialNew); const [dismissed,setDismissed]=useState(false);
  const { data: listings = [] } = useQuery({ queryKey: ['seller-listings', seller.id], queryFn: async () => { const r = await supabase.from('listings').select('*').eq('seller_id', seller.id).order('created_at', { ascending: false }); if (r.error) throw r.error; return r.data; } });
  const refresh = async () => {
    await qc.invalidateQueries({
      predicate: q => ['seller-listings', 'showroom', 'showroom-listings', 'public-feed', 'public-search', 'public-product'].includes(String(q.queryKey[0])),
    });
  };
  const requested = listingId && !dismissed ? listings.find(l => l.id === listingId) ?? null : null;
  if (listingId && !dismissed && !requested && !selected) return <p className="py-6">Loading selected product…</p>;
  if (creating || selected || requested) return <ListingWizard key={requested?.id ?? 'editor'} seller={seller} listing={selected ?? requested} onSaved={async l => { setSelected(l); setCreating(false); await refresh(); }} onBack={() => { setSelected(null); setCreating(false); setDismissed(true); }} />;
  return <div className="mt-8"><div className="flex flex-wrap gap-3"><Button onClick={() => setCreating(true)}>Create product</Button>{seller.store && <Button asChild variant="outline"><Link to="/s/$slug" params={{ slug: seller.store.slug }}>View showroom</Link></Button>}</div><div className="mt-8 divide-y">{listings.map(l => <div key={l.id} className="flex items-center justify-between gap-4 py-5"><div><h2 className="font-bold">{l.title}</h2><p className="text-sm text-muted-foreground">{l.status}</p></div><Button variant="outline" onClick={() => setSelected(l)}>Edit / review</Button></div>)}</div></div>;
}
