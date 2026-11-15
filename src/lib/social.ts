import { supabase } from '@/integrations/supabase/client';

export type SocialEntityType = 'product' | 'service';
export type CommentReportReason =
  | 'spam'
  | 'harassment'
  | 'scam'
  | 'inappropriate'
  | 'misleading'
  | 'other';

export interface ListingCommentReply {
  id: string;
  entity_type: SocialEntityType;
  entity_id: string;
  parent_comment_id: string | null;
  author_user_id: string;
  author_display_name: string;
  author_avatar_path: string | null;
  author_storefront_slug: string | null;
  is_listing_seller: boolean;
  is_verified_seller: boolean;
  is_own_comment: boolean;
  can_gift: boolean;
  body: string;
  is_tombstone: boolean;
  status: string;
  gift_coins_total: number;
  gift_count: number;
  edited_at: string | null;
  created_at: string;
}

export interface ListingCommentItem extends ListingCommentReply {
  is_pinned: boolean;
  replies_count: number;
  replies: ListingCommentReply[];
}

export interface ListingCommentsPage {
  entity_type: SocialEntityType;
  entity_id: string;
  total_count: number;
  top_level_count: number;
  has_more: boolean;
  comments: ListingCommentItem[];
}

export interface SendCoinGiftResult {
  success: boolean;
  idempotent: boolean;
  gift_id: string;
  comment_id: string;
  coin_amount: number;
  sender_transaction_id: string;
  sender_spendable_balance: number;
}

export interface AdminSocialModerationSummary {
  total_comments: number;
  published_comments: number;
  removed_or_hidden_comments: number;
  open_reports: number;
  total_gifts_count: number;
  total_gifts_coins: number;
  flagged_or_reversed_gifts: number;
  notification_failures_or_skips: number;
}

export interface AdminSocialModerationOverview {
  summary: AdminSocialModerationSummary;
  reports: Array<{
    id: string;
    comment_id: string;
    reason_category: CommentReportReason;
    details: string | null;
    status: 'open' | 'reviewing' | 'resolved_removed' | 'resolved_dismissed';
    resolution_note: string | null;
    created_at: string;
    reviewed_at: string | null;
    reporter_name: string;
    entity_type: SocialEntityType;
    entity_id: string;
    comment_body: string;
    comment_status: string;
    author_name: string;
    listing_title: string;
    listing_path: string;
  }>;
  comments: Array<{
    id: string;
    entity_type: SocialEntityType;
    entity_id: string;
    parent_comment_id: string | null;
    body: string;
    status: string;
    moderation_reason: string | null;
    gift_coins_total: number;
    gift_count: number;
    replies_count: number;
    created_at: string;
    author_name: string;
    listing_title: string;
    listing_path: string;
  }>;
  gifts: Array<{
    id: string;
    gift_context: 'listing_comment' | 'comment_reply';
    entity_type: SocialEntityType;
    entity_id: string;
    comment_id: string;
    coin_amount: number;
    note: string | null;
    status: 'completed' | 'flagged' | 'reversed';
    reversal_reason: string | null;
    created_at: string;
    reversed_at: string | null;
    sender_transaction_id: string;
    recipient_transaction_id: string;
    sender_name: string;
    recipient_name: string;
    listing_title: string;
    pair_24h_count: number;
  }>;
  notification_logs: Array<{
    id: string;
    user_id: string | null;
    user_name: string;
    notification_type: string;
    category: string;
    status: string;
    reason: string | null;
    created_at: string;
  }>;
  audit_logs: Array<{
    id: string;
    action: string;
    target_type: string;
    target_id: string;
    actor_name: string;
    reason: string;
    created_at: string;
  }>;
}

export function mapSocialRpcError(err: unknown, fallback = 'Action could not be completed'): string {
  const rawMessage =
    err instanceof Error
      ? err.message
      : typeof err === 'object' && err !== null && 'message' in err && typeof (err as any).message === 'string'
        ? (err as any).message
        : typeof err === 'string'
          ? err
          : '';
  const msg = rawMessage.trim();
  if (!msg) return fallback;

  const colonIdx = msg.indexOf(':');
  const code = colonIdx > 0 ? msg.slice(0, colonIdx).trim() : '';
  const detail = colonIdx > 0 ? msg.slice(colonIdx + 1).trim() : msg;

  switch (code) {
    case 'ACCESS_DENIED':
      return detail || 'Please sign in to continue.';
    case 'INSUFFICIENT_COINS':
      return `${detail}. Top up Zitro Coins in your Wallet first.`;
    case 'SELF_GIFT_FORBIDDEN':
      return 'You cannot send a coin gift to your own comment.';
    case 'NESTED_REPLY_FORBIDDEN':
      return 'Replies are grouped one level beneath each comment.';
    case 'RATE_LIMIT_EXCEEDED':
    case 'GIFT_RATE_LIMIT':
    case 'DUPLICATE_COMMENT':
      return detail;
    case 'INVALID_COMMENT_LENGTH':
      return 'Please keep comments between 1 and 1,500 characters.';
    case 'INVALID_GIFT_AMOUNT':
      return 'Please choose between 1 and 50,000 Zitro Coins.';
    case 'RECIPIENT_INSUFFICIENT_SPENDABLE_COINS':
      return detail;
    default:
      return detail || fallback;
  }
}

