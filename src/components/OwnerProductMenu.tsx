import { useState } from 'react';
import { Link } from '@tanstack/react-router';
import { Eye, MessageCircle, MoreHorizontal, MousePointerClick } from 'lucide-react';
import { useQueryClient } from '@tanstack/react-query';
import {
  DropdownMenu,
  DropdownMenuTrigger,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuSeparator,
} from '@/components/ui/dropdown-menu';
import { supabase } from '@/integrations/supabase/client';
import { parseDbError } from '@/lib/db-errors';

export interface OwnerProductMetrics {
  views: number;
  card_clicks: number;
  search_clicks?: number;
  whatsapp_inquiries: number;
}

/**
 * Owner-only product performance & management control.
 * Ownership is enforced by RLS and get_seller_analytics(); this control only renders for the owner.
 */
export function OwnerProductMenu({
  id,
  slug,
  metrics,
  periodLabel = 'Current Month',
}: {
  id: string;
  slug: string;
  metrics?: OwnerProductMetrics;
  periodLabel?: string;
}) {
  const qc = useQueryClient();
  const [error, setError] = useState('');

  const cardClicks = metrics?.card_clicks ?? 0;
  const productViews = metrics?.views ?? 0;
  const whatsappInquiries = metrics?.whatsapp_inquiries ?? 0;

  const done = () =>
    qc.invalidateQueries({
      predicate: (q) =>
        ['showroom', 'showroom-listings', 'seller-listings', 'public-feed', 'seller-analytics'].includes(
          String(q.queryKey[0])
        ),
    });

  const status = async (value: 'draft' | 'archived') => {
    setError('');
    const r = await supabase.from('listings').update({ status: value }).eq('id', id).select('id').single();
    if (r.error) setError(parseDbError(r.error).message);
    else await done();
  };

  const remove = async () => {
    if (!confirm('Delete this product permanently? This cannot be undone.')) return;
    setError('');
    const u = await supabase.from('listings').update({ status: 'draft' }).eq('id', id).select('id').single();
    if (u.error) {
      setError(parseDbError(u.error).message);
      return;
    }
    const d = await supabase.from('listings').delete().eq('id', id);
    if (d.error) setError(parseDbError(d.error).message);
    else await done();
  };

  return (
    <div className="absolute right-1.5 top-1.5 z-10">
      <DropdownMenu>
        <DropdownMenuTrigger asChild>
          <button
            type="button"
            title="Product performance and actions"
            aria-label={`Product performance and actions: ${cardClicks} card clicks`}
            className="inline-flex h-7 items-center gap-1 rounded-full border border-white/25 bg-black/75 px-2.5 text-xs font-semibold text-white shadow-sm backdrop-blur-sm transition hover:bg-black/90 focus-visible:outline-2 focus-visible:outline-ring"
          >
            <MousePointerClick className="size-3.5 text-primary-foreground/90" />
            <span>{cardClicks}</span>
            <span className="mx-0.5 h-3 w-px bg-white/25" aria-hidden="true" />
            <MoreHorizontal className="size-3.5" />
          </button>
        </DropdownMenuTrigger>
        <DropdownMenuContent align="end" className="w-60">
          <div className="px-2.5 py-2">
            <div className="flex items-center justify-between">
              <p className="text-[11px] font-bold uppercase tracking-wider text-muted-foreground">
                Product Performance
              </p>
              <span className="rounded bg-secondary px-1.5 py-0.5 text-[10px] font-semibold text-foreground">
                {periodLabel}
              </span>
            </div>
            <div className="mt-2 grid grid-cols-3 gap-1.5 rounded-lg border bg-muted/40 p-2 text-center">
              <div>
                <div className="flex items-center justify-center gap-1 text-[10px] text-muted-foreground">
                  <MousePointerClick className="size-3 text-primary" />
                  <span>Clicks</span>
                </div>
                <p className="mt-0.5 font-display text-sm font-extrabold text-foreground">{cardClicks}</p>
              </div>
              <div>
                <div className="flex items-center justify-center gap-1 text-[10px] text-muted-foreground">
                  <Eye className="size-3 text-primary" />
                  <span>Views</span>
                </div>
                <p className="mt-0.5 font-display text-sm font-extrabold text-foreground">{productViews}</p>
              </div>
              <div>
                <div className="flex items-center justify-center gap-1 text-[10px] text-muted-foreground">
                  <MessageCircle className="size-3 text-emerald-600" />
                  <span>Inquiries</span>
                </div>
                <p className="mt-0.5 font-display text-sm font-extrabold text-foreground">{whatsappInquiries}</p>
              </div>
            </div>
            <p className="mt-1.5 text-[10px] text-muted-foreground">
              Card clicks count selections across Feed, Search, Categories &amp; Showroom.
            </p>
          </div>
          <DropdownMenuSeparator />
          <DropdownMenuItem asChild>
            <Link to="/sell" search={{ listing: id }}>
              Edit
            </Link>
          </DropdownMenuItem>
          <DropdownMenuItem asChild>
            <Link to="/p/$slug" params={{ slug }}>
              View
            </Link>
          </DropdownMenuItem>
          <DropdownMenuItem asChild>
            <Link to="/sell" search={{ listing: id }}>
              Manage media
            </Link>
          </DropdownMenuItem>
          <DropdownMenuSeparator />
          <DropdownMenuItem onSelect={() => void status('draft')}>Unpublish (save as draft)</DropdownMenuItem>
          <DropdownMenuItem onSelect={() => void status('archived')}>Archive</DropdownMenuItem>
          <DropdownMenuItem className="text-destructive" onSelect={() => void remove()}>
            Delete
          </DropdownMenuItem>
        </DropdownMenuContent>
      </DropdownMenu>
      {error && (
        <p role="alert" className="mt-1 max-w-48 rounded border bg-card p-2 text-xs text-destructive shadow">
          {error}
        </p>
      )}
    </div>
  );
}
