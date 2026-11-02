import React, { useEffect, useRef, useState, useCallback } from "react";
import type { LocationFeedV2Item } from "@/lib/search.functions";
import { Locate, MapPin, AlertCircle, ShoppingBag, Wrench } from "lucide-react";
import { publicMediaUrl, formatNaira } from "@/lib/format";
import { ACTIVE_MAP_PROVIDER } from "@/lib/map-provider";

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
  initialCenter?: [number, number]; // [lng, lat]
  initialZoom?: number;
  className?: string;
}

export function MarketplaceMap({
  items,
  selectedId,
  onSelectItem,
  onViewportChange,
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
  const [geoLocating, setGeoLocating] = useState(false);
  const [geoError, setGeoError] = useState<string | null>(null);

  // Mount only on client to ensure zero SSR collision
  useEffect(() => {
    setIsClient(true);
  }, []);

  // Initialize MapLibre GL map with OpenFreeMap Positron vector style
  useEffect(() => {
    if (!isClient || !containerRef.current || mapRef.current) return;

    let isMounted = true;

    async function initMap() {
      const maplibregl = await import("maplibre-gl");

      if (!isMounted || !containerRef.current || mapRef.current) return;

      const map = new maplibregl.Map({
        container: containerRef.current,
        style: ACTIVE_MAP_PROVIDER.styleUrl,
        center: initialCenter,
        zoom: initialZoom,
        minZoom: ACTIVE_MAP_PROVIDER.minZoom,
        maxZoom: ACTIVE_MAP_PROVIDER.maxZoom,
        attributionControl: false, // Custom attribution added below for clean layout
      });

      // Add standard zoom & rotation controls to bottom-right
      map.addControl(new maplibregl.NavigationControl({ showCompass: false }), "bottom-right");

      // Add required attribution control
      map.addControl(
        new maplibregl.AttributionControl({
          compact: false,
          customAttribution: ACTIVE_MAP_PROVIDER.attribution,
        }),
        "bottom-right"
      );

      mapRef.current = map;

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
        emitViewport();
      });
    }

    void initMap();

    return () => {
      isMounted = false;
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
  }, [isClient, initialCenter, initialZoom, onViewportChange]);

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

        const pinColor = isProduct ? "#0d9488" : "#6366f1"; // teal-600 vs indigo-500
        const strokeColor = isSelected ? "#000000" : "#ffffff";
        const pinSize = isSelected ? 38 : 30;

        // Custom responsive DOM marker element
        const el = document.createElement("div");
        el.className = "custom-marketplace-marker";
        el.style.width = `${pinSize}px`;
        el.style.height = `${pinSize}px`;
        el.style.cursor = "pointer";

        el.innerHTML = `
          <div class="relative flex items-center justify-center transition-transform duration-200 hover:scale-110" style="width: ${pinSize}px; height: ${pinSize}px;">
            <div style="background-color: ${pinColor}; border: 2px solid ${strokeColor}; width: 100%; height: 100%; border-radius: 9999px; box-shadow: 0 4px 6px -1px rgba(0, 0, 0, 0.1), 0 2px 4px -2px rgba(0, 0, 0, 0.1); display: flex; align-items: center; justify-content: center; color: white;">
              ${
                isProduct
                  ? `<svg xmlns="http://www.w3.org/2000/svg" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M6 2 3 6v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V6l-3-4Z"/><path d="M3 6h18"/><path d="M16 10a4 4 0 0 1-8 0"/></svg>`
                  : `<svg xmlns="http://www.w3.org/2000/svg" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.77-3.77a6 6 0 0 1-7.94 7.94l-6.91 6.91a2.12 2.12 0 0 1-3-3l6.91-6.91a6 6 0 0 1 7.94-7.94l-3.76 3.76z"/></svg>`
              }
            </div>
            ${
              isApproximate
                ? `<span style="position: absolute; bottom: -2px; right: -2px; width: 10px; height: 10px; border-radius: 9999px; background-color: #f59e0b; border: 1.5px solid white;" title="Approximate City Area"></span>`
                : ""
            }
          </div>
        `;

        // Popup HTML with image, title, seller, and precision status
        const mediaUrl = publicMediaUrl(item.primary_media_path, "thumb");
        const priceDisplay = item.amount ? formatNaira(Number(item.amount)) : "";
        const href = item.entity_type === "product" ? `/product/${item.slug}` : `/service/${item.slug}`;

        const popupContent = `
          <div style="font-family: inherit; font-size: 12px; width: 220px; padding: 4px; text-align: left;">
            ${
              mediaUrl
                ? `<div style="height: 100px; width: 100%; overflow: hidden; border-radius: 8px; background-color: #f3f4f6; margin-bottom: 8px;">
                     <img src="${mediaUrl}" alt="${item.title}" style="height: 100%; width: 100%; object-fit: cover;" />
                   </div>`
                : ""
            }
            <div style="display: flex; align-items: center; gap: 6px; margin-bottom: 4px;">
              <span style="font-size: 10px; font-weight: 700; text-transform: uppercase; letter-spacing: 0.05em; padding: 2px 6px; border-radius: 4px; ${
                isProduct ? "background-color: #f0fdfa; color: #0f766e;" : "background-color: #eef2ff; color: #4338ca;"
              }">
                ${item.entity_type}
              </span>
              ${
                isApproximate
                  ? `<span style="font-size: 10px; font-weight: 600; color: #b45309; background-color: #fffbeb; padding: 2px 6px; border-radius: 4px; border: 1px solid #fde68a;">
                       Approx. City
                     </span>`
                  : `<span style="font-size: 10px; font-weight: 600; color: #047857; background-color: #ecfdf5; padding: 2px 6px; border-radius: 4px;">
                       Exact Location
                     </span>`
              }
            </div>
            <a href="${href}" style="font-weight: 600; font-size: 12px; line-height: 1.3; color: #111827; text-decoration: none; display: block; margin-bottom: 4px;">
              ${item.title}
            </a>
            ${
              priceDisplay
                ? `<p style="font-weight: 700; font-size: 13px; color: #0f766e; margin: 0 0 4px 0;">
                     ${priceDisplay} ${item.price_unit ? `<span style="font-size: 10px; font-weight: 400; color: #6b7280;">/${item.price_unit}</span>` : ""}
                   </p>`
                : ""
            }
            <div style="display: flex; align-items: center; justify-content: space-between; font-size: 11px; color: #6b7280; border-top: 1px solid #f3f4f6; padding-top: 4px; margin-top: 4px;">
              <span style="font-weight: 500; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; max-width: 110px;">${item.seller_name || "Zitro Verified"}</span>
              <span style="overflow: hidden; text-overflow: ellipsis; white-space: nowrap;">${item.city || "Nigeria"}</span>
            </div>
          </div>
        `;

        const popup = new maplibregl.Popup({
          offset: [0, -pinSize / 2],
          closeButton: true,
          maxWidth: "260px",
          className: "custom-marketplace-popup",
        }).setHTML(popupContent);

        el.addEventListener("click", () => {
          if (onSelectItem) onSelectItem(item);
        });

        // MapLibre uses [lng, lat]
        const marker = new maplibregl.Marker({ element: el })
          .setLngLat([item.lng!, item.lat!])
          .setPopup(popup)
          .addTo(mapRef.current);

        markersRef.current.push(marker);
      });
    }

    void renderMarkers();

    return () => {
      isMounted = false;
    };
  }, [items, selectedId, onSelectItem]);

  // Recenter to User's Geolocation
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
  }, []);

  return (
    <div className={`relative overflow-hidden rounded-2xl border bg-muted/30 shadow-inner ${className}`}>
      {/* Map Canvas Container */}
      <div ref={containerRef} className="h-full w-full z-0" />

      {/* Control Overlay Buttons */}
      <div className="absolute left-3 top-3 z-10 flex flex-col gap-2">
        <button
          type="button"
          onClick={handleRecenterToUser}
          disabled={geoLocating}
          title="Recenter to my location"
          aria-label="Recenter to my location"
          className="flex items-center gap-1.5 rounded-full border bg-background/95 px-3 py-1.5 text-xs font-semibold shadow-sm backdrop-blur transition hover:bg-background active:scale-95 disabled:opacity-50"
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
