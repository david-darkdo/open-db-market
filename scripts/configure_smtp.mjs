import fs from 'node:fs';

// Read access token from .env or .env.local
let token = process.env.SUPABASE_ACCESS_TOKEN;
if (!token && fs.existsSync('.env')) {
  const m = fs.readFileSync('.env', 'utf-8').match(/superbase_access_token="?([^"\r\n]+)"?/);
  if (m) token = m[1];
}
if (!token && fs.existsSync('../.env.local')) {
  const m = fs.readFileSync('../.env.local', 'utf-8').match(/SUPABASE_ACCESS_TOKEN="?([^"\r\n]+)"?/);
  if (m) token = m[1];
}

const PROJECT_REF = 'rfpctudoprcavdgovqyf';
const AUTH_CONFIG_URL = `https://api.supabase.com/v1/projects/${PROJECT_REF}/config/auth`;

export async function configureCustomSmtp(options = {}) {
  const host = options.host || process.env.SUPABASE_SMTP_HOST || 'smtp.resend.com';
  const port = options.port || Number(process.env.SUPABASE_SMTP_PORT) || 465;
  const user = options.user || process.env.SUPABASE_SMTP_USER || 'resend';
  const pass = options.pass || process.env.SUPABASE_SMTP_PASS;
  const adminEmail = options.adminEmail || process.env.SUPABASE_SMTP_ADMIN_EMAIL || 'onboarding@zitromarket.com';
  const senderName = options.senderName || process.env.SUPABASE_SMTP_SENDER_NAME || 'Zitro Market';
  const rateLimit = options.rateLimit || Number(process.env.SUPABASE_RATE_LIMIT_EMAIL_SENT) || 100;

  if (!token) {
    throw new Error('Supabase Management API access token not found');
  }

  if (!pass) {
    console.error('Missing SMTP password/API key (SUPABASE_SMTP_PASS).');
    console.error('Usage: node scripts/configure_smtp.mjs <smtp_password_or_resend_api_key>');
    process.exit(1);
  }

  const payload = {
    smtp_host: host,
    smtp_port: port,
    smtp_user: user,
    smtp_pass: pass,
    smtp_admin_email: adminEmail,
    smtp_sender_name: senderName,
    rate_limit_email_sent: rateLimit,
    smtp_max_frequency: 1,
    mailer_autoconfirm: false // Preserve email verification flow
  };

  console.log(`Configuring custom SMTP for project ${PROJECT_REF}...`);
  console.log(`Host: ${host}:${port}, User: ${user}, Sender: ${senderName} <${adminEmail}>, Rate Limit: ${rateLimit}/hour`);

  const res = await fetch(AUTH_CONFIG_URL, {
    method: 'PATCH',
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify(payload)
  });

  const body = await res.json();
  if (!res.ok) {
    console.error(`Supabase API responded with status ${res.status}:`, body);
    process.exit(1);
  }

  console.log('✓ Successfully configured custom SMTP and updated rate limits!');
  console.log(`Current rate_limit_email_sent: ${body.rate_limit_email_sent}`);
  console.log(`Current smtp_host: ${body.smtp_host}`);
  console.log(`Current smtp_sender_name: ${body.smtp_sender_name}`);
}

const cliPass = process.argv[2];
if (cliPass) {
  configureCustomSmtp({ pass: cliPass }).catch(console.error);
} else if (process.env.SUPABASE_SMTP_PASS) {
  configureCustomSmtp().catch(console.error);
} else {
  // If run without arguments, display current auth rate limit and SMTP status
  if (token) {
    fetch(AUTH_CONFIG_URL, { headers: { Authorization: `Bearer ${token}` } })
      .then(r => r.json())
      .then(cfg => {
        console.log('Current Supabase Auth Configuration:');
        console.log(`- smtp_host: ${cfg.smtp_host || 'none (default built-in mailer)'}`);
        console.log(`- rate_limit_email_sent: ${cfg.rate_limit_email_sent} / hour`);
        console.log(`- mailer_autoconfirm: ${cfg.mailer_autoconfirm}`);
        console.log(`- rate_limit_verify: ${cfg.rate_limit_verify} / hour`);
        console.log(`- rate_limit_anonymous_users: ${cfg.rate_limit_anonymous_users} / hour`);
        console.log('\nTo configure Custom SMTP (e.g. Resend), run:');
        console.log('node scripts/configure_smtp.mjs <RESEND_API_KEY>');
      })
      .catch(console.error);
  }
}
