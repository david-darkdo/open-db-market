import fs from 'node:fs';

const env = fs.readFileSync('.env', 'utf-8');
const token = env.match(/superbase_access_token=["']?([^"'\r\n]+)/)[1];
const projectRef = 'rfpctudoprcavdgovqyf';

async function executeSql(query) {
  const controller = new AbortController();
  const t = setTimeout(() => controller.abort(), 10000);
  try {
    const res = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/database/query`, {
      method: 'POST',
      headers: {
        'Authorization': `Bearer ${token}`,
        'Content-Type': 'application/json'
      },
      body: JSON.stringify({ query }),
      signal: controller.signal
    });
    clearTimeout(t);
    return res.json();
  } catch (e) {
    clearTimeout(t);
    throw e;
  }
}

async function getAuthConfig() {
  const controller = new AbortController();
  const t = setTimeout(() => controller.abort(), 10000);
  try {
    const res = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/config/auth`, {
      headers: { 'Authorization': `Bearer ${token}` },
      signal: controller.signal
    });
    clearTimeout(t);
    const json = await res.json();
    return { status: res.status, data: json };
  } catch (e) {
    clearTimeout(t);
    return { error: e.message };
  }
}

async function run() {
  console.log('Testing SQL connection...');
  const now = await executeSql('SELECT NOW() as current_time, version();');
  console.log('SQL Connected:', now);

  console.log('Fetching auth audit logs from auth.audit_log_entries...');
  const auditLogs = await executeSql(`
    SELECT created_at, ip_address, payload 
    FROM auth.audit_log_entries 
    ORDER BY created_at DESC 
    LIMIT 20;
  `);
  console.log('Audit logs found:', auditLogs.length);
  if (auditLogs.length > 0) {
    console.log('Latest audit logs:', JSON.stringify(auditLogs.slice(0, 5), null, 2));
  }

  console.log('Testing Management API auth config...');
  const authConfig = await getAuthConfig();
  console.log('Management Auth Config:', JSON.stringify(authConfig, null, 2));
}

run().catch(console.error);
