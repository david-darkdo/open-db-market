import fs from 'node:fs';

const projectRef = 'rfpctudoprcavdgovqyf';
const envContent = fs.readFileSync('.env', 'utf-8');
const match = envContent.match(/superbase_access_token=["']?([^"'\r\n]+)/);
const token = match ? match[1] : null;

async function dumpTaxonomy() {
  const res = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/database/query`, {
    method: 'POST',
    headers: {
      'Authorization': `Bearer ${token}`,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({
      query: `
        SELECT json_build_object(
          'niches', (SELECT json_agg(n) FROM (SELECT id, slug, name, mode FROM public.niches ORDER BY sort_order) n),
          'categories_count', (SELECT count(*) FROM public.categories),
          'services_count', (SELECT count(*) FROM public.services),
          'listings_count', (SELECT count(*) FROM public.listings)
        ) as summary;
      `
    })
  });

  const body = await res.json();
  console.log(JSON.stringify(body, null, 2));
}

dumpTaxonomy();
