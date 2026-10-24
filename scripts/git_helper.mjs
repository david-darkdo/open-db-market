import { execSync } from 'node:child_process';

const cmd = process.argv.slice(2).join(' ') || 'status -uno';
try {
  const output = execSync(`git ${cmd}`, { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] });
  console.log(output);
} catch (err) {
  console.error('Error executing git command:', err.stderr || err.message);
  process.exit(1);
}
