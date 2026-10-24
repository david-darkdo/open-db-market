import fs from 'node:fs';

const projectRef = 'rfpctudoprcavdgovqyf';
const envContent = fs.readFileSync('.env', 'utf-8');
const match = envContent.match(/superbase_access_token=["']?([^"'\r\n]+)/);
const token = match ? match[1] : null;

async function executeSql(query) {
  const res = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/database/query`, {
    method: 'POST',
    headers: {
      'Authorization': `Bearer ${token}`,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({ query })
  });
  if (!res.ok) {
    throw new Error(`Supabase query failed: ${res.status} ${await res.text()}`);
  }
  return res.json();
}

async function auditLogs() {
  console.log('Querying auth logs from database...');
  // check table structure
  const cols = await executeSql(`
    SELECT column_name, data_type 
    FROM information_schema.columns 
    WHERE table_schema = 'auth' AND table_name = 'audit_log_entries';
  `);
  console.log('Columns in auth.audit_log_entries:', cols.map(c => c.column_name));

  const entries = await executeSql(`
    SELECT instance_id, id, payload, created_at, ip_address
    FROM auth.audit_log_entries
    ORDER BY created_at DESC
    LIMIT 20;
  `);
  console.log(`Found ${entries.length} audit entries.`);
  entries.forEach(e => {
    console.log(`[${e.created_at}] IP: ${e.ip_address} | Payload:`, JSON.stringify(e.payload));
  });

  // Also check auth.users count and recent signups
  const users = await executeSql(`
    SELECT id, email, created_at, email_confirmed_at, last_sign_in_at
    FROM auth.users
    ORDER BY created_at DESC
    LIMIT 10;
  `);
  console.log(`Recent users in auth.users (${users.length}):`);
  users.forEach(u => {
    console.log(`- ${u.email} | Created: ${u.created_at} | Confirmed: ${u.email_confirmed_at ? 'YES' : 'NO'}`);
  });
}

auditLogs().catch(console.error);
