import React, { useEffect, useRef, useState, useCallback } from "react";
import type { LocationFeedV2Item } from "@/lib/search.functions";
import { Locate, MapPin, AlertCircle, ShoppingBag, Wrench, Layers } from "lucide-react";
import { publicMediaUrl, formatNaira } from "@/lib/format";
import {
  ACTIVE_MAP_PROVIDER,
  OPENFREEMAP_LIBERTY,
  ESRI_SATELLITE_HYBRID,
} from "@/lib/map-provider";

// Import MapLibre GL styles
import "maplibre-gl/dist/maplibre-gl.css";

export interface MapBounds {
  minLat: number;
  maxLat: number;
  minLng: number;
  maxLng: number;
  center: [number, number]; // [lat, lng]
  zoom: number;
}

export interface MarketplaceMapProps {
  items: LocationFeedV2Item[];
  selectedId?: string | null;
  onSelectItem?: (item: LocationFeedV2Item) => void;
  onViewportChange?: (bounds: MapBounds) => void;
  onUserLocation?: (location: { latitude: number; longitude: number }) => void;
  initialCenter?: [number, number]; // [lng, lat]
  initialZoom?: number;
  className?: string;
}

export function MarketplaceMap({
  items,
  selectedId,
  onSelectItem,
  onViewportChange,
  onUserLocation,
  initialCenter = ACTIVE_MAP_PROVIDER.defaultCenter,
  initialZoom = ACTIVE_MAP_PROVIDER.defaultZoom,
  className = "h-[420px] w-full",
}: MarketplaceMapProps) {
  const containerRef = useRef<HTMLDivElement | null>(null);
  const mapRef = useRef<any>(null);
  const markersRef = useRef<any[]>([]);
  const userMarkerRef = useRef<any>(null);
  const debounceTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const [isClient, setIsClient] = useState(false);
  const [activeStyle, setActiveStyle] = useState<"standard" | "satellite">("standard");
  const [geoLocating, setGeoLocating] = useState(false);
  const [geoError, setGeoError] = useState<string | null>(null);

  // Mount only on client to ensure zero SSR collision
  useEffect(() => {
    setIsClient(true);
  }, []);

  // Initialize MapLibre GL map
  useEffect(() => {
    if (!isClient || !containerRef.current || mapRef.current) return;

    let isMounted = true;
    let resizeObserver: ResizeObserver | null = null;

    async function initMap() {
      const maplibregl = await import("maplibre-gl");

      if (!isMounted || !containerRef.current || mapRef.current) return;

      // Configure authoritative worker URL to prevent 404 in production
      try {
        if (typeof window !== "undefined") {
          maplibregl.setWorkerUrl("/maplibre-gl-worker.mjs");
        }
      } catch {
        maplibregl.setWorkerUrl("https://unpkg.com/maplibre-gl@6.16.0/dist/maplibre-gl-worker.mjs");
      }

      const map = new maplibregl.Map({
        container: containerRef.current,
        style: activeStyle === "satellite" ? (ESRI_SATELLITE_HYBRID.styleUrl as any) : (OPENFREEMAP_LIBERTY.styleUrl as any),
        center: initialCenter,
        zoom: initialZoom,
        minZoom: ACTIVE_MAP_PROVIDER.minZoom,
        maxZoom: ACTIVE_MAP_PROVIDER.maxZoom,
        attributionControl: false,
      });

      // Add navigation controls
      map.addControl(new maplibregl.NavigationControl({ showCompass: false }), "bottom-right");

      // Add combined compliant attribution
      map.addControl(
        new maplibregl.AttributionControl({
          compact: true,
          customAttribution: [
            OPENFREEMAP_LIBERTY.attribution,
            ESRI_SATELLITE_HYBRID.attribution,
          ],
        }),
        "bottom-right"
      );

      // Gracefully log any tile/style resource warnings without crashing UI
      map.on("error", (e) => {
        console.warn("MapLibre tile/style event:", e?.error?.message || e);
      });

      mapRef.current = map;

      // Handle container layout changes & tab switching so map canvas never renders blank
      if (typeof ResizeObserver !== "undefined" && containerRef.current) {
        resizeObserver = new ResizeObserver(() => {
          if (mapRef.current) {
            mapRef.current.resize();
          }
        });
        resizeObserver.observe(containerRef.current);
      }

      // Viewport change handler with 400ms debounce
      const emitViewport = () => {
        if (!onViewportChange) return;
        if (debounceTimerRef.current) clearTimeout(debounceTimerRef.current);

        debounceTimerRef.current = setTimeout(() => {
          if (!map) return;
          const bounds = map.getBounds();
          const center = map.getCenter();
          const zoom = map.getZoom();

          onViewportChange({
            minLat: bounds.getSouth(),
            maxLat: bounds.getNorth(),
            minLng: bounds.getWest(),
            maxLng: bounds.getEast(),
            center: [center.lat, center.lng],
            zoom,
          });
        }, 400);
      };

      map.on("moveend", emitViewport);
      map.on("zoomend", emitViewport);

      map.on("load", () => {
        map.resize();
        emitViewport();

        // Reuse an already-granted browser permission without prompting on page load.
        // If permission is still prompt/denied, the user can opt in with the My Location button.
        if (typeof navigator !== "undefined" && navigator.geolocation && navigator.permissions?.query) {
          void navigator.permissions.query({ name: "geolocation" as PermissionName }).then((permission) => {
            if (permission.state !== "granted" || !isMounted) return;
            navigator.geolocation.getCurrentPosition((position) => {
              if (!isMounted || !mapRef.current) return;
              const lng = position.coords.longitude;
              const lat = position.coords.latitude;
              onUserLocation?.({ latitude: lat, longitude: lng });
              map.flyTo({ center: [lng, lat], zoom: Math.max(map.getZoom(), 13), duration: 900 });
              if (userMarkerRef.current) {
                userMarkerRef.current.setLngLat([lng, lat]);
              } else {
                const el = document.createElement("div");
                el.className = "user-location-marker";
                el.setAttribute("aria-label", "Your current location");
                el.innerHTML = '<div class="relative flex items-center justify-center size-6"><div class="absolute size-6 rounded-full bg-blue-400 animate-ping opacity-75"></div><div class="size-4 rounded-full bg-blue-600 border-2 border-white shadow-md"></div></div>';
                userMarkerRef.current = new maplibregl.Marker({ element: el }).setLngLat([lng, lat]).addTo(map);
              }
            }, () => undefined, { timeout: 8000, enableHighAccuracy: false, maximumAge: 300000 });
          }).catch(() => undefined);
        }
      });
    }

    void initMap();

    return () => {
      isMounted = false;
      if (resizeObserver) resizeObserver.disconnect();
      if (debounceTimerRef.current) clearTimeout(debounceTimerRef.current);
      if (markersRef.current.length > 0) {
        markersRef.current.forEach((m) => m.remove());
        markersRef.current = [];
      }
      if (userMarkerRef.current) {
        userMarkerRef.current.remove();
        userMarkerRef.current = null;
      }
      if (mapRef.current) {
        mapRef.current.remove();
        mapRef.current = null;
      }
    };
  }, [isClient, initialCenter, initialZoom, onViewportChange, onUserLocation]);

  // Handle switching between Standard Vector and Satellite Photography modes
  const handleToggleStyle = useCallback((style: "standard" | "satellite") => {
    setActiveStyle(style);
    if (mapRef.current) {
      const target = style === "satellite" ? (ESRI_SATELLITE_HYBRID.styleUrl as any) : (OPENFREEMAP_LIBERTY.styleUrl as any);
      mapRef.current.setStyle(target);
    }
  }, []);

  // Update Markers when items or selectedId changes
  useEffect(() => {
    if (!mapRef.current) return;

    let isMounted = true;

    async function renderMarkers() {
      const maplibregl = await import("maplibre-gl");
      if (!isMounted || !mapRef.current) return;

      // Clear existing markers
      markersRef.current.forEach((m) => m.remove());
      markersRef.current = [];

      const validItems = items.filter(
        (i) =>
          typeof i.lat === "number" &&
          typeof i.lng === "number" &&
          !isNaN(i.lat) &&
          !isNaN(i.lng)
      );

      validItems.forEach((item) => {
        const isSelected = selectedId === item.id;
        const isProduct = item.entity_type === "product";
        const isApproximate = item.location_precision === "approximate_city";
        const isExact = item.location_precision === "exact_entity" || item.location_precision === "exact_storefront";

        const pinColor = isProduct ? "#0d9488" : "#6366f1"; // teal-600 vs indigo-500
        const ringClass = isSelected
          ? "ring-4 ring-primary shadow-xl scale-125 z-30"
          : isApproximate
          ? "border-2 border-dashed border-amber-400 opacity-90"
          : isExact
          ? "border-2 border-white shadow-md"
          : "border-2 border-dashed border-muted-foreground opacity-70";

        // Create DOM element for custom marker
        const el = document.createElement("div");
        el.className = `marketplace-marker cursor-pointer transition-transform duration-200 ${ringClass}`;
        el.style.width = isSelected ? "34px" : "28px";
        el.style.height = isSelected ? "34px" : "28px";
        el.style.borderRadius = "9999px";
        el.style.backgroundColor = pinColor;
        el.style.display = "flex";
        el.style.alignItems = "center";
        el.style.justifyContent = "center";
        el.style.color = "#ffffff";
        el.title = `${item.title} — ${item.city || "Nigeria"}${isApproximate ? " (Approx. City Area)" : ""}`;

        // SVG icon inside pin
        el.innerHTML = isProduct
          ? `<svg xmlns="http://www.w3.org/2000/svg" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"><path d="M6 2 3 6v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V6l-3-4Z"/><path d="M3 6h18"/><path d="M16 10a4 4 0 0 1-8 0"/></svg>`
          : `<svg xmlns="http://www.w3.org/2000/svg" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"><path d="M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.77-3.77a6 6 0 0 1-7.94 7.94l-6.91 6.91a2.12 2.12 0 0 1-3-3l6.91-6.91a6 6 0 0 1 7.94-7.94l-3.76 3.76z"/></svg>`;

        // Popup construction
        const popupContent = document.createElement("div");
        popupContent.className = "p-1 max-w-[220px] text-xs font-sans";

        const priceText = item.amount != null
          ? `${item.is_starting_price ? "From " : ""}${formatNaira(item.amount)}`
          : "Contact Seller";

        const thumbUrl = item.primary_media_path
          ? publicMediaUrl(item.primary_media_path, "thumb")
          : null;

        popupContent.innerHTML = `
          <div class="flex flex-col gap-1.5">
            ${
              thumbUrl
                ? `<div class="aspect-video w-full rounded-md overflow-hidden bg-muted">
                    <img src="${thumbUrl}" alt="${item.title}" class="w-full h-full object-cover" />
                  </div>`
                : ""
            }
            <div class="font-bold text-foreground text-xs line-clamp-1">${item.title}</div>
            <div class="flex items-center justify-between text-[11px]">
              <span class="font-semibold text-primary">${priceText}</span>
              <span class="text-muted-foreground capitalize">${item.entity_type}</span>
            </div>
            <div class="flex items-center gap-1 text-[10px] text-muted-foreground">
              <svg xmlns="http://www.w3.org/2000/svg" width="10" height="10" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M20 10c0 4.993-5.539 10.193-7.399 11.799a1 1 0 0 1-1.202 0C9.539 20.193 4 14.993 4 10a8 8 0 0 1 16 0"/><circle cx="12" cy="10" r="3"/></svg>
              <span>${item.city || "Location unavailable"}</span>
              ${
                isApproximate
                  ? `<span class="text-amber-600 font-medium">(approx. city)</span>`
                  : isExact
                  ? `<span class="text-emerald-600 font-medium">(exact)</span>`
                  : `<span class="text-muted-foreground">(unverified)</span>`
              }
              ${typeof item.distance_km === "number" ? `<span class="font-semibold text-primary">${item.distance_km.toFixed(1)} km away</span>` : ""}
            </div>
          </div>
        `;

        const popup = new maplibregl.Popup({
          offset: 25,
          closeButton: false,
          className: "zitro-marker-popup",
        }).setDOMContent(popupContent);

        const marker = new maplibregl.Marker({ element: el })
          .setLngLat([item.lng!, item.lat!])
          .setPopup(popup)
          .addTo(mapRef.current);

        el.addEventListener("click", () => {
          if (onSelectItem) onSelectItem(item);
        });

        markersRef.current.push(marker);
      });
    }

    void renderMarkers();

    return () => {
      isMounted = false;
    };
  }, [items, selectedId, onSelectItem]);

  // Recenter to User's GPS Location
  const handleRecenterToUser = useCallback(() => {
    if (!navigator.geolocation) {
      setGeoError("Geolocation is not supported by your browser");
      return;
    }

    setGeoLocating(true);
    setGeoError(null);

    navigator.geolocation.getCurrentPosition(
      async (pos) => {
        setGeoLocating(false);
        const lat = pos.coords.latitude;
        const lng = pos.coords.longitude;
        onUserLocation?.({ latitude: lat, longitude: lng });

        if (mapRef.current) {
          mapRef.current.flyTo({ center: [lng, lat], zoom: 13, duration: 1200 });

          const maplibregl = await import("maplibre-gl");
          if (userMarkerRef.current) {
            userMarkerRef.current.setLngLat([lng, lat]);
          } else {
            const el = document.createElement("div");
            el.className = "user-location-marker";
            el.innerHTML = `
              <div class="relative flex items-center justify-center size-6">
                <div class="absolute size-6 rounded-full bg-blue-400 animate-ping opacity-75"></div>
                <div class="size-4 rounded-full bg-blue-600 border-2 border-white shadow-md"></div>
              </div>
            `;
            userMarkerRef.current = new maplibregl.Marker({ element: el })
              .setLngLat([lng, lat])
              .addTo(mapRef.current);
          }
        }
      },
      (err) => {
        setGeoLocating(false);
        setGeoError(err.message || "Unable to acquire current location");
        if (mapRef.current) {
          mapRef.current.flyTo({
            center: ACTIVE_MAP_PROVIDER.defaultCenter,
            zoom: ACTIVE_MAP_PROVIDER.defaultZoom,
            duration: 1000,
          });
        }
      },
      { timeout: 8000, enableHighAccuracy: false }
    );
  }, [onUserLocation]);

  return (
    <div className={`relative overflow-hidden rounded-2xl border bg-muted/30 shadow-inner ${className}`}>
      {/* Map Canvas Container */}
      <div ref={containerRef} className="h-full w-full z-0" />

      {/* Control Overlay: Style Toggle + Geolocation */}
      <div className="absolute left-3 top-3 z-10 flex flex-wrap items-center gap-2">
        {/* Style Toggle: Standard Map vs Satellite Photography */}
        <div className="inline-flex rounded-full border bg-background/95 p-0.5 shadow-sm backdrop-blur">
          <button
            type="button"
            onClick={() => handleToggleStyle("standard")}
            className={`rounded-full px-3 py-1 text-xs font-semibold transition ${
              activeStyle === "standard"
                ? "bg-primary text-primary-foreground shadow-xs"
                : "text-muted-foreground hover:text-foreground"
            }`}
          >
            Map
          </button>
          <button
            type="button"
            onClick={() => handleToggleStyle("satellite")}
            className={`rounded-full px-3 py-1 text-xs font-semibold transition ${
              activeStyle === "satellite"
                ? "bg-primary text-primary-foreground shadow-xs"
                : "text-muted-foreground hover:text-foreground"
            }`}
          >
            Satellite
          </button>
        </div>

        {/* User Geolocation Button */}
        <button
          type="button"
          onClick={handleRecenterToUser}
          disabled={geoLocating}
          title="Recenter to my location"
          aria-label="Recenter to my location"
          className="flex items-center gap-1.5 rounded-full border bg-background/95 px-3 py-1 text-xs font-semibold shadow-sm backdrop-blur transition hover:bg-background active:scale-95 disabled:opacity-50"
        >
          <Locate className={`size-3.5 text-primary ${geoLocating ? "animate-spin" : ""}`} />
          <span>{geoLocating ? "Locating…" : "My Location"}</span>
        </button>
      </div>

      {/* Legend & Precision Notice Overlay */}
      <div className="absolute bottom-3 left-3 z-10 hidden sm:flex items-center gap-3 rounded-full border bg-background/90 px-3 py-1 text-[11px] font-medium shadow-sm backdrop-blur text-muted-foreground">
        <div className="flex items-center gap-1.5">
          <span className="size-2.5 rounded-full bg-teal-600"></span>
          <span>Products</span>
        </div>
        <div className="flex items-center gap-1.5">
          <span className="size-2.5 rounded-full bg-indigo-500"></span>
          <span>Services</span>
        </div>
        <div className="flex items-center gap-1.5 border-l pl-2">
          <span className="size-2 rounded-full bg-amber-400"></span>
          <span>Approximate City Area</span>
        </div>
      </div>

      {/* Geolocation Notice Banner */}
      {geoError && (
        <div className="absolute top-3 right-3 z-10 flex items-center gap-1.5 rounded-lg border border-amber-200 bg-amber-50/95 px-2.5 py-1 text-[11px] font-medium text-amber-800 shadow-sm backdrop-blur">
          <AlertCircle className="size-3 text-amber-600" />
          <span>{geoError} (Defaulted to Abuja)</span>
        </div>
      )}
    </div>
  );
}
