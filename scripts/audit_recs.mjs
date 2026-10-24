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

async function testRecs() {
  const pub = await runQuery(`SELECT id, title, slug FROM public.listings WHERE status='published' LIMIT 3;`);
  for (const l of pub) {
    const recs = await runQuery(`SELECT * FROM public.recommend_listings('${l.id}', NULL, 8);`);
    console.log(`Recommendations for "${l.title}" (${l.id}):`, recs);
  }
}

testRecs().catch(console.error);
