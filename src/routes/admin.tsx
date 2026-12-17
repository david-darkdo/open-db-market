import { createFileRoute, Link, Outlet, useRouterState } from '@tanstack/react-router';
import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import {
  Activity,
  BellRing,
  BadgeCheck,
  BarChart3,
  Briefcase,
  ChevronDown,
  Coins,
  CreditCard,
  Gift,
  Headset,
  Landmark,
  Layers,
  LayoutDashboard,
  Menu,
  Package,
  Search,
  Settings,
  Shield,
  ShieldCheck,
  Users,
  Wrench,
} from 'lucide-react';
import { Button } from '@/components/ui/button';
import { useAuth } from '@/lib/auth';
import { pageHead } from '@/lib/seo';
import { ADMIN_NAV_SECTIONS, useIsAdmin } from '@/lib/admin';
import { fetchCoinAdminAccess } from '@/lib/coins';

export const Route = createFileRoute('/admin')({
  head: () => pageHead('Command Center', 'Zitro Market administration.', { noindex: true }),
  component: AdminLayout,
});

const NAV_ICONS: Record<string, any> = {
  '/admin': LayoutDashboard,
  '/admin/analytics': BarChart3,
  '/admin/product-listings': Package,
  '/admin/service-listings': Briefcase,
  '/admin/product-architecture': Layers,
  '/admin/service-architecture': Wrench,
  '/admin/seo': Search,
  '/admin/push': BellRing,
  '/admin/users': Users,
  '/admin/customer-service': Headset,
  '/admin/payments': CreditCard,
  '/admin/plans': Layers,
  '/admin/bank-accounts': Landmark,
  '/admin/coins': Coins,
  '/admin/referrals': Gift,
  '/admin/marketers': Briefcase,
  '/admin/moderation': Shield,
  '/admin/verification': BadgeCheck,
  '/admin/support': Headset,
  '/admin/audit': Activity,
  '/admin/settings': Settings,
};

