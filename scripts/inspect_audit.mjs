import fs from 'node:fs';

const categories = JSON.parse(fs.readFileSync('scripts/category_audit.json', 'utf-8'));

function publicMediaUrl(path) {
  if (!path) return null;
  if (/^https?:\/\//i.test(path)) return path;
  return `https://res.cloudinary.com/lw0zczk9/image/upload/${path.replace(/^\/+/, '')}`;
}

console.log('=== AUDIT OF ALL 57 CATEGORIES ===\n');

const productCats = categories.filter(c => c.niche_mode === 'product');
const serviceCats = categories.filter(c => c.niche_mode === 'service');

console.log(`Product Categories (${productCats.length}):`);
for (const c of productCats) {
  const url = publicMediaUrl(c.storage_path);
  console.log(`- ${c.name} (slug: '${c.slug}'): ${url ? 'HAS IMAGE -> ' + url : 'NO IMAGE'}`);
}

console.log(`\nService Categories (${serviceCats.length}):`);
for (const c of serviceCats) {
  const url = publicMediaUrl(c.storage_path);
  console.log(`- ${c.name} (slug: '${c.slug}'): ${url ? 'HAS IMAGE -> ' + url : 'NO IMAGE'}`);
}
