import { Link, useNavigate, useRouterState } from '@tanstack/react-router';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { Bell, Briefcase, Check, Coins, Copy, Gift, HeadphonesIcon, Heart, Home, LogOut, Menu, Plus, Search, Settings, ShieldCheck, ShoppingCart, UserRound, X } from 'lucide-react';
import { useRef, useState } from 'react';
import { useAuth } from '@/lib/auth';
import { useIsAdmin } from '@/lib/admin';
import { supabase } from '@/integrations/supabase/client';
import { PRODUCT_ALBUM_ACCEPT, PRODUCT_MEDIA_ACCEPT } from '@/lib/media-policy';
import { useMySeller } from '@/lib/seller';
import { setPendingProductMediaFiles } from '@/lib/pending-product-media';
import { useMyMarketerAccess } from '@/lib/marketers';
import { useMyCustomerServiceAccess } from '@/lib/customer-service';
import { useSubscriptionState } from '@/lib/use-subscription-state';
import { PlanIcon } from '@/components/PlanIcon';
import { Button } from '@/components/ui/button';
import { fetchWalletSummary } from '@/lib/coins';
import { NotificationBellMenu } from '@/components/NotificationBellMenu';

function useSignOut() {
  const qc = useQueryClient();
  const navigate = useNavigate();
  return async () => { await qc.cancelQueries(); qc.clear(); await supabase.auth.signOut(); navigate({ to: '/auth', replace: true }); };
}

function useCartCount(userId: string | undefined) {
  return useQuery({
    queryKey: ['cart-count', userId],
    enabled: !!userId,
    queryFn: async () => {
      try {
        const { count, error } = await supabase.from('cart_items').select('id', { count: 'exact', head: true }).eq('user_id', userId ?? '');
        if (error) return 0;
        return count ?? 0;
      } catch {
        return 0;
      }
    },
    staleTime: 15_000,
  });
}

