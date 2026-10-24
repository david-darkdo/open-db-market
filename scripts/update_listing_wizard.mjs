import fs from 'node:fs';

const filePath = 'src/components/ListingWizard.tsx';
let content = fs.readFileSync(filePath, 'utf-8').replace(/\r\n/g, '\n');

// 1. Add catUsage query
const oldMediaKey = `  const mediaKey = ['editor-media', current?.id];`;
const newCatQuery = `  const { data: catUsage } = useQuery({
    queryKey: ['seller-category-usage', seller.id],
    queryFn: async () => {
      const { data, error } = await supabase.rpc('get_seller_category_usage' as any, { p_seller_id: seller.id });
      if (error) return null;
      return data as {
        mode: string;
        key: string;
        limit: number;
        used_count: number;
        used_category_ids: string[];
        remaining: number;
        is_at_limit: boolean;
      };
    },
  });

  const mediaKey = ['editor-media', current?.id];`;

if (content.includes(oldMediaKey)) {
  content = content.replace(oldMediaKey, newCatQuery);
  console.log('Added catUsage query to ListingWizard.tsx');
} else {
  console.error('Could not find oldMediaKey in ListingWizard.tsx');
}

// 2. Update validate
const oldVal = `    if (s >= 0) { if (!category) e['category'] = 'Choose a category.'; }`;
const newVal = `    if (s >= 0) {
      if (!category) {
        e['category'] = 'Choose a category.';
      } else if (catUsage && catUsage.limit > 0) {
        const isAlreadyUsed = (catUsage.used_category_ids || []).includes(category);
        const isCurrentListingCat = listing?.category_id === category;
        if (catUsage.is_at_limit && !isAlreadyUsed && !isCurrentListingCat) {
          e['category'] = \`Your plan allows up to \${catUsage.limit} distinct categories. You are currently using \${catUsage.used_count}. Upgrade your plan to post in new categories.\`;
        }
      }
    }`;

if (content.includes(oldVal)) {
  content = content.replace(oldVal, newVal);
  console.log('Updated validate in ListingWizard.tsx');
} else {
  console.error('Could not find oldVal in ListingWizard.tsx');
}

// 3. Update step 0 UI
const oldStep0 = `    {step === 0 && <section className="space-y-4">
      <div><Label htmlFor="w-category">Category</Label><select id="w-category" className={selectClass} value={category} aria-invalid={!!errs['category']} onChange={e => { setCategory(e.target.value); setSub(''); setFamily(''); }}><option value="">Select category</option>{tax?.categories.map(c => <option key={c.id} value={c.id}>{c.name}</option>)}</select><Err m={errs['category']} /></div>
      <div><Label htmlFor="w-sub">Subcategory</Label><select id="w-sub" className={selectClass} value={sub} disabled={!category} onChange={e => { setSub(e.target.value); setFamily(''); }}><option value="">None</option>{tax?.subs.filter(s => s.category_id === category).map(s => <option key={s.id} value={s.id}>{s.name}</option>)}</select></div>
      <div><Label htmlFor="w-family">Product family</Label><select id="w-family" className={selectClass} value={family} disabled={!category} onChange={e => setFamily(e.target.value)}><option value="">None</option>{families.map(f => <option key={f.id} value={f.id}>{f.name}</option>)}</select><p className="mt-1 text-xs text-muted-foreground">Products in the same family appear together as related products.</p></div>
    </section>}`;

const newStep0 = `    {step === 0 && <section className="space-y-4">
      {catUsage && catUsage.limit > 0 && (
        <div className="flex items-center justify-between rounded-lg border border-primary/20 bg-primary/5 px-3 py-2 text-xs">
          <span className="font-semibold text-foreground">
            Category Allowance: <span className="text-primary font-bold">{catUsage.used_count}</span> of <span className="text-primary font-bold">{catUsage.limit}</span> categories used
          </span>
          <span className={\`rounded px-1.5 py-0.5 text-[10px] font-bold uppercase tracking-wider \${catUsage.is_at_limit ? 'bg-amber-500/10 text-amber-600 border border-amber-500/30' : 'bg-emerald-500/10 text-emerald-600 border border-emerald-500/30'}\`}>
            {catUsage.is_at_limit ? 'Plan Limit Reached' : \`\${catUsage.remaining} remaining\`}
          </span>
        </div>
      )}
      <div>
        <Label htmlFor="w-category">Category</Label>
        <select
          id="w-category"
          className={selectClass}
          value={category}
          aria-invalid={!!errs['category']}
          onChange={e => { setCategory(e.target.value); setSub(''); setFamily(''); }}
        >
          <option value="">Select category</option>
          {tax?.categories.map(c => {
            const isUsed = Boolean(catUsage?.used_category_ids?.includes(c.id));
            const isBlocked = Boolean(catUsage?.is_at_limit && !isUsed && category !== c.id && listing?.category_id !== c.id);
            return (
              <option key={c.id} value={c.id} disabled={isBlocked}>
                {c.name}{isUsed ? ' ✓ (In Your Plan)' : isBlocked ? ' (Limit reached)' : ''}
              </option>
            );
          })}
        </select>
        <Err m={errs['category']} />
      </div>
      <div><Label htmlFor="w-sub">Subcategory</Label><select id="w-sub" className={selectClass} value={sub} disabled={!category} onChange={e => { setSub(e.target.value); setFamily(''); }}><option value="">None</option>{tax?.subs.filter(s => s.category_id === category).map(s => <option key={s.id} value={s.id}>{s.name}</option>)}</select></div>
      <div><Label htmlFor="w-family">Product family</Label><select id="w-family" className={selectClass} value={family} disabled={!category} onChange={e => setFamily(e.target.value)}><option value="">None</option>{families.map(f => <option key={f.id} value={f.id}>{f.name}</option>)}</select><p className="mt-1 text-xs text-muted-foreground">Products in the same family appear together as related products.</p></div>
    </section>}`;

if (content.includes(oldStep0)) {
  content = content.replace(oldStep0, newStep0);
  console.log('Updated step 0 UI in ListingWizard.tsx');
} else {
  console.error('Could not find oldStep0 in ListingWizard.tsx');
}

fs.writeFileSync(filePath, content, 'utf-8');
console.log('Finished updating ListingWizard.tsx');
