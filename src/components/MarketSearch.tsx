import { useNavigate } from '@tanstack/react-router';
import { Search, MapPin } from 'lucide-react';
import { useState } from 'react';
import { Button } from '@/components/ui/button';
export function MarketSearch({ initial = '' }: { initial?: string }) {
  const [q, setQ] = useState(initial);
  const navigate = useNavigate();
  return <form role="search" onSubmit={e => { e.preventDefault(); navigate({ to: '/search', search: { q, category: '', niche: '', city: '', scope: 'all' } }); }} className="flex min-w-0 items-center gap-2 rounded-lg border bg-card p-2 text-card-foreground shadow-card">
    <Search className="ml-2 size-5 shrink-0 text-muted-foreground" aria-hidden="true" />
    <input aria-label="Search products" placeholder="What are you looking for?" value={q} onChange={e => setQ(e.target.value)} className="h-10 w-full min-w-0 bg-transparent text-sm outline-none focus-visible:ring-2 focus-visible:ring-ring" />
    <span className="hidden shrink-0 items-center gap-2 border-l px-4 text-xs text-muted-foreground sm:flex"><MapPin className="size-4" />Worldwide</span>
    <Button type="submit" className="shrink-0">Search</Button>
  </form>;
}
