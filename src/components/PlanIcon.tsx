import React from 'react';

export const PRODUCT_PLAN_ICONS = [
  { key: 'package', label: 'Starter Package' },
  { key: 'boxes', label: 'Pro Boxes' },
  { key: 'package-check', label: 'Gold Verified' },
  { key: 'building', label: 'Platinum Pavilion' },
  { key: 'gem', label: 'Diamond Prismatic' },
  { key: 'crown', label: 'Sovereign Imperial Crown' },
] as const;

export const SERVICE_PLAN_ICONS = [
  { key: 'wrench', label: 'Starter Artisan' },
  { key: 'paintbrush', label: 'Pro Studio' },
  { key: 'hard-hat', label: 'Gold Master' },
  { key: 'briefcase', label: 'Platinum Executive' },
  { key: 'sparkles', label: 'Diamond Stellar' },
  { key: 'scissors', label: 'Sovereign Royal' },
] as const;

interface PlanIconProps {
  iconKey?: string | null;
  className?: string;
}

export function PlanIcon({ iconKey, className = 'size-6' }: PlanIconProps) {
  switch (iconKey) {
    // ==========================================
    // PRODUCT TIER 1: PACKAGE (Sterling Silver Minimalist)
    // ==========================================
    case 'package':
      return (
        <svg viewBox="0 0 32 32" fill="none" xmlns="http://www.w3.org/2000/svg" className={className} aria-hidden="true">
          <defs>
            <linearGradient id="silver-base" x1="4" y1="4" x2="28" y2="28" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#F1F5F9" />
              <stop offset="45%" stopColor="#CBD5E1" />
              <stop offset="100%" stopColor="#64748B" />
            </linearGradient>
            <linearGradient id="silver-highlight" x1="16" y1="5" x2="16" y2="15" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#FFFFFF" stopOpacity="0.8" />
              <stop offset="100%" stopColor="#E2E8F0" stopOpacity="0.2" />
            </linearGradient>
          </defs>
          <path d="M16 4.5L26 9.8V22.2L16 27.5L6 22.2V9.8L16 4.5Z" fill="url(#silver-base)" stroke="#94A3B8" strokeWidth="1.2" strokeLinejoin="round" />
          <path d="M16 4.5L26 9.8L16 15L6 9.8L16 4.5Z" fill="url(#silver-highlight)" />
          <path d="M16 15V27.5M6 9.8L16 15L26 9.8" stroke="#475569" strokeWidth="1.2" strokeLinecap="round" strokeLinejoin="round" />
          <circle cx="16" cy="15" r="1.5" fill="#FFFFFF" />
        </svg>
      );

    // ==========================================
    // PRODUCT TIER 2: BOXES (Polished Platinum Dual-Tier)
    // ==========================================
    case 'boxes':
      return (
        <svg viewBox="0 0 32 32" fill="none" xmlns="http://www.w3.org/2000/svg" className={className} aria-hidden="true">
          <defs>
            <linearGradient id="plat-top" x1="8" y1="3" x2="24" y2="15" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#FFFFFF" />
              <stop offset="50%" stopColor="#E2E8F0" />
              <stop offset="100%" stopColor="#94A3B8" />
            </linearGradient>
            <linearGradient id="plat-bottom" x1="4" y1="14" x2="28" y2="28" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#E2E8F0" />
              <stop offset="50%" stopColor="#94A3B8" />
              <stop offset="100%" stopColor="#475569" />
            </linearGradient>
          </defs>
          {/* Lower left box */}
          <path d="M11 16L19 19.8V28L11 24.2V16Z" fill="url(#plat-bottom)" stroke="#CBD5E1" strokeWidth="0.8" />
          <path d="M3 19.8L11 16V24.2L3 28V19.8Z" fill="#64748B" stroke="#94A3B8" strokeWidth="0.8" />
          <path d="M11 16L19 19.8L11 23.5L3 19.8L11 16Z" fill="#F8FAFC" />
          {/* Upper stacked box */}
          <path d="M21 8.5L29 12.3V20.5L21 16.7V8.5Z" fill="url(#plat-top)" stroke="#E2E8F0" strokeWidth="0.8" />
          <path d="M13 12.3L21 8.5V16.7L13 20.5V12.3Z" fill="#94A3B8" stroke="#CBD5E1" strokeWidth="0.8" />
          <path d="M21 8.5L29 12.3L21 16L13 12.3L21 8.5Z" fill="#FFFFFF" />
          <path d="M21 4L29 8L21 12L13 8L21 4Z" fill="url(#plat-top)" stroke="#F1F5F9" strokeWidth="0.6" />
        </svg>
      );

    // ==========================================
    // PRODUCT TIER 3: PACKAGE-CHECK (Warm Champagne Gold)
    // ==========================================
    case 'package-check':
      return (
        <svg viewBox="0 0 32 32" fill="none" xmlns="http://www.w3.org/2000/svg" className={className} aria-hidden="true">
          <defs>
            <linearGradient id="gold-grad" x1="4" y1="4" x2="28" y2="28" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#FEF08A" />
              <stop offset="35%" stopColor="#F59E0B" />
              <stop offset="70%" stopColor="#D97706" />
              <stop offset="100%" stopColor="#78350F" />
            </linearGradient>
            <linearGradient id="gold-shimmer" x1="16" y1="5" x2="16" y2="15" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#FFFFFF" stopOpacity="0.9" />
              <stop offset="100%" stopColor="#FDE047" stopOpacity="0.4" />
            </linearGradient>
            <radialGradient id="gold-radial" cx="22" cy="22" r="7" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#FDE047" />
              <stop offset="70%" stopColor="#D97706" />
              <stop offset="100%" stopColor="#92400E" />
            </radialGradient>
          </defs>
          {/* Luxury Gold Box */}
          <path d="M15 5L24 9.5V19.5L15 24L6 19.5V9.5L15 5Z" fill="url(#gold-grad)" stroke="#FEF08A" strokeWidth="1" strokeLinejoin="round" />
          <path d="M15 5L24 9.5L15 14L6 9.5L15 5Z" fill="url(#gold-shimmer)" />
          <path d="M15 14V24M6 9.5L15 14L24 9.5" stroke="#92400E" strokeWidth="1" />
          {/* Gilded Verification Seal Badge */}
          <circle cx="22" cy="22" r="6.5" fill="url(#gold-radial)" stroke="#FEF08A" strokeWidth="1.2" />
          <path d="M19 22L21 24L25 19.5" stroke="#FFFFFF" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
        </svg>
      );

    // ==========================================
    // PRODUCT TIER 4: BUILDING (Platinum & Rhodium Showroom)
    // ==========================================
    case 'building':
      return (
        <svg viewBox="0 0 32 32" fill="none" xmlns="http://www.w3.org/2000/svg" className={className} aria-hidden="true">
          <defs>
            <linearGradient id="rhodium-facade" x1="5" y1="5" x2="27" y2="29" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#FFFFFF" />
              <stop offset="30%" stopColor="#E2E8F0" />
              <stop offset="60%" stopColor="#94A3B8" />
              <stop offset="100%" stopColor="#334155" />
            </linearGradient>
            <linearGradient id="glass-grad" x1="0" y1="0" x2="0" y2="1">
              <stop offset="0%" stopColor="#38BDF8" stopOpacity="0.8" />
              <stop offset="100%" stopColor="#0284C7" stopOpacity="0.4" />
            </linearGradient>
          </defs>
          {/* Main Architectural Pavilion */}
          <path d="M16 3L27 9V27H5V9L16 3Z" fill="url(#rhodium-facade)" stroke="#F8FAFC" strokeWidth="1" />
          {/* Pediment & Cornice */}
          <path d="M16 4.5L25 9.5H7L16 4.5Z" fill="#F1F5F9" />
          {/* Showroom Columns */}
          <rect x="8" y="12" width="3" height="13" rx="0.8" fill="#FFFFFF" stroke="#94A3B8" strokeWidth="0.6" />
          <rect x="14.5" y="12" width="3" height="13" rx="0.8" fill="#FFFFFF" stroke="#94A3B8" strokeWidth="0.6" />
          <rect x="21" y="12" width="3" height="13" rx="0.8" fill="#FFFFFF" stroke="#94A3B8" strokeWidth="0.6" />
          {/* Upper pediment insignia */}
          <circle cx="16" cy="8" r="1.5" fill="#38BDF8" />
          {/* Base stylobate */}
          <rect x="4" y="26" width="24" height="2.5" rx="0.5" fill="#CBD5E1" stroke="#475569" strokeWidth="0.8" />
        </svg>
      );

    // ==========================================
    // PRODUCT TIER 5: GEM (Prismatic Radiant Diamond)
    // ==========================================
    case 'gem':
      return (
        <svg viewBox="0 0 32 32" fill="none" xmlns="http://www.w3.org/2000/svg" className={className} aria-hidden="true">
          <defs>
            <linearGradient id="gem-cyan" x1="7" y1="6" x2="25" y2="27" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#E0F2FE" />
              <stop offset="25%" stopColor="#38BDF8" />
              <stop offset="60%" stopColor="#6366F1" />
              <stop offset="100%" stopColor="#A855F7" />
            </linearGradient>
            <linearGradient id="gem-facet" x1="16" y1="6" x2="16" y2="14" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#FFFFFF" stopOpacity="0.9" />
              <stop offset="100%" stopColor="#BAE6FD" stopOpacity="0.3" />
            </linearGradient>
          </defs>
          {/* Brilliant Crown & Pavilion */}
          <path d="M9 7L23 7L28 13L16 27L4 13L9 7Z" fill="url(#gem-cyan)" stroke="#E0F2FE" strokeWidth="1" strokeLinejoin="round" />
          {/* Table facet */}
          <path d="M12 7L20 7L23 13L16 16L9 13L12 7Z" fill="url(#gem-facet)" />
          {/* Star & upper girdle facets */}
          <path d="M12 7L9 13M20 7L23 13M9 13H23" stroke="#F0F9FF" strokeWidth="0.8" />
          {/* Pavilion facets meeting at culet */}
          <path d="M9 13L16 27M23 13L16 27M16 16V27" stroke="#E0E7FF" strokeWidth="0.9" />
          {/* Shimmer sparkle */}
          <circle cx="21" cy="10" r="1.2" fill="#FFFFFF" />
        </svg>
      );

    // ==========================================
    // PRODUCT TIER 6: CROWN (Sovereign Imperial Obsidian & 24K Gold)
    // ==========================================
    case 'crown':
      return (
        <svg viewBox="0 0 32 32" fill="none" xmlns="http://www.w3.org/2000/svg" className={className} aria-hidden="true">
          <defs>
            <linearGradient id="sov-gold" x1="4" y1="4" x2="28" y2="28" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#FEF08A" />
              <stop offset="30%" stopColor="#F59E0B" />
              <stop offset="70%" stopColor="#D97706" />
              <stop offset="100%" stopColor="#451A03" />
            </linearGradient>
            <radialGradient id="sov-velvet" cx="16" cy="18" r="12" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#1E1B4B" />
              <stop offset="80%" stopColor="#0F172A" />
              <stop offset="100%" stopColor="#020617" />
            </radialGradient>
          </defs>
          {/* Imperial Velvet Dome */}
          <path d="M7 21C7 15 11 12 16 12C21 12 25 15 25 21H7Z" fill="url(#sov-velvet)" />
          {/* Sovereign Diadem Crown Base */}
          <path d="M4 22L6.5 10L12 16L16 7L20 16L25.5 10L28 22H4Z" fill="url(#sov-gold)" stroke="#FEF08A" strokeWidth="1" strokeLinejoin="round" />
          {/* Circlet Headband with Inlaid Jewels */}
          <rect x="4" y="22" width="24" height="4.5" rx="1.5" fill="#18181B" stroke="#FDE047" strokeWidth="1" />
          <circle cx="8" cy="24.2" r="1.2" fill="#38BDF8" />
          <circle cx="16" cy="24.2" r="1.5" fill="#EF4444" />
          <circle cx="24" cy="24.2" r="1.2" fill="#38BDF8" />
          {/* Crown Peak Jewels */}
          <circle cx="6.5" cy="10" r="1.5" fill="#FEF08A" stroke="#B45309" strokeWidth="0.6" />
          <circle cx="16" cy="7" r="2" fill="#FFFFFF" stroke="#F59E0B" strokeWidth="0.8" />
          <circle cx="25.5" cy="10" r="1.5" fill="#FEF08A" stroke="#B45309" strokeWidth="0.6" />
        </svg>
      );

    // ==========================================
    // SERVICE TIER 1: WRENCH (Sterling Silver Precision Artisan)
    // ==========================================
    case 'wrench':
      return (
        <svg viewBox="0 0 32 32" fill="none" xmlns="http://www.w3.org/2000/svg" className={className} aria-hidden="true">
          <defs>
            <linearGradient id="artisan-silver" x1="4" y1="4" x2="28" y2="28" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#F8FAFC" />
              <stop offset="40%" stopColor="#CBD5E1" />
              <stop offset="100%" stopColor="#475569" />
            </linearGradient>
          </defs>
          <path
            d="M26.5 9.5C25.5 6.5 22.5 4.5 19 4.5C16.5 4.5 14.3 5.6 12.8 7.4L18.2 12.8L12.8 18.2L7.4 12.8C5.6 14.3 4.5 16.5 4.5 19C4.5 22.5 6.5 25.5 9.5 26.5L14.5 21.5L21.5 14.5L26.5 9.5Z"
            fill="url(#artisan-silver)"
            stroke="#94A3B8"
            strokeWidth="1"
            strokeLinejoin="round"
          />
          <circle cx="20.5" cy="8.5" r="2.5" fill="#0F172A" />
          <path d="M10 22L22 10" stroke="#F1F5F9" strokeWidth="1.2" strokeLinecap="round" />
        </svg>
      );

    // ==========================================
    // SERVICE TIER 2: PAINTBRUSH (Polished Platinum Studio)
    // ==========================================
    case 'paintbrush':
      return (
        <svg viewBox="0 0 32 32" fill="none" xmlns="http://www.w3.org/2000/svg" className={className} aria-hidden="true">
          <defs>
            <linearGradient id="brush-plat" x1="5" y1="5" x2="27" y2="27" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#FFFFFF" />
              <stop offset="45%" stopColor="#E2E8F0" />
              <stop offset="100%" stopColor="#64748B" />
            </linearGradient>
            <linearGradient id="bristle-accent" x1="16" y1="4" x2="26" y2="14" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#38BDF8" />
              <stop offset="100%" stopColor="#0284C7" />
            </linearGradient>
          </defs>
          {/* Brush Tip / Bristles */}
          <path d="M22 4C19 4 16 6 15 9L18 12L25 9C27 7 26 4 22 4Z" fill="url(#bristle-accent)" stroke="#E0F2FE" strokeWidth="0.8" />
          {/* Metal Ferrule */}
          <path d="M15 9L11 13L14 16L18 12L15 9Z" fill="url(#brush-plat)" stroke="#F8FAFC" strokeWidth="0.8" />
          {/* Luxury Sculpted Handle */}
          <path d="M11 13L5 25C4.5 26 5.5 27 6.5 26.5L18.5 20.5L14 16L11 13Z" fill="#334155" stroke="#94A3B8" strokeWidth="0.8" />
          <circle cx="8" cy="23.5" r="1.5" fill="#E2E8F0" />
        </svg>
      );

    // ==========================================
    // SERVICE TIER 3: HARD-HAT (Warm Champagne Gold Master)
    // ==========================================
    case 'hard-hat':
      return (
        <svg viewBox="0 0 32 32" fill="none" xmlns="http://www.w3.org/2000/svg" className={className} aria-hidden="true">
          <defs>
            <linearGradient id="gold-helmet" x1="4" y1="6" x2="28" y2="26" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#FEF08A" />
              <stop offset="35%" stopColor="#F59E0B" />
              <stop offset="75%" stopColor="#B45309" />
              <stop offset="100%" stopColor="#78350F" />
            </linearGradient>
            <linearGradient id="gold-crest" x1="16" y1="4" x2="16" y2="16" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#FFFFFF" />
              <stop offset="100%" stopColor="#FDE68A" />
            </linearGradient>
          </defs>
          {/* Master Helmet Dome */}
          <path d="M6 19C6 11 10.5 7 16 7C21.5 7 26 11 26 19H6Z" fill="url(#gold-helmet)" stroke="#FDE047" strokeWidth="1" />
          {/* Central Reinforced Ridge */}
          <path d="M13.5 7.2C13.5 7.2 14.5 13 14.5 19H17.5C17.5 13 18.5 7.2 18.5 7.2C17.7 7 16.8 6.9 16 6.9C15.2 6.9 14.3 7 13.5 7.2Z" fill="url(#gold-crest)" />
          {/* Extended Protective Brim */}
          <path d="M3 19C3 18.5 3.5 18 4 18H28C28.5 18 29 18.5 29 19C29 20.5 27 22 25 22H7C5 22 3 20.5 3 19Z" fill="#B45309" stroke="#FEF08A" strokeWidth="1" />
          {/* Master Shield Emblem */}
          <circle cx="16" cy="14" r="2" fill="#FEF08A" stroke="#78350F" strokeWidth="0.8" />
        </svg>
      );

    // ==========================================
    // SERVICE TIER 4: BRIEFCASE (Platinum & Frosted Rhodium Executive)
    // ==========================================
    case 'briefcase':
      return (
        <svg viewBox="0 0 32 32" fill="none" xmlns="http://www.w3.org/2000/svg" className={className} aria-hidden="true">
          <defs>
            <linearGradient id="case-plat" x1="4" y1="8" x2="28" y2="27" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#FFFFFF" />
              <stop offset="35%" stopColor="#E2E8F0" />
              <stop offset="70%" stopColor="#94A3B8" />
              <stop offset="100%" stopColor="#475569" />
            </linearGradient>
            <linearGradient id="clasp-gold" x1="14" y1="14" x2="18" y2="20" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#FEF08A" />
              <stop offset="100%" stopColor="#D97706" />
            </linearGradient>
          </defs>
          {/* Case Handle */}
          <path d="M12 9V6.5C12 5.5 12.8 4.5 14 4.5H18C19.2 4.5 20 5.5 20 6.5V9" stroke="#E2E8F0" strokeWidth="1.8" strokeLinecap="round" />
          {/* Main Case Body */}
          <rect x="4" y="9" width="24" height="17" rx="3" fill="url(#case-plat)" stroke="#F8FAFC" strokeWidth="1" />
          {/* Flap & Stitching Line */}
          <path d="M4 14.5L13.5 19C15 19.8 17 19.8 18.5 19L28 14.5" stroke="#CBD5E1" strokeWidth="1.2" fill="none" />
          {/* Executive Gold Lock Clasp */}
          <rect x="14" y="16.5" width="4" height="4.5" rx="1" fill="url(#clasp-gold)" stroke="#FEF08A" strokeWidth="0.8" />
          <circle cx="16" cy="18.5" r="0.7" fill="#451A03" />
        </svg>
      );

    // ==========================================
    // SERVICE TIER 5: SPARKLES (Prismatic Sapphire & Amethyst Stellar)
    // ==========================================
    case 'sparkles':
      return (
        <svg viewBox="0 0 32 32" fill="none" xmlns="http://www.w3.org/2000/svg" className={className} aria-hidden="true">
          <defs>
            <linearGradient id="star-pri" x1="6" y1="4" x2="26" y2="24" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#E0F2FE" />
              <stop offset="30%" stopColor="#38BDF8" />
              <stop offset="70%" stopColor="#818CF8" />
              <stop offset="100%" stopColor="#C084FC" />
            </linearGradient>
            <radialGradient id="star-halo" cx="16" cy="14" r="10" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#A855F7" stopOpacity="0.4" />
              <stop offset="100%" stopColor="#38BDF8" stopOpacity="0" />
            </radialGradient>
          </defs>
          {/* Radiant Aura */}
          <circle cx="16" cy="14" r="11" fill="url(#star-halo)" />
          {/* Major 4-Point Prismatic Diamond Star */}
          <path
            d="M16 3C16 9 19 12 25 12C19 12 16 15 16 21C16 15 13 12 7 12C13 12 16 9 16 3Z"
            fill="url(#star-pri)"
            stroke="#FFFFFF"
            strokeWidth="0.8"
          />
          {/* Minor Satellite Star (Top Right) */}
          <path
            d="M25 18C25 20.5 26.2 21.8 28.5 21.8C26.2 21.8 25 23 25 25.5C25 23 23.8 21.8 21.5 21.8C23.8 21.8 25 20.5 25 18Z"
            fill="#FDE047"
            stroke="#FEF08A"
            strokeWidth="0.5"
          />
          {/* Minor Satellite Star (Bottom Left) */}
          <path
            d="M8 21C8 22.8 8.8 23.6 10.5 23.6C8.8 23.6 8 24.5 8 26.5C8 24.5 7.2 23.6 5.5 23.6C7.2 23.6 8 22.8 8 21Z"
            fill="#38BDF8"
          />
          <circle cx="16" cy="12" r="1.5" fill="#FFFFFF" />
        </svg>
      );

    // ==========================================
    // SERVICE TIER 6: SCISSORS (Sovereign Imperial Gold Royal Shears)
    // ==========================================
    case 'scissors':
      return (
        <svg viewBox="0 0 32 32" fill="none" xmlns="http://www.w3.org/2000/svg" className={className} aria-hidden="true">
          <defs>
            <linearGradient id="shears-gold" x1="4" y1="4" x2="28" y2="28" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#FEF08A" />
              <stop offset="30%" stopColor="#F59E0B" />
              <stop offset="70%" stopColor="#D97706" />
              <stop offset="100%" stopColor="#78350F" />
            </linearGradient>
            <linearGradient id="blade-rhod" x1="16" y1="6" x2="28" y2="18" gradientUnits="userSpaceOnUse">
              <stop offset="0%" stopColor="#FFFFFF" />
              <stop offset="50%" stopColor="#E2E8F0" />
              <stop offset="100%" stopColor="#94A3B8" />
            </linearGradient>
          </defs>
          {/* Twin Gilded Sovereign Bow Handles */}
          <circle cx="9" cy="22.5" r="4.5" fill="none" stroke="url(#shears-gold)" strokeWidth="2.2" />
          <circle cx="23" cy="22.5" r="4.5" fill="none" stroke="url(#shears-gold)" strokeWidth="2.2" />
          {/* Polished Rhodium Precision Blades */}
          <path d="M12 19L24 6L21 4.5L9 18L12 19Z" fill="url(#blade-rhod)" stroke="#CBD5E1" strokeWidth="0.6" />
          <path d="M20 19L8 6L11 4.5L23 18L20 19Z" fill="url(#blade-rhod)" stroke="#CBD5E1" strokeWidth="0.6" />
          {/* Sovereign Gem Pivot Pivot */}
          <circle cx="16" cy="14" r="2.2" fill="url(#shears-gold)" stroke="#FEF08A" strokeWidth="0.8" />
          <circle cx="16" cy="14" r="1" fill="#DC2626" />
        </svg>
      );

    default:
      // Fallback: Elegant verified shield
      return (
        <svg viewBox="0 0 32 32" fill="none" xmlns="http://www.w3.org/2000/svg" className={className} aria-hidden="true">
          <path d="M16 4L26 8V16C26 22 21.5 26.5 16 28C10.5 26.5 6 22 6 16V8L16 4Z" fill="#10B981" fillOpacity="0.2" stroke="#10B981" strokeWidth="1.5" />
          <path d="M11 16L14.5 19.5L21 13" stroke="#10B981" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
        </svg>
      );
  }
}
