import fs from 'node:fs';
import crypto from 'node:crypto';

const cloudName = "lw0zczk9";
const apiKey = "615545386117974";
const apiSecret = "yaduwzeaIfjcC3tKfrmjoqiqmBg";
const sellerId = "09c51cb2-356e-4d55-abac-ec065de14282";

const projectRef = 'rfpctudoprcavdgovqyf';
const envContent = fs.readFileSync('.env', 'utf-8');
const match = envContent.match(/superbase_access_token=["']?([^"'\r\n]+)/);
const token = match ? match[1] : null;

if (!token) {
  console.error('No token found in .env');
  process.exit(1);
}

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

export async function uploadSingleCategoryPhoto(filePath, categorySlug) {
  // CRITICAL RULE 3: Stainless steel must never be modified!
  if (categorySlug === 'stainless-steel') {
    throw new Error('SAFETY VIOLATION: Stainless Steel category image must be strictly preserved!');
  }

  if (!fs.existsSync(filePath)) {
    throw new Error(`File not found: ${filePath}`);
  }

  const fileBuf = fs.readFileSync(filePath);
  const base64Data = `data:image/jpeg;base64,${fileBuf.toString('base64')}`;

  const timestamp = Math.floor(Date.now() / 1000);
  const rand = crypto.randomBytes(4).toString('hex');
  const publicId = `openmarkets/${sellerId}/cat-${categorySlug}-${rand}`;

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
    const errText = await uploadRes.text();
    throw new Error(`Cloudinary upload failed [${uploadRes.status}]: ${errText}`);
  }

  const result = await uploadRes.json();
  const storagePath = `${sellerId}/cloudinary/${result.public_id}`;

  // Insert into media_assets and update category
  const sql = `
    WITH new_media AS (
      INSERT INTO public.media_assets (
        seller_id, storage_path, kind, mime_type, size_bytes, provider,
        cloudinary_public_id, cloudinary_asset_id, resource_type, delivery_type,
        width, height
      ) VALUES (
        '${sellerId}', '${storagePath}', 'image', 'image/jpeg', ${result.bytes}, 'cloudinary',
        '${result.public_id}', '${result.asset_id || ''}', 'image', 'authenticated',
        ${result.width}, ${result.height}
      ) RETURNING id
    )
    UPDATE public.categories
    SET image_media_id = (SELECT id FROM new_media)
    WHERE slug = '${categorySlug}'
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
  return {
    slug: categorySlug,
    publicId: result.public_id,
    storagePath,
    bytes: result.bytes,
    dimensions: `${result.width}x${result.height}`,
    category: dbJson[0]
  };
}

export async function uploadCategoryMap(categoryMap) {
  const results = [];
  for (const [slug, path] of Object.entries(categoryMap)) {
    try {
      console.log(`Processing [${slug}] from ${path}...`);
      const res = await uploadSingleCategoryPhoto(path, slug);
      console.log(`✓ Attached [${slug}]: media_id=${res.category.image_media_id}`);
      results.push(res);
    } catch (err) {
      console.error(`✗ Error on [${slug}]:`, err.message);
    }
  }
  return results;
}