export function SiteHeader() {
  const { user } = useAuth();
  const signOut = useSignOut();
  const [open, setOpen] = useState(false);
  const [showroomLinkCopied, setShowroomLinkCopied] = useState(false);
  const { data: isAdmin } = useIsAdmin(open ? user?.id : undefined);
  const { data: isPaymentReviewer } = useQuery({
    queryKey: ['is-payment-reviewer', user?.id],
    enabled: !!user?.id && open,
    queryFn: async () => {
      const { data, error } = await (supabase as any).rpc('is_payment_reviewer');
      return !error && data === true;
    },
    staleTime: 5 * 60_000,
  });
  const { data: seller } = useMySeller(user?.id);
  const { data: marketerAccess } = useMyMarketerAccess(!!user?.id && open);
  const { data: csAccess } = useMyCustomerServiceAccess(!!user?.id && open);
  const { activePlan } = useSubscriptionState(open ? user?.id : undefined, open ? seller?.id : undefined);
  const { data: walletSummary } = useQuery({
    queryKey: ['user-wallet-summary', user?.id],
    enabled: !!user?.id && open,
    queryFn: () => (user?.id ? fetchWalletSummary(user.id) : null),
    staleTime: 60_000,
  });
  const close = () => setOpen(false);
  const copyShowroomLink = async () => {
    const slug = seller?.store?.slug;
    if (!slug || typeof window === 'undefined') return;
    const showroomUrl = new URL(`/s/${encodeURIComponent(slug)}`, window.location.origin).toString();
    try {
      await navigator.clipboard.writeText(showroomUrl);
      setShowroomLinkCopied(true);
      window.setTimeout(() => setShowroomLinkCopied(false), 2200);
    } catch {
      window.prompt('Copy your showroom link:', showroomUrl);
    }
  };
  return (
    <>
      <header className="sticky top-0 z-40 border-b border-ink-border bg-ink text-ink-foreground">
        <div className="mx-auto flex h-14 max-w-6xl items-center justify-between gap-3 px-4">
          <Link to="/" search={{ category: '' }} aria-label="Zitro Market home" className="flex min-w-0 items-center gap-2 font-display text-lg font-extrabold tracking-wide">
            <img src="/logo.png" alt="Zitro Market logo" width={34} height={34} className="size-8 shrink-0 object-contain" />
            <span className="truncate whitespace-nowrap leading-none">
              ZITRO <span className="text-primary">MARKET</span>
            </span>
          </Link>
          <div className="flex items-center gap-1">
            <NotificationBellMenu />
            <button type="button" aria-label="Open menu" aria-expanded={open} onClick={() => setOpen(true)} className="grid size-10 place-items-center rounded-full text-ink-foreground/80 hover:text-primary">
              <Menu className="size-6" />
            </button>
          </div>
        </div>
      </header>
      {open && (
        <div className="fixed inset-0 z-50" role="dialog" aria-modal="true" aria-label="Menu">
          <button type="button" aria-label="Close menu" className="absolute inset-0 bg-ink/70" onClick={close} />
          <div className="absolute right-0 top-0 flex h-full w-72 flex-col gap-1 overflow-y-auto border-l border-ink-border bg-ink p-5 text-ink-foreground">
            <div className="mb-4 flex min-h-12 items-center justify-between gap-2 border-b border-ink-border/50 pb-3">
              {/* Col 1: Brand with logo + stacked ZITRO / MARKET */}
              <div className="flex shrink-0 items-center gap-2">
                <img src="/logo.png" alt="Zitro Market" width={28} height={28} className="size-7 shrink-0 object-contain" />
                <div className="flex flex-col font-display font-extrabold leading-tight">
                  <span className="text-xs tracking-wide text-foreground">ZITRO</span>
                  <span className="text-[10px] tracking-wider text-primary">MARKET</span>
                </div>
              </div>

              {/* Col 2: Independent Center Active Subscription Badge */}
              <div className="flex flex-1 items-center justify-center px-1">
                {activePlan?.icon_key ? (
                  <div aria-label="Active subscription plan" className="flex shrink-0 flex-col items-center gap-0.5 text-success">
                    <PlanIcon iconKey={activePlan.icon_key} className="size-6 text-success" />
                    <span className="text-[8px] font-black tracking-widest leading-none">ACTIVE</span>
                  </div>
                ) : null}
              </div>

              {/* Col 3: Independent Close Button */}
              <Button
                type="button"
                variant="ghost"
                size="icon"
                aria-label="Close menu"
                onClick={close}
                className="size-9 shrink-0 rounded-full hover:bg-secondary hover:text-primary"
              >
                <X className="size-5" />
              </Button>
            </div>

            {/* Profile Navigation for both product merchants and service providers */}
            <Link to="/profile" onClick={close} className="flex items-center gap-3 rounded-lg px-3 py-3 text-sm font-semibold hover:bg-secondary">
              <UserRound className="size-5 text-primary" />Profile
            </Link>

            <Link to="/sell" onClick={close} className="flex items-center gap-3 rounded-lg px-3 py-3 text-sm font-semibold hover:bg-secondary">
              <Plus className="size-5 text-primary" />{user ? (seller?.mode === 'service' ? 'Service Studio' : 'Seller centre') : 'Become a seller'}
            </Link>

            {user && seller?.store?.slug && (
              <button type="button" onClick={() => void copyShowroomLink()} className="flex items-center gap-3 rounded-lg px-3 py-3 text-left text-sm font-semibold hover:bg-secondary">
                {showroomLinkCopied ? <Check className="size-5 text-emerald-500" /> : <Copy className="size-5 text-primary" />}
                {showroomLinkCopied ? (seller?.mode === 'service' ? 'Profile Link Copied' : 'Showroom Link Copied') : 'Share Store'}
              </button>
            )}

            <Link to="/wallet" onClick={close} className="flex items-center gap-3 rounded-lg px-3 py-3 text-sm font-semibold hover:bg-secondary">
              <Coins className="size-5 text-amber-500" />
              <div className="flex flex-1 items-center justify-between">
                <span>Zitro Wallet</span>
                {walletSummary && (
                  <span className="rounded-full bg-amber-500/15 px-2 py-0.5 text-xs font-bold text-amber-500">
                    {walletSummary.spendable_balance.toLocaleString()} Coins
                  </span>
                )}
              </div>
            </Link>

            {isPaymentReviewer && (
              <Link to={'/payment-review' as any} onClick={close} className="flex items-center gap-3 rounded-lg px-3 py-3 text-sm font-semibold hover:bg-secondary">
                <ShieldCheck className="size-5 text-emerald-600" />Payment Review
              </Link>
            )}

            <Link to="/activity" onClick={close} className="flex items-center gap-3 rounded-lg px-3 py-3 text-sm font-semibold hover:bg-secondary">
              <Bell className="size-5 text-primary" />Activity & Notifications
            </Link>

            <Link to="/referrals" onClick={close} className="flex items-center gap-3 rounded-lg px-3 py-3 text-sm font-semibold hover:bg-secondary">
              <Gift className="size-5 text-primary" />Referrals & Rewards
            </Link>

            {marketerAccess?.is_marketer && (
              <Link to="/marketer" onClick={close} className="flex items-center gap-3 rounded-lg px-3 py-3 text-sm font-semibold hover:bg-secondary">
                <Briefcase className="size-5 text-emerald-600" />
                <span>Marketer Portal</span>
                <span className="ml-auto rounded-full bg-emerald-500/10 px-2 py-0.5 text-[10px] font-bold uppercase text-emerald-700">
                  {marketerAccess.status || 'Active'}
                </span>
              </Link>
            )}

            {csAccess?.is_agent && (
              <Link to="/customer-service" onClick={close} className="flex items-center gap-3 rounded-lg px-3 py-3 text-sm font-semibold hover:bg-secondary">
                <HeadphonesIcon className="size-5 text-primary" />Customer Service Workspace
              </Link>
            )}

            <Link to="/saved" onClick={close} className="flex items-center gap-3 rounded-lg px-3 py-3 text-sm font-semibold hover:bg-secondary">
              <Heart className="size-5 text-primary" />Saved Items
            </Link>

            <Link to="/settings" onClick={close} className="flex items-center gap-3 rounded-lg px-3 py-3 text-sm font-semibold hover:bg-secondary">
              <Settings className="size-5 text-primary" />Settings
            </Link>

            <Link to="/support" onClick={close} className="flex items-center gap-3 rounded-lg px-3 py-3 text-sm font-semibold hover:bg-secondary">
              <HeadphonesIcon className="size-5 text-primary" />Customer Support
            </Link>

            {isAdmin && (
              <Link to="/admin" onClick={close} className="flex items-center gap-3 rounded-lg px-3 py-3 text-sm font-semibold hover:bg-secondary">
                <ShieldCheck className="size-5 text-primary" />Command Center<span className="text-[9px] font-medium text-ink-muted">ADMIN ONLY</span>
              </Link>
            )}

            <div className="mt-auto">
              {user ? (
                <button type="button" onClick={() => { close(); void signOut(); }} className="flex w-full items-center gap-3 rounded-lg px-3 py-3 text-sm font-semibold hover:bg-secondary">
                  <LogOut className="size-5 text-primary" />Sign out
                </button>
              ) : (
                <Link to="/auth" onClick={close} className="flex items-center gap-3 rounded-lg px-3 py-3 text-sm font-semibold hover:bg-secondary">
                  <UserRound className="size-5 text-primary" />Sign in
                </Link>
              )}
            </div>
          </div>
        </div>
      )}
    </>
  );
}

