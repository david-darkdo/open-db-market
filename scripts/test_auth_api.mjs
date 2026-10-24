import fs from 'node:fs';

const env = fs.readFileSync('.env', 'utf-8');
const token = env.match(/superbase_access_token=["']?([^"'\r\n]+)/)[1];
const projectRef = 'rfpctudoprcavdgovqyf';

console.log('Token starts with:', token.slice(0, 10));

async function check() {
  try {
    const res = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/config/auth`, {
      headers: {
        'Authorization': `Bearer ${token}`
      }
    });
    console.log('HTTP status:', res.status);
    const text = await res.text();
    console.log('Body length:', text.length);
    console.log('Body snippet:', text.slice(0, 500));
    fs.writeFileSync('scripts/auth_config_dump.json', text, 'utf-8');
    console.log('Saved to scripts/auth_config_dump.json');
  } catch (err) {
    console.error('Error fetching auth config:', err);
  }
}

check();
