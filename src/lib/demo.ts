import tiles from '@/assets/tiles.jpg.asset.json';
import wood from '@/assets/wood.jpg.asset.json';
import bath from '@/assets/bath.jpg.asset.json';
import home from '@/assets/home.jpg.asset.json';
export { pageHead } from './seo';
export const demoListings = [
  { slug: 'marble-porcelain', title: 'Marble-look porcelain tiles', currency_code: 'NGN', amount: 18500, price_unit: 'm²', city: 'Lagos', seller_name: 'Sample tile showroom', category: 'Tiles & flooring', image_url: tiles.url, badge: 'Demo' },
  { slug: 'interior-wood', title: 'Natural wood interior finish', currency_code: 'NGN', amount: 45000, price_unit: 'm²', city: 'Abuja', seller_name: 'Sample interiors showroom', category: 'Doors & woodwork', image_url: wood.url, badge: 'Demo' },
  { slug: 'bathroom-fittings', title: 'Contemporary bathroom fittings', currency_code: 'NGN', amount: 95000, price_unit: 'set', city: 'Lagos', seller_name: 'Sample bathroom showroom', category: 'Bathroom & plumbing', image_url: bath.url, badge: 'Demo' },
  { slug: 'roofing-sheets', title: 'Stone-coated roofing sheets', currency_code: 'NGN', amount: 8200, price_unit: 'sheet', city: 'Port Harcourt', seller_name: 'Sample roofing showroom', category: 'Roofing & ceilings', image_url: home.url, badge: 'Demo' },
];
export function filterDemo(q: string, category: string) {
  const query = q.trim().toLowerCase();
  return demoListings.filter(item => (!query || `${item.title} ${item.category} ${item.city}`.toLowerCase().includes(query)) && (!category || item.category === category));
}
