"""Read-only and denied anonymous runtime checks. Never creates fixtures.
Run with the managed server SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY environment.
This does not certify signed-in role isolation, transitions or concurrency.
"""
import os
import requests

base = os.environ['SUPABASE_URL'].rstrip('/') + '/rest/v1/'
headers = {'apikey': os.environ['SUPABASE_PUBLISHABLE_KEY']}

def denied(name, method, path, payload=None):
    response = requests.request(method, base + path, headers=headers, json=payload, timeout=20)
    assert response.status_code in (401, 403), (name, response.status_code)
    print('PASS:', name)

response = requests.get(base + 'listings?select=amount,price_ngn,currency_code,status', headers=headers, timeout=20)
assert response.status_code == 200
rows = response.json()
assert rows, 'Requires at least one existing published listing'
assert all(r['amount'] == r['price_ngn'] and r['status'] == 'published' for r in rows)
print('PASS: public published amounts preserved:', len(rows))
for table in ('cart_items', 'notifications', 'verification_requests', 'verification_history', 'seller_subscriptions', 'subscription_history', 'addresses', 'service_requests'):
    response = requests.get(base + table + '?select=*', headers=headers, timeout=20)
    assert response.status_code in (200, 401, 403), (table, response.status_code)
    if response.status_code == 200:
        assert response.json() == [], 'Anonymous private rows leaked: ' + table
    print('PASS: anonymous private rows hidden ' + table)
denied('anonymous verification review', 'POST', 'rpc/review_verification', {
    'p_request': '00000000-0000-0000-0000-000000000000', 'p_decision': 'approved', 'p_reason': 'access probe'})
denied('anonymous subscription grant', 'POST', 'rpc/admin_subscription_change', {
    'p_seller': '00000000-0000-0000-0000-000000000000', 'p_plan': '00000000-0000-0000-0000-000000000000',
    'p_expires': '2099-01-01T00:00:00Z', 'p_reason': 'access probe'})