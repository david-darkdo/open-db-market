import fs from 'node:fs';

const projectRef = 'rfpctudoprcavdgovqyf';
const envContent = fs.readFileSync('.env', 'utf-8');
const match = envContent.match(/superbase_access_token=["']?([^"'\r\n]+)/);
const token = match ? match[1] : null;

async function runQuery(sql) {
  const res = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/database/query`, {
    method: 'POST',
    headers: {
      'Authorization': `Bearer ${token}`,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({ query: sql })
  });
  return res.json();
}

async function checkFamilies() {
  const res = await runQuery(`
    SELECT
      seller_id,
      catalogue_family_id,
      family_id,
      count(*) as total_count,
      count(*) FILTER (WHERE status = 'published') as published_count,
      array_agg(title || ' (' || status || ')') as listings
    FROM public.listings
    WHERE catalogue_family_id IS NOT NULL OR family_id IS NOT NULL
    GROUP BY seller_id, catalogue_family_id, family_id
    HAVING count(*) > 1;
  `);
  console.log('Families with multiple products:\n', JSON.stringify(res, null, 2));

  console.log('\nAll published listings with family IDs:');
  const pubFamilies = await runQuery(`
    SELECT id, title, slug, seller_id, catalogue_family_id, family_id, status
    FROM public.listings
    WHERE (catalogue_family_id IS NOT NULL OR family_id IS NOT NULL)
      AND status = 'published';
  `);
  console.log(JSON.stringify(pubFamilies, null, 2));
}

checkFamilies().catch(console.error);
