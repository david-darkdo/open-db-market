import fs from 'node:fs';

console.log('--- AUDITING EXISTING ROUTES ---');
const routes = fs.readdirSync('src/routes');
console.log('Routes in src/routes:', routes);

console.log('\n--- AUDITING HOMEPAGE AND SEARCH IMPORTS ---');
if (fs.existsSync('src/routes/index.tsx')) {
  const indexCode = fs.readFileSync('src/routes/index.tsx', 'utf-8');
  console.log('index.tsx imports:', indexCode.split('\n').filter(l => l.startsWith('import')).slice(0, 15).join('\n'));
}

if (fs.existsSync('src/routes/search.tsx')) {
  const searchCode = fs.readFileSync('src/routes/search.tsx', 'utf-8');
  console.log('\nsearch.tsx imports:', searchCode.split('\n').filter(l => l.startsWith('import')).slice(0, 15).join('\n'));
}

console.log('\n--- AUDITING PRODUCT DETAIL ROUTE ---');
const prodRoutes = routes.filter(r => r.includes('p.') || r.includes('product') || r.includes('slug'));
console.log('Product/Detail routes:', prodRoutes);

console.log('\n--- AUDITING SERVICES IN SRC/COMPONENTS OR ROUTES ---');
const components = fs.readdirSync('src/components');
console.log('Matching components:', components.filter(c => /service|product|card|carousel|search|filter|family/i.test(c)));
