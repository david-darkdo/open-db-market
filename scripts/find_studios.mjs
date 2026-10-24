import fs from 'node:fs';

const files = ['src/routes/create.tsx', 'src/routes/sell.index.tsx'];
for (const f of files) {
  if (fs.existsSync(f)) {
    console.log(f, 'exists');
  }
}

// search for ListingWizard / ServiceStudio in src
import path from 'node:path';
function findFiles(dir) {
  for (const item of fs.readdirSync(dir)) {
    const full = path.join(dir, item);
    if (fs.statSync(full).isDirectory()) {
      if (item !== 'node_modules' && item !== '.git') findFiles(full);
    } else if (/listing|studio|wizard|create/i.test(item)) {
      console.log(full);
    }
  }
}
findFiles('src');
