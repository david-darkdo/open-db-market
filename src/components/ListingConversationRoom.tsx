import { useEffect, useRef, useState } from 'react';
import { Link, useNavigate } from '@tanstack/react-router';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import {
  AlertCircle,
  ArrowLeft,
  BadgeCheck,
  ChevronDown,
  ChevronUp,
  Coins,
  CornerDownRight,
  Flag,
  Gift,
  MessageSquare,
  Pencil,
  Send,
  Store,
  Trash2,
  X,
} from 'lucide-react';
import { toast } from 'sonner';
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar';
import { Button } from '@/components/ui/button';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog';
import { Label } from '@/components/ui/label';
import { Textarea } from '@/components/ui/textarea';
import { CoinGiftModal, type CoinGiftTarget } from '@/components/CoinGiftModal';
import { useAuth } from '@/lib/auth';
import { priceLabel, publicMediaUrl } from '@/lib/format';
import { formatRelativeActivityTime } from '@/lib/notifications';
import {
  createListingComment,
  deleteListingComment,
  editListingComment,
  fetchListingComments,
  fetchListingConversationContext,
  reportListingComment,
  type CommentReportReason,
  type ListingCommentReply,
  type ListingConversationContext,
  type SocialEntityType,
} from '@/lib/social';

export function ListingConversationRoom({
  entityType,
  slug,
  initialContext,
  initialCommentId,
}: {
  entityType: SocialEntityType;
  slug: string;
  initialContext: ListingConversationContext;
  initialCommentId?: string;
}) {
  const { user } = useAuth();
  const qc = useQueryClient();
  const navigate = useNavigate();
  const composerRef = useRef<HTMLTextAreaElement | null>(null);

  const [limit, setLimit] = useState(25);
  const [composerBody, setComposerBody] = useState('');
  const [composerError, setComposerError] = useState('');
  const [posting, setPosting] = useState(false);

  // Reply mode pinned in bottom composer (strictly 1 level beneath top-level comments)
  const [replyTarget, setReplyTarget] = useState<ListingCommentReply | null>(null);
  const [openThreads, setOpenThreads] = useState<Record<string, boolean>>({});

  // Inline Edit state
  const [editingId, setEditingId] = useState<string | null>(null);
  const [editBody, setEditBody] = useState('');
  const [savingEdit, setSavingEdit] = useState(false);

  // Delete confirmation modal state
  const [deletingTarget, setDeletingTarget] = useState<ListingCommentReply | null>(null);
  const [deletingBusy, setDeletingBusy] = useState(false);

  // Report modal state
  const [reportingTarget, setReportingTarget] = useState<ListingCommentReply | null>(null);
  const [reportReason, setReportReason] = useState<CommentReportReason>('spam');
  const [reportDetails, setReportDetails] = useState('');
  const [reportingBusy, setReportingBusy] = useState(false);

  // Unified Coin Gift modal target (either 'seller' or 'comment')
  const [giftTarget, setGiftTarget] = useState<CoinGiftTarget | null>(null);

  // Deep-link highlight
  const [highlightedCommentId, setHighlightedCommentId] = useState<string | null>(
    initialCommentId ?? null
  );

  // Re-fetch context as authenticated user so is_viewer_seller & can_gift_seller stay accurate
  const { data: contextData } = useQuery({
    queryKey: ['listing-conversation-context', entityType, slug, user?.id ?? 'anon'],
    queryFn: () => fetchListingConversationContext({ entityType, slug }),
    initialData: user ? undefined : initialContext,
  });

  const ctx = contextData?.found ? contextData : initialContext;
  const entityId = ctx.entity_id;

  const { data: commentsData, isLoading: commentsLoading } = useQuery({
    queryKey: ['listing-comments', entityType, entityId, limit, user?.id ?? 'anon'],
    enabled: Boolean(entityId),
    queryFn: () =>
      fetchListingComments({
        entityType,
        entityId,
        limit,
        offset: 0,
      }),
  });

  const comments = commentsData?.comments ?? [];
  const totalCount = commentsData?.total_count ?? ctx.comments_count ?? 0;

  // Highlight & scroll to ?comment=<id> deep-link
  useEffect(() => {
    const urlComment =
      initialCommentId ??
      (typeof window !== 'undefined'
        ? new URLSearchParams(window.location.search).get('comment')
        : null);
    if (!urlComment) return;

    setHighlightedCommentId(urlComment);
    const matchingParent = comments.find(
      (c) => c.id === urlComment || c.replies.some((r) => r.id === urlComment)
    );
    if (matchingParent) {
      setOpenThreads((prev) => ({ ...prev, [matchingParent.id]: true }));
    }

    const timer = window.setTimeout(() => {
      const el = document.getElementById(`comment-${urlComment}`);
      if (el) {
        el.scrollIntoView({ behavior: 'smooth', block: 'center' });
      }
    }, 180);

    return () => window.clearTimeout(timer);
  }, [initialCommentId, comments.length, entityId]);

  const refreshConversation = async () => {
    await Promise.all([
      qc.invalidateQueries({ queryKey: ['listing-comments', entityType, entityId] }),
      qc.invalidateQueries({ queryKey: ['listing-conversation-context', entityType] }),
    ]);
  };

  const handleSubmitMessage = async (e: React.FormEvent) => {
    e.preventDefault();
    if (posting) return;
    if (!user) {
      navigate({ to: '/auth', search: { redirect: ctx.conversation_path } });
      return;
    }

    const clean = composerBody.trim();
    if (!clean) {
      setComposerError('Please enter a message before sending.');
      return;
    }

    setPosting(true);
    setComposerError('');
    try {
      const parentId = replyTarget?.id ?? null;
      const res = await createListingComment({
        entityType,
        entityId,
        body: clean,
        parentCommentId: parentId,
      });

      setComposerBody('');
      if (parentId) {
        setOpenThreads((prev) => ({ ...prev, [parentId]: true }));
      }
      setReplyTarget(null);
      setHighlightedCommentId(res.comment_id);
      toast.success(parentId ? 'Reply posted' : 'Comment posted');
      await refreshConversation();

      window.setTimeout(() => {
        const el = document.getElementById(`comment-${res.comment_id}`);
        if (el) el.scrollIntoView({ behavior: 'smooth', block: 'center' });
      }, 220);
    } catch (err) {
      const msg = err instanceof Error ? err.message : 'Failed to post comment';
      setComposerError(msg);
      toast.error(msg);
    } finally {
      setPosting(false);
    }
  };

  const handleSaveEdit = async (commentId: string) => {
    const clean = editBody.trim();
    if (!clean || savingEdit) return;
    setSavingEdit(true);
    try {
      await editListingComment(commentId, clean);
      setEditingId(null);
      setEditBody('');
      toast.success('Comment updated');
      await refreshConversation();
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Failed to update comment');
    } finally {
      setSavingEdit(false);
    }
  };

  const handleConfirmDelete = async () => {
    if (!deletingTarget || deletingBusy) return;
    setDeletingBusy(true);
    try {
      await deleteListingComment(deletingTarget.id);
      setDeletingTarget(null);
      toast.success('Comment removed');
      await refreshConversation();
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Failed to remove comment');
    } finally {
      setDeletingBusy(false);
    }
  };

  const handleSubmitReport = async () => {
    if (!reportingTarget || reportingBusy) return;
    setReportingBusy(true);
    try {
      const res = await reportListingComment({
        commentId: reportingTarget.id,
        reasonCategory: reportReason,
        details: reportDetails,
      });
      setReportingTarget(null);
      setReportDetails('');
      if (res.already_reported) {
        toast.info('You have already reported this comment for review.');
      } else {
        toast.success('Report submitted to Zitro moderation team.');
      }
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Failed to submit report');
    } finally {
      setReportingBusy(false);
    }
  };

  const openSellerGiftModal = () => {
    if (!user) {
      toast.info('Sign in to gift Zitro Coins to this seller.');
      navigate({ to: '/auth', search: { redirect: ctx.conversation_path } });
      return;
    }
    if (ctx.is_viewer_seller) {
      toast.info('You cannot send a coin gift to yourself.');
      return;
    }
    setGiftTarget({
      mode: 'seller',
      entityType,
      entityId,
      slug: ctx.slug,
      sellerName: ctx.seller.display_name,
      sellerAvatarPath: ctx.seller.avatar_path,
      sellerStorefrontSlug: ctx.seller.storefront_slug,
      isVerifiedSeller: ctx.seller.is_verified,
    });
  };

  const renderAuthorBadge = (item: ListingCommentReply) => {
    const avatarUrl = publicMediaUrl(item.author_avatar_path, 'thumb');
    return (
      <div className="flex items-center gap-2 min-w-0">
        <Avatar className="size-7 border shrink-0">
          {avatarUrl ? <AvatarImage src={avatarUrl} alt={item.author_display_name} /> : null}
          <AvatarFallback className="text-[10px] font-bold">
            {item.author_display_name.slice(0, 2).toUpperCase()}
          </AvatarFallback>
        </Avatar>
        <div className="flex flex-wrap items-center gap-1.5 min-w-0">
          {item.author_storefront_slug && !item.is_tombstone ? (
            <Link
              to="/s/$slug"
              params={{ slug: item.author_storefront_slug }}
              className="truncate text-xs font-bold text-foreground hover:text-primary"
            >
              {item.author_display_name}
            </Link>
          ) : (
            <span className="truncate text-xs font-bold text-foreground">
              {item.author_display_name}
            </span>
          )}
          {item.is_listing_seller && !item.is_tombstone && (
            <span className="rounded-full bg-primary/15 px-2 py-0.5 text-[10px] font-bold text-primary">
              Seller
            </span>
          )}
          {item.is_verified_seller && !item.is_tombstone && (
            <BadgeCheck className="size-3.5 text-primary shrink-0" aria-label="Verified seller" />
          )}
          <span className="text-[11px] text-muted-foreground">
            {formatRelativeActivityTime(item.created_at)}
            {item.edited_at ? ' · edited' : ''}
          </span>
        </div>
      </div>
    );
  };

  const renderCommentActions = (item: ListingCommentReply, isTopLevel: boolean) => {
    if (item.is_tombstone) return null;

    return (
      <div className="mt-2 flex flex-wrap items-center gap-1.5">
        {isTopLevel && (
          <button
            type="button"
            onClick={() => {
              if (!user) {
                toast.info('Sign in to reply to this comment.');
                navigate({ to: '/auth', search: { redirect: ctx.conversation_path } });
                return;
              }
              setReplyTarget(item);
              setComposerError('');
              window.setTimeout(() => composerRef.current?.focus(), 60);
            }}
            className="inline-flex items-center gap-1 rounded-lg px-2 py-1 text-[11px] font-semibold text-muted-foreground hover:bg-secondary hover:text-foreground transition"
          >
            <CornerDownRight className="size-3" />
            <span>Reply</span>
          </button>
        )}

        {!item.is_own_comment && (
          <button
            type="button"
            onClick={() => {
              if (!user) {
                toast.info('Sign in to send Zitro Coins as a gift.');
                navigate({ to: '/auth', search: { redirect: ctx.conversation_path } });
                return;
              }
              setGiftTarget({ mode: 'comment', comment: item });
            }}
            className="inline-flex items-center gap-1 rounded-lg bg-amber-500/10 px-2.5 py-1 text-[11px] font-bold text-amber-600 dark:text-amber-400 hover:bg-amber-500/20 transition"
          >
            <Gift className="size-3" />
            <span>Gift Coins</span>
          </button>
        )}

        {item.gift_coins_total > 0 && (
          <span className="inline-flex items-center gap-1 rounded-full border border-amber-500/25 bg-amber-500/10 px-2 py-0.5 text-[10px] font-bold text-amber-600 dark:text-amber-400">
            <Coins className="size-2.5" />
            <span>{item.gift_coins_total.toLocaleString()} Coins gifted</span>
          </span>
        )}

        {item.is_own_comment && editingId !== item.id && (
          <>
            <button
              type="button"
              onClick={() => {
                setEditingId(item.id);
                setEditBody(item.body);
              }}
              className="inline-flex items-center gap-1 rounded-lg px-2 py-1 text-[11px] font-semibold text-muted-foreground hover:bg-secondary hover:text-foreground transition"
            >
              <Pencil className="size-3" />
              <span>Edit</span>
            </button>
            <button
              type="button"
              onClick={() => setDeletingTarget(item)}
              className="inline-flex items-center gap-1 rounded-lg px-2 py-1 text-[11px] font-semibold text-muted-foreground hover:bg-destructive/10 hover:text-destructive transition"
            >
              <Trash2 className="size-3" />
              <span>Delete</span>
            </button>
          </>
        )}

        {!item.is_own_comment && user && (
          <button
            type="button"
            onClick={() => {
              setReportingTarget(item);
              setReportReason('spam');
              setReportDetails('');
            }}
            className="ml-auto inline-flex items-center gap-1 rounded-lg px-2 py-1 text-[11px] font-medium text-muted-foreground hover:bg-secondary hover:text-foreground transition"
            aria-label="Report comment"
          >
            <Flag className="size-3" />
            <span className="sr-only sm:not-sr-only">Report</span>
          </button>
        )}
      </div>
    );
  };

  const thumbUrl = publicMediaUrl(ctx.primary_image_path, 'thumb');
  const sellerAvatarUrl = publicMediaUrl(ctx.seller.avatar_path, 'thumb');

  return (
    <div className="mx-auto flex h-[calc(100dvh-3.5rem)] w-full max-w-4xl flex-col bg-background md:border-x md:border-border/60">
      {/* ================================================================ */}
      {/* AREA A: Sticky Conversation Header + Seller Info + Gift Seller   */}
      {/* ================================================================ */}
      <header className="shrink-0 border-b bg-card/95 backdrop-blur px-3 py-2.5 sm:px-5 sm:py-3">
        <div className="flex items-center justify-between gap-2">
          <div className="flex min-w-0 items-center gap-2 sm:gap-3">
            <Button
              asChild
              variant="ghost"
              size="sm"
              className="h-8 shrink-0 px-2 text-xs font-semibold"
            >
              {entityType === 'product' ? (
                <Link to="/p/$slug" params={{ slug: ctx.slug }}>
                  <ArrowLeft className="size-4 sm:mr-1" />
                  <span className="hidden sm:inline">Back to Product</span>
                </Link>
              ) : (
                <Link to="/service/$slug" params={{ slug: ctx.slug }}>
                  <ArrowLeft className="size-4 sm:mr-1" />
                  <span className="hidden sm:inline">Back to Service</span>
                </Link>
              )}
            </Button>

            {thumbUrl ? (
              <img
                src={thumbUrl}
                alt={ctx.title}
                className="size-10 sm:size-11 shrink-0 rounded-lg border object-cover"
              />
            ) : (
              <div className="grid size-10 sm:size-11 shrink-0 place-items-center rounded-lg border bg-secondary text-muted-foreground">
                <MessageSquare className="size-4" />
              </div>
            )}

            <div className="min-w-0 flex-1">
              <div className="flex items-center gap-1.5 min-w-0">
                <h1 className="truncate font-display text-sm sm:text-base font-extrabold text-foreground">
                  {ctx.title}
                </h1>
              </div>
              <div className="flex flex-wrap items-center gap-x-2 gap-y-0.5 text-[11px] text-muted-foreground">
                <span className="font-semibold text-primary">
                  {priceLabel({
                    amount: ctx.amount,
                    currency_code: ctx.currency_code,
                    price_unit: ctx.price_unit,
                    is_starting_price: ctx.is_starting_price,
                  })}
                </span>
                <span>·</span>
                <span className="inline-flex items-center gap-1 font-medium text-foreground">
                  {sellerAvatarUrl ? (
                    <img
                      src={sellerAvatarUrl}
                      alt={ctx.seller.display_name}
                      className="size-3.5 rounded-full object-cover"
                    />
                  ) : (
                    <Store className="size-3 text-muted-foreground" />
                  )}
                  {ctx.seller.storefront_slug ? (
                    <Link
                      to="/s/$slug"
                      params={{ slug: ctx.seller.storefront_slug }}
                      className="truncate max-w-[140px] sm:max-w-[200px] hover:text-primary"
                    >
                      {ctx.seller.display_name}
                    </Link>
                  ) : (
                    <span className="truncate max-w-[140px] sm:max-w-[200px]">
                      {ctx.seller.display_name}
                    </span>
                  )}
                  <span className="rounded bg-primary/15 px-1.5 py-0.2 text-[9px] font-bold text-primary">
                    Seller
                  </span>
                  {ctx.seller.is_verified && (
                    <BadgeCheck className="size-3 text-primary shrink-0" aria-label="Verified seller" />
                  )}
                </span>
              </div>
            </div>
          </div>

          <div className="flex shrink-0 items-center gap-2">
            {ctx.is_viewer_seller ? (
              <span className="hidden sm:inline-flex items-center gap-1 rounded-full border border-primary/25 bg-primary/10 px-2.5 py-1 text-[11px] font-bold text-primary">
                <Store className="size-3" />
                <span>Your Listing</span>
              </span>
            ) : (
              <Button
                type="button"
                size="sm"
                onClick={openSellerGiftModal}
                className="h-8 sm:h-9 rounded-xl bg-amber-500 px-2.5 sm:px-3.5 text-xs font-extrabold text-amber-950 hover:bg-amber-400 shadow-xs"
              >
                <Gift className="size-3.5 sm:mr-1.5" />
                <span className="hidden sm:inline">Gift Seller</span>
                <span className="sm:hidden ml-1">Gift</span>
              </Button>
            )}
          </div>
        </div>

        <div className="mt-2 flex flex-wrap items-center justify-between gap-2 border-t border-border/50 pt-1.5 text-[11px] text-muted-foreground">
          <div className="flex items-center gap-2">
            <span className="inline-flex items-center gap-1 font-semibold text-foreground">
              <MessageSquare className="size-3 text-primary" />
              <span>{totalCount} {totalCount === 1 ? 'Comment' : 'Comments'}</span>
            </span>
            {ctx.seller_gift_count > 0 && (
              <span className="inline-flex items-center gap-1 rounded-full border border-amber-500/25 bg-amber-500/10 px-2 py-0.5 text-[10px] font-bold text-amber-600 dark:text-amber-400">
                <Coins className="size-2.5" />
                <span>
                  {ctx.seller_gift_count} seller {ctx.seller_gift_count === 1 ? 'gift' : 'gifts'} ({ctx.seller_gift_coins_total.toLocaleString()} Coins)
                </span>
              </span>
            )}
          </div>
          <span className="hidden sm:inline">
            Public listing conversation · 1-level grouped replies
          </span>
        </div>
      </header>

      {/* ================================================================ */}
      {/* AREA B: Independent Scrollable Message History                   */}
      {/* ================================================================ */}
      <div
        role="region"
        aria-label="Conversation messages"
        className="flex-1 min-h-0 overflow-y-auto px-3 py-4 sm:px-5 space-y-3"
      >
        {commentsLoading ? (
          <div className="space-y-3">
            <div className="h-20 animate-pulse rounded-xl bg-secondary/50" />
            <div className="h-20 animate-pulse rounded-xl bg-secondary/40" />
            <div className="h-20 animate-pulse rounded-xl bg-secondary/35" />
          </div>
        ) : comments.length === 0 ? (
          <div className="rounded-2xl border border-dashed bg-card/40 py-12 px-5 text-center space-y-2">
            <div className="mx-auto grid size-11 place-items-center rounded-full bg-primary/10 text-primary">
              <MessageSquare className="size-5" />
            </div>
            <h2 className="font-display text-sm font-extrabold text-foreground">
              Start the conversation
            </h2>
            <p className="mx-auto max-w-sm text-xs text-muted-foreground">
              Ask about availability, specifications, pricing, or delivery — or tap{' '}
              <strong className="text-foreground">Gift Seller</strong> above to appreciate{' '}
              <strong className="text-foreground">{ctx.seller.display_name}</strong> directly.
            </p>
          </div>
        ) : (
          <>
            {comments.map((c) => {
              const repliesOpen =
                openThreads[c.id] ??
                (c.replies.length > 0 &&
                  (c.replies.length <= 3 || c.replies.some((r) => r.id === highlightedCommentId)));

              return (
                <article
                  key={c.id}
                  id={`comment-${c.id}`}
                  className={`rounded-2xl border bg-card/85 p-3.5 sm:p-4 transition ${
                    highlightedCommentId === c.id ? 'ring-2 ring-amber-500 border-amber-500/60' : ''
                  }`}
                >
                  {renderAuthorBadge(c)}

                  {editingId === c.id ? (
                    <div className="mt-2.5 space-y-2">
                      <Textarea
                        value={editBody}
                        onChange={(e) => setEditBody(e.target.value)}
                        maxLength={1500}
                        rows={2}
                        className="text-sm resize-none"
                      />
                      <div className="flex justify-end gap-2">
                        <Button
                          type="button"
                          size="sm"
                          variant="outline"
                          onClick={() => setEditingId(null)}
                          disabled={savingEdit}
                        >
                          Cancel
                        </Button>
                        <Button
                          type="button"
                          size="sm"
                          onClick={() => void handleSaveEdit(c.id)}
                          disabled={savingEdit || !editBody.trim()}
                        >
                          {savingEdit ? 'Saving…' : 'Save'}
                        </Button>
                      </div>
                    </div>
                  ) : (
                    <p
                      className={`mt-2 text-sm leading-relaxed whitespace-pre-wrap break-words ${
                        c.is_tombstone ? 'italic text-muted-foreground' : 'text-foreground'
                      }`}
                    >
                      {c.body}
                    </p>
                  )}

                  {renderCommentActions(c, true)}

                  {/* 1-Level Grouped Replies */}
                  {c.replies.length > 0 && (
                    <div className="mt-3 ml-3 sm:ml-5 border-l-2 border-border pl-3 space-y-2.5">
                      {!repliesOpen ? (
                        <button
                          type="button"
                          onClick={() => setOpenThreads((prev) => ({ ...prev, [c.id]: true }))}
                          className="inline-flex items-center gap-1 text-xs font-bold text-primary hover:underline"
                        >
                          <ChevronDown className="size-3.5" />
                          <span>
                            View {c.replies.length} {c.replies.length === 1 ? 'reply' : 'replies'}
                          </span>
                        </button>
                      ) : (
                        <>
                          {c.replies.length > 3 && (
                            <button
                              type="button"
                              onClick={() => setOpenThreads((prev) => ({ ...prev, [c.id]: false }))}
                              className="inline-flex items-center gap-1 text-[11px] font-semibold text-muted-foreground hover:text-foreground"
                            >
                              <ChevronUp className="size-3.5" />
                              <span>Hide replies</span>
                            </button>
                          )}
                          {c.replies.map((r) => (
                            <div
                              key={r.id}
                              id={`comment-${r.id}`}
                              className={`rounded-xl bg-secondary/40 p-2.5 sm:p-3 transition ${
                                highlightedCommentId === r.id ? 'ring-2 ring-amber-500' : ''
                              }`}
                            >
                              {renderAuthorBadge(r)}
                              {editingId === r.id ? (
                                <div className="mt-2 space-y-2">
                                  <Textarea
                                    value={editBody}
                                    onChange={(e) => setEditBody(e.target.value)}
                                    maxLength={1500}
                                    rows={2}
                                    className="text-xs resize-none"
                                  />
                                  <div className="flex justify-end gap-2">
                                    <Button
                                      type="button"
                                      size="sm"
                                      variant="outline"
                                      onClick={() => setEditingId(null)}
                                      disabled={savingEdit}
                                      className="h-7 text-xs"
                                    >
                                      Cancel
                                    </Button>
                                    <Button
                                      type="button"
                                      size="sm"
                                      onClick={() => void handleSaveEdit(r.id)}
                                      disabled={savingEdit || !editBody.trim()}
                                      className="h-7 text-xs"
                                    >
                                      {savingEdit ? 'Saving…' : 'Save'}
                                    </Button>
                                  </div>
                                </div>
                              ) : (
                                <p className="mt-1.5 text-xs sm:text-sm leading-relaxed text-foreground whitespace-pre-wrap break-words">
                                  {r.body}
                                </p>
                              )}
                              {renderCommentActions(r, false)}
                            </div>
                          ))}
                        </>
                      )}
                    </div>
                  )}
                </article>
              );
            })}

            {commentsData?.has_more && (
              <div className="pt-2 text-center">
                <Button
                  type="button"
                  size="sm"
                  variant="outline"
                  onClick={() => setLimit((prev) => prev + 25)}
                  className="text-xs font-bold"
                >
                  Load earlier messages
                </Button>
              </div>
            )}
          </>
        )}
      </div>

      {/* ================================================================ */}
      {/* AREA C: Fixed Bottom Composer (Mobile Keyboard-Safe)             */}
      {/* ================================================================ */}
      <footer className="shrink-0 border-t bg-card/95 backdrop-blur px-3 pt-2.5 pb-[max(0.65rem,env(safe-area-inset-bottom))] sm:px-5 sm:py-3">
        {user ? (
          <form onSubmit={handleSubmitMessage} className="space-y-2">
            {replyTarget && (
              <div className="flex items-center justify-between gap-2 rounded-lg bg-primary/10 px-2.5 py-1.5 text-xs">
                <div className="flex items-center gap-1.5 min-w-0 text-primary font-semibold">
                  <CornerDownRight className="size-3.5 shrink-0" />
                  <span className="truncate">
                    Replying to {replyTarget.author_display_name}
                  </span>
                </div>
                <button
                  type="button"
                  onClick={() => setReplyTarget(null)}
                  aria-label="Cancel reply"
                  className="rounded p-0.5 text-muted-foreground hover:bg-background hover:text-foreground"
                >
                  <X className="size-3.5" />
                </button>
              </div>
            )}

            {composerError && (
              <div
                role="alert"
                className="flex items-center gap-1.5 rounded-lg border border-destructive/30 bg-destructive/10 px-2.5 py-1.5 text-xs text-destructive"
              >
                <AlertCircle className="size-3.5 shrink-0" />
                <span>{composerError}</span>
              </div>
            )}

            <div className="flex items-end gap-2">
              <div className="relative flex-1">
                <Textarea
                  ref={composerRef}
                  aria-label={replyTarget ? `Reply to ${replyTarget.author_display_name}` : 'Write a message'}
                  value={composerBody}
                  onChange={(e) => {
                    setComposerBody(e.target.value);
                    if (composerError) setComposerError('');
                  }}
                  maxLength={1500}
                  rows={2}
                  placeholder={
                    replyTarget
                      ? `Write your reply to ${replyTarget.author_display_name}…`
                      : `Ask a question or leave a comment on ${ctx.title}…`
                  }
                  className="min-h-[46px] max-h-32 resize-none pr-12 text-sm"
                />
                <span className="pointer-events-none absolute right-2 bottom-1.5 text-[10px] text-muted-foreground">
                  {composerBody.trim().length}/1500
                </span>
              </div>

              <Button
                type="submit"
                disabled={posting || !composerBody.trim()}
                className="h-11 shrink-0 rounded-xl px-4 font-bold"
              >
                <Send className="size-4 sm:mr-1.5" />
                <span className="hidden sm:inline">{posting ? 'Sending…' : 'Send'}</span>
              </Button>
            </div>
          </form>
        ) : (
          <div className="flex flex-wrap items-center justify-between gap-2 py-0.5">
            <p className="text-xs text-muted-foreground">
              Sign in to ask questions, reply, or appreciate the seller with Zitro Coins.
            </p>
            <Button asChild size="sm" className="h-9 rounded-xl font-bold shrink-0">
              <Link to="/auth" search={{ redirect: ctx.conversation_path }}>
                Sign in to participate
              </Link>
            </Button>
          </div>
        )}
      </footer>

      {/* Unified Coin Gift Modal (comment or direct seller listing) */}
      <CoinGiftModal
        open={!!giftTarget}
        onOpenChange={(open) => {
          if (!open) setGiftTarget(null);
        }}
        giftTarget={giftTarget}
        listingTitle={ctx.title}
      />

      {/* Delete Confirmation Modal */}
      <Dialog open={!!deletingTarget} onOpenChange={(o) => !o && setDeletingTarget(null)}>
        <DialogContent className="sm:max-w-sm rounded-2xl">
          <DialogHeader>
            <DialogTitle className="text-base font-extrabold">Delete Comment?</DialogTitle>
            <DialogDescription className="text-xs">
              This removes your comment from public view while keeping any existing reply context intact.
            </DialogDescription>
          </DialogHeader>
          <DialogFooter className="gap-2 sm:gap-2">
            <Button variant="outline" onClick={() => setDeletingTarget(null)} disabled={deletingBusy}>
              Cancel
            </Button>
            <Button variant="destructive" onClick={() => void handleConfirmDelete()} disabled={deletingBusy}>
              {deletingBusy ? 'Removing…' : 'Delete Comment'}
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>

      {/* Report Comment Modal */}
      <Dialog open={!!reportingTarget} onOpenChange={(o) => !o && setReportingTarget(null)}>
        <DialogContent className="sm:max-w-md rounded-2xl">
          <DialogHeader>
            <DialogTitle className="text-base font-extrabold">Report Comment</DialogTitle>
            <DialogDescription className="text-xs">
              Help keep Zitro Market helpful and safe. Reports are reviewed by our moderation team.
            </DialogDescription>
          </DialogHeader>
          <div className="space-y-3">
            <div>
              <Label htmlFor="report-reason" className="text-xs font-bold">
                Reason
              </Label>
              <select
                id="report-reason"
                value={reportReason}
                onChange={(e) => setReportReason(e.target.value as CommentReportReason)}
                className="mt-1 h-9 w-full rounded-md border bg-background px-3 text-xs font-semibold"
              >
                <option value="spam">Spam or repetitive advertising</option>
                <option value="scam">Scam or deceptive claim</option>
                <option value="harassment">Harassment or abusive language</option>
                <option value="misleading">Misleading product/service info</option>
                <option value="inappropriate">Inappropriate content</option>
                <option value="other">Other concern</option>
              </select>
            </div>
            <div>
              <Label htmlFor="report-details" className="text-xs font-bold">
                Additional Details (Optional)
              </Label>
              <Textarea
                id="report-details"
                rows={2}
                maxLength={600}
                value={reportDetails}
                onChange={(e) => setReportDetails(e.target.value)}
                placeholder="Tell us what needs attention…"
                className="mt-1 text-xs resize-none"
              />
            </div>
          </div>
          <DialogFooter className="gap-2 sm:gap-2">
            <Button variant="outline" onClick={() => setReportingTarget(null)} disabled={reportingBusy}>
              Cancel
            </Button>
            <Button onClick={() => void handleSubmitReport()} disabled={reportingBusy}>
              {reportingBusy ? 'Submitting…' : 'Submit Report'}
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  );
}
