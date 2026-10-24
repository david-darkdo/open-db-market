import fs from 'node:fs';

const env = fs.readFileSync('.env', 'utf-8');
const tokenMatch = env.match(/VERCEL_TOKEN="?([^"\r\n]+)"?/);
const token = tokenMatch ? tokenMatch[1] : null;

const url = 'https://api.vercel.com/v6/deployments?projectId=prj_MsYglM6gsNGOLQNexwZcfwyY9NT7&teamId=team_Kx8783GbGJPDHOr3ZRcVyJlL&limit=3';

async function checkDeployments() {
  const res = await fetch(url, {
    headers: { Authorization: `Bearer ${token}` }
  });
  const data = await res.json();
  if (data.deployments) {
    data.deployments.forEach(d => {
      console.log(`- ID: ${d.uid}, State: ${d.state || d.readyState}, Commit: ${d.meta?.githubCommitSha?.slice(0, 7)}, URL: https://${d.url}, Created: ${new Date(d.createdAt).toISOString()}`);
    });
  } else {
    console.log(data);
  }
}

checkDeployments().catch(console.error);
