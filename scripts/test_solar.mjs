async function testSolarUrls() {
  const candidates = [
    'https://images.unsplash.com/photo-1548611716-ad782559b150?auto=format&fit=crop&w=1024&h=1024&q=85',
    'https://images.unsplash.com/photo-1559302504-64aae6ca6b6d?auto=format&fit=crop&w=1024&h=1024&q=85',
    'https://images.unsplash.com/photo-1613665813446-82a78c468a1d?auto=format&fit=crop&w=1024&h=1024&q=85',
    'https://images.unsplash.com/photo-1497435334941-8c899ee9e8e9?auto=format&fit=crop&w=1024&h=1024&q=85',
    'https://images.unsplash.com/photo-1508873696983-2df5293cb325?auto=format&fit=crop&w=1024&h=1024&q=85'
  ];

  for (const u of candidates) {
    try {
      const res = await fetch(u, { method: 'HEAD' });
      console.log(`${u.slice(0, 50)}... : HTTP ${res.status}`);
      if (res.ok) {
        console.log('FOUND WORKING SOLAR URL:', u);
        break;
      }
    } catch (e) {
      console.log('Error', e.message);
    }
  }
}

testSolarUrls();
