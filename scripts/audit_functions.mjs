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

async function inspectFunctions() {
  console.log('--- FULL RECOMMEND_LISTINGS DEF ---');
  const rec = await runQuery(`SELECT pg_get_functiondef(oid) as def FROM pg_proc WHERE proname = 'recommend_listings';`);
  console.log(rec[0]?.def);

  console.log('\n--- FULL SEARCH_DIRECTORY DEF ---');
  const searchDir = await runQuery(`SELECT pg_get_functiondef(oid) as def FROM pg_proc WHERE proname = 'search_directory';`);
  console.log(searchDir[0]?.def);
}

inspectFunctions().catch(console.error);
