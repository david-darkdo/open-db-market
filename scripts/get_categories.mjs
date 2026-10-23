import fs from 'node:fs';

const projectRef = 'rfpctudoprcavdgovqyf';
const envContent = fs.readFileSync('.env', 'utf-8');
const match = envContent.match(/superbase_access_token=["']?([^"'\r\n]+)/);
const token = match ? match[1] : null;

async function getCategories() {
  const res = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/database/query`, {
    method: 'POST',
    headers: {
      'Authorization': `Bearer ${token}`,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({
      query: `SELECT c.id, c.slug, c.name, n.slug as niche_slug FROM public.categories c JOIN public.niches n ON n.id = c.niche_id ORDER BY c.sort_order;`
    })
  });

  const body = await res.json();
  console.log(JSON.stringify(body, null, 2));
}

getCategories();
