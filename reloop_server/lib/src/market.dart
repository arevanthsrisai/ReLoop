import 'dart:convert';
import 'photo.dart';
import 'dart:io';
import 'dart:math';
import 'package:bcrypt/bcrypt.dart';
import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;
import 'package:postgres/postgres.dart';
import 'package:http/http.dart' as http;

part 'vision.dart';
part 'store.dart';
part 'recurring.dart';
part 'fleet.dart';
part 'hubs.dart';
part 'operations.dart';
part 'handover.dart';
part 'recovery.dart';
part 'hyderabad.dart';
part 'geo.dart';
part 'freight.dart';

typedef J = Map<String, dynamic>;
final _loopback = Platform.environment['PGHOST'] == '127.0.0.1';
final pool = Pool.withEndpoints(
  [
    Endpoint(
      host: Platform.environment['PGHOST']!,
      port: _loopback
          ? int.parse(Platform.environment['PGPORT'] ?? '5432')
          : 5432,
      database: 'neondb',
      username: 'reloop_app',
      password: Platform.environment['PGPASSWORD']!,
    ),
  ],
  settings: PoolSettings(
    sslMode: _loopback ? SslMode.disable : SslMode.verifyFull,
    maxConnectionCount: 4,
  ),
);
const scanCategories = [
  'Floral Waste',
  'Agricultural Waste',
  'Waste Oils',
  'Plastics',
  'Paper & Cardboard',
  'E-Waste',
  'Metals',
  'Wood Waste',
  'Construction Waste',
  'Need Repairs',
  'Industrial Byproducts',
  'Miscellaneous',
  'Textiles',
  'Glass',
];
const materials = [
  ...scanCategories,
  'PET',
  'HDPE',
  'Plastic',
  'Wood',
  'Reusable',
  'Metal',
  'Other',
  'Cardboard',
  'Aluminium',
  'Steel',
  'Paper',
];
String hash(String s) => sha256.convert(utf8.encode(s)).toString();
Never reject(String message) => throw FormatException(message);
String text(J p, String k, {int max = 100}) {
  final v = p[k];
  if (v is! String || v.trim().isEmpty || v.length > max) reject('Check $k');
  return v.trim();
}

String optText(J p, String k, {int max = 160}) {
  final v = p[k];
  if (v == null) return '';
  if (v is! String || v.length > max) reject('Check $k');
  return v.trim();
}

int amount(J p, String k) {
  final n = p[k];
  if (n is! int || n < 1 || n > 1000000)
    reject('Enter a positive whole number for $k');
  return n;
}

// Supply terms also bind edits and negotiations. Old lots are ordinary sales.
int _lotPrice(J p, String intent) => switch (intent) {
  'Donate' => _cost(p, 'price', 0, high: 0),
  'Collect' => _cost(p, 'price', null),
  _ => amount(p, 'price'),
};

String _unit(J row) =>
    _choice(row, 'unit', const ['kg', 'pieces', 'litres'], 'kg');

String material(J p) {
  final m = text(p, 'material');
  if (!materials.contains(m)) reject('Select a material');
  return m;
}

J initial() => {
  'next': 1,
  'users': [],
  'supplies': [],
  'demands': [],
  'trips': [],
  'orders': [],
};
J profile(J u) => {
  for (final k in [
    'name',
    'id',
    'preferredTransport',
    'volume',
    'radius',
    'materials',
    'pricing',
    'rate',
    'available',
    'location',
    'email',
    'phone',
    'avatar',
    'vehicle',
    'vehicleCapacity',
    'serviceAreas',
    'bio',
    'prefs',
  ])
    if (u[k] != null) k: u[k],
  'role': _marketRole(u['role']),
  if (u['geo'] != null) 'geo': u['geo'],
};
final _authAttempts = <String, List<DateTime>>{};
void _throttle(J p) {
  final now = DateTime.now().toUtc();
  _authAttempts.removeWhere((_, times) {
    times.removeWhere((t) => now.difference(t).inMinutes >= 1);
    return times.isEmpty;
  });
  if (_authAttempts.length >= 200) reject('Please try again in a minute');
  final attempts = _authAttempts.putIfAbsent(
    hash(text(p, 'email').toLowerCase()),
    () => [],
  );
  if (attempts.length >= 10) reject('Please try again in a minute');
  attempts.add(now);
}

Future<String> exchangeMarket(
  String action,
  String payload, {
  String? localKey,
  String? orsKey,
}) async {
  try {
    if (action.length > 24 ||
        payload.length >
            (action == 'scan' ||
                    action == 'uploadImage' ||
                    action == 'uploadImageChunk'
                ? 460000
                : 16000))
      reject('Invalid request size');
    final dynamic p;
    try {
      p = jsonDecode(payload);
    } on FormatException {
      reject('Invalid request');
    }
    if (p is! J) reject('Invalid request');
    if (action == 'login' || action == 'register') _throttle(p);
    if (action == 'geocode') return jsonEncode(await geocodeAddress(p));
    if (action == 'reverseGeocode') {
      return jsonEncode(await reverseGeocodeCoords(p));
    }
    if (action == 'route') {
      return jsonEncode(await computeRoute(p, orsKey: orsKey));
    }
    if (action == 'uploadImage') return jsonEncode(await uploadImage(p));
    if (action == 'uploadImageChunk') {
      return jsonEncode(await uploadImageChunk(p));
    }
    if (action == 'uploadImageFinish') {
      return jsonEncode(await uploadImageFinish(p));
    }
    if (action == 'scan') return jsonEncode(await scan(p, localKey));
    if (action == 'imageInsight') {
      J? marketContext;
      final mat = p['analysis'] is J
          ? (p['analysis']['materialCategory'] ?? '').toString().trim()
          : '';
      if (mat.isNotEmpty && scanCategories.contains(mat)) {
        try {
          final rowsActive =
              (await pool.execute(
                'SELECT enabled FROM public.rl_control WHERE id=1',
              )).first.first ==
              true;
          if (rowsActive) {
            marketContext = await _marketRows('priceGuide', {
              'token': p['token'],
              'material': mat,
              if (p['analysis']?['recommendedUnit'] != null)
                'unit': p['analysis']['recommendedUnit'],
            });
          }
        } catch (_) {}
      }
      return jsonEncode(
        await imageInsightRequest(p, localKey, marketContext: marketContext),
      );
    }
    final rowsActive =
        (await pool.execute(
          'SELECT enabled FROM public.rl_control WHERE id=1',
        )).first.first ==
        true;
    if (rowsActive) {
      final output = await _marketRows(action, p);
      final J? job = output.remove('_newJob');
      if (job != null) await _roadDistance(job, orsKey);
      return jsonEncode(output);
    }
    if (action == 'match' ||
        action == 'matchBuyers' ||
        action == 'priceGuide' ||
        action == 'collectorOpportunities' ||
        action == 'snapshot' && p['cityDemo'] != true) {
      final row = await pool.execute(
        'SELECT data::text FROM loop_state WHERE id=1',
      );
      if (row.isEmpty) reject('Sign in again');
      return jsonEncode(
        apply(jsonDecode(row.first.first as String), action, p),
      );
    }

    final result = await pool.runTx((tx) async {
      if (action == 'register')
        await tx.execute(
          "INSERT INTO loop_state VALUES (1,'{}') ON CONFLICT DO NOTHING",
        );
      final row = await tx.execute(
        'SELECT data::text FROM loop_state WHERE id=1 FOR UPDATE',
      );
      J state = jsonDecode(row.first.first as String);
      if (state.isEmpty) state = initial();
      final before = state['next'];
      final out = apply(state, action, p);
      if (action == 'snapshot' && state['next'] == before) return out;
      await tx.execute(
        Sql.named('UPDATE loop_state SET data=CAST(@data AS jsonb) WHERE id=1'),
        parameters: {'data': jsonEncode(state)},
      );
      if (action == 'recover' ||
          action == 'snapshot' ||
          action == 'login' && before != state['next']) {
        // A single transaction commits the passport and append-only reporting row.
        await tx.execute(
          Sql.named(r'''
          INSERT INTO public.reloop_recovery(state_id,order_id,scope,material,method,kg,recorded_at)
          SELECT id,(o->>'id')::bigint,(o->>'scope')::bigint,o->>'material',o->>'method',
            (o->>'kg')::integer,(o->>'recoveredAt')::timestamptz
          FROM public.loop_state CROSS JOIN LATERAL jsonb_array_elements(data->'orders') o
          WHERE id=1 AND COALESCE(o->>'unit','kg')='kg' AND o->>'status'='Delivered' AND o->>'recoveredAt' IS NOT NULL
            AND (o->>'id')::bigint >= CAST(@start AS bigint)
            AND (o->>'id')::bigint <= CAST(@end AS bigint)
          ON CONFLICT (state_id,order_id) DO NOTHING
        '''),
          parameters: {
            'start': action == 'recover' ? p['orderId'] : before,
            'end': action == 'recover' ? p['orderId'] : state['next'] - 1,
          },
        );
      }
      return out;
    });
    return jsonEncode(result);
  } on FormatException catch (e) {
    return jsonEncode({'error': e.message});
  } catch (e) {
    stderr.writeln('Market request: ${e.runtimeType}');
    return jsonEncode({
      'error': 'Request failed. Check your inputs and retry.',
    });
  }
}

