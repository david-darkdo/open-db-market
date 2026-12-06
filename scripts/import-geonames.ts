/**
 * Repeatable GeoNames bootstrap/importer for Zitro Market.
 *
 * Run: DATABASE_URL="postgresql://..." bun scripts/import-geonames.ts
 * Requires PostgreSQL connection to the existing Zitro Supabase database and the
 * system "unzip" utility. Never run against a staging or unrelated project URL.
 *
 * GeoNames data: https://www.geonames.org/export/
 * License: CC BY 4.0. Attribute GeoNames in the product's location-data credits.
 */
import postgres from 'postgres';
import { createInterface } from 'node:readline';
import { Readable } from 'node:stream';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const DATABASE_URL = process.env.DATABASE_URL;
if (!DATABASE_URL) throw new Error('DATABASE_URL is required (use the Zitro Market Supabase database only).');
if (!DATABASE_URL.includes('rfpctudoprcavdgovqyf')) throw new Error('Refusing to import: DATABASE_URL must point to Zitro Market Supabase project rfpctudoprcavdgovqyf.');
const sql = postgres(DATABASE_URL, { max: 1, ssl: 'require', connect_timeout: 20 });
const SOURCE = 'geonames';
const BASE = 'https://download.geonames.org/export/dump/';
const tmp = join(tmpdir(), 'zitro-geonames-allCountries.zip');

