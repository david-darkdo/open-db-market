"""Live read-only and anonymous-denial checks for the showroom milestone.
Run against the explicitly configured managed environment; never seeds users.
"""
import os
import requests

base = os.environ['SUPABASE_URL'].rstrip('/') + '/rest/v1/'
headers = {'apikey': os.environ['SUPABASE_PUBLISHABLE_KEY']}
for table in ('seller_follows', 'listing_likes'):
    r = requests.get(base + table + '?select=*', headers=headers, timeout=20)
    assert r.status_code in (200, 401, 403), (table, r.status_code)
    if r.status_code == 200:
        assert r.json() == [], 'Anonymous engagement identities leaked'
    print('PASS anonymous identities hidden:', table)

for table in ('catalogue_families', 'categories', 'attribute_definitions'):
    before = requests.get(base + table + '?select=id,is_active&is_active=eq.true&limit=1', headers=headers, timeout=20)
    assert before.status_code == 200 and before.json(), 'Requires an existing active catalogue record'
    record = before.json()[0]
    r = requests.patch(base + table + '?id=eq.' + record['id'], headers={**headers, 'Prefer': 'return=representation'},
                       json={'is_active': False}, timeout=20)
    assert r.status_code in (200, 401, 403), (table, r.status_code)
    if r.status_code == 200:
        assert r.json() == [], 'Anonymous mutation returned a modified row'
    after = requests.get(base + table + '?select=id,is_active&id=eq.' + record['id'], headers=headers, timeout=20)
    assert after.status_code == 200 and after.json() == [record], 'Anonymous user changed catalogue data'
    print('PASS anonymous taxonomy mutation denied:', table)

r = requests.post(base + 'rpc/update_showroom_profile', headers=headers, json={
    'p_seller': '00000000-0000-0000-0000-000000000000', 'p_name': 'Access probe',
    'p_bio': '', 'p_whatsapp': '+8613800000000', 'p_country': 'CN'}, timeout=20)
assert r.status_code in (401, 403), r.status_code
print('PASS anonymous profile editing denied')

r = requests.post(base + 'rpc/search_directory', headers=headers,
                  json={'p_query': 'wichteh', 'p_kind': 'seller'}, timeout=20)
assert r.status_code == 200, r.status_code
assert any('wichtech' in row['title'].lower() for row in r.json()), 'Known seller typo did not match'
print('PASS live fuzzy seller discovery')

session = os.environ.get('LOVABLE_BROWSER_SUPABASE_SESSION_JSON')
if session:
    import json
    signed_headers = {**headers, 'Authorization': 'Bearer ' + json.loads(session)['access_token']}
    response = requests.post(base + 'rpc/update_showroom_profile', headers=signed_headers, json={
        'p_seller': '00000000-0000-0000-0000-000000000000', 'p_name': 'Access probe',
        'p_bio': '', 'p_whatsapp': '+8613800000000', 'p_country': 'CN'}, timeout=20)
    assert response.status_code == 403, 'Signed-in non-owner profile call was not denied'
    print('PASS signed-in non-owner profile editing denied')