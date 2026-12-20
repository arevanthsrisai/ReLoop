"""Judging-only freight extension. Apply freight.sql first. Never run seed.py.

From reloop_server: uv run --no-project --with bcrypt --with 'psycopg[binary]' python tool/freight_seed.py --apply-judging
Requires NEON_URL (direct endpoint, TLS), DEMO_OWNER and DEMO_PASSWORD in the
protected process environment. Default: offline rehearsal, ignores all three.
Login aliases: freight.{home,collector,mill,van,truck}@test.com. Reruns never
reset passwords, inventory, approvals or trips. Leave records in place on rollback.
"""
import json
import os
import secrets
import sys
from typing import Any

import bcrypt
import psycopg
from psycopg.conninfo import conninfo_to_dict

HOST = 'ep-flat-tooth-bg5u9dha.c-9.eu-central-1.aws.neon.tech'
TAG = 'judging-freight-v1'


def fixture(start, password):
    if not (8 <= len(password) <= 64 and password.strip() == password
            and password.isascii() and password.isprintable()):
        raise ValueError('Provide 8-64 printable ASCII characters, no outer spaces')
    ids = iter(range(start, start + 256))
    people, records = [], []

    def actor(alias, name, role, area, lat, lng, **extra) -> dict[str, Any]:
        person = dict(id=next(ids), email=f'freight.{alias}@test.com', name=name,
                      role=role, location=area + ', Hyderabad', judgingOnly=True,
                      freightSeed=TAG, geo=dict(lat=lat, lng=lng, locality=area,
                                                city='Hyderabad', state='Telangana'),
                      password=bcrypt.hashpw(password.encode(), bcrypt.gensalt(10)).decode(),
                      **extra)
        people.append(person)
        return person

    home = actor('home', 'Uma Residency', 'Household', 'Kukatpally', 17.4849, 78.4138)
    collector = actor('collector', 'Metro Sorting Yard', 'Collector', 'Moosapet', 17.4682, 78.4326)
    mill = actor('mill', 'Deccan Fibre Works', 'Industry', 'Jeedimetla', 17.515, 78.448)
    van = actor('van', 'Bala Cargo', 'Transporter', 'Balanagar', 17.4694, 78.448,
                phone='0000000101', vehicle='Covered mini truck', vehicleCapacity=750,
                volume=4200, radius=35, materials=['Paper & Cardboard', 'Textiles'],
                pricing='Per km', rate=32, available=True)
    truck = actor('truck', 'Kiran Logistics', 'Transporter', 'Kukatpally', 17.4849, 78.4138,
                  phone='0000000102', vehicle='Box truck', vehicleCapacity=1500,
                  volume=8500, radius=60, materials=['Paper & Cardboard', 'Textiles'],
                  pricing='Fixed', rate=460, available=True)

    def add(kind, person, **fields):
        row = dict(id=next(ids), owner=person['id'], name=person['name'], scope=-26,
                   demo=True, freightSeed=TAG, region='HYD', unit='kg',
                   location=fields.pop('location', person['location']),
                   geo=fields.pop('geo', person['geo']), **fields)
        if kind in ('supplies', 'demands'):
            row['sellerRole'] = person['role']
        if kind == 'demands':
            row['buyerRole'] = person['role']
        records.append((kind, row))
        return row

    def exchange(method, buyer, lots, litres, km, *, confirmed=False, payer='buyer'):
        booked = method == 'ReLoop'
        price = 12
        material = 'Paper & Cardboard'
        kg = sum(q for _, q in lots)
        parts = []
        for seller, q in lots:
            lot = add('supplies', seller, material=material, price=price, quality='Sorted',
                      intent='Sell', listingTitle='Dry flattened corrugated cartons',
                      image='box', originalKg=q, kg=0 if confirmed else q)
            parts.append({**{k: lot[k] for k in ('id', 'owner', 'name', 'location', 'geo',
                                                'price', 'quality', 'intent')}, 'kg': q})
        budget = 460 if booked else 0
        demand = add('demands', buyer, material=material, price=18, originalKg=kg,
                     kg=0 if confirmed else kg, minQuality='Sorted', deliveryMethod=method,
                     budget=budget, volume=litres, description='Dry cartons for baling')
        quotes = []
        approved = []
        if booked:
            quotes = [dict(carrier=p['id'], name=p['name'], vehicle=p['vehicle'], cost=c)
                      for p, c in [(van, km * van['rate']), (truck, truck['rate'])]]
        fields: dict[str, Any] = dict(material=material, price=price, kg=kg,
                      buyerId=buyer['id'], buyerName=buyer['name'], distanceSource='Demo estimate',
                      demandId=demand['id'], parts=parts, volume=litres, deliveryMethod=method,
                      payer=payer, cost=budget, km=km)
        carrier = van if booked else buyer if method == 'Buyer pickup' else lots[0][0]
        if confirmed:
            if booked:
                fields.update(carrier=carrier['id'], cost=quotes[0]['cost'])
            approved = sorted({buyer['id'], carrier['id'], *(p['owner'] for p in parts)})
        request = add('offers', buyer, freight=True, revision=1 + len(quotes) + len(approved) + int(booked and confirmed),
                      quotes=quotes,
                      approved=approved, status='Confirmed' if confirmed else 'Open', **fields)
        if not confirmed:
            return
        trip_id = -1 if method == 'Buyer pickup' else -2
        manifest = [dict(p, freightShare=0) for p in parts]
        order = add('orders', buyer, **{**fields, 'carrier': carrier['id'], 'parts': manifest},
                    jobId=request['id'], tripId=trip_id, secureHandoff=True,
                    trip=carrier['name'] if booked else method, solo=0,
                    status='Delivered', plannedMethod='Recycle',
                    acceptedAt='2026-12-14T03:30:00Z', collectedAt='2026-12-14T04:30:00Z',
                    deliveredAt='2026-12-14T05:30:00Z', updated='2026-12-14T05:30:00Z')
        request['orderId'] = order['id']

    exchange('Buyer pickup', collector, [(home, 25)], 230, 4, confirmed=True)
    exchange('Seller delivery', mill, [(collector, 95)], 560, 9, confirmed=True, payer='supplier')
    exchange('ReLoop', mill, [(collector, 220)], 1350, 10, confirmed=True)
    exchange('Buyer pickup', collector, [(home, 18)], 160, 4)
    exchange('Seller delivery', mill, [(collector, 115)], 720, 9, payer='supplier')
    exchange('ReLoop', mill, [(home, 40), (collector, 180)], 1550, 13)
    return people, records


