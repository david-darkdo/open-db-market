import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { LocateFixed } from 'lucide-react';
import { supabase } from '@/integrations/supabase/client';
import { Label } from '@/components/ui/label';
import { Button } from '@/components/ui/button';
export type LocationValue = { country: string; region: string; city: string };

export function useLocationReference() {
  return useQuery({ queryKey: ['location-reference'], staleTime: 10 * 60_000, queryFn: async () => {
    const [countries, regions, cities] = await Promise.all([supabase.from('countries').select('code,name,currency_code').eq('is_active', true).order('name'), supabase.from('regions').select('id,name,country_code').order('name'), supabase.from('cities').select('id,name,region_id').order('name')]);
    for (const r of [countries, regions, cities]) if (r.error) throw r.error;
    return { countries: countries.data ?? [], regions: regions.data ?? [], cities: cities.data ?? [] };
  } });
}

/** Names for a structured location, used to fill legacy text city/state columns. */
export function locationNames(ref: ReturnType<typeof useLocationReference>['data'], v: LocationValue) {
  return { city: ref?.cities.find(c => c.id === v.city)?.name ?? '', region: ref?.regions.find(r => r.id === v.region)?.name ?? '' };
}

export function LocationSelector({ value, onChange, error: fieldError }: { value: LocationValue; onChange: (v: LocationValue) => void; error?: string }) {
  const { data, error } = useLocationReference();
  const [geo, setGeo] = useState('');
  const region = value.region || (value.city ? data?.cities.find(c => c.id === value.city)?.region_id ?? '' : '');
  const regions = data?.regions.filter(r => r.country_code === value.country) ?? [];
  const cities = data?.cities.filter(c => c.region_id === region) ?? [];
  const cls = 'h-10 w-full rounded-md border bg-card px-3 text-sm';
  const useDevice = () => {
    if (!('geolocation' in navigator)) { setGeo('Device location is not available on this device.'); return; }
    setGeo('Finding your location…');
    navigator.geolocation.getCurrentPosition(async pos => {
      const r = await supabase.rpc('nearest_city', { p_lat: pos.coords.latitude, p_lng: pos.coords.longitude });
      const c = r.data?.[0];
      if (!c) { setGeo('No nearby city found. Please choose manually.'); return; }
      onChange({ country: c.country_code, region: c.region_id, city: c.city_id });
      setGeo(`Nearest city: ${c.name} (${c.km} km). You can change it.`);
    }, () => setGeo('Location permission was not granted. Choose your location manually.'), { timeout: 10000, maximumAge: 600000 });
  };
  return <div className="space-y-3">
    <div className="flex items-end justify-between gap-2">
      <div className="flex-1"><Label htmlFor="location-country">Country</Label><select id="location-country" required value={value.country} className={cls} onChange={e => onChange({ country: e.target.value, region: '', city: '' })}><option value="">Select country</option>{data?.countries.map(c => <option key={c.code} value={c.code}>{c.name}</option>)}</select></div>
      <Button type="button" variant="outline" onClick={useDevice}><LocateFixed className="size-4" />Use my location</Button>
    </div>
    <div className="grid gap-3 sm:grid-cols-2"><div><Label htmlFor="location-region">State / region</Label><select id="location-region" value={region} disabled={!regions.length} className={cls} onChange={e => onChange({ ...value, region: e.target.value, city: '' })}><option value="">{regions.length ? 'Select region' : 'No regions available'}</option>{regions.map(r => <option key={r.id} value={r.id}>{r.name}</option>)}</select></div><div><Label htmlFor="location-city">City</Label><select id="location-city" value={value.city} disabled={!cities.length} className={cls} onChange={e => onChange({ ...value, region, city: e.target.value })}><option value="">{cities.length ? 'Select city' : 'Select a region first'}</option>{cities.map(c => <option key={c.id} value={c.id}>{c.name}</option>)}</select></div></div>
    {geo && <p role="status" className="text-xs text-muted-foreground">{geo}</p>}
    {fieldError && <p role="alert" className="text-sm text-destructive">{fieldError}</p>}
    {error && <p role="alert" className="text-sm text-destructive">Locations could not load.</p>}
  </div>;
}
