import { Link } from '@tanstack/react-router';
import { ArrowLeft, ArrowUpRight, Store, UserRound } from 'lucide-react';
import { Button } from '@/components/ui/button';
export function ComingNext({ seller = false }: { seller?: boolean }) {
  const Icon = seller ? Store : UserRound;
  return <main className="mx-auto min-h-[65vh] max-w-6xl px-5 py-16"><Link to="/" className="inline-flex items-center gap-2 text-sm text-muted-foreground"><ArrowLeft className="size-4" />Marketplace</Link><div className="max-w-xl py-16"><Icon className="mb-6 size-10 text-primary" /><p className="mb-4 text-xs font-bold uppercase text-muted-foreground">Coming next</p><h1 className="text-4xl font-bold">{seller ? 'Your next customer starts here.' : 'Welcome to DB MARKET.'}</h1><p className="mt-5 leading-relaxed text-muted-foreground">{seller ? 'The seller centre is not open yet. Seller registration, product uploads and publishing will be available in a later release.' : 'Account sign-in is not available in this preview. You can explore the demo marketplace without creating an account.'}</p><Button asChild className="mt-8"><Link to="/search" search={{ q: '', category: '' }}>Explore demo products<ArrowUpRight /></Link></Button></div></main>;
}
