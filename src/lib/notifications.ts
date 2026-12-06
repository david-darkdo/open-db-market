import { useEffect } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';

export type NotificationCategory = 'all' | 'comments' | 'gifts' | 'zitro';

export interface NotificationItem {
  id: string;
  type: string;
  category: 'comments' | 'gifts' | 'zitro';
  title: string;
  body: string;
  actor_id: string | null;
  actor_display_name: string | null;
  actor_avatar_path: string | null;
  source_type: string | null;
  source_id: string | null;
  entity_type: string | null;
  entity_id: string | null;
  listing_type: 'product' | 'service' | null;
  listing_id: string | null;
  comment_id: string | null;
  action_url: string | null;
  is_mandatory: boolean;
  metadata: Record<string, any> | null;
  read_at: string | null;
  created_at: string;
}

export interface NotificationsFeedResult {
  unread_total: number;
  unread_by_category: {
    comments: number;
    gifts: number;
    zitro: number;
  };
  total: number;
  has_more: boolean;
  notifications: NotificationItem[];
}

export interface NotificationPreferences {
  user_id: string;
  comments_enabled: boolean;
  replies_enabled: boolean;
  gifts_enabled: boolean;
  referral_updates_enabled: boolean;
  system_alerts_enabled: boolean;
  updated_at: string;
  push_enabled?: boolean;
  marketing_enabled?: boolean;
  subscription_updates_enabled?: boolean;
  business_enquiries_enabled?: boolean;
  orders_enabled?: boolean;
  preferred_city?: string | null;
  preferred_region?: string | null;
  preferred_country?: string | null;
  preferred_region_id?: string | null;
  preferred_city_id?: string | null;
  preferred_locality_id?: string | null;
  interested_category_ids?: string[];
  interested_niche_ids?: string[];
}

export async function fetchMyNotifications(params?: {
  category?: NotificationCategory;
  unreadOnly?: boolean;
  limit?: number;
  offset?: number;
}): Promise<NotificationsFeedResult> {
  const { data, error } = await (supabase as any).rpc('get_my_notifications', {
    p_category: params?.category ?? 'all',
    p_unread_only: params?.unreadOnly ?? false,
    p_limit: params?.limit ?? 30,
    p_offset: params?.offset ?? 0,
  });

  if (error) throw new Error(error.message || 'Unable to load notifications');

  const raw = (data ?? {}) as any;
  return {
    unread_total: Number(raw.unread_total ?? 0),
    unread_by_category: {
      comments: Number(raw.unread_by_category?.comments ?? 0),
      gifts: Number(raw.unread_by_category?.gifts ?? 0),
      zitro: Number(raw.unread_by_category?.zitro ?? 0),
    },
    total: Number(raw.total ?? 0),
    has_more: Boolean(raw.has_more),
    notifications: Array.isArray(raw.notifications) ? raw.notifications : [],
  };
}

export async function markNotificationRead(notificationId: string): Promise<void> {
  const { error } = await (supabase as any).rpc('mark_notification_read', {
    p_notification_id: notificationId,
  });
  if (error) throw new Error(error.message || 'Could not mark notification as read');
}

export async function markAllNotificationsRead(category: NotificationCategory = 'all'): Promise<number> {
  const { data, error } = await (supabase as any).rpc('mark_all_notifications_read', {
    p_category: category,
  });
  if (error) throw new Error(error.message || 'Could not mark notifications as read');
  return Number((data as any)?.marked_count ?? 0);
}

export async function fetchMyNotificationPreferences(): Promise<NotificationPreferences> {
  const { data, error } = await (supabase as any).rpc('get_my_notification_preferences');
  if (error) throw new Error(error.message || 'Could not load notification preferences');
  return data as NotificationPreferences;
}

export async function updateMyNotificationPreferences(patch: {
  comments_enabled?: boolean;
  replies_enabled?: boolean;
  gifts_enabled?: boolean;
  referral_updates_enabled?: boolean;
  system_alerts_enabled?: boolean;
}): Promise<NotificationPreferences> {
  const { data, error } = await (supabase as any).rpc('update_notification_preferences', {
    p_comments_enabled: patch.comments_enabled ?? null,
    p_replies_enabled: patch.replies_enabled ?? null,
    p_gifts_enabled: patch.gifts_enabled ?? null,
    p_referral_updates_enabled: patch.referral_updates_enabled ?? null,
    p_system_alerts_enabled: patch.system_alerts_enabled ?? null,
  });
  if (error) throw new Error(error.message || 'Could not update preferences');
  return data as NotificationPreferences;
}

/** Subscribe once per signed-in user session to live notifications via Supabase Realtime */
export function useNotificationsRealtime(userId?: string | null) {
  const qc = useQueryClient();

  useEffect(() => {
    if (!userId) return;

    const channel = supabase
      .channel(`notifications:user:${userId}`)
      .on(
        'postgres_changes',
        {
          event: '*',
          schema: 'public',
          table: 'notifications',
          filter: `user_id=eq.${userId}`,
        },
        (payload) => {
          void qc.invalidateQueries({ queryKey: ['notifications-unread', userId] });
          void qc.invalidateQueries({ queryKey: ['notifications-feed', userId] });

          const row = payload.new as Partial<NotificationItem> | null;
          if (row?.category === 'gifts' || row?.type?.includes('wallet') || row?.type?.includes('referral')) {
            void qc.invalidateQueries({ queryKey: ['user-wallet'] });
            void qc.invalidateQueries({ queryKey: ['user-coin-transactions'] });
            void qc.invalidateQueries({ queryKey: ['my-referral-dashboard'] });
          }
        }
      )
      .subscribe();

    return () => {
      void supabase.removeChannel(channel);
    };
  }, [userId, qc]);
}

export function useUnreadNotificationSummary(userId?: string | null) {
  return useQuery({
    queryKey: ['notifications-unread', userId],
    enabled: !!userId,
    staleTime: 20_000,
    refetchInterval: 60_000,
    queryFn: () =>
      fetchMyNotifications({
        category: 'all',
        unreadOnly: false,
        limit: 8,
        offset: 0,
      }),
  });
}

export function formatRelativeActivityTime(iso: string): string {
  const ts = new Date(iso).getTime();
  if (!Number.isFinite(ts)) return '';
  const diffSec = Math.max(0, Math.floor((Date.now() - ts) / 1000));
  if (diffSec < 60) return 'Just now';
  const diffMin = Math.floor(diffSec / 60);
  if (diffMin < 60) return `${diffMin}m ago`;
  const diffHr = Math.floor(diffMin / 60);
  if (diffHr < 24) return `${diffHr}h ago`;
  const diffDay = Math.floor(diffHr / 24);
  if (diffDay < 7) return `${diffDay}d ago`;
  return new Date(iso).toLocaleDateString();
}
