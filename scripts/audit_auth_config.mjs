import fs from 'node:fs';

const env = fs.readFileSync('.env', 'utf-8');
const token = env.match(/superbase_access_token=["']?([^"'\r\n]+)/)[1];
const projectRef = 'rfpctudoprcavdgovqyf';

async function main() {
  console.log('Querying Supabase Auth Config for:', projectRef);
  const res = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/config/auth`, {
    headers: { 'Authorization': `Bearer ${token}` }
  });
  console.log('Auth config HTTP status:', res.status);
  const data = await res.json();
  
  // Filter key fields for clarity
  console.log('--- Email & Rate Limit Settings ---');
  console.log({
    rate_limit_email_sent: data.rate_limit_email_sent,
    rate_limit_verify: data.rate_limit_verify,
    rate_limit_token_refresh: data.rate_limit_token_refresh,
    rate_limit_anonymous_users: data.rate_limit_anonymous_users,
    rate_limit_otp: data.rate_limit_otp,
    mailer_autoconfirm: data.mailer_autoconfirm,
    smtp_admin_email: data.smtp_admin_email,
    smtp_host: data.smtp_host,
    smtp_port: data.smtp_port,
    smtp_user: data.smtp_user,
    smtp_sender_name: data.smtp_sender_name,
    smtp_max_frequency: data.smtp_max_frequency
  });

  console.log('\n--- Full Config Dump ---');
  console.log(JSON.stringify(data, null, 2));
}

main().catch(err => {
  console.error('Audit failed:', err);
  process.exit(1);
});
