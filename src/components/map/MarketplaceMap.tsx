import React, { useEffect, useRef, useState, useCallback, useMemo } from "react";
import type { LocationFeedV2Item } from "@/lib/search.functions";
import { Locate, AlertCircle, X, ExternalLink, MapPin } from "lucide-react";
import { publicMediaUrl, formatMoney } from "@/lib/format";
import { formatCanonicalPlaceLabel } from "@/lib/geo-contract";
import { useDiscoveryLocation } from "@/lib/discovery-location";
import {
  ACTIVE_MAP_PROVIDER,
  OPENFREEMAP_LIBERTY,
  ESRI_SATELLITE_HYBRID,
  resolveDynamicMapView,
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
  radiusKm?: number | null;
  onRadiusChange?: (radiusKm: number | null) => void;
  initialCenter?: [number, number]; // [lng, lat]
  initialZoom?: number;
  className?: string;
}

const CLUSTER_SOURCE_ID = "zitro-listings-geojson";
const RADIUS_OPTIONS: Array<{ label: string; value: number | null }> = [
  { label: "Map area", value: null },
  { label: "10 km", value: 10 },
  { label: "25 km", value: 25 },
  { label: "50 km", value: 50 },
  { label: "100 km", value: 100 },
];

function escapeHtml(raw: string): string {
  return String(raw)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function isExactPrecision(p: string | null | undefined): boolean {
  return p === "exact_entity" || p === "exact_storefront";
}

function buildItemDetailPath(item: LocationFeedV2Item): string {
  return item.entity_type === "service" ? `/service/${item.slug}` : `/p/${item.slug}`;
}

function formatMapPlace(item: LocationFeedV2Item): string {
  return (
    formatCanonicalPlaceLabel({
      city: item.city,
      region: item.state,
      countryCode: item.country_code,
    }) || "Location unspecified"
  );
}

function formatMapPrice(item: LocationFeedV2Item): string {
  if (item.amount === null || item.amount === undefined) return "Contact Seller";
  const formatted = formatMoney(item.amount, item.currency_code);
  if (formatted === "Price on request") return "Contact Seller";
  return `${item.is_starting_price ? "From " : ""}${formatted}`;
}

function buildGeoJsonFeatureCollection(validItems: LocationFeedV2Item[]) {
  return {
    type: "FeatureCollection" as const,
    features: validItems.map((item) => ({
      type: "Feature" as const,
      geometry: {
        type: "Point" as const,
        coordinates: [Number(item.lng), Number(item.lat)],
      },
      properties: {
        id: item.id,
        entity_type: item.entity_type,
        exact: isExactPrecision(item.location_precision) ? 1 : 0,
      },
    })),
  };
}

export function MarketplaceMap({
  items,
  selectedId,
  onSelectItem,
  onViewportChange,
  onUserLocation,
  radiusKm = null,
  onRadiusChange,
  initialCenter,
  initialZoom,
  className = "h-[420px] w-full",
}: MarketplaceMapProps) {
  const { location: discLoc, flags: geoFlags } = useDiscoveryLocation();
  const useMapV2 = geoFlags.ff_geo_map_v2;

  const resolvedInitialView = useMemo(() => {
    if (initialCenter && typeof initialZoom === "number") {
      return { center: initialCenter, zoom: initialZoom };
    }
    if (useMapV2) {
      return resolveDynamicMapView(discLoc);
    }
    return {
      center: initialCenter ?? ACTIVE_MAP_PROVIDER.defaultCenter,
      zoom: initialZoom ?? ACTIVE_MAP_PROVIDER.defaultZoom,
    };
  }, [initialCenter, initialZoom, useMapV2, discLoc]);

  const containerRef = useRef<HTMLDivElement | null>(null);
  const mapRef = useRef<any>(null);
  const markersRef = useRef<any[]>([]);
  const activePopupRef = useRef<any>(null);
  const userMarkerRef = useRef<any>(null);
  const debounceTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const itemsByIdRef = useRef<Map<string, LocationFeedV2Item>>(new Map());
  const validItemsRef = useRef<LocationFeedV2Item[]>([]);
  const onSelectItemRef = useRef(onSelectItem);
  onSelectItemRef.current = onSelectItem;
  const onUserLocationRef = useRef(onUserLocation);
  onUserLocationRef.current = onUserLocation;

  const [isClient, setIsClient] = useState(false);
  const [activeStyle, setActiveStyle] = useState<"standard" | "satellite">("standard");
  const [geoLocating, setGeoLocating] = useState(false);
  const [geoError, setGeoError] = useState<string | null>(null);
  const [clusterDrawerItems, setClusterDrawerItems] = useState<LocationFeedV2Item[]>([]);
  const [styleVersion, setStyleVersion] = useState(0);

  const validItems = useMemo(
    () =>
      items.filter(
        (i) =>
          typeof i.lat === "number" &&
          typeof i.lng === "number" &&
          Number.isFinite(i.lat) &&
          Number.isFinite(i.lng),
      ),
    [items],
  );

  useEffect(() => {
    validItemsRef.current = validItems;
    const map = new Map<string, LocationFeedV2Item>();
    for (const item of validItems) map.set(item.id, item);
    itemsByIdRef.current = map;
  }, [validItems]);

  useEffect(() => {
    setIsClient(true);
  }, []);

  const openSingleItemPopup = useCallback(async (item: LocationFeedV2Item) => {
    if (!mapRef.current || item.lng === null || item.lat === null) return;
    const maplibregl = await import("maplibre-gl");
    if (activePopupRef.current) {
      activePopupRef.current.remove();
      activePopupRef.current = null;
    }

    const exact = isExactPrecision(item.location_precision);
    const isApproximate = item.location_precision === "approximate_city";
    const thumbUrl = item.primary_media_path ? publicMediaUrl(item.primary_media_path, "thumb") : null;
    const priceText = formatMapPrice(item);
    const placeLabel = formatMapPlace(item);
    const detailHref = buildItemDetailPath(item);
    const distanceHtml =
      typeof item.distance_km === "number" && Number.isFinite(item.distance_km)
        ? `<span class="text-[10px] font-semibold text-primary">· ${item.distance_km.toFixed(1)} km away</span>`
        : "";
    const showroomHtml = item.seller_slug
      ? `<a href="/s/${encodeURIComponent(item.seller_slug)}" class="text-[10px] font-medium text-muted-foreground hover:text-primary underline">Showroom</a>`
      : "";

    const popupContent = document.createElement("div");
    popupContent.className = "p-1 max-w-[235px] text-xs font-sans";
    popupContent.innerHTML = `
      <div class="flex flex-col gap-1.5">
        ${
          thumbUrl
            ? `<div class="aspect-video w-full rounded-md overflow-hidden bg-muted">
                <img src="${escapeHtml(thumbUrl)}" alt="${escapeHtml(item.title)}" class="w-full h-full object-cover" />
              </div>`
            : ""
        }
        <a href="${escapeHtml(detailHref)}" class="font-bold text-foreground text-xs line-clamp-2 hover:text-primary hover:underline">${escapeHtml(item.title)}</a>
        <div class="flex items-center justify-between text-[11px]">
          <span class="font-semibold text-primary">${escapeHtml(priceText)}</span>
          <span class="text-muted-foreground capitalize">${escapeHtml(item.entity_type)}</span>
        </div>
        <div class="flex flex-wrap items-center gap-1 text-[10px] text-muted-foreground">
          <span>${escapeHtml(placeLabel)}</span>
          ${distanceHtml}
          ${
            exact
              ? `<span class="text-emerald-600 font-medium">(exact pin)</span>`
              : isApproximate
                ? `<span class="text-amber-600 font-medium">(approx. city)</span>`
                : `<span class="text-muted-foreground">(unverified)</span>`
          }
        </div>
        <div class="flex items-center justify-between border-t pt-1.5 mt-0.5">
          <a href="${escapeHtml(detailHref)}" class="text-[11px] font-semibold text-primary hover:underline">View details &rarr;</a>
          ${showroomHtml}
        </div>
      </div>
    `;

    const popup = new maplibregl.Popup({
      offset: 18,
      closeButton: true,
      className: "zitro-marker-popup",
    })
      .setLngLat([item.lng, item.lat])
      .setDOMContent(popupContent)
      .addTo(mapRef.current);

    activePopupRef.current = popup;
  }, []);

  // Initialize MapLibre GL map
  useEffect(() => {
    if (!isClient || !containerRef.current || mapRef.current) return;

    let isMounted = true;
    let resizeObserver: ResizeObserver | null = null;

    async function initMap() {
      const maplibregl = await import("maplibre-gl");
      if (!isMounted || !containerRef.current || mapRef.current) return;

      try {
        if (typeof window !== "undefined") {
          maplibregl.setWorkerUrl("/maplibre-gl-worker.mjs");
        }
      } catch {
        maplibregl.setWorkerUrl("https://unpkg.com/maplibre-gl@6.16.0/dist/maplibre-gl-worker.mjs");
      }

      const map = new maplibregl.Map({
        container: containerRef.current,
        style:
          activeStyle === "satellite"
            ? (ESRI_SATELLITE_HYBRID.styleUrl as any)
            : (OPENFREEMAP_LIBERTY.styleUrl as any),
        center: resolvedInitialView.center,
        zoom: resolvedInitialView.zoom,
        minZoom: ACTIVE_MAP_PROVIDER.minZoom,
        maxZoom: ACTIVE_MAP_PROVIDER.maxZoom,
        attributionControl: false,
      });

      map.addControl(new maplibregl.NavigationControl({ showCompass: false }), "bottom-right");
      map.addControl(
        new maplibregl.AttributionControl({
          compact: true,
          customAttribution: [OPENFREEMAP_LIBERTY.attribution, ESRI_SATELLITE_HYBRID.attribution],
        }),
        "bottom-right",
      );

      map.on("error", (e) => {
        console.warn("MapLibre tile/style event:", e?.error?.message || e);
      });

      mapRef.current = map;

      if (typeof ResizeObserver !== "undefined" && containerRef.current) {
        resizeObserver = new ResizeObserver(() => {
          if (mapRef.current) mapRef.current.resize();
        });
        resizeObserver.observe(containerRef.current);
      }

      const emitViewport = () => {
        if (!onViewportChange) return;
        if (debounceTimerRef.current) clearTimeout(debounceTimerRef.current);

        debounceTimerRef.current = setTimeout(() => {
          if (!mapRef.current) return;
          const bounds = mapRef.current.getBounds();
          const center = mapRef.current.getCenter();
          const zoom = mapRef.current.getZoom();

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

      map.on("style.load", () => {
        setStyleVersion((v) => v + 1);
      });

      map.on("load", () => {
        map.resize();
        setStyleVersion((v) => v + 1);
        emitViewport();

        // Reuse an already-granted browser geolocation permission without ever prompting on page load.
        if (typeof navigator !== "undefined" && navigator.geolocation && navigator.permissions?.query) {
          void navigator.permissions
            .query({ name: "geolocation" as PermissionName })
            .then((permission) => {
              if (permission.state !== "granted" || !isMounted) return;
              navigator.geolocation.getCurrentPosition(
                (position) => {
                  if (!isMounted || !mapRef.current) return;
                  const lng = position.coords.longitude;
                  const lat = position.coords.latitude;
                  onUserLocationRef.current?.({ latitude: lat, longitude: lng });
                  map.flyTo({ center: [lng, lat], zoom: Math.max(map.getZoom(), 12), duration: 900 });
                  if (userMarkerRef.current) {
                    userMarkerRef.current.setLngLat([lng, lat]);
                  } else {
                    const el = document.createElement("div");
                    el.className = "user-location-marker";
                    el.setAttribute("aria-label", "Your current location");
                    el.innerHTML =
                      '<div class="relative flex items-center justify-center size-6"><div class="absolute size-6 rounded-full bg-blue-400 animate-ping opacity-75"></div><div class="size-4 rounded-full bg-blue-600 border-2 border-white shadow-md"></div></div>';
                    userMarkerRef.current = new maplibregl.Marker({ element: el }).setLngLat([lng, lat]).addTo(map);
                  }
                },
                () => undefined,
                { timeout: 8000, enableHighAccuracy: false, maximumAge: 300000 },
              );
            })
            .catch(() => undefined);
        }
      });
    }

    void initMap();

    return () => {
      isMounted = false;
      if (resizeObserver) resizeObserver.disconnect();
      if (debounceTimerRef.current) clearTimeout(debounceTimerRef.current);
      if (activePopupRef.current) {
        activePopupRef.current.remove();
        activePopupRef.current = null;
      }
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
  }, [isClient]);

  // Smoothly fly map when discovery location changes under ff_geo_map_v2
  useEffect(() => {
    if (!useMapV2 || !mapRef.current) return;
    if (discLoc.entity_type !== "worldwide" && discLoc.latitude !== null && discLoc.longitude !== null) {
      const target = resolveDynamicMapView(discLoc);
      mapRef.current.flyTo({ center: target.center, zoom: target.zoom, duration: 900 });
    }
  }, [useMapV2, discLoc.entity_id, discLoc.entity_type, discLoc.latitude, discLoc.longitude]);

  const handleToggleStyle = useCallback((style: "standard" | "satellite") => {
    setActiveStyle(style);
    if (mapRef.current) {
      const target =
        style === "satellite"
          ? (ESRI_SATELLITE_HYBRID.styleUrl as any)
          : (OPENFREEMAP_LIBERTY.styleUrl as any);
      mapRef.current.setStyle(target);
    }
  }, []);

  // Render GeoJSON Clustered Layers (Map v2) OR Legacy DOM Markers (Map v1 fallback)
  useEffect(() => {
    const map = mapRef.current;
    if (!map) return;

    if (useMapV2) {
      // Clean up any legacy DOM markers
      markersRef.current.forEach((m) => m.remove());
      markersRef.current = [];

      if (!map.isStyleLoaded()) return;

      const fc = buildGeoJsonFeatureCollection(validItems);
      const existingSource = map.getSource(CLUSTER_SOURCE_ID);

      if (existingSource) {
        existingSource.setData(fc);
        return;
      }

      map.addSource(CLUSTER_SOURCE_ID, {
        type: "geojson",
        data: fc,
        cluster: true,
        clusterMaxZoom: 14,
        clusterRadius: 48,
      });

      map.addLayer({
        id: "zitro-clusters",
        type: "circle",
        source: CLUSTER_SOURCE_ID,
        filter: ["has", "point_count"],
        paint: {
          "circle-color": ["step", ["get", "point_count"], "#0d9488", 20, "#0f766e", 80, "#115e59"],
          "circle-radius": ["step", ["get", "point_count"], 18, 20, 23, 80, 28],
          "circle-stroke-width": 2,
          "circle-stroke-color": "#ffffff",
        },
      });

      map.addLayer({
        id: "zitro-cluster-count",
        type: "symbol",
        source: CLUSTER_SOURCE_ID,
        filter: ["has", "point_count"],
        layout: {
          "text-field": ["get", "point_count_abbreviated"],
          "text-size": 12,
          "text-font": ["Noto Sans Bold"],
        },
        paint: {
          "text-color": "#ffffff",
        },
      });

      map.addLayer({
        id: "zitro-unclustered-point",
        type: "circle",
        source: CLUSTER_SOURCE_ID,
        filter: ["!", ["has", "point_count"]],
        paint: {
          "circle-color": [
            "match",
            ["get", "entity_type"],
            "service",
            "#6366f1",
            "#0d9488",
          ],
          "circle-radius": 8,
          "circle-stroke-width": 2,
          "circle-stroke-color": [
            "case",
            ["==", ["get", "exact"], 1],
            "#ffffff",
            "#fbbf24",
          ],
        },
      });

      // Cluster click: open overlapping-pin drawer if co-located (no jitter!), else zoom in smoothly
      map.on("click", "zitro-clusters", (e: any) => {
        const features = map.queryRenderedFeatures(e.point, { layers: ["zitro-clusters"] });
        const cluster = features?.[0];
        if (!cluster) return;
        const clusterId = cluster.properties?.cluster_id;
        const pointCount = Number(cluster.properties?.point_count ?? 0);
        const src = map.getSource(CLUSTER_SOURCE_ID);
        if (!src) return;

        src.getClusterLeaves(clusterId, Math.min(pointCount, 50), 0, (err: any, leaves: any[]) => {
          if (err || !Array.isArray(leaves) || leaves.length === 0) return;

          const matched = leaves
            .map((leaf) => itemsByIdRef.current.get(String(leaf.properties?.id)))
            .filter((x): x is LocationFeedV2Item => Boolean(x));

          // Check if all leaves share the same coordinate (e.g. approximate city centroid) or map is already zoomed in
          const firstLat = matched[0]?.lat;
          const firstLng = matched[0]?.lng;
          const allColocated = matched.every(
            (m) =>
              firstLat !== null &&
              firstLng !== null &&
              Math.abs((m.lat ?? 0) - firstLat) < 0.0005 &&
              Math.abs((m.lng ?? 0) - firstLng) < 0.0005,
          );

          if (allColocated || map.getZoom() >= 13) {
            setClusterDrawerItems(matched);
            return;
          }

          src.getClusterExpansionZoom(clusterId, (zoomErr: any, zoom: number) => {
            if (zoomErr) {
              setClusterDrawerItems(matched);
              return;
            }
            const coords = (cluster.geometry as any)?.coordinates;
            if (Array.isArray(coords) && coords.length === 2) {
              map.easeTo({ center: coords as [number, number], zoom: Math.min(zoom, 15) });
            }
          });
        });
      });

      map.on("click", "zitro-unclustered-point", (e: any) => {
        const feature = e.features?.[0];
        const id = feature?.properties?.id ? String(feature.properties.id) : null;
        if (!id) return;
        const clicked = itemsByIdRef.current.get(id);
        if (!clicked) return;

        // If multiple items share exact same coordinate at high zoom, show overlapping drawer
        const colocated = validItemsRef.current.filter(
          (i) =>
            clicked.lat !== null &&
            clicked.lng !== null &&
            Math.abs((i.lat ?? 0) - clicked.lat) < 0.0005 &&
            Math.abs((i.lng ?? 0) - clicked.lng) < 0.0005,
        );
        if (colocated.length > 1) {
          setClusterDrawerItems(colocated);
        } else {
          setClusterDrawerItems([]);
          void openSingleItemPopup(clicked);
        }
        onSelectItemRef.current?.(clicked);
      });

      map.on("mouseenter", "zitro-clusters", () => {
        map.getCanvas().style.cursor = "pointer";
      });
      map.on("mouseleave", "zitro-clusters", () => {
        map.getCanvas().style.cursor = "";
      });
      map.on("mouseenter", "zitro-unclustered-point", () => {
        map.getCanvas().style.cursor = "pointer";
      });
      map.on("mouseleave", "zitro-unclustered-point", () => {
        map.getCanvas().style.cursor = "";
      });
      return;
    }

    // Legacy marker rendering (when ff_geo_map_v2 is false), upgraded to international currency & safe links
    let isMounted = true;
    async function renderLegacyMarkers() {
      const maplibregl = await import("maplibre-gl");
      if (!isMounted || !mapRef.current) return;

      markersRef.current.forEach((m) => m.remove());
      markersRef.current = [];

      validItems.forEach((item) => {
        const isSelected = selectedId === item.id;
        const isProduct = item.entity_type === "product";
        const exact = isExactPrecision(item.location_precision);
        const pinColor = isProduct ? "#0d9488" : "#6366f1";
        const ringClass = isSelected
          ? "ring-4 ring-primary shadow-xl scale-125 z-30"
          : !exact
            ? "border-2 border-dashed border-amber-400 opacity-90"
            : "border-2 border-white shadow-md";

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
        el.title = `${item.title} — ${formatMapPlace(item)}${!exact ? " (Approx. City Area)" : ""}`;
        el.innerHTML = isProduct
          ? `<svg xmlns="http://www.w3.org/2000/svg" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"><path d="M6 2 3 6v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V6l-3-4Z"/><path d="M3 6h18"/><path d="M16 10a4 4 0 0 1-8 0"/></svg>`
          : `<svg xmlns="http://www.w3.org/2000/svg" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"><path d="M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.77-3.77a6 6 0 0 1-7.94 7.94l-6.91 6.91a2.12 2.12 0 0 1-3-3l6.91-6.91a6 6 0 0 1 7.94-7.94l-3.76 3.76z"/></svg>`;

        const marker = new maplibregl.Marker({ element: el })
          .setLngLat([item.lng!, item.lat!])
          .addTo(mapRef.current);

        el.addEventListener("click", () => {
          void openSingleItemPopup(item);
          onSelectItemRef.current?.(item);
        });

        markersRef.current.push(marker);
      });
    }

    void renderLegacyMarkers();
    return () => {
      isMounted = false;
    };
  }, [validItems, selectedId, useMapV2, styleVersion, openSingleItemPopup]);

  // Recenter to User's GPS Location (explicit click only)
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
        onUserLocationRef.current?.({ latitude: lat, longitude: lng });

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
      },
      { timeout: 8000, enableHighAccuracy: false },
    );
  }, []);

  return (
    <div className={`relative overflow-hidden rounded-2xl border bg-muted/30 shadow-inner ${className}`}>
      {/* Map Canvas Container */}
      <div ref={containerRef} className="h-full w-full z-0" />

      {/* Control Overlay: Style Toggle + Geolocation + Optional Radius */}
      <div className="absolute left-3 top-3 z-10 flex flex-wrap items-center gap-2">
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

        {useMapV2 && onRadiusChange && (
          <div className="inline-flex items-center rounded-full border bg-background/95 p-0.5 shadow-sm backdrop-blur">
            {RADIUS_OPTIONS.map((opt) => (
              <button
                key={opt.label}
                type="button"
                onClick={() => onRadiusChange(opt.value)}
                className={`rounded-full px-2.5 py-1 text-[11px] font-semibold transition ${
                  radiusKm === opt.value
                    ? "bg-primary text-primary-foreground"
                    : "text-muted-foreground hover:text-foreground"
                }`}
              >
                {opt.label}
              </button>
            ))}
          </div>
        )}
      </div>

      {/* Overlapping / Clustered Pins Drawer */}
      {clusterDrawerItems.length > 0 && (
        <aside
          aria-label="Listings at this location"
          className="absolute bottom-3 right-3 top-14 z-20 flex w-72 max-w-[calc(100%-1.5rem)] flex-col overflow-hidden rounded-xl border bg-background/98 shadow-xl backdrop-blur"
        >
          <div className="flex items-center justify-between border-b px-3 py-2">
            <div className="min-w-0">
              <p className="truncate text-xs font-bold text-foreground">
                {clusterDrawerItems.length} listings in {formatMapPlace(clusterDrawerItems[0])}
              </p>
              <p className="text-[10px] text-muted-foreground">
                {isExactPrecision(clusterDrawerItems[0].location_precision)
                  ? "Verified location pin"
                  : "Approximate city-level area"}
              </p>
            </div>
            <button
              type="button"
              onClick={() => setClusterDrawerItems([])}
              aria-label="Close location listings"
              className="rounded-md p-1 text-muted-foreground hover:bg-secondary hover:text-foreground"
            >
              <X className="size-4" />
            </button>
          </div>
          <div className="flex-1 divide-y overflow-y-auto">
            {clusterDrawerItems.map((item) => {
              const thumb = item.primary_media_path ? publicMediaUrl(item.primary_media_path, "thumb") : null;
              const href = buildItemDetailPath(item);
              return (
                <a
                  key={item.id}
                  href={href}
                  className="flex items-center gap-2.5 p-2.5 transition-colors hover:bg-secondary/60"
                >
                  {thumb ? (
                    <img
                      src={thumb}
                      alt={item.title}
                      className="size-11 shrink-0 rounded-md object-cover bg-muted"
                      loading="lazy"
                    />
                  ) : (
                    <div className="grid size-11 shrink-0 place-items-center rounded-md bg-secondary text-muted-foreground">
                      <MapPin className="size-4" />
                    </div>
                  )}
                  <div className="min-w-0 flex-1">
                    <p className="truncate text-xs font-semibold text-foreground">{item.title}</p>
                    <p className="text-[11px] font-bold text-primary">{formatMapPrice(item)}</p>
                    <p className="truncate text-[10px] text-muted-foreground">
                      {item.seller_name || formatMapPlace(item)}
                      {typeof item.distance_km === "number" ? ` · ${item.distance_km.toFixed(1)} km` : ""}
                    </p>
                  </div>
                  <ExternalLink className="size-3.5 shrink-0 text-muted-foreground" />
                </a>
              );
            })}
          </div>
        </aside>
      )}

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
          <span>{geoError}</span>
        </div>
      )}
    </div>
  );
}
