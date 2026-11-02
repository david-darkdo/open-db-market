import React, { useEffect, useRef, useState, useCallback } from "react";
import type { LocationFeedV2Item } from "@/lib/search.functions";
import { Locate, Navigation, MapPin, Layers, AlertCircle, ShoppingBag, Wrench } from "lucide-react";
import { publicMediaUrl, formatNaira } from "@/lib/format";

// Import Leaflet styles
import "leaflet/dist/leaflet.css";

export interface MapBounds {
  minLat: number;
  maxLat: number;
  minLng: number;
  maxLng: number;
  center: [number, number];
  zoom: number;
}

export interface MarketplaceMapProps {
  items: LocationFeedV2Item[];
  selectedId?: string | null;
  onSelectItem?: (item: LocationFeedV2Item) => void;
  onViewportChange?: (bounds: MapBounds) => void;
  initialCenter?: [number, number];
  initialZoom?: number;
  className?: string;
}

const DEFAULT_CENTER: [number, number] = [9.0765, 7.3986]; // Abuja / Nigeria Centre
const DEFAULT_ZOOM = 11;

export function MarketplaceMap({
  items,
  selectedId,
  onSelectItem,
  onViewportChange,
  initialCenter = DEFAULT_CENTER,
  initialZoom = DEFAULT_ZOOM,
  className = "h-[420px] w-full",
}: MarketplaceMapProps) {
  const containerRef = useRef<HTMLDivElement | null>(null);
  const mapRef = useRef<any>(null);
  const markersLayerRef = useRef<any>(null);
  const userMarkerRef = useRef<any>(null);
  const debounceTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const [isClient, setIsClient] = useState(false);
  const [geoLocating, setGeoLocating] = useState(false);
  const [geoError, setGeoError] = useState<string | null>(null);
  const [userCoords, setUserCoords] = useState<[number, number] | null>(null);

  // Mount only on client to ensure zero SSR collision
  useEffect(() => {
    setIsClient(true);
  }, []);

  // Initialize Map
  useEffect(() => {
    if (!isClient || !containerRef.current || mapRef.current) return;

    let isMounted = true;

    async function initMap() {
      const L = await import("leaflet");

      if (!isMounted || !containerRef.current || mapRef.current) return;

      const map = L.map(containerRef.current, {
        center: initialCenter,
        zoom: initialZoom,
        zoomControl: false,
        attributionControl: true,
      });

      // Free, high-performance CartoDB Positron tiles ($0 cost, zero API keys required)
      L.tileLayer("https://{s}.basemaps.cartocdn.com/light_all/{z}/{x}/{y}{r}.png", {
        attribution:
          '&copy; <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noreferrer">OpenStreetMap</a> contributors &copy; <a href="https://carto.com/attributions" target="_blank" rel="noreferrer">CARTO</a>',
        subdomains: "abcd",
        maxZoom: 19,
      }).addTo(map);

      // Add Zoom Control to bottom-right
      L.control.zoom({ position: "bottomright" }).addTo(map);

      // Create Layer Group for inventory markers
      const markersLayer = L.layerGroup().addTo(map);
      markersLayerRef.current = markersLayer;
      mapRef.current = map;

      // Handle viewport change with debounce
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

      // Initial viewport emit
      emitViewport();
    }

    void initMap();

    return () => {
      isMounted = false;
      if (debounceTimerRef.current) clearTimeout(debounceTimerRef.current);
      if (mapRef.current) {
        mapRef.current.remove();
        mapRef.current = null;
      }
    };
  }, [isClient, initialCenter, initialZoom, onViewportChange]);

  // Update Markers when items or selectedId changes
  useEffect(() => {
    if (!mapRef.current || !markersLayerRef.current) return;

    let isMounted = true;

    async function renderMarkers() {
      const L = await import("leaflet");
      if (!isMounted || !markersLayerRef.current) return;

      markersLayerRef.current.clearLayers();

      const validItems = items.filter(
        (i) => typeof i.lat === "number" && typeof i.lng === "number" && !isNaN(i.lat) && !isNaN(i.lng)
      );

      validItems.forEach((item) => {
        const isSelected = selectedId === item.id;
        const isProduct = item.entity_type === "product";
        const isApproximate = item.location_precision === "approximate_city";

        // Custom responsive SVG pin
        const pinColor = isProduct ? "#0d9488" : "#6366f1"; // teal-600 vs indigo-500
        const strokeColor = isSelected ? "#000000" : "#ffffff";
        const pinSize = isSelected ? 38 : 30;

        const iconHtml = `
          <div class="relative flex items-center justify-center cursor-pointer transition-transform duration-200 hover:scale-110" style="width: ${pinSize}px; height: ${pinSize}px;">
            <div style="background-color: ${pinColor}; border: 2px solid ${strokeColor};" class="size-full rounded-full shadow-md flex items-center justify-center text-white">
              ${isProduct ? `
                <svg xmlns="http://www.w3.org/2000/svg" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">
                  <path d="M6 2 3 6v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V6l-3-4Z"/><path d="M3 6h18"/><path d="M16 10a4 4 0 0 1-8 0"/>
                </svg>
              ` : `
                <svg xmlns="http://www.w3.org/2000/svg" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">
                  <path d="M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.77-3.77a6 6 0 0 1-7.94 7.94l-6.91 6.91a2.12 2.12 0 0 1-3-3l6.91-6.91a6 6 0 0 1 7.94-7.94l-3.76 3.76z"/>
                </svg>
              `}
            </div>
            ${isApproximate ? `
              <span class="absolute -bottom-1 -right-1 size-2.5 rounded-full bg-amber-400 border border-white" title="Approximate City Area"></span>
            ` : ""}
          </div>
        `;

        const customIcon = L.divIcon({
          html: iconHtml,
          className: "custom-marketplace-marker",
          iconSize: [pinSize, pinSize],
          iconAnchor: [pinSize / 2, pinSize / 2],
          popupAnchor: [0, -pinSize / 2],
        });

        const marker = L.marker([item.lat!, item.lng!], { icon: customIcon });

        // Popup HTML with image, title, seller, and precision status
        const mediaUrl = publicMediaUrl(item.primary_media_path, "thumb");
        const priceDisplay = item.amount ? formatNaira(Number(item.amount)) : "";
        const href = item.entity_type === "product" ? `/product/${item.slug}` : `/service/${item.slug}`;

        const popupContent = `
          <div style="font-family: inherit;" class="w-56 p-1 text-left">
            ${mediaUrl ? `
              <div class="h-28 w-full overflow-hidden rounded bg-gray-100 mb-2">
                <img src="${mediaUrl}" alt="${item.title}" class="h-full w-full object-cover" />
              </div>
            ` : ""}
            <div class="flex items-center gap-1.5 mb-1">
              <span class="text-[10px] font-bold uppercase tracking-wider px-1.5 py-0.5 rounded ${
                isProduct ? "bg-teal-50 text-teal-700" : "bg-indigo-50 text-indigo-700"
              }">
                ${item.entity_type}
              </span>
              ${isApproximate ? `
                <span class="text-[10px] font-medium text-amber-600 bg-amber-50 px-1.5 py-0.5 rounded">
                  Approx. City
                </span>
              ` : `
                <span class="text-[10px] font-medium text-emerald-600 bg-emerald-50 px-1.5 py-0.5 rounded">
                  Exact Location
                </span>
              `}
            </div>
            <a href="${href}" class="font-semibold text-xs leading-snug line-clamp-2 text-gray-900 hover:text-teal-600 hover:underline block mb-1">
              ${item.title}
            </a>
            ${priceDisplay ? `
              <p class="font-bold text-sm text-teal-700 mb-1">
                ${priceDisplay} ${item.price_unit ? `<span class="text-[10px] font-normal text-gray-500">/${item.price_unit}</span>` : ""}
              </p>
            ` : ""}
            <div class="flex items-center justify-between text-[11px] text-gray-500 border-t pt-1 mt-1">
              <span class="truncate max-w-[120px] font-medium">${item.seller_name || "Zitro Verified"}</span>
              <span class="truncate">${item.city || "Abuja"}</span>
            </div>
          </div>
        `;

        marker.bindPopup(popupContent, { maxWidth: 260, className: "rounded-xl shadow-lg" });

        marker.on("click", () => {
          if (onSelectItem) onSelectItem(item);
        });

        marker.addTo(markersLayerRef.current);
      });
    }

    void renderMarkers();

    return () => {
      isMounted = false;
    };
  }, [items, selectedId, onSelectItem]);

  // Geolocation Handler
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
        setUserCoords([lat, lng]);

        if (mapRef.current) {
          mapRef.current.flyTo([lat, lng], 13, { duration: 1.2 });

          // Render or update user position pin
          const L = await import("leaflet");
          if (userMarkerRef.current) {
            userMarkerRef.current.setLatLng([lat, lng]);
          } else {
            const userIcon = L.divIcon({
              html: `
                <div class="relative flex items-center justify-center size-6">
                  <div class="absolute size-6 rounded-full bg-blue-400 animate-ping opacity-75"></div>
                  <div class="size-4 rounded-full bg-blue-600 border-2 border-white shadow-md"></div>
                </div>
              `,
              className: "user-loc-marker",
              iconSize: [24, 24],
              iconAnchor: [12, 12],
            });
            userMarkerRef.current = L.marker([lat, lng], { icon: userIcon }).addTo(mapRef.current);
          }
        }
      },
      (err) => {
        setGeoLocating(false);
        setGeoError(err.message || "Unable to acquire current location");
        // Smoothly fall back to Abuja centre
        if (mapRef.current) {
          mapRef.current.flyTo(DEFAULT_CENTER, DEFAULT_ZOOM, { duration: 1.0 });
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
          <span>Approx. City Centre</span>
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
