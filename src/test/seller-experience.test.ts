import { describe, expect, it } from 'vitest';
import { publicMediaUrl } from '@/lib/format';
import { parseDbError } from '@/lib/db-errors';
import {
  filterLocationOptions,
  locationNames,
  selectCityLocation,
  selectCountryLocation,
  selectRegionLocation,
  validateLocationSelection,
  type LocationReferenceData,
} from '@/components/LocationSelector';

const sampleRef: LocationReferenceData = {
  countries: [
    { code: 'NG', name: 'Nigeria', currency_code: 'NGN', phone_code: '+234' },
    { code: 'CN', name: 'China', currency_code: 'CNY', phone_code: '+86' },
    { code: 'US', name: 'United States', currency_code: 'USD', phone_code: '+1' },
  ],
  regions: [
    { id: 'reg-ng-fc', name: 'Federal Capital Territory (FCT)', code: 'FC', country_code: 'NG' },
    { id: 'reg-ng-la', name: 'Lagos', code: 'LA', country_code: 'NG' },
    { id: 'reg-cn-gd', name: 'Guangdong', code: 'GD', country_code: 'CN' },
    { id: 'reg-us-ca', name: 'California', code: 'CA', country_code: 'US' },
  ],
  cities: [
    { id: 'city-ng-abuja', name: 'Abuja', region_id: 'reg-ng-fc' },
    { id: 'd31d3100-c576-4a58-a22d-c45bd9e7fe36', name: 'Dei-Dei', region_id: 'reg-ng-fc' },
    { id: '22b71702-9cb2-4ede-a77f-f2cc7474ca55', name: 'Madala', region_id: 'reg-ng-fc' },
    { id: 'city-ng-ikeja', name: 'Ikeja', region_id: 'reg-ng-la' },
    { id: 'city-cn-sz', name: 'Shenzhen', region_id: 'reg-cn-gd' },
    { id: 'city-us-la', name: 'Los Angeles', region_id: 'reg-us-ca' },
  ],
};

describe('seller experience & onboarding location hierarchy', () => {
  it('requests thumbnail-sized delivery for cards and avatars', () => {
    expect(publicMediaUrl('cloudinary/a/b', 'thumb')).toBe('/media/cloudinary/a/b?size=thumb');
    expect(publicMediaUrl(null, 'card')).toBeNull();
  });

  it('derives city and region names from structured location ids', () => {
    const ref = {
      countries: [],
      regions: [{ id: 'r1', name: 'Lagos', country_code: 'NG' }],
      cities: [{ id: 'c1', name: 'Ikeja', region_id: 'r1' }],
    };
    expect(locationNames(ref as never, { country: 'NG', region: 'r1', city: 'c1' })).toEqual({
      city: 'Ikeja',
      region: 'Lagos',
    });
  });

  it('clears previously selected region and city when country changes', () => {
    const selected = selectCityLocation(
      selectRegionLocation(selectCountryLocation('NG'), 'reg-ng-fc'),
      'reg-ng-fc',
      'city-ng-abuja'
    );
    expect(selected).toEqual({ country: 'NG', region: 'reg-ng-fc', city: 'city-ng-abuja' });

    const afterCountryChange = selectCountryLocation('CN');
    expect(afterCountryChange).toEqual({ country: 'CN', region: '', city: '' });
  });

  it('clears previously selected city when region changes within the same country', () => {
    const initial = { country: 'NG', region: 'reg-ng-fc', city: 'city-ng-abuja' };
    const afterRegionChange = selectRegionLocation(initial, 'reg-ng-la');
    expect(afterRegionChange).toEqual({ country: 'NG', region: 'reg-ng-la', city: '' });
  });

  it('filters location options by name or ISO code while keeping the selected option accessible', () => {
    const ngRegions = sampleRef.regions.filter((r) => r.country_code === 'NG');
    expect(filterLocationOptions(ngRegions, 'fct')).toEqual([sampleRef.regions[0]]);
    expect(filterLocationOptions(ngRegions, 'lagos', 'reg-ng-fc').map((r) => r.id)).toEqual([
      'reg-ng-fc',
      'reg-ng-la',
    ]);
  });

  it('validates complete and matching country -> region -> city selections for NG, CN, and US', () => {
    expect(
      validateLocationSelection(
        { country: 'NG', region: 'reg-ng-fc', city: 'city-ng-abuja' },
        sampleRef,
        sampleRef.cities
      )
    ).toBeNull();
    expect(
      validateLocationSelection(
        { country: 'CN', region: 'reg-cn-gd', city: 'city-cn-sz' },
        sampleRef,
        sampleRef.cities
      )
    ).toBeNull();
    expect(
      validateLocationSelection(
        { country: 'US', region: 'reg-us-ca', city: 'city-us-la' },
        sampleRef,
        sampleRef.cities
      )
    ).toBeNull();
  });

  it('rejects missing or mismatched country, region, and city selections', () => {
    expect(validateLocationSelection({ country: '', region: '', city: '' }, sampleRef)).toBe(
      'Choose your country.'
    );
    expect(validateLocationSelection({ country: 'NG', region: '', city: '' }, sampleRef)).toBe(
      'Choose your state / province / region.'
    );
    expect(validateLocationSelection({ country: 'NG', region: 'reg-ng-fc', city: '' }, sampleRef)).toBe(
      'Choose your city.'
    );
    expect(
      validateLocationSelection(
        { country: 'NG', region: 'reg-cn-gd', city: 'city-cn-sz' },
        sampleRef,
        sampleRef.cities
      )
    ).toBe('Selected state or region does not belong to the chosen country.');
    expect(
      validateLocationSelection(
        { country: 'NG', region: 'reg-ng-fc', city: 'city-ng-ikeja' },
        sampleRef,
        sampleRef.cities
      )
    ).toBe('Selected city does not belong to the chosen state or region.');
  });

  it('maps database location hierarchy guard errors to friendly messages', () => {
    expect(parseDbError(new Error('REGION_COUNTRY_MISMATCH: bad region')).message).toBe(
      'Selected state or region does not belong to the chosen country.'
    );
    expect(parseDbError(new Error('CITY_REGION_MISMATCH: bad city')).message).toBe(
      'Selected city does not belong to the chosen state or region.'
    );
  });

  it('supports independent Dei-Dei and Madala city selections under Nigeria -> FCT', () => {
    const fctCities = sampleRef.cities.filter((c) => c.region_id === 'reg-ng-fc');
    expect(filterLocationOptions(fctCities, 'dei-dei').map((c) => c.name)).toEqual(['Dei-Dei']);
    expect(filterLocationOptions(fctCities, 'madala').map((c) => c.name)).toEqual(['Madala']);
    expect(
      validateLocationSelection(
        { country: 'NG', region: 'reg-ng-fc', city: 'd31d3100-c576-4a58-a22d-c45bd9e7fe36' },
        sampleRef,
        fctCities
      )
    ).toBeNull();
    expect(
      locationNames(sampleRef, {
        country: 'NG',
        region: 'reg-ng-fc',
        city: 'd31d3100-c576-4a58-a22d-c45bd9e7fe36',
      })
    ).toEqual({
      city: 'Dei-Dei',
      region: 'Federal Capital Territory (FCT)',
    });
  });
});
