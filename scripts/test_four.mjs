import fs from 'node:fs';

const testCandidates = {
  'office-furniture': [
    'https://images.unsplash.com/photo-1524758631624-e2822e304c36?auto=format&fit=crop&w=1024&h=1024&q=85',
    'https://images.unsplash.com/photo-1505691938895-1758d7feb511?auto=format&fit=crop&w=1024&h=1024&q=85'
  ],
  'auto-parts-spares': [
    'https://images.unsplash.com/photo-1619642751034-765dfdf7c58e?auto=format&fit=crop&w=1024&h=1024&q=85',
    'https://images.unsplash.com/photo-1486262715619-67b85e0b08d3?auto=format&fit=crop&w=1024&h=1024&q=85'
  ],
  'generators-solar-power': [
    'https://images.unsplash.com/photo-1509391365360-2e959784a276?auto=format&fit=crop&w=1024&h=1024&q=85',
    'https://images.unsplash.com/photo-1513694203232-719a280e022f?auto=format&fit=crop&w=1024&h=1024&q=85'
  ],
  'solar-inverter-services': [
    'https://images.unsplash.com/photo-1509391365360-2e959784a276?auto=format&fit=crop&w=1024&h=1024&q=85',
    'https://images.unsplash.com/photo-1545209567-96024925baec?auto=format&fit=crop&w=1024&h=1024&q=85'
  ]
};

async function testUrls() {
  for (const [slug, urls] of Object.entries(testCandidates)) {
    for (const url of urls) {
      try {
        const res = await fetch(url, { method: 'HEAD' });
        console.log(`${slug} -> ${url.slice(0, 60)}... : HTTP ${res.status}`);
        if (res.ok) break;
      } catch (e) {
        console.log(`${slug} -> Error ${e.message}`);
      }
    }
  }
}

testUrls();
