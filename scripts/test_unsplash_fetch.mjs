import fs from 'node:fs';

async function testFetch() {
  // Curated Unsplash photo of PPR pipes and brass plumbing fittings:
  // e.g. photo id or direct high-res photo URL
  const testUrl = "https://images.unsplash.com/photo-1581092160607-ee22621dd758?auto=format&fit=crop&w=1024&h=1024&q=85";
  console.log('Fetching test image from:', testUrl);

  const res = await fetch(testUrl);
  if (!res.ok) throw new Error(`HTTP ${res.status}`);

  const buffer = Buffer.from(await res.arrayBuffer());
  fs.writeFileSync('scripts/test_plumbing.jpg', buffer);
  console.log(`Saved scripts/test_plumbing.jpg (${buffer.length} bytes)`);
}

testFetch();
