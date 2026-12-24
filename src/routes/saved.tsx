import { createFileRoute, Link } from '@tanstack/react-router';
import { queryOptions, useSuspenseQuery } from '@tanstack/react-query';
import { Button } from '@/components/ui/button';
import { ListingCard } from '@/components/ListingCard';
import { PageErrorState } from '@/components/PageErrorState';
import { useAuth } from '@/lib/auth';
import { getSavedFn } from '@/lib/cart.functions';
import { pageHead } from '@/lib/seo';

const savedQuery = queryOptions({ queryKey: ['saved'], queryFn: () => getSavedFn() });

export const Route = createFileRoute('/saved')({
  head: () => pageHead('Saved Items', 'Products you saved on Zitro Market.', { noindex: true }),
  errorComponent: () => (
    <PageErrorState
      title="Saved items could not load."
      message="Check your connection and try again."
      buttonLabel="Reload page"
      secondaryHome
    />
  ),
  component: SavedPage,
});

function SavedPage() {
  const { user, loading } = useAuth();
  if (loading) return <main className="p-10 text-sm text-muted-foreground">Loading…</main>;
  if (!user) {
    return (
      <main className="mx-auto max-w-md px-5 py-20 text-center">
        <h1 className="text-2xl font-bold">Saved items</h1>
        <p className="mt-3 text-sm text-muted-foreground">Sign in to keep a list of products you love.</p>
        <Button asChild className="mt-6"><Link to="/auth" search={{ redirect: '/saved' }}>Sign in</Link></Button>
      </main>
    );
  }
  return <SavedBody />;
}

function SavedBody() {
  const { data } = useSuspenseQuery(savedQuery);
  return (
    <main className="mx-auto max-w-6xl px-4 pb-24 pt-6">
      <h1 className="mb-4 font-display text-xl font-extrabold">Saved Items</h1>
      <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
        {data.map(l => <ListingCard key={l.id} l={l} />)}
      </div>
      {!data.length && <p className="py-16 text-center text-sm text-muted-foreground">Nothing saved yet. Tap the heart on any product to keep it here.</p>}
    </main>
  );
}