J apply(J s, String action, J p) {
  int next() => s['next']++;
  List users = s['users'];
  if (action == 'register' || action == 'login') {
    final email = text(p, 'email').toLowerCase(),
        pw = text(p, 'password', max: 64);
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email) ||
        pw.length < 8 ||
        utf8.encode(pw).length > 72)
      reject('Use a valid email and 8–64 character password');
    J? u = users.where((x) => x['email'] == email).firstOrNull;
    if (action == 'register') {
      if (p['password'] != pw)
        reject('Avoid spaces at either end of the password');
      if (u != null) reject('Email already registered');
      final role = _marketRole(p['role']);
      final regGeo = parseGeo(p['geo']);
      u = {
        'id': next(),
        'name': text(p, 'name'),
        'location': text(p, 'location'),
        if (regGeo != null) 'geo': regGeo,
        'email': email,
        'role': role,
        if (role == 'Transporter') ..._fleetProfile(p),
        if (role == 'Industry' && p['preferredTransport'] != null)
          'preferredTransport': _arrangement(p, 'preferredTransport'),
        'password': BCrypt.hashpw(pw, BCrypt.gensalt(logRounds: 10)),
      };
      users.add(u);
    } else if (u == null ||
        u['demoFixture'] != null ||
        !BCrypt.checkpw(pw, u['password'])) {
      reject('Invalid sign-in details');
    }
    if (s['judging26']?['host'] != null &&
        (s['judging26']['host'] == u['id'] || u['judgingOnly'] == true))
      seedHyderabad(s, s['judging26']['host'], -26);
    final r = Random.secure();
    final token = base64Url.encode(List.generate(32, (_) => r.nextInt(256)));
    u['session'] = hash(token);
    u['expires'] = DateTime.now()
        .add(Duration(hours: 24))
        .millisecondsSinceEpoch;
    return {'token': token, 'user': profile(u)};
  }
  final key = hash(text(p, 'token'));
  J? user = users.where((x) => x['session'] == key).firstOrNull;
  if (user == null || user['expires'] < DateTime.now().millisecondsSinceEpoch)
    reject('Sign in again');
  final uid = user['id'];
  final accountRole = _marketRole(user['role']);
  if (accountRole == 'Transporter' && !_carrierActions.contains(action)) {
    reject('Transporter accounts can only manage freight');
  }
  final locked = user['judgingOnly'] == true;
  final host = s['judging26']?['host'] == uid;
  final city = !locked && p['cityDemo'] == true;
  final judging =
      !city && (locked || (host && p['live'] != true && p['demo'] != true));
  final demo = city || !judging && p['demo'] == true;
  if (city && ['seed', 'replay'].contains(action)) reject('Use PET practice');
  if (!demo && action == 'seed' && !judging) reject('Use private practice');
  final scope = _scopeFor(user, p, s);
  if (city && action == 'snapshot') seedHyderabad(s, uid, scope);
  final canBuy = accountRole != 'Transporter';
  final canDrive = accountRole == 'Collector';
  void require(String role) {
    if (!demo && !(role == 'Industry' ? canBuy : canDrive))
      reject('Requires $role account');
  }

  List rows(String k) =>
      ((s[k] ??= []) as List).where((v) => v['scope'] == scope).toList();
  final requestKey =
      const ['supply', 'demand', 'trip', 'createHub'].contains(action) &&
          p['requestId'] != null
      ? hash('$uid:$scope:$action:${text(p, 'requestId')}')
      : null;
  J add(String k, J data) {
    if (requestKey != null) {
      final previous = rows(k)
          .where((v) => v['owner'] == uid && v['requestKey'] == requestKey)
          .firstOrNull;
      if (previous != null) return previous;
    }
    s[k] ??= [];
    final v = {
      'id': next(),
      'scope': scope,
      if (requestKey != null) 'requestKey': requestKey,
      'owner': uid,
      'name': judging && host ? 'Demo household' : user['name'],
      'location': user['location'],
      if (city ||
          judging &&
              (data['location'] ?? user['location'])
                  .toString()
                  .toLowerCase()
                  .contains('hyderabad'))
        'region': 'HYD',
      ...data,
      if (k == 'supplies' || k == 'demands' || k == 'trips')
        'sellerRole': accountRole,
      if (k == 'demands') 'buyerRole': accountRole,
    };
    s[k].add(v);
    return v;
  }

  final now = DateTime.now().toUtc();
  if (action.startsWith('recurring'))
    return _recurring(action, p, user, rows, add);
  J getRow(String kind, dynamic id) =>
      rows(kind).where((x) => x['id'] == id && id is int).firstOrNull ??
      reject('Record unavailable');
  bool active(J o) =>
      const ['Pending', 'Countered', 'Shortlisted'].contains(o['status']);
  void invalidate(int id) {
    for (final o in rows('offers')) {
      if (o['supplyId'] == id && active(o)) o['status'] = 'Allocation changed';
    }
  }

  // Read-only previews project expired stock; writes persist the same release.
  expireOrders(s, scope, now);
  J hubStats(J hub) =>
      _hubView(hub, rows('supplies'), rows('demands'), rows('orders'), now);
  if (action == 'startCollection') {
    if (!city) reject('Use private Hyderabad practice');
    final last = rows(
      'demands',
    ).where((d) => d['collectionId'] != null).lastOrNull;
    if (last != null) {
      final previous = rows(
        'orders',
      ).where((o) => o['demandId'] == last['id']).lastOrNull;
      final open =
          last['kg'] > 0 && DateTime.parse(last['deadline']).isAfter(now);
      if (open ||
          previous != null &&
              previous['recoveredAt'] == null &&
              !['Rejected', 'Cancelled'].contains(previous['status']))
        reject('Finish the current collection first');
    }
    final end = now.add(const Duration(days: 7)).toIso8601String();
    const common = {'demo': true, 'location': 'Hyderabad', 'material': 'PET'};
    final batch = add('hubs', {
      ...common,
      'name': 'Kukatpally courtyard',
      'target': 20,
      'capacity': 20,
      'handlingCost': 20,
      'scheduledAt': end,
      'guided': true,
    });
    final group = batch['id'];
    for (final (source, weight) in [
      ('Apartment block A', 6),
      ('Market stalls', 9),
    ]) {
      add('supplies', {
        ...common,
        'name': 'DEMO • $source',
        'kg': weight,
        'originalKg': weight,
        'price': 24,
        'hub': batch['name'],
        'hubId': group,
        'guided': true,
        'quality': 'Sorted',
        'image': 'bottles',
        'listingTitle': 'Sorted PET bottles',
      });
    }
    add('demands', {
      ...common,
      'name': 'DEMO • Balanagar Polymers',
      'kg': 20,
      'originalKg': 20,
      'price': 32,
      'collectionId': group,
      'deadline': end,
      'description':
          'Kukatpally courtyard • add 5 kg at ₹24/kg to complete this batch.',
      'recovery': 'Recycle',
    });
    add('trips', {
      'location': 'Hyderabad',
      'name': 'DEMO • Neighbourhood van',
      'cost': 120,
      'capacity': 20,
      'km': 6,
      'collectionId': group,
      'demo': true,
    });
  }
  if (action == 'createHub') {
    if (!demo && accountRole != 'Collector')
      reject('A collector account is required');
    final target = amount(p, 'target'), capacity = amount(p, 'capacity');
    if (target > capacity) reject('Target exceeds storage capacity');
    add('hubs', {
      'name': text(p, 'name'),
      'material': material(p),
      'location': text(p, 'location'),
      'target': target,
      'capacity': capacity,
      'scheduledAt': _future(p, 'scheduledAt', now),
      'handlingCost': _cost(p, 'handlingCost', 0),
    });
  }
  if (action == 'joinHub' || action == 'leaveHub') {
    final x = getRow('supplies', p['id']);
    if (x['owner'] != uid || x['kg'] <= 0 || x['round'] != null)
      reject('Choose your own open lot');
    if (x['guided'] == true) reject('Reserved for the guided collection');
    if (action == 'joinHub') {
      final hub = hubStats(getRow('hubs', p['hubId']));
      if (hub['guided'] == true && (x['kg'] != 5 || x['price'] > 32))
        reject('Use a 5 kg PET lot at ₹32/kg or less');
      if (x['hubId'] != null ||
          _unit(x) != 'kg' ||
          x['material'] != hub['material'] ||
          x['region'] != hub['region'] ||
          hub['kg'] + hub['reserved'] + x['kg'] > hub['capacity'] ||
          !DateTime.parse(hub['scheduledAt']).isAfter(now))
        reject('Incompatible, full or expired batch');
      x.addAll({'hubId': hub['id'], 'hub': hub['name']});
    } else {
      x.remove('hubId');
      x.remove('hub');
    }
    invalidate(x['id']);
  }
  for (final o in rows('offers')) {
    if ((active(o) ||
            o['status'] == 'Transport pending' ||
            o['freight'] == true && o['status'] == 'Open') &&
        o['expiresAt'] != null &&
        !DateTime.parse(o['expiresAt']).isAfter(now))
      o['status'] = 'Expired';
  }
  if (_freightActions.contains(action))
    _freight(action, p, user, users, getRow, add, invalidate, now);
  J? receipt;
  if (_transferActions.contains(action)) {
    final order = getRow('orders', p['orderId']);
    final result = transfer(order, action, p, uid, now, demo);
    if (action != 'confirmTransfer' || result.containsKey('error'))
      return result;
    receipt = result;
  }
  final custody =
      receipt != null || operate(s, action, p, scope, uid, demo, now);
  // A carrier claim, like an agreed offer, has no demand or trip to restore.
  void reservePickup(J x, {J? offer}) {
    final buyer = offer == null ? uid : (offer['buyerId'] ?? offer['owner']);
    final seller = x['owner'];
    final kg = offer == null ? x['kg'] : offer['kg'];
    x['kg'] -= kg;
    invalidate(x['id']);
    final deliveryMethod = offer?['deliveryMethod'] ?? 'Buyer pickup';
    final tripId = offer?['tripId'] as int? ?? -1;
    J? trip;
    if (tripId > 0) {
      trip = getRow('trips', tripId);
      if (trip['capacity'] < kg) reject('Selected collector lacks capacity');
      trip['capacity'] -= kg;
    }
    final carrier = switch (deliveryMethod) {
      'Seller delivery' => seller,
      'Collector' when trip != null => trip['owner'],
      _ => buyer,
    };
    add('orders', {
      'owner': buyer,
      'buyerId': buyer,
      'sellerId': seller,
      'carrier': carrier,
      if (offer != null) ...{
        'name': offer['buyerName'] ?? offer['name'],
        'location': offer['location'] ?? x['location'],
        'offerId': offer['id'],
        if (offer['demandId'] != null) 'demandId': offer['demandId'],
      },
      'acceptedAt': now.toIso8601String(),
      'plannedMethod': _route(x),
      'deliveryMethod': deliveryMethod,
      'payer': trip == null ? 'none' : 'buyer',
      'trip': trip != null ? 'Collector · ${trip['name']}' : deliveryMethod,
      'tripId': trip != null
          ? trip['id']
          : (deliveryMethod == 'Seller delivery' ? -2 : -1),
      'material': x['material'],
      'unit': _unit(x),
      'kg': kg,
      'cost': offer == null
          ? 0
          : (trip != null ? trip['cost'] : (offer['cost'] ?? 180)),
      'solo': 180,
      'status': 'Accepted',
      if (!demo && !judging) 'secureHandoff': true,
      if (!demo)
        'expiresAt': now.add(const Duration(hours: 24)).toIso8601String(),
      'updated': now.toIso8601String(),
      'parts': [
        {
          'id': x['id'],
          'owner': x['owner'],
          'name': x['name'],
          'location': x['location'],
          'kg': kg,
          'price': offer == null ? 0 : offer['price'],
          'intent': x['intent'] ?? 'Sell',
          'quality': x['quality'] ?? 'Mixed',
          'condition': x['visibleCondition'] ?? 'Not assessed',
        },
      ],
    });
  }

  void reserveSaleOffer(J o, J d) {
    final buyer = o['buyerId'] ?? d['owner'];
    final seller = o['sellerId'] ?? o['owner'];
    final kg = o['kg'] as int;
    if (d['kg'] < kg) reject('Demand no longer needs that quantity');
    J? x;
    if (o['supplyId'] != null) {
      x = getRow('supplies', o['supplyId']);
      if (x['owner'] != seller || x['kg'] < kg)
        reject('Supply listing lacks available quantity');
      x['kg'] -= kg;
      invalidate(x['id']);
    }
    d['kg'] -= kg;
    final deliveryMethod = o['deliveryMethod'] ?? 'Buyer pickup';
    final tripId = o['tripId'] as int? ?? -1;
    J? trip;
    if (tripId > 0) {
      trip = getRow('trips', tripId);
      if (trip['capacity'] < kg) reject('Selected collector lacks capacity');
      trip['capacity'] -= kg;
    }
    final carrier = switch (deliveryMethod) {
      'Seller delivery' => seller,
      'Collector' when trip != null => trip['owner'],
      _ => buyer,
    };
    add('orders', {
      'owner': buyer,
      'buyerId': buyer,
      'sellerId': seller,
      'carrier': carrier,
      'name': d['name'],
      'location': d['location'],
      'offerId': o['id'],
      'demandId': d['id'],
      'acceptedAt': now.toIso8601String(),
      'plannedMethod': x != null ? _route(x) : 'Recycle',
      'deliveryMethod': deliveryMethod,
      'payer': trip == null ? 'none' : 'buyer',
      'trip': trip != null ? 'Collector · ${trip['name']}' : deliveryMethod,
      'tripId': trip != null
          ? trip['id']
          : (deliveryMethod == 'Seller delivery' ? -2 : -1),
      'material': o['material'] ?? d['material'],
      'unit': _unit(d),
      'kg': kg,
      'cost': trip != null ? trip['cost'] : (o['cost'] ?? 0),
      'solo': 180,
      'status': 'Accepted',
      if (!demo && !judging) 'secureHandoff': true,
      if (!demo)
        'expiresAt': now.add(const Duration(hours: 24)).toIso8601String(),
      'updated': now.toIso8601String(),
      'parts': [
        {
          if (x != null) 'id': x['id'] else 'id': 0,
          'owner': seller,
          'name': o['sellerName'] ?? o['name'],
          'location': x?['location'] ?? o['location'] ?? d['location'],
          'kg': kg,
          'price': o['price'],
          'intent': x?['intent'] ?? 'Sell',
          'quality': x?['quality'] ?? 'Sorted',
          'condition': x?['visibleCondition'] ?? 'Not assessed',
        },
      ],
    });
  }

  if (action == 'claimPickup') {
    if (!city && !canDrive) reject('Requires a carrier account');
    final x = getRow('supplies', p['id']);
    if (_unit(x) != 'kg' ||
        (!city && x['owner'] == uid) ||
        x['intent'] != 'Collect' ||
        x['price'] != 0 ||
        x['kg'] <= 0 ||
        x['closed'] == true ||
        x['hubId'] != null ||
        x['round'] != null ||
        x['guided'] == true)
      reject('Choose an available free collection request');
    reservePickup(x);
  }
  if (action == 'bid') {
    require('Industry');
    final x = getRow('supplies', p['supplyId']);
    final kg = amount(p, 'kg');
    if (p['deliveryMethod'] == 'Collector' && _unit(x) != 'kg')
      reject('Vehicle capacity is measured in kg');
    if (x['hubId'] != null) reject('This lot is in a collection batch');
    if ((!city && x['owner'] == uid) || kg > x['kg'])
      reject('Choose available material from another supplier');
    if (rows('offers').any(
      (o) =>
          (o['buyerId'] ?? o['owner']) == uid &&
          o['supplyId'] == x['id'] &&
          active(o),
    ))
      reject('Already bidding on this lot');
    final deliveryMethod = _choice(p, 'deliveryMethod', _modes, 'Buyer pickup');
    final tripId = deliveryMethod == 'Collector' && p['tripId'] is int
        ? p['tripId'] as int
        : -1;
    if (deliveryMethod == 'Collector' && tripId <= 0)
      reject('Select an available collector route');
    if (deliveryMethod == 'Collector') {
      final t = getRow('trips', tripId);
      if (t['capacity'] < kg) reject('Selected collector lacks capacity');
    }
    add('offers', {
      'direction': 'buy',
      'unit': _unit(x),
      'buyerId': uid,
      'sellerId': x['owner'],
      'seller': x['owner'],
      'buyerName': user['name'],
      'sellerName': x['name'],
      'awaitingParty': x['owner'],
      'supplyId': x['id'],
      'title': x['listingTitle'] ?? x['material'],
      'material': x['material'],
      'kg': kg,
      'price': _lotPrice(p, x['intent'] ?? 'Sell'),
      'deliveryMethod': deliveryMethod,
      if (tripId > 0) 'tripId': tripId,
      ..._terms(p, deliveryMethod, null),
      if (user['geo'] != null) 'geo': user['geo'],
      'status': 'Pending',
      'expiresAt': now.add(const Duration(days: 3)).toIso8601String(),
    });
  }
  if (action == 'proposeSale') {
    final d = getRow('demands', p['demandId']);
    final kg = amount(p, 'kg');
    if (p['deliveryMethod'] == 'Collector' && _unit(d) != 'kg')
      reject('Vehicle capacity is measured in kg');
    if ((!city && d['owner'] == uid) || kg > d['kg'])
      reject('Choose an active demand within required quantity');
    J? x;
    if (p['supplyId'] != null) {
      x = getRow('supplies', p['supplyId']);
      if (_unit(x) != _unit(d) ||
          _categoryOf(x['material']) != _categoryOf(d['material']) ||
          x['owner'] != uid ||
          x['kg'] < kg ||
          x['hubId'] != null)
        reject('Select an available supply lot you own');
    }
    if (rows('offers').any(
      (o) =>
          o['sellerId'] == uid &&
          o['demandId'] == d['id'] &&
          o['supplyId'] == x?['id'] &&
          active(o),
    ))
      reject('Already sent a proposal for this demand');
    final deliveryMethod = _choice(p, 'deliveryMethod', _modes, 'Buyer pickup');
    final tripId = deliveryMethod == 'Collector' && p['tripId'] is int
        ? p['tripId'] as int
        : -1;
    if (deliveryMethod == 'Collector' && tripId <= 0)
      reject('Select an available collector route');
    if (deliveryMethod == 'Collector') {
      final t = getRow('trips', tripId);
      if (t['capacity'] < kg) reject('Selected collector lacks capacity');
    }
    add('offers', {
      'direction': 'sell',
      'unit': _unit(d),
      'buyerId': d['owner'],
      'sellerId': uid,
      'seller': uid,
      'buyerName': d['name'],
      'sellerName': user['name'],
      'awaitingParty': d['owner'],
      'demandId': d['id'],
      if (x != null) 'supplyId': x['id'],
      'title': x?['listingTitle'] ?? d['material'],
      'material': x?['material'] ?? d['material'],
      'kg': kg,
      'price': _cost(p, 'price', d['price']),
      'deliveryMethod': deliveryMethod,
      if (tripId > 0) 'tripId': tripId,
      ..._terms(p, deliveryMethod, d),
      if (user['geo'] != null) 'geo': user['geo'],
      'status': 'Pending',
      'expiresAt': now.add(const Duration(days: 3)).toIso8601String(),
    });
  }
  if (['agree', 'counter', 'decideOffer'].contains(action)) {
    final o = getRow('offers', p['offerId']);
    final isSell = o['direction'] == 'sell';
    final buyerId = o['buyerId'] ?? o['owner'];
    final sellerId = o['sellerId'] ?? o['seller'];
    final awaiting =
        o['awaitingParty'] ?? (o['status'] == 'Countered' ? buyerId : sellerId);
    final J? x = o['supplyId'] != null
        ? getRow('supplies', o['supplyId'])
        : null;
    final J? d = o['demandId'] != null
        ? getRow('demands', o['demandId'])
        : null;
    if (!active(o) ||
        uid != awaiting ||
        (x != null && (x['owner'] != sellerId || x['kg'] < o['kg'])) ||
        (d != null && (d['owner'] != buyerId || d['kg'] < o['kg'])))
      reject('Offer unavailable');
    if (action == 'counter') {
      final newKg = p['kg'] != null ? amount(p, 'kg') : o['kg'] as int;
      if (x != null && newKg > x['kg']) reject('Exceeds available supply');
      if (d != null && newKg > d['kg']) reject('Exceeds demand quantity');
      final price = _lotPrice(p, x?['intent'] ?? 'Sell');
      o['initialPrice'] = o['price'];
      o['price'] = price;
      o['kg'] = newKg;
      if (p['deliveryMethod'] != null) {
        if (p['deliveryMethod'] == 'Collector' &&
            (_unit(o) != 'kg' || (o['tripId'] ?? -1) <= 0))
          reject('Select a compatible vehicle first');
        if (p['deliveryMethod'] != 'Collector') o.remove('tripId');
        o['deliveryMethod'] = _choice(
          p,
          'deliveryMethod',
          _modes,
          o['deliveryMethod'] ?? 'Buyer pickup',
        );
      }
      o.addAll(_terms(p, o['deliveryMethod'] ?? 'Buyer pickup', o));
      o['awaitingParty'] = uid == buyerId ? sellerId : buyerId;
      o['status'] = 'Countered';
    } else if (action == 'decideOffer') {
      if (p['shortlist'] is! bool ||
          (o['status'] == 'Countered' && p['shortlist']))
        reject('Choose a valid response');
      o['status'] = p['shortlist'] ? 'Shortlisted' : 'Declined';
    } else {
      if (x != null && x['intent'] == 'Donate' && o['price'] != 0)
        reject('Donations must be free');
      if (o['deliveryMethod'] == 'ReLoop') {
        if (_unit(o) != 'kg') reject('Use a weighed load');
        final source = x ?? o;
        _openFreight(
          _terms(o, 'ReLoop', null),
          d ?? o,
          [
            {
              'id': x?['id'] ?? 0,
              'owner': sellerId,
              'name': o['sellerName'],
              ..._stop(source),
              'kg': o['kg'],
              'price': o['price'],
              'listedPrice': x?['price'],
              'quality': x?['quality'] ?? 'Mixed',
              'intent': x?['intent'] ?? 'Sell',
            },
          ],
          add,
          rows('offers'),
          now,
          offer: o,
        );
      } else {
        o['status'] = 'Agreed';
        if (o['deliveryMethod'] != 'Collector') {
          o['cost'] = 0;
          o.remove('tripId');
        }
        if (isSell && d != null) {
          reserveSaleOffer(o, d);
        } else if (x != null) {
          reservePickup(x, offer: o);
        } else {
          reject('Offer unavailable');
        }
      }
    }
  }
  if (action == 'logout') {
    user.remove('session');
    return {};
  }
  if (action == 'replay') {
    if (!demo) reject('Use private PET practice');
    final last = rows(
      'demands',
    ).where((x) => x['name'] == 'DEMO • River Polymers').lastOrNull;
    if (last == null ||
        !rows(
          'orders',
        ).any((x) => x['demandId'] == last['id'] && x['status'] == 'Delivered'))
      reject('Complete the PET delivery first');
  }
  if (action == 'replay' ||
      action == 'seed' &&
          demo &&
          !rows('demands').any(
            (d) => d['round'] != null || d['name'] == 'DEMO • River Polymers',
          )) {
    final round = next();
    // Cloud runtime omits non-web assets; compile the demo fixture into the server.
    const fixture = <String, dynamic>{
      "label": "DEMO • Amaravati PET collection",
      "material": "PET",
      "demandKg": 100,
      "pricePerKgINR": 32,
      "suppliers": [
        {"name": "Riverbank Homes", "kg": 10},
        {"name": "Campus canteen", "kg": 20},
        {"name": "Market cooperative", "kg": 15},
        {"name": "Greenway apartments", "kg": 30},
        {"name": "Sports centre", "kg": 25},
      ],
      "estimatedINR": {
        "individualPickupEach": 180,
        "pooledVan": 380,
        "dedicatedVan": 550,
      },
      "note": "Illustrative prices and transport costs, not measured results.",
    };
    for (final item in fixture['suppliers']) {
      add('supplies', {
        'round': round,
        'material': 'PET',
        'price': 24,
        ...item,
      });
    }
    add('demands', {
      'round': round,
      'name': 'DEMO • River Polymers',
      'kg': fixture['demandKg'],
      'price': fixture['pricePerKgINR'],
      'material': 'PET',
      'location': 'Amaravati',
    });
    add('trips', {
      'round': round,
      'name': 'Shared van',
      'capacity': 120,
      'cost': 380,
      'km': 6,
      'location': 'Amaravati',
    });
    add('trips', {
      'round': round,
      'name': 'Dedicated van',
      'capacity': 200,
      'cost': 550,
      'km': 14,
      'location': 'Amaravati',
    });
  }
  if (action == 'profile') {
    final name = text(p, 'name'), location = text(p, 'location');
    if (locked) reject('Shared demo profiles cannot be edited');
    final profGeo = parseGeo(p['geo']);
    if (accountRole == 'Transporter') {
      user.addAll(_fleetProfile({...user, ...p}));
      if (profGeo == null && location != user['location']) user.remove('geo');
    }
    if (accountRole == 'Industry' && p.containsKey('preferredTransport')) {
      if (p['preferredTransport'] == null || p['preferredTransport'] == '') {
        user.remove('preferredTransport');
      } else {
        user['preferredTransport'] = _arrangement(p, 'preferredTransport');
      }
    }
    user.addAll({
      'name': name,
      'location': location,
      if (profGeo != null) 'geo': profGeo,
    });
    if (p.containsKey('phone')) {
      final phone = optText(p, 'phone', max: 30);
      if (phone.isEmpty) {
        user.remove('phone');
      } else {
        user['phone'] = phone;
      }
    }
    if (p.containsKey('bio')) {
      final bio = optText(p, 'bio', max: 300);
      if (bio.isEmpty) {
        user.remove('bio');
      } else {
        user['bio'] = bio;
      }
    }
    if (p['removeAvatar'] == true) {
      user.remove('avatar');
    } else if (p['avatar'] is String) {
      final av = (p['avatar'] as String).trim();
      if (av.startsWith('db:') && av.length > 3) {
        user['avatar'] = av;
      } else if (av.isEmpty) {
        user.remove('avatar');
      }
    }
    if (p.containsKey('vehicle')) {
      final v = optText(p, 'vehicle', max: 80);
      if (v.isEmpty) {
        user.remove('vehicle');
      } else {
        user['vehicle'] = v;
      }
    }
    if (p.containsKey('vehicleCapacity')) {
      final cap = num.tryParse('${p['vehicleCapacity'] ?? ''}');
      if (cap != null && cap > 0) {
        user['vehicleCapacity'] = cap;
      } else {
        user.remove('vehicleCapacity');
      }
    }
    if (p.containsKey('serviceAreas')) {
      final areas = optText(p, 'serviceAreas', max: 160);
      if (areas.isEmpty) {
        user.remove('serviceAreas');
      } else {
        user['serviceAreas'] = areas;
      }
    }
    if (p['prefs'] is Map) {
      final rawPrefs = J.from(p['prefs'] as Map);
      user['prefs'] = {
        'notifyOffers': rawPrefs['notifyOffers'] != false,
        'notifyOrders': rawPrefs['notifyOrders'] != false,
        'approxPublicLocation': rawPrefs['approxPublicLocation'] != false,
      };
    }
  }
  String due(String cadence) {
    if (cadence == 'Weekly')
      return now.add(const Duration(days: 7)).toIso8601String();
    final end = DateTime.utc(now.year, now.month + 2, 0).day;
    return DateTime.utc(
      now.year,
      now.month + 1,
      min(now.day, end),
      now.hour,
      now.minute,
      now.second,
    ).toIso8601String();
  }

  if (['close', 'edit', 'renew'].contains(action)) {
    final kind = action == 'close' ? text(p, 'kind') : 'supplies';
    if (!['supplies', 'demands', 'trips'].contains(kind))
      reject('Invalid listing');
    final x = getRow(kind, p['id']);
    if (x['owner'] != uid) reject('Not your listing');
    if (x['guided'] == true || x['collectionId'] != null)
      reject('Reserved for the guided collection');
    if (x['round'] != null)
      reject('Practice fixtures are reserved for the PET walkthrough');
    final field = kind == 'trips' ? 'capacity' : 'kg';
    if (action == 'renew') {
      if (x['nextDue'] == null || now.isBefore(DateTime.parse(x['nextDue'])))
        reject('Not due yet');
      final copy = J.from(x)
        ..remove('id')
        ..remove('owner')
        ..remove('scope')
        ..remove('requestKey');
      if (copy.remove('hubId') != null) copy.remove('hub');
      x.remove('nextDue');
      add('supplies', {
        ...copy,
        'kg': x['originalKg'],
        'nextDue': due(x['cadence']),
      });
    } else {
      if (action == 'close') {
        x[field] = 0;
        x.remove('nextDue');
        x['closed'] = true;
      } else {
        final kg = amount(p, 'kg');
        if (kg > x['kg'])
          reject('Refresh the available weight. Post extra stock separately.');
        x.addAll({
          'price': _lotPrice(p, x['intent'] ?? 'Sell'),
          'kg': kg,
          'originalKg': kg,
          if (p['negotiable'] is bool) 'negotiable': p['negotiable'],
          for (final k in [
            'description',
            'visibleCondition',
            'probableSubtype',
            ...supplierDetailFields,
          ])
            if (p[k] is String && (p[k] as String).trim().isNotEmpty)
              k: text(p, k, max: k == 'description' ? 240 : 180),
        });
        if (p['removeImage'] == true) {
          x.remove('image');
        } else if (p['image'] is String &&
            RegExp(r'^db:\d+$').hasMatch(p['image'] as String)) {
          x['image'] = p['image'];
        }
      }
      if (kind == 'supplies') invalidate(x['id']);
    }
  }
  List<J> matchBuyersForSupply(J x) {
    final xCat = _categoryOf(x['material']);
    final xKg = x['kg'] as int;
    final xPrice = x['price'] as int? ?? 0;
    final sellerRole = _marketRole(x['sellerRole'] ?? 'Household');
    final priorWithBuyer = <int, int>{};
    for (final J o in rows('orders')) {
      if (o['status'] == 'Delivered' &&
          (o['parts'] as List).any((pt) => pt['owner'] == x['owner'])) {
        final b = o['owner'] as int;
        priorWithBuyer[b] = (priorWithBuyer[b] ?? 0) + 1;
      }
    }
    final matches = <J>[];
    for (final J d in rows('demands')) {
      final dKg = d['kg'] as int? ?? 0;
      if (dKg <= 0 || (!city && d['owner'] == uid)) continue;
      if (_unit(x) != _unit(d) || _categoryOf(d['material']) != xCat) continue;
      if (_grade(x) < _grades.indexOf(d['minQuality'] ?? 'Any')) continue;
      if (d['localOnly'] == true && !_near(x, d)) continue;
      final bookable = min(xKg, dKg);
      if (bookable <= 0) continue;
      if (d['deadline'] != null && !DateTime.parse(d['deadline']).isAfter(now))
        continue;
      final dist = haversineKm(coordsOf(x), coordsOf(d));
      final method = d['deliveryMethod'];
      final int? transportCost = switch (method) {
        'Buyer pickup' => 0,
        'Seller delivery' => x['deliveryCost'] as int?,
        'ReLoop' => d['budget'] as int?,
        _ => null,
      };
      final int offeredPrice = d['price'] as int? ?? 0;
      final grossValue = bookable * offeredPrice;
      final buyerRole = _buyerRole(d);
      final priorCount = priorWithBuyer[d['owner']] ?? 0;
      final bulk = _unit(x) == 'kg' && bookable >= 100;
      final stakeholderFit = buyerRole == 'Industry'
          ? (bulk || sellerRole != 'Household')
          : (sellerRole == 'Household' &&
                !bulk &&
                (buyerRole == 'Collector' || buyerRole == 'Household'));
      final reasons = <String>[
        d['material'] == x['material']
            ? 'Exact material match (${d['material']})'
            : 'Category match ($xCat)',
        bookable == xKg
            ? 'Full lot fit ($bookable of $xKg ${_unit(x)})'
            : 'Partial fit ($bookable of $dKg ${_unit(d)} needed)',
        if (dist != null)
          dist <= 10 ? 'Nearby ($dist km)' : '$dist km away'
        else if (_near(x, d))
          'Same city (${d['location']})',
        if (xPrice > 0 && offeredPrice > xPrice)
          '₹${offeredPrice - xPrice}/${_unit(d)} above your ask'
        else if (xPrice > 0 && offeredPrice == xPrice)
          'Matches your asking price',
        if (method == 'Buyer pickup')
          'Buyer pickup (no freight fee)'
        else if (method == 'Seller delivery')
          x['deliveryCost'] is int
              ? 'Seller delivery (₹${x['deliveryCost']})'
              : 'Seller delivery (quote needed)'
        else if (method == 'ReLoop')
          d['budget'] is int
              ? 'ReLoop transport (₹${d['budget']} budget)'
              : 'ReLoop transport (quotes requested)',
        if (priorCount > 0)
          'Recurring buyer ($priorCount completed ${priorCount == 1 ? 'order' : 'orders'})',
        if (stakeholderFit)
          buyerRole == 'Collector'
              ? 'Preferred local collector fit'
              : 'Preferred industrial buyer fit',
      ];
      matches.add({
        'score': _marketFit(x, d),
        if (method != null) 'deliveryMethod': method,
        if (d['volume'] != null) 'volume': d['volume'],
        if (d['budget'] != null) 'budget': d['budget'],
        'demandId': d['id'],
        'buyerId': d['owner'],
        'buyerName': d['name'],
        'buyerRole': buyerRole,
        'location': d['location'],
        'material': d['material'],
        'unit': _unit(d),
        'requiredKg': dKg,
        'bookableKg': bookable,
        'matchType': bookable == xKg ? 'Full' : 'Partial',
        'offeredPrice': offeredPrice,
        'grossValue': grossValue,
        'distanceKm': dist,
        'distanceType': dist != null ? 'straight_line' : null,
        if (publicGeo(
              d['geo'] as J?,
              isHousehold: buyerRole == 'Household',
              isOwner: d['owner'] == uid,
            )
            case final J g)
          'geo': g,
        'transportCost': transportCost,
        'transportKnown': transportCost != null && method != 'ReLoop',
        'transportMode': method ?? 'To arrange',
        'netEarnings': method == 'Seller delivery'
            ? (transportCost == null ? null : grossValue - transportCost)
            : grossValue,
        'acquisitionCost': method == 'ReLoop'
            ? (transportCost == null ? null : grossValue + transportCost)
            : grossValue,
        'exactMaterial': d['material'] == x['material'],
        'priorOrders': priorCount,
        'stakeholderFit': stakeholderFit,
        'reasons': reasons,
        'isDemo': d['demo'] == true || d['catalog'] != null,
      });
    }
    matches.sort((a, b) {
      final cmp = (b['score'] as num).compareTo(a['score']);
      return cmp != 0 ? cmp : a['demandId'].compareTo(b['demandId']);
    });
    return matches;
  }

  if (action == 'priceGuide') {
    final mat = material(p);
    final cat = _categoryOf(mat);
    final qual = p['quality'];
    final loc = (p['location'] ?? '').toString().trim().toLowerCase();
    final activeSupplies = rows('supplies')
        .where(
          (x) => (x['kg'] as int? ?? 0) > 0 && (x['price'] as int? ?? 0) > 0,
        )
        .toList();
    final activeDemands = rows('demands')
        .where(
          (d) => (d['kg'] as int? ?? 0) > 0 && (d['price'] as int? ?? 0) > 0,
        )
        .toList();
    bool matchesCat(dynamic row) =>
        _unit(row) == _unit(p) && _categoryOf(row['material']) == cat;
    final compSupplies = activeSupplies.where(matchesCat).toList();
    final compDemands = activeDemands.where(matchesCat).toList();
    final genuinePrices = <int>[
      for (final r in [...compSupplies, ...compDemands])
        if (r['demo'] != true && r['catalog'] == null) r['price'] as int,
    ];
    final demoPrices = <int>[
      for (final r in [...compSupplies, ...compDemands])
        if (r['demo'] == true || r['catalog'] != null) r['price'] as int,
    ];
    final useGenuine = genuinePrices.length >= 2;
    final poolPrices =
        (useGenuine ? genuinePrices : [...genuinePrices, ...demoPrices])
          ..sort();
    if (poolPrices.length < 2) {
      return {
        'sufficient': false,
        'material': mat,
        'category': cat,
        'sampleCount': poolPrices.length,
        'supplyCount': compSupplies.length,
        'demandCount': compDemands.length,
        'isDemoData': false,
      };
    }
    final exactMatches = <int>[
      for (final r in [...compSupplies, ...compDemands])
        if (r['material'] == mat &&
            (qual == null || r['quality'] == null || r['quality'] == qual) &&
            (loc.isEmpty ||
                (r['location'] ?? '').toString().toLowerCase().contains(
                  loc.split(',').first.trim(),
                )))
          r['price'] as int,
    ]..sort();
    final ref = exactMatches.length >= 2 ? exactMatches : poolPrices;
    final minPrice = ref.first;
    final maxPrice = ref.last;
    final avg = (ref.reduce((a, b) => a + b) / ref.length).round();
    return {
      'sufficient': true,
      'material': mat,
      'category': cat,
      'minPrice': minPrice,
      'maxPrice': maxPrice,
      'suggestedPrice': avg,
      'sampleCount': ref.length,
      'supplyCount': compSupplies.length,
      'demandCount': compDemands.length,
      'isDemoData': !useGenuine && demoPrices.isNotEmpty,
    };
  }

  if (action == 'matchBuyers') {
    final x = getRow('supplies', p['supplyId']);
    return {'supply': x, 'buyers': matchBuyersForSupply(x)};
  }

  if (action == 'collectorOpportunities') {
    final myTrips =
        rows('trips')
            .where((t) => t['owner'] == uid && (t['capacity'] as int? ?? 0) > 0)
            .toList()
          ..sort(
            (a, b) => (b['capacity'] as int).compareTo(a['capacity'] as int),
          );
    final J? activeTrip = p['tripId'] is int
        ? myTrips.where((t) => t['id'] == p['tripId']).firstOrNull
        : myTrips.firstOrNull;
    final int vehicleCapacity =
        p['vehicleCapacity'] is int && (p['vehicleCapacity'] as int) > 0
        ? min(p['vehicleCapacity'] as int, activeTrip?['capacity'] as int? ?? 0)
        : (activeTrip?['capacity'] as int? ?? 0);
    final deliveredWithBuyer = <int, int>{};
    for (final J o in rows('orders')) {
      if (o['carrier'] == uid && o['status'] == 'Delivered') {
        final b = o['owner'] as int;
        deliveredWithBuyer[b] = (deliveredWithBuyer[b] ?? 0) + 1;
      }
    }
    final openSupplies = rows(
      'supplies',
    ).where((x) => (x['kg'] as int? ?? 0) > 0 && x['hubId'] == null).toList();
    final opportunities = <J>[];
    for (final J d in rows('demands')) {
      final dKg = d['kg'] as int? ?? 0;
      if (dKg <= 0 || (!city && d['owner'] == uid)) continue;
      final dCat = _categoryOf(d['material']);
      final candidates = openSupplies.where((x) {
        if (_unit(x) != 'kg' ||
            _unit(d) != 'kg' ||
            (!city && x['owner'] == uid))
          return false;
        if (_categoryOf(x['material']) != dCat) return false;
        if (_grade(x) < _grades.indexOf(d['minQuality'] ?? 'Any')) {
          return false;
        }
        if (d['localOnly'] == true && !_near(x, d)) return false;
        return true;
      }).toList();
      if (candidates.isEmpty) continue;

      candidates.sort((a, b) {
        final ea = a['material'] == d['material'] ? 0 : 1;
        final eb = b['material'] == d['material'] ? 0 : 1;
        if (ea != eb) return ea.compareTo(eb);
        final pa = a['price'] as int? ?? 0;
        final pb = b['price'] as int? ?? 0;
        if (pa != pb) return pa.compareTo(pb);
        final da = haversineKm(coordsOf(a), coordsOf(d));
        final db = haversineKm(coordsOf(b), coordsOf(d));
        if (da != null && db != null && da != db) return da.compareTo(db);
        return (b['kg'] as int).compareTo(a['kg'] as int);
      });

      var remaining = min(dKg, vehicleCapacity);
      final selected = <J>[];
      var supplierPayments = 0;
      var combinedKg = 0;

      for (final x in candidates) {
        if (remaining <= 0) break;
        final avail = x['kg'] as int;
        final take = min(avail, remaining);
        if (take <= 0) continue;
        final dist = haversineKm(coordsOf(x), coordsOf(d));
        final uPrice = x['price'] as int? ?? 0;
        supplierPayments += take * uPrice;
        combinedKg += take;
        remaining -= take;
        selected.add({
          'supplyId': x['id'],
          'owner': x['owner'],
          'name': x['name'],
          'location': x['location'],
          'material': x['material'],
          'quality': x['quality'] ?? 'Mixed',
          'availableKg': avail,
          'takeKg': take,
          'unitPrice': uPrice,
          'totalCost': take * uPrice,
          'distanceKm': dist,
          'distanceType': dist != null ? 'straight_line' : null,
          if (publicGeo(
                x['geo'] as J?,
                isHousehold: (x['sellerRole'] ?? '') == 'Household',
                isOwner: x['owner'] == uid,
              )
              case final J g)
            'geo': g,
          'image': x['image'],
        });
      }
      if (selected.isEmpty) continue;

      final ordered = optimizePickupOrder(
        selected,
        startCoords: coordsOf(user),
        destCoords: coordsOf(d),
      );
      var routeKm = 0.0;
      var distanceKnown = coordsOf(d) != null;
      (double, double)? prev = coordsOf(user);
      for (final s in ordered) {
        final cur = coordsOf(s);
        if (cur == null) {
          distanceKnown = false;
        } else if (prev != null) {
          routeKm += haversineKm(prev, cur) ?? 0.0;
        }
        prev = cur ?? prev;
      }
      if (prev != null && coordsOf(d) != null) {
        routeKm += haversineKm(prev, coordsOf(d)) ?? 0.0;
      } else if (coordsOf(d) == null) {
        distanceKnown = false;
      }

      final industryPrice = d['price'] as int? ?? 0;
      final industryPayment = combinedKg * industryPrice;
      final fulfillmentPct = (100 * combinedKg / dKg).round().clamp(0, 100);
      final double? estDist = distanceKnown
          ? double.parse((routeKm < 0.2 ? 0.2 : routeKm).toStringAsFixed(1))
          : null;
      final int? estDurationMin = estDist != null
          ? max(1, (estDist / 28 * 60).round())
          : null;

      int? estExpenses;
      bool expensesKnown = false;
      if (activeTrip != null && estDist != null) {
        final eff = (activeTrip['efficiency'] as int?) ?? 12;
        final fuelPrice = (activeTrip['fuelPrice'] as int?) ?? 95;
        final overhead = (activeTrip['overhead'] as int?) ?? 0;
        estExpenses = ((estDist / eff) * fuelPrice).round() + overhead;
        expensesKnown = true;
      }

      final grossSpread = industryPayment - supplierPayments;
      final int? aggNetEarnings = expensesKnown
          ? grossSpread - estExpenses!
          : null;
      final int? transportFee = activeTrip?['cost'] as int?;
      final int? transportNetEarnings = (transportFee != null && expensesKnown)
          ? transportFee - estExpenses!
          : null;

      final shortfalls = <String>[
        if (combinedKg < dKg)
          'Partial fulfillment: $combinedKg of $dKg kg ($fulfillmentPct%)',
        if (grossSpread <= 0)
          'Supplier cost (₹$supplierPayments) meets or exceeds buyer offer (₹$industryPayment)',
        if (!expensesKnown)
          'Collection & fuel expenses unknown (add a trip rate card)',
      ];
      final priorCount = deliveredWithBuyer[d['owner']] ?? 0;
      final oppReasons = <String>[
        if (priorCount > 0)
          'Recurring partner ($priorCount completed ${priorCount == 1 ? 'delivery' : 'deliveries'})',
        fulfillmentPct == 100
            ? 'Full demand coverage ($combinedKg ${_unit(d)})'
            : '$fulfillmentPct% demand coverage ($combinedKg of $dKg ${_unit(d)})',
        if (estDist != null)
          '${estDist <= 10 ? 'Nearby cluster' : 'Route distance'}: $estDist km across ${ordered.length} ${ordered.length == 1 ? 'stop' : 'stops'}'
        else
          '${ordered.length} matching ${ordered.length == 1 ? 'supplier' : 'suppliers'}',
        if (aggNetEarnings != null && aggNetEarnings > 0)
          'Est. net ₹$aggNetEarnings (₹$grossSpread spread)'
        else if (grossSpread > 0)
          'Gross spread ₹$grossSpread',
      ];

      opportunities.add({
        'demandId': d['id'],
        'buyerId': d['owner'],
        'buyerName': d['name'],
        'buyerRole': d['sellerRole'] ?? 'Industry',
        'location': d['location'],
        'material': d['material'],
        'category': dCat,
        'minQuality': d['minQuality'] ?? 'Any',
        'unit': _unit(d),
        'requiredKg': dKg,
        'combinedKg': combinedKg,
        'fulfillmentPct': fulfillmentPct,
        'supplierCount': ordered.length,
        'suppliers': ordered,
        if (publicGeo(
              d['geo'] as J?,
              isHousehold: (d['sellerRole'] ?? '') == 'Household',
              isOwner: d['owner'] == uid,
            )
            case final J dg)
          'destGeo': dg,
        'offeredPrice': industryPrice,
        'totalSupplierPayments': supplierPayments,
        'expectedIndustryPayment': industryPayment,
        'grossSpread': grossSpread,
        'estimatedDistanceKm': estDist,
        'distanceType': estDist != null ? 'straight_line' : null,
        'estimatedDurationMin': estDurationMin,
        'estimatedExpenses': estExpenses,
        'expensesKnown': expensesKnown,
        'aggregationNetEarnings': aggNetEarnings,
        'transportationFee': transportFee,
        'transportationNetEarnings': transportNetEarnings,
        'viable': grossSpread > 0 && (!expensesKnown || aggNetEarnings! > 0),
        'shortfalls': shortfalls,
        'reasons': oppReasons,
        'priorDeliveries': priorCount,
        'isRecurringPartner': priorCount > 0,
        'tripId': activeTrip?['id'],
        'vehicleCapacity': vehicleCapacity,
      });
    }

    opportunities.sort((a, b) {
      final na = a['aggregationNetEarnings'] as int?;
      final nb = b['aggregationNetEarnings'] as int?;
      if (na != null && nb != null && na != nb) return nb.compareTo(na);
      if (na != null && nb == null) return -1;
      if (na == null && nb != null) return 1;
      return (b['grossSpread'] as int).compareTo(a['grossSpread'] as int);
    });

    final collectionRequests = openSupplies
        .where(
          (x) =>
              x['intent'] == 'Collect' &&
              x['price'] == 0 &&
              (city || x['owner'] != uid),
        )
        .toList();

    return {
      'opportunities': opportunities,
      'collectionRequests': collectionRequests,
      'vehicleCapacity': vehicleCapacity,
      'trip': activeTrip,
    };
  }

  if (action == 'acceptOpportunity') {
    if (!city && !canDrive) reject('Requires a collector account');
    final d = getRow('demands', p['demandId']);
    if (d['kg'] <= 0 || (!city && d['owner'] == uid)) {
      reject('Demand is no longer available');
    }
    final model = _choice(p, 'model', const [
      'aggregation',
      'transportation',
    ], 'aggregation');
    final rawParts = p['parts'];
    if (rawParts is! List || rawParts.isEmpty) {
      reject('Select at least one supplier listing');
    }
    final dCat = _categoryOf(d['material']);
    final orderParts = <J>[];
    var totalKg = 0;
    var supplierPayments = 0;
    final seenIds = <int>{};
    for (final raw in rawParts) {
      if (raw is! J || raw['supplyId'] is! int || raw['kg'] is! int) {
        reject('Invalid supplier selection');
      }
      final sid = raw['supplyId'] as int;
      final take = raw['kg'] as int;
      if (take <= 0 || !seenIds.add(sid)) reject('Invalid quantity');
      final x = getRow('supplies', sid);
      if (x['hubId'] != null ||
          _unit(x) != 'kg' ||
          _unit(d) != 'kg' ||
          (!city && x['owner'] == uid) ||
          x['kg'] < take ||
          _categoryOf(x['material']) != dCat ||
          _grade(x) < _grades.indexOf(d['minQuality'] ?? 'Any') ||
          (d['localOnly'] == true && !_near(x, d))) {
        reject('Supply listing #$sid is no longer compatible or available');
      }
      totalKg += take;
      final uPrice = x['price'] as int? ?? 0;
      supplierPayments += take * uPrice;
      orderParts.add({
        'id': x['id'],
        'owner': x['owner'],
        'name': x['name'],
        'location': x['location'],
        'kg': take,
        'price': uPrice,
        'intent': x['intent'] ?? 'Sell',
        'quality': x['quality'] ?? 'Mixed',
        'condition': x['visibleCondition'] ?? 'Not assessed',
      });
    }
    if (totalKg > d['kg']) reject('Combined quantity exceeds buyer demand');
    final int? tripId = p['tripId'] is int && (p['tripId'] as int) > 0
        ? p['tripId'] as int
        : null;
    if (tripId == null) reject('Publish or select a vehicle route first');
    {
      final t = getRow('trips', tripId);
      if (t['owner'] != uid || t['capacity'] < totalKg) {
        reject('Selected trip lacks sufficient capacity');
      }
    }
    final int? estExpenses =
        p['estimatedExpenses'] is int && (p['estimatedExpenses'] as int) >= 0
        ? p['estimatedExpenses'] as int
        : null;
    final int fee = model == 'transportation'
        ? _cost(p, 'collectionFee', 0)
        : (estExpenses ?? 0);
    final industryPayment = totalKg * (d['price'] as int? ?? 0);
    final terms = <String, dynamic>{
      'owner': d['owner'],
      'buyerId': d['owner'],
      'demandId': d['id'],
      'tripId': tripId,
      'collectorModel': model,
      'name': d['name'],
      'location': d['location'],
      'material': d['material'],
      'kg': totalKg,
      'plannedMethod': _route(orderParts.first),
      'acceptedAt': now.toIso8601String(),
      'parts': orderParts,
      'carrier': uid,
      'trip': model == 'aggregation'
          ? 'Collector aggregation · ${user['name']}'
          : 'Collector transport · ${user['name']}',
      'cost': fee,
      'solo': 180 * orderParts.length,
      'supplierPayments': supplierPayments,
      'industryPayment': industryPayment,
      if (estExpenses != null) 'operatingCost': estExpenses,
      'status': 'Accepted',
      if (!demo && !judging) 'secureHandoff': true,
      if (!demo)
        'expiresAt': now.add(const Duration(hours: 24)).toIso8601String(),
      'updated': now.toIso8601String(),
    };
    final parties = {d['owner'], ...orderParts.map((x) => x['owner'])}.toList();
    if (rows('offers').any(
      (a) =>
          a['agreement'] == true &&
          a['owner'] == uid &&
          a['status'] == 'Awaiting consent' &&
          a['terms']['demandId'] == d['id'],
    ))
      reject('Resolve your existing proposal first');
    add('offers', {
      'agreement': true,
      'status': 'Awaiting consent',
      'parties': parties,
      'approvals': [],
      'terms': terms,
    });
  }
  if (action == 'collectorDecision') {
    final a = getRow('offers', p['id']);
    if (a['agreement'] != true || a['status'] != 'Awaiting consent')
      reject('Agreement is not pending');
    final parties = a['parties'] as List, approvals = a['approvals'] as List;
    final decision = p['decision'];
    if (decision == 'cancel' && uid == a['owner']) {
      a['status'] = 'Cancelled';
    } else if (decision == 'reject' && parties.contains(uid)) {
      a['status'] = 'Rejected';
    } else if (decision == 'approve' &&
        parties.contains(uid) &&
        !approvals.contains(uid)) {
      final o = a['terms'] as J;
      if (parties.every((id) => id == uid || approvals.contains(id))) {
        final d = getRow('demands', o['demandId']),
            t = getRow('trips', o['tripId']);
        final n = o['kg'] as int;
        if (d['kg'] < n ||
            d['owner'] != o['buyerId'] ||
            d['price'] * n != o['industryPayment'] ||
            d['material'] != o['material'] ||
            d['location'] != o['location'] ||
            (d['deadline'] != null &&
                !DateTime.parse(d['deadline']).isAfter(now)) ||
            t['owner'] != a['owner'] ||
            t['capacity'] < n)
          reject('Demand or route changed; request a new proposal');
        for (final part in o['parts']) {
          final x = getRow('supplies', part['id']);
          if (x['kg'] < part['kg'] ||
              x['hubId'] != null ||
              x['owner'] != part['owner'] ||
              x['price'] != part['price'] ||
              x['location'] != part['location'] ||
              (x['quality'] ?? 'Mixed') != part['quality'] ||
              _grade(x) < _grades.indexOf(d['minQuality'] ?? 'Any') ||
              d['localOnly'] == true && !_near(x, d) ||
              _categoryOf(x['material']) != _categoryOf(d['material']))
            reject('Supplier terms changed; request a new proposal');
        }
        for (final part in o['parts']) {
          final x = getRow('supplies', part['id']);
          x['kg'] -= part['kg'];
          invalidate(x['id']);
        }
        d['kg'] -= n;
        t['capacity'] -= n;
        final order = add('orders', {
          ...o,
          'agreementId': a['id'],
          'acceptedAt': now.toIso8601String(),
          if (!demo)
            'expiresAt': now.add(const Duration(hours: 24)).toIso8601String(),
        });
        a['orderId'] = order['id'];
        a['status'] = 'Agreed';
      }
      approvals.add(uid);
    } else {
      reject('Not permitted to respond to this agreement');
    }
  }

  J? createdSupply;
  if (action == 'supply' || action == 'demand') {
    final cadence = p['cadence'] ?? 'Once';
    if (!['Weekly', 'Monthly', 'Once'].contains(cadence))
      reject('Invalid frequency');
    final description = p['description'] ?? '';
    if (description is! String || description.length > 240)
      reject('Use up to 240 characters');
    if (action == 'demand') require('Industry');
    final intent = action == 'supply'
        ? _choice(p, 'intent', const ['Sell', 'Donate', 'Collect'], 'Sell')
        : null;
    if (intent == 'Collect' && p['deliveryCost'] != null)
      reject('Collection requests require pickup, not seller delivery');
    if (p['localOnly'] != null && p['localOnly'] is! bool)
      reject('Check local requirement');
    final created = add(action == 'supply' ? 'supplies' : 'demands', {
      'createdAt': now.toIso8601String(),
      'kg': amount(p, 'kg'),
      'unit': _unit(p),
      'material': material(p),
      'price': intent == null ? _cost(p, 'price', null) : _lotPrice(p, intent),
      'location': text(p, 'location'),
      if (parseGeo(p['geo']) ?? user['geo'] case final J g) 'geo': g,
      'originalKg': amount(p, 'kg'),
      if (action == 'demand') ...{
        ..._demandTransport(p),
        if (p['deadline'] != null) 'deadline': _future(p, 'deadline', now),
        'minQuality': _choice(p, 'minQuality', _grades, 'Any'),
        'recovery': _choice(p, 'recovery', ['Auto', ..._methods], 'Auto'),
        'localOnly': p['localOnly'] == true,
      },
      if (action == 'supply') ...{
        'intent': intent,
        ...listingDetails(p),
        'quality': _choice(p, 'quality', _grades.sublist(1), 'Mixed'),
        'cadence': cadence,
        if (cadence != 'Once') 'nextDue': due(cadence),
        if (p['availableUntil'] != null)
          'availableUntil': _future(p, 'availableUntil', now),
        if (p['hub'] != null && p['hub'] != '') 'hub': text(p, 'hub'),
        if (p['deliveryCost'] != null)
          'deliveryCost': _cost(
            p,
            'deliveryCost',
            null,
            high: intent == 'Donate' ? 0 : 1000000,
          ),
      },
      if (p['image'] is String &&
          RegExp(r'^db:\d+$').hasMatch(p['image'] as String))
        'image': p['image'],
      'description': description,
    });
    if (action == 'supply') createdSupply = created;
  }
  if (action == 'trip') {
    require('Transporter');
    final origin = optText(p, 'origin', max: 100);
    final tripGeo = parseGeo(p['geo']);
    final originGeo = parseGeo(p['originGeo']);
    add('trips', {
      'capacity': amount(p, 'capacity'),
      'fuelPrice': _cost(p, 'fuelPrice', 95, low: 1, high: 500),
      'efficiency': _cost(p, 'efficiency', 12, low: 1, high: 100),
      'overhead': _cost(p, 'overhead', 0),
      if (p['availableAt'] != null)
        'availableAt': _future(p, 'availableAt', now),
      'cost': amount(p, 'cost'),
      'km': amount(p, 'km'),
      'origin': origin.isNotEmpty ? origin : (user['location'] ?? ''),
      'location': text(p, 'location'),
      if (tripGeo != null) 'geo': tripGeo,
      if (originGeo != null) 'originGeo': originGeo,
    });
  }
  if (action == 'combine') {
    require('Industry');
    final base = getRow('demands', p['demandId']);
    final reserved = rows('orders').map((o) => o['demandId']).toSet();
    bool eligible(J x) =>
        _unit(x) == _unit(base) &&
        x['owner'] == uid &&
        x['kg'] > 0 &&
        x['round'] == null &&
        x['collectionId'] == null &&
        x['deadline'] == base['deadline'] &&
        !reserved.contains(x['id']) &&
        _near(x, base) &&
        const [
          'material',
          'price',
          'region',
          'minQuality',
          'recovery',
          'localOnly',
          'deliveryMethod',
        ].every((k) => base[k] == x[k]) &&
        (base['budget'] == null) == (x['budget'] == null) &&
        (base['volume'] == null) == (x['volume'] == null);
    if (!eligible(base)) reject('Choose an unbooked demand of your own');
    final others = rows(
      'demands',
    ).where((x) => x['id'] != base['id'] && eligible(x)).toList();
    if (others.isEmpty) reject('No compatible requests');
    final kg = others.fold<int>(base['kg'], (sum, x) => sum + (x['kg'] as int));
    if (kg > 1000000) reject('Combined quantity too large');
    final totals = <String, int>{};
    for (final key in ['budget', 'volume']) {
      if (base[key] == null) continue;
      final total = others.fold<int>(base[key], (n, x) => n + (x[key] as int));
      if (total > 1000000) reject('Combined $key too large');
      totals[key] = total;
    }
    base.addAll(totals);
    for (final x in others) {
      x['combinedInto'] = base['id'];
      x['kg'] = 0;
    }
    base['kg'] = kg;
    base['originalKg'] = kg;
  }
  if (action == 'requestTransport' && p['demandId'] == null) {
    require('Industry');
    final mode = _choice(p, 'deliveryMethod', _modes, 'ReLoop');
    final destLoc = optText(p, 'location').isNotEmpty
        ? text(p, 'location')
        : text(user, 'location');
    final destGeo = parseGeo(p['geo']) ?? user['geo'];
    final recipientName = optText(p, 'recipientName', max: 100);
    if (p['standalone'] == true) {
      if (mode != 'ReLoop') {
        reject('Standalone transport requires ReLoop transport');
      }
      final mat = material(p);
      final rawPickups = p['pickups'] ?? p['parts'];
      if (rawPickups is! List || rawPickups.isEmpty || rawPickups.length > 20) {
        reject('Add at least one pickup stop');
      }
      final parts = <J>[];
      var totalKg = 0;
      for (final raw in rawPickups) {
        if (raw is! J) reject('Invalid pickup stop');
        final stopLoc = text(raw, 'location');
        final stopKg = amount(raw, 'kg');
        final stopName = optText(raw, 'name', max: 100);
        final stopGeo =
            parseGeo(raw['geo']) ??
            (rawPickups.length == 1 ? user['geo'] : null);
        totalKg += stopKg;
        if (totalKg > 1000000) reject('Total weight too large');
        parts.add({
          'id': 0,
          'owner': uid,
          'name': stopName.isNotEmpty ? stopName : user['name'],
          'location': stopLoc,
          if (stopGeo != null) 'geo': stopGeo,
          'kg': stopKg,
          'price': 0,
          'quality': 'Mixed',
          'intent': 'Transport',
        });
      }
      final terms = _terms({'payer': 'requester', ...p}, mode, null);
      final dest = {
        'owner': uid,
        'name': recipientName.isNotEmpty ? recipientName : user['name'],
        'location': destLoc,
        if (destGeo != null) 'geo': destGeo,
        'material': mat,
        'unit': 'kg',
      };
      _openFreight(
        terms,
        dest,
        parts,
        add,
        rows('offers'),
        now,
        standalone: true,
        requesterId: uid,
      );
    } else {
      final rawParts =
          p['parts'] ??
          (p['supplyId'] != null
              ? [
                  {'id': p['supplyId'], 'kg': p['kg']},
                ]
              : null);
      if (rawParts is! List || rawParts.isEmpty || rawParts.length > 20) {
        reject('Select at least one supply listing');
      }
      final parts = <J>[];
      final seenIds = <int>{};
      String? cat;
      String? firstMat;
      var totalKg = 0;
      for (final raw in rawParts) {
        if (raw is! J) reject('Invalid supply selection');
        final sid = raw['id'] ?? raw['supplyId'];
        if (sid is! int || !seenIds.add(sid)) reject('Invalid supply listing');
        final x = getRow('supplies', sid);
        final take = raw['kg'] == null ? x['kg'] as int : amount(raw, 'kg');
        if (x['closed'] == true || x['hubId'] != null || x['kg'] < take) {
          reject('Supply listing #$sid is unavailable');
        }
        if (mode == 'ReLoop' && _unit(x) != 'kg') {
          reject('Use a weighed load');
        }
        final xCat = _categoryOf(x['material']);
        cat ??= xCat;
        firstMat ??= x['material'] as String;
        if (xCat != cat || _unit(x) != 'kg') {
          reject('Combine compatible weighed materials only');
        }
        totalKg += take;
        if (totalKg > 1000000) reject('Total weight too large');
        parts.add({
          'id': x['id'],
          'owner': x['owner'],
          'name': x['name'],
          ..._stop(x),
          'kg': take,
          'price': x['price'],
          'listedPrice': x['price'],
          'quality': x['quality'] ?? 'Mixed',
          'intent': x['intent'] ?? 'Sell',
        });
      }
      final allMine = parts.every((a) => a['owner'] == uid);
      final terms = _terms(
        {'payer': allMine ? 'supplier' : 'buyer', ...p},
        mode,
        null,
      );
      final dest = {
        'owner': uid,
        'name': recipientName.isNotEmpty ? recipientName : user['name'],
        'location': destLoc,
        if (destGeo != null) 'geo': destGeo,
        'material': firstMat!,
        'unit': 'kg',
      };
      _openFreight(
        terms,
        dest,
        parts,
        add,
        rows('offers'),
        now,
        requesterId: uid,
      );
    }
  }
  if (action == 'match' ||
      action == 'accept' ||
      (action == 'requestTransport' && p['demandId'] != null)) {
    final d = getRow('demands', p['demandId']);
    if (d['kg'] <= 0) reject('Demand already filled');
    final deadline = d['deadline'];
    if (deadline != null && !DateTime.parse(deadline).isAfter(now))
      reject('The collection deadline passed');
    final hubs = {for (final hub in rows('hubs')) hub['id']: hubStats(hub)};
    bool available(J x) {
      if (d['collectionId'] != null && x['hubId'] != d['collectionId'])
        return false;
      if (x['hubId'] == null) return true;
      final hub = hubs[x['hubId']];
      return hub != null &&
          (hub['guided'] != true || d['collectionId'] == hub['id']) &&
          hub['viable'] == true &&
          (deadline == null || hub['scheduledAt'].compareTo(deadline) <= 0);
    }

    final candidates =
        rows('supplies')
            .where(
              (x) =>
                  _unit(x) == _unit(d) &&
                  x['round'] == d['round'] &&
                  x['region'] == d['region'] &&
                  _grade(x) >= _grades.indexOf(d['minQuality'] ?? 'Any') &&
                  (d['localOnly'] != true || _near(x, d)) &&
                  x['material'] == d['material'] &&
                  x['kg'] > 0 &&
                  available(x) &&
                  x['price'] <= d['price'] &&
                  (demo || x['owner'] != d['owner']),
            )
            .toList()
          ..sort((a, b) {
            final cmp = d['deliveryMethod'] == null
                ? _priority(a, d).compareTo(_priority(b, d))
                : _marketFit(
                    b,
                    d,
                    buying: true,
                  ).compareTo(_marketFit(a, d, buying: true));
            if (cmp != 0) return cmp;
            final size = b['kg'].compareTo(a['kg']) as int;
            return size != 0 ? size : a['id'].compareTo(b['id']);
          });
    int left = d['kg'];
    final parts = <J>[];
    for (final x in candidates) {
      if (left == 0) break;
      final kg = min<int>(left, x['kg']);
      parts.add({
        'name': x['name'],
        'kg': kg,
        'id': x['id'],
        'owner': x['owner'],
        'price': x['price'],
        if (x['intent'] == 'Donate' || x['intent'] == 'Collect')
          'intent': x['intent'],
        'quality': x['quality'] ?? 'Mixed',
        'condition': x['visibleCondition'] ?? 'Not assessed',
        'reason':
            "${_near(x, d) ? 'Same city' : 'Cross-city'} · ${x['quality'] ?? 'Mixed'} · ${_plan(d, x)} · ₹${d['price'] - x['price']}/kg below cap",
        if (x['hub'] != null) 'hub': x['hub'],
        if (x['hubId'] != null) ...{
          'hubId': x['hubId'],
          'hubOwner': hubs[x['hubId']]!['owner'],
        },
        'location': x['location'],
      });
      left -= kg;
    }
    // Round cumulative shares, so a full batch pays exactly one handling fee.
    final assignedKg = <int, int>{};
    for (final part in parts) {
      final int? id = part['hubId'];
      if (id == null) continue;
      final hub = hubs[id]!;
      int fee(int kg) => (hub['handlingCost'] * kg / hub['kg']).round();
      final prior = assignedKg[id] ?? 0;
      final next = prior + (part['kg'] as int);
      part['handlingShare'] = fee(next) - fee(prior);
      assignedKg[id] = next;
    }
    final weight = (d['kg'] as int) - left;
    // A separate paid trip must not turn a donation or pickup request into
    // paid seller delivery. Independent carriers can still quote freight.
    final pickupOnly = {
      for (final part in parts)
        if (part['intent'] == 'Donate' || part['intent'] == 'Collect')
          part['owner'],
    };
    final routes =
        rows('trips')
            .where(
              (t) =>
                  _unit(d) == 'kg' &&
                  t['round'] == d['round'] &&
                  t['collectionId'] == d['collectionId'] &&
                  t['capacity'] >= weight &&
                  !pickupOnly.contains(t['owner']) &&
                  (deadline == null ||
                      t['availableAt'] == null ||
                      t['availableAt'].compareTo(deadline) <= 0) &&
                  t['region'] == d['region'] &&
                  t['location'].toLowerCase() == d['location'].toLowerCase(),
            )
            .toList()
          ..sort(
            (a, b) => a['cost'] != b['cost']
                ? a['cost'].compareTo(b['cost'])
                : a['km'].compareTo(b['km']),
          );
    final solo =
        parts
            .map(
              (v) =>
                  v['hub'] == null ? v['id'] : '${v['location']}:${v['hub']}',
            )
            .toSet()
            .length *
        180;
    final options = <J>[for (final t in routes) J.from(t)];

    void direct(int id, String name, int owner, int cost) => options.add({
      'id': id,
      'name': name,
      'owner': owner,
      'capacity': weight,
      'cost': cost,
      'km': 0,
      'location': d['location'],
    });
    direct(
      -1,
      'Buyer pickup',
      d['owner'],
      p['tripId'] == -1 ? _cost(p, 'pickupCost', null) : solo,
    );
    if (parts.length == 1 && candidates.first['deliveryCost'] != null) {
      direct(
        -2,
        'Seller delivery',
        candidates.first['owner'],
        candidates.first['deliveryCost'],
      );
    }
    final landedBase = parts.fold<int>(
      0,
      (v, x) => v + (x['kg'] as int) * (x['price'] as int),
    );
    final budget = weight * (d['price'] as int);
    final plan = parts.isEmpty
        ? 'No eligible lots'
        : _plan(d, candidates.first);
    final estimate = _unit(d) == 'kg'
        ? _avoided(d['material'], plan, weight)
        : null;
    if (weight == 0) options.clear();
    final completed = <int, int>{}, assigned = <int, int>{};
    for (final o in rows('orders')) {
      final carrier = o['carrier'] as int;
      assigned[carrier] = (assigned[carrier] ?? 0) + 1;
      if (o['status'] == 'Delivered')
        completed[carrier] = (completed[carrier] ?? 0) + 1;
    }
    for (final t in options) {
      final cost = t['cost'] as int;
      final owner = t['owner'];
      final economic = (1 - (landedBase + cost) / max(1, budget)).clamp(0, 1);
      final recovery = weight / d['kg'];
      final logistics =
          0.6 * solo / max(1, solo + cost) +
          0.4 * (t['id'] < 0 ? 0.5 : 10 / (10 + t['km']));
      final reliability =
          ((completed[owner] ?? 0) + 1) / ((assigned[owner] ?? 0) + 2);
      t['score'] =
          (35 * economic + 30 * recovery + 20 * logistics + 15 * reliability)
              .round();
      _quote(t, weight, landedBase);
      t['landedCost'] = landedBase + cost;
      t['budgetDelta'] = budget - landedBase - cost;
      final delta = t['budgetDelta'] as int;
      t['reasons'] = <String>[
        if (t['id'] == -1) ...[
          'Direct buyer pickup',
          'No third-party carrier fee',
        ] else if (t['id'] == -2) ...[
          'Direct seller delivery',
          '₹$cost flat delivery fee',
        ] else ...[
          '${t['km']} km detour',
          if (solo - cost > 0) '₹${solo - cost} below separate pickup estimate',
          if (t['utilization'] != null) '${t['utilization']}% capacity used',
          if ((completed[owner] ?? 0) > 0)
            '${completed[owner]} completed ${(completed[owner] ?? 0) == 1 ? 'delivery' : 'deliveries'}',
        ],
        if (delta >= 0)
          '₹$delta under budget'
        else
          '₹${delta.abs()} over budget',
      ];
    }
    if (action == 'match')
      return {
        'buyerRole': _buyerRole(d),
        if (d['deliveryMethod'] != null) 'deliveryMethod': d['deliveryMethod'],
        if (d['budget'] != null) 'budget': d['budget'],
        if (d['volume'] != null) 'volume': d['volume'],
        'parts': parts,
        'options': options,
        'left': left,
        'solo': solo,
        'bookableKg': weight,
        'explanation':
            "$plan · $weight of ${d['kg']} ${_unit(d)}. ${d['deliveryMethod'] ?? 'Transport to arrange'} · Ranked by fit, quality, proximity and cost. ${estimate == null ? 'Carbon estimate unavailable.' : 'Potential $estimate kg CO₂e avoided vs landfill (US EPA proxy).'}",
      };
    require('Industry');
    if (action == 'requestTransport' &&
        accountRole == 'Collector' &&
        d['owner'] != uid) {
      final rawParts = p['parts'];
      if (rawParts is! List || rawParts.isEmpty) {
        reject('Select at least one supplier listing');
      }
      final dCat = _categoryOf(d['material']);
      final freightParts = <J>[];
      final seenIds = <int>{};
      var totalKg = 0;
      for (final raw in rawParts) {
        if (raw is! J) reject('Invalid supplier selection');
        final sid = raw['id'] ?? raw['supplyId'];
        final take = raw['kg'];
        if (sid is! int || take is! int || take <= 0 || !seenIds.add(sid)) {
          reject('Invalid quantity');
        }
        final x = getRow('supplies', sid);
        if (x['hubId'] != null ||
            _unit(x) != 'kg' ||
            _unit(d) != 'kg' ||
            x['kg'] < take ||
            _categoryOf(x['material']) != dCat ||
            _grade(x) < _grades.indexOf(d['minQuality'] ?? 'Any') ||
            (d['localOnly'] == true && !_near(x, d))) {
          reject('Supply listing #$sid is no longer compatible or available');
        }
        totalKg += take;
        freightParts.add({
          'id': x['id'],
          'owner': x['owner'],
          'name': x['name'],
          ..._stop(x),
          'kg': take,
          'price': x['price'],
          'listedPrice': x['price'],
          'quality': x['quality'] ?? 'Mixed',
          'intent': x['intent'] ?? 'Sell',
        });
      }
      if (totalKg > d['kg']) reject('Combined quantity exceeds buyer demand');
      final mode = _choice(
        p,
        'deliveryMethod',
        _modes,
        d['deliveryMethod'] ?? 'ReLoop',
      );
      if (mode == 'ReLoop' && _unit(d) != 'kg') reject('Use a weighed load');
      _openFreight(
        _terms(p, mode, d),
        d,
        freightParts,
        add,
        rows('offers'),
        now,
        requesterId: uid,
      );
    } else {
      if (d['owner'] != uid || weight == 0)
        reject('Only the buyer can book available stock');
      if (action == 'accept' &&
          !demo &&
          d['deliveryMethod'] != null &&
          d['collectionId'] == null)
        reject('Request transport and confirm with suppliers first');
      if (action != 'requestTransport' &&
          (left > 0 || p.containsKey('expectedKg')) &&
          p['expectedKg'] != d['kg'])
        reject('Review the remaining demand');
      if (left > 0 && d['round'] != null)
        reject('Practice needs all five lots');
      final trip = options
          .where((t) => t['id'] == p['tripId'] && p['tripId'] is int)
          .firstOrNull;
      if (action != 'requestTransport' && trip == null)
        reject('Trip no longer available');
      final preview = p['parts'];
      if (preview is! List || preview.length != parts.length)
        reject('Refresh the match');
      for (final (i, part) in parts.indexed) {
        final prior = preview[i];
        if (prior is! J || part.entries.any((e) => prior[e.key] != e.value))
          reject('Supply changed. Refresh the match.');
      }
      if (action == 'requestTransport') {
        final mode = _choice(
          p,
          'deliveryMethod',
          _modes,
          d['deliveryMethod'] ?? 'Buyer pickup',
        );
        if (mode == 'ReLoop' && _unit(d) != 'kg') reject('Use a weighed load');
        _openFreight(
          _terms(p, mode, d),
          d,
          [
            for (final (i, a) in parts.indexed) {...a, ..._stop(candidates[i])},
          ],
          add,
          rows('offers'),
          now,
        );
      } else {
        if (trip == null) reject('Refresh the match');
        for (final (i, part) in parts.indexed) {
          candidates[i]['kg'] -= part['kg'];
          invalidate(part['id']);
        }
        if (trip['id'] > 0) getRow('trips', trip['id'])['capacity'] -= weight;
        add('orders', {
          'buyerId': d['owner'],
          'demandId': d['id'],
          'tripId': trip['id'],
          'material': d['material'],
          'kg': weight,
          'unit': _unit(d),
          'plannedMethod': plan,
          'acceptedAt': now.toIso8601String(),
          'budgetDelta': budget - landedBase - trip['cost'],
          'parts': parts,
          'carrier': trip['owner'],
          'trip': trip['name'],
          'cost': trip['cost'],
          'solo': solo,
          'status': 'Accepted',
          if (!demo && !judging) 'secureHandoff': true,
          if (!demo)
            'expiresAt': now.add(const Duration(hours: 24)).toIso8601String(),
          'score': trip['score'],
          if (trip['operatingCost'] != null)
            'operatingCost': trip['operatingCost'],
          if (trip['dieselKg'] != null) ...{
            'dieselKg': trip['dieselKg'],
            'fuelLitres': trip['fuelLitres'],
            'factor': 'Diesel scenario 2.64 kg CO2/L, tailpipe only',
          },
          if (trip['availableAt'] != null) 'schedule': trip['availableAt'],
          if (deadline != null) 'deadline': deadline,
          'updated': now.toIso8601String(),
          'location': d['location'],
        });
        d['kg'] = left;
        if (demo && d['round'] != null) {
          for (final t in rows('trips')) {
            if (t['round'] == d['round']) t['capacity'] = 0;
          }
        }
      }
    }
  }
  if (action == 'recover') {
    final o = getRow('orders', p['orderId']);
    if (o['standalone'] == true) {
      reject('Standalone transport orders do not record material recovery');
    }
    if (o['owner'] != uid ||
        o['status'] != 'Delivered' ||
        o['method'] != null ||
        o['recoveredAt'] != null)
      reject(
        'Only the receiving buyer can record recovery once after delivery',
      );
    final method = text(p, 'method');
    if (!_methods.contains(method)) reject('Choose a recovery method');
    o['method'] = method;
    o['recoveredAt'] = now.toIso8601String();
    if (_unit(o) == 'kg' && _avoided(o['material'], method, o['kg']) != null)
      o['impactSource'] = 'US EPA WARM v16 exhibit 5-3 vs landfill';
  }
  if (!custody &&
      !_freightActions.contains(action) &&
      action != 'requestTransport' &&
      ![
        'startCollection',
        'createHub',
        'joinHub',
        'leaveHub',
        'markRead',
        'claimPickup',
        'combine',
        'recover',
        'edit',
        'close',
        'renew',
        'profile',
        'bid',
        'proposeSale',
        'counter',
        'agree',
        'decideOffer',
        'matchBuyers',
        'priceGuide',
        'collectorOpportunities',
        'acceptOpportunity',
        'collectorDecision',
        'replay',
        'seed',
        'supply',
        'demand',
        'trip',
        'snapshot',
        'accept',
        'pickup',
        'deliver',
      ].contains(action))
    reject('Unknown action');
  final notices = _notices(rows('orders'), rows('offers'), uid);
  final hubs = rows('hubs').map((x) => hubStats(x)).toList();
  for (final hub in hubs) {
    if (hub['owner'] == uid && hub['viable'] == true)
      notices.add('Batch #${hub['id']} · target reached · ${hub['kg']} kg');
  }
  final readKey = 'read:$scope';
  if (action == 'markRead') user[readKey] = notices.map(hash).toList();
  final seen = (user[readKey] as List? ?? []).toSet();
  final listings = [
    for (final J x in rows('supplies'))
      x['intent'] == null ? {...x, 'intent': 'Sell'} : x,
  ];
  final completedByOwner = <String, int>{};
  final reservedBySupply = <String, int>{};
  for (final J o in rows('orders')) {
    if (o['status'] == 'Delivered') {
      final b = o['owner'];
      if (b is int) {
        completedByOwner['$b'] = (completedByOwner['$b'] ?? 0) + 1;
      }
      for (final pt in (o['parts'] as List? ?? const [])) {
        final sOwner = pt['owner'];
        if (sOwner is int) {
          completedByOwner['$sOwner'] = (completedByOwner['$sOwner'] ?? 0) + 1;
        }
      }
    } else if (const [
      'Accepted',
      'Collected',
      'Failed',
    ].contains(o['status'])) {
      for (final pt in (o['parts'] as List? ?? const [])) {
        final sid = pt['id'];
        final pkg = pt['kg'];
        if (sid is int && sid > 0 && pkg is int && pkg > 0) {
          reservedBySupply['$sid'] = (reservedBySupply['$sid'] ?? 0) + pkg;
        }
      }
    }
  }
  return {
    'hubs': hubs,
    if (receipt != null) 'confirmedTransfer': receipt,
    'unread': notices.where((n) => !seen.contains(hash(n))).length,
    'user': profile(user),
    ..._metrics(rows('orders'), uid),
    if (scope <= -100 && scope >= -999) 'practiceGroup': true,
    'cityDemo': city,
    'notifications': notices,
    'judging': judging,
    'locked': locked,
    'host': host,
    'ownerCompletedOrders': completedByOwner,
    'reservedBySupply': reservedBySupply,
    'freight': _jobs(rows('offers'), user),
    'collectorAgreements': [
      for (final a in rows('offers'))
        if (a['agreement'] == true &&
            (a['owner'] == uid || (a['parties'] as List).contains(uid)))
          a,
    ],
    'offers': [
      for (final o in rows(
        'offers',
      ).where((o) => o['agreement'] != true && o['freight'] != true))
        if (o['seller'] == uid ||
            o['owner'] == uid ||
            o['buyerId'] == uid ||
            o['sellerId'] == uid)
          {
            ...o,
            'direction': o['direction'] ?? 'buy',
            'buyerId': o['buyerId'] ?? o['owner'],
            'sellerId': o['sellerId'] ?? o['seller'],
            'awaitingParty':
                o['awaitingParty'] ??
                (o['status'] == 'Countered'
                    ? (o['buyerId'] ?? o['owner'])
                    : (o['sellerId'] ?? o['seller'])),
            'buyer': o['buyerName'] ?? o['name'],
            'sellerName': o['sellerName'] ?? '',
            'deliveryMethod': o['deliveryMethod'] ?? 'Buyer pickup',
            'totalValue': (o['kg'] as int) * (o['price'] as int),
            'cost': o['cost'] ?? 180,
            'material':
                o['material'] ??
                (o['supplyId'] != null
                    ? getRow('supplies', o['supplyId'])['material']
                    : 'Miscellaneous'),
          },
    ],
    if (createdSupply != null) ...{
      'createdSupply': createdSupply,
      'buyerMatches': matchBuyersForSupply(createdSupply),
    },
    'history': listings.where((x) => x['owner'] == uid).toList(),
    'supplies': [
      for (final J x in listings.where((x) => x['kg'] > 0))
        if (publicGeo(
              x['geo'] as J?,
              isHousehold: (x['sellerRole'] ?? '') == 'Household',
              isOwner: x['owner'] == uid,
            )
            case final J g)
          {...x, 'geo': g}
        else
          x,
    ],
    'demands': [
      for (final J d in rows('demands').where((x) => x['kg'] > 0))
        _demandView(d, uid),
    ],
    'trips': rows('trips').where((x) => x['capacity'] > 0).toList(),
    'orders': rows('orders')
        .where(
          (x) =>
              x['owner'] == uid ||
              x['carrier'] == uid ||
              x['parts'].any((v) => v['owner'] == uid || v['hubOwner'] == uid),
        )
        .map((x) => _passport(orderView(x, uid, now, practice: demo)))
        .toList(),
  };
}