export function BottomNav() {
  const pathname = useRouterState({ select: (s) => s.location.pathname });
  const navigate = useNavigate();
  const { user } = useAuth();
  const { data: cartCount } = useCartCount(user?.id);
  const { data: seller } = useMySeller(user?.id);
  const createInputRef = useRef<HTMLInputElement>(null);
  if (pathname.startsWith('/conversation/')) return null;
  const item = 'flex flex-1 flex-col items-center gap-0.5 py-2 text-[10px] font-semibold text-ink-muted [&.active]:text-primary';

  const handleCreateClick = (e: React.MouseEvent<HTMLAnchorElement>) => {
    if (user && seller?.mode === 'product') {
      e.preventDefault();
      // Immediately trigger the native device media picker on tap as Step 1, and route into the Step 1 wizard
      createInputRef.current?.click();
      void navigate({ to: '/sell', search: { new: true } });
    }
  };

  return (
    <nav aria-label="Primary" className="fixed inset-x-0 bottom-0 z-40 flex items-end border-t border-ink-border bg-ink pb-[env(safe-area-inset-bottom)]">
      <Link to="/" search={{ category: '' }} className={item} activeOptions={{ exact: true }}><Home className="size-5" />Feed</Link>
      <Link to="/search" search={{ q: '', category: '', niche: '', city: '', scope: 'all' }} className={item}><Search className="size-5" />Search</Link>
      <Link to="/create" aria-label="Upload" onClick={handleCreateClick} className="flex flex-1 flex-col items-center">
        <span className="-mt-5 grid size-12 place-items-center rounded-full bg-primary text-primary-foreground shadow-glow"><Plus className="size-6" /></span>
        <span className="py-1 text-[10px] font-semibold text-ink-muted">Upload</span>
      </Link>
      <input
        ref={createInputRef}
        type="file"
        multiple
        accept={user && seller?.mode === 'product' ? PRODUCT_ALBUM_ACCEPT : PRODUCT_MEDIA_ACCEPT}
        aria-label="Select product photos and videos"
        className="hidden"
        onChange={(event) => {
          const files = Array.from(event.target.files ?? []);
          event.target.value = '';
          if (files.length > 0) {
            setPendingProductMediaFiles(files);
          }
          void navigate({ to: '/sell', search: { new: true } });
        }}
      />
      <Link to="/cart" className={item} aria-label={cartCount ? `Cart, ${cartCount} items` : 'Cart'}>
        <span className="relative"><ShoppingCart className="size-5" />{!!cartCount && <span className="absolute -right-2 -top-1.5 grid min size-4 min-w-4 place-items-center rounded-full bg-primary px-0.5 text-[9px] font-bold text-primary-foreground">{cartCount}</span>}</span>Cart
      </Link>
      {seller?.store?.slug ? (
        <Link to="/s/$slug" params={{ slug: seller.store.slug }} className={item}><UserRound className="size-5" />Profile</Link>
      ) : (
        <Link to="/sell" className={item}><UserRound className="size-5" />Profile</Link>
      )}
    </nav>
  );
}
