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

const digits = (value: string) => String(value ?? '').replace(/\\D/g, '');
const normalizeDialCode = (value: string) => {
  const numericCode = digits(value);
  return numericCode ? `+${numericCode}` : '';
};

export function InternationalPhoneInput({ id, value, onChange, countryCode, name, 'aria-invalid': invalid }: Props) {
  const { data } = useLocationReference();
  const countries = data?.countries ?? [];
  const [selectedCountry, setSelectedCountry] = useState('');
  const initialized = useRef(false);
  const previousCountry = useRef(countryCode);
  const options = useMemo(
    () => countries.filter((country) => normalizeDialCode(country.dialing_code ?? country.phone_code ?? '')),
    [countries],
  );
  const activeCountry = options.find((country) => country.code === selectedCountry);
  const dialCode = normalizeDialCode(activeCountry?.dialing_code ?? activeCountry?.phone_code ?? '');

  useEffect(() => {
    if (!options.length || initialized.current) return;
    const byProfileCountry = options.find((country) => country.code?.toUpperCase() === countryCode?.toUpperCase());
    const byExistingNumber = [...options]
      .sort((a, b) => digits(b.dialing_code ?? b.phone_code ?? '').length - digits(a.dialing_code ?? a.phone_code ?? '').length)
      .find((country) => value.startsWith(normalizeDialCode(country.dialing_code ?? country.phone_code ?? '')));
    const initial = byProfileCountry ?? byExistingNumber ?? options[0];
    setSelectedCountry(initial.code);
    initialized.current = true;
    const existingCode = byExistingNumber
      ? normalizeDialCode(byExistingNumber.dialing_code ?? byExistingNumber.phone_code ?? '')
      : '';
    const initialCode = normalizeDialCode(initial.dialing_code ?? initial.phone_code ?? '');
    if (initialCode && existingCode && initialCode !== existingCode) {
      const national = digits(value.slice(existingCode.length)).replace(/^0+/, '');
      if (national) onChange(initialCode + national);
    }
  }, [options, countryCode, value, onChange]);

  useEffect(() => {
    if (!initialized.current || previousCountry.current === countryCode) return;
    previousCountry.current = countryCode;
    const next = options.find((country) => country.code?.toUpperCase() === countryCode?.toUpperCase());
    if (!next) return;
    const nextCode = normalizeDialCode(next.dialing_code ?? next.phone_code ?? '');
    if (!nextCode) return;
    const currentCode = dialCode && value.startsWith(dialCode) ? dialCode : '';
    const national = currentCode ? value.slice(currentCode.length) : value.replace(/^\\+/, '');
    setSelectedCountry(next.code);
    if (national && value !== nextCode + national) onChange(nextCode + digits(national));
  }, [countryCode, options, dialCode, value, onChange]);

  const nationalNumber = dialCode && value.startsWith(dialCode)
    ? value.slice(dialCode.length)
    : value.replace(/^\\+/, '');

  const updateCountry = (code: string) => {
    const next = options.find((country) => country.code === code);
    if (!next) return;
    const nextCode = normalizeDialCode(next.dialing_code ?? next.phone_code ?? '');
    const national = dialCode && value.startsWith(dialCode) ? value.slice(dialCode.length) : value;
    setSelectedCountry(code);
    onChange(nextCode + digits(national).replace(/^0+/, ''));
  };

  return (
    <div className="grid grid-cols-[minmax(112px,0.42fr)_1fr] gap-2">
      <select
        aria-label="Country calling code"
        value={selectedCountry}
        onChange={(event) => updateCountry(event.target.value)}
        className="h-10 w-full min-w-0 rounded-md border bg-card px-2 text-sm"
      >
        <option value="">Select code</option>
        {options.map((country) => {
          const code = normalizeDialCode(country.dialing_code ?? country.phone_code ?? '');
          return <option key={country.code} value={country.code}>{country.name} ({code})</option>;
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