# The store can replace workspace metadata on city snapshots. Keep the manifest
# in a non-editable field on a NEW judging account instead, not the host.
def manifest(db):
    row = db.execute("""SELECT body->'freightManifest' FROM public.rl_person
        WHERE email='freight.home@test.com' AND body->>'freightSeed'=%s""", (TAG,)).fetchone()
    return row[0] if row else None


def verify(db, marker):
    if not marker:
        raise RuntimeError('Missing judging manifest')
    users, rows = marker['people'], marker['records']
    people = db.execute("""SELECT id FROM public.rl_person WHERE body->>'freightSeed'=%s
        AND body @> '{"judgingOnly":true}' AND NOT body ? 'demoFixture' ORDER BY id""",
                        (TAG,)).fetchall()
    records = db.execute("""SELECT id FROM public.rl_record WHERE scope=-26
        AND body->>'freightSeed'=%s ORDER BY id""", (TAG,)).fetchall()
    linked = db.execute("""SELECT count(*) FROM public.reloop_freight_trips t
        JOIN public.rl_record o ON o.id=t.order_id AND o.scope=t.scope
        WHERE t.scope=-26 AND o.body->>'freightSeed'=%s AND t.status='Delivered'
          AND t.kg=(SELECT sum(a.kg) FROM public.rl_allocation a
                    WHERE a.scope=t.scope AND a.order_id=t.order_id)""", (TAG,)).fetchone()
    if (linked != (3,) or len(users) != 5 or len(rows) != 22 or [x[0] for x in people] != users
            or [x[0] for x in records] != rows):
        raise RuntimeError('Incomplete judging extension; investigate without reseeding')


