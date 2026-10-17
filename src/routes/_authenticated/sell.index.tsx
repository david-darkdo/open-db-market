import { createFileRoute, Link } from '@tanstack/react-router';
import { Store } from 'lucide-react';
import { useAuth } from '@/lib/auth';
import { useMySeller } from '@/lib/seller';
import { Button } from '@/components/ui/button';
import { ProductStudio } from '@/components/ProductSeller';
import { SellerOnboarding } from '@/components/SellerOnboarding';
import { useQueryClient } from '@tanstack/react-query';
export const Route = createFileRoute('/_authenticated/sell/')({ validateSearch: (s: Record<string, unknown>)  : { new?: boolean; listing?: string } => ({ new: s['new'] === true || s['new'] === 'true', listing: typeof s['listing'] === 'string' ? s['listing'] : '' }), head: () => ({ meta: [{ title: 'Seller centre | Open Markets' }, { name: 'description', content: 'Manage your Open Markets showroom.' }, { property: 'og:title', content: 'Seller centre | Open Markets' }, { property: 'og:description', content: 'Manage your Open Markets showroom.' }, { property: 'og:type', content: 'website' }, { name: 'twitter:card', content: 'summary' }, { name: 'robots', content: 'noindex' }] }), component: SellerCentre });
function SellerCentre() {
  const intent = Route.useSearch();
  const { user } = useAuth();
  const qc = useQueryClient();
  const { data: seller, isLoading } = useMySeller(user?.id);
  return <main className="mx-auto min-h-[65vh] max-w-6xl px-5 py-16"><Store className="mb-6 size-10 text-primary" /><p className="mb-3 text-xs font-bold uppercase text-muted-foreground">Seller centre</p>
    {isLoading ? <p>Loading…</p> : seller ? <><h1 className="text-3xl font-bold">{seller.store?.display_name}</h1>{seller.mode === 'product' ? <ProductStudio seller={seller} initialNew={intent.new ?? false} listingId={intent.listing ?? ''} /> : <div className="mt-6 space-y-3"><p className="text-muted-foreground">Your service provider showroom is open. The service listing studio is coming next.</p>{seller.store && <Button asChild><Link to="/s/$slug" params={{ slug: seller.store.slug }}>View my showroom</Link></Button>}</div>}</> : <><h1 className="text-3xl font-bold">Seller centre</h1><SellerOnboarding onDone={() => { qc.invalidateQueries({ queryKey: ['my-seller'] }); }} /></>}
    <Button asChild variant="outline" className="mt-8"><Link to="/search" search={{ q: '', category: '', niche: '', city: '', scope: 'all' }}>Explore products</Link></Button></main>;
}
