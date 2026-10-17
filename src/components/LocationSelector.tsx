import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { Label } from '@/components/ui/label';
export type LocationValue = { country: string; region: string; city: string };
export function LocationSelector({ value, onChange }: { value: LocationValue; onChange: (v: LocationValue) => void }) {
  const { data, error } = useQuery({ queryKey: ['location-reference'], queryFn: async () => {
    const [countries, regions, cities] = await Promise.all([supabase.from('countries').select('code,name,currency_code').eq('is_active', true).order('name'), supabase.from('regions').select('id,name,country_code').order('name'), supabase.from('cities').select('id,name,region_id').order('name')]);
    for (const r of [countries, regions, cities]) if (r.error) throw r.error;
    return { countries: countries.data ?? [], regions: regions.data ?? [], cities: cities.data ?? [] };
  } });
  const regions = data?.regions.filter(r => r.country_code === value.country) ?? [];
  const cities = data?.cities.filter(c => c.region_id === value.region) ?? [];
  const cls = 'h-10 w-full rounded-md border bg-card px-3 text-sm';
  return <div className="space-y-3">
    <div><Label htmlFor="location-country">Country</Label><select id="location-country" required value={value.country} className={cls} onChange={e => onChange({ country: e.target.value, region: '', city: '' })}><option value="">Select country</option>{data?.countries.map(c => <option key={c.code} value={c.code}>{c.name}</option>)}</select></div>
    <div className="grid gap-3 sm:grid-cols-2"><div><Label htmlFor="location-region">State / region</Label><select id="location-region" value={value.region} disabled={!regions.length} className={cls} onChange={e => onChange({ ...value, region: e.target.value, city: '' })}><option value="">{regions.length ? 'Select region' : 'No regions available'}</option>{regions.map(r => <option key={r.id} value={r.id}>{r.name}</option>)}</select></div><div><Label htmlFor="location-city">City</Label><select id="location-city" value={value.city} disabled={!cities.length} className={cls} onChange={e => onChange({ ...value, city: e.target.value })}><option value="">{cities.length ? 'Select city' : 'No cities available'}</option>{cities.map(c => <option key={c.id} value={c.id}>{c.name}</option>)}</select></div></div>
    {value.country && !regions.length && <p className="text-xs text-muted-foreground">Region and city records are not available for this country yet. Only the country will be saved.</p>}
    {error && <p role="alert" className="text-sm text-destructive">Locations could not load.</p>}
  </div>;
}