import { createFileRoute, Link, useNavigate } from '@tanstack/react-router';
import { useQueryClient } from '@tanstack/react-query';
import { BadgeCheck, CreditCard, Heart, LogOut, Moon, Settings, ShieldCheck, ShoppingCart, Store, Sun, UserRound } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { useAuth } from '@/lib/auth';
import { useMySeller } from '@/lib/seller';
import { useIsAdmin } from '@/lib/admin';
import { supabase } from '@/integrations/supabase/client';
import { pageHead } from '@/lib/seo';
import { setTheme, useTheme } from '@/lib/theme';

export const Route = createFileRoute('/settings')({
  head: () => pageHead('Settings', 'Your Zitro Market account settings.', { noindex: true }),
  component: SettingsPage,
});

function SettingsPage() {
  const { user, loading } = useAuth();
  const { data: seller, isLoading: sellerLoading, isFetching: sellerFetching } = useMySeller(user?.id);
  const { data: isAdmin } = useIsAdmin(user?.id);
  const theme = useTheme();
  const qc = useQueryClient();
  const navigate = useNavigate();

  if (loading || sellerLoading || (user && sellerFetching)) {
    return <main className="p-10 text-center text-sm text-muted-foreground">Loading settings…</main>;
  }

  if (!user) {
    return (
      <main className="mx-auto max-w-md px-5 py-20 text-center">
        <Settings className="mx-auto size-12 text-muted-foreground" />
        <h1 className="mt-4 text-2xl font-bold">Account Settings</h1>
        <p className="mt-3 text-sm text-muted-foreground">Sign in to manage your account settings and preferences.</p>
        <Button asChild className="mt-6">
          <Link to="/auth" search={{ redirect: '/settings' }}>Sign in</Link>
        </Button>
      </main>
    );
  }

  const row = 'flex items-center gap-3 rounded-lg border bg-card px-4 py-3.5 text-sm font-semibold transition-colors hover:border-primary';

  return (
    <main className="mx-auto max-w-xl px-4 pb-24 pt-6">
      <div className="mb-6 flex items-center justify-between">
        <div className="flex items-center gap-3">
          <span className="grid size-14 shrink-0 place-items-center rounded-full bg-secondary font-display text-lg font-bold text-primary">
            {(user.email ?? 'U').slice(0, 2).toUpperCase()}
          </span>
          <div className="min-w-0">
            <h1 className="truncate font-display text-xl font-extrabold">{user.email}</h1>
            <p className="text-xs text-muted-foreground">
              {seller
                ? `${seller.mode === 'product' ? 'Product merchant' : 'Service provider'} · ${seller.niche?.name ?? 'Active seller'}`
                : 'Buyer account'}
            </p>
          </div>
        </div>
      </div>

      <div className="space-y-2">
        <h2 className="mb-2 text-xs font-bold uppercase tracking-wider text-muted-foreground">Navigation & Shortcuts</h2>

        {seller?.store && (
          <Link to="/s/$slug" params={{ slug: seller.store.slug }} className={row}>
            {seller.mode === 'service' ? <UserRound className="size-5 text-primary" /> : <Store className="size-5 text-primary" />}
            {seller.mode === 'service' ? 'My Profile (Public Showroom)' : 'My Showroom'}
            {seller.is_verified && <BadgeCheck className="size-4 text-primary" aria-label="Verified" />}
          </Link>
        )}

        <Link to="/sell" className={row}>
          <Store className="size-5 text-primary" />
          {seller ? (seller.mode === 'service' ? 'Service Studio' : 'Seller Centre') : 'Open a Seller Showroom'}
        </Link>

        <Link to="/subscription" className={row}>
          <CreditCard className="size-5 text-primary" />Subscriptions & Plans
        </Link>

        <Link to="/cart" className={row}>
          <ShoppingCart className="size-5 text-primary" />Shopping Cart
        </Link>

        <Link to="/saved" className={row}>
          <Heart className="size-5 text-primary" />Saved Items
        </Link>

        {isAdmin && (
          <Link to="/admin" className={row}>
            <ShieldCheck className="size-5 text-primary" />Command Center
            <span className="ml-auto text-[9px] font-medium text-muted-foreground">ADMIN ONLY</span>
          </Link>
        )}
      </div>

      <div className="mt-6 space-y-2">
        <h2 className="mb-2 text-xs font-bold uppercase tracking-wider text-muted-foreground">Preferences</h2>

        <button
          type="button"
          onClick={() => setTheme(theme === 'dark' ? 'light' : 'dark')}
          className={`${row} w-full text-left`}
        >
          {theme === 'dark' ? <Sun className="size-5 text-primary" /> : <Moon className="size-5 text-primary" />}
          <span>Theme: {theme === 'dark' ? 'Dark Mode' : 'Light Mode'}</span>
        </button>
      </div>

      <Button
        variant="outline"
        className="mt-8 w-full"
        onClick={async () => {
          await qc.cancelQueries();
          qc.clear();
          await supabase.auth.signOut();
          navigate({ to: '/auth', replace: true });
        }}
      >
        <LogOut className="size-4" />Sign out
      </Button>
    </main>
  );
}
