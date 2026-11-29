import { useEffect, useMemo, useRef, useState } from 'react';
import { Input } from '@/components/ui/input';
import { useLocationReference } from '@/components/LocationSelector';

type Props = {
  id: string;
  value: string;
  onChange: (value: string) => void;
  countryCode?: string;
  name?: string;
  'aria-invalid'?: boolean;
};

// Country data may contain values such as "+86", "++86", or "86".
// Always normalize to digits first, then add exactly one leading plus.
const digits = (value: string) => String(value ?? '').replace(/\D/g, '');
const normalizeDialCode = (value: string) => {
  const numericCode = digits(value);
  return numericCode ? `+${numericCode}` : '';
};

export function InternationalPhoneInput({ id, value, onChange, countryCode, name, 'aria-invalid': invalid }: Props) {
  const { data } = useLocationReference();
  const countries = data?.countries ?? [];
  const [dialCode, setDialCode] = useState('');
  const initialized = useRef(false);
  const previousCountry = useRef(countryCode);
  const options = useMemo(
    () => countries.filter((country) => normalizeDialCode(country.dialing_code ?? country.phone_code ?? "")),
    [countries],
  );

  // Prefer the seller's country as the initial selection. If the saved phone
  // already has a calling code, detect the longest matching code instead.
  useEffect(() => {
    if (!options.length || initialized.current) return;

    const selected = normalizeDialCode(
      countries.find((country) => country.code === countryCode)?.dialing_code ?? countries.find((country) => country.code === countryCode)?.phone_code ?? '',
    );
    const existing = [...options]
      .sort((a, b) => digits(b.dialing_code ?? b.phone_code ?? "").length - digits(a.dialing_code ?? a.phone_code ?? "").length)
      .map((country) => normalizeDialCode(country.dialing_code ?? country.phone_code ?? ""))
      .find((code) => value.startsWith(code)) ?? '';

    const initial = selected || existing || normalizeDialCode(options[0].dialing_code ?? options[0].phone_code ?? "");
    setDialCode(initial);
    initialized.current = true;

    if (selected && existing && selected !== existing) {
      const nationalNumber = digits(value.slice(existing.length)).replace(/^0+/, '');
      if (nationalNumber) onChange(selected + nationalNumber);
    }
  }, [countries, options, countryCode, value, onChange]);

  // When the profile country changes, follow its canonical dialing prefix while
  // preserving the national digits already entered. Do not rewrite the number
  // merely because the country shares a calling code with another territory.
  useEffect(() => {
    if (!initialized.current || previousCountry.current === countryCode) return;
    previousCountry.current = countryCode;
    const selectedCountry = countries.find((country) => country.code === countryCode);
    const nextCode = normalizeDialCode(selectedCountry?.dialing_code ?? selectedCountry?.phone_code ?? '');
    if (!nextCode) return;
    const oldCode = dialCode && value.startsWith(dialCode) ? dialCode : [...options]
      .sort((a, b) => digits(b.dialing_code ?? b.phone_code ?? '').length - digits(a.dialing_code ?? a.phone_code ?? '').length)
      .map((country) => normalizeDialCode(country.dialing_code ?? country.phone_code ?? ''))
      .find((code) => code && value.startsWith(code)) ?? '';
    const national = oldCode ? value.slice(oldCode.length) : value.replace(/^\+/, '');
    setDialCode(nextCode);
    if (national && value !== nextCode + national) onChange(nextCode + digits(national));
  }, [countryCode, countries, options, dialCode, value, onChange]);

  const nationalNumber = dialCode && value.startsWith(dialCode)
    ? value.slice(dialCode.length)
    : value.replace(/^\+/, '');

  const updateDialCode = (rawCode: string) => {
    const nextDialCode = normalizeDialCode(rawCode);
    const currentNational = dialCode && value.startsWith(dialCode)
      ? value.slice(dialCode.length)
      : value;

    setDialCode(nextDialCode);
    onChange(nextDialCode + digits(currentNational).replace(/^0+/, ''));
  };

  return (
    <div className="grid grid-cols-[minmax(112px,0.42fr)_1fr] gap-2">
      <select
        aria-label="Country calling code"
        value={dialCode}
        onChange={(event) => updateDialCode(event.target.value)}
        className="h-10 w-full min-w-0 rounded-md border bg-card px-2 text-sm"
      >
        {!dialCode && <option value="">Select code</option>}
        {options.map((country) => {
          const code = normalizeDialCode(country.dialing_code ?? country.phone_code ?? "");
          return (
            <option key={country.code} value={code}>
              {country.name} ({code})
            </option>
          );
        })}
      </select>
      <Input
        id={id}
        type="tel"
        inputMode="tel"
        autoComplete="tel-national"
        value={digits(nationalNumber)}
        onChange={(event) => onChange(dialCode + digits(event.target.value).replace(/^0+/, ''))}
        placeholder="Phone number"
        aria-invalid={invalid}
      />
      {name && <input type="hidden" name={name} value={value} />}
    </div>
  );
}
