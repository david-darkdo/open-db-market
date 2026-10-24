import fs from 'node:fs';
import path from 'node:path';

function searchTableDef() {
  const files = fs.readdirSync('drizzle/migrations');
  for (const f of files) {
    if (!f.endsWith('.sql')) continue;
    const content = fs.readFileSync(path.join('drizzle/migrations', f), 'utf-8');
    const lines = content.split('\n');
    lines.forEach((l, idx) => {
      if (/create table.*services/i.test(l) || /create table.*listings/i.test(l)) {
        console.log(`${f}:${idx+1}: ${l}`);
      }
    });
  }
}
searchTableDef();
