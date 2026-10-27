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

const digits = (value: string) => value.replace(/\D/g, '');
const prefix = (value: string) => '+' + digits(value);

export function InternationalPhoneInput({ id, value, onChange, countryCode, name, 'aria-invalid': invalid }: Props) {
  const { data } = useLocationReference();
  const countries = data?.countries ?? [];
  const [dialCode, setDialCode] = useState('');
  const previousDial = useRef('');
  const initialized = useRef(false);
  const options = useMemo(() => countries.filter((c) => c.phone_code), [countries]);

  useEffect(() => {
    if (!countries.length) return;
    const selected = prefix(countries.find((c) => c.code === countryCode)?.phone_code ?? '');
    const existing = [...options].sort((a, b) => digits(b.phone_code).length - digits(a.phone_code).length)
      .map((c) => prefix(c.phone_code)).find((code) => value.startsWith(code)) ?? '';
    if (!initialized.current) {
      const initial = selected || existing;
      setDialCode(initial);
      previousDial.current = initial;
      initialized.current = true;
      if (selected && existing && selected !== existing) {
        const national = value.slice(existing.length);
        if (national) onChange(selected + digits(national).replace(/^0+/, ''));
      }
      return;
    }
    if (selected && selected !== previousDial.current) {
      const national = value.startsWith(previousDial.current) ? value.slice(previousDial.current.length) :
        existing ? value.slice(existing.length) : digits(value);
      setDialCode(selected);
      previousDial.current = selected;
      if (national) onChange(selected + digits(national).replace(/^0+/, ''));
    }
  }, [countryCode, countries, value, options, onChange]);

  const national = value.startsWith(dialCode) ? value.slice(dialCode.length) : value.replace(/^\+/, '');
  const updateDial = (next: string) => {
    const local = value.startsWith(dialCode) ? value.slice(dialCode.length) : digits(value);
    const clean = prefix(next);
    setDialCode(clean);
    previousDial.current = clean;
    onChange(clean + digits(local).replace(/^0+/, ''));
  };

  return (
    <div className="grid grid-cols-[minmax(112px,0.42fr)_1fr] gap-2">
      <select aria-label="Country calling code" value={dialCode}
        onChange={(event) => updateDial(event.target.value)}
        className="h-10 w-full min-w-0 rounded-md border bg-card px-2 text-sm">
        {!dialCode && <option value="">Code</option>}
        {options.map((country) => <option key={country.code} value={prefix(country.phone_code)}>
          {country.name} ({prefix(country.phone_code)})
        </option>)}
      </select>
      <Input id={id} type="tel" inputMode="tel" autoComplete="tel-national"
        value={digits(national)}
        onChange={(event) => onChange(dialCode + digits(event.target.value).replace(/^0+/, ''))}
        placeholder="Phone number" aria-invalid={invalid} />
      {name && <input type="hidden" name={name} value={value} />}
    </div>
  );
}
