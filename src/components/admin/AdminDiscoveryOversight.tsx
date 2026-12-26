import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import {
  AlertTriangle,
  Building2,
  CheckCircle,
  Eye,
  Globe2,
  Layers,
  Loader2,
  MapPin,
  RefreshCw,
  ShoppingBag,
  Sparkles,
} from 'lucide-react';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import type { AdminDiscoveryOversightData } from '@/lib/admin.functions';

const SIMULATION_LOCATIONS = [
  { label: 'Dei-Dei, Abuja 🇳🇬', country: 'NG', state: 'Federal Capital Territory', city: 'Dei-Dei', lat: 9.1136, lng: 7.2589 },
  { label: 'Kubwa, Abuja 🇳🇬', country: 'NG', state: 'Federal Capital Territory', city: 'Kubwa', lat: 9.1538, lng: 7.3220 },
  { label: 'Wuse II, Abuja 🇳🇬', country: 'NG', state: 'Federal Capital Territory', city: 'Wuse II', lat: 9.0747, lng: 7.4760 },
  { label: 'Garki II, Abuja 🇳🇬', country: 'NG', state: 'Federal Capital Territory', city: 'Garki II', lat: 9.0355, lng: 7.4892 },
  { label: 'Jabi, Abuja 🇳🇬', country: 'NG', state: 'Federal Capital Territory', city: 'Jabi', lat: 9.0694, lng: 7.4231 },
  { label: 'Lekki Phase 1, Lagos 🇳🇬', country: 'NG', state: 'Lagos', city: 'Lekki', lat: 6.4474, lng: 3.4723 },
  { label: 'Guangzhou, China 🇨🇳', country: 'CN', state: 'Guangdong', city: 'Guangzhou', lat: 23.1291, lng: 113.2644 },
  { label: 'Dubai, UAE 🇦🇪', country: 'AE', state: 'Dubai', city: 'Dubai', lat: 25.2048, lng: 55.2708 },
];

