import { useState } from 'react';
import { Link, useNavigate } from '@tanstack/react-router';
import { useQueryClient } from '@tanstack/react-query';
import {
  Award,
  Bell,
  CheckCheck,
  Coins,
  Gift,
  MessageSquare,
  ShieldCheck,
} from 'lucide-react';
import { toast } from 'sonner';
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar';
import { Button } from '@/components/ui/button';
import { Popover, PopoverContent, PopoverTrigger } from '@/components/ui/popover';
import { useAuth } from '@/lib/auth';
import { publicMediaUrl } from '@/lib/format';
import {
  formatRelativeActivityTime,
  markAllNotificationsRead,
  markNotificationRead,
  useNotificationsRealtime,
  useUnreadNotificationSummary,
  type NotificationItem,
} from '@/lib/notifications';

export function NotificationBellMenu() {
  const { user } = useAuth();
  const qc = useQueryClient();
  const navigate = useNavigate();
  const [open, setOpen] = useState(false);
  const [markingAll, setMarkingAll] = useState(false);

  useNotificationsRealtime(user?.id);
  const { data, isLoading } = useUnreadNotificationSummary(user?.id);

  const unread = data?.unread_total ?? 0;
  const items = (data?.notifications ?? []).slice(0, 6);

  const handleOpenItem = async (item: NotificationItem) => {
    setOpen(false);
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
    const target = item.action_url && item.action_url.startsWith('/') ? item.action_url : '/activity';
    const [pathname, searchStr] = target.split('?');
    const searchParams = searchStr ? Object.fromEntries(new URLSearchParams(searchStr).entries()) : undefined;
    void navigate({
      to: pathname as any,
      ...(searchParams && Object.keys(searchParams).length > 0 ? { search: searchParams as any } : {}),
    });
  };

  const handleMarkAllRead = async () => {
    if (!user?.id || markingAll || unread === 0) return;
    setMarkingAll(true);
    try {
      await markAllNotificationsRead('all');
      await Promise.all([
        qc.invalidateQueries({ queryKey: ['notifications-unread', user.id] }),
        qc.invalidateQueries({ queryKey: ['notifications-feed', user.id] }),
      ]);
      toast.success('All notifications marked as read');
    } catch {
      toast.error('Could not update notifications');
    } finally {
      setMarkingAll(false);
    }
  };

  const renderLeadingIcon = (n: NotificationItem) => {
    const avatarUrl = publicMediaUrl(n.actor_avatar_path, 'thumb');
    if (n.actor_id && n.actor_display_name) {
      return (
        <Avatar className="size-8 shrink-0 border">
          {avatarUrl ? <AvatarImage src={avatarUrl} alt={n.actor_display_name} /> : null}
          <AvatarFallback className="text-[10px] font-bold">
            {n.actor_display_name.slice(0, 2).toUpperCase()}
          </AvatarFallback>
        </Avatar>
      );
    }
    if (n.category === 'gifts') {
      return (
        <span className="grid size-8 shrink-0 place-items-center rounded-full bg-amber-500/15 text-amber-500">
          <Coins className="size-4" />
        </span>
      );
    }
    if (n.type.startsWith('referral')) {
      return (
        <span className="grid size-8 shrink-0 place-items-center rounded-full bg-emerald-500/15 text-emerald-500">
          <Award className="size-4" />
        </span>
      );
    }
    return (
      <span className="grid size-8 shrink-0 place-items-center rounded-full bg-primary/15 text-primary">
        <ShieldCheck className="size-4" />
      </span>
    );
  };

  return (
    <Popover open={open} onOpenChange={setOpen}>
      <PopoverTrigger asChild>
        <button
          type="button"
          aria-label={unread > 0 ? `Notifications (${unread} unread)` : 'Notifications'}
          aria-expanded={open}
          className="relative grid size-10 place-items-center rounded-full text-ink-foreground/80 hover:text-primary transition"
        >
          <Bell className="size-5" />
          {user && unread > 0 && (
            <span className="absolute right-1 top-1 flex min-w-4 h-4 items-center justify-center rounded-full bg-primary px-1 text-[10px] font-extrabold leading-none text-primary-foreground shadow-xs">
              {unread > 99 ? '99+' : unread}
            </span>
          )}
        </button>
      </PopoverTrigger>

      <PopoverContent
        align="end"
        sideOffset={8}
        className="w-[min(22rem,calc(100vw-1rem))] rounded-2xl border bg-card p-0 shadow-xl overflow-hidden"
      >
        {!user ? (
          <div className="p-4 text-center space-y-3">
            <div className="mx-auto grid size-10 place-items-center rounded-full bg-primary/15 text-primary">
              <Bell className="size-5" />
            </div>
            <div>
              <p className="text-sm font-extrabold text-foreground">Activity &amp; Notifications</p>
              <p className="mt-1 text-xs text-muted-foreground">
                Sign in to track comments, replies, Coin gifts, and referral milestones.
              </p>
            </div>
            <Button asChild size="sm" className="w-full" onClick={() => setOpen(false)}>
              <Link to="/auth" search={{ redirect: '/activity' }}>
                Sign in
              </Link>
            </Button>
          </div>
        ) : (
          <div>
            <div className="flex items-center justify-between border-b px-4 py-3">
              <div className="flex items-center gap-2">
                <span className="font-display text-sm font-extrabold text-foreground">Notifications</span>
                {unread > 0 && (
                  <span className="rounded-full bg-primary/15 px-2 py-0.5 text-[10px] font-extrabold text-primary">
                    {unread} new
                  </span>
                )}
              </div>
              {unread > 0 && (
                <button
                  type="button"
                  disabled={markingAll}
                  onClick={() => void handleMarkAllRead()}
                  className="inline-flex items-center gap-1 text-[11px] font-bold text-primary hover:underline disabled:opacity-50"
                >
                  <CheckCheck className="size-3.5" />
                  <span>Mark all read</span>
                </button>
              )}
            </div>

            <div className="max-h-80 overflow-y-auto divide-y">
              {isLoading ? (
                <div className="p-4 space-y-2">
                  <div className="h-12 animate-pulse rounded-xl bg-secondary/40" />
                  <div className="h-12 animate-pulse rounded-xl bg-secondary/30" />
                </div>
              ) : items.length === 0 ? (
                <div className="p-6 text-center text-xs text-muted-foreground">
                  No notifications yet. Comments, replies, and Coin gifts will appear here.
                </div>
              ) : (
                items.map((n) => (
                  <button
                    key={n.id}
                    type="button"
                    onClick={() => void handleOpenItem(n)}
                    className={`w-full text-left flex items-start gap-2.5 px-4 py-3 transition hover:bg-secondary/30 ${
                      !n.read_at ? 'bg-primary/5' : ''
                    }`}
                  >
                    {renderLeadingIcon(n)}
                    <div className="min-w-0 flex-1">
                      <div className="flex items-start justify-between gap-2">
                        <p className={`text-xs leading-snug ${!n.read_at ? 'font-extrabold text-foreground' : 'font-semibold text-foreground'}`}>
                          {n.title}
                        </p>
                        {!n.read_at && (
                          <span className="mt-1 size-2 shrink-0 rounded-full bg-primary" />
                        )}
                      </div>
                      {n.body && (
                        <p className="mt-0.5 text-[11px] text-muted-foreground line-clamp-1">
                          {n.body}
                        </p>
                      )}
                      <div className="mt-1 flex items-center gap-2 text-[10px] text-muted-foreground">
                        <span>{formatRelativeActivityTime(n.created_at)}</span>
                        <span>·</span>
                        <span className="inline-flex items-center gap-0.5 font-semibold capitalize">
                          {n.category === 'gifts' && <Gift className="size-2.5 text-amber-500" />}
                          {n.category === 'comments' && <MessageSquare className="size-2.5 text-primary" />}
                          {n.category === 'zitro' ? 'Zitro' : n.category}
                        </span>
                      </div>
                    </div>
                  </button>
                ))
              )}
            </div>

            <div className="border-t bg-secondary/20 px-4 py-2.5 flex items-center justify-between gap-2">
              <Link
                to="/activity"
                onClick={() => setOpen(false)}
                className="text-xs font-extrabold text-primary hover:underline"
              >
                Open Activity Center &rarr;
              </Link>
              <Link
                to="/settings"
                onClick={() => setOpen(false)}
                className="text-[11px] font-semibold text-muted-foreground hover:text-foreground"
              >
                Preferences
              </Link>
            </div>
          </div>
        )}
      </PopoverContent>
    </Popover>
  );
}
