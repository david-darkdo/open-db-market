import fs from 'node:fs';

const projectRef = 'rfpctudoprcavdgovqyf';
const envContent = fs.readFileSync('.env', 'utf-8');
const match = envContent.match(/superbase_access_token=["']?([^"'\r\n]+)/);
const token = match ? match[1] : null;

async function testRpc() {
  const res = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/database/query`, {
    method: 'POST',
    headers: {
      'Authorization': `Bearer ${token}`,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({
      query: `
        SELECT s.id, s.mode, public.get_seller_category_usage(s.id) as category_usage
        FROM public.sellers s
        WHERE s.status = 'active'
        LIMIT 3;
      `
    })
  });
  const data = await res.json();
  console.log(JSON.stringify(data, null, 2));
}

testRpc().catch(console.error);
