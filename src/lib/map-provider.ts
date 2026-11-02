/**
 * Zitro Market — Map Provider Configuration & Abstraction
 *
 * Configurable vector map provider abstraction.
 * Primary approved provider: OpenFreeMap (Positron vector basemap).
 * Delivers full geographic vector data (countries, states, cities, roads, streets, water)
 * with zero API keys, no registration, and no billing commitments.
 *
 * Official provider: https://openfreemap.org/
 * Terms of service: https://openfreemap.org/tos/
 */

export interface MapProviderConfig {
  id: string;
  name: string;
  styleUrl: string;
  attribution: string;
  defaultCenter: [number, number]; // [longitude, latitude] for MapLibre
  defaultZoom: number;
  minZoom: number;
  maxZoom: number;
}

export const OPENFREEMAP_POSITRON: MapProviderConfig = {
  id: 'openfreemap-positron',
  name: 'OpenFreeMap Positron Vector',
  styleUrl: 'https://tiles.openfreemap.org/styles/positron',
  attribution:
    'Map data &copy; <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noreferrer">OpenStreetMap</a> contributors, Style &copy; <a href="https://openfreemap.org" target="_blank" rel="noreferrer">OpenFreeMap</a> (<a href="https://openmaptiles.org" target="_blank" rel="noreferrer">OpenMapTiles</a>)',
  // Abuja, Nigeria centre coordinates in [longitude, latitude] format
  defaultCenter: [7.3986, 9.0765],
  defaultZoom: 11,
  minZoom: 2,
  maxZoom: 19,
};

// Active provider configuration used across marketplace location discovery
export const ACTIVE_MAP_PROVIDER: MapProviderConfig = OPENFREEMAP_POSITRON;
