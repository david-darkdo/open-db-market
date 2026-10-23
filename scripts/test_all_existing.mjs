import crypto from 'node:crypto';
import fs from 'node:fs';

const cloudName = "lw0zczk9";
const apiKey = "615545386117974";
const apiSecret = "yaduwzeaIfjcC3tKfrmjoqiqmBg";

const categories = JSON.parse(fs.readFileSync('scripts/category_audit.json', 'utf-8'));

function signDelivery(publicId, transform, deliveryType = 'authenticated') {
  const toSign = `${transform ? transform + '/' : ''}${publicId}${apiSecret}`;
  const sig = crypto.createHash('sha1').update(toSign).digest('base64')
    .replace(/\+/g, '-').replace(/\//g, '_').substring(0, 8);
  return `https://res.cloudinary.com/${cloudName}/image/${deliveryType}/s--${sig}--/${transform ? transform + '/' : ''}${publicId}`;
}

async function testAllExisting() {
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

  const projectRef = 'rfpctudoprcavdgovqyf';
  const envContent = fs.readFileSync('.env', 'utf-8');
  const match = envContent.match(/superbase_access_token=["']?([^"'\r\n]+)/);
  const token = match ? match[1] : null;

  const res = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/database/query`, {
    method: 'POST',
    headers: {
      'Authorization': `Bearer ${token}`,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({ query })
  });

  const media = await res.json();
  const transform = "c_fill,g_auto,w_600,h_600,q_auto,f_auto";

  console.log(`Testing all ${media.length} category images with authenticated signature:`);
  for (const item of media) {
    const url = signDelivery(item.cloudinary_public_id, transform, item.delivery_type);
    try {
      const resp = await fetch(url, { method: 'HEAD' });
      const len = resp.headers.get('content-length');
      const ct = resp.headers.get('content-type');
      console.log(`- ${item.name} (${item.slug}): HTTP ${resp.status} (${ct}, ${len} bytes)`);
    } catch (e) {
      console.log(`- ${item.name} (${item.slug}): Error ${e.message}`);
    }
  }
}

testAllExisting();
