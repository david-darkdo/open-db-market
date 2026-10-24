import fs from 'node:fs';

const projectRef = 'rfpctudoprcavdgovqyf';
const envContent = fs.readFileSync('.env', 'utf-8');
const match = envContent.match(/superbase_access_token=["']?([^"'\r\n]+)/);
const token = match ? match[1] : null;

async function testSearchSec() {
  const sf = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/database/query`, {
    method: 'POST',
    headers: { 'Authorization': `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ query: `SELECT s.id, s.status, st.display_name, st.slug FROM public.storefronts st JOIN public.sellers s ON s.id=st.seller_id LIMIT 5;` })
  }).then(r => r.json());
  console.log('Storefronts:', sf);

  if (sf.length) {
    const term = sf[0].display_name.split(' ')[0];
    console.log(`Searching for term "${term}"...`);
    const searchRes = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/database/query`, {
      method: 'POST',
      headers: { 'Authorization': `Bearer ${token}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ query: `SELECT * FROM public.search_directory('${term}', 'seller');` })
    }).then(r => r.json());
    console.log('Search result for known active seller with presence:', searchRes);
  }
}

testSearchSec().catch(console.error);
