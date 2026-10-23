import fs from 'node:fs';

const categories = JSON.parse(fs.readFileSync('scripts/category_audit.json', 'utf-8'));

function publicMediaUrl(path) {
  if (!path) return null;
  if (/^https?:\/\//i.test(path)) return path;
  return `https://res.cloudinary.com/lw0zczk9/image/upload/${path.replace(/^\/+/, '')}`;
}

async function checkExistingImages() {
  const withImages = categories.filter(c => c.image_media_id);
  console.log(`Checking ${withImages.length} existing category images...`);

  for (const c of withImages) {
    const url = publicMediaUrl(c.storage_path);
    try {
      const res = await fetch(url, { method: 'HEAD' });
      const len = res.headers.get('content-length');
      const type = res.headers.get('content-type');
      console.log(`- ${c.name} (${c.slug}): status=${res.status}, type=${type}, size=${len} bytes`);
    } catch (err) {
      console.error(`- ${c.name} (${c.slug}): Error ${err.message}`);
    }
  }
}

checkExistingImages();
