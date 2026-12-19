import { createFileRoute, Link, useNavigate } from '@tanstack/react-router';
import { useQueryClient } from '@tanstack/react-query';
import { BadgeCheck, Briefcase, Calendar, Coins, Gift, HeadphonesIcon, Heart, LogOut, ShieldCheck, ShoppingCart, Store, UserRound, ChevronRight } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { useAuth } from '@/lib/auth';
import { useMySeller } from '@/lib/seller';
import { useIsAdmin } from '@/lib/admin';
import { useMyMarketerAccess } from '@/lib/marketers';
import { useSubscriptionState } from '@/lib/use-subscription-state';
import { PlanIcon } from '@/components/PlanIcon';
import { supabase } from '@/integrations/supabase/client';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/profile')({
  head: () => pageHead('Profile', 'Your Zitro Market profile and account hub.', { noindex: true }),
  component: ProfilePage,
});

function ProfilePage() {
  const { user, loading } = useAuth();
  const { data: seller, isLoading: sellerLoading, isFetching: sellerFetching } = useMySeller(user?.id);
  const { data: isAdmin } = useIsAdmin(user?.id);
  const { data: marketerAccess } = useMyMarketerAccess(!!user?.id);
  const { activePlan } = useSubscriptionState(user?.id, seller?.id);
  const qc = useQueryClient();
  const navigate = useNavigate();

  if (loading || sellerLoading || (user && sellerFetching)) {
    return <main className="p-10 text-center text-sm text-muted-foreground">Loading profile…</main>;
  }

  if (!user) {
    return (
      <main className="mx-auto max-w-md px-5 py-20 text-center">
        <div className="mx-auto grid size-16 place-items-center rounded-full bg-secondary text-primary">
          <UserRound className="size-8" />
        </div>
        <h1 className="mt-4 font-display text-2xl font-bold">Your Profile</h1>
        <p className="mt-2 text-sm text-muted-foreground">Sign in to view your profile and manage your showroom or services.</p>
        <Button asChild className="mt-6">
          <Link to="/auth" search={{ redirect: '/profile' }}>Sign in</Link>
        </Button>
      </main>
    );
  }

  const isProductMerchant = seller?.mode === 'product';
  const isServiceProvider = seller?.mode === 'service';
  const showroomSlug = seller?.store?.slug;

  const row = 'flex items-center justify-between rounded-xl border bg-card px-4 py-3.5 text-sm font-semibold transition-colors hover:border-primary';

  return (
    <main className="mx-auto max-w-xl px-4 pb-24 pt-6">
      {/* Profile Header */}
      <div className="mb-6 rounded-2xl border bg-card p-5 shadow-sm">
        <div className="flex items-center gap-4">
          <div className="grid size-16 shrink-0 place-items-center rounded-full bg-primary/10 font-display text-xl font-black text-primary">
            {(user.email ?? 'U').slice(0, 2).toUpperCase()}
          </div>
          <div className="min-w-0 flex-1">
            <div className="flex items-center gap-2">
              <h1 className="truncate font-display text-lg font-extrabold text-foreground">{user.email}</h1>
              {seller?.is_verified && (
                <BadgeCheck className="size-4 shrink-0 text-primary" aria-label="Verified Seller" />
              )}
            </div>
            <p className="mt-0.5 text-xs font-medium text-muted-foreground">
              {isProductMerchant
                ? `Product Merchant · ${seller.store?.display_name ?? 'Showroom'}`
                : isServiceProvider
                ? `Service Provider · ${seller.store?.display_name ?? 'Profile'}`
                : 'Buyer Account'}
            </p>
            {(seller?.store as {created_at?:string|null}|null)?.created_at && <div className="mt-2 inline-flex items-center gap-1.5 rounded-full border bg-secondary/70 px-2.5 py-0.5 text-[11px] font-semibold text-muted-foreground"><Calendar className="size-3.5"/><span>Member since {new Date((seller!.store as any).created_at).getUTCFullYear()}</span></div>}
            {activePlan?.name && (
              <div className="mt-2 inline-flex items-center gap-1.5 rounded-full bg-primary/10 px-2.5 py-0.5 text-[11px] font-bold text-primary">
                {activePlan.icon_key && <PlanIcon iconKey={activePlan.icon_key} className="size-3.5" />}
                <span>{activePlan.name} Plan</span>
              </div>
            )}
          </div>
        </div>

        {/* Primary Action Button */}
        <div className="mt-5 pt-4 border-t border-border flex flex-wrap gap-2">
          {showroomSlug ? (
            <Button asChild className="flex-1 font-semibold">
              <Link to="/s/$slug" params={{ slug: showroomSlug }}>
                {isServiceProvider ? 'View Public Profile' : 'View Showroom'}
              </Link>
            </Button>
          ) : (
            <Button asChild className="flex-1 font-semibold">
              <Link to="/sell">Open a Seller Showroom</Link>
            </Button>
          )}

          <Button asChild variant="outline" className="flex-1 font-semibold">
            <Link to="/sell">
              {seller ? (isServiceProvider ? 'Service Studio' : 'Seller Centre') : 'Become a Seller'}
            </Link>
          </Button>
        </div>
      </div>

      {/* Account Navigation */}
      <div className="space-y-2">
        <h2 className="mb-2 text-xs font-bold uppercase tracking-wider text-muted-foreground">
          Account Shortcuts
        </h2>

        {showroomSlug && (
          <Link to="/s/$slug" params={{ slug: showroomSlug }} className={row}>
            <div className="flex items-center gap-3">
              {isServiceProvider ? <UserRound className="size-5 text-primary" /> : <Store className="size-5 text-primary" />}
              <span>{isServiceProvider ? 'Public Profile (Showroom)' : 'My Showroom'}</span>
            </div>
            <ChevronRight className="size-4 text-muted-foreground" />
          </Link>
        )}

        <Link to="/sell" className={row}>
          <div className="flex items-center gap-3">
            <Store className="size-5 text-primary" />
            <span>{seller ? (isServiceProvider ? 'Service Studio' : 'Seller Centre') : 'Open a Seller Showroom'}</span>
          </div>
          <ChevronRight className="size-4 text-muted-foreground" />
        </Link>

        <Link to="/referrals" className={row}>
          <div className="flex items-center gap-3">
            <Gift className="size-5 text-primary" />
            <span>Referrals & Business Onboarding</span>
          </div>
          <ChevronRight className="size-4 text-muted-foreground" />
        </Link>

        {marketerAccess?.is_marketer && (
          <Link to="/marketer" className={row}>
            <div className="flex items-center gap-3">
              <Briefcase className="size-5 text-emerald-600" />
              <span>Marketer Partner Portal</span>
            </div>
            <ChevronRight className="size-4 text-muted-foreground" />
          </Link>
        )}

        <Link to="/wallet" className={row}>
          <div className="flex items-center gap-3">
            <Coins className="size-5 text-amber-500" />
            <span>Zitro Coin Wallet</span>
          </div>
          <ChevronRight className="size-4 text-muted-foreground" />
        </Link>

        <Link to="/cart" className={row}>
          <div className="flex items-center gap-3">
            <ShoppingCart className="size-5 text-primary" />
            <span>Shopping Cart</span>
          </div>
          <ChevronRight className="size-4 text-muted-foreground" />
        </Link>

        <Link to="/saved" className={row}>
          <div className="flex items-center gap-3">
            <Heart className="size-5 text-primary" />
            <span>Saved Items</span>
          </div>
          <ChevronRight className="size-4 text-muted-foreground" />
        </Link>

        <Link to="/support" className={row}>
          <div className="flex items-center gap-3">
            <HeadphonesIcon className="size-5 text-primary" />
            <span>Customer Support</span>
          </div>
          <ChevronRight className="size-4 text-muted-foreground" />
        </Link>

        {isAdmin && (
          <Link to="/admin" className={row}>
            <div className="flex items-center gap-3">
              <ShieldCheck className="size-5 text-primary" />
              <span>Command Center</span>
            </div>
            <span className="text-[9px] font-bold text-primary">ADMIN ONLY</span>
          </Link>
        )}
      </div>

      <Button
        variant="outline"
        className="mt-8 w-full gap-2 text-sm font-semibold"
        onClick={async () => {
          await qc.cancelQueries();
          qc.clear();
          await supabase.auth.signOut();
          navigate({ to: '/auth', replace: true });
        }}
      >
        <LogOut className="size-4" /> Sign out
      </Button>
    </main>
  );
}
