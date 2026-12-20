import React from 'react';

interface TunerSliderProps {
  value: number;
  min: number;
  max: number;
  step?: number;
  ariaLabel: string;
  onValueChange: (nextValue: number) => void;
  disabled?: boolean;
  trackClassName?: string;
}

/**
 * Shared accessible range slider with an orange continuous progress fill track
 * aligned to the thumb center across desktop and mobile viewports.
 */
export function TunerSlider({
  value,
  min,
  max,
  step = 1,
  ariaLabel,
  onValueChange,
  disabled = false,
  trackClassName = 'bg-white/15',
}: TunerSliderProps) {
  const safeSpan = max - min;
  const clampedValue = Math.min(max, Math.max(min, value));
  const percent = safeSpan > 0 ? Math.min(100, Math.max(0, ((clampedValue - min) / safeSpan) * 100)) : 0;

  return (
    <div className="relative flex h-9 w-full items-center select-none touch-pan-y">
      {/* Base rail */}
      <div
        aria-hidden="true"
        className={`relative h-2 w-full overflow-hidden rounded-full ${trackClassName}`}
      >
        {/* Filled orange progress track */}
        <div
          data-testid="slider-progress-fill"
          style={{ width: `${percent}%` }}
          className="h-full rounded-full bg-gradient-to-r from-orange-500 to-amber-500"
        />
      </div>

      {/* Circular thumb aligned strictly to progress percentage across 20px thumb bounds */}
      <div
        data-testid="slider-thumb"
        aria-hidden="true"
        style={{ left: `calc(${percent}% - ${(percent / 100) * 20}px)` }}
        className={`pointer-events-none absolute size-5 rounded-full bg-orange-500 ring-4 ring-orange-500/25 shadow-md ${
          disabled ? 'opacity-50' : ''
        }`}
      />

      {/* Native accessible range input overlay */}
      <input
        type="range"
        aria-label={ariaLabel}
        min={min}
        max={max}
        step={step}
        disabled={disabled}
        value={clampedValue}
        onChange={(e) => onValueChange(Number(e.target.value))}
        className="absolute inset-0 z-10 h-full w-full cursor-pointer opacity-0 disabled:cursor-not-allowed"
      />
    </div>
  );
}
