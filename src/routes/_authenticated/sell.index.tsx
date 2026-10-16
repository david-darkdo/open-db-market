import { createFileRoute, Link } from '@tanstack/react-router';
import { Store } from 'lucide-react';
import { useAuth } from '@/lib/auth';
import { useMySeller } from '@/lib/seller';
import { Button } from '@/components/ui/button';
export const Route = createFileRoute('/_authenticated/sell/')({ head: () => ({ meta: [{ title: 'Seller centre | DB MARKET' }, { name: 'description', content: 'Manage your DB MARKET showroom.' }, { property: 'og:title', content: 'Seller centre | DB MARKET' }, { property: 'og:description', content: 'Manage your DB MARKET showroom.' }, { property: 'og:type', content: 'website' }, { name: 'twitter:card', content: 'summary' }, { name: 'robots', content: 'noindex' }] }), component: SellerCentre });
function SellerCentre() {
  const { user } = useAuth();
  const { data: seller, isLoading } = useMySeller(user?.id);
  return <main className="mx-auto min-h-[65vh] max-w-6xl px-5 py-16"><Store className="mb-6 size-10 text-primary" /><p className="mb-3 text-xs font-bold uppercase text-muted-foreground">Seller centre</p>
    {isLoading ? <p>Loading…</p> : seller ? <h1 className="text-3xl font-bold">{seller.store?.display_name}</h1> : <><h1 className="text-3xl font-bold">You're signed in as {user?.email}.</h1><p className="mt-4 max-w-xl text-muted-foreground">Showroom onboarding and the listing studio are being built next. Nothing here is live yet.</p></>}
    <Button asChild variant="outline" className="mt-8"><Link to="/search" search={{ q: '', category: '' }}>Explore products</Link></Button></main>;
}
