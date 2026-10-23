import fs from 'node:fs';

const projectRef = 'rfpctudoprcavdgovqyf';
const envContent = fs.readFileSync('.env', 'utf-8');
const match = envContent.match(/superbase_access_token=["']?([^"'\r\n]+)/);
const token = match ? match[1] : null;

async function checkMediaAssets() {
  const query = `
    SELECT 
      c.name,
      c.slug,
      m.id,
      m.storage_path,
      m.cloudinary_public_id,
      m.resource_type,
      m.delivery_type
    FROM public.categories c
    JOIN public.media_assets m ON m.id = c.image_media_id;
  `;

  const res = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/database/query`, {
    method: 'POST',
    headers: {
      'Authorization': `Bearer ${token}`,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({ query })
  });

  const media = await res.json();
  console.log(JSON.stringify(media, null, 2));
}

checkMediaAssets();
