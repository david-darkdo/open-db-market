import fs from 'node:fs';

const env = fs.readFileSync('.env', 'utf-8');
const token = env.match(/superbase_access_token=["']?([^"'\r\n]+)/)[1];
const projectRef = 'rfpctudoprcavdgovqyf';

async function testPatch() {
  console.log('Testing PATCH /config/auth to adjust rate limits...');
  const res = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/config/auth`, {
    method: 'PATCH',
    headers: {
      'Authorization': `Bearer ${token}`,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({
      rate_limit_email_sent: 100,
      smtp_max_frequency: 1
    })
  });
  console.log('PATCH status:', res.status);
  const data = await res.json();
  console.log('Updated config subset:', {
    rate_limit_email_sent: data.rate_limit_email_sent,
    smtp_max_frequency: data.smtp_max_frequency,
    rate_limit_verify: data.rate_limit_verify,
    rate_limit_otp: data.rate_limit_otp,
    smtp_host: data.smtp_host,
    message: data.message
  });
}

testPatch().catch(console.error);
