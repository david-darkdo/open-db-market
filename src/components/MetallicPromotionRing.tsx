import React from 'react';

export interface RingStyleDef {
  key: string;
  name: string;
  description: string;
  badgeLabel: string;
  frameClass: string;
  previewGradient: string;
  innerGlowClass?: string;
  badgeClass: string;
}

export const PROMOTIONAL_RING_STYLES: RingStyleDef[] = [
  {
    key: 'classic_gold',
    name: 'Classic Polished Gold',
    description: 'Radiant 24k polished gold mirror shine with warm specular highlights.',
    badgeLabel: '24K Gold',
    badgeClass: 'bg-amber-500/20 text-amber-500 border border-amber-500/40',
    previewGradient: 'from-[#b38728] via-[#fcf6ba] to-[#aa771c]',
    frameClass: 'metallic-ring-classic-gold',
    innerGlowClass: 'shadow-[0_0_20px_rgba(212,175,55,0.25)]',
  },
  {
    key: 'brushed_gold',
    name: 'Brushed Gold',
    description: 'Satin matte brushed gold texture with directional metallic sheen.',
    badgeLabel: 'Brushed Gold',
    badgeClass: 'bg-yellow-600/20 text-yellow-600 border border-yellow-600/40',
    previewGradient: 'from-[#c59b27] via-[#edc967] to-[#b8860b]',
    frameClass: 'metallic-ring-brushed-gold',
    innerGlowClass: 'shadow-[0_0_16px_rgba(197,155,39,0.2)]',
  },
  {
    key: 'champagne_gold',
    name: 'Champagne Gold',
    description: 'Pale, soft-luxurious champagne metallic glow with elegant subtle reflection.',
    badgeLabel: 'Champagne',
    badgeClass: 'bg-amber-400/20 text-amber-600 border border-amber-400/40',
    previewGradient: 'from-[#d1bc94] via-[#fff6e5] to-[#bda477]',
    frameClass: 'metallic-ring-champagne-gold',
    innerGlowClass: 'shadow-[0_0_18px_rgba(209,188,148,0.25)]',
  },
  {
    key: 'rose_gold',
    name: 'Rose Gold',
    description: 'Warm coppery-pink metallic shimmer with gentle blushing reflections.',
    badgeLabel: 'Rose Gold',
    badgeClass: 'bg-rose-500/20 text-rose-500 border border-rose-500/40',
    previewGradient: 'from-[#b76e79] via-[#ffd1dc] to-[#9e535f]',
    frameClass: 'metallic-ring-rose-gold',
    innerGlowClass: 'shadow-[0_0_20px_rgba(183,110,121,0.3)]',
  },
  {
    key: 'platinum',
    name: 'Platinum Metallic',
    description: 'Cool, ultra-pure silver-white platinum mirror finish with chrome clarity.',
    badgeLabel: 'Platinum',
    badgeClass: 'bg-slate-400/20 text-slate-300 border border-slate-400/40',
    previewGradient: 'from-[#a8a8a8] via-[#ffffff] to-[#7a7a7a]',
    frameClass: 'metallic-ring-platinum',
    innerGlowClass: 'shadow-[0_0_20px_rgba(220,225,235,0.3)]',
  },
  {
    key: 'gold_dark',
    name: 'Obsidian & Gold',
    description: 'High-contrast luxury dual-tone: deep obsidian black with polished gold edges.',
    badgeLabel: 'Obsidian Gold',
    badgeClass: 'bg-neutral-800 text-amber-400 border border-amber-500/50',
    previewGradient: 'from-[#1c1917] via-[#fbf5b7] to-[#1c1917]',
    frameClass: 'metallic-ring-gold-dark',
    innerGlowClass: 'shadow-[0_0_24px_rgba(251,245,183,0.25)]',
  },
  {
    key: 'double_gold',
    name: 'Double-Layer Gold',
    description: 'Concentric layered double gold frame with dimensional depth and relief.',
    badgeLabel: 'Double Gold',
    badgeClass: 'bg-amber-500/20 text-amber-500 border border-amber-500/50',
    previewGradient: 'from-[#bf953f] via-[#aa771c] to-[#fcf6ba]',
    frameClass: 'metallic-ring-double-gold',
    innerGlowClass: 'shadow-[0_0_22px_rgba(191,149,63,0.3)]',
  },
  {
    key: 'engraved_gold',
    name: 'Royal Engraved',
    description: 'Ornate beveled chiseled metallic rim with deep light-catching facets.',
    badgeLabel: 'Engraved',
    badgeClass: 'bg-amber-600/20 text-amber-600 border border-amber-600/40',
    previewGradient: 'from-[#85581a] via-[#ffd97d] to-[#68420e]',
    frameClass: 'metallic-ring-engraved-gold',
    innerGlowClass: 'shadow-[0_0_24px_rgba(212,160,23,0.35)]',
  },
];

