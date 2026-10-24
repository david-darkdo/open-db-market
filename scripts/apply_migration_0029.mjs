import fs from 'node:fs';

const projectRef = 'rfpctudoprcavdgovqyf';
const envContent = fs.readFileSync('.env', 'utf-8');
const match = envContent.match(/superbase_access_token=["']?([^"'\r\n]+)/);
const token = match ? match[1] : null;

async function applyMigration() {
  console.log('Applying 0029_subscription_category_entitlements.sql...');
  const sql = fs.readFileSync('drizzle/migrations/0029_subscription_category_entitlements.sql', 'utf-8');

  const res = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/database/query`, {
    method: 'POST',
    headers: {
      'Authorization': `Bearer ${token}`,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({ query: sql })
  });

  if (!res.ok) {
    const errText = await res.text();
    console.error('Migration failed:', res.status, errText);
    process.exit(1);
  }

  const result = await res.json();
  console.log('Migration successfully applied!', result);

  // Verify seeded entitlements
  const verifyRes = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/database/query`, {
    method: 'POST',
    headers: {
      'Authorization': `Bearer ${token}`,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({
      query: `
        SELECT p.code, p.name, p.target_mode, e.key, e.int_value
        FROM public.plans p
        JOIN public.plan_entitlements e ON e.plan_id = p.id
        WHERE e.key IN ('max_categories', 'max_service_categories')
        ORDER BY p.target_mode, p.sort_order;
      `
    })
  });
  const data = await verifyRes.json();
  console.log('Seeded category entitlements in DB:');
  console.table(data);
}

applyMigration().catch(console.error);
