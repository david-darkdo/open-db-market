import { createFileRoute, Link } from '@tanstack/react-router';
import { SearchX, SlidersHorizontal } from 'lucide-react';
import { MarketSearch } from '@/components/MarketSearch';
import { ListingCard } from '@/components/ListingCard';
import { Button } from '@/components/ui/button';
import { demoListings, filterDemo, pageHead } from '@/lib/demo';
export const Route = createFileRoute('/search')({
  validateSearch: (search: Record<string, unknown>) => ({ q: typeof search['q'] === 'string' ? search['q'] : '', category: typeof search['category'] === 'string' ? search['category'] : '' }),
  head: () => pageHead('Explore products', 'Explore the DB MARKET demo collection of building materials in Nigeria.'), component: SearchPage,
});
function SearchPage() {
  const { q, category } = Route.useSearch();
  const navigate = Route.useNavigate();
  const items = filterDemo(q, category);
  return <main className="mx-auto min-h-[70vh] max-w-6xl px-5 py-10"><p className="text-xs text-muted-foreground"><Link to="/">Home</Link> / Explore products</p><h1 className="my-6 text-3xl font-bold">Find the right materials.</h1><MarketSearch key={q} initial={q} /><div className="my-7 flex flex-wrap items-center justify-between gap-4"><p className="text-sm text-muted-foreground">{items.length} demo {items.length === 1 ? 'product' : 'products'}{q ? ` for “${q}”` : ''}</p><label className="flex items-center gap-2 text-sm"><SlidersHorizontal className="size-4" />Category<select aria-label="Filter by category" value={category} onChange={e => navigate({ search: { q, category: e.target.value } })} className="max-w-52 rounded-md border bg-card p-2"><option value="">All categories</option>{demoListings.map(item => <option key={item.category}>{item.category}</option>)}</select></label></div><p className="mb-5 text-xs text-muted-foreground">Demo collection · Illustrative photos and prices, not live seller inventory.</p>{items.length ? <div className="grid grid-cols-2 gap-4 md:grid-cols-4">{items.map(item => <ListingCard key={item.slug} l={item} />)}</div> : <div className="py-20 text-center"><SearchX className="mx-auto mb-4 size-10 text-muted-foreground" /><h2 className="text-xl font-bold">No demo products match</h2><p className="mt-2 text-muted-foreground">Try tiles, wood, bathroom or roofing.</p><Button asChild variant="outline" className="mt-5"><Link to="/search" search={{ q: '', category: '' }}>Clear filters</Link></Button></div>}</main>;
}