export function getRingStyle(key: string | null | undefined): RingStyleDef | null {
  if (!key) return null;
  return PROMOTIONAL_RING_STYLES.find(r => r.key === key) ?? null;
}

interface MetallicCardWrapperProps {
  ringKey: string | null | undefined;
  isPromoActive: boolean;
  children: React.ReactNode;
  className?: string;
}

export function MetallicCardWrapper({
  ringKey,
  isPromoActive,
  children,
  className = '',
}: MetallicCardWrapperProps) {
  const ring = isPromoActive ? getRingStyle(ringKey) : null;

  if (!ring) {
    return <div className={`relative ${className}`}>{children}</div>;
  }

  return (
    <div className={`relative group ${className}`}>
      {/* Outer Metallic Ring Frame (Non-interactive, visual only) */}
      <div
        aria-hidden="true"
        className={`pointer-events-none absolute -inset-[3px] sm:-inset-[4px] rounded-[calc(var(--radius,1rem)+4px)] z-0 transition-all duration-300 ${ring.frameClass} ${ring.innerGlowClass || ''}`}
      />
      {/* Card Content with Relative Positioning so it sits cleanly above the frame */}
      <div className="relative z-10 size-full">{children}</div>
    </div>
  );
}

/** Visual miniature preview box for the Plan Editor ring selection gallery */
export function RingPreviewCard({
  ring,
  isSelected,
  onClick,
}: {
  ring: RingStyleDef | null;
  isSelected: boolean;
  onClick: () => void;
}) {
  if (!ring) {
    return (
      <button
        type="button"
        onClick={onClick}
        className={`flex flex-col items-center justify-center gap-1.5 rounded-xl border-2 p-3 text-center transition-all ${
          isSelected
            ? 'border-primary bg-primary/10 ring-2 ring-primary/20 shadow-sm'
            : 'border-border bg-card hover:border-primary/50'
        }`}
      >
        <div className="grid size-12 place-items-center rounded-lg border border-dashed border-muted-foreground/40 bg-secondary/50 text-muted-foreground">
          <span className="text-xs font-semibold">None</span>
        </div>
        <div className="text-left w-full">
          <p className="text-xs font-bold leading-tight">No Ring</p>
          <p className="text-[10px] text-muted-foreground">Standard promotional card</p>
        </div>
      </button>
    );
  }

  return (
    <button
      type="button"
      onClick={onClick}
      className={`relative flex flex-col items-center gap-1.5 rounded-xl border-2 p-3 text-left transition-all ${
        isSelected
          ? 'border-primary bg-primary/5 ring-2 ring-primary/30 shadow-md'
          : 'border-border bg-card hover:border-primary/50'
      }`}
    >
      <div className="relative size-12 rounded-lg p-[3px] bg-secondary flex items-center justify-center overflow-hidden">
        <div className={`absolute inset-0 rounded-lg ${ring.frameClass}`} />
        <div className="relative z-10 size-full rounded-md bg-card flex items-center justify-center">
          <span className="text-[9px] font-black tracking-tighter text-foreground uppercase">
            {ring.badgeLabel}
          </span>
        </div>
      </div>
      <div className="w-full">
        <div className="flex items-center justify-between gap-1">
          <p className="text-xs font-bold leading-tight truncate">{ring.name}</p>
        </div>
        <p className="text-[10px] text-muted-foreground line-clamp-2 mt-0.5">{ring.description}</p>
      </div>
    </button>
  );
}
