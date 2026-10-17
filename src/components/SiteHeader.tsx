import { Link, useNavigate } from '@tanstack/react-router';
import { useQueryClient } from '@tanstack/react-query';
import { ArrowUpRight, Search, Store, UserRound, Home, LogOut } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { useAuth } from '@/lib/auth';
import { supabase } from '@/integrations/supabase/client';

function useSignOut() {
  const qc = useQueryClient();
  const navigate = useNavigate();
  return async () => { await qc.cancelQueries(); qc.clear(); await supabase.auth.signOut(); navigate({ to: '/auth', replace: true }); };
}

export function SiteHeader() {
  const { user } = useAuth();
  const signOut = useSignOut();
  return <><header className="border-b border-ink-border bg-ink text-ink-foreground"><div className="mx-auto flex h-16 max-w-6xl items-center justify-between gap-4 px-5 md:h-20">
    <Link to="/" aria-label="Open Markets home" className="flex items-center gap-2 font-display text-xl font-extrabold"><span className="flex size-9 items-center justify-center rounded-md bg-primary text-primary-foreground">DB</span>MARKET<span className="ml-1 hidden border-l border-ink-border pl-3 text-[10px] font-medium text-ink-muted sm:inline">NIGERIA</span></Link>
    <div className="hidden items-center gap-6 text-sm md:flex">
      <Link to="/search" search={{ q: '', category: '' }} className="flex items-center gap-2"><Search className="size-4" />Explore</Link>
      {user ? <Button variant="inkGhost" onClick={signOut}><LogOut className="size-4" />Sign out</Button> : <Link to="/auth" className="flex items-center gap-2"><UserRound className="size-4" />Sign in</Link>}
      <Button asChild><Link to="/sell">Seller centre<ArrowUpRight /></Link></Button>
    </div>
    <div className="md:hidden">{user ? <Button variant="inkGhost" size="icon" aria-label="Sign out" onClick={signOut}><LogOut /></Button> : <Button asChild variant="inkGhost" size="sm"><Link to="/auth">Sign in</Link></Button>}</div>
  </div></header>
  <nav aria-label="Marketplace" className="border-b bg-card"><div className="mx-auto flex h-12 max-w-6xl items-center gap-7 px-5 text-xs font-semibold"><Link to="/search" search={{ q: '', category: '' }} className="flex h-full items-center border-b-2 border-primary">Products</Link><Link to="/services" className="flex items-center gap-2 text-muted-foreground">Services<span className="text-[9px] font-medium">COMING NEXT</span></Link><span className="ml-auto hidden text-xs font-normal text-muted-foreground sm:block">Find your next project essential.</span></div></nav></>;
}

export function BottomNav() {
  const { user } = useAuth();
  const item = 'flex flex-1 flex-col items-center gap-1 py-2 text-[11px] font-semibold text-ink-muted [&.active]:text-gold';
  return <nav aria-label="Primary" className="fixed inset-x-0 bottom-0 z-40 flex border-t border-ink-border bg-ink md:hidden">
    <Link to="/" className={item} activeOptions={{ exact: true }}><Home className="size-5" />Home</Link>
    <Link to="/search" search={{ q: '', category: '' }} className={item}><Search className="size-5" />Explore</Link>
    <Link to="/sell" className={item}><Store className="size-5" />Sell</Link>
    <Link to="/auth" className={item}><UserRound className="size-5" />{user ? 'Account' : 'Sign in'}</Link>
  </nav>;
}
