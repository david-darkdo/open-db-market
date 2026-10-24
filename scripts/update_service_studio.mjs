import fs from 'node:fs';

const filePath = 'src/components/ServiceStudio.tsx';
let content = fs.readFileSync(filePath, 'utf-8').replace(/\r\n/g, '\n');

// 1. Add catUsage query inside ServiceWizard
const oldTaxQuery = `  // Taxonomy queries
  const { data: tax } = useQuery({`;

const newCatQuery = `  // Category Usage Query
  const { data: catUsage } = useQuery({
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

  // Taxonomy queries
  const { data: tax } = useQuery({`;

if (content.includes(oldTaxQuery)) {
  content = content.replace(oldTaxQuery, newCatQuery);
  console.log('Added catUsage query to ServiceStudio.tsx');
} else {
  console.error('Could not find oldTaxQuery in ServiceStudio.tsx');
}

// 2. Add validation in saveDraft
const oldSaveCheck = `    if (!categoryId) {
      setError('Service category is required.');
      return null;
    }`;

const newSaveCheck = `    if (!categoryId) {
      setError('Service category is required.');
      return null;
    }

    if (catUsage && catUsage.limit > 0) {
      const isUsed = Boolean(catUsage?.used_category_ids?.includes(categoryId));
      const isCurrentServiceCat = service?.category_id === categoryId;
      if (catUsage.is_at_limit && !isUsed && !isCurrentServiceCat) {
        setError(\`Your service plan allows up to \${catUsage.limit} distinct categories. You are currently offering services in \${catUsage.used_count} categories. Upgrade your plan to offer services in new categories.\`);
        return null;
      }
    }`;

if (content.includes(oldSaveCheck)) {
  content = content.replace(oldSaveCheck, newSaveCheck);
  console.log('Added category validation in saveDraft');
} else {
  console.error('Could not find oldSaveCheck in ServiceStudio.tsx');
}

// 3. Update Category Select UI in step === 'details'
const oldCatSelect = `          <div className="grid gap-4 sm:grid-cols-2">
            <div>
              <Label htmlFor="srv-category" className="text-xs font-bold">
                Category *
              </Label>
              <select
                id="srv-category"
                value={categoryId}
                onChange={(e) => {
                  setCategoryId(e.target.value);
                  setSubcategoryId('');
                }}
                className="mt-1 h-10 w-full rounded-md border bg-card px-3 text-xs"
              >
                {categories.map((c) => (
                  <option key={c.id} value={c.id}>
                    {c.name}
                  </option>
                ))}
              </select>
            </div>`;

const newCatSelect = `          {catUsage && catUsage.limit > 0 && (
            <div className="flex items-center justify-between rounded-lg border border-primary/20 bg-primary/5 px-3 py-2 text-xs">
              <span className="font-semibold text-foreground">
                Service Category Allowance: <span className="text-primary font-bold">{catUsage.used_count}</span> of <span className="text-primary font-bold">{catUsage.limit}</span> categories used
              </span>
              <span className={\`rounded px-1.5 py-0.5 text-[10px] font-bold uppercase tracking-wider \${catUsage.is_at_limit ? 'bg-amber-500/10 text-amber-600 border border-amber-500/30' : 'bg-emerald-500/10 text-emerald-600 border border-emerald-500/30'}\`}>
                {catUsage.is_at_limit ? 'Category Limit Reached' : \`\${catUsage.remaining} remaining\`}
              </span>
            </div>
          )}

          <div className="grid gap-4 sm:grid-cols-2">
            <div>
              <Label htmlFor="srv-category" className="text-xs font-bold">
                Category *
              </Label>
              <select
                id="srv-category"
                value={categoryId}
                onChange={(e) => {
                  setCategoryId(e.target.value);
                  setSubcategoryId('');
                }}
                className="mt-1 h-10 w-full rounded-md border bg-card px-3 text-xs"
              >
                <option value="">Select category</option>
                {categories.map((c) => {
                  const isUsed = Boolean(catUsage?.used_category_ids?.includes(c.id));
                  const isBlocked = Boolean(catUsage?.is_at_limit && !isUsed && categoryId !== c.id && service?.category_id !== c.id);
                  return (
                    <option key={c.id} value={c.id} disabled={isBlocked}>
                      {c.name}{isUsed ? ' ✓ (Active)' : isBlocked ? ' (Limit reached)' : ''}
                    </option>
                  );
                })}
              </select>
            </div>`;

if (content.includes(oldCatSelect)) {
  content = content.replace(oldCatSelect, newCatSelect);
  console.log('Updated srv-category select in ServiceStudio.tsx');
} else {
  console.error('Could not find oldCatSelect in ServiceStudio.tsx');
}

fs.writeFileSync(filePath, content, 'utf-8');
console.log('Finished updating ServiceStudio.tsx');
