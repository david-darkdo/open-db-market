import { useEffect, useState } from 'react';
import { Link } from '@tanstack/react-router';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import {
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
  Trash2,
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
import { CoinGiftModal } from '@/components/CoinGiftModal';
import { useAuth } from '@/lib/auth';
import { publicMediaUrl } from '@/lib/format';
import { formatRelativeActivityTime } from '@/lib/notifications';
import {
  createListingComment,
  deleteListingComment,
  editListingComment,
  fetchListingComments,
  reportListingComment,
  type CommentReportReason,
  type ListingCommentItem,
  type ListingCommentReply,
  type SocialEntityType,
} from '@/lib/social';

export function ListingCommentsSection({
  entityType,
  entityId,
  listingTitle,
  redirectPath,
}: {
  entityType: SocialEntityType;
  entityId: string;
  listingTitle: string;
  redirectPath: string;
}) {
  const { user } = useAuth();
  const qc = useQueryClient();

  const [limit, setLimit] = useState(12);
  const [expanded, setExpanded] = useState(false);
  const [composerOpen, setComposerOpen] = useState(false);
  const [newCommentBody, setNewCommentBody] = useState('');
  const [postingComment, setPostingComment] = useState(false);

  // Reply state (strictly 1 level under top-level comments)
  const [replyingToId, setReplyingToId] = useState<string | null>(null);
  const [replyBody, setReplyBody] = useState('');
  const [postingReply, setPostingReply] = useState(false);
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

  // Coin gifting modal state
  const [giftTarget, setGiftTarget] = useState<ListingCommentReply | null>(null);

  // Deep link highlight (?comment=<id>)
  const [highlightedCommentId, setHighlightedCommentId] = useState<string | null>(null);

  const { data, isLoading } = useQuery({
    queryKey: ['listing-comments', entityType, entityId, limit, user?.id ?? 'anon'],
    queryFn: () =>
      fetchListingComments({
        entityType,
        entityId,
        limit,
        offset: 0,
      }),
  });

  const comments = data?.comments ?? [];
  const totalCount = data?.total_count ?? 0;

  useEffect(() => {
    if (typeof window === 'undefined') return;
    const params = new URLSearchParams(window.location.search);
    const targetId = params.get('comment');
    if (!targetId) return;

    setHighlightedCommentId(targetId);
    setExpanded(true);

    // If deep-linked comment is a reply inside a parent, auto-open that parent thread
    const matchingParent = comments.find(
      (c) => c.id === targetId || c.replies.some((r) => r.id === targetId)
    );
    if (matchingParent) {
      setOpenThreads((prev) => ({ ...prev, [matchingParent.id]: true }));
    }

    const timer = window.setTimeout(() => {
      const el = document.getElementById(`comment-${targetId}`);
      if (el) {
        el.scrollIntoView({ behavior: 'smooth', block: 'center' });
      }
    }, 180);

    return () => window.clearTimeout(timer);
  }, [comments.length, entityId]);

  const invalidateComments = async () => {
    await qc.invalidateQueries({ queryKey: ['listing-comments', entityType, entityId] });
  };

  const handlePostComment = async (e: React.FormEvent) => {
    e.preventDefault();
    const clean = newCommentBody.trim();
    if (!clean) return;
    setPostingComment(true);
    try {
      await createListingComment({
        entityType,
        entityId,
        body: clean,
      });
      setNewCommentBody('');
      setComposerOpen(false);
      setExpanded(true);
      toast.success('Comment posted');
      await invalidateComments();
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Failed to post comment');
    } finally {
      setPostingComment(false);
    }
  };

  const handlePostReply = async (parentId: string) => {
    const clean = replyBody.trim();
    if (!clean) return;
    setPostingReply(true);
    try {
      await createListingComment({
        entityType,
        entityId,
        body: clean,
        parentCommentId: parentId,
      });
      setReplyBody('');
      setReplyingToId(null);
      setOpenThreads((prev) => ({ ...prev, [parentId]: true }));
      toast.success('Reply posted');
      await invalidateComments();
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Failed to post reply');
    } finally {
      setPostingReply(false);
    }
  };

  const handleSaveEdit = async (commentId: string) => {
    const clean = editBody.trim();
    if (!clean) return;
    setSavingEdit(true);
    try {
      await editListingComment(commentId, clean);
      setEditingId(null);
      setEditBody('');
      toast.success('Comment updated');
      await invalidateComments();
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Failed to update comment');
    } finally {
      setSavingEdit(false);
    }
  };

  const handleConfirmDelete = async () => {
    if (!deletingTarget) return;
    setDeletingBusy(true);
    try {
      await deleteListingComment(deletingTarget.id);
      setDeletingTarget(null);
      toast.success('Comment removed');
      await invalidateComments();
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Failed to remove comment');
    } finally {
      setDeletingBusy(false);
    }
  };

  const handleSubmitReport = async () => {
    if (!reportingTarget) return;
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

  // Show compact preview (up to 2 threads) unless expanded or <= 2 total threads
  const visibleComments: ListingCommentItem[] =
    expanded || comments.length <= 2 ? comments : comments.slice(0, 2);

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

  const renderCommentActions = (
    item: ListingCommentReply,
    isTopLevel: boolean
  ) => {
    if (item.is_tombstone) return null;

    return (
      <div className="mt-2 flex flex-wrap items-center gap-1.5">
        {isTopLevel && (
          <button
            type="button"
            onClick={() => {
              if (!user) {
                toast.info('Sign in to reply to this comment.');
                return;
              }
              setReplyingToId(replyingToId === item.id ? null : item.id);
              setReplyBody('');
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
                return;
              }
              setGiftTarget(item);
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

  return (
    <section
      id="listing-discussion"
      aria-label="Product and service discussion"
      className="mt-8 rounded-2xl border bg-card/80 p-4 sm:p-5 shadow-2xs"
    >
      {/* Compact Header Bar */}
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="flex items-center gap-2">
          <span className="grid size-8 place-items-center rounded-xl bg-primary/10 text-primary">
            <MessageSquare className="size-4" />
          </span>
          <div>
            <div className="flex items-center gap-2">
              <h2 className="font-display text-base font-extrabold text-foreground">
                Comments &amp; Questions
              </h2>
              <span className="rounded-full bg-secondary px-2 py-0.5 text-[11px] font-bold text-foreground">
                {totalCount}
              </span>
            </div>
            <p className="text-[11px] text-muted-foreground">
              Ask questions, reply in threads, or appreciate helpful feedback with Zitro Coins.
            </p>
          </div>
        </div>

        <div className="flex items-center gap-2">
          {user ? (
            <Button
              type="button"
              size="sm"
              variant={composerOpen ? 'outline' : 'default'}
              onClick={() => {
                setComposerOpen((v) => !v);
                setExpanded(true);
              }}
              className="h-8 text-xs font-bold"
            >
              {composerOpen ? 'Close' : 'Add Comment'}
            </Button>
          ) : (
            <Button asChild size="sm" variant="outline" className="h-8 text-xs font-bold">
              <Link to="/auth" search={{ redirect: redirectPath }}>
                Sign in to comment
              </Link>
            </Button>
          )}
        </div>
      </div>

      {/* Inline Top-Level Composer */}
      {user && composerOpen && (
        <form onSubmit={handlePostComment} className="mt-4 rounded-xl border bg-background p-3 space-y-2.5">
          <Label htmlFor="new-listing-comment" className="text-xs font-bold">
            Ask a question or leave a comment
          </Label>
          <Textarea
            id="new-listing-comment"
            value={newCommentBody}
            onChange={(e) => setNewCommentBody(e.target.value)}
            maxLength={1500}
            rows={3}
            placeholder={`Write something helpful or ask about ${listingTitle}…`}
            className="resize-none text-sm"
          />
          <div className="flex items-center justify-between gap-2">
            <span className="text-[11px] text-muted-foreground">
              {newCommentBody.trim().length}/1500
            </span>
            <Button type="submit" size="sm" disabled={postingComment || !newCommentBody.trim()}>
              <Send className="size-3.5 mr-1.5" />
              {postingComment ? 'Posting…' : 'Post Comment'}
            </Button>
          </div>
        </form>
      )}

      {/* Comments Stream */}
      <div className="mt-4 space-y-3">
        {isLoading ? (
          <div className="space-y-2.5">
            <div className="h-16 animate-pulse rounded-xl bg-secondary/50" />
            <div className="h-16 animate-pulse rounded-xl bg-secondary/40" />
          </div>
        ) : comments.length === 0 ? (
          <div className="rounded-xl border border-dashed py-6 px-4 text-center">
            <p className="text-xs font-semibold text-foreground">No comments yet</p>
            <p className="mt-1 text-[11px] text-muted-foreground">
              Be the first to ask a question or start a conversation about this {entityType}.
            </p>
          </div>
        ) : (
          <>
            {visibleComments.map((c) => {
              const repliesOpen =
                openThreads[c.id] ??
                (c.replies.length > 0 && (c.replies.length <= 2 || c.replies.some((r) => r.id === highlightedCommentId)));

              return (
                <div
                  key={c.id}
                  id={`comment-${c.id}`}
                  className={`rounded-xl border bg-background/80 p-3.5 transition ${
                    highlightedCommentId === c.id ? 'ring-2 ring-amber-500 border-amber-500/50' : ''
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

                  {/* Inline 1-level Reply Form */}
                  {replyingToId === c.id && (
                    <div className="mt-3 ml-4 border-l-2 border-primary/30 pl-3 space-y-2">
                      <Textarea
                        value={replyBody}
                        onChange={(e) => setReplyBody(e.target.value)}
                        maxLength={1500}
                        rows={2}
                        placeholder={`Reply to ${c.author_display_name}…`}
                        className="text-xs resize-none"
                      />
                      <div className="flex justify-end gap-2">
                        <Button
                          type="button"
                          size="sm"
                          variant="ghost"
                          onClick={() => setReplyingToId(null)}
                          disabled={postingReply}
                          className="h-7 text-xs"
                        >
                          Cancel
                        </Button>
                        <Button
                          type="button"
                          size="sm"
                          onClick={() => void handlePostReply(c.id)}
                          disabled={postingReply || !replyBody.trim()}
                          className="h-7 text-xs"
                        >
                          {postingReply ? 'Sending…' : 'Reply'}
                        </Button>
                      </div>
                    </div>
                  )}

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
                          {c.replies.length > 2 && (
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
                              className={`rounded-lg bg-secondary/35 p-2.5 transition ${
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
                                <p className="mt-1.5 text-xs leading-relaxed text-foreground whitespace-pre-wrap break-words">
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
                </div>
              );
            })}

            {/* Compact Expand / Collapse / Load More Footer */}
            <div className="flex flex-wrap items-center justify-between gap-2 pt-1">
              {!expanded && comments.length > 2 ? (
                <Button
                  type="button"
                  size="sm"
                  variant="ghost"
                  onClick={() => setExpanded(true)}
                  className="text-xs font-bold text-primary"
                >
                  View all {comments.length}{data?.has_more ? '+' : ''} comments
                </Button>
              ) : expanded && comments.length > 2 ? (
                <Button
                  type="button"
                  size="sm"
                  variant="ghost"
                  onClick={() => setExpanded(false)}
                  className="text-xs text-muted-foreground"
                >
                  Show fewer comments
                </Button>
              ) : (
                <span />
              )}

              {expanded && data?.has_more && (
                <Button
                  type="button"
                  size="sm"
                  variant="outline"
                  onClick={() => setLimit((prev) => prev + 15)}
                  className="text-xs"
                >
                  Load more comments
                </Button>
              )}
            </div>
          </>
        )}
      </div>

      {/* Coin Gift Modal */}
      <CoinGiftModal
        open={!!giftTarget}
        onOpenChange={(open) => {
          if (!open) setGiftTarget(null);
        }}
        targetComment={giftTarget}
        listingTitle={listingTitle}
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
    </section>
  );
}
