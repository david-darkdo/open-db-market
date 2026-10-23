import fs from 'node:fs';

const projectRef = 'rfpctudoprcavdgovqyf';
const envContent = fs.readFileSync('.env', 'utf-8');
const match = envContent.match(/superbase_access_token=["']?([^"'\r\n]+)/);
const token = match ? match[1] : null;

if (!token) {
  console.error('No token found in .env');
  process.exit(1);
}

async function testQuery() {
  const res = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/database/query`, {
    method: 'POST',
    headers: {
      'Authorization': `Bearer ${token}`,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({
      query: 'SELECT count(*) as count FROM public.categories;'
    })
  });

  const body = await res.text();
  console.log('Status:', res.status);
  console.log('Response:', body);
}

testQuery();
