import fs from 'node:fs';

const filePath = 'src/lib/admin.ts';
let content = fs.readFileSync(filePath, 'utf-8').replace(/\r\n/g, '\n');

const oldProductKeys = `export const PRODUCT_ENTITLEMENT_KEYS = [
  { key: 'max_active_listings', label: 'Maximum active products', enforced: true },
  { key: 'max_images_per_listing', label: 'Images per product', enforced: true },
  { key: 'max_videos_per_listing', label: 'Videos per product', enforced: true },
  { key: 'max_families', label: 'Seller product families', enforced: false },
  { key: 'featured_slots', label: 'Featured discovery slots', enforced: false },
] as const;`;

const newProductKeys = `export const PRODUCT_ENTITLEMENT_KEYS = [
  { key: 'max_active_listings', label: 'Maximum active products', enforced: true },
  { key: 'max_categories', label: 'Maximum product categories', enforced: true },
  { key: 'max_images_per_listing', label: 'Images per product', enforced: true },
  { key: 'max_videos_per_listing', label: 'Videos per product', enforced: true },
  { key: 'max_families', label: 'Seller product families', enforced: false },
  { key: 'featured_slots', label: 'Featured discovery slots', enforced: false },
] as const;`;

const oldServiceKeys = `export const SERVICE_ENTITLEMENT_KEYS = [
  { key: 'max_active_services', label: 'Maximum active services', enforced: true },
  { key: 'max_service_images', label: 'Images per service portfolio', enforced: true },
  { key: 'max_service_videos', label: 'Videos per service portfolio', enforced: true },
  { key: 'featured_slots', label: 'Featured discovery slots', enforced: false },
] as const;`;

const newServiceKeys = `export const SERVICE_ENTITLEMENT_KEYS = [
  { key: 'max_active_services', label: 'Maximum active services', enforced: true },
  { key: 'max_service_categories', label: 'Maximum service categories', enforced: true },
  { key: 'max_service_images', label: 'Images per service portfolio', enforced: true },
  { key: 'max_service_videos', label: 'Videos per service portfolio', enforced: true },
  { key: 'featured_slots', label: 'Featured discovery slots', enforced: false },
] as const;`;

const oldEntKeys = `export const ENTITLEMENT_KEYS = [
  { key: 'max_active_listings', label: 'Maximum active products', enforced: true },
  { key: 'max_images_per_listing', label: 'Images per product', enforced: true },
  { key: 'max_videos_per_listing', label: 'Videos per product', enforced: true },
  { key: 'max_active_services', label: 'Maximum active services', enforced: true },
  { key: 'max_service_images', label: 'Images per service portfolio', enforced: true },
  { key: 'max_service_videos', label: 'Videos per service portfolio', enforced: true },
  { key: 'max_families', label: 'Seller product families', enforced: false },
  { key: 'featured_slots', label: 'Featured discovery slots', enforced: false },
] as const;`;

const newEntKeys = `export const ENTITLEMENT_KEYS = [
  { key: 'max_active_listings', label: 'Maximum active products', enforced: true },
  { key: 'max_categories', label: 'Maximum product categories', enforced: true },
  { key: 'max_images_per_listing', label: 'Images per product', enforced: true },
  { key: 'max_videos_per_listing', label: 'Videos per product', enforced: true },
  { key: 'max_active_services', label: 'Maximum active services', enforced: true },
  { key: 'max_service_categories', label: 'Maximum service categories', enforced: true },
  { key: 'max_service_images', label: 'Images per service portfolio', enforced: true },
  { key: 'max_service_videos', label: 'Videos per service portfolio', enforced: true },
  { key: 'max_families', label: 'Seller product families', enforced: false },
  { key: 'featured_slots', label: 'Featured discovery slots', enforced: false },
] as const;`;

content = content.replace(oldEntKeys, newEntKeys);
content = content.replace(oldProductKeys, newProductKeys);
content = content.replace(oldServiceKeys, newServiceKeys);

fs.writeFileSync(filePath, content, 'utf-8');
console.log('Updated src/lib/admin.ts successfully!');