const admin1Labels: Record<string, string> = {
  NG: 'State', US: 'State', CA: 'Province / Territory', GH: 'Region',
  ZA: 'Province', IN: 'State / Union Territory', GB: 'Constituent Country / Administrative Area',
  AU: 'State / Territory', DE: 'State', AE: 'Emirate', KE: 'County',
};
const admin2Labels: Record<string, string> = {
  NG: 'Local Government Area', US: 'County', CA: 'Municipality / County',
  GH: 'District / Municipality', ZA: 'District Municipality', IN: 'District',
  GB: 'District / County', AU: 'Local Government Area', KE: 'Sub-county',
};
const norm = (s: string) => s.normalize('NFKD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();

async function fetchText(file: string) {
  const response = await fetch(BASE + file);
  if (!response.ok) throw new Error(`GeoNames download failed: ${file} ${response.status}`);
  return response.text();
}
async function batchInsert<T extends Record<string, unknown>>(table: string, rows: T[], columns: (keyof T)[], conflict: string, update: string[]) {
  if (!rows.length) return;
  for (let i = 0; i < rows.length; i += 500) {
    const batch = rows.slice(i, i + 500);
    const cols = columns.map(String);
    const values = batch.map(row => Object.fromEntries(cols.map(c => [c, row[c as keyof T]])));
    await sql`INSERT INTO ${sql.unsafe('public.' + table)} ${sql(values, ...cols)} ON CONFLICT (${sql.unsafe(conflict)}) DO UPDATE SET ${sql.unsafe(update.map(c => `${c}=EXCLUDED.${c}`).join(','))}`;
  }
}

try {
  console.log('Checking target database and existing geography…');
  const dbInfo = await sql`select current_database() as database, current_setting('server_version') as version`;
  console.log(dbInfo[0]);

  const [countryText, admin1Text, admin2Text] = await Promise.all([
    fetchText('countryInfo.txt'), fetchText('admin1CodesASCII.txt'), fetchText('admin2Codes.txt'),
  ]);

  const countries = countryText.split('\n').filter(l => l && !l.startsWith('#')).map(line => {
    const f = line.split('\t');
    const code = f[0]?.trim();
    if (!code || code.length !== 2) return null;
    return {
      code, name: f[4] || code, iso_alpha3: f[1] || null,
      iso_numeric: f[2] ? f[2].padStart(3, '0') : null, currency_code: f[10] || 'XXX',
      phone_code: f[12] ? '+' + f[12].replace(/^\+/, '') : '+',
      dialing_code: f[12] ? '+' + f[12].replace(/^\+/, '') : null,
      continent: f[8] || null, default_language: f[15]?.split(',')[0] || null,
      source_name: SOURCE, source_id: f[16] || null, source_updated_at: new Date().toISOString(),
    };
  }).filter(Boolean) as Record<string, unknown>[];
  await batchInsert('countries', countries, ['code','name','iso_alpha3','iso_numeric','currency_code','phone_code','dialing_code','continent','default_language','source_name','source_id','source_updated_at'], 'code',
    ['name','iso_alpha3','iso_numeric','currency_code','phone_code','dialing_code','continent','default_language','source_name','source_id','source_updated_at']);
  console.log(`Countries upserted: ${countries.length}`);

  const existingRegions = await sql`select id,country_code,name,source_id from public.regions`;
  const regionByName = new Map(existingRegions.map(r => [r.country_code + '|' + norm(r.name), r]));
  const regionUpdates: Array<{id:string;source_name:string;source_id:string;admin_label:string;admin_level:number;source_updated_at:string}> = [];
  const newRegions: Record<string, unknown>[] = [];
  for (const line of admin1Text.split('\n')) {
    if (!line) continue;
    const f = line.split('\t');
    const fullCode = f[0] || '';
    const [countryCode, adminCode] = fullCode.split('.', 2);
    const name = f[1] || f[2];
    const sourceId = f[3];
    if (!countryCode || !adminCode || !name || !sourceId) continue;
    const existing = regionByName.get(countryCode + '|' + norm(name));
    const patch = { source_name: SOURCE, source_id: sourceId, admin_label: admin1Labels[countryCode] || 'Administrative Area', admin_level: 1, source_updated_at: new Date().toISOString() };
    if (existing) regionUpdates.push({ id: existing.id, ...patch });
    else newRegions.push({ country_code: countryCode, code: fullCode, name, ...patch });
  }
  for (const row of regionUpdates) {
    await sql`update public.regions set source_name=${row.source_name},source_id=${row.source_id},admin_label=${row.admin_label},admin_level=${row.admin_level},source_updated_at=${row.source_updated_at} where id=${row.id}`;
  }
  await batchInsert('regions', newRegions, ['country_code','code','name','admin_level','admin_label','source_name','source_id','source_updated_at'], 'source_name,source_id',
    ['country_code','code','name','admin_level','admin_label','source_updated_at']);
  const regionRows = await sql`select id,country_code,code,name,source_id from public.regions`;
  const regionBySource = new Map(regionRows.filter(r => r.source_id).map(r => [String(r.source_id), String(r.id)]));
  const regionByCode = new Map<string,string>();
  for (const line of admin1Text.split('\\n')) {
    if (!line) continue;
    const fields = line.split('\\t');
    const fullCode = fields[0] || '';
    const sourceId = fields[3] || '';
    const [cc, adminCode] = fullCode.split('.', 2);
    const regionId = regionBySource.get(sourceId) || regionRows.find(r => r.country_code === cc && norm(r.name) === norm(fields[1] || fields[2] || ''))?.id;
    if (cc && adminCode && regionId) regionByCode.set(cc + '|' + adminCode, String(regionId));
  }
  console.log(`Administrative level 1 rows: ${regionUpdates.length + newRegions.length}`);

  const existingSubregions = await sql`select id,region_id,name,source_id from public.subregions`;
  const subregionByName = new Map(existingSubregions.map(r => [r.region_id + '|' + norm(r.name), r]));
  const subregionUpdates: Array<{id:string;source_name:string;source_id:string;type:string;admin_label:string;admin_level:number;source_updated_at:string}> = [];
  const newSubregions: Record<string, unknown>[] = [];
  for (const line of admin2Text.split('\n')) {
    if (!line) continue;
    const f = line.split('\t');
    const fullCode = f[0] || '';
    const parts = fullCode.split('.');
    if (parts.length < 3) continue;
    const countryCode = parts[0], admin1 = parts[1], admin2 = parts.slice(2).join('.');
    const name = f[1] || f[2], sourceId = f[3];
    const regionId = regionByCode.get(countryCode + '|' + admin1);
    if (!regionId || !name || !sourceId) continue;
    const existing = subregionByName.get(regionId + '|' + norm(name));
    const patch = { source_name: SOURCE, source_id: sourceId, type: 'administrative_area', admin_label: admin2Labels[countryCode] || 'District / County / Municipality', admin_level: 2, source_updated_at: new Date().toISOString() };
    if (existing) subregionUpdates.push({ id: existing.id, ...patch });
    else newSubregions.push({ region_id: regionId, name, code: fullCode, ...patch });
  }
  for (const row of subregionUpdates) {
    await sql`update public.subregions set source_name=${row.source_name},source_id=${row.source_id},type=${row.type},admin_label=${row.admin_label},admin_level=${row.admin_level},source_updated_at=${row.source_updated_at} where id=${row.id}`;
  }
  await batchInsert('subregions', newSubregions, ['region_id','name','code','type','admin_level','admin_label','source_name','source_id','source_updated_at'], 'source_name,source_id',
    ['region_id','name','code','type','admin_level','admin_label','source_updated_at']);
  const subregionRows = await sql`select id,region_id,source_id from public.subregions where source_name=${SOURCE}`;
  const subregionBySource = new Map(subregionRows.filter(r => r.source_id).map(r => [String(r.source_id), String(r.id)]));
  const subregionByAdminCode = new Map<string,string>();
  for (const line of admin2Text.split('\\n')) {
    if (!line) continue;
    const fields = line.split('\\t');
    const fullCode = fields[0] || '';
    const sourceId = fields[3] || '';
    const parts = fullCode.split('.');
    const countryCode = parts[0], admin1 = parts[1], admin2 = parts.slice(2).join('.');
    const regionId = regionByCode.get(countryCode + '|' + admin1);
    const subregionId = subregionBySource.get(sourceId) || subregionRows.find(r => r.region_id === regionId && norm(r.name) === norm(fields[1] || fields[2] || ''))?.id;
    if (countryCode && admin1 && admin2 && subregionId) subregionByAdminCode.set(countryCode + '.' + admin1 + '.' + admin2, String(subregionId));
  }
  console.log(`Administrative level 2 rows: ${subregionUpdates.length + newSubregions.length}`);

  const existingCities = await sql`select id,region_id,name from public.cities`;
  const cityNames = new Set(existingCities.map(r => r.region_id + '|' + norm(r.name)));
  console.log('Downloading GeoNames allCountries.zip (large global dump)…');
  const zipResponse = await fetch(BASE + 'allCountries.zip');
  if (!zipResponse.ok || !zipResponse.body) throw new Error(`GeoNames allCountries download failed: ${zipResponse.status}`);
  await Bun.write(tmp, zipResponse.body);
  const proc = Bun.spawn(['unzip','-p',tmp,'allCountries.txt'], { stdout: 'pipe', stderr: 'inherit' });
  const reader = createInterface({ input: Readable.fromWeb(proc.stdout as never), crlfDelay: Infinity });
  let batch: Record<string, unknown>[] = [];
  let inserted = 0, skipped = 0, scanned = 0;
  const flush = async () => {
    if (!batch.length) return;
    await batchInsert('cities', batch, ['region_id','subregion_id','name','latitude','longitude','is_approximate','aliases','data_source','source_name','source_id','feature_code','population','timezone','source_updated_at'],
      'source_name,source_id', ['region_id','subregion_id','name','latitude','longitude','aliases','feature_code','population','timezone','source_updated_at']);
    inserted += batch.length;
    batch = [];
    if (inserted % 10000 === 0) console.log(`Cities inserted: ${inserted}; scanned: ${scanned}`);
  };
  for await (const line of reader) {
    scanned++;
    const f = line.split('\t');
    if (f.length < 19 || f[6] !== 'P') continue;
    const countryCode = f[8], admin1 = f[10], admin2 = f[11];
    const regionId = regionByCode.get(countryCode + '|' + admin1);
    if (!regionId) { skipped++; continue; }
    const name = f[2] || f[1];
    const key = regionId + '|' + norm(name);
    if (cityNames.has(key)) { skipped++; continue; }
    cityNames.add(key);
    const lat = Number(f[4]), lng = Number(f[5]), population = Number(f[14]);
    const subregionId = admin2 ? subregionByAdminCode.get(countryCode + '.' + admin1 + '.' + admin2) || null : null;
    batch.push({
      region_id: regionId, subregion_id: subregionId, name,
      latitude: Number.isFinite(lat) ? lat : null, longitude: Number.isFinite(lng) ? lng : null,
      is_approximate: false, aliases: (f[3] || '').split(',').filter(Boolean).slice(0,30),
      data_source: SOURCE, source_name: SOURCE, source_id: f[0], feature_code: f[7],
      population: Number.isFinite(population) ? population : null, timezone: f[17] || null,
      source_updated_at: f[18] ? new Date(f[18] + 'T00:00:00Z').toISOString() : null,
    });
    if (batch.length >= 500) await flush();
  }
  await flush();
  const exitCode = await proc.exited;
  if (exitCode !== 0) throw new Error(`unzip exited with status ${exitCode}`);

  await sql`insert into public.geo_dataset_imports(source_name,source_version,countries_upserted,regions_upserted,subregions_upserted,cities_upserted,status,details)
    values(${SOURCE},current_date::text,${countries.length},${regionUpdates.length + newRegions.length},${subregionUpdates.length + newSubregions.length},${inserted},'completed',${sql.json({scanned, skipped, city_rows_inserted: inserted})})`;
  console.log(JSON.stringify({ countries: countries.length, regions: regionUpdates.length + newRegions.length, subregions: subregionUpdates.length + newSubregions.length, cities_inserted: inserted, scanned, skipped }, null, 2));
} finally {
  await sql.end();
  try { await Bun.file(tmp).delete(); } catch {}
}
