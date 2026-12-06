/**
 * Zitro Market — Map Provider Configuration & Abstraction
 *
 * Configurable vector and hybrid satellite map provider abstraction.
 * - Active standard map: OpenFreeMap Liberty (roads, cities, boundaries and place labels).
 * - Optional satellite hybrid: Esri World Imagery with a reference-label overlay.
 *
 * Licensing / operations:
 * - OpenFreeMap public tiles currently permit commercial use and require attribution.
 *   The public service is provided as-is without an SLA; retain a provider fallback plan.
 * - OpenFreeMap styles are MIT-licensed; underlying map data is OpenStreetMap/ODbL.
 * - Esri services have separate ArcGIS Online terms and attribution requirements; do not
 *   assume unlimited or unrestricted commercial use for the optional satellite layer.
 *
 * Official references:
 * - OpenFreeMap: https://openfreemap.org/ and https://openfreemap.org/tos/
 * - OpenStreetMap attribution: https://www.openstreetmap.org/copyright
 * - Esri World Imagery attribution: https://support.esri.com/en-us/knowledge-base/what-is-the-correct-way-to-cite-an-arcgis-online-basema-000012040
 */

export interface MapProviderConfig {
  id: string;
  name: string;
  styleUrl: string | Record<string, any>;
  attribution: string;
  defaultCenter: [number, number]; // [longitude, latitude] for MapLibre
  defaultZoom: number;
  minZoom: number;
  maxZoom: number;
}

/** Full-color OpenFreeMap Liberty style with 111 layers: prominent roads, blue water, green parks, city & state labels */
export const OPENFREEMAP_LIBERTY: MapProviderConfig = {
  id: 'openfreemap-liberty',
  name: 'OpenFreeMap Liberty (Full Color)',
  styleUrl: 'https://tiles.openfreemap.org/styles/liberty',
  attribution:
    'Map data &copy; <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noreferrer">OpenStreetMap</a> contributors, Style &copy; <a href="https://openfreemap.org" target="_blank" rel="noreferrer">OpenFreeMap</a> (<a href="https://openmaptiles.org" target="_blank" rel="noreferrer">OpenMapTiles</a>)',
  defaultCenter: [7.3986, 9.0765], // Abuja, Nigeria
  defaultZoom: 11,
  minZoom: 2,
  maxZoom: 19,
};

/** High-resolution satellite aerial photography with reference labels overlay */
export const ESRI_SATELLITE_HYBRID: MapProviderConfig = {
  id: 'esri-satellite-hybrid',
  name: 'Esri World Imagery (Satellite Hybrid)',
  styleUrl: {
    version: 8,
    sources: {
      'esri-satellite': {
        type: 'raster',
        tiles: [
          'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
        ],
        tileSize: 256,
        maxzoom: 19,
        attribution: 'Source: Esri, Maxar, Earthstar Geographics, and the GIS User Community',
      },
      'esri-boundaries': {
        type: 'raster',
        tiles: [
          'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}',
        ],
        tileSize: 256,
        maxzoom: 19,
      },
    },
    layers: [
      {
        id: 'esri-satellite-layer',
        type: 'raster',
        source: 'esri-satellite',
      },
      {
        id: 'esri-boundaries-layer',
        type: 'raster',
        source: 'esri-boundaries',
      },
    ],
  },
  attribution: 'Source: Esri, Maxar, Earthstar Geographics, and the GIS User Community',
  defaultCenter: [7.3986, 9.0765], // Abuja, Nigeria
  defaultZoom: 11,
  minZoom: 2,
  maxZoom: 19,
};

/** Grayscale Positron theme preserved for backwards compatibility */
export const OPENFREEMAP_POSITRON: MapProviderConfig = {
  id: 'openfreemap-positron',
  name: 'OpenFreeMap Positron Vector',
  styleUrl: 'https://tiles.openfreemap.org/styles/positron',
  attribution:
    'Map data &copy; <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noreferrer">OpenStreetMap</a> contributors, Style &copy; <a href="https://openfreemap.org" target="_blank" rel="noreferrer">OpenFreeMap</a> (<a href="https://openmaptiles.org" target="_blank" rel="noreferrer">OpenMapTiles</a>)',
  defaultCenter: [7.3986, 9.0765],
  defaultZoom: 11,
  minZoom: 2,
  maxZoom: 19,
};

// Active default provider: OpenFreeMap Liberty full-color standard map
export const ACTIVE_MAP_PROVIDER: MapProviderConfig = OPENFREEMAP_LIBERTY;

/** Neutral worldwide viewport fallback when no discovery location is resolved. */
export const WORLDWIDE_MAP_VIEW: { center: [number, number]; zoom: number } = {
  center: [10, 15],
  zoom: 2,
};

/**
 * Resolve dynamic map initial center ([lng, lat]) and zoom from canonical discovery location.
 * Falls back to neutral worldwide view when no location or coordinates exist.
 */
export function resolveDynamicMapView(loc: {
  entity_type?: string | null;
  latitude?: number | null;
  longitude?: number | null;
} | null | undefined): { center: [number, number]; zoom: number } {
  if (
    !loc ||
    loc.entity_type === 'worldwide' ||
    typeof loc.latitude !== 'number' ||
    typeof loc.longitude !== 'number' ||
    !Number.isFinite(loc.latitude) ||
    !Number.isFinite(loc.longitude)
  ) {
    return WORLDWIDE_MAP_VIEW;
  }

  const zoom =
    loc.entity_type === 'locality'
      ? 13
      : loc.entity_type === 'city'
        ? 11
        : loc.entity_type === 'region'
          ? 7
          : 5;

  return {
    center: [loc.longitude, loc.latitude],
    zoom,
  };
}
