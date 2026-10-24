import fs from 'node:fs';
import path from 'node:path';

function searchDir(dir, pattern) {
  const files = fs.readdirSync(dir);
  for (const file of files) {
    const full = path.join(dir, file);
    if (fs.statSync(full).isDirectory()) continue;
    const content = fs.readFileSync(full, 'utf-8');
    const lines = content.split('\n');
    lines.forEach((line, idx) => {
      if (pattern.test(line)) {
        console.log(`${file}:${idx + 1}: ${line.trim()}`);
      }
    });
  }
}

console.log('Searching migrations for entitlement functions...');
searchDir('drizzle/migrations', /entitlement|max_active/i);
