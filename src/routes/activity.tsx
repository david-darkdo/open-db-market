import { createFileRoute, Link, useNavigate } from '@tanstack/react-router';
import { useEffect, useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import {
  Award,
  Bell,
  CheckCheck,
  Coins,
  Gift,
  History,
  MessageSquare,
  Receipt,
  ShieldCheck,
  SlidersHorizontal,
  Sparkles,
} from 'lucide-react';
import { toast } from 'sonner';
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar';
import { Button } from '@/components/ui/button';
import { NotificationPreferencesCard } from '@/components/NotificationPreferencesCard';
import { useAuth } from '@/lib/auth';
import { formatMoney, publicMediaUrl } from '@/lib/format';
import { buildSeoHead } from '@/lib/seo';
import {
  fetchMyNotifications,
  formatRelativeActivityTime,
  markAllNotificationsRead,
  markNotificationRead,
  type NotificationCategory,
  type NotificationItem,
} from '@/lib/notifications';
import {
  describeCoinTransaction,
  fetchUserCoinOrders,
  fetchUserCoinTransactions,
  getPurchaseOrderCustomerStatusMeta,
  getTransactionActivityGroup,
  type CoinActivityGroup,
} from '@/lib/coins';

export const Route = createFileRoute('/activity')({
  head: () =>
    buildSeoHead({
      title: 'Activity Center',
      description: 'Stay up to date with listing comments, Zitro Coin gifts, referral milestones, and Zitro notices.',
      path: '/activity',
      noindex: true,
    }),
  component: ActivityPage,
});

function navigateToNotificationDestination(
  navigate: ReturnType<typeof useNavigate>,
  actionUrl: string | null
) {
  const target = actionUrl && actionUrl.startsWith('/') ? actionUrl : '/activity';
  const [pathname, searchStr] = target.split('?');
  const searchParams = searchStr ? Object.fromEntries(new URLSearchParams(searchStr).entries()) : undefined;
  void navigate({
    to: pathname as any,
    ...(searchParams && Object.keys(searchParams).length > 0 ? { search: searchParams as any } : {}),
  });
}

function ActivityPage() {
  const { user, loading: authLoading } = useAuth();
  const qc = useQueryClient();
  const navigate = useNavigate();

  const [activitySection, setActivitySection] = useState<'feed' | 'transactions' | 'orders'>('feed');
  const [txGroupFilter, setTxGroupFilter] = useState<'all' | CoinActivityGroup>('all');
  const [category, setCategory] = useState<NotificationCategory>('all');
  const [unreadOnly, setUnreadOnly] = useState(false);
  const [limit, setLimit] = useState(30);
  const [showPrefs, setShowPrefs] = useState(false);
  const [markingAll, setMarkingAll] = useState(false);

  useEffect(() => {
    if (typeof window === 'undefined') return;
    const section = new URLSearchParams(window.location.search).get('section');
    if (section === 'orders' || section === 'transactions' || section === 'feed') {
      setActivitySection(section);
    }
  }, []);

  const { data, isLoading, isFetching } = useQuery({
    queryKey: ['notifications-feed', user?.id, category, unreadOnly, limit],
    enabled: !!user?.id,
    queryFn: () =>
      fetchMyNotifications({
        category,
        unreadOnly,
        limit,
        offset: 0,
      }),
  });

  const { data: coinTransactions = [], isLoading: isLoadingTxs } = useQuery({
    queryKey: ['activity-coin-transactions', user?.id],
    enabled: !!user?.id,
    queryFn: () => fetchUserCoinTransactions(user!.id, 80),
  });

  const { data: coinOrders = [], isLoading: isLoadingOrders } = useQuery({
    queryKey: ['activity-coin-orders', user?.id],
    enabled: !!user?.id,
    queryFn: () => fetchUserCoinOrders(user!.id),
  });

  const handleOpenItem = async (item: NotificationItem) => {
    if (!item.read_at && user?.id) {
      try {
        await markNotificationRead(item.id);
        await Promise.all([
          qc.invalidateQueries({ queryKey: ['notifications-unread', user.id] }),
          qc.invalidateQueries({ queryKey: ['notifications-feed', user.id] }),
        ]);
      } catch {
        // Non-blocking
      }
    }
    if (item.action_url && item.action_url !== '/activity') {
      navigateToNotificationDestination(navigate, item.action_url);
    }
  };

  const handleMarkAllRead = async () => {
    if (!user?.id || markingAll) return;
    setMarkingAll(true);
    try {
      const count = await markAllNotificationsRead(category);
      await Promise.all([
        qc.invalidateQueries({ queryKey: ['notifications-unread', user.id] }),
        qc.invalidateQueries({ queryKey: ['notifications-feed', user.id] }),
      ]);
      toast.success(
        count > 0
          ? `Marked ${count} ${count === 1 ? 'notification' : 'notifications'} as read`
          : 'Everything is already read'
      );
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Could not update notifications');
    } finally {
      setMarkingAll(false);
    }
  };

  if (!authLoading && !user) {
    return (
      <main className="mx-auto max-w-2xl px-4 py-12 text-center space-y-4">
        <div className="mx-auto grid size-14 place-items-center rounded-full bg-primary/15 text-primary">
          <Bell className="size-7" />
        </div>
        <h1 className="font-display text-2xl font-extrabold text-foreground">Activity Center</h1>
        <p className="text-sm text-muted-foreground">
          Sign in to see comments on your listings, Zitro Coin gifts, and referral updates in one place.
        </p>
        <Button asChild size="lg">
          <Link to="/auth" search={{ redirect: '/activity' }}>
            Sign in to view activity
          </Link>
        </Button>
      </main>
    );
  }

  const unreadTotal = data?.unread_total ?? 0;
  const unreadCats = data?.unread_by_category ?? { comments: 0, gifts: 0, zitro: 0 };
  const items = data?.notifications ?? [];
  const filteredTransactions =
    txGroupFilter === 'all'
      ? coinTransactions
      : coinTransactions.filter((tx) => getTransactionActivityGroup(tx) === txGroupFilter);

  const renderIconBadge = (n: NotificationItem) => {
    const actorAvatar = publicMediaUrl(n.actor_avatar_path, 'thumb');
    if (n.actor_id && n.actor_display_name) {
      return (
        <div className="relative shrink-0">
          <Avatar className="size-10 border">
            {actorAvatar ? <AvatarImage src={actorAvatar} alt={n.actor_display_name} /> : null}
            <AvatarFallback className="text-xs font-bold">
              {n.actor_display_name.slice(0, 2).toUpperCase()}
            </AvatarFallback>
          </Avatar>
          <span
            className={`absolute -bottom-0.5 -right-0.5 grid size-5 place-items-center rounded-full border-2 border-background ${
              n.category === 'gifts'
                ? 'bg-amber-500 text-amber-950'
                : 'bg-primary text-primary-foreground'
            }`}
          >
            {n.category === 'gifts' ? <Gift className="size-2.5" /> : <MessageSquare className="size-2.5" />}
          </span>
        </div>
      );
    }

    if (n.category === 'gifts') {
      return (
        <span className="grid size-10 shrink-0 place-items-center rounded-full bg-amber-500/15 text-amber-500">
          <Coins className="size-5" />
        </span>
      );
    }
    if (n.type.startsWith('referral')) {
      return (
        <span className="grid size-10 shrink-0 place-items-center rounded-full bg-emerald-500/15 text-emerald-500">
          <Award className="size-5" />
        </span>
      );
    }
    return (
      <span className="grid size-10 shrink-0 place-items-center rounded-full bg-primary/15 text-primary">
        <ShieldCheck className="size-5" />
      </span>
    );
  };

  return (
    <main className="mx-auto max-w-3xl px-4 py-6 pb-24 space-y-5">
      {/* Header */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex items-center gap-3">
          <span className="grid size-10 place-items-center rounded-2xl bg-primary/15 text-primary">
            <Bell className="size-5" />
          </span>
          <div>
            <div className="flex items-center gap-2">
              <h1 className="font-display text-2xl font-extrabold text-foreground">Activity</h1>
              {unreadTotal > 0 && (
                <span className="rounded-full bg-primary px-2.5 py-0.5 text-xs font-extrabold text-primary-foreground">
                  {unreadTotal} unread
                </span>
              )}
            </div>
            <p className="text-xs text-muted-foreground">
              Real-time updates for comments, Zitro Coin gifts, referrals, and account notices.
            </p>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <Button
            type="button"
            variant="outline"
            size="sm"
            onClick={() => setShowPrefs((v) => !v)}
            className="text-xs font-bold"
          >
            <SlidersHorizontal className="size-3.5 mr-1.5" />
            {showPrefs ? 'Back to Feed' : 'Preferences'}
          </Button>
          <Button
            type="button"
            variant="outline"
            size="sm"
            onClick={() => void handleMarkAllRead()}
            disabled={markingAll || unreadTotal === 0}
            className="text-xs font-bold"
          >
            <CheckCheck className="size-3.5 mr-1.5" />
            {markingAll ? 'Updating…' : 'Mark all read'}
          </Button>
        </div>
      </div>

      {showPrefs ? (
        <NotificationPreferencesCard />
      ) : (
        <>
          {/* Primary Section Switcher */}
          <div className="flex flex-wrap items-center justify-between gap-2 border-b pb-3">
            <div className="flex flex-wrap gap-1.5">
              <button
                type="button"
                onClick={() => setActivitySection('feed')}
                className={`inline-flex items-center gap-1.5 rounded-xl px-3.5 py-2 text-xs font-bold transition ${
                  activitySection === 'feed'
                    ? 'bg-primary text-primary-foreground'
                    : 'bg-card border text-muted-foreground hover:text-foreground'
                }`}
              >
                <Bell className="size-3.5" />
                <span>Notifications</span>
                {unreadTotal > 0 && (
                  <span className="rounded-full bg-amber-500 px-1.5 py-0.2 text-[10px] font-extrabold text-white">
                    {unreadTotal}
                  </span>
                )}
              </button>
              <button
                type="button"
                onClick={() => setActivitySection('transactions')}
                className={`inline-flex items-center gap-1.5 rounded-xl px-3.5 py-2 text-xs font-bold transition ${
                  activitySection === 'transactions'
                    ? 'bg-primary text-primary-foreground'
                    : 'bg-card border text-muted-foreground hover:text-foreground'
                }`}
              >
                <History className="size-3.5" />
                <span>Transaction History ({coinTransactions.length})</span>
              </button>
              <button
                type="button"
                onClick={() => setActivitySection('orders')}
                className={`inline-flex items-center gap-1.5 rounded-xl px-3.5 py-2 text-xs font-bold transition ${
                  activitySection === 'orders'
                    ? 'bg-primary text-primary-foreground'
                    : 'bg-card border text-muted-foreground hover:text-foreground'
                }`}
              >
                <Receipt className="size-3.5" />
                <span>Coin Purchase Orders ({coinOrders.length})</span>
              </button>
            </div>
            <Link to="/wallet/purchase" className="text-xs font-bold text-amber-600 hover:underline">
              Purchase Coins →
            </Link>
          </div>

          {activitySection === 'feed' && (
            <>
              {/* Filter Bar */}
              <div className="flex flex-wrap items-center justify-between gap-2 pb-1">
                <div className="flex flex-wrap gap-1.5">
                  {(
                    [
                      { id: 'all', label: 'All', count: unreadTotal },
                      { id: 'comments', label: 'Comments', count: unreadCats.comments },
                      { id: 'gifts', label: 'Gifts', count: unreadCats.gifts },
                      { id: 'zitro', label: 'Zitro Notices', count: unreadCats.zitro },
                    ] as const
                  ).map((tab) => {
                    const active = category === tab.id;
                    return (
                      <button
                        key={tab.id}
                        type="button"
                        onClick={() => setCategory(tab.id)}
                        className={`inline-flex items-center gap-1.5 rounded-full px-3.5 py-1.5 text-xs font-bold transition ${
                          active
                            ? 'bg-primary text-primary-foreground'
                            : 'bg-secondary/60 text-muted-foreground hover:bg-secondary hover:text-foreground'
                        }`}
                      >
                        <span>{tab.label}</span>
                        {tab.count > 0 && (
                          <span
                            className={`rounded-full px-1.5 py-0.2 text-[10px] font-extrabold ${
                              active ? 'bg-background/20 text-primary-foreground' : 'bg-primary/15 text-primary'
                            }`}
                          >
                            {tab.count}
                          </span>
                        )}
                      </button>
                    );
                  })}
                </div>

                <button
                  type="button"
                  onClick={() => setUnreadOnly((v) => !v)}
                  className={`rounded-full border px-3 py-1 text-xs font-semibold transition ${
                    unreadOnly
                      ? 'border-primary bg-primary/10 text-primary'
                      : 'border-border text-muted-foreground hover:text-foreground'
                  }`}
                >
                  {unreadOnly ? 'Showing Unread Only' : 'Unread Only'}
                </button>
              </div>

              {/* Feed */}
              {isLoading ? (
                <div className="space-y-3">
                  {Array.from({ length: 5 }).map((_, i) => (
                    <div key={i} className="h-20 animate-pulse rounded-2xl border bg-card" />
                  ))}
                </div>
              ) : items.length === 0 ? (
                <div className="rounded-2xl border border-dashed bg-card p-10 text-center space-y-2">
                  <Sparkles className="mx-auto size-7 text-muted-foreground/60" />
                  <p className="text-sm font-bold text-foreground">
                    {unreadOnly ? 'No unread notifications' : 'Your activity feed is clear'}
                  </p>
                  <p className="text-xs text-muted-foreground max-w-sm mx-auto">
                    Comments on your listings, Zitro Coin gifts, and referral milestones will appear here right away.
                  </p>
                </div>
              ) : (
                <div className="space-y-2.5">
                  {items.map((n) => {
                    const isUnread = !n.read_at;
                    return (
                      <button
                        key={n.id}
                        type="button"
                        onClick={() => void handleOpenItem(n)}
                        className={`w-full text-left flex items-start gap-3.5 rounded-2xl border p-4 transition hover:border-primary/40 ${
                          isUnread
                            ? 'border-primary/30 bg-primary/5 shadow-2xs'
                            : 'border-border bg-card hover:bg-secondary/20'
                        }`}
                      >
                        {renderIconBadge(n)}
                        <div className="min-w-0 flex-1 space-y-1">
                          <div className="flex flex-wrap items-center justify-between gap-2">
                            <p className={`text-sm ${isUnread ? 'font-extrabold text-foreground' : 'font-semibold text-foreground'}`}>
                              {n.title}
                            </p>
                            <div className="flex items-center gap-2 shrink-0">
                              <span className="text-[11px] text-muted-foreground">
                                {formatRelativeActivityTime(n.created_at)}
                              </span>
                              {isUnread && (
                                <span className="size-2 rounded-full bg-primary" aria-label="Unread" />
                              )}
                            </div>
                          </div>
                          {n.body && (
                            <p className="text-xs text-muted-foreground line-clamp-2">{n.body}</p>
                          )}
                          <div className="flex flex-wrap items-center gap-2 pt-0.5">
                            <span
                              className={`rounded-full px-2 py-0.5 text-[10px] font-bold uppercase ${
                                n.category === 'gifts'
                                  ? 'bg-amber-500/15 text-amber-600 dark:text-amber-400'
                                  : n.category === 'comments'
                                  ? 'bg-blue-500/15 text-blue-600 dark:text-blue-400'
                                  : 'bg-secondary text-muted-foreground'
                              }`}
                            >
                              {n.category === 'gifts'
                                ? 'Coin Gift'
                                : n.category === 'comments'
                                ? 'Comment'
                                : 'Zitro Notice'}
                            </span>
                            {n.action_url && n.action_url !== '/activity' && (
                              <span className="text-[11px] font-semibold text-primary">
                                View details &rarr;
                              </span>
                            )}
                          </div>
                        </div>
                      </button>
                    );
                  })}

                  {data?.has_more && (
                    <div className="pt-2 text-center">
                      <Button
                        type="button"
                        variant="outline"
                        size="sm"
                        disabled={isFetching}
                        onClick={() => setLimit((prev) => prev + 30)}
                      >
                        {isFetching ? 'Loading…' : 'Load earlier activity'}
                      </Button>
                    </div>
                  )}
                </div>
              )}
            </>
          )}

          {activitySection === 'transactions' && (
            <div className="space-y-4">
              <div className="flex flex-wrap gap-1.5">
                {(
                  [
                    { id: 'all', label: 'All Ledger Activity' },
                    { id: 'purchases', label: 'Coin Purchases' },
                    { id: 'rewards', label: 'Rewards Earned' },
                    { id: 'gifts', label: 'Gifts Sent & Received' },
                    { id: 'spent', label: 'Coins Spent' },
                    { id: 'other', label: 'Reservations & Adjustments' },
                  ] as const
                ).map((g) => (
                  <button
                    key={g.id}
                    type="button"
                    onClick={() => setTxGroupFilter(g.id)}
                    className={`rounded-full px-3 py-1.5 text-xs font-bold transition ${
                      txGroupFilter === g.id
                        ? 'bg-amber-600 text-white'
                        : 'bg-secondary/60 text-muted-foreground hover:text-foreground'
                    }`}
                  >
                    {g.label}
                  </button>
                ))}
              </div>

              {isLoadingTxs ? (
                <div className="h-40 animate-pulse rounded-2xl border bg-card" />
              ) : filteredTransactions.length === 0 ? (
                <div className="rounded-2xl border border-dashed bg-card p-10 text-center text-xs text-muted-foreground">
                  No coin transactions recorded in this category yet.
                </div>
              ) : (
                <div className="rounded-2xl border bg-card overflow-hidden">
                  <div className="divide-y">
                    {filteredTransactions.map((tx) => {
                      const desc = describeCoinTransaction(tx, user?.id);
                      return (
                        <div key={tx.id} className="flex items-center justify-between gap-4 p-4 text-xs">
                          <div className="min-w-0 space-y-0.5">
                            <p className="font-bold text-foreground">{desc.label}</p>
                            <p className="text-muted-foreground truncate">{desc.detail}</p>
                            <p className="text-[11px] text-muted-foreground">{new Date(tx.created_at).toLocaleString()}</p>
                          </div>
                          <div className="text-right shrink-0 space-y-1">
                            <span
                              className={`font-display text-sm font-extrabold block ${
                                desc.isCredit ? 'text-emerald-600' : 'text-foreground'
                              }`}
                            >
                              {desc.isCredit ? '+' : '-'}{tx.amount.toLocaleString()} Coins
                            </span>
                            <span className="inline-block rounded-full bg-muted px-2 py-0.5 text-[10px] font-bold uppercase text-muted-foreground">
                              {tx.status}
                            </span>
                          </div>
                        </div>
                      );
                    })}
                  </div>
                </div>
              )}
            </div>
          )}

          {activitySection === 'orders' && (
            <div className="space-y-4">
              {isLoadingOrders ? (
                <div className="h-40 animate-pulse rounded-2xl border bg-card" />
              ) : coinOrders.length === 0 ? (
                <div className="rounded-2xl border border-dashed bg-card p-10 text-center space-y-2">
                  <Coins className="mx-auto size-7 text-muted-foreground/60" />
                  <p className="text-sm font-bold text-foreground">No Coin Purchase Orders Yet</p>
                  <p className="text-xs text-muted-foreground">
                    Your coin orders and bank verification updates will appear here once submitted.
                  </p>
                  <Link to="/wallet/purchase">
                    <Button size="sm" className="mt-2 bg-amber-600 hover:bg-amber-700 text-white text-xs font-bold">
                      Purchase Coins
                    </Button>
                  </Link>
                </div>
              ) : (
                <div className="space-y-3">
                  {coinOrders.map((ord) => {
                    const meta = getPurchaseOrderCustomerStatusMeta(ord);
                    const badgeColor =
                      meta.tone === 'emerald'
                        ? 'bg-emerald-500/10 text-emerald-600 border-emerald-500/20'
                        : meta.tone === 'amber'
                          ? 'bg-amber-500/10 text-amber-700 border-amber-500/20'
                          : meta.tone === 'purple'
                            ? 'bg-purple-500/10 text-purple-600 border-purple-500/20'
                            : meta.tone === 'destructive'
                              ? 'bg-destructive/10 text-destructive border-destructive/20'
                              : 'bg-muted text-muted-foreground border-border';
                    return (
                      <div key={ord.id} className="rounded-2xl border bg-card p-4 space-y-2 text-xs">
                        <div className="flex flex-wrap items-center justify-between gap-2">
                          <div>
                            <span className="font-mono font-bold text-foreground">{ord.payment_reference}</span>
                            <span className="ml-2 text-muted-foreground">{new Date(ord.created_at).toLocaleString()}</span>
                          </div>
                          <span className={`inline-flex items-center rounded-full border px-2.5 py-0.5 text-[10px] font-bold ${badgeColor}`}>
                            {meta.label}
                          </span>
                        </div>
                        <div className="flex flex-wrap items-baseline justify-between gap-2">
                          <span className="font-display text-base font-extrabold text-foreground">
                            {ord.total_coins.toLocaleString()} Coins
                          </span>
                          <span className="font-semibold text-foreground">
                            {formatMoney(Number(ord.price_amount), ord.currency_code)}
                            {ord.locked_rate_per_coin ? (
                              <span className="ml-1.5 text-[11px] font-normal text-muted-foreground">
                                ({formatMoney(Number(ord.locked_rate_per_coin), ord.currency_code)}/coin)
                              </span>
                            ) : null}
                          </span>
                        </div>
                        <p className="text-[11px] text-muted-foreground">{meta.hint}</p>
                        {ord.status === 'pending' && (
                          <div className="pt-1">
                            <Link to="/wallet/purchase">
                              <Button size="sm" variant="outline" className="h-7 text-xs font-semibold">
                                Complete Bank Proof in Purchase Page →
                              </Button>
                            </Link>
                          </div>
                        )}
                      </div>
                    );
                  })}
                </div>
              )}
            </div>
          )}
        </>
      )}
    </main>
  );
}
