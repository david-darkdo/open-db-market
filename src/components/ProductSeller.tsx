import { useEffect, useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { Link } from '@tanstack/react-router';
import { RefreshCw } from 'lucide-react';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import type { MySeller } from '@/lib/seller';
import { peekPendingProductMediaFiles, subscribePendingProductMediaFiles } from '@/lib/pending-product-media';
import { ListingWizard } from '@/components/ListingWizard';
import type { Database } from '@/integrations/supabase/types';

type ListingRow = Database['public']['Tables']['listings']['Row'];
type Listing = Omit<ListingRow, 'search_text' | 'search_tsv'>;
const LISTING_COLUMNS = 'address_line,amount,catalogue_family_id,category_id,city,created_at,currency_code,description,family_id,fulfilment_note,id,is_starting_price,kind,location_city_id,location_country,location_region_id,moderation_note,origin_country,price_ngn,price_unit,published_at,quality_score,seller_id,ships_to,slug,state,status,subcategory_id,title,updated_at';

type RefreshScheduleRow = {
  listing_id: string | null;
  item_kind: 'product' | 'service';
  interval_hours: number;
  last_refresh_at: string;
  next_refresh_at: string;
  refresh_count: number;
  refresh_status: 'active' | 'paused' | 'suspended';
};

function formatNextRefreshLabel(schedule: RefreshScheduleRow | undefined): string {
  if (!schedule || schedule.refresh_status !== 'active') return '';
  const target = new Date(schedule.next_refresh_at).getTime();
  if (isNaN(target)) return `Auto-refreshes every ${schedule.interval_hours}h`;
  const diffMs = target - Date.now();
  if (diffMs <= 0) {
    return `Every ${schedule.interval_hours}h · Next refresh due now`;
  }
  const totalMinutes = Math.max(1, Math.round(diffMs / 60000));
  const hours = Math.floor(totalMinutes / 60);
  const mins = totalMinutes % 60;
  const countdown = hours > 0 ? `${hours}h ${mins}m` : `${mins}m`;
  return `Auto-refresh every ${schedule.interval_hours}h · Next in ${countdown}`;
}

export function ProductStudio({
  seller,
  initialNew = false,
  listingId = '',
}: {
  seller: MySeller;
  initialNew?: boolean;
  listingId?: string;
}) {
  const qc = useQueryClient();
  const [selected, setSelected] = useState<Listing | null>(null);
  const [creating, setCreating] = useState(() => initialNew || peekPendingProductMediaFiles().length > 0);
  const [dismissed, setDismissed] = useState(false);

  useEffect(() => {
    if (initialNew) {
      setCreating(true);
      setDismissed(false);
    }
  }, [initialNew]);

  useEffect(() => {
    return subscribePendingProductMediaFiles(() => {
      if (peekPendingProductMediaFiles().length > 0) {
        setSelected(null);
        setCreating(true);
        setDismissed(false);
      }
    });
  }, []);

  const { data: listings = [] } = useQuery({
    queryKey: ['seller-listings', seller.id],
    queryFn: async () => {
      const r = await supabase
        .from('listings')
        .select(LISTING_COLUMNS)
        .eq('seller_id', seller.id)
        .order('created_at', { ascending: false });
      if (r.error) throw r.error;
      return r.data;
    },
  });

  const { data: refreshSchedules = [] } = useQuery({
    queryKey: ['seller-refresh-schedules', seller.id, 'product'],
    queryFn: async (): Promise<RefreshScheduleRow[]> => {
      const { data, error } = await supabase
        .from('listing_refresh_schedules' as any)
        .select('listing_id, item_kind, interval_hours, last_refresh_at, next_refresh_at, refresh_count, refresh_status')
        .eq('seller_id', seller.id)
        .eq('item_kind', 'product');
      if (error) return [];
      return (data ?? []) as unknown as RefreshScheduleRow[];
    },
  });

  const scheduleByItemId = new Map(refreshSchedules.filter(s => s.listing_id).map(s => [s.listing_id!, s]));

  const refresh = async () => {
    await qc.invalidateQueries({
      predicate: q =>
        [
          'seller-listings',
          'seller-refresh-schedules',
          'showroom',
          'showroom-listings',
          'public-feed',
          'public-search',
          'public-product',
        ].includes(String(q.queryKey[0])),
    });
  };

  const requested = listingId && !dismissed ? listings.find(l => l.id === listingId) ?? null : null;
  const requestedIsQuotaPaused = Boolean(requested && requested.status === 'published' && (requested as any).quota_paused_at);

  if (listingId && !dismissed && !requested && !selected) {
    return <p className="py-6 text-sm text-muted-foreground">Loading selected product…</p>;
  }

  // When creating or editing an active/draft item, render ListingWizard directly
  if (creating || selected || (requested && !requestedIsQuotaPaused)) {
    return (
      <ListingWizard
        key="listing-wizard-session"
        seller={seller}
        listing={selected ?? requested}
        onSaved={async () => {
          // Refresh external listing views without changing the active wizard session.
          // The wizard owns its persisted listing reference and must remain mounted.
          await refresh();
        }}
        onBack={() => {
          setSelected(null);
          setCreating(false);
          setDismissed(true);
        }}
      />
    );
  }

  return (
    <div>
      <div className="mb-6 flex flex-wrap items-center justify-between gap-4">
        <div>
          <h1 className="font-display text-2xl font-black tracking-tight">{seller.store?.display_name}</h1>
          <p className="text-xs font-semibold uppercase text-muted-foreground">Seller Centre · Products</p>
        </div>
        <div className="flex flex-wrap gap-2">
          <Button onClick={() => setCreating(true)}>Create product</Button>
          {seller.store && (
            <Button asChild variant="outline">
              <Link to="/s/$slug" params={{ slug: seller.store.slug }}>View showroom</Link>
            </Button>
          )}
        </div>
      </div>

      <div className="divide-y rounded-xl border bg-card">
        {listings.map(l => {
          const isQuotaPaused = l.status === 'published' && Boolean((l as any).quota_paused_at);
          const sched = scheduleByItemId.get(l.id);
          const refreshText = l.status === 'published' && !isQuotaPaused ? formatNextRefreshLabel(sched) : '';
          return (
            <div key={l.id} className="flex flex-wrap items-center justify-between gap-4 p-4">
              <div className="space-y-1">
                <h2 className="text-sm font-bold">{l.title}</h2>
                <div className="flex flex-wrap items-center gap-2 text-xs text-muted-foreground">
                  {isQuotaPaused ? (
                    <>
                      <span className="inline-flex items-center rounded bg-amber-500/10 px-2 py-0.5 text-[11px] font-semibold text-amber-600 border border-amber-500/20">
                        Paused (Free Plan Limit · Hidden from visitors)
                      </span>
                      <Link to="/wallet" className="text-[11px] font-semibold text-primary hover:underline">
                        Promote with Zitro Coins
                      </Link>
                    </>
                  ) : (
                    <span className="capitalize font-medium">{l.status}</span>
                  )}
                  {refreshText && (
                    <span className="inline-flex items-center gap-1 rounded-full bg-primary/10 px-2.5 py-0.5 text-[11px] font-semibold text-primary">
                      <RefreshCw className="size-3" />
                      {refreshText}
                    </span>
                  )}
                </div>
              </div>
              {isQuotaPaused ? (
                <Button variant="outline" size="sm" disabled title="Dimmed items are non-editable on the free entitlement">
                  Edit locked
                </Button>
              ) : (
                <Button variant="outline" size="sm" onClick={() => setSelected(l)}>
                  Edit / review
                </Button>
              )}
            </div>
          );
        })}
        {listings.length === 0 && (
          <div className="p-8 text-center text-sm text-muted-foreground">
            No products listed yet. Click &quot;Create product&quot; above to list your first item.
          </div>
        )}
      </div>
    </div>
  );
}
