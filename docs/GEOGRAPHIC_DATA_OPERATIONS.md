# Zitro Market — Geographic Data Operations

## Canonical database

The existing `countries`, `regions`, `subregions` and `cities` tables remain the canonical hierarchy. The 0070+ migrations extend those tables rather than introducing a competing country/state/city registry. New `geo_localities` and `geo_streets` tables hold optional lower-level gazetteer records.

All selectors should call the `geo_list_*` RPCs. Do not embed country, state, city or calling-code arrays in the browser. Country identity is ISO alpha-2 (`countries.code`); ISO alpha-3, ISO numeric and telephone dialing code are separate fields.

## Primary global gazetteer: GeoNames

GeoNames is the primary repeatable source for country metadata, administrative levels 1 and 2, populated places and alternate place names.

- `countryInfo.txt`: ISO alpha-2/alpha-3/numeric codes, names, currency, calling code and languages.
- `admin1CodesASCII.txt`: first-level administrative divisions.
- `admin2Codes.txt`: second-level administrative divisions.
- `allCountries.zip`: populated-place records, coordinates, feature codes, population, time zone and alternate names.

GeoNames data is available under CC BY 4.0 and requires attribution. The import process records source identifiers and update dates, is repeatable, upserts by stable source identity, and does not delete existing records.

### Run the import

Use a secure shell or CI runner with the Zitro Market database connection string supplied through a secret environment variable. Never commit a connection string or service credential.

```bash
DATABASE_URL="$ZITRO_MARKET_DATABASE_URL" bun run geo:import:geonames
```

The script refuses to run unless the connection string identifies Supabase project `rfpctudoprcavdgovqyf`. It requires Bun, the `postgres` package and the system `unzip` utility. It records an import audit row in `geo_dataset_imports`.

The importer currently covers country metadata, admin1, admin2 and populated-place records. It does not claim complete neighbourhood or street coverage. Records without a resolvable admin1 parent are skipped and included in the import audit counts for review.

## Country boundaries and small-scale reference geography

Natural Earth is the secondary source for country boundary geometry, extents and small-scale map context. The 1:110m Admin-0 country dataset has been imported for 175 countries; 175 bounding boxes and approximate label points are stored. Its published datasets are public domain. This scale is suitable for country-level reference, not precise administrative or street navigation. Natural Earth is not a replacement for a detailed settlement or street gazetteer.

## Localities, neighbourhoods and streets

These are a separate data layer. The schema is ready, but the current production registry does not yet contain a global neighbourhood/street import.

OpenStreetMap is the preferred source for road networks and many neighbourhood/place features. Its data is licensed under ODbL and requires attribution; redistributing a derived database may trigger share-alike obligations. Use vetted country/region extracts or a properly operated OSM-derived provider. Do not bulk-geocode through the public Nominatim endpoint or treat it as an unlimited autocomplete service.

## Map tiles and attribution

The current vector map remains MapLibre GL JS with the OpenFreeMap Liberty style. OpenFreeMap permits commercial usage and requires attribution; its public service is provided as-is without an SLA. MapLibre's attribution control should remain visible. The optional Esri satellite layer is subject to Esri's separate service terms and attribution requirements.

## Spatial query strategy

PostGIS was not available in the audited production database, so the current radius implementation uses a Haversine calculation with latitude/longitude pre-filtering and database indexes. Precise user GPS is used only when the user has explicitly opted to share it for this purpose. City-centre coordinates are marked `approximate_city` and must never be displayed as exact shop addresses.

## Current production coverage at foundation deployment

The production registry currently has 252 country rows (all 252 with ISO alpha-3, 251 with ISO numeric and 247 with a supplied dialing code), 3,947 first-level administrative divisions across 228 countries, 48,376 second-level divisions across 2,842 parent regions, and 25,377 city/populated-place rows across 12 countries. GeoNames country, admin1 and admin2 data were imported on 2026-11-29. Natural Earth country boundary geometry, bounding boxes and approximate label points are available for 175 countries; 77 country records do not yet have a matched Natural Earth geometry. The 25,377 city rows are the pre-existing subset; the global GeoNames populated-place import has not yet run. `geo_localities` and `geo_streets` are currently empty. Country and administrative coverage is broad, but city/locality/street coverage is not globally complete. Do not describe the registry as globally complete until the populated-place import, lower-level OSM/national imports and coverage audit have run.
