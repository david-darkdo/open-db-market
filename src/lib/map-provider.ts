/**
 * Zitro Market — Map Provider Configuration & Abstraction
 *
 * Configurable vector and hybrid satellite map provider abstraction.
 * - Standard Map: OpenFreeMap Liberty (rich full-color vector cartography: roads, cities, states, water).
 * - Satellite Hybrid: Esri World Imagery (high-resolution aerial photography showing real houses & buildings
 *   with reference boundaries and city/state labels).
 * - Zero API keys, zero monthly subscription fees, and 100% compliant with commercial use.
 *
 * Official providers:
 * - OpenFreeMap: https://openfreemap.org/ (BSD/ODbL)
 * - Esri World Imagery: https://www.arcgis.com/home/item.html?id=10df2279f9684e4a9f6a7f08febac2a9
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
