import fs from 'node:fs';

const projectRef = 'rfpctudoprcavdgovqyf';
const envContent = fs.readFileSync('.env', 'utf-8');
const match = envContent.match(/superbase_access_token=["']?([^"'\r\n]+)/);
const token = match ? match[1] : null;

async function checkApi() {
  const url = `https://api.supabase.com/v1/projects/${projectRef}/analytics/endpoints/logs`;
  const res = await fetch(url, { headers: { Authorization: `Bearer ${token}` } });
  const data = await res.json();
  console.log('GET /logs status:', res.status, data);
}

checkApi().catch(console.error);