export async function fetchListingComments(params: {
  entityType: SocialEntityType;
  entityId: string;
  limit?: number;
  offset?: number;
}): Promise<ListingCommentsPage> {
  const { data, error } = await (supabase as any).rpc('get_listing_comments', {
    p_entity_type: params.entityType,
    p_entity_id: params.entityId,
    p_limit: params.limit ?? 15,
    p_offset: params.offset ?? 0,
  });
  if (error) throw new Error(mapSocialRpcError(error, 'Failed to load discussion'));

  const raw = (data ?? {}) as any;
  return {
    entity_type: raw.entity_type ?? params.entityType,
    entity_id: raw.entity_id ?? params.entityId,
    total_count: Number(raw.total_count ?? 0),
    top_level_count: Number(raw.top_level_count ?? 0),
    has_more: Boolean(raw.has_more),
    comments: Array.isArray(raw.comments)
      ? raw.comments.map((c: any) => ({
          ...c,
          gift_coins_total: Number(c.gift_coins_total ?? 0),
          gift_count: Number(c.gift_count ?? 0),
          replies_count: Number(c.replies_count ?? 0),
          replies: Array.isArray(c.replies)
            ? c.replies.map((r: any) => ({
                ...r,
                gift_coins_total: Number(r.gift_coins_total ?? 0),
                gift_count: Number(r.gift_count ?? 0),
              }))
            : [],
        }))
      : [],
  };
}

export async function createListingComment(params: {
  entityType: SocialEntityType;
  entityId: string;
  body: string;
  parentCommentId?: string | null;
}): Promise<{ comment_id: string }> {
  const { data, error } = await (supabase as any).rpc('create_listing_comment', {
    p_entity_type: params.entityType,
    p_entity_id: params.entityId,
    p_body: params.body,
    p_parent_comment_id: params.parentCommentId ?? null,
  });
  if (error) throw new Error(mapSocialRpcError(error, 'Could not post comment'));
  return data as { comment_id: string };
}

export async function editListingComment(commentId: string, body: string): Promise<void> {
  const { error } = await (supabase as any).rpc('edit_listing_comment', {
    p_comment_id: commentId,
    p_body: body,
  });
  if (error) throw new Error(mapSocialRpcError(error, 'Could not update comment'));
}

export async function deleteListingComment(commentId: string): Promise<void> {
  const { error } = await (supabase as any).rpc('delete_listing_comment', {
    p_comment_id: commentId,
  });
  if (error) throw new Error(mapSocialRpcError(error, 'Could not delete comment'));
}

export async function reportListingComment(params: {
  commentId: string;
  reasonCategory: CommentReportReason;
  details?: string;
}): Promise<{ already_reported?: boolean }> {
  const { data, error } = await (supabase as any).rpc('report_listing_comment', {
    p_comment_id: params.commentId,
    p_reason_category: params.reasonCategory,
    p_details: params.details?.trim() || null,
  });
  if (error) throw new Error(mapSocialRpcError(error, 'Could not submit report'));
  return (data ?? {}) as { already_reported?: boolean };
}

export async function sendCommentCoinGift(params: {
  commentId: string;
  coinAmount: number;
  idempotencyKey: string;
  note?: string;
}): Promise<SendCoinGiftResult> {
  const { data, error } = await (supabase as any).rpc('send_comment_coin_gift', {
    p_comment_id: params.commentId,
    p_coin_amount: params.coinAmount,
    p_idempotency_key: params.idempotencyKey,
    p_note: params.note?.trim() || null,
  });
  if (error) throw new Error(mapSocialRpcError(error, 'Coin gift could not be sent'));
  return data as SendCoinGiftResult;
}

export function generateGiftIdempotencyKey(commentId: string): string {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return `gift_${commentId.slice(0, 8)}_${crypto.randomUUID()}`;
  }
  return `gift_${commentId.slice(0, 8)}_${Date.now()}_${Math.random().toString(36).slice(2, 10)}`;
}

export async function adminFetchSocialModerationOverview(params?: {
  search?: string;
  limit?: number;
  offset?: number;
}): Promise<AdminSocialModerationOverview> {
  const { data, error } = await (supabase as any).rpc('admin_get_social_moderation_overview', {
    p_search: params?.search?.trim() || null,
    p_limit: params?.limit ?? 60,
    p_offset: params?.offset ?? 0,
  });
  if (error) throw new Error(mapSocialRpcError(error, 'Failed to load social moderation center'));
  return data as AdminSocialModerationOverview;
}

export async function adminModerateComment(
  commentId: string,
  action: 'hide' | 'remove' | 'restore',
  reason: string
): Promise<void> {
  const { error } = await (supabase as any).rpc('admin_moderate_comment', {
    p_comment_id: commentId,
    p_action: action,
    p_reason: reason,
  });
  if (error) throw new Error(mapSocialRpcError(error, 'Moderation action failed'));
}

export async function adminResolveCommentReport(
  reportId: string,
  decision: 'dismiss' | 'remove_comment',
  reason: string
): Promise<void> {
  const { error } = await (supabase as any).rpc('admin_resolve_comment_report', {
    p_report_id: reportId,
    p_decision: decision,
    p_reason: reason,
  });
  if (error) throw new Error(mapSocialRpcError(error, 'Report resolution failed'));
}

export async function adminReverseCoinGift(giftId: string, reason: string): Promise<void> {
  const { error } = await (supabase as any).rpc('admin_reverse_coin_gift', {
    p_gift_id: giftId,
    p_reason: reason,
  });
  if (error) throw new Error(mapSocialRpcError(error, 'Gift reversal failed'));
}
