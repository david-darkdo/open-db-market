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

const digits = (value: string) => value.replace(/\\D/g, '');
const prefix = (value: string) => '+' + digits(value);

export function InternationalPhoneInput({ id, value, onChange, countryCode, name, 'aria-invalid': invalid }: Props) {
  const { data } = useLocationReference();
  const countries = data?.countries ?? [];
  const [dialCode, setDialCode] = useState('');
  const userChangedCode = useRef(false);
  const initialized = useRef(false);
  const options = useMemo(() => countries.filter((c) => c.phone_code), [countries]);

  // Use the profile country as the initial suggestion only. Once a user chooses
  // another calling code, location changes and rerenders must not override it.
  useEffect(() => {
    if (!countries.length || initialized.current) return;
    const selected = prefix(countries.find((c) => c.code === countryCode)?.phone_code ?? '');
    const existing = [...options]
      .sort((a, b) => digits(b.phone_code).length - digits(a.phone_code).length)
      .map((c) => prefix(c.phone_code))
      .find((code) => value.startsWith(code)) ?? '';
    const initial = selected || existing || prefix(options[0]?.phone_code ?? '');
    setDialCode(initial);
    initialized.current = true;
    if (selected && existing && selected !== existing) {
      const national = digits(value.slice(existing.length)).replace(/^0+/, '');
      if (national) onChange(selected + national);
    }
  }, [countries, options, countryCode, value, onChange]);

  const national = dialCode && value.startsWith(dialCode)
    ? value.slice(dialCode.length)
    : value.replace(/^\\+/, '');

  const updateDial = (next: string) => {
    const local = dialCode && value.startsWith(dialCode)
      ? value.slice(dialCode.length)
      : digits(value);
    const clean = prefix(next);
    userChangedCode.current = true;
    setDialCode(clean);
    onChange(clean + digits(local).replace(/^0+/, ''));
  };

  return (
    <div className="grid grid-cols-[minmax(112px,0.42fr)_1fr] gap-2">
      <select
        aria-label="Country calling code"
        value={dialCode}
        onChange={(event) => updateDial(event.target.value)}
        className="h-10 w-full min-w-0 rounded-md border bg-card px-2 text-sm"
      >
        {!dialCode && <option value="">Select code</option>}
        {options.map((country) => (
          <option key={country.code} value={prefix(country.phone_code)}>
            {country.name} ({prefix(country.phone_code)})
          </option>
        ))}
      </select>
      <Input
        id={id}
        type="tel"
        inputMode="tel"
        autoComplete="tel-national"
        value={digits(national)}
        onChange={(event) => onChange(dialCode + digits(event.target.value).replace(/^0+/, ''))}
        placeholder="Phone number"
        aria-invalid={invalid}
      />
      {name && <input type="hidden" name={name} value={value} />}
    </div>
  );
}
