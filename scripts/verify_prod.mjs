async function verifyProduction() {
  const urls = [
    'https://zitromarket.com',
    'https://zitromarket.com/services',
    'https://zitromarket.com/search'
  ];

  for (const url of urls) {
    try {
      const res = await fetch(url);
      console.log(`URL: ${url} -> Status: ${res.status}`);
      const text = await res.text();
      console.log(`Length: ${text.length} bytes, Contains "Zitro": ${text.includes('Zitro')}`);
    } catch (err) {
      console.error(`Failed ${url}:`, err.message);
    }
  }
}

verifyProduction();
