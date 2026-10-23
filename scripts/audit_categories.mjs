import fs from 'node:fs';

const projectRef = 'rfpctudoprcavdgovqyf';
const envContent = fs.readFileSync('.env', 'utf-8');
const match = envContent.match(/superbase_access_token=["']?([^"'\r\n]+)/);
const token = match ? match[1] : null;

async function auditCategories() {
  const query = `
    SELECT 
      c.id,
      c.name,
      c.slug,
      c.sort_order,
      c.is_active,
      c.image_media_id,
      m.storage_path,
      m.kind as media_kind,
      n.id as niche_id,
      n.slug as niche_slug,
      n.name as niche_name,
      n.mode as niche_mode
    FROM public.categories c
    JOIN public.niches n ON n.id = c.niche_id
    LEFT JOIN public.media_assets m ON m.id = c.image_media_id
    ORDER BY n.mode, c.sort_order, c.name;
  `;

  const res = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/database/query`, {
    method: 'POST',
    headers: {
      'Authorization': `Bearer ${token}`,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({ query })
  });

  const categories = await res.json();
  console.log(`Total categories found: ${categories.length}`);
  fs.writeFileSync('scripts/category_audit.json', JSON.stringify(categories, null, 2));

  console.log('Categories with existing image_media_id:');
  const withImage = categories.filter(c => c.image_media_id !== null);
  for (const c of withImage) {
    console.log(`- [${c.niche_mode}] ${c.name} (${c.slug}): media_id=${c.image_media_id}, path=${c.storage_path}`);
  }

  console.log(`\nCategories without image: ${categories.length - withImage.length}`);
}

auditCategories();
