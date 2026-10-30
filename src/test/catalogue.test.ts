import { describe, expect, it } from 'vitest';
import { applicableAttributes, attributeError, validFamily } from '@/lib/catalogue';
const attr = { id:'a', category_id:'tiles', subcategory_id:null, family_id:null, is_active:true, is_required:true, data_type:'number', options:null, min_value:1, max_value:120 };
describe('catalogue relationships', () => {
  it('selects category attributes and matching subcategory only', () => {
    expect(applicableAttributes([attr,{...attr,id:'b',subcategory_id:'floor'},{...attr,id:'c',subcategory_id:'wall'}],'tiles','floor').map(a=>a.id)).toEqual(['a','b']);
  });
  it('resolves family attributes by family_id even if their duplicated subcategory reference is stale', () => {
    const familyAttr = {...attr,id:'family-1',subcategory_id:'old-subcategory',family_id:'family-a'};
    expect(applicableAttributes([familyAttr],'tiles','roofing','family-a').map(a=>a.id)).toEqual(['family-1']);
    expect(applicableAttributes([familyAttr],'tiles','roofing','family-b')).toEqual([]);
    expect(applicableAttributes([familyAttr],'tiles','roofing','')).toEqual([]);
  });
  it('excludes inactive attributes', () => { expect(applicableAttributes([{...attr,is_active:false}],'tiles','')).toEqual([]); });
  it('requires family category and subcategory to match', () => { expect(validFamily({category_id:'tiles',subcategory_id:'floor',is_active:true},'tiles','wall')).toBe(false); expect(validFamily({category_id:'tiles',subcategory_id:'floor',is_active:true},'tiles','floor')).toBe(true); });
  it('rejects out of range numeric values',()=>{expect(attributeError(attr,'121')).toBe('Value is outside the permitted range.');expect(attributeError(attr,'120')).toBeNull();});
  it('rejects arbitrary select options',()=>{expect(attributeError({...attr,data_type:'select',options:['White','Black']},'Green')).toBe('Choose a listed option.');});
  it('allows incomplete drafts without bypassing typed validation',()=>{expect(attributeError(attr,'')).toBeNull();expect(attributeError(attr,'not a number')).not.toBeNull();});
});