function AdminLayout() {
  const { user, loading } = useAuth();
  const { data: isAdmin, isLoading } = useIsAdmin(user?.id);
  const { data: coinAccess, isLoading: coinAccessLoading } = useQuery({
    queryKey: ['coin-admin-access', user?.id],
    enabled: !!user?.id,
    queryFn: () => fetchCoinAdminAccess(),
  });
  const pathname = useRouterState({ select: (s) => s.location.pathname });
  const [mobileNavOpen, setMobileNavOpen] = useState(false);

  if (loading || (user && (isLoading || coinAccessLoading))) {
    return <main className="p-10 text-sm text-muted-foreground">Loading Command Center…</main>;
  }
  if (!user) {
    return (
      <main className="mx-auto max-w-md px-5 py-20 text-center">
        <h1 className="text-2xl font-bold">Command Center</h1>
        <p className="mt-3 text-sm text-muted-foreground">Sign in with an administrator account.</p>
        <Button asChild className="mt-6">
          <Link to="/auth" search={{ redirect: '/admin' }}>
            Sign in
          </Link>
        </Button>
      </main>
    );
  }
  const hasFullAdmin = Boolean(isAdmin || coinAccess?.is_owner);
  const hasScopedCoinRole = Boolean(coinAccess?.is_payment_reviewer || coinAccess?.is_support);

  if (!hasFullAdmin && !hasScopedCoinRole) {
    return (
      <main className="mx-auto max-w-md px-5 py-20 text-center">
        <ShieldCheck className="mx-auto size-12 text-muted-foreground" />
        <h1 className="mt-4 text-2xl font-bold">Access denied</h1>
        <p className="mt-3 text-sm text-muted-foreground">
          This account does not have administrator or coin operations privileges.
        </p>
      </main>
    );
  }

  const navSections = hasFullAdmin
    ? ADMIN_NAV_SECTIONS
    : [{ section: 'Coin Operations', items: [{ label: 'Coins & Payment Review', to: '/admin/coins' }] }];

  const scopedCoinRouteAllowed = hasFullAdmin || pathname.startsWith('/admin/coins');

  return (
    <div className="mx-auto max-w-7xl px-4 pb-24 pt-4 md:flex md:gap-6">
      {/* Mobile Collapsible Navigation Bar */}
      <div className="mb-4 md:hidden">
        <button
          type="button"
          onClick={() => setMobileNavOpen((prev) => !prev)}
          className="flex w-full items-center justify-between rounded-xl border bg-card px-4 py-3 text-xs font-bold text-foreground shadow-2xs"
        >
          <span className="flex items-center gap-2 text-primary">
            <Menu className="size-4" />
            <span>Command Center Navigation</span>
          </span>
          <ChevronDown
            className={`size-4 text-muted-foreground transition-transform ${
              mobileNavOpen ? 'rotate-180' : ''
            }`}
          />
        </button>

        {mobileNavOpen && (
          <nav
            aria-label="Command Center Mobile"
            className="mt-2 space-y-3 rounded-xl border bg-card p-3 shadow-xs"
          >
            {navSections.map((group) => (
              <div key={group.section} className="space-y-1">
                <p className="px-2 text-[10px] font-bold uppercase tracking-wider text-muted-foreground">
                  {group.section}
                </p>
                <div className="grid grid-cols-2 gap-1">
                  {group.items.map((n) => {
                    const Icon = NAV_ICONS[n.to] ?? LayoutDashboard;
                    return (
                      <Link
                        key={n.to}
                        to={n.to}
                        activeOptions={{ exact: n.to === '/admin' }}
                        onClick={() => setMobileNavOpen(false)}
                        className="flex items-center gap-1.5 rounded-lg px-2.5 py-2 text-xs font-semibold text-muted-foreground transition hover:bg-secondary hover:text-foreground [&.active]:bg-primary [&.active]:text-primary-foreground"
                      >
                        <Icon className="size-3.5 shrink-0" />
                        <span className="truncate">{n.label}</span>
                      </Link>
                    );
                  })}
                </div>
              </div>
            ))}
          </nav>
        )}
      </div>

      {/* Desktop Structured Sidebar */}
      <nav
        aria-label="Command Center"
        className="hidden md:flex md:w-60 md:shrink-0 md:flex-col md:gap-4 rounded-2xl border bg-card p-3.5 h-fit shadow-2xs"
      >
        <div className="flex items-center gap-2 border-b px-2 pb-3">
          <div className="grid size-7 place-items-center rounded-lg bg-primary text-primary-foreground">
            <ShieldCheck className="size-4" />
          </div>
          <div>
            <p className="font-display text-xs font-extrabold uppercase tracking-wider text-foreground">
              Command Center
            </p>
            <p className="text-[10px] text-muted-foreground">Zitro Market Operations</p>
          </div>
        </div>

        {navSections.map((group) => (
          <div key={group.section} className="flex flex-col gap-0.5">
            <p className="px-2.5 pb-1 text-[10px] font-bold uppercase tracking-wider text-muted-foreground">
              {group.section}
            </p>
            {group.items.map((n) => {
              const Icon = NAV_ICONS[n.to] ?? LayoutDashboard;
              return (
                <Link
                  key={n.to}
                  to={n.to}
                  activeOptions={{ exact: n.to === '/admin' }}
                  className="flex items-center gap-2 rounded-lg px-2.5 py-2 text-xs font-semibold text-muted-foreground transition hover:bg-secondary hover:text-foreground [&.active]:bg-primary [&.active]:text-primary-foreground"
                >
                  <Icon className="size-3.5 shrink-0" />
                  <span className="truncate">{n.label}</span>
                </Link>
              );
            })}
          </div>
        ))}
      </nav>

      <div className="min-w-0 flex-1">
        {scopedCoinRouteAllowed ? (
          <Outlet />
        ) : (
          <main className="mx-auto max-w-md px-5 py-16 text-center space-y-3 rounded-xl border bg-card">
            <Coins className="mx-auto size-10 text-amber-500" />
            <h1 className="text-lg font-bold">Scoped Coin Operations Access</h1>
            <p className="text-xs text-muted-foreground">
              Your account role only permits access to the Coin Purchase &amp; Payment Review desk.
            </p>
            <Button asChild size="sm">
              <Link to="/admin/coins">Open Payment Review Queue</Link>
            </Button>
          </main>
        )}
      </div>
    </div>
  );
}
