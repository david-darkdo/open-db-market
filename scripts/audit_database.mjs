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

async function audit() {
  console.log('--- RPCs DETAILS ---');
  const rpcs = await runQuery(`
    SELECT p.proname, pg_get_function_identity_arguments(p.oid) as args, pg_get_functiondef(p.oid) as definition
    FROM pg_proc p
    JOIN pg_namespace n ON p.pronamespace = n.oid
    WHERE n.nspname = 'public'
      AND (
        p.proname ILIKE '%related%'
        OR p.proname ILIKE '%recommend%'
        OR p.proname ILIKE '%search%'
        OR p.proname ILIKE '%service%'
        OR p.proname ILIKE '%feed%'
        OR p.proname ILIKE '%storefront%'
      )
    ORDER BY p.proname;
  `);
  if (Array.isArray(rpcs)) {
    rpcs.forEach(r => {
      console.log(`\nRPC: ${r.proname}(${r.args})`);
      console.log('Definition snippet:\n', r.definition.slice(0, 300));
    });
  } else {
    console.log('RPC error:', rpcs);
  }

  console.log('\n--- MEDIA_ASSETS TABLE COLUMNS ---');
  const mediaCols = await runQuery(`
    SELECT column_name, data_type
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'media_assets'
    ORDER BY ordinal_position;
  `);
  console.log('Media assets cols:', mediaCols);

  console.log('\n--- SAMPLE SERVICES ---');
  const services = await runQuery(`
    SELECT id, title, slug, seller_id, category_id, price, currency_code, price_unit, is_starting_price, status
    FROM public.services
    LIMIT 3;
  `);
  console.log('Sample services:', services);
}

audit().catch(console.error);
