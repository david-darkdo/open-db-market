import { Link, useNavigate } from "@tanstack/react-router";
import { Menu, Search, ShoppingBag, Store, LogOut, LogIn, User as UserIcon } from "lucide-react";
import { useState } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Button } from "@/components/ui/button";
import { Sheet, SheetContent, SheetHeader, SheetTitle, SheetTrigger } from "@/components/ui/sheet";
import { useAuth } from "@/lib/auth";
import { supabase } from "@/integrations/supabase/client";

export function SiteHeader() {
  const { user } = useAuth();
  const navigate = useNavigate();
  const qc = useQueryClient();
  const [q, setQ] = useState("");
  const [open, setOpen] = useState(false);

  async function signOut() {
    await qc.cancelQueries();
    qc.clear();
    await supabase.auth.signOut();
    setOpen(false);
    navigate({ to: "/auth", replace: true });
  }

  return (
    <header className="sticky top-0 z-40 border-b border-ink-border bg-ink text-ink-foreground">
      <div className="mx-auto flex h-14 max-w-6xl items-center gap-3 px-4">
        <Link to="/" className="shrink-0 font-display text-lg font-extrabold tracking-tight">
          DB <span className="text-brand">MARKET</span>
        </Link>
        <form
          className="relative hidden flex-1 md:block"
          onSubmit={(e) => {
            e.preventDefault();
            navigate({ to: "/search", search: { q } });
          }}
        >
          <Search className="absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-ink-muted" />
          <input
            value={q}
            onChange={(e) => setQ(e.target.value)}
            placeholder="Search tiles, doors, sellers, Lagos…"
            className="h-9 w-full rounded-full border border-ink-border bg-ink-border/40 pl-9 pr-4 text-sm text-ink-foreground placeholder:text-ink-muted focus:outline-none focus:ring-1 focus:ring-primary"
          />
        </form>
        <div className="ml-auto flex items-center gap-1">
          <Button asChild variant="inkGhost" size="icon" className="md:hidden" aria-label="Search">
            <Link to="/search"><Search /></Link>
          </Button>
          <Button asChild variant="inkGhost" size="icon" aria-label="Cart">
            <Link to="/cart"><ShoppingBag /></Link>
          </Button>
          <Sheet open={open} onOpenChange={setOpen}>
            <SheetTrigger asChild>
              <Button variant="inkGhost" size="icon" aria-label="Menu"><Menu /></Button>
            </SheetTrigger>
            <SheetContent className="w-72">
              <SheetHeader><SheetTitle className="font-display">Menu</SheetTitle></SheetHeader>
              <nav className="mt-4 flex flex-col gap-1 px-2 text-sm">
                {user ? (
                  <>
                    <p className="flex items-center gap-2 px-3 py-2 text-muted-foreground"><UserIcon className="h-4 w-4" />{user.email}</p>
                    <Link to="/sell" onClick={() => setOpen(false)} className="flex items-center gap-2 rounded-lg px-3 py-2 hover:bg-muted"><Store className="h-4 w-4" />Seller centre</Link>
                    <Link to="/cart" onClick={() => setOpen(false)} className="flex items-center gap-2 rounded-lg px-3 py-2 hover:bg-muted"><ShoppingBag className="h-4 w-4" />My cart</Link>
                    <button onClick={signOut} className="flex items-center gap-2 rounded-lg px-3 py-2 text-left hover:bg-muted"><LogOut className="h-4 w-4" />Sign out</button>
                  </>
                ) : (
                  <Link to="/auth" onClick={() => setOpen(false)} className="flex items-center gap-2 rounded-lg px-3 py-2 hover:bg-muted"><LogIn className="h-4 w-4" />Sign in / Join</Link>
                )}
                <Link to="/search" onClick={() => setOpen(false)} className="flex items-center gap-2 rounded-lg px-3 py-2 hover:bg-muted"><Search className="h-4 w-4" />Browse marketplace</Link>
              </nav>
            </SheetContent>
          </Sheet>
        </div>
      </div>
    </header>
  );
}
