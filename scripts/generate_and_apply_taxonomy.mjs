import fs from 'node:fs';

const projectRef = 'rfpctudoprcavdgovqyf';
const envContent = fs.readFileSync('.env', 'utf-8');
const match = envContent.match(/superbase_access_token=["']?([^"'\r\n]+)/);
const token = match ? match[1] : null;

if (!token) {
  console.error('No token found');
  process.exit(1);
}

// 1. Niches Definition
const niches = [
  { slug: 'building-materials', name: 'Building Materials', mode: 'product', desc: 'Construction finishing, structural supplies and building hardware', sort: 1 },
  { slug: 'fashion', name: 'Fashion & Apparel', mode: 'product', desc: 'African and international ready-to-wear, fabrics, footwear and luxury accessories', sort: 2 },
  { slug: 'electronics', name: 'Electronics & Gadgets', mode: 'product', desc: 'Smartphones, computing, home entertainment and consumer electronics', sort: 3 },
  { slug: 'furniture-home', name: 'Furniture & Home Decor', mode: 'product', desc: 'Living, bedroom, office furniture, lighting and interior accents', sort: 4 },
  { slug: 'automotive', name: 'Automotive & Vehicles', mode: 'product', desc: 'Tokunbo and new vehicles, commercial trucks, spare parts and fluids', sort: 5 },
  { slug: 'agriculture', name: 'Agriculture & Agro-Allied', mode: 'product', desc: 'Farm machinery, irrigation, animal feed and agricultural inputs', sort: 6 },
  { slug: 'industrial-power', name: 'Industrial Equipment & Power', mode: 'product', desc: 'Generators, solar systems, industrial machinery and safety gear', sort: 7 },
  { slug: 'food-groceries', name: 'Food & Groceries', mode: 'product', desc: 'Packaged groceries, rice, grains, bulk food staples and seasonings', sort: 8 },
  { slug: 'health-beauty', name: 'Health & Beauty', mode: 'product', desc: 'Skincare, Arabian fragrances, makeup, hair and personal wellness', sort: 9 },
  { slug: 'construction-finishing', name: 'Construction & Finishing Services', mode: 'service', desc: 'Master artisans, installations, structural works and building maintenance', sort: 10 },
  { slug: 'interior-design', name: 'Interior Design & Renovation', mode: 'service', desc: 'Space planning, interior styling, custom fit-outs and residential finishing', sort: 11 },
  { slug: 'professional-creative-services', name: 'Professional & Creative Services', mode: 'service', desc: 'Tailoring, event planning, logistics, automotive diagnostics and technical consulting', sort: 12 },
];

// 2. Categories Definition (34 product + 20 service)
const categories = [
  // Product: Building Materials
  { niche: 'building-materials', slug: 'tiles', name: 'Tiles & Slabs', sort: 1 },
  { niche: 'building-materials', slug: 'doors', name: 'Doors & Entryways', sort: 2 },
  { niche: 'building-materials', slug: 'sanitary-ware', name: 'Sanitary Ware & Bathrooms', sort: 3 },
  { niche: 'building-materials', slug: 'paints', name: 'Paints & Wall Coatings', sort: 4 },
  { niche: 'building-materials', slug: 'cement', name: 'Cement & Concrete Products', sort: 5 },
  { niche: 'building-materials', slug: 'windows', name: 'Windows & Glazing', sort: 6 },
  { niche: 'building-materials', slug: 'roofing-materials', name: 'Roofing Materials', sort: 7 },
  { niche: 'building-materials', slug: 'steel-iron-reinforcement', name: 'Steel, Iron & Reinforcement', sort: 8 },
  { niche: 'building-materials', slug: 'plumbing-pipes-fittings', name: 'Plumbing Pipes & Fittings', sort: 9 },
  { niche: 'building-materials', slug: 'electrical-cables-fittings', name: 'Electrical Cables & Distribution', sort: 10 },
  { niche: 'building-materials', slug: 'stainless-steel', name: 'Stainless Steel & Hardware', sort: 11 },

  // Product: Fashion
  { niche: 'fashion', slug: 'clothing', name: 'Men & Women Native Wear', sort: 12 },
  { niche: 'fashion', slug: 'mens-clothing', name: 'Men\'s Formal & Native Attire', sort: 13 },
  { niche: 'fashion', slug: 'womens-clothing', name: 'Women\'s Dresses & RTW', sort: 14 },
  { niche: 'fashion', slug: 'fabrics', name: 'Textiles, Ankara & Lace', sort: 15 },
  { niche: 'fashion', slug: 'shoes', name: 'Shoes & Footwear', sort: 16 },
  { niche: 'fashion', slug: 'bags-leather-goods', name: 'Bags, Luggage & Leather', sort: 17 },
  { niche: 'fashion', slug: 'jewelry-watches', name: 'Jewelry & Luxury Watches', sort: 18 },

  // Product: Electronics
  { niche: 'electronics', slug: 'phones', name: 'Smartphones & Tablets', sort: 19 },
  { niche: 'electronics', slug: 'home-appliances', name: 'Home & Kitchen Appliances', sort: 20 },
  { niche: 'electronics', slug: 'computers-laptops', name: 'Computers & Laptops', sort: 21 },
  { niche: 'electronics', slug: 'tvs-home-audio', name: 'TVs & Home Audio', sort: 22 },
  { niche: 'electronics', slug: 'video-gaming', name: 'Video Gaming & Consoles', sort: 23 },
  { niche: 'electronics', slug: 'phone-accessories', name: 'Phone Cases & Power Accessories', sort: 24 },
  { niche: 'electronics', slug: 'computer-accessories', name: 'Computer Peripherals & Networking', sort: 25 },

  // Product: Furniture & Home
  { niche: 'furniture-home', slug: 'living-room-furniture', name: 'Living Room Furniture', sort: 26 },
  { niche: 'furniture-home', slug: 'bedroom-furniture', name: 'Bedroom Furniture & Mattresses', sort: 27 },
  { niche: 'furniture-home', slug: 'office-furniture', name: 'Office & Commercial Furniture', sort: 28 },
  { niche: 'furniture-home', slug: 'home-lighting', name: 'Home Lighting & Fixtures', sort: 29 },

  // Product: Automotive
  { niche: 'automotive', slug: 'cars-vehicles', name: 'Cars, SUVs & Commercial Vehicles', sort: 30 },
  { niche: 'automotive', slug: 'auto-parts-spares', name: 'Auto Spare Parts & Fluids', sort: 31 },

  // Product: Agriculture
  { niche: 'agriculture', slug: 'farm-machinery-tools', name: 'Farm Machinery & Implements', sort: 32 },
  { niche: 'agriculture', slug: 'agro-inputs-feeds', name: 'Agro Inputs, Seeds & Feeds', sort: 33 },

  // Product: Industrial & Power
  { niche: 'industrial-power', slug: 'generators-solar-power', name: 'Generators, Solar & Inverters', sort: 34 },
  { niche: 'industrial-power', slug: 'safety-ppe', name: 'Industrial Safety Gear & PPE', sort: 35 },

  // Product: Food & Health
  { niche: 'food-groceries', slug: 'packaged-groceries', name: 'Packaged Groceries & Grains', sort: 36 },
  { niche: 'health-beauty', slug: 'skincare-cosmetics', name: 'Skincare, Fragrances & Cosmetics', sort: 37 },

  // Service: Construction & Finishing (12 services)
  { niche: 'construction-finishing', slug: 'tiling-services', name: 'Tiling Services', sort: 101 },
  { niche: 'construction-finishing', slug: 'painting-services', name: 'Painting & Wall Finishes', sort: 102 },
  { niche: 'construction-finishing', slug: 'pop-ceilings', name: 'POP & Suspended Ceilings', sort: 103 },
  { niche: 'construction-finishing', slug: 'electrical-services', name: 'Electrical Installation & Repair', sort: 104 },
  { niche: 'construction-finishing', slug: 'plumbing-services', name: 'Plumbing & Pipefitting', sort: 105 },
  { niche: 'construction-finishing', slug: 'carpentry-woodwork', name: 'Carpentry & Woodwork', sort: 106 },
  { niche: 'construction-finishing', slug: 'welding-metal-fabrication', name: 'Welding & Metal Fabrication', sort: 107 },
  { niche: 'construction-finishing', slug: 'solar-inverter-services', name: 'Solar & Inverter Installation', sort: 108 },
  { niche: 'construction-finishing', slug: 'borehole-water-treatment', name: 'Borehole Drilling & Water Treatment', sort: 109 },
  { niche: 'construction-finishing', slug: 'cctv-security-services', name: 'CCTV & Security Systems', sort: 110 },
  { niche: 'construction-finishing', slug: 'ac-refrigeration-services', name: 'AC & Refrigeration Services', sort: 111 },
  { niche: 'construction-finishing', slug: 'generator-repair-services', name: 'Generator Repair & Servicing', sort: 112 },

  // Service: Interior Design (1 service)
  { niche: 'interior-design', slug: 'residential-interiors', name: 'Residential & Commercial Interiors', sort: 113 },

  // Service: Professional & Creative (7 services)
  { niche: 'professional-creative-services', slug: 'tailoring-fashion-services', name: 'Bespoke Tailoring & Fashion Design', sort: 114 },
  { niche: 'professional-creative-services', slug: 'event-planning-catering', name: 'Event Planning & Catering', sort: 115 },
  { niche: 'professional-creative-services', slug: 'auto-mechanic-diagnostics', name: 'Auto Mechanic & Diagnostics', sort: 116 },
  { niche: 'professional-creative-services', slug: 'cleaning-fumigation-services', name: 'Cleaning, Janitorial & Fumigation', sort: 117 },
  { niche: 'professional-creative-services', slug: 'makeup-beauty-services', name: 'Makeup, Beauty & Hairstyling', sort: 118 },
  { niche: 'professional-creative-services', slug: 'logistics-dispatch-services', name: 'Logistics, Freight & Dispatch', sort: 119 },
  { niche: 'professional-creative-services', slug: 'architectural-structural-design', name: 'Architectural & Structural Design', sort: 120 },
];

// 3. Subcategories Definition
const subcategories = [
  // Tiles
  { cat: 'tiles', slug: 'floor-tiles', name: 'Floor Tiles', sort: 1 },
  { cat: 'tiles', slug: 'wall-tiles', name: 'Wall Tiles', sort: 2 },
  { cat: 'tiles', slug: 'outdoor-tiles', name: 'Exterior & Pavers', sort: 3 },
  { cat: 'tiles', slug: 'porcelain-slabs', name: 'Porcelain Slabs', sort: 4 },
  { cat: 'tiles', slug: 'mosaics-borders', name: 'Mosaic & Borders', sort: 5 },
  { cat: 'tiles', slug: 'step-riser-tiles', name: 'Step & Riser Tiles', sort: 6 },

  // Doors
  { cat: 'doors', slug: 'security-doors', name: 'Armored Security Doors', sort: 1 },
  { cat: 'doors', slug: 'pivot-doors', name: 'Modern Pivot Doors', sort: 2 },
  { cat: 'doors', slug: 'interior-doors', name: 'Flush Interior Doors', sort: 3 },
  { cat: 'doors', slug: 'wooden-doors', name: 'Solid Hardwood Doors', sort: 4 },
  { cat: 'doors', slug: 'wpc-glass-doors', name: 'Waterproof WPC & Glass Doors', sort: 5 },

  // Sanitary Ware
  { cat: 'sanitary-ware', slug: 'toilets', name: 'Toilets & Smart Closets', sort: 1 },
  { cat: 'sanitary-ware', slug: 'basins', name: 'Wash Basins & Vanities', sort: 2 },
  { cat: 'sanitary-ware', slug: 'showers', name: 'Rain Showers & Mixers', sort: 3 },
  { cat: 'sanitary-ware', slug: 'kitchen-sink', name: 'Kitchen Sinks & Faucets', sort: 4 },
  { cat: 'sanitary-ware', slug: 'bathtubs-jacuzzis', name: 'Bathtubs & Jacuzzis', sort: 5 },
  { cat: 'sanitary-ware', slug: 'bathroom-accessories', name: 'Bathroom Accessories Sets', sort: 6 },

  // Paints
  { cat: 'paints', slug: 'emulsion', name: 'Interior Emulsion & Silk', sort: 1 },
  { cat: 'paints', slug: 'exterior-weatherguard', name: 'Exterior Weatherguard', sort: 2 },
  { cat: 'paints', slug: 'textured', name: 'Textured & Stucco Plaster', sort: 3 },
  { cat: 'paints', slug: 'gloss', name: 'High-Gloss Enamel', sort: 4 },
  { cat: 'paints', slug: 'primers-sealers', name: 'Primers & Undercoats', sort: 5 },
  { cat: 'paints', slug: 'floor-epoxy', name: 'Floor Epoxy & Industrial Coatings', sort: 6 },

  // Cement
  { cat: 'cement', slug: 'portland', name: 'Portland Grey Cement', sort: 1 },
  { cat: 'cement', slug: 'tile-adhesives-grouts', name: 'Tile Adhesives & Grouts', sort: 2 },
  { cat: 'cement', slug: 'white-cement-pop', name: 'White Cement & POP Plaster', sort: 3 },
  { cat: 'cement', slug: 'waterproofing-mortars', name: 'Waterproofing Mortars', sort: 4 },

  // Windows
  { cat: 'windows', slug: 'aluminium-windows', name: 'Sliding Aluminium Windows', sort: 1 },
  { cat: 'windows', slug: 'casement-windows', name: 'Casement & Projected Windows', sort: 2 },
  { cat: 'windows', slug: 'glazing-glass', name: 'Acoustic & Tinted Glass', sort: 3 },
  { cat: 'windows', slug: 'louvres-grilles', name: 'Louvres & Security Grilles', sort: 4 },

  // Roofing
  { cat: 'roofing-materials', slug: 'stone-coated-metrotiles', name: 'Stone-Coated Metrotiles', sort: 1 },
  { cat: 'roofing-materials', slug: 'aluminium-longspan', name: 'Aluminium Longspan Sheets', sort: 2 },
  { cat: 'roofing-materials', slug: 'step-tile-sheets', name: 'Step-Tile Corrugated Sheets', sort: 3 },
  { cat: 'roofing-materials', slug: 'roofing-felt-waterproofing', name: 'Roofing Felt & Bitumen Membrane', sort: 4 },

  // Steel
  { cat: 'steel-iron-reinforcement', slug: 'tmt-deformed-rebars', name: 'TMT Deformed Rebars', sort: 1 },
  { cat: 'steel-iron-reinforcement', slug: 'structural-beams', name: 'Structural H & I Beams', sort: 2 },
  { cat: 'steel-iron-reinforcement', slug: 'brc-mesh-binding-wire', name: 'BRC Mesh & Binding Wire', sort: 3 },
  { cat: 'steel-iron-reinforcement', slug: 'hollow-pipes-tubes', name: 'Hollow Steel Pipes & Tubes', sort: 4 },

  // Plumbing
  { cat: 'plumbing-pipes-fittings', slug: 'ppr-pipes', name: 'PPR Hot & Cold Pipes', sort: 1 },
  { cat: 'plumbing-pipes-fittings', slug: 'pvc-drainage-pipes', name: 'PVC Drainage & Waste Pipes', sort: 2 },
  { cat: 'plumbing-pipes-fittings', slug: 'cpvc-supply-pipes', name: 'CPVC Water Supply Pipes', sort: 3 },
  { cat: 'plumbing-pipes-fittings', slug: 'brass-valves-couplings', name: 'Brass Valves & Couplings', sort: 4 },

  // Electrical
  { cat: 'electrical-cables-fittings', slug: 'copper-conduit-cables', name: 'Pure Copper Conduit Cables', sort: 1 },
  { cat: 'electrical-cables-fittings', slug: 'armored-cables', name: 'Armored Underground Cables', sort: 2 },
  { cat: 'electrical-cables-fittings', slug: 'distribution-boards-mcbs', name: 'Distribution Boards & Breakers', sort: 3 },
  { cat: 'electrical-cables-fittings', slug: 'switches-sockets', name: 'Designer Switches & Sockets', sort: 4 },

  // Stainless Steel
  { cat: 'stainless-steel', slug: 'rails', name: 'Handrails & Balustrades', sort: 1 },
  { cat: 'stainless-steel', slug: 'pipes', name: 'Stainless Pipes & Tubes', sort: 2 },
  { cat: 'stainless-steel', slug: 'sheets', name: 'Stainless Sheets & Plates', sort: 3 },

  // Men's Clothing
  { cat: 'mens-clothing', slug: 'kaftans-agbada', name: 'Kaftans & Agbada Native Sets', sort: 1 },
  { cat: 'mens-clothing', slug: 'mens-suits', name: 'Corporate Suits & Blazers', sort: 2 },
  { cat: 'mens-clothing', slug: 'shirts-polos', name: 'Casual Shirts & Polos', sort: 3 },
  { cat: 'mens-clothing', slug: 'trousers-jeans', name: 'Chinos, Trousers & Jeans', sort: 4 },

  // Women's Clothing
  { cat: 'womens-clothing', slug: 'ankara-dresses', name: 'Ready-to-Wear Ankara Dresses', sort: 1 },
  { cat: 'womens-clothing', slug: 'corporate-women', name: 'Corporate Blouses & Skirts', sort: 2 },
  { cat: 'womens-clothing', slug: 'evening-gowns', name: 'Evening & Reception Gowns', sort: 3 },
  { cat: 'womens-clothing', slug: 'loungewear-coords', name: 'Loungewear & Co-ord Sets', sort: 4 },

  // Fabrics
  { cat: 'fabrics', slug: 'ankara-prints', name: 'Cotton Ankara Prints', sort: 1 },
  { cat: 'fabrics', slug: 'swiss-voile-laces', name: 'Swiss Voile & Cord Laces', sort: 2 },
  { cat: 'fabrics', slug: 'george-textiles', name: 'George & Indian Silks', sort: 3 },
  { cat: 'fabrics', slug: 'cashmere-suiting', name: 'Cashmere & Wool Suiting', sort: 4 },

  // Shoes
  { cat: 'shoes', slug: 'mens-formal-shoes', name: 'Men\'s Handcrafted Loafers & Oxfords', sort: 1 },
  { cat: 'shoes', slug: 'womens-heels-sandals', name: 'Women\'s Heels & Sandals', sort: 2 },
  { cat: 'shoes', slug: 'sneakers-casual-shoes', name: 'Sneakers & Casual Shoes', sort: 3 },
  { cat: 'shoes', slug: 'traditional-leather-slippers', name: 'Traditional Leather Slippers', sort: 4 },

  // Bags
  { cat: 'bags-leather-goods', slug: 'womens-handbags', name: 'Women\'s Handbags & Totes', sort: 1 },
  { cat: 'bags-leather-goods', slug: 'travel-luggage', name: 'Luggage & Travel Trolleys', sort: 2 },
  { cat: 'bags-leather-goods', slug: 'mens-briefcases-wallets', name: 'Men\'s Briefcases & Wallets', sort: 3 },

  // Jewelry
  { cat: 'jewelry-watches', slug: 'luxury-watches', name: 'Luxury Chronographs & Watches', sort: 1 },
  { cat: 'jewelry-watches', slug: 'gold-diamond-jewelry', name: 'Gold & Diamond Fine Jewelry', sort: 2 },
  { cat: 'jewelry-watches', slug: 'traditional-coral-beads', name: 'Traditional Coral Beads', sort: 3 },

  // Phones
  { cat: 'phones', slug: 'flagship-smartphones', name: 'Flagship Smartphones', sort: 1 },
  { cat: 'phones', slug: 'mid-range-budget-smartphones', name: 'Mid-Range Smartphones', sort: 2 },
  { cat: 'phones', slug: 'ipads-tablets', name: 'Tablets & iPads', sort: 3 },
  { cat: 'phones', slug: 'smartwatches-fitness', name: 'Smartwatches & Trackers', sort: 4 },

  // Appliances
  { cat: 'home-appliances', slug: 'refrigerators-freezers', name: 'Refrigerators & Chest Freezers', sort: 1 },
  { cat: 'home-appliances', slug: 'air-conditioners', name: 'Air Conditioners & Inverters', sort: 2 },
  { cat: 'home-appliances', slug: 'washing-machines', name: 'Washing Machines & Dryers', sort: 3 },
  { cat: 'home-appliances', slug: 'kitchen-cookers-ovens', name: 'Gas Cookers & Built-in Ovens', sort: 4 },

  // Computers
  { cat: 'computers-laptops', slug: 'business-laptops', name: 'Business & Ultrabooks', sort: 1 },
  { cat: 'computers-laptops', slug: 'gaming-laptops', name: 'Gaming Laptops & Workstations', sort: 2 },
  { cat: 'computers-laptops', slug: 'desktop-workstations', name: 'All-in-One & Desktop PCs', sort: 3 },

  // TVs
  { cat: 'tvs-home-audio', slug: 'smart-4k-oled-tvs', name: '4K Ultra HD & OLED Smart TVs', sort: 1 },
  { cat: 'tvs-home-audio', slug: 'home-theater-soundbars', name: 'Soundbars & Surround Systems', sort: 2 },

  // Gaming
  { cat: 'video-gaming', slug: 'playstation-consoles-games', name: 'PlayStation Consoles & Titles', sort: 1 },
  { cat: 'video-gaming', slug: 'xbox-consoles-games', name: 'Xbox Consoles & Titles', sort: 2 },

  // Phone accessories
  { cat: 'phone-accessories', slug: 'fast-chargers-cables', name: 'Fast Chargers & Heavy Cables', sort: 1 },
  { cat: 'phone-accessories', slug: 'heavy-power-banks', name: 'High-Capacity Power Banks', sort: 2 },
  { cat: 'phone-accessories', slug: 'airpods-earbuds', name: 'Wireless Earbuds & Headsets', sort: 3 },

  // Computer accessories
  { cat: 'computer-accessories', slug: 'monitors-displays', name: 'Monitors & Displays', sort: 1 },
  { cat: 'computer-accessories', slug: 'external-storage-ssds', name: 'External SSDs & Hard Drives', sort: 2 },
  { cat: 'computer-accessories', slug: 'networking-routers-switches', name: 'Wi-Fi Routers & 5G Modems', sort: 3 },

  // Furniture
  { cat: 'living-room-furniture', slug: 'luxury-sofa-sets', name: 'Luxury Sofa Sets & Sectionals', sort: 1 },
  { cat: 'living-room-furniture', slug: 'tv-media-consoles', name: 'TV Consoles & Media Walls', sort: 2 },
  { cat: 'living-room-furniture', slug: 'center-coffee-tables', name: 'Center & Coffee Tables', sort: 3 },

  { cat: 'bedroom-furniture', slug: 'orthopaedic-mattresses', name: 'Orthopaedic Mattresses', sort: 1 },
  { cat: 'bedroom-furniture', slug: 'luxury-royal-beds', name: 'Royal & Upholstered Beds', sort: 2 },
  { cat: 'bedroom-furniture', slug: 'wardrobes-closets', name: 'Fitted Wardrobes & Closets', sort: 3 },

  { cat: 'office-furniture', slug: 'ergonomic-executive-chairs', name: 'Ergonomic Executive Chairs', sort: 1 },
  { cat: 'office-furniture', slug: 'executive-office-desks', name: 'Executive Desks & Workstations', sort: 2 },

  { cat: 'home-lighting', slug: 'crystal-chandeliers', name: 'Crystal Chandeliers', sort: 1 },
  { cat: 'home-lighting', slug: 'led-cove-downlights', name: 'LED Cove Lights & Downlights', sort: 2 },
  { cat: 'home-lighting', slug: 'solar-floodlights', name: 'Solar Street & Flood Lights', sort: 3 },

  // Automotive
  { cat: 'cars-vehicles', slug: 'suvs-crossovers', name: 'SUVs & Crossovers', sort: 1 },
  { cat: 'cars-vehicles', slug: 'sedans-hatchbacks', name: 'Sedans & Hatchbacks', sort: 2 },
  { cat: 'cars-vehicles', slug: 'commercial-trucks-buses', name: 'Commercial Buses & Heavy Trucks', sort: 3 },

  { cat: 'auto-parts-spares', slug: 'engine-transmission-parts', name: 'Engine & Gearbox Parts', sort: 1 },
  { cat: 'auto-parts-spares', slug: 'brake-pads-suspension', name: 'Brake Pads & Suspension Struts', sort: 2 },
  { cat: 'auto-parts-spares', slug: 'car-batteries-fluids', name: 'Batteries, Engine Oils & Fluids', sort: 3 },

  // Agriculture
  { cat: 'farm-machinery-tools', slug: 'tractors-cultivators', name: 'Tractors & Tillage Implements', sort: 1 },
  { cat: 'farm-machinery-tools', slug: 'irrigation-solar-pumps', name: 'Solar Irrigation Water Pumps', sort: 2 },
  { cat: 'agro-inputs-feeds', slug: 'hybrid-crop-seeds', name: 'Hybrid Seeds & Seedlings', sort: 1 },
  { cat: 'agro-inputs-feeds', slug: 'livestock-poultry-feed', name: 'Livestock & Poultry Feed', sort: 2 },

  // Industrial & Power
  { cat: 'generators-solar-power', slug: 'heavy-diesel-generators', name: 'Heavy Diesel Generators', sort: 1 },
  { cat: 'generators-solar-power', slug: 'pure-sine-inverters', name: 'Pure Sine Wave Inverters', sort: 2 },
  { cat: 'generators-solar-power', slug: 'lithium-lifepo4-batteries', name: 'Lithium LiFePO4 Batteries', sort: 3 },
  { cat: 'generators-solar-power', slug: 'monocrystalline-solar-panels', name: 'Monocrystalline Solar Panels', sort: 4 },

  { cat: 'safety-ppe', slug: 'steel-toe-safety-boots', name: 'Steel-Toe Safety Boots', sort: 1 },
  { cat: 'safety-ppe', slug: 'helmets-vests-harnesses', name: 'Helmets, Hi-Vis Vests & Harnesses', sort: 2 },

  // Food & Health
  { cat: 'packaged-groceries', slug: 'parboiled-rice-grains', name: 'Parboiled Rice & Grains', sort: 1 },
  { cat: 'packaged-groceries', slug: 'cooking-vegetable-oils', name: 'Pure Vegetable & Olive Oils', sort: 2 },

  { cat: 'skincare-cosmetics', slug: 'dermatological-skincare', name: 'Dermatological Skincare & Serums', sort: 1 },
  { cat: 'skincare-cosmetics', slug: 'arabian-perfumes-oud', name: 'Arabian Perfumes & Oud Oils', sort: 2 },

  // Services: Construction
  { cat: 'tiling-services', slug: 'floor-wall-tiling', name: 'Floor & Wall Tiling Installation', sort: 1 },
  { cat: 'tiling-services', slug: 'marble-granite-laying', name: 'Marble & Granite Slab Laying', sort: 2 },
  { cat: 'tiling-services', slug: 'pool-outdoor-tiling', name: 'Swimming Pool & Exterior Tiling', sort: 3 },

  { cat: 'painting-services', slug: 'interior-painting', name: 'Interior Silk & Matte Painting', sort: 1 },
  { cat: 'painting-services', slug: 'exterior-weatherproofing', name: 'Exterior Facade Weatherproofing', sort: 2 },
  { cat: 'painting-services', slug: 'stucco-decorative-paint', name: 'Stucco, Marble & Screeding Finishes', sort: 3 },

  { cat: 'pop-ceilings', slug: 'suspended-pop-ceilings', name: 'Suspended POP Ceiling Design', sort: 1 },
  { cat: 'pop-ceilings', slug: 'led-cove-ceilings', name: 'LED Cove Lighting Ceilings', sort: 2 },

  { cat: 'electrical-services', slug: 'residential-commercial-wiring', name: 'Residential & Commercial Wiring', sort: 1 },
  { cat: 'electrical-services', slug: 'panel-breaker-upgrades', name: 'Distribution Panel Upgrades', sort: 2 },

  { cat: 'plumbing-services', slug: 'water-supply-piping', name: 'PPR Hot & Cold Supply Piping', sort: 1 },
  { cat: 'plumbing-services', slug: 'sanitary-fixture-fitting', name: 'Water Closet & Fixture Fitting', sort: 2 },

  { cat: 'carpentry-woodwork', slug: 'kitchen-cabinet-fabrication', name: 'Modular Kitchen Cabinets', sort: 1 },
  { cat: 'carpentry-woodwork', slug: 'fitted-wardrobes', name: 'Fitted Master Wardrobes', sort: 2 },

  { cat: 'welding-metal-fabrication', slug: 'security-gates-railings', name: 'Security Gates & Balustrades', sort: 1 },
  { cat: 'welding-metal-fabrication', slug: 'structural-steel-trusses', name: 'Structural Trusses & Carports', sort: 2 },

  { cat: 'solar-inverter-services', slug: 'solar-rooftop-installation', name: 'Turnkey Rooftop Solar Installation', sort: 1 },
  { cat: 'solar-inverter-services', slug: 'inverter-battery-maintenance', name: 'Inverter & Battery Servicing', sort: 2 },

  { cat: 'borehole-water-treatment', slug: 'borehole-drilling', name: 'Commercial & Domestic Drilling', sort: 1 },
  { cat: 'borehole-water-treatment', slug: 'submersible-pump-treatment', name: 'Submersible Pumps & Filtration', sort: 2 },

  { cat: 'cctv-security-services', slug: 'ip-cctv-surveillance', name: 'IP CCTV & Remote Surveillance', sort: 1 },
  { cat: 'cctv-security-services', slug: 'electric-fence-intercom', name: 'Electric Fencing & Video Intercoms', sort: 2 },

  { cat: 'ac-refrigeration-services', slug: 'split-ac-installation', name: 'Split AC Installation & Piping', sort: 1 },
  { cat: 'ac-refrigeration-services', slug: 'ac-gas-leak-maintenance', name: 'Gas Recharging & Chiller Repair', sort: 2 },

  { cat: 'generator-repair-services', slug: 'diesel-generator-servicing', name: 'Heavy Diesel Routine Maintenance', sort: 1 },
  { cat: 'generator-repair-services', slug: 'ats-panel-automation', name: 'Automatic Transfer Switch (ATS) Setup', sort: 2 },

  // Services: Interior
  { cat: 'residential-interiors', slug: 'turnkey-interior-styling', name: 'Turnkey Residential Interior Styling', sort: 1 },
  { cat: 'residential-interiors', slug: 'commercial-office-fitout', name: 'Commercial Office Space Fitout', sort: 2 },

  // Services: Professional & Creative
  { cat: 'tailoring-fashion-services', slug: 'bespoke-agbada-senator', name: 'Bespoke Senator & Agbada Tailoring', sort: 1 },
  { cat: 'tailoring-fashion-services', slug: 'bridal-evening-wear', name: 'Bridal Gowns & Reception Tailoring', sort: 2 },

  { cat: 'event-planning-catering', slug: 'full-wedding-planning', name: 'Full-Service Wedding Coordination', sort: 1 },
  { cat: 'event-planning-catering', slug: 'party-event-catering', name: 'Corporate & Party Catering', sort: 2 },

  { cat: 'auto-mechanic-diagnostics', slug: 'computerized-auto-diagnostics', name: 'Computerized Engine Diagnostics', sort: 1 },
  { cat: 'auto-mechanic-diagnostics', slug: 'engine-gearbox-overhaul', name: 'Engine & Gearbox Complete Overhaul', sort: 2 },

  { cat: 'cleaning-fumigation-services', slug: 'post-construction-cleaning', name: 'Post-Construction Deep Cleaning', sort: 1 },
  { cat: 'cleaning-fumigation-services', slug: 'pest-control-fumigation', name: 'Pest Extermination & Fumigation', sort: 2 },

  { cat: 'makeup-beauty-services', slug: 'bridal-event-makeup', name: 'Bridal & Studio Glam Makeup', sort: 1 },
  { cat: 'makeup-beauty-services', slug: 'traditional-gele-styling', name: 'Traditional Gele & Hair Styling', sort: 2 },

  { cat: 'logistics-dispatch-services', slug: 'intracity-express-dispatch', name: 'Intra-City Express Dispatch Delivery', sort: 1 },
  { cat: 'logistics-dispatch-services', slug: 'interstate-freight-haulage', name: 'Inter-State Heavy Freight Haulage', sort: 2 },

  { cat: 'architectural-structural-design', slug: '3d-architectural-plans', name: '3D Architectural Plans & Visuals', sort: 1 },
  { cat: 'architectural-structural-design', slug: 'structural-engineering-drawings', name: 'Structural & MEP Drawings', sort: 2 },
];

// 4. Genuine Reusable Catalogue Families (Collections / series, NEVER dimensions!)
const families = [
  { cat: 'tiles', slug: 'royal-carrara-collection', name: 'Royal Carrara Marble Collection', sort: 1 },
  { cat: 'tiles', slug: 'spanish-travertine-line', name: 'Spanish Travertine Series', sort: 2 },
  { cat: 'tiles', slug: 'monolithic-porcelain-slabs', name: 'Monolithic Slabs Architecture Series', sort: 3 },
  { cat: 'doors', slug: 'turkish-fortress-armored', name: 'Turkish Fortress Armored Series', sort: 1 },
  { cat: 'doors', slug: 'architectural-pivot-suite', name: 'Architectural Minimalist Pivot Line', sort: 2 },
  { cat: 'sanitary-ware', slug: 'executive-matte-black', name: 'Executive Matte Black Bath Suite', sort: 1 },
  { cat: 'sanitary-ware', slug: 'champagne-gold-luxury', name: 'Champagne Gold Waterfall Line', sort: 2 },
  { cat: 'paints', slug: 'royal-velvet-silk-collection', name: 'Royal Velvet Silk Series', sort: 1 },
  { cat: 'paints', slug: 'armorshield-weatherguard-facade', name: 'ArmorShield Weatherguard Facade Line', sort: 2 },
  { cat: 'mens-clothing', slug: 'senator-monarch-collection', name: 'Monarch Bespoke Senator Line', sort: 1 },
  { cat: 'fabrics', slug: 'vlisco-heritage-wax', name: 'Vlisco Heritage Wax Line', sort: 1 },
  { cat: 'shoes', slug: 'handcrafted-oxford-heritage', name: 'Handcrafted Heritage Footwear Line', sort: 1 },
  { cat: 'phones', slug: 'iphone-flagship-line', name: 'Apple iPhone Flagship Ecosystem', sort: 1 },
  { cat: 'phones', slug: 'galaxy-ultra-line', name: 'Samsung Galaxy Ultra Series', sort: 2 },
];

// 5. Attribute Definitions (Product & Service)
const attributes = [
  // Tiles
  { cat: 'tiles', key: 'tile_size', label: 'Tile Dimensions', type: 'select', opts: ['30 x 30 cm', '40 x 40 cm', '30 x 60 cm', '60 x 60 cm', '60 x 120 cm', '80 x 80 cm', '120 x 240 cm'], req: true, filt: true, sort: 1 },
  { cat: 'tiles', key: 'tile_material', label: 'Material', type: 'select', opts: ['Glazed Porcelain', 'Full Body Porcelain', 'Ceramic', 'Granite Slabs', 'Natural Marble', 'Vitrified Pavers'], req: true, filt: true, sort: 2 },
  { cat: 'tiles', key: 'surface_finish', label: 'Surface Finish', type: 'select', opts: ['Polished High Gloss', 'Honed Matte', 'Sugar Lappato', 'Textured Anti-Slip (R11)', 'Satin Silk'], req: false, filt: true, sort: 3 },
  { cat: 'tiles', key: 'thickness_mm', label: 'Thickness', type: 'measurement', unit: 'mm', req: false, filt: true, sort: 4 },
  { cat: 'tiles', key: 'pieces_per_box', label: 'Pieces Per Box', type: 'number', req: false, filt: true, sort: 5 },
  { cat: 'tiles', key: 'edge_type', label: 'Edge Type', type: 'select', opts: ['Rectified (Laser Cut)', 'Pressed / Cushion Edge'], req: false, filt: false, sort: 6 },

  // Doors
  { cat: 'doors', key: 'door_width', label: 'Door Width', type: 'select', opts: ['3 ft (900mm)', '3.5 ft (1050mm)', '4 ft (1200mm)', '4.5 ft (1350mm)', '5 ft Double Leaf (1500mm)'], req: true, filt: true, sort: 1 },
  { cat: 'doors', key: 'core_material', label: 'Core Material', type: 'select', opts: ['Armored Galvanized Steel', 'Solid Teak Wood', 'Hardwood Core', 'WPC Composite', 'Engineered Honeycomb'], req: true, filt: true, sort: 2 },
  { cat: 'doors', key: 'locking_system', label: 'Security Lock System', type: 'select', opts: ['Single Lock (4 points)', 'Multi-Point Security (12-16 points)', 'Smart Biometric Digital Lock'], req: false, filt: true, sort: 3 },
  { cat: 'doors', key: 'opening_direction', label: 'Opening Direction', type: 'select', opts: ['Left Inward', 'Right Inward', 'Left Outward', 'Right Outward'], req: false, filt: false, sort: 4 },

  // Sanitary Ware
  { cat: 'sanitary-ware', key: 'mounting_type', label: 'Mounting Style', type: 'select', opts: ['Wall-Hung (Concealed Cistern)', 'Floor-Mounted Close-Coupled', 'Countertop Vessel', 'Under-Mount'], req: false, filt: true, sort: 1 },
  { cat: 'sanitary-ware', key: 'flush_mechanism', label: 'Flush Mechanism', type: 'select', opts: ['Tornado Dual Flush (3L/6L)', 'Siphonic Jet Flush', 'Touchless Sensor Automatic'], req: false, filt: true, sort: 2 },
  { cat: 'sanitary-ware', key: 'fixture_finish', label: 'Color / Finish', type: 'select', opts: ['Alpine White Ceramic', 'Matte Black', 'Brushed Gold', 'Gunmetal Grey', 'Polished Chrome'], req: false, filt: true, sort: 3 },

  // Paints
  { cat: 'paints', key: 'container_size', label: 'Volume / Size', type: 'select', opts: ['4 Litres (1 Gallon)', '20 Litres (1 Drum)', '200 Litres Industrial'], req: true, filt: true, sort: 1 },
  { cat: 'paints', key: 'sheen_level', label: 'Sheen Level', type: 'select', opts: ['Dead Matt', 'Eggshell / Satin', 'Soft Silk', 'High Gloss'], req: false, filt: true, sort: 2 },
  { cat: 'paints', key: 'washability_grade', label: 'Washability Grade', type: 'select', opts: ['Class 1 High Scrub Resistant', 'Class 2 Wipeable', 'Standard Economy'], req: false, filt: false, sort: 3 },

  // Cement
  { cat: 'cement', key: 'strength_grade', label: 'Strength Grade', type: 'select', opts: ['32.5N General Purpose', '42.5N Structural Grade', '42.5R Rapid Hardening', '52.5N Heavy Civil'], req: true, filt: true, sort: 1 },
  { cat: 'cement', key: 'bag_weight_kg', label: 'Bag Weight', type: 'measurement', unit: 'kg', req: true, filt: true, sort: 2 },

  // Windows
  { cat: 'windows', key: 'glazing_type', label: 'Glass Specification', type: 'select', opts: ['Single Clear Glass (5mm)', 'Double Glazed Acoustic (5+9A+5mm)', 'Reflective Bronze Tinted', 'Laminated Security Glass'], req: true, filt: true, sort: 1 },
  { cat: 'windows', key: 'profile_finish', label: 'Aluminium Powder Coating', type: 'select', opts: ['Matte Black', 'Pure White', 'Bronze', 'Wood Grain Transfer'], req: false, filt: true, sort: 2 },

  // Men's Clothing
  { cat: 'mens-clothing', key: 'clothing_size', label: 'Size', type: 'select', opts: ['S', 'M', 'L', 'XL', '2XL', '3XL', 'Custom Tailored Fit'], req: true, filt: true, sort: 1 },
  { cat: 'mens-clothing', key: 'fabric_material', label: 'Fabric Material', type: 'select', opts: ['100% Egyptian Cotton', 'Super 150s Wool', 'Irish Linen', 'Brocade / Damask'], req: false, filt: true, sort: 2 },

  // Fabrics
  { cat: 'fabrics', key: 'cut_length_yards', label: 'Cut Length', type: 'select', opts: ['4 Yards', '5 Yards', '6 Yards Full Piece', '12 Yards Double Piece'], req: true, filt: true, sort: 1 },
  { cat: 'fabrics', key: 'fabric_grade', label: 'Textile Origin / Quality', type: 'select', opts: ['Original Dutch Wax (Hollandais)', 'Swiss Voile Lace', 'Austrian Brocade', 'Heavy George'], req: false, filt: true, sort: 2 },

  // Phones
  { cat: 'phones', key: 'storage_capacity', label: 'Storage Capacity', type: 'select', opts: ['64 GB', '128 GB', '256 GB', '512 GB', '1 TB'], req: true, filt: true, sort: 1 },
  { cat: 'phones', key: 'ram_size', label: 'RAM Size', type: 'select', opts: ['4 GB', '6 GB', '8 GB', '12 GB', '16 GB'], req: false, filt: true, sort: 2 },
  { cat: 'phones', key: 'network_connectivity', label: 'Network', type: 'select', opts: ['5G Ready', '4G LTE'], req: false, filt: true, sort: 3 },

  // Tiling Services
  { cat: 'tiling-services', key: 'tiling_pricing_unit', label: 'Pricing Unit', type: 'select', opts: ['Per square meter (sqm)', 'Per room', 'Per whole project', 'Daily rate artisan labor'], req: true, filt: true, sort: 1 },
  { cat: 'tiling-services', key: 'tile_materials_handled', label: 'Tile Materials Handled', type: 'multiselect', opts: ['Glazed Porcelain', 'Full Body Porcelain', 'Ceramic', 'Granite Slabs', 'Natural Marble', 'Glass Mosaic', 'Vitrified Pavers'], req: true, filt: true, sort: 2 },
  { cat: 'tiling-services', key: 'substrate_prep_included', label: 'Substrate Preparation Included', type: 'multiselect', opts: ['Floor Screeding / Leveling', 'Waterproof Membrane Application', 'Old Tile Chipping & Disposal', 'Laser Level Alignment'], req: false, filt: true, sort: 3 },
  { cat: 'tiling-services', key: 'workmanship_warranty', label: 'Workmanship Warranty', type: 'select', opts: ['None', '3 Months Guarantee', '6 Months Guarantee', '1 Year Workmanship Warranty', '2+ Years'], req: false, filt: true, sort: 4 },

  // Painting Services
  { cat: 'painting-services', key: 'painting_pricing_unit', label: 'Pricing Unit', type: 'select', opts: ['Per square meter (sqm)', 'Per room', 'Per 2-bedroom flat', 'Per 3-bedroom flat', 'Per duplex facade', 'Daily rate'], req: true, filt: true, sort: 1 },
  { cat: 'painting-services', key: 'paint_types_handled', label: 'Paint Types Handled', type: 'multiselect', opts: ['Silk / Satin', 'Dead Matt Emulsion', 'Textured Paint', 'Stucco / Marble Plaster', 'Gloss Enamel', 'Epoxy Resin'], req: true, filt: true, sort: 2 },
  { cat: 'painting-services', key: 'materials_supply_contract', label: 'Supply Contract Model', type: 'select', opts: ['Labour Only (Client supplies paint)', 'Turnkey (Artisan supplies all paint & primer)'], req: false, filt: true, sort: 3 },
  { cat: 'painting-services', key: 'durability_guarantee', label: 'Durability Guarantee', type: 'select', opts: ['1 Year Durability Guarantee', '3 Years Facade Guarantee', '5+ Years Commercial Guarantee'], req: false, filt: true, sort: 4 },

  // POP Ceilings
  { cat: 'pop-ceilings', key: 'pop_pricing_unit', label: 'Pricing Unit', type: 'select', opts: ['Per square meter (sqm)', 'Per room', 'Per duplex / full house'], req: true, filt: true, sort: 1 },
  { cat: 'pop-ceilings', key: 'pop_styles_offered', label: 'Styles Offered', type: 'multiselect', opts: ['Suspended Flat POP', 'Multi-Level Cove Lighting Design', 'Cornice & Medallion Moldings', '3D Wall Panel Integration'], req: true, filt: true, sort: 2 },

  // Electrical Services
  { cat: 'electrical-services', key: 'electrical_pricing_unit', label: 'Pricing Unit', type: 'select', opts: ['Per conduit point', 'Per whole duplex / house', 'Daily artisan rate', 'Per service callout'], req: true, filt: true, sort: 1 },
  { cat: 'electrical-services', key: 'certifications_held', label: 'Standards & Warranty', type: 'select', opts: ['Licensed Electrical Contractor', 'Certified Wireman', 'Standard 1-Year Workmanship Warranty'], req: false, filt: true, sort: 2 },

  // Plumbing Services
  { cat: 'plumbing-services', key: 'plumbing_pricing_unit', label: 'Pricing Unit', type: 'select', opts: ['Per piping point', 'Per bathroom suite installation', 'Per whole house plumbing', 'Daily rate'], req: true, filt: true, sort: 1 },
  { cat: 'plumbing-services', key: 'systems_handled', label: 'Piping Systems Handled', type: 'multiselect', opts: ['PPR Heat Fusion Piping', 'PVC Drainage & Venting', 'Underground Sewage & Soakaway', 'Water Pump & Pressure Tank Setup'], req: true, filt: true, sort: 2 },

  // Solar & Inverter Services
  { cat: 'solar-inverter-services', key: 'solar_pricing_unit', label: 'Pricing Unit', type: 'select', opts: ['Per kVA installation', 'Per solar panel installed', 'Turnkey complete package', 'System audit / maintenance fee'], req: true, filt: true, sort: 1 },
  { cat: 'solar-inverter-services', key: 'battery_chemistries_supported', label: 'Battery Chemistries Supported', type: 'multiselect', opts: ['Lithium Iron Phosphate (LiFePO4)', 'Tubular Deep Cycle Gel', 'AGM Lead Acid'], req: true, filt: true, sort: 2 },

  // Residential Interiors
  { cat: 'residential-interiors', key: 'interior_pricing_unit', label: 'Pricing Unit', type: 'select', opts: ['Per consultation session', 'Per room 3D design', 'Per square meter turnkey execution', 'Full project lump-sum'], req: true, filt: true, sort: 1 },
  { cat: 'residential-interiors', key: 'scope_deliverables', label: 'Deliverables Included', type: 'multiselect', opts: ['3D Photorealistic Renders', 'Material & Furniture Specification Schedule', 'Onsite Contractor Supervision', 'Full Turnkey Procurement & Styling'], req: true, filt: true, sort: 2 },

  // Tailoring Services
  { cat: 'tailoring-fashion-services', key: 'tailoring_pricing_unit', label: 'Pricing Unit', type: 'select', opts: ['Per garment outfit', 'Per 2-piece native set', 'Per 3-piece agbada set', 'Per bridal dress'], req: true, filt: true, sort: 1 },
  { cat: 'tailoring-fashion-services', key: 'turnaround_time', label: 'Standard Delivery Time', type: 'select', opts: ['24-48 Hours Express', '3-5 Working Days', '1-2 Weeks Standard', '3+ Weeks Couture / Bridal'], req: true, filt: true, sort: 2 },
];

console.log(`Prepared taxonomy: ${niches.length} niches, ${categories.length} categories, ${subcategories.length} subcategories, ${families.length} families, ${attributes.length} attribute definitions.`);

// Generate SQL
let sql = `-- =========================================================================
-- 0028_worldwide_product_service_taxonomy.sql
-- Zitro Market: Worldwide Scalable Product & Service Architecture Seed
-- Fully Idempotent with ON CONFLICT resolution
-- =========================================================================

DO $$
DECLARE
  v_niche_id uuid;
  v_cat_id uuid;
  v_sub_id uuid;
BEGIN
`;

// 1. Niches
for (const n of niches) {
  sql += `
  INSERT INTO public.niches (slug, name, mode, description, sort_order)
  VALUES ('${n.slug}', '${n.name.replace(/'/g, "''")}', '${n.mode}', '${n.desc.replace(/'/g, "''")}', ${n.sort})
  ON CONFLICT (slug) DO UPDATE
  SET name = EXCLUDED.name, description = EXCLUDED.description, mode = EXCLUDED.mode, sort_order = EXCLUDED.sort_order;
`;
}

// 2. Categories
for (const c of categories) {
  sql += `
  SELECT id INTO v_niche_id FROM public.niches WHERE slug = '${c.niche}';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, '${c.slug}', '${c.name.replace(/'/g, "''")}', ${c.sort}, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;
`;
}

// 3. Subcategories
for (const s of subcategories) {
  sql += `
  SELECT id INTO v_cat_id FROM public.categories WHERE slug = '${s.cat}';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, '${s.slug}', '${s.name.replace(/'/g, "''")}', ${s.sort}, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;
`;
}

// 4. Catalogue Families
for (const f of families) {
  sql += `
  SELECT id INTO v_cat_id FROM public.categories WHERE slug = '${f.cat}';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.catalogue_families (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, '${f.slug}', '${f.name.replace(/'/g, "''")}', ${f.sort}, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;
`;
}

// 5. Attribute Definitions
for (const a of attributes) {
  const optsArray = a.opts ? `ARRAY[${a.opts.map(o => `'${o.replace(/'/g, "''")}'`).join(', ')}]` : 'NULL';
  const unitVal = a.unit ? `'${a.unit}'` : 'NULL';
  sql += `
  SELECT id INTO v_cat_id FROM public.categories WHERE slug = '${a.cat}';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, '${a.key}', '${a.label.replace(/'/g, "''")}', '${a.type}', ${optsArray}, ${unitVal}, ${a.req}, ${a.filt}, true, ${a.sort})
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;
`;
}

sql += `
END $$;
`;

fs.writeFileSync('drizzle/migrations/0028_worldwide_product_service_taxonomy.sql', sql);
console.log('Saved drizzle/migrations/0028_worldwide_product_service_taxonomy.sql');

async function applyMigration() {
  console.log('Applying migration via Supabase Management API...');
  const res = await fetch(`https://api.supabase.com/v1/projects/${projectRef}/database/query`, {
    method: 'POST',
    headers: {
      'Authorization': `Bearer ${token}`,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({ query: sql })
  });

  const text = await res.text();
  console.log('API Status:', res.status);
  console.log('API Response:', text.slice(0, 500));
}

applyMigration();
