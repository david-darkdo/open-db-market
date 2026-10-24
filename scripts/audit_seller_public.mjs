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

async function inspectSellerPublic() {
  const res = await runQuery(`SELECT pg_get_functiondef(oid) as def FROM pg_proc WHERE proname = 'seller_is_public';`);
  console.log('seller_is_public definition:\n', res[0]?.def);
}

inspectSellerPublic().catch(console.error);
