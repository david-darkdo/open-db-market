import { createFileRoute, Link } from '@tanstack/react-router';
import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import {
  AlertTriangle,
  BellOff,
  Coins,
  ExternalLink,
  EyeOff,
  Flag,
  Gift,
  History,
  MessageSquare,
  RefreshCw,
  RotateCcw,
  Search,
  ShieldCheck,
  Trash2,
  X,
} from 'lucide-react';
import { toast } from 'sonner';
import { AdminHeader } from '@/components/AdminUI';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { pageHead } from '@/lib/seo';
import {
  adminFetchSocialModerationOverview,
  adminModerateComment,
  adminResolveCommentReport,
  adminReverseCoinGift,
} from '@/lib/social';

export const Route = createFileRoute('/admin/moderation')({
  head: () =>
    pageHead(
      'Social Moderation & Gift Governance',
      'Inspect reported comments, moderate threads, review coin gift patterns, and monitor notification delivery.',
      { noindex: true }
    ),
  component: AdminModerationPage,
});

function AdminModerationPage() {
function splitActionLink(url?: string | null): { to: string; search?: Record<string, string> } {
  const safe = url || '/activity';
  const [to, queryString] = safe.split('?');
  if (!queryString) return { to };
  const params = new URLSearchParams(queryString);
  const search: Record<string, string> = {};
  params.forEach((v, k) => {
    search[k] = v;
  });
  return { to, search };
}

  const [activeTab, setActiveTab] = useState<'reports' | 'comments' | 'gifts' | 'notifications' | 'audit'>('reports');
  const [search, setSearch] = useState('');
  const [giftContextFilter, setGiftContextFilter] = useState<'all' | 'seller_listing' | 'comment'>('all');

  // Modal state for moderation / reversal
  const [modalAction, setModalAction] = useState<{
    kind: 'comment' | 'report' | 'gift';
    id: string;
    action: string;
    title: string;
    subtitle: string;
  } | null>(null);
  const [reasonInput, setReasonInput] = useState('');
  const [busy, setBusy] = useState(false);

  const { data, isLoading, isFetching, refetch } = useQuery({
    queryKey: ['admin-social-moderation', search],
    queryFn: () =>
      adminFetchSocialModerationOverview({
        search: search.trim() || undefined,
        limit: 60,
        offset: 0,
      }),
  });

  const handleConfirmModal = async () => {
    if (!modalAction) return;
    if (reasonInput.trim().length < 3) {
      toast.error('Please enter a clear audit reason (minimum 3 characters).');
      return;
    }
    if (modalAction.kind === 'gift' && reasonInput.trim().length < 5) {
      toast.error('Gift reversal requires a clear reason (at least 5 characters).');
      return;
    }

    setBusy(true);
    try {
      if (modalAction.kind === 'comment') {
        await adminModerateComment(
          modalAction.id,
          modalAction.action as 'hide' | 'remove' | 'restore',
          reasonInput.trim()
        );
        toast.success(`Comment ${modalAction.action} action completed.`);
      } else if (modalAction.kind === 'report') {
        await adminResolveCommentReport(
          modalAction.id,
          modalAction.action as 'dismiss' | 'remove_comment',
          reasonInput.trim()
        );
        toast.success('Comment report resolved.');
      } else if (modalAction.kind === 'gift') {
        await adminReverseCoinGift(modalAction.id, reasonInput.trim());
        toast.success('Coin gift reversed via compensating ledger transactions.');
      }

      setModalAction(null);
      setReasonInput('');
      await refetch();
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'Action failed');
    } finally {
      setBusy(false);
    }
  };

  const summary = data?.summary;
  const reports = data?.reports ?? [];
  const comments = data?.comments ?? [];
  const gifts = data?.gifts ?? [];
  const notifLogs = data?.notification_logs ?? [];
  const auditLogs = data?.audit_logs ?? [];

  return (
    <main className="space-y-6 pb-16">
      <div className="flex flex-wrap items-center justify-between gap-4">
        <AdminHeader
          title="Social Moderation & Coin Gift Safety"
          description="Inspect reported comments, moderate listing threads, audit peer coin gifts, and check notification delivery logs."
        />
        <div className="flex flex-wrap items-center gap-2">
          <div className="relative">
            <Search className="size-3.5 absolute left-3 top-1/2 -translate-y-1/2 text-muted-foreground" />
            <Input
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              placeholder="Search user, comment, gift…"
              className="h-9 pl-8 w-56 text-xs"
            />
          </div>
          <Button type="button" variant="outline" size="sm" onClick={() => void refetch()} disabled={isFetching}>
            <RefreshCw className={`size-3.5 mr-1.5 ${isFetching ? 'animate-spin' : ''}`} />
            Refresh
          </Button>
        </div>
      </div>

      {/* KPI Row */}
      {summary && (
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
          <div className="rounded-2xl border bg-card p-4 shadow-2xs">
            <span className="text-[11px] font-bold uppercase text-muted-foreground">Open Reports</span>
            <p className={`mt-2 font-display text-2xl font-black ${summary.open_reports > 0 ? 'text-destructive' : 'text-foreground'}`}>
              {summary.open_reports.toLocaleString()}
            </p>
            <p className="mt-1 text-xs text-muted-foreground">Awaiting moderation review</p>
          </div>
          <div className="rounded-2xl border bg-card p-4 shadow-2xs">
            <span className="text-[11px] font-bold uppercase text-muted-foreground">Published Comments</span>
            <p className="mt-2 font-display text-2xl font-black text-foreground">
              {summary.published_comments.toLocaleString()}
            </p>
            <p className="mt-1 text-xs text-muted-foreground">
              {summary.removed_or_hidden_comments} hidden / removed
            </p>
          </div>
          <div className="rounded-2xl border bg-card p-4 shadow-2xs">
            <span className="text-[11px] font-bold uppercase text-muted-foreground">Completed Coin Gifts</span>
            <p className="mt-2 font-display text-2xl font-black text-amber-500">
              {summary.total_gifts_coins.toLocaleString()} Coins
            </p>
            <p className="mt-1 text-xs text-muted-foreground">
              {summary.total_gifts_count} total ({summary.seller_gifts_count ?? 0} seller · {summary.comment_gifts_count ?? 0} comment · {summary.flagged_or_reversed_gifts} reversed)
            </p>
          </div>
          <div className="rounded-2xl border bg-card p-4 shadow-2xs">
            <span className="text-[11px] font-bold uppercase text-muted-foreground">Notification Failures</span>
            <p className="mt-2 font-display text-2xl font-black text-foreground">
              {summary.notification_failures_or_skips.toLocaleString()}
            </p>
            <p className="mt-1 text-xs text-muted-foreground">Dispatch errors logged</p>
          </div>
        </div>
      )}

      {/* Navigation Tabs */}
      <div className="flex flex-wrap gap-1.5 border-b pb-3">
        {[
          { id: 'reports', label: `Reported Comments (${reports.length})`, icon: Flag },
          { id: 'comments', label: `All Comments (${comments.length})`, icon: MessageSquare },
          { id: 'gifts', label: `Coin Gifts (${gifts.length})`, icon: Gift },
          { id: 'notifications', label: `Notification Logs (${notifLogs.length})`, icon: BellOff },
          { id: 'audit', label: `Audit Trail (${auditLogs.length})`, icon: History },
        ].map((t) => {
          const Icon = t.icon;
          const active = activeTab === t.id;
          return (
            <button
              key={t.id}
              type="button"
              onClick={() => setActiveTab(t.id as any)}
              className={`inline-flex items-center gap-1.5 rounded-xl px-3.5 py-2 text-xs font-bold transition ${
                active
                  ? 'bg-primary text-primary-foreground shadow-xs'
                  : 'bg-secondary/60 text-muted-foreground hover:bg-secondary hover:text-foreground'
              }`}
            >
              <Icon className="size-3.5" />
              <span>{t.label}</span>
            </button>
          );
        })}
      </div>

      {isLoading ? (
        <div className="rounded-2xl border bg-card p-10 text-center text-sm text-muted-foreground">
          Loading moderation queue…
        </div>
      ) : (
        <>
          {activeTab === 'reports' && (
            <div className="rounded-2xl border bg-card p-5 space-y-4">
              <h2 className="font-display text-lg font-extrabold">Reported Comments Queue</h2>
              {reports.length === 0 ? (
                <div className="rounded-xl border border-dashed py-10 text-center text-xs text-muted-foreground">
                  No reported comments to review.
                </div>
              ) : (
                <div className="space-y-3">
                  {reports.map((r) => (
                    <div key={r.id} className="rounded-xl border bg-background/60 p-4 space-y-2.5">
                      <div className="flex flex-wrap items-center justify-between gap-2">
                        <div className="flex flex-wrap items-center gap-2 text-xs">
                          <span
                            className={`rounded-full px-2 py-0.5 text-[10px] font-bold uppercase ${
                              r.status === 'open'
                                ? 'bg-destructive/15 text-destructive'
                                : 'bg-secondary text-muted-foreground'
                            }`}
                          >
                            {r.status.replace('_', ' ')}
                          </span>
                          <span className="rounded-full bg-amber-500/15 px-2 py-0.5 text-[10px] font-bold uppercase text-amber-600">
                            {r.reason_category}
                          </span>
                          <span className="text-muted-foreground">
                            Reported by <strong className="text-foreground">{r.reporter_name}</strong> ·{' '}
                            {new Date(r.created_at).toLocaleString()}
                          </span>
                        </div>
                        <Link
                          {...(splitActionLink(r.listing_path) as any)}
                          className="inline-flex items-center gap-1 text-xs font-semibold text-primary hover:underline"
                        >
                          <span>{r.listing_title}</span>
                          <ExternalLink className="size-3" />
                        </Link>
                      </div>

                      <div className="rounded-lg bg-secondary/40 p-3 text-xs space-y-1">
                        <p className="font-bold text-foreground">
                          Comment by {r.author_name} ({r.comment_status}):
                        </p>
                        <p className="text-foreground">&ldquo;{r.comment_body}&rdquo;</p>
                        {r.details && (
                          <p className="text-muted-foreground pt-1">Reporter note: {r.details}</p>
                        )}
                      </div>

                      {r.status === 'open' && (
                        <div className="flex flex-wrap justify-end gap-2">
                          <Button
                            size="sm"
                            variant="outline"
                            onClick={() => {
                              setModalAction({
                                kind: 'report',
                                id: r.id,
                                action: 'dismiss',
                                title: 'Dismiss Comment Report',
                                subtitle: `Author: ${r.author_name}`,
                              });
                              setReasonInput('Reviewed and found compliant');
                            }}
                          >
                            Dismiss Report
                          </Button>
                          <Button
                            size="sm"
                            variant="destructive"
                            onClick={() => {
                              setModalAction({
                                kind: 'report',
                                id: r.id,
                                action: 'remove_comment',
                                title: 'Remove Reported Comment',
                                subtitle: `Author: ${r.author_name}`,
                              });
                              setReasonInput('Violated community guidelines');
                            }}
                          >
                            <Trash2 className="size-3.5 mr-1" />
                            Remove Comment
                          </Button>
                        </div>
                      )}
                    </div>
                  ))}
                </div>
              )}
            </div>
          )}

          {activeTab === 'comments' && (
            <div className="rounded-2xl border bg-card p-5 space-y-4">
              <h2 className="font-display text-lg font-extrabold">Recent Comments &amp; Replies</h2>
              {comments.length === 0 ? (
                <div className="rounded-xl border border-dashed py-10 text-center text-xs text-muted-foreground">
                  No comments match your filter.
                </div>
              ) : (
                <div className="overflow-x-auto">
                  <table className="w-full text-left text-xs">
                    <thead>
                      <tr className="border-b text-[11px] font-bold uppercase tracking-wider text-muted-foreground">
                        <th className="pb-3 pr-3">Author &amp; Listing</th>
                        <th className="pb-3 px-3">Comment</th>
                        <th className="pb-3 px-3">Engagement</th>
                        <th className="pb-3 px-3">Status</th>
                        <th className="pb-3 pl-3 text-right">Moderation</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y">
                      {comments.map((c) => (
                        <tr key={c.id} className="hover:bg-secondary/20">
                          <td className="py-3 pr-3">
                            <div className="font-bold text-foreground">{c.author_name}</div>
                            <Link {...(splitActionLink(c.listing_path) as any)} className="text-[11px] text-primary hover:underline">
                              {c.listing_title} ({c.entity_type})
                            </Link>
                          </td>
                          <td className="py-3 px-3 max-w-md">
                            <p className="line-clamp-2 text-foreground">{c.body}</p>
                            {c.parent_comment_id && (
                              <span className="text-[10px] text-muted-foreground">Reply in thread</span>
                            )}
                          </td>
                          <td className="py-3 px-3 text-[11px] whitespace-nowrap">
                            <div>{c.replies_count} replies</div>
                            {c.gift_coins_total > 0 && (
                              <div className="font-mono font-bold text-amber-500">
                                {c.gift_coins_total} Coins ({c.gift_count})
                              </div>
                            )}
                          </td>
                          <td className="py-3 px-3">
                            <span
                              className={`inline-flex rounded-full px-2 py-0.5 text-[10px] font-bold uppercase ${
                                c.status === 'published'
                                  ? 'bg-emerald-500/15 text-emerald-600'
                                  : 'bg-destructive/15 text-destructive'
                              }`}
                            >
                              {c.status.replace(/_/g, ' ')}
                            </span>
                          </td>
                          <td className="py-3 pl-3 text-right space-x-1.5 whitespace-nowrap">
                            {c.status === 'published' ? (
                              <>
                                <Button
                                  size="sm"
                                  variant="outline"
                                  onClick={() => {
                                    setModalAction({
                                      kind: 'comment',
                                      id: c.id,
                                      action: 'hide',
                                      title: 'Hide Comment',
                                      subtitle: `Author: ${c.author_name}`,
                                    });
                                    setReasonInput('');
                                  }}
                                >
                                  <EyeOff className="size-3.5 mr-1" />
                                  Hide
                                </Button>
                                <Button
                                  size="sm"
                                  variant="destructive"
                                  onClick={() => {
                                    setModalAction({
                                      kind: 'comment',
                                      id: c.id,
                                      action: 'remove',
                                      title: 'Remove Comment',
                                      subtitle: `Author: ${c.author_name}`,
                                    });
                                    setReasonInput('');
                                  }}
                                >
                                  Remove
                                </Button>
                              </>
                            ) : (
                              <Button
                                size="sm"
                                variant="outline"
                                onClick={() => {
                                  setModalAction({
                                    kind: 'comment',
                                    id: c.id,
                                    action: 'restore',
                                    title: 'Restore Comment',
                                    subtitle: `Author: ${c.author_name}`,
                                  });
                                  setReasonInput('Restored after moderation review');
                                }}
                              >
                                <ShieldCheck className="size-3.5 mr-1" />
                                Restore
                              </Button>
                            )}
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
            </div>
          )}

          {activeTab === 'gifts' && (() => {
            const visibleGifts = gifts.filter((g) => {
              if (giftContextFilter === 'seller_listing') return g.gift_context === 'seller_listing';
              if (giftContextFilter === 'comment') return g.gift_context !== 'seller_listing';
              return true;
            });
            return (
            <div className="rounded-2xl border bg-card p-5 space-y-4">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <h2 className="font-display text-lg font-extrabold">Coin Gifts &amp; Transfer Abuse Watch</h2>
                <div className="flex flex-wrap items-center gap-1.5">
                  {[
                    { id: 'all', label: `All (${gifts.length})` },
                    { id: 'seller_listing', label: `Seller Gifts (${gifts.filter((g) => g.gift_context === 'seller_listing').length})` },
                    { id: 'comment', label: `Comment Gifts (${gifts.filter((g) => g.gift_context !== 'seller_listing').length})` },
                  ].map((opt) => (
                    <Button
                      key={opt.id}
                      type="button"
                      size="sm"
                      variant={giftContextFilter === opt.id ? 'default' : 'outline'}
                      onClick={() => setGiftContextFilter(opt.id as 'all' | 'seller_listing' | 'comment')}
                      className="h-7 text-[11px] font-bold"
                    >
                      {opt.label}
                    </Button>
                  ))}
                </div>
              </div>
              {visibleGifts.length === 0 ? (
                <div className="rounded-xl border border-dashed py-10 text-center text-xs text-muted-foreground">
                  No matching coin gifts have been recorded yet.
                </div>
              ) : (
                <div className="overflow-x-auto">
                  <table className="w-full text-left text-xs">
                    <thead>
                      <tr className="border-b text-[11px] font-bold uppercase tracking-wider text-muted-foreground">
                        <th className="pb-3 pr-3">Date</th>
                        <th className="pb-3 px-3">Type</th>
                        <th className="pb-3 px-3">Sender &rarr; Recipient</th>
                        <th className="pb-3 px-3">Listing Context</th>
                        <th className="pb-3 px-3">Amount</th>
                        <th className="pb-3 px-3">24h Frequency</th>
                        <th className="pb-3 px-3">Status</th>
                        <th className="pb-3 pl-3 text-right">Action</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y">
                      {visibleGifts.map((g) => {
                        const isSellerGift = g.gift_context === 'seller_listing';
                        return (
                        <tr key={g.id} className="hover:bg-secondary/20">
                          <td className="py-3 pr-3 text-muted-foreground whitespace-nowrap">
                            {new Date(g.created_at).toLocaleString()}
                          </td>
                          <td className="py-3 px-3 whitespace-nowrap">
                            <span
                              className={`inline-flex rounded-full px-2 py-0.5 text-[10px] font-bold uppercase ${
                                isSellerGift
                                  ? 'bg-amber-500/15 text-amber-600 dark:text-amber-400'
                                  : 'bg-primary/15 text-primary'
                              }`}
                            >
                              {isSellerGift ? 'Seller Gift' : 'Comment Gift'}
                            </span>
                          </td>
                          <td className="py-3 px-3">
                            <span className="font-bold text-foreground">{g.sender_name}</span>{' '}
                            <span className="text-muted-foreground">&rarr;</span>{' '}
                            <span className="font-bold text-foreground">{g.recipient_name}</span>
                            {g.note && <div className="text-[11px] italic text-muted-foreground">&ldquo;{g.note}&rdquo;</div>}
                          </td>
                          <td className="py-3 px-3 text-muted-foreground">
                            {g.conversation_path ? (
                              <Link
                                {...(splitActionLink(g.conversation_path) as any)}
                                className="inline-flex items-center gap-1 text-primary hover:underline"
                              >
                                <span>{g.listing_title}</span>
                                <ExternalLink className="size-3" />
                              </Link>
                            ) : (
                              g.listing_title
                            )}
                          </td>
                          <td className="py-3 px-3 font-mono font-extrabold text-amber-500">
                            {g.coin_amount.toLocaleString()}
                          </td>
                          <td className="py-3 px-3">
                            {g.pair_24h_count >= 5 ? (
                              <span className="inline-flex items-center gap-1 rounded-full bg-amber-500/15 px-2 py-0.5 text-[10px] font-bold text-amber-600">
                                <AlertTriangle className="size-3" />
                                {g.pair_24h_count} in 24h
                              </span>
                            ) : (
                              <span className="text-muted-foreground">{g.pair_24h_count} in 24h</span>
                            )}
                          </td>
                          <td className="py-3 px-3">
                            <span
                              className={`inline-flex rounded-full px-2 py-0.5 text-[10px] font-bold uppercase ${
                                g.status === 'completed'
                                  ? 'bg-emerald-500/15 text-emerald-600'
                                  : 'bg-destructive/15 text-destructive'
                              }`}
                            >
                              {g.status}
                            </span>
                            {g.reversal_reason && (
                              <div className="text-[10px] text-destructive mt-0.5">{g.reversal_reason}</div>
                            )}
                          </td>
                          <td className="py-3 pl-3 text-right">
                            {g.status === 'completed' && (
                              <Button
                                size="sm"
                                variant="outline"
                                className="border-destructive/40 text-destructive hover:bg-destructive/10"
                                onClick={() => {
                                  setModalAction({
                                    kind: 'gift',
                                    id: g.id,
                                    action: 'reverse',
                                    title: isSellerGift ? 'Reverse Seller Coin Gift' : 'Reverse Coin Gift',
                                    subtitle: `${g.coin_amount} Coins from ${g.sender_name} to ${g.recipient_name}`,
                                  });
                                  setReasonInput('');
                                }}
                              >
                                <RotateCcw className="size-3.5 mr-1" />
                                Reverse
                              </Button>
                            )}
                          </td>
                        </tr>
                        );
                      })}
                    </tbody>
                  </table>
                </div>
              )}
            </div>
            );
          })()}

          {activeTab === 'notifications' && (
            <div className="rounded-2xl border bg-card p-5 space-y-4">
              <h2 className="font-display text-lg font-extrabold">Notification Preference Skips &amp; Failures</h2>
              {notifLogs.length === 0 ? (
                <div className="rounded-xl border border-dashed py-10 text-center text-xs text-muted-foreground">
                  No skipped or failed notification events recorded.
                </div>
              ) : (
                <div className="overflow-x-auto">
                  <table className="w-full text-left text-xs">
                    <thead>
                      <tr className="border-b text-[11px] font-bold uppercase tracking-wider text-muted-foreground">
                        <th className="pb-3 pr-3">Time</th>
                        <th className="pb-3 px-3">User</th>
                        <th className="pb-3 px-3">Type</th>
                        <th className="pb-3 px-3">Status</th>
                        <th className="pb-3 pl-3">Detail</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y">
                      {notifLogs.map((nl) => (
                        <tr key={nl.id}>
                          <td className="py-3 pr-3 text-muted-foreground whitespace-nowrap">
                            {new Date(nl.created_at).toLocaleString()}
                          </td>
                          <td className="py-3 px-3 font-semibold">{nl.user_name}</td>
                          <td className="py-3 px-3 font-mono">{nl.notification_type}</td>
                          <td className="py-3 px-3">
                            <span
                              className={`inline-flex rounded-full px-2 py-0.5 text-[10px] font-bold uppercase ${
                                nl.status === 'failed'
                                  ? 'bg-destructive/15 text-destructive'
                                  : 'bg-secondary text-muted-foreground'
                              }`}
                            >
                              {nl.status.replace(/_/g, ' ')}
                            </span>
                          </td>
                          <td className="py-3 pl-3 text-muted-foreground">{nl.reason || '—'}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
            </div>
          )}

          {activeTab === 'audit' && (
            <div className="rounded-2xl border bg-card p-5 space-y-4">
              <h2 className="font-display text-lg font-extrabold">Social Moderation Audit Log</h2>
              {auditLogs.length === 0 ? (
                <div className="rounded-xl border border-dashed py-10 text-center text-xs text-muted-foreground">
                  No moderation actions logged yet.
                </div>
              ) : (
                <div className="overflow-x-auto">
                  <table className="w-full text-left text-xs">
                    <thead>
                      <tr className="border-b text-[11px] font-bold uppercase tracking-wider text-muted-foreground">
                        <th className="pb-3 pr-3">Time</th>
                        <th className="pb-3 px-3">Action</th>
                        <th className="pb-3 px-3">Actor</th>
                        <th className="pb-3 pl-3">Reason</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y">
                      {auditLogs.map((al) => (
                        <tr key={al.id}>
                          <td className="py-3 pr-3 text-muted-foreground whitespace-nowrap">
                            {new Date(al.created_at).toLocaleString()}
                          </td>
                          <td className="py-3 px-3 font-mono font-bold">{al.action}</td>
                          <td className="py-3 px-3">{al.actor_name}</td>
                          <td className="py-3 pl-3 text-muted-foreground">{al.reason}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
            </div>
          )}
        </>
      )}

      {/* Confirmation Modal */}
      {modalAction && (
        <div
          className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4"
          role="dialog"
          aria-modal="true"
          aria-label={modalAction.title}
        >
          <div className="w-full max-w-md rounded-2xl border bg-card p-6 shadow-xl space-y-4">
            <div className="flex items-start justify-between">
              <div>
                <h3 className="font-display text-lg font-extrabold text-foreground">{modalAction.title}</h3>
                <p className="text-xs text-muted-foreground">{modalAction.subtitle}</p>
              </div>
              <Button variant="ghost" size="icon" onClick={() => setModalAction(null)}>
                <X className="size-4" />
              </Button>
            </div>

            {modalAction.kind === 'gift' && (
              <div className="rounded-xl border border-destructive/30 bg-destructive/10 p-3 text-xs text-destructive">
                Reversing a coin gift creates balanced compensating ledger entries debiting the recipient&apos;s wallet and refunding the sender, without deleting historical records.
              </div>
            )}

            <div>
              <Label htmlFor="mod-reason">Audit Reason (Required)</Label>
              <Input
                id="mod-reason"
                value={reasonInput}
                onChange={(e) => setReasonInput(e.target.value)}
                placeholder="Explain action for audit log…"
              />
            </div>

            <div className="flex justify-end gap-2">
              <Button variant="outline" onClick={() => setModalAction(null)} disabled={busy}>
                Cancel
              </Button>
              <Button
                variant={modalAction.action === 'restore' || modalAction.action === 'dismiss' ? 'default' : 'destructive'}
                onClick={() => void handleConfirmModal()}
                disabled={busy}
              >
                {busy ? 'Processing…' : 'Confirm'}
              </Button>
            </div>
          </div>
        </div>
      )}
    </main>
  );
}
