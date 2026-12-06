import { useState } from "react";
import { CheckCircle2, Loader2, MapPin, Search, ShieldCheck, Trash2 } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { toast } from "sonner";
import { supabase } from "@/integrations/supabase/client";
import { geocodeSellerAddressFn } from "@/lib/geocoding.functions";
import { useDiscoveryLocation } from "@/lib/discovery-location";

export function SellerLocationPinPicker({
  countryCode,
  cityName,
  initialLat,
  initialLng,
  initialPrecision,
  onSaved,
}: {
  countryCode?: string | null;
  cityName?: string | null;
  initialLat?: number | null;
  initialLng?: number | null;
  initialPrecision?: string | null;
  onSaved?: (coords: { latitude: number | null; longitude: number | null; precision: string }) => void;
}) {
  const { flags } = useDiscoveryLocation();
  const [addressQuery, setAddressQuery] = useState("");
  const [geocoding, setGeocoding] = useState(false);
  const [saving, setSaving] = useState(false);
  const [candidate, setCandidate] = useState<{
    latitude: number;
    longitude: number;
    displayName: string;
    attribution: string;
    precision: string;
  } | null>(
    initialLat != null && initialLng != null && (initialPrecision === "exact_storefront" || initialPrecision === "exact_entity")
      ? {
          latitude: Number(initialLat),
          longitude: Number(initialLng),
          displayName: "Confirmed showroom pin",
          attribution: "© OpenStreetMap contributors",
          precision: initialPrecision,
        }
      : null,
  );
  const [confirmedPublic, setConfirmedPublic] = useState(
    initialPrecision === "exact_storefront" || initialPrecision === "exact_entity",
  );

  // Strictly gated by independent feature flag ff_geo_seller_precision_pins
  if (!flags.ff_geo_seller_precision_pins) {
    return null;
  }

  const handleGeocode = async () => {
    const q = addressQuery.trim();
    if (q.length < 3) {
      toast.error("Enter a street, market, or landmark name to locate.");
      return;
    }
    setGeocoding(true);
    try {
      const fullQuery = cityName && !q.toLowerCase().includes(cityName.toLowerCase()) ? `${q}, ${cityName}` : q;
      const res = await geocodeSellerAddressFn({
        data: { query: fullQuery, countryCode: countryCode || null },
      });
      if (!res.ok || res.latitude === undefined || res.longitude === undefined) {
        toast.error(res.error || "Could not locate that address.");
        return;
      }
      setCandidate({
        latitude: res.latitude,
        longitude: res.longitude,
        displayName: res.displayName || fullQuery,
        attribution: res.attribution,
        precision: "exact_storefront",
      });
      setConfirmedPublic(false);
      toast.success("Location found. Review and confirm below to publish your map pin.");
    } catch {
      toast.error("Geocoding service unavailable right now.");
    } finally {
      setGeocoding(false);
    }
  };

  const handleSavePin = async () => {
    if (!candidate) return;
    if (!confirmedPublic) {
      toast.error("Please tick the confirmation checkbox before publishing your showroom pin.");
      return;
    }
    setSaving(true);
    try {
      const { data, error } = await (supabase as any).rpc("save_seller_confirmed_pin_v1", {
        p_latitude: candidate.latitude,
        p_longitude: candidate.longitude,
        p_precision: "exact_storefront",
        p_clear: false,
      });
      if (error || !data?.ok) {
        toast.error(error?.message || data?.error || "Could not save map pin.");
        return;
      }
      toast.success("Confirmed showroom map pin saved.");
      onSaved?.({
        latitude: candidate.latitude,
        longitude: candidate.longitude,
        precision: "exact_storefront",
      });
    } catch {
      toast.error("Failed to save showroom pin.");
    } finally {
      setSaving(false);
    }
  };

  const handleResetToCityApprox = async () => {
    setSaving(true);
    try {
      const { data, error } = await (supabase as any).rpc("save_seller_confirmed_pin_v1", {
        p_latitude: null,
        p_longitude: null,
        p_precision: "approximate_city",
        p_clear: true,
      });
      if (error || !data?.ok) {
        toast.error(error?.message || data?.error || "Could not reset location pin.");
        return;
      }
      setCandidate(null);
      setConfirmedPublic(false);
      setAddressQuery("");
      toast.success("Reverted to approximate city-level map placement.");
      onSaved?.({ latitude: null, longitude: null, precision: "approximate_city" });
    } catch {
      toast.error("Failed to reset location pin.");
    } finally {
      setSaving(false);
    }
  };

  return (
    <div className="rounded-xl border bg-card/70 p-4 space-y-3">
      <div className="flex items-start justify-between gap-2">
        <div>
          <h3 className="flex items-center gap-1.5 text-sm font-bold text-foreground">
            <MapPin className="size-4 text-primary" />
            Optional Precise Map Pin
          </h3>
          <p className="mt-0.5 text-xs text-muted-foreground">
            Completely optional. By default, buyers see your approximate city area only. Add a confirmed pin only if you want buyers to find your exact showroom or market shop on the map.
          </p>
        </div>
        {candidate && (
          <Button
            type="button"
            variant="ghost"
            size="sm"
            disabled={saving}
            onClick={() => void handleResetToCityApprox()}
            className="h-7 shrink-0 px-2 text-xs text-muted-foreground hover:text-destructive"
          >
            <Trash2 className="size-3.5" />
            Use city area
          </Button>
        )}
      </div>

      <div className="flex gap-2">
        <Input
          value={addressQuery}
          onChange={(e) => setAddressQuery(e.target.value)}
          placeholder="Search street, plaza or market landmark (optional)"
          className="h-9 text-xs"
        />
        <Button
          type="button"
          variant="outline"
          size="sm"
          disabled={geocoding}
          onClick={() => void handleGeocode()}
          className="h-9 shrink-0"
        >
          {geocoding ? <Loader2 className="size-3.5 animate-spin" /> : <Search className="size-3.5" />}
          Find
        </Button>
      </div>

      {candidate && (
        <div className="rounded-lg border bg-background p-3 space-y-2.5">
          <div className="flex items-start gap-2 text-xs">
            <CheckCircle2 className="mt-0.5 size-4 shrink-0 text-emerald-600" />
            <div className="min-w-0">
              <p className="font-semibold text-foreground">{candidate.displayName}</p>
              <p className="text-[11px] text-muted-foreground">
                Coordinates: {candidate.latitude.toFixed(5)}, {candidate.longitude.toFixed(5)} · {candidate.attribution}
              </p>
            </div>
          </div>

          <label className="flex items-start gap-2 text-xs text-muted-foreground cursor-pointer">
            <input
              type="checkbox"
              checked={confirmedPublic}
              onChange={(e) => setConfirmedPublic(e.target.checked)}
              className="mt-0.5 rounded border-input"
            />
            <span>
              I confirm this pin marks our real business or showroom location and choose to display it publicly on the marketplace map.
            </span>
          </label>

          <div className="flex items-center justify-between gap-2 pt-1">
            <span className="inline-flex items-center gap-1 text-[11px] text-muted-foreground">
              <ShieldCheck className="size-3.5 text-primary" />
              Unconfirmed addresses are never published
            </span>
            <Button
              type="button"
              size="sm"
              disabled={!confirmedPublic || saving}
              onClick={() => void handleSavePin()}
              className="h-8 text-xs"
            >
              {saving ? <Loader2 className="size-3.5 animate-spin" /> : null}
              Save confirmed pin
            </Button>
          </div>
        </div>
      )}
    </div>
  );
}