def provision(db, owner, password):
    db.execute("SET LOCAL lock_timeout='5s'")
    locked = db.execute("""SELECT w.scope FROM public.rl_workspace w
        JOIN public.rl_control c ON c.id=1 AND c.enabled
        JOIN public.rl_person p ON p.id=(c.meta->'judging26'->>'host')::bigint
        WHERE w.scope=-26 AND p.email=%s AND p.body->>'role'='Household'
        AND (SELECT seqincrement FROM pg_sequence WHERE seqrelid='public.rl_block'::regclass)=256
        FOR UPDATE OF w FOR SHARE OF c,p""", (owner.lower(),)).fetchone()
    if not locked:
        raise RuntimeError('Expected enabled judging workspace, host and ID allocator')
    marker = manifest(db)
    if marker is not None:
        verify(db, marker)
        return False
    if db.execute("""SELECT 1 FROM public.rl_record WHERE scope=-26
            AND body->>'freightSeed'=%s UNION ALL SELECT 1 FROM public.rl_person
            WHERE body->>'freightSeed'=%s LIMIT 1""", (TAG, TAG)).fetchone():
        raise RuntimeError('Missing marker; refuse to duplicate existing data')
    start = db.execute("SELECT nextval('public.rl_block')").fetchone()[0]
    people, records = fixture(start, password)
    marker = dict(people=[u['id'] for u in people], records=[x['id'] for _, x in records])
    people[0]['freightManifest'] = marker
    # Unique email and ID constraints abort the transaction on any collision.
    db.execute("""INSERT INTO public.rl_person(id,body)
        SELECT (p->>'id')::bigint,p FROM jsonb_array_elements(%s::jsonb) p""",
               (json.dumps(people),))
    db.execute("""INSERT INTO public.rl_record(id,scope,kind,body)
        SELECT (r->1->>'id')::bigint,-26,r->>0,r->1 FROM jsonb_array_elements(%s::jsonb) r""",
               (json.dumps(records),))
    db.execute("""INSERT INTO public.rl_allocation(scope,order_id,listing_id,kg)
        SELECT scope,id,(p->>'id')::bigint,(p->>'kg')::int FROM public.rl_record
        CROSS JOIN LATERAL jsonb_array_elements(body->'parts') p
        WHERE scope=-26 AND kind='orders' AND body->>'freightSeed'=%s""", (TAG,))
    verify(db, manifest(db))
    counts = db.execute("""SELECT count(*),count(DISTINCT delivery_method),
        count(*) FILTER (WHERE f.status='Open'), count(order_id)
        FROM public.reloop_freight f JOIN public.rl_record r USING(scope,id)
        WHERE f.scope=-26 AND r.body->>'freightSeed'=%s""", (TAG,)).fetchone()
    if counts != (6, 3, 3, 3):
        raise RuntimeError('Unexpected freight records')
    return True


def main():
    if len(sys.argv) == 1:
        password = secrets.token_urlsafe(24)
        people, records = fixture(1000000, password)
        state = {'users': people, 'next': 1000256, 'judging26': {'host': 1},
                 'hyderabadV1:-26': True, 'password': password}
        for kind, row in records:
            state.setdefault(kind, []).append(row)
        # Only synthetic data goes to the verifier. Never emit real credentials.
        import subprocess
        subprocess.run(['dart.bat' if os.name == 'nt' else 'dart', 'run', 'tool/freight_check.dart'],
                       input=json.dumps(state).encode(), check=True)
        return
    if sys.argv[1:] != ['--apply-judging']:
        raise SystemExit('Run without arguments to rehearse or --apply-judging to provision')
    try:
        cfg = conninfo_to_dict(os.environ['NEON_URL'])
    except psycopg.Error:
        raise SystemExit('Invalid database connection settings') from None
    if (cfg.get('host') != HOST or cfg.get('dbname') != 'neondb'
            or cfg.get('port', '5432') != '5432' or 'hostaddr' in cfg or 'service' in cfg
            or os.getenv('PGHOSTADDR') or os.getenv('PGSERVICE')):
        raise SystemExit('Unexpected database target')
    try:
        with psycopg.connect(host=HOST, dbname='neondb', port=5432, user=cfg['user'],
                             password=cfg['password'], sslmode='verify-full', sslrootcert='system',
                             connect_timeout=10) as db:
            changed = provision(db, os.environ['DEMO_OWNER'], os.environ['DEMO_PASSWORD'])
            db.commit()
            verify(db, manifest(db))
    except psycopg.Error as exc:
        raise SystemExit(f'Postgres failure ({exc.sqlstate}); check endpoint and constraints') from None
    print('Judging freight verified:', 'added' if changed else 'already present')


if __name__ == '__main__':
    main()
