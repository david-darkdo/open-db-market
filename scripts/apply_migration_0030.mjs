import fs from 'node:fs';

const projectRef = 'rfpctudoprcavdgovqyf';
const envContent = fs.readFileSync('.env', 'utf-8');
const match = envContent.match(/superbase_access_token=["']?([^"'\r\n]+)/);
const token = match ? match[1] : null;

async function applyMigration() {
  const sql = fs.readFileSync('drizzle/migrations/0030_seller_search_security_and_directory.sql', 'utf-8');
  console.log('Applying migration 0030_seller_search_security_and_directory.sql...');
  const res = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/database/query`, {
    method: 'POST',
    headers: {
      'Authorization': `Bearer ${token}`,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({ query: sql })
  });
  const data = await res.json();
  console.log('Result:', data);

  // Now test security conditions:
  console.log('\n--- TESTING SECURITY CONDITION: EMPTY SEARCH ---');
  const emptyRes = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/database/query`, {
    method: 'POST',
    headers: { 'Authorization': `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ query: `SELECT * FROM public.search_directory('', 'seller');` })
  });
  const emptyData = await emptyRes.json();
  console.log('Empty seller search result count (MUST BE 0):', emptyData.length);

  console.log('\n--- TESTING SECURITY CONDITION: 1-CHAR SEARCH ---');
  const oneCharRes = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/database/query`, {
    method: 'POST',
    headers: { 'Authorization': `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ query: `SELECT * FROM public.search_directory('a', 'seller');` })
  });
  const oneCharData = await oneCharRes.json();
  console.log('1-char seller search result count (MUST BE 0):', oneCharData.length);

  console.log('\n--- TESTING MEANINGFUL SEARCH ---');
  const queryRes = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/database/query`, {
    method: 'POST',
    headers: { 'Authorization': `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ query: `SELECT kind, title, seller_slug, city FROM public.search_directory('Royal', 'all');` })
  });
  const queryData = await queryRes.json();
  console.log('Meaningful search results ("Royal"):', queryData);
}

applyMigration().catch(console.error);
