import { useMemo, useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { supabase } from '@/integrations/supabase/client';

export type GeoCampaignTarget = {
  countryCode: string;
  regionId: string;
  regionName: string;
  cityId: string;
  cityName: string;
  localityId: string;
  localityName: string;
  latitude: number | null;
  longitude: number | null;
  radiusKm: number | null;
};

const emptyTarget: GeoCampaignTarget = {
  countryCode: '', regionId: '', regionName: '', cityId: '', cityName: '',
  localityId: '', localityName: '', latitude: null, longitude: null, radiusKm: null,
};

const fieldClass = 'h-10 w-full rounded-md border bg-background px-3 text-sm';

export function GeoCampaignTargetSelector({
  value = emptyTarget,
  onChange,
}: {
  value?: GeoCampaignTarget;
  onChange: (next: GeoCampaignTarget) => void;
}) {
  const [countrySearch, setCountrySearch] = useState('');
  const [regionSearch, setRegionSearch] = useState('');
  const [citySearch, setCitySearch] = useState('');
  const [localitySearch, setLocalitySearch] = useState('');

  const { data: countries = [] } = useQuery({
    queryKey: ['geo-campaign-countries', countrySearch.trim().toLowerCase()],
    queryFn: async () => {
      const { data, error } = await (supabase as any).rpc('geo_list_countries', {
        p_query: countrySearch.trim() || null, p_limit: 250, p_offset: 0,
      });
      if (error) throw error;
      return data ?? [];
    },
    staleTime: 10 * 60_000,
  });
  const { data: regions = [] } = useQuery({
    queryKey: ['geo-campaign-regions', value.countryCode],
    enabled: !!value.countryCode,
    queryFn: async () => {
      const { data, error } = await (supabase as any).rpc('geo_list_regions', {
        p_country_code: value.countryCode, p_query: null, p_limit: 250, p_offset: 0,
      });
      if (error) throw error;
      return data ?? [];
    },
    staleTime: 10 * 60_000,
  });
  const { data: cities = [], isLoading: loadingCities } = useQuery({
    queryKey: ['geo-campaign-cities', value.regionId, citySearch.trim().toLowerCase()],
    enabled: !!value.regionId,
    queryFn: async () => {
      const { data, error } = await (supabase as any).rpc('geo_list_cities', {
        p_region_id: value.regionId, p_query: citySearch.trim() || null, p_limit: 100, p_offset: 0,
      });
      if (error) throw error;
      return data ?? [];
    },
    staleTime: 5 * 60_000,
  });
  const { data: localities = [], isLoading: loadingLocalities } = useQuery({
    queryKey: ['geo-campaign-localities', value.cityId, localitySearch.trim().toLowerCase()],
    enabled: !!value.cityId,
    queryFn: async () => {
      const { data, error } = await (supabase as any).rpc('geo_list_localities', {
        p_city_id: value.cityId, p_query: localitySearch.trim() || null, p_limit: 100, p_offset: 0,
      });
      if (error) throw error;
      return data ?? [];
    },
    staleTime: 5 * 60_000,
  });

  const regionLabel = useMemo(
    () => regions.find((r: any) => r.id === value.regionId)?.admin_label || 'Region / State / Province',
    [regions, value.regionId],
  );
  const selectedCity = cities.find((c: any) => c.id === value.cityId);
  const selectedLocality = localities.find((l: any) => l.id === value.localityId);
  const update = (patch: Partial<GeoCampaignTarget>) => onChange({ ...value, ...patch });

  return (
    <div className="space-y-3">
      <div className="grid gap-3 sm:grid-cols-2">
        <div className="space-y-1">
          <Label>Country (optional)</Label>
          <Input value={countrySearch} onChange={(e) => setCountrySearch(e.target.value)} placeholder="Search countries…" className="h-8 text-xs" />
          <select className={fieldClass} value={value.countryCode} onChange={(e) => {
            setCountrySearch('');
            setRegionSearch('');
            setCitySearch('');
            setLocalitySearch('');
            update({ ...emptyTarget, countryCode: e.target.value });
          }}>
            <option value="">All countries</option>
            {countries.map((country: any) => <option key={country.code} value={country.code}>{country.name} ({country.code})</option>)}
          </select>
        </div>
        <div className="space-y-1">
          <Label>{regionLabel} (optional)</Label>
          <Input value={regionSearch} onChange={(e) => setRegionSearch(e.target.value)} placeholder={`Search ${regionLabel.toLowerCase()}…`} className="h-8 text-xs" disabled={!value.countryCode} />
          <select className={fieldClass} value={value.regionId} disabled={!value.countryCode} onChange={(e) => {
            const region = regions.find((r: any) => r.id === e.target.value);
            setCitySearch('');
            setLocalitySearch('');
            update({ regionId: region?.id || '', regionName: region?.name || '', cityId: '', cityName: '', localityId: '', localityName: '', latitude: null, longitude: null, radiusKm: null });
          }}>
            <option value="">All regions in selected country</option>
            {regions.filter((r: any) => !regionSearch.trim() || r.name.toLowerCase().includes(regionSearch.trim().toLowerCase())).map((region: any) => <option key={region.id} value={region.id}>{region.name}</option>)}
          </select>
        </div>
        <div className="space-y-1">
          <Label>City / Municipality (optional)</Label>
          <Input value={citySearch} onChange={(e) => setCitySearch(e.target.value)} placeholder="Search cities…" className="h-8 text-xs" disabled={!value.regionId} />
          <select className={fieldClass} value={value.cityId} disabled={!value.regionId || loadingCities} onChange={(e) => {
            const city = cities.find((c: any) => c.id === e.target.value);
            setLocalitySearch('');
            update({ cityId: city?.id || '', cityName: city?.name || '', localityId: '', localityName: '', latitude: city?.latitude == null ? null : Number(city.latitude), longitude: city?.longitude == null ? null : Number(city.longitude), radiusKm: null });
          }}>
            <option value="">{!value.regionId ? 'Select a region first' : loadingCities ? 'Loading cities…' : 'All cities in selected region'}</option>
            {cities.map((city: any) => <option key={city.id} value={city.id}>{city.name}</option>)}
          </select>
        </div>
        <div className="space-y-1">
          <Label>Locality / Neighbourhood (optional)</Label>
          <Input value={localitySearch} onChange={(e) => setLocalitySearch(e.target.value)} placeholder="Search neighbourhoods…" className="h-8 text-xs" disabled={!value.cityId} />
          <select className={fieldClass} value={value.localityId} disabled={!value.cityId || loadingLocalities} onChange={(e) => {
            const locality = localities.find((l: any) => l.id === e.target.value);
            update({ localityId: locality?.id || '', localityName: locality?.name || '', latitude: locality?.latitude == null ? value.latitude : Number(locality.latitude), longitude: locality?.longitude == null ? value.longitude : Number(locality.longitude), radiusKm: null });
          }}>
            <option value="">{!value.cityId ? 'Select a city first' : loadingLocalities ? 'Loading localities…' : 'All localities in selected city'}</option>
            {localities.map((locality: any) => <option key={locality.id} value={locality.id}>{locality.name}</option>)}
          </select>
        </div>
      </div>
      <div className="max-w-sm space-y-1">
        <Label>Radius around selected city / locality (optional)</Label>
        <select className={fieldClass} value={value.radiusKm ?? ''} disabled={value.latitude == null || value.longitude == null} onChange={(e) => update({ radiusKm: e.target.value ? Number(e.target.value) : null })}>
          <option value="">No radius — use selected geographic level</option>
          {[1, 5, 10, 25, 50, 100].map((km) => <option key={km} value={km}>Within {km} km</option>)}
        </select>
        {value.radiusKm && <p className="text-[11px] text-muted-foreground">Radius matching uses the selected location's stored coordinates and may include users across city or regional boundaries.</p>}
      </div>
    </div>
  );
}
