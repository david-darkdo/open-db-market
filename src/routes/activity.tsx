import { createFileRoute, Link, useNavigate } from '@tanstack/react-router';
import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import {
  Award,
  Bell,
  CheckCheck,
  Coins,
  Gift,
  MessageSquare,
  ShieldCheck,
  SlidersHorizontal,
  Sparkles,
} from 'lucide-react';
import { toast } from 'sonner';
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar';
import { Button } from '@/components/ui/button';
import { NotificationPreferencesCard } from '@/components/NotificationPreferencesCard';
import { useAuth } from '@/lib/auth';
import { publicMediaUrl } from '@/lib/format';
import { buildSeoHead } from '@/lib/seo';
import {
  fetchMyNotifications,
  formatRelativeActivityTime,
  markAllNotificationsRead,
  markNotificationRead,
  type NotificationCategory,
  type NotificationItem,
} from '@/lib/notifications';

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

  const [category, setCategory] = useState<NotificationCategory>('all');
  const [unreadOnly, setUnreadOnly] = useState(false);
  const [limit, setLimit] = useState(30);
  const [showPrefs, setShowPrefs] = useState(false);
  const [markingAll, setMarkingAll] = useState(false);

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
          {/* Filter Bar */}
          <div className="flex flex-wrap items-center justify-between gap-2 border-b pb-3">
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
    </main>
  );
}
