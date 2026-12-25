import { useEffect, useMemo, useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { LocateFixed, Search } from 'lucide-react';
import { supabase } from '@/integrations/supabase/client';
import { Label } from '@/components/ui/label';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { toast } from 'sonner';

export type LocationValue = { country: string; region: string; city: string };

export type CountryRecord = { code: string; name: string; currency_code: string; phone_code?: string; dialing_code?: string; iso_alpha3?: string | null; iso_numeric?: string | null };
export type RegionRecord = { id: string; name: string; country_code: string; code?: string; admin_label?: string; admin_level?: number };
export type CityRecord = { id: string; name: string; region_id: string };
export type LocationReferenceData = {
  countries: CountryRecord[];
  regions: RegionRecord[];
  cities: CityRecord[];
};

const cachedCitiesById = new Map<string, CityRecord>();

function registerCachedCities(cities: CityRecord[]) {
  for (const c of cities) {
    if (c?.id) cachedCitiesById.set(c.id, c);
  }
}

export async function fetchCitiesForRegion(regionId: string, query = ''): Promise<CityRecord[]> {
  if (!regionId) return [];
  const { data, error } = await (supabase as any).rpc('geo_list_cities', { p_region_id: regionId, p_query: query.trim() || null, p_limit: 100, p_offset: 0 });
  if (error) throw error;
  const rows = (data ?? []) as CityRecord[];
  registerCachedCities(rows);
  return rows;
}

export function useLocationReference(countryCode = '', regionQuery = '') {
  return useQuery({
    queryKey: ['location-reference', countryCode],
    staleTime: 10 * 60_000,
    queryFn: async (): Promise<LocationReferenceData> => {
      const [{ data: countries, error: countryError }, { data: regions, error: regionError }] = await Promise.all([
        (supabase as any).rpc('geo_list_countries', { p_query: null, p_limit: 250, p_offset: 0 }),
        countryCode ? (supabase as any).rpc('geo_list_regions', { p_country_code: countryCode, p_query: null, p_limit: 250, p_offset: 0 }) : Promise.resolve({ data: [], error: null }),
      ]);
      if (countryError) throw countryError;
      if (regionError) throw regionError;
      return { countries: countries ?? [], regions: regions ?? [], cities: Array.from(cachedCitiesById.values()) };
    },
  });
}

export function useRegionCities(regionId: string, searchQuery = '') {
  const qc = useQueryClient();
  return useQuery({
    queryKey: ['location-cities', regionId, searchQuery.trim().toLowerCase()],
    enabled: !!regionId,
    staleTime: 10 * 60_000,
    queryFn: async () => {
      const rows = await fetchCitiesForRegion(regionId, searchQuery);
      qc.setQueryData<LocationReferenceData | undefined>(['location-reference', '', ''], (prev) =>
        prev
          ? {
              ...prev,
              cities: Array.from(cachedCitiesById.values()),
            }
          : prev
      );
      return rows;
    },
  });
}

/** Pure helpers for dependent location changes and hierarchy validation. */
export function selectCountryLocation(country: string): LocationValue {
  return { country, region: '', city: '' };
}

export function selectRegionLocation(current: LocationValue, region: string): LocationValue {
  return { country: current.country, region, city: '' };
}

export function selectCityLocation(current: LocationValue, region: string, city: string): LocationValue {
  return { country: current.country, region, city };
}

export function filterLocationOptions<T extends { id?: string; code?: string; name: string }>(
  items: T[],
  searchQuery: string,
  selectedValue?: string
): T[] {
  const q = searchQuery.trim().toLowerCase();
  if (!q) return items;
  return items.filter((item) => {
    const key = item.id ?? item.code ?? '';
    if (selectedValue && key === selectedValue) return true;
    return (
      item.name.toLowerCase().includes(q) ||
      (item.code ? item.code.toLowerCase().includes(q) : false)
    );
  });
}

export function validateLocationSelection(
  value: LocationValue,
  ref: LocationReferenceData | undefined,
  regionCities?: CityRecord[],
  requireFullHierarchy = true
): string | null {
  if (!value.country) return 'Choose your country.';
  if (ref?.countries.length && !ref.countries.some((c) => c.code === value.country)) {
    return 'Choose a supported country.';
  }
  if (!requireFullHierarchy && !value.region && !value.city) return null;
  if (!value.region) return 'Choose your state / province / region.';
  if (ref?.regions.length) {
    const reg = ref.regions.find((r) => r.id === value.region);
    if (!reg) return 'Choose a valid state or region.';
    if (reg.country_code !== value.country) {
      return 'Selected state or region does not belong to the chosen country.';
    }
  }
  if (!value.city) return 'Choose your city.';
  const allCities = [...(regionCities ?? []), ...(ref?.cities ?? []), ...Array.from(cachedCitiesById.values())];
  if (allCities.length) {
    const ct = allCities.find((c) => c.id === value.city);
    if (!ct) return 'Choose a valid city.';
    if (ct.region_id !== value.region) {
      return 'Selected city does not belong to the chosen state or region.';
    }
  }
  return null;
}

/** Names for a structured location, used to fill legacy text city/state columns. */
export function locationNames(
  ref: ReturnType<typeof useLocationReference>['data'],
  v: LocationValue,
  extraCities?: CityRecord[]
) {
  const cityMatch =
    extraCities?.find((c) => c.id === v.city) ??
    ref?.cities.find((c) => c.id === v.city) ??
    (v.city ? cachedCitiesById.get(v.city) : undefined);
  const resolvedRegionId = v.region || cityMatch?.region_id || '';
  const regionMatch = ref?.regions.find((r) => r.id === resolvedRegionId);
  return {
    city: cityMatch?.name ?? '',
    region: regionMatch?.name ?? '',
  };
}

export function LocationSelector({
  value,
  onChange,
  error: fieldError,
  allowPartial = false,
}: {
  value: LocationValue;
  onChange: (v: LocationValue) => void;
  error?: string;
  allowPartial?: boolean;
}) {
  const [countrySearch, setCountrySearch] = useState('');
  const [geo, setGeo] = useState('');
  const [regionSearch, setRegionSearch] = useState('');
  const [citySearch, setCitySearch] = useState('');
  const [requestingCity, setRequestingCity] = useState(false);
  const { data, isLoading: loadingRef, error } = useLocationReference(value.country, regionSearch);

  // Resolve region_id if value.city was supplied without value.region (e.g. existing saved city_id)
  const { data: resolvedCity } = useQuery({
    queryKey: ['location-city-by-id', value.city],
    enabled: !!value.city,
    staleTime: 10 * 60_000,
    queryFn: async () => {
      const cached = cachedCitiesById.get(value.city);
      if (cached) return cached;
      const r = await supabase.from('cities').select('id,name,region_id').eq('id', value.city).maybeSingle();
      if (r.error) throw r.error;
      if (r.data) registerCachedCities([r.data]);
      return r.data;
    },
  });

  const region =
    value.region ||
    (value.city
      ? data?.cities.find((c) => c.id === value.city)?.region_id ??
        cachedCitiesById.get(value.city)?.region_id ??
        resolvedCity?.region_id ??
        ''
      : '');

  useEffect(() => {
    if (!value.region && region && value.city) {
      onChange({ country: value.country, region, city: value.city });
    }
  }, [region, value.country, value.region, value.city, onChange]);

  const { data: regionCities = [], isLoading: loadingCities, error: citiesError } = useRegionCities(region, citySearch);

  const regions = useMemo(
    () => (data?.regions ?? []).filter((r) => r.country_code === value.country),
    [data?.regions, value.country]
  );

  const filteredCountries = useMemo(() => filterLocationOptions(data?.countries ?? [], countrySearch), [data?.countries, countrySearch]);
  const filteredRegions = useMemo(() => filterLocationOptions(regions, regionSearch, region), [regions, regionSearch, region]);
  const cityOptions = useMemo(() => {
    if (!resolvedCity || regionCities.some((c) => c.id === resolvedCity.id)) return regionCities;
    return [resolvedCity, ...regionCities];
  }, [regionCities, resolvedCity]);
  const filteredCities = useMemo(() => filterLocationOptions(cityOptions, citySearch, value.city), [cityOptions, citySearch, value.city]);
  const selectedRegion = regions.find((r) => r.id === region);
  const regionLabel = selectedRegion?.admin_label || 'State / Province / Region';
  const requestMissingCity = async () => {
    const requestedName = citySearch.trim();
    if (!value.country || !region || requestedName.length < 2) return;
    setRequestingCity(true);
    try {
      const { data: authData, error: authError } = await supabase.auth.getUser();
      if (authError || !authData.user) throw new Error('Sign in before requesting a missing location.');
      const { error } = await (supabase as any).from('geo_location_requests').insert({
        requested_by: authData.user.id,
        requested_level: 'city',
        requested_name: requestedName,
        country_code: value.country,
        region_id: region,
        source_context: 'location_selector',
      });
      if (error?.code === '23505') toast.info('This location has already been requested and is awaiting review.');
      else if (error) throw error;
      else toast.success('Location request submitted for verification.');
    } catch (error) {
      toast.error(error instanceof Error ? error.message : 'Could not submit the location request.');
    } finally {
      setRequestingCity(false);
    }
  };

  const cls = 'h-10 w-full rounded-md border bg-card px-3 text-sm disabled:cursor-not-allowed disabled:opacity-60';

  const useDevice = () => {
    if (!('geolocation' in navigator)) {
      setGeo('Device location is not available on this device.');
      return;
    }
    setGeo('Finding your location…');
    navigator.geolocation.getCurrentPosition(
      async (pos) => {
        const r = await (supabase as any).rpc('geo_nearest_city', {
          p_lat: pos.coords.latitude,
          p_lng: pos.coords.longitude,
          p_radius_km: 100,
        });
        const c = r.data?.[0];
        if (!c) {
          setGeo('No nearby city found. Please choose manually.');
          return;
        }
        setRegionSearch('');
        setCitySearch('');
        onChange({ country: c.country_code, region: c.region_id, city: c.id });
        setGeo(`Nearest city: ${c.name} (${Number(c.distance_km).toFixed(1)} km). You can change it.`);
      },
      () => setGeo('Location permission was not granted. Choose your location manually.'),
      { timeout: 10000, maximumAge: 600000 }
    );
  };

  return (
    <div className="space-y-3">
      <div className="flex items-end justify-between gap-2">
        <div className="flex-1">
          <Label htmlFor="location-country">Country</Label>
          <div className="relative mb-1">
            <Search className="pointer-events-none absolute left-2.5 top-2.5 size-3.5 text-muted-foreground" />
            <Input type="search" value={countrySearch} onChange={(e) => setCountrySearch(e.target.value)} placeholder="Search country…" aria-label="Search country" className="h-8 pl-8 text-xs" />
          </div>
          <select
            id="location-country"
            required={!allowPartial}
            value={value.country}
            disabled={loadingRef}
            className={cls}
            onChange={(e) => {
              setRegionSearch('');
              setCitySearch('');
              setCountrySearch('');
              onChange(selectCountryLocation(e.target.value));
            }}
          >
            <option value="">{loadingRef ? 'Loading countries…' : 'Select country'}</option>
            {filteredCountries.map((c) => (
              <option key={c.code} value={c.code}>
                {c.name}
              </option>
            ))}
          </select>
        </div>
        <Button type="button" variant="outline" onClick={useDevice}>
          <LocateFixed className="size-4" />
          Use my location
        </Button>
      </div>

      <div className="grid gap-3 sm:grid-cols-2">
        <div className="space-y-1.5">
          <Label htmlFor="location-region">{regionLabel}</Label>
          {value.country && (
            <div className="relative">
              <Search className="pointer-events-none absolute left-2.5 top-2.5 size-3.5 text-muted-foreground" />
              <Input
                type="search"
                value={regionSearch}
                onChange={(e) => setRegionSearch(e.target.value)}
                placeholder={`Search ${regionLabel.toLowerCase()}…`}
                aria-label={`Search ${regionLabel.toLowerCase()}`}
                className="h-8 pl-8 text-xs"
              />
            </div>
          )}
          <select
            id="location-region"
            required={!allowPartial}
            value={region}
            disabled={!value.country || loadingRef || !regions.length}
            className={cls}
            onChange={(e) => {
              setCitySearch('');
              onChange(selectRegionLocation(value, e.target.value));
            }}
          >
            <option value="">
              {!value.country
                ? 'Select a country first'
                : loadingRef
                  ? 'Loading states / regions…'
                  : !regions.length
                    ? 'No regions available for this country'
                    : filteredRegions.length
                      ? `Select state / region (${filteredRegions.length})`
                      : 'No matching state / region'}
            </option>
            {filteredRegions.map((r) => (
              <option key={r.id} value={r.id}>
                {r.name}
              </option>
            ))}
          </select>
          {value.country && regionSearch.trim() && !filteredRegions.length && (
            <p className="text-xs text-muted-foreground">
              No state or region matches &ldquo;{regionSearch.trim()}&rdquo;.
            </p>
          )}
        </div>

        <div className="space-y-1.5">
          <Label htmlFor="location-city">City / Municipality / Town</Label>
          {region && (
            <div className="relative">
              <Search className="pointer-events-none absolute left-2.5 top-2.5 size-3.5 text-muted-foreground" />
              <Input
                type="search"
                value={citySearch}
                onChange={(e) => setCitySearch(e.target.value)}
                placeholder="Search city or settlement…"
                aria-label="Search city or settlement"
                className="h-8 pl-8 text-xs"
              />
            </div>
          )}
          <select
            id="location-city"
            required={!allowPartial}
            value={value.city}
            disabled={!region || loadingCities}
            className={cls}
            onChange={(e) => onChange(selectCityLocation(value, region, e.target.value))}
          >
            <option value="">
              {!region
                ? 'Select a state / region first'
                : loadingCities
                  ? 'Loading cities…'
                  : !regionCities.length
                    ? 'No cities available for this region'
                    : filteredCities.length
                      ? `Select city (${filteredCities.length}${filteredCities.length === 100 ? '+' : ''})`
                      : 'No matching city'}
            </option>
            {filteredCities.map((c) => (
              <option key={c.id} value={c.id}>
                {c.name}
              </option>
            ))}
          </select>
          {region && citySearch.trim().length >= 2 && !filteredCities.length && (
            <div className="rounded-md border border-dashed p-2">
              <p className="text-xs text-muted-foreground">This place is not yet in the verified registry.</p>
              <Button type="button" size="sm" variant="outline" className="mt-2 h-8" onClick={() => void requestMissingCity()} disabled={requestingCity}>
                {requestingCity ? 'Submitting request…' : `Request “${citySearch.trim()}” for verification`}
              </Button>
            </div>
          )}
        </div>
      </div>

      {geo && (
        <p role="status" className="text-xs text-muted-foreground">
          {geo}
        </p>
      )}
      {fieldError && (
        <p role="alert" className="text-xs font-medium text-amber-800 dark:text-amber-300">
          {fieldError}
        </p>
      )}
      {(error || citiesError) && (
        <p role="alert" className="text-xs font-medium text-amber-800 dark:text-amber-300">
          Locations could not load. Check your connection and retry.
        </p>
      )}
      <p className="text-[10px] text-muted-foreground">
        Geographic names and administrative divisions: <a href="https://www.geonames.org/" target="_blank" rel="noreferrer" className="underline">GeoNames</a> (CC BY 4.0).
      </p>
    </div>
  );
}
