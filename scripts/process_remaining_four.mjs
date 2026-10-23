import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';

const cloudName = "lw0zczk9";
const apiKey = "615545386117974";
const apiSecret = "yaduwzeaIfjcC3tKfrmjoqiqmBg";
const sellerId = "09c51cb2-356e-4d55-abac-ec065de14282";

const projectRef = 'rfpctudoprcavdgovqyf';
const envContent = fs.readFileSync('.env', 'utf-8');
const match = envContent.match(/superbase_access_token=["']?([^"'\r\n]+)/);
const token = match ? match[1] : null;

const REMAINING_FOUR = [
  {
    slug: 'office-furniture',
    name: 'Office & Commercial Furniture',
    url: 'https://images.unsplash.com/photo-1524758631624-e2822e304c36?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'auto-parts-spares',
    name: 'Auto Spare Parts & Fluids',
    url: 'https://images.unsplash.com/photo-1619642751034-765dfdf7c58e?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'generators-solar-power',
    name: 'Generators, Solar & Inverters',
    url: 'https://images.unsplash.com/photo-1513694203232-719a280e022f?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'solar-inverter-services',
    name: 'Solar & Inverter Installation',
    url: 'https://images.unsplash.com/photo-1559302504-64aae6ca6b6d?auto=format&fit=crop&w=1024&h=1024&q=85'
  }
];

function sha1(input) {
  return crypto.createHash('sha1').update(input).digest('hex');
}

function signParams(params, secret) {
  const str = Object.keys(params)
    .filter(k => params[k] !== '' && params[k] !== undefined)
    .sort()
    .map(k => `${k}=${params[k]}`)
    .join('&');
  return sha1(str + secret);
}

const cacheDir = 'scripts/downloaded_category_images';

async function processRemaining() {
  console.log(`Processing remaining 4 categories...`);
  for (const item of REMAINING_FOUR) {
    console.log(`Downloading and uploading '${item.name}' (${item.slug})...`);
    const localFilePath = path.join(cacheDir, `${item.slug}.jpg`);

    const fetchRes = await fetch(item.url);
    if (!fetchRes.ok) throw new Error(`Fetch failed ${fetchRes.status}`);
    const buf = Buffer.from(await fetchRes.arrayBuffer());
    fs.writeFileSync(localFilePath, buf);
    console.log(`  Saved ${buf.length} bytes`);

    const base64Data = `data:image/jpeg;base64,${buf.toString('base64')}`;
    const timestamp = Math.floor(Date.now() / 1000);
    const rand = crypto.randomBytes(4).toString('hex');
    const publicId = `openmarkets/${sellerId}/cat-${item.slug}-${rand}`;

    const params = {
      public_id: publicId,
      timestamp: timestamp,
      type: 'authenticated',
      overwrite: 'false'
    };

    const signature = signParams(params, apiSecret);

    const formData = new FormData();
    formData.append('file', base64Data);
    formData.append('public_id', publicId);
    formData.append('timestamp', String(timestamp));
    formData.append('type', 'authenticated');
    formData.append('overwrite', 'false');
    formData.append('api_key', apiKey);
    formData.append('signature', signature);

    const uploadRes = await fetch(`https://api.cloudinary.com/v1_1/${cloudName}/image/upload`, {
      method: 'POST',
      body: formData
    });

    if (!uploadRes.ok) {
      throw new Error(`Cloudinary upload failed: ${await uploadRes.text()}`);
    }

    const cResult = await uploadRes.json();
    const storagePath = `${sellerId}/cloudinary/${cResult.public_id}`;

    const sql = `
      WITH new_media AS (
        INSERT INTO public.media_assets (
          seller_id, storage_path, kind, mime_type, size_bytes, provider,
          cloudinary_public_id, cloudinary_asset_id, resource_type, delivery_type,
          width, height
        ) VALUES (
          '${sellerId}', '${storagePath}', 'image', 'image/jpeg', ${cResult.bytes}, 'cloudinary',
          '${cResult.public_id}', '${cResult.asset_id || ''}', 'image', 'authenticated',
          ${cResult.width}, ${cResult.height}
        ) RETURNING id
      )
      UPDATE public.categories
      SET image_media_id = (SELECT id FROM new_media)
      WHERE slug = '${item.slug}'
      RETURNING id, name, slug, image_media_id;
    `;

    const dbRes = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/database/query`, {
      method: 'POST',
      headers: {
        'Authorization': `Bearer ${token}`,
        'Content-Type': 'application/json'
      },
      body: JSON.stringify({ query: sql })
    });

    const dbJson = await dbRes.json();
    console.log(`  ✓ Successfully updated [${item.slug}]: media_id=${dbJson[0].image_media_id}`);
  }

  console.log('ALL REMAINING 4 COMPLETED SUCCESSFULLY!');
}

processRemaining();
