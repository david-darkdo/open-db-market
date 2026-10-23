import { readFileSync } from 'node:fs';

const envContent = readFileSync('.env', 'utf8');
const tokenMatch = envContent.match(/VERCEL_TOKEN="?([^"\r\n]+)"?/);
const token = tokenMatch ? tokenMatch[1] : null;

if (!token) {
  console.error('VERCEL_TOKEN not found in .env');
  process.exit(1);
}

const url = 'https://api.vercel.com/v6/deployments?projectId=prj_MsYglM6gsNGOLQNexwZcfwyY9NT7&teamId=team_Kx8783GbGJPDHOr3ZRcVyJlL&limit=5';

fetch(url, {
  headers: {
    Authorization: `Bearer ${token}`
  }
})
  .then(res => res.json())
  .then(data => {
    if (data.deployments) {
      console.log('Deployments found:', data.deployments.length);
      data.deployments.forEach(d => {
        console.log(`[${d.state}] ID: ${d.uid} | URL: https://${d.url} | Target: ${d.target} | Created: ${new Date(d.createdAt).toISOString()} | Commit: ${d.meta?.githubCommitSha?.slice(0, 7) || 'n/a'}`);
      });
    } else {
      console.log('Error/Response:', data);
    }
  })
  .catch(err => {
    console.error('Fetch error:', err);
  });
