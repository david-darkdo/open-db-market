import fs from 'node:fs';

const env = fs.readFileSync('.env', 'utf-8');
const tokenMatch = env.match(/VERCEL_TOKEN="?([^"\r\n]+)"?/);
const token = tokenMatch ? tokenMatch[1] : null;

const url = 'https://api.vercel.com/v9/projects/prj_MsYglM6gsNGOLQNexwZcfwyY9NT7/env?teamId=team_Kx8783GbGJPDHOr3ZRcVyJlL';

async function checkVercelEnv() {
  const res = await fetch(url, {
    headers: { Authorization: `Bearer ${token}` }
  });
  console.log('Status:', res.status);
  const data = await res.json();
  if (data.envs) {
    console.log('Found env variables in Vercel:');
    data.envs.forEach(e => {
      console.log(`- ${e.key} (targets: ${e.target.join(',')})`);
    });
  } else {
    console.log('Response:', data);
  }
}

checkVercelEnv().catch(console.error);
