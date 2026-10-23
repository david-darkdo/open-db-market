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

if (!token) {
  console.error('No Supabase token found in .env');
  process.exit(1);
}

// 39 categories needing verified professional images:
const CATEGORY_IMAGE_SOURCES = [
  // Product Categories (23)
  {
    slug: 'plumbing-pipes-fittings',
    name: 'Plumbing Pipes & Fittings',
    url: 'https://images.unsplash.com/photo-1581092160607-ee22621dd758?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'electrical-cables-fittings',
    name: 'Electrical Cables & Distribution',
    url: 'https://images.unsplash.com/photo-1558494949-ef010cbdcc31?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'mens-clothing',
    name: 'Men\'s Formal & Native Attire',
    url: 'https://images.unsplash.com/photo-1594938298603-c8148c4dae35?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'womens-clothing',
    name: 'Women\'s Dresses & RTW',
    url: 'https://images.unsplash.com/photo-1515372039744-b8f02a3ae446?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'bags-leather-goods',
    name: 'Bags, Luggage & Leather',
    url: 'https://images.unsplash.com/photo-1553062407-98eeb64c6a62?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'jewelry-watches',
    name: 'Jewelry & Luxury Watches',
    url: 'https://images.unsplash.com/photo-1522335789203-aabd1fc54bc9?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'computers-laptops',
    name: 'Computers & Laptops',
    url: 'https://images.unsplash.com/photo-1496181133206-80ce9b88a853?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'tvs-home-audio',
    name: 'TVs & Home Audio',
    url: 'https://images.unsplash.com/photo-1593784991095-a205069470b6?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'video-gaming',
    name: 'Video Gaming & Consoles',
    url: 'https://images.unsplash.com/photo-1606813907291-d86efa9b94db?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'phone-accessories',
    name: 'Phone Cases & Power Accessories',
    url: 'https://images.unsplash.com/photo-1609081219090-a6d81d3085bf?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'computer-accessories',
    name: 'Computer Peripherals & Networking',
    url: 'https://images.unsplash.com/photo-1587829741301-dc798b83add3?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'living-room-furniture',
    name: 'Living Room Furniture',
    url: 'https://images.unsplash.com/photo-1555041469-a586c61ea9bc?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'bedroom-furniture',
    name: 'Bedroom Furniture & Mattresses',
    url: 'https://images.unsplash.com/photo-1505693416388-ac5ce068fe85?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'office-furniture',
    name: 'Office & Commercial Furniture',
    url: 'https://images.unsplash.com/photo-1580481077111-92572b834455?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'home-lighting',
    name: 'Home Lighting & Fixtures',
    url: 'https://images.unsplash.com/photo-1513506003901-1e6a229e2d15?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'cars-vehicles',
    name: 'Cars, SUVs & Commercial Vehicles',
    url: 'https://images.unsplash.com/photo-1503376780353-7e6692767b70?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'auto-parts-spares',
    name: 'Auto Spare Parts & Fluids',
    url: 'https://images.unsplash.com/photo-1486006920555-c77dce18193b?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'farm-machinery-tools',
    name: 'Farm Machinery & Implements',
    url: 'https://images.unsplash.com/photo-1592982537447-7440770cbfc9?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'agro-inputs-feeds',
    name: 'Agro Inputs, Seeds & Feeds',
    url: 'https://images.unsplash.com/photo-1574323347407-f5e1ad6d020b?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'generators-solar-power',
    name: 'Generators, Solar & Inverters',
    url: 'https://images.unsplash.com/photo-1509391365360-2e959784a276?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'safety-ppe',
    name: 'Industrial Safety Gear & PPE',
    url: 'https://images.unsplash.com/photo-1578894381163-e72c17f2d45f?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'packaged-groceries',
    name: 'Packaged Groceries & Grains',
    url: 'https://images.unsplash.com/photo-1586201375761-83865001e31c?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'skincare-cosmetics',
    name: 'Skincare, Fragrances & Cosmetics',
    url: 'https://images.unsplash.com/photo-1620916566398-39f1143ab7be?auto=format&fit=crop&w=1024&h=1024&q=85'
  },

  // Service Categories (16)
  {
    slug: 'electrical-services',
    name: 'Electrical Installation & Repair',
    url: 'https://images.unsplash.com/photo-1621905251189-08b45d6a269e?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'plumbing-services',
    name: 'Plumbing & Pipefitting',
    url: 'https://images.unsplash.com/photo-1585704032915-c3400ca199e7?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'carpentry-woodwork',
    name: 'Carpentry & Woodwork',
    url: 'https://images.unsplash.com/photo-1588854337236-6889d631faa8?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'welding-metal-fabrication',
    name: 'Welding & Metal Fabrication',
    url: 'https://images.unsplash.com/photo-1504307651254-35680f356dfd?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'solar-inverter-services',
    name: 'Solar & Inverter Installation',
    url: 'https://images.unsplash.com/photo-1508873696983-2df5293cb325?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'borehole-water-treatment',
    name: 'Borehole Drilling & Water Treatment',
    url: 'https://images.unsplash.com/photo-1584467735871-8e85353a8413?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'cctv-security-services',
    name: 'CCTV & Security Systems',
    url: 'https://images.unsplash.com/photo-1557597774-9d273605dfa9?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'ac-refrigeration-services',
    name: 'AC & Refrigeration Services',
    url: 'https://images.unsplash.com/photo-1621905252507-b35492cc74b4?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'generator-repair-services',
    name: 'Generator Repair & Servicing',
    url: 'https://images.unsplash.com/photo-1581092162384-8987c1d64718?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'tailoring-fashion-services',
    name: 'Bespoke Tailoring & Fashion Design',
    url: 'https://images.unsplash.com/photo-1598808503746-f34c53b9323e?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'event-planning-catering',
    name: 'Event Planning & Catering',
    url: 'https://images.unsplash.com/photo-1519167758481-83f550bb49b3?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'auto-mechanic-diagnostics',
    name: 'Auto Mechanic & Diagnostics',
    url: 'https://images.unsplash.com/photo-1619642751034-765dfdf7c58e?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'cleaning-fumigation-services',
    name: 'Cleaning, Janitorial & Fumigation',
    url: 'https://images.unsplash.com/photo-1581578731548-c64695cc6952?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'makeup-beauty-services',
    name: 'Makeup, Beauty & Hairstyling',
    url: 'https://images.unsplash.com/photo-1487412720507-e7ab37603c6f?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'logistics-dispatch-services',
    name: 'Logistics, Freight & Dispatch',
    url: 'https://images.unsplash.com/photo-1616401784845-180882ba9ba8?auto=format&fit=crop&w=1024&h=1024&q=85'
  },
  {
    slug: 'architectural-structural-design',
    name: 'Architectural & Structural Design',
    url: 'https://images.unsplash.com/photo-1503387762-592deb58ef4e?auto=format&fit=crop&w=1024&h=1024&q=85'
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
if (!fs.existsSync(cacheDir)) {
  fs.mkdirSync(cacheDir, { recursive: true });
}

async function processCategories() {
  console.log(`Starting processing for ${CATEGORY_IMAGE_SOURCES.length} categories...`);
  let successCount = 0;
  let failCount = 0;

  for (let i = 0; i < CATEGORY_IMAGE_SOURCES.length; i++) {
    const item = CATEGORY_IMAGE_SOURCES[i];
    const prefix = `[${i + 1}/${CATEGORY_IMAGE_SOURCES.length}]`;

    // Strictly enforce Stainless Steel preservation rule
    if (item.slug === 'stainless-steel') {
      console.warn(`${prefix} SAFETY CHECK: Skipping stainless-steel per strict Rule 3.`);
      continue;
    }

    try {
      console.log(`\n${prefix} Downloading image for '${item.name}' (${item.slug})...`);
      const localFilePath = path.join(cacheDir, `${item.slug}.jpg`);

      if (!fs.existsSync(localFilePath)) {
        const fetchRes = await fetch(item.url);
        if (!fetchRes.ok) throw new Error(`Download failed HTTP ${fetchRes.status}`);
        const buf = Buffer.from(await fetchRes.arrayBuffer());
        fs.writeFileSync(localFilePath, buf);
        console.log(`  Saved ${buf.length} bytes to ${localFilePath}`);
      } else {
        console.log(`  Using cached ${localFilePath}`);
      }

      // Upload to Cloudinary authenticated storage
      const fileBuf = fs.readFileSync(localFilePath);
      const base64Data = `data:image/jpeg;base64,${fileBuf.toString('base64')}`;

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
        const errText = await uploadRes.text();
        throw new Error(`Cloudinary error [${uploadRes.status}]: ${errText}`);
      }

      const cResult = await uploadRes.json();
      const storagePath = `${sellerId}/cloudinary/${cResult.public_id}`;

      // Insert media_assets and link to categories table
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
      if (!Array.isArray(dbJson) || dbJson.length === 0) {
        throw new Error(`Database update failed for slug '${item.slug}': ${JSON.stringify(dbJson)}`);
      }

      console.log(`  ✓ Successfully uploaded and linked: media_id=${dbJson[0].image_media_id}`);
      successCount++;
    } catch (err) {
      console.error(`  ✗ Error on '${item.slug}':`, err.message);
      failCount++;
    }
  }

  console.log(`\n========================================`);
  console.log(`COMPLETED: ${successCount} successful, ${failCount} failed.`);
  console.log(`========================================`);
}

processCategories();
