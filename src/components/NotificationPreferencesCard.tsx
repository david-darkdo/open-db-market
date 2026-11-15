import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import {
  Bell,
  CornerDownRight,
  Gift,
  Lock,
  MessageSquare,
  Sparkles,
} from 'lucide-react';
import { toast } from 'sonner';
import { Switch } from '@/components/ui/switch';
import { useAuth } from '@/lib/auth';
import {
  fetchMyNotificationPreferences,
  updateMyNotificationPreferences,
  type NotificationPreferences,
} from '@/lib/notifications';

type ToggleKey =
  | 'comments_enabled'
  | 'replies_enabled'
  | 'gifts_enabled'
  | 'referral_updates_enabled';

const PREF_ITEMS: Array<{
  key: ToggleKey;
  label: string;
  description: string;
  icon: typeof MessageSquare;
}> = [
  {
    key: 'comments_enabled',
    label: 'Comments on your listings',
    description: 'Get notified when shoppers ask questions or comment on your products and services.',
    icon: MessageSquare,
  },
  {
    key: 'replies_enabled',
    label: 'Replies to your comments',
    description: 'Get notified when a seller or community member replies to one of your comments.',
    icon: CornerDownRight,
  },
  {
    key: 'gifts_enabled',
    label: 'Zitro Coin gifts received',
    description: 'Receive instant notifications whenever someone sends Coins on your comment or reply.',
    icon: Gift,
  },
  {
    key: 'referral_updates_enabled',
    label: 'Referral & onboarding rewards',
    description: 'Track milestone progress and when referral Coin rewards are settled.',
    icon: Sparkles,
  },
];

export function NotificationPreferencesCard() {
  const { user } = useAuth();
  const qc = useQueryClient();
  const [savingKey, setSavingKey] = useState<string | null>(null);

  const { data: prefs, isLoading } = useQuery({
    queryKey: ['notification-preferences', user?.id],
    enabled: !!user?.id,
    queryFn: () => fetchMyNotificationPreferences(),
  });

  const handleToggle = async (key: ToggleKey, nextVal: boolean) => {
    if (!user?.id || savingKey) return;
    setSavingKey(key);
    try {
      const updated = await updateMyNotificationPreferences({ [key]: nextVal });
      qc.setQueryData<NotificationPreferences>(['notification-preferences', user.id], updated);
      toast.success('Notification preference saved');
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Could not update preference');
    } finally {
      setSavingKey(null);
    }
  };

  if (!user) return null;

  return (
    <div className="rounded-2xl border bg-card p-5 space-y-4">
      <div className="flex items-center gap-2">
        <Bell className="size-4 text-primary" />
        <div>
          <h2 className="font-display text-base font-extrabold text-foreground">
            Notification Preferences
          </h2>
          <p className="text-xs text-muted-foreground">
            Choose which marketplace social updates appear in your Activity Center.
          </p>
        </div>
      </div>

      {isLoading || !prefs ? (
        <div className="space-y-2.5">
          {Array.from({ length: 4 }).map((_, i) => (
            <div key={i} className="h-14 animate-pulse rounded-xl bg-secondary/40" />
          ))}
        </div>
      ) : (
        <div className="space-y-2.5">
          {PREF_ITEMS.map((item) => {
            const Icon = item.icon;
            const checked = Boolean(prefs[item.key]);
            return (
              <div
                key={item.key}
                className="flex items-center justify-between gap-4 rounded-xl border bg-background/60 p-3.5"
              >
                <div className="flex items-start gap-3 min-w-0">
                  <span className="mt-0.5 grid size-8 shrink-0 place-items-center rounded-lg bg-secondary text-foreground">
                    <Icon className="size-4" />
                  </span>
                  <div className="min-w-0">
                    <p className="text-sm font-bold text-foreground">{item.label}</p>
                    <p className="text-xs text-muted-foreground">{item.description}</p>
                  </div>
                </div>
                <Switch
                  checked={checked}
                  disabled={savingKey === item.key}
                  aria-label={item.label}
                  onCheckedChange={(val) => void handleToggle(item.key, val)}
                />
              </div>
            );
          })}

          {/* Mandatory Security & Wallet Integrity Alerts */}
          <div className="flex items-center justify-between gap-4 rounded-xl border border-primary/20 bg-primary/5 p-3.5">
            <div className="flex items-start gap-3 min-w-0">
              <span className="mt-0.5 grid size-8 shrink-0 place-items-center rounded-lg bg-primary/15 text-primary">
                <Lock className="size-4" />
              </span>
              <div className="min-w-0">
                <p className="text-sm font-bold text-foreground">
                  Security, Payment &amp; Zitro System Notices
                </p>
                <p className="text-xs text-muted-foreground">
                  Subscription activations, wallet reversals, and account moderation alerts stay enabled to protect your account.
                </p>
              </div>
            </div>
            <span className="shrink-0 rounded-full bg-primary/15 px-2.5 py-1 text-[10px] font-bold uppercase text-primary">
              Always On
            </span>
          </div>
        </div>
      )}
    </div>
  );
}
