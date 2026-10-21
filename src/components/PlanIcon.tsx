import {
  BadgeCheck, Boxes, Building2, Crown, Gem, Package, PackageCheck, ShieldCheck,
  Wrench, Paintbrush, HardHat, BriefcaseBusiness, Sparkles, Truck, Scissors, Camera,
  type LucideIcon,
} from 'lucide-react';

export const PRODUCT_PLAN_ICONS = [
  { key: 'package', label: 'Package', Icon: Package },
  { key: 'boxes', label: 'Boxes', Icon: Boxes },
  { key: 'package-check', label: 'Package Check', Icon: PackageCheck },
  { key: 'building', label: 'Building', Icon: Building2 },
  { key: 'gem', label: 'Gem', Icon: Gem },
  { key: 'crown', label: 'Crown', Icon: Crown },
] as const;

export const SERVICE_PLAN_ICONS = [
  { key: 'wrench', label: 'Wrench', Icon: Wrench },
  { key: 'paintbrush', label: 'Paintbrush', Icon: Paintbrush },
  { key: 'hard-hat', label: 'Hard Hat', Icon: HardHat },
  { key: 'briefcase', label: 'Briefcase', Icon: BriefcaseBusiness },
  { key: 'sparkles', label: 'Sparkles', Icon: Sparkles },
  { key: 'scissors', label: 'Scissors', Icon: Scissors },
] as const;

const ICONS: Record<string, LucideIcon> = Object.fromEntries(
  [...PRODUCT_PLAN_ICONS, ...SERVICE_PLAN_ICONS].map(({ key, Icon }) => [key, Icon]),
);
export function PlanIcon({ iconKey, className = 'size-4' }: { iconKey?: string | null; className?: string }) {
  const Icon = (iconKey && ICONS[iconKey]) || BadgeCheck;
  return <Icon className={className} aria-hidden="true" />;
}