export function AdminDiscoveryOversight() {
  const [selectedSim, setSelectedSim] = useState(SIMULATION_LOCATIONS[0]);

  const { data: oversight, isLoading, refetch } = useQuery<AdminDiscoveryOversightData | null>({
    queryKey: ['admin-discovery-oversight'],
    queryFn: async () => {
      const { data, error } = await (supabase as any).rpc('admin_get_discovery_oversight');
      if (error) throw error;
      return data as AdminDiscoveryOversightData;
    },
    staleTime: 60_000,
  });

  const { data: simResults, isLoading: simLoading } = useQuery({
    queryKey: ['discovery-sim-candidates', selectedSim.country, selectedSim.city],
    queryFn: async () => {
      const { data, error } = await (supabase as any).rpc('get_discovery_feed_candidates_v2', {
        p_mode: 'product',
        p_country_code: selectedSim.country,
        p_state: selectedSim.state,
        p_city: selectedSim.city,
        p_viewer_lat: selectedSim.lat,
        p_viewer_lng: selectedSim.lng,
        p_viewer_country_code: selectedSim.country,
        p_viewer_state: selectedSim.state,
        p_viewer_city: selectedSim.city,
        p_limit: 12,
      });
      if (error) {
        console.error('Candidate simulation query error:', error);
        return [];
      }
      return data || [];
    },
    staleTime: 30_000,
  });

  if (isLoading) {
    return (
      <div className="py-20 text-center">
        <Loader2 className="mx-auto size-8 animate-spin text-primary" />
        <p className="mt-2 text-xs text-muted-foreground">Loading discovery intelligence & operational metrics…</p>
      </div>
    );
  }

  if (!oversight) {
    return (
      <div className="py-12 text-center text-sm text-destructive font-semibold">
        Could not load discovery oversight data.
      </div>
    );
  }

  const category_distribution = oversight.category_distribution || [];
  const location_distribution = oversight.location_distribution || [];
  const subcity_distribution = oversight.subcity_distribution || [];
  const active_localities_count = oversight.active_localities_count ?? 0;
  const missing_locations = oversight.missing_locations || [];
  const taxonomy_mismatches = oversight.taxonomy_mismatches || [];
  const refresh_monitoring = oversight.refresh_monitoring || {
    total_schedules: 0,
    active_schedules: 0,
    paused_schedules: 0,
    refreshes_last_24h: 0,
    refreshes_last_7d: 0,
  };
  const subscription_summary = oversight.subscription_summary || {
    total_active: 0,
    scheduled_cancellations: 0,
    expired_last_30d: 0,
  };

  return (
    <div className="space-y-6">
      {/* Top Stat Summary Cards */}
      <div className="grid grid-cols-2 md:grid-cols-4 gap-3">
        <div className="rounded-xl border bg-card p-4 space-y-1">
          <p className="text-2xl font-black text-primary">{refresh_monitoring.active_schedules}</p>
          <p className="text-xs text-muted-foreground font-medium">Active Refresh Schedules</p>
          <p className="text-[10px] text-muted-foreground">
            {refresh_monitoring.refreshes_last_24h} refreshes in last 24h
          </p>
        </div>

        <div className="rounded-xl border bg-card p-4 space-y-1">
          <p className="text-2xl font-black text-emerald-600">{subscription_summary.total_active}</p>
          <p className="text-xs text-muted-foreground font-medium">Active Subscriptions</p>
          <p className="text-[10px] text-muted-foreground">
            {subscription_summary.scheduled_cancellations} scheduled at period end
          </p>
        </div>

        <div className="rounded-xl border bg-card p-4 space-y-1">
          <p className={`text-2xl font-black ${taxonomy_mismatches.length > 0 ? 'text-amber-600' : 'text-emerald-600'}`}>
            {taxonomy_mismatches.length}
          </p>
          <p className="text-xs text-muted-foreground font-medium">Taxonomy Mismatches</p>
          <p className="text-[10px] text-muted-foreground">Listings outside seller niche</p>
        </div>

        <div className="rounded-xl border bg-card p-4 space-y-1">
          <p className={`text-2xl font-black ${missing_locations.length > 0 ? 'text-destructive' : 'text-emerald-600'}`}>
            {missing_locations.length}
          </p>
          <p className="text-xs text-muted-foreground font-medium">Missing Locations</p>
          <p className="text-[10px] text-muted-foreground">Listings without structured city</p>
        </div>
      </div>

      {/* Location Simulation Section */}
      <div className="rounded-xl border bg-card p-5 space-y-4">
        <div className="flex flex-wrap items-center justify-between gap-2 border-b pb-3">
          <div>
            <h3 className="font-bold text-sm text-foreground flex items-center gap-1.5">
              <Sparkles className="size-4 text-primary" />
              <span>Location-Based Discovery Simulator</span>
            </h3>
            <p className="text-xs text-muted-foreground">
              Simulate how Zitro Market's 6-tier distance algorithm ranks inventory for buyers around the globe.
            </p>
          </div>
          <div className="flex flex-wrap gap-1.5">
            {SIMULATION_LOCATIONS.map((loc) => (
              <button
                key={loc.label}
                type="button"
                onClick={() => setSelectedSim(loc)}
                className={`rounded-full px-2.5 py-1 text-xs font-semibold transition ${
                  selectedSim.label === loc.label
                    ? 'bg-primary text-primary-foreground'
                    : 'bg-secondary text-muted-foreground hover:text-foreground'
                }`}
              >
                {loc.label}
              </button>
            ))}
          </div>
        </div>

        {simLoading ? (
          <div className="py-8 text-center text-xs text-muted-foreground">
            <Loader2 className="mx-auto size-5 animate-spin text-primary" />
            <p className="mt-1">Evaluating candidate tier scores for {selectedSim.label}…</p>
          </div>
        ) : (
          <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 gap-3">
            {(simResults || []).slice(0, 8).map((cand: any, idx: number) => (
              <div key={cand.id} className="rounded-lg border bg-muted/20 p-2.5 text-xs space-y-1">
                <div className="flex items-center justify-between">
                  <span className="font-mono text-[10px] text-muted-foreground">Rank #{idx + 1}</span>
                  <span className="rounded bg-primary/15 text-primary px-1.5 py-0.2 text-[9px] font-bold">
                    Tier {cand.location_tier ?? '6'}
                  </span>
                </div>
                <p className="font-semibold text-foreground truncate">{cand.title}</p>
                <p className="text-muted-foreground text-[10px] truncate">{cand.category_name}</p>
                <div className="flex items-center justify-between text-[10px] text-muted-foreground pt-1 border-t">
                  <span className="truncate">{cand.city || cand.country_code}</span>
                  <span className="font-mono font-medium">
                    {cand.distance_km != null ? `${cand.distance_km} km` : 'Global'}
                  </span>
                </div>
              </div>
            ))}
          </div>
        )}
      </div>

      {/* Category Representation & Geographic Distribution Grid */}
      <div className="grid grid-cols-1 md:grid-cols-2 gap-5">
        {/* Category Representation */}
        <div className="rounded-xl border bg-card p-4 space-y-3">
          <div className="flex items-center justify-between border-b pb-2">
            <h4 className="font-bold text-xs uppercase tracking-wider text-muted-foreground flex items-center gap-1.5">
              <Layers className="size-3.5 text-primary" />
              <span>Category Distribution ({category_distribution.length})</span>
            </h4>
            <span className="text-[10px] text-muted-foreground">Published Products & Services</span>
          </div>

          <div className="max-h-80 overflow-y-auto space-y-1 pr-1">
            {category_distribution.map((cat) => (
              <div
                key={cat.category_id}
                className="flex items-center justify-between p-2 rounded-lg hover:bg-muted/40 text-xs"
              >
                <div className="min-w-0">
                  <p className="font-semibold text-foreground truncate">{cat.category_name}</p>
                  <p className="text-[10px] text-muted-foreground">
                    {cat.niche_name} ({cat.niche_mode})
                  </p>
                </div>
                <div className="text-right shrink-0">
                  <p className="font-bold text-primary">{cat.total_active} active</p>
                  <p className="text-[9px] text-muted-foreground">
                    {cat.product_count} prod · {cat.service_count} svc
                  </p>
                </div>
              </div>
            ))}
          </div>
        </div>

        {/* Geographic Representation */}
        <div className="rounded-xl border bg-card p-4 space-y-3">
          <div className="flex items-center justify-between border-b pb-2">
            <h4 className="font-bold text-xs uppercase tracking-wider text-muted-foreground flex items-center gap-1.5">
              <Globe2 className="size-3.5 text-primary" />
              <span>Geographic Representation ({location_distribution.length})</span>
            </h4>
            <span className="text-[10px] text-muted-foreground">
              {active_localities_count > 0 ? `${active_localities_count} Active Localities` : 'Active Hubs'}
            </span>
          </div>

          <div className="max-h-80 overflow-y-auto space-y-1 pr-1">
            {location_distribution.map((loc) => (
              <div
                key={loc.country_code}
                className="flex items-center justify-between p-2 rounded-lg hover:bg-muted/40 text-xs"
              >
                <div className="min-w-0">
                  <p className="font-semibold text-foreground">
                    {loc.country_name} ({loc.country_code})
                  </p>
                  <p className="text-[10px] text-muted-foreground">
                    {loc.storefront_count} storefront{loc.storefront_count === 1 ? '' : 's'}
                  </p>
                </div>
                <div className="text-right shrink-0">
                  <p className="font-bold text-primary">{loc.listing_count} products</p>
                  <p className="text-[9px] text-muted-foreground">{loc.service_count} services</p>
                </div>
              </div>
            ))}
          </div>
        </div>
      </div>

      {/* Sub-City & Neighborhood Inventory Density */}
      {subcity_distribution.length > 0 && (
        <div className="rounded-xl border bg-card p-4 space-y-3">
          <div className="flex flex-wrap items-center justify-between gap-2 border-b pb-2">
            <div>
              <h4 className="font-bold text-xs uppercase tracking-wider text-muted-foreground flex items-center gap-1.5">
                <Globe2 className="size-3.5 text-primary" />
                <span>Sub-City &amp; Neighborhood Geo Coverage ({subcity_distribution.length} Active Zones)</span>
              </h4>
              <p className="text-[10px] text-muted-foreground mt-0.5">
                Verify coordinate pinning across neighborhoods (e.g., Dei-Dei, Kubwa, Wuse II, Garki II, Lekki).
              </p>
            </div>
            <span className="rounded-full bg-primary/10 px-2.5 py-0.5 text-[10px] font-bold text-primary">
              {active_localities_count} Seeded Localities
            </span>
          </div>
          <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-2.5 max-h-80 overflow-y-auto pr-1">
            {subcity_distribution.map((zone, idx) => (
              <div key={`${zone.country_code}-${zone.city}-${zone.locality ?? 'city'}-${idx}`} className="rounded-lg border bg-muted/15 p-2.5 text-xs flex items-center justify-between gap-2">
                <div className="min-w-0">
                  <p className="font-semibold text-foreground truncate">
                    {zone.locality ? `${zone.locality}, ${zone.city}` : zone.city}
                  </p>
                  <p className="text-[10px] text-muted-foreground truncate">
                    {zone.state || zone.country_code} · {zone.storefront_count} storefront{zone.storefront_count === 1 ? '' : 's'}
                  </p>
                </div>
                <div className="text-right shrink-0">
                  <p className="font-bold text-primary">{zone.listing_count} items</p>
                  <p className="text-[9px] text-muted-foreground">
                    {zone.pinned_count}/{zone.listing_count} GPS pinned
                  </p>
                </div>
              </div>
            ))}
          </div>
        </div>
      )}

      {/* Warnings & Remediation Queues */}
      {(taxonomy_mismatches.length > 0 || missing_locations.length > 0) && (
        <div className="grid grid-cols-1 md:grid-cols-2 gap-5">
          {taxonomy_mismatches.length > 0 && (
            <div className="rounded-xl border border-amber-500/20 bg-amber-500/5 p-4 space-y-2.5">
              <div className="flex items-center gap-1.5 text-amber-700 font-bold text-xs">
                <AlertTriangle className="size-4" />
                <span>Taxonomy Mismatch Queue ({taxonomy_mismatches.length})</span>
              </div>
              <ul className="divide-y divide-amber-500/10 max-h-48 overflow-y-auto text-xs">
                {taxonomy_mismatches.map((item) => (
                  <li key={item.listing_id} className="py-2 space-y-0.5">
                    <p className="font-semibold text-foreground truncate">{item.listing_title}</p>
                    <p className="text-[10px] text-muted-foreground">
                      Seller: <strong>{item.seller_name}</strong> (Niche: {item.seller_niche_name})
                    </p>
                    <p className="text-[10px] text-amber-700">
                      Listing Category Niche: <strong>{item.category_niche_name}</strong>
                    </p>
                  </li>
                ))}
              </ul>
            </div>
          )}

          {missing_locations.length > 0 && (
            <div className="rounded-xl border border-destructive/20 bg-destructive/5 p-4 space-y-2.5">
              <div className="flex items-center gap-1.5 text-destructive font-bold text-xs">
                <AlertTriangle className="size-4" />
                <span>Missing Location Queue ({missing_locations.length})</span>
              </div>
              <ul className="divide-y divide-destructive/10 max-h-48 overflow-y-auto text-xs">
                {missing_locations.map((item) => (
                  <li key={item.id} className="py-2 space-y-0.5">
                    <p className="font-semibold text-foreground truncate">{item.title}</p>
                    <p className="text-[10px] text-muted-foreground">
                      Seller: <strong>{item.seller_name}</strong> ({item.kind})
                    </p>
                    <p className="text-[10px] text-destructive">
                      Missing: {item.missing_fields.join(', ')}
                    </p>
                  </li>
                ))}
              </ul>
            </div>
          )}
        </div>
      )}
    </div>
  );
}
