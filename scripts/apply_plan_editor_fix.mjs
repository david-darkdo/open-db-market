import fs from 'node:fs';

const filePath = 'src/routes/admin.plans.tsx';
let content = fs.readFileSync(filePath, 'utf-8');

// 1. Fix Icon destructuring and rendering
const oldIconBlock = `{(d.targetMode === 'product' ? PRODUCT_PLAN_ICONS : SERVICE_PLAN_ICONS).map(({ key, label, Icon }) => (
                    <button
                      key={key}
                      type="button"
                      aria-pressed={d.iconKey === key}
                      onClick={() => setD({ ...d, iconKey: key })}
                      className={\`flex flex-col items-center gap-1 rounded-lg border p-3 text-xs transition-colors \${d.iconKey === key ? 'border-primary bg-primary/10 text-primary ring-1 ring-primary' : 'border-border hover:border-primary/50'}\`}
                    >
                      <Icon className="size-6" />
                      <span>{label}</span>
                    </button>
                  ))}`;

const newIconBlock = `{(d.targetMode === 'product' ? PRODUCT_PLAN_ICONS : SERVICE_PLAN_ICONS).map(({ key, label }) => (
                    <button
                      key={key}
                      type="button"
                      aria-pressed={d.iconKey === key}
                      onClick={() => setD({ ...d, iconKey: key })}
                      className={\`flex flex-col items-center gap-1 rounded-lg border p-3 text-xs transition-colors \${d.iconKey === key ? 'border-primary bg-primary/10 text-primary ring-1 ring-primary' : 'border-border hover:border-primary/50'}\`}
                    >
                      <PlanIcon iconKey={key} className="size-6" />
                      <span>{label}</span>
                    </button>
                  ))}`;

// normalize CRLF for matching
content = content.replace(/\r\n/g, '\n');
const normalizedOld = oldIconBlock.replace(/\r\n/g, '\n');

if (content.includes(normalizedOld)) {
  content = content.replace(normalizedOld, newIconBlock);
  console.log('Successfully replaced icon rendering block!');
} else {
  console.error('Could not find oldIconBlock in admin.plans.tsx');
}

// 2. Make edit(p) defensive
const oldEdit = `  const edit = (p: any) =>
    setD({
      id: p.id,
      code: p.code,
      name: p.name,
      description: p.description ?? '',
      amount: String(p.amount_monthly ?? 0),
      currency: p.currency_code,
      targetMode: (p.target_mode as TargetMode) || 'product',
      countryCode: p.country_code ?? '',
      active: p.is_active,
      isDefault: p.is_default,
      benefits: (p.benefits ?? []).join('\\n'),
      limits: Object.fromEntries((p.plan_entitlements ?? []).map((e: any) => [e.key, String(e.int_value)])),
      features: p.features ?? {},
      iconKey: p.icon_key ?? ((p.target_mode as TargetMode) === 'service' ? 'wrench' : 'package'),
    });`;

const newEdit = `  const edit = (p: any) => {
    let benefitsText = '';
    if (Array.isArray(p.benefits)) {
      benefitsText = p.benefits.join('\\n');
    } else if (typeof p.benefits === 'string') {
      try {
        const parsed = JSON.parse(p.benefits);
        benefitsText = Array.isArray(parsed) ? parsed.join('\\n') : p.benefits;
      } catch {
        benefitsText = p.benefits;
      }
    }

    const limitsObj: Record<string, string> = {};
    const entitlements = Array.isArray(p.plan_entitlements) ? p.plan_entitlements : [];
    for (const e of entitlements) {
      if (e && e.key != null) {
        limitsObj[e.key] = String(e.int_value ?? '');
      }
    }

    setD({
      id: p.id,
      code: p.code,
      name: p.name,
      description: p.description ?? '',
      amount: String(p.amount_monthly ?? 0),
      currency: p.currency_code ?? 'NGN',
      targetMode: (p.target_mode as TargetMode) || 'product',
      countryCode: p.country_code ?? '',
      active: !!p.is_active,
      isDefault: !!p.is_default,
      benefits: benefitsText,
      limits: limitsObj,
      features: typeof p.features === 'object' && p.features !== null ? p.features : {},
      iconKey: p.icon_key ?? ((p.target_mode as TargetMode) === 'service' ? 'wrench' : 'package'),
    });
  };`;

const normalizedOldEdit = oldEdit.replace(/\r\n/g, '\n');
if (content.includes(normalizedOldEdit)) {
  content = content.replace(normalizedOldEdit, newEdit);
  console.log('Successfully replaced edit(p) handler!');
} else {
  console.error('Could not find oldEdit in admin.plans.tsx');
}

fs.writeFileSync(filePath, content, 'utf-8');
console.log('Wrote updated admin.plans.tsx');
