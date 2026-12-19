import 'dart:convert';
import 'fallback.dart';
import 'dart:io';
import 'dart:math';
import 'package:bcrypt/bcrypt.dart';
import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart';
import 'package:http/http.dart' as http;

part 'vision.dart';

typedef J = Map<String, dynamic>;
final pool = Pool.withEndpoints([
  Endpoint(
    host: Platform.environment['PGHOST']!,
    database: 'neondb',
    username: 'reloop_app',
    password: Platform.environment['PGPASSWORD']!,
  ),
], settings: PoolSettings(sslMode: SslMode.verifyFull, maxConnectionCount: 4));
const materials = [
  'PET',
  'HDPE',
  'Plastic',
  'Wood',
  'Textiles',
  'Reusable',
  'Metal',
  'Other',
  'Cardboard',
  'Aluminium',
  'Glass',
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

int amount(J p, String k) {
  final n = p[k];
  if (n is! int || n < 1 || n > 1000000)
    reject('Enter a positive whole number for $k');
  return n;
}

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
  for (final k in ['name', 'role', 'id', 'location']) k: u[k],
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
}) async {
  try {
    if (action.length > 24 ||
        payload.length > (action == 'scan' ? 460000 : 16000))
      reject('Invalid request size');
    final dynamic p;
    try {
      p = jsonDecode(payload);
    } on FormatException {
      reject('Invalid request');
    }
    if (p is! J) reject('Invalid request');
    if (action == 'login' || action == 'register') _throttle(p);
    if (action == 'match' || action == 'snapshot') {
      final row = await pool.execute(
        'SELECT data::text FROM loop_state WHERE id=1',
      );
      if (row.isEmpty) reject('Sign in again');
      return jsonEncode(
        apply(jsonDecode(row.first.first as String), action, p),
      );
    }
    if (action == 'scan') return jsonEncode(await scan(p, localKey));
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
      final out = apply(state, action, p);
      await tx.execute(
        Sql.named('UPDATE loop_state SET data=CAST(@data AS jsonb) WHERE id=1'),
        parameters: {'data': jsonEncode(state)},
      );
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
      if (u != null) reject('Email already registered');
      if (![
        'Household',
        'Industry',
        'Transporter',
        'Collector',
        'Recycler',
      ].contains(p['role']))
        reject('Choose a role');
      u = {
        'id': next(),
        'name': text(p, 'name'),
        'location': text(p, 'location'),
        'email': email,
        'role': p['role'],
        'password': BCrypt.hashpw(pw, BCrypt.gensalt(logRounds: 10)),
      };
      users.add(u);
    } else if (u == null || !BCrypt.checkpw(pw, u['password'])) {
      reject('Invalid sign-in details');
    }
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
  final locked = user['judgingOnly'] == true;
  final host = s['judging26']?['host'] == uid;
  final judging = locked || (host && p['live'] != true && p['demo'] != true);
  final demo = !judging && p['demo'] == true;
  if (!demo && action == 'seed' && !judging) reject('Use private practice');
  final scope = judging
      ? -26
      : demo
      ? uid
      : 0;
  final canBuy = ['Industry', 'Recycler'].contains(user['role']);
  final canDrive = ['Transporter', 'Collector'].contains(user['role']);
  void require(String role) {
    if (!demo && !(role == 'Industry' ? canBuy : canDrive))
      reject('Requires $role account');
  }

  List rows(String k) =>
      ((s[k] ??= []) as List).where((v) => v['scope'] == scope).toList();
  J add(String k, J data) {
    final v = {
      'id': next(),
      'scope': scope,
      'owner': uid,
      'name': judging && host ? 'Guntur household' : user['name'],
      'location': user['location'],
      ...data,
    };
    s[k].add(v);
    return v;
  }

  final now = DateTime.now().toUtc();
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

  if (action == 'bid') {
    require('Industry');
    final x = getRow('supplies', p['supplyId']);
    final kg = amount(p, 'kg');
    if (x['owner'] == uid || kg > x['kg'])
      reject('Choose available material from another supplier');
    if (rows(
      'offers',
    ).any((o) => o['owner'] == uid && o['supplyId'] == x['id'] && active(o)))
      reject('Already bidding on this lot');
    add('offers', {
      'seller': x['owner'],
      'supplyId': x['id'],
      'title': x['listingTitle'] ?? x['material'],
      'material': x['material'],
      'kg': kg,
      'price': amount(p, 'price'),
      'cost': amount(p, 'cost'),
      'status': 'Pending',
    });
  }
  if (['agree', 'counter', 'decideOffer'].contains(action)) {
    final o = getRow('offers', p['offerId']);
    final x = getRow('supplies', o['supplyId']);
    final responding = o['status'] == 'Countered';
    if (!active(o) ||
        uid != o[responding ? 'owner' : 'seller'] ||
        x['owner'] != o['seller'] ||
        x['kg'] < o['kg'])
      reject('Offer unavailable');
    if (action == 'counter') {
      if (responding) reject('Accept or decline this counteroffer');
      o['initialPrice'] = o['price'];
      o['price'] = amount(p, 'price');
      o['status'] = 'Countered';
    } else if (action == 'decideOffer') {
      if (p['shortlist'] is! bool || responding && p['shortlist'])
        reject('Choose a valid response');
      o['status'] = p['shortlist'] ? 'Shortlisted' : 'Declined';
    } else {
      o['status'] = 'Agreed';
      x['kg'] -= o['kg'];
      invalidate(x['id']);
      add('orders', {
        'owner': o['owner'],
        'buyerId': o['owner'],
        'name': o['name'],
        'carrier': o['owner'],
        'offerId': o['id'],
        'trip': 'Buyer pickup',
        'tripId': -1,
        'material': x['material'],
        'kg': o['kg'],
        'cost': o['cost'] ?? 180,
        'solo': 180,
        'location': o['location'],
        'status': 'Accepted',
        'updated': now.toIso8601String(),
        'parts': [
          {
            'id': x['id'],
            'owner': x['owner'],
            'name': x['name'],
            'location': x['location'],
            'kg': o['kg'],
            'price': o['price'],
          },
        ],
      });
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
    user.addAll({'name': name, 'location': location});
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
    if (x['round'] != null)
      reject('Practice fixtures are reserved for the PET walkthrough');
    final field = kind == 'trips' ? 'capacity' : 'kg';
    if (action == 'renew') {
      if (x['nextDue'] == null || now.isBefore(DateTime.parse(x['nextDue'])))
        reject('Not due yet');
      final copy = J.from(x)
        ..remove('id')
        ..remove('owner')
        ..remove('scope');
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
        x.addAll({'price': amount(p, 'price'), 'kg': kg, 'originalKg': kg});
      }
      if (kind == 'supplies') invalidate(x['id']);
    }
  }
  if (action == 'supply' || action == 'demand') {
    final cadence = p['cadence'] ?? 'Once';
    if (!['Weekly', 'Monthly', 'Once'].contains(cadence))
      reject('Invalid frequency');
    final description = p['description'] ?? '';
    if (description is! String || description.length > 240)
      reject('Use up to 240 characters');
    if (action == 'demand') require('Industry');
    add(action == 'supply' ? 'supplies' : 'demands', {
      'kg': amount(p, 'kg'),
      'material': material(p),
      'price': amount(p, 'price'),
      'location': text(p, 'location'),
      'originalKg': amount(p, 'kg'),
      if (action == 'supply') ...{
        ...listingDetails(p),
        'cadence': cadence,
        if (cadence != 'Once') 'nextDue': due(cadence),
        if (p['hub'] != null && p['hub'] != '') 'hub': text(p, 'hub'),
        if (p['deliveryCost'] != null)
          'deliveryCost': amount(p, 'deliveryCost'),
      },
      'description': description,
    });
  }
  if (action == 'trip') {
    require('Transporter');
    add('trips', {
      'capacity': amount(p, 'capacity'),
      'cost': amount(p, 'cost'),
      'km': amount(p, 'km'),
      'location': text(p, 'location'),
    });
  }
  if (action == 'match' || action == 'accept') {
    final d = rows(
      'demands',
    ).where((e) => e['id'] == p['demandId'] && e['kg'] > 0).firstOrNull;
    if (d == null) reject('Demand already filled');
    final candidates =
        rows('supplies')
            .where(
              (x) =>
                  x['round'] == d['round'] &&
                  x['material'] == d['material'] &&
                  x['kg'] > 0 &&
                  x['price'] <= d['price'] &&
                  (demo || x['owner'] != d['owner']),
            )
            .toList()
          ..sort(
            (a, b) => a['price'] != b['price']
                ? a['price'].compareTo(b['price'])
                : b['kg'].compareTo(a['kg']),
          );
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
        if (x['hub'] != null) 'hub': x['hub'],
        'location': x['location'],
      });
      left -= kg;
    }
    final routes =
        rows('trips')
            .where(
              (t) =>
                  t['round'] == d['round'] &&
                  t['capacity'] >= d['kg'] &&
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
    final weight = d['kg'] as int;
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
      p['tripId'] == -1 ? amount(p, 'pickupCost') : solo,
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
      final economic = (1 - (landedBase + cost) / budget).clamp(0, 1);
      final recovery = (weight - left) / weight;
      final logistics =
          0.6 * solo / max(1, solo + cost) +
          0.4 * (t['id'] < 0 ? 0.5 : 10 / (10 + t['km']));
      final reliability =
          ((completed[owner] ?? 0) + 1) / ((assigned[owner] ?? 0) + 2);
      t['score'] =
          (35 * economic + 30 * recovery + 20 * logistics + 15 * reliability)
              .round();
      t['landedCost'] = landedBase + cost;
    }
    if (action == 'match')
      return {'parts': parts, 'options': options, 'left': left, 'solo': solo};
    require('Industry');
    if (d['owner'] != uid || left != 0)
      reject('Only the buyer can accept a complete match');
    final trip = options
        .where((t) => t['id'] == p['tripId'] && p['tripId'] is int)
        .firstOrNull;
    if (trip == null) reject('Trip no longer available');
    final preview = p['parts'];
    if (preview is! List || preview.length != parts.length)
      reject('Refresh the match');
    for (final (i, part) in parts.indexed) {
      final prior = preview[i];
      if (prior is! J || part.entries.any((e) => prior[e.key] != e.value))
        reject('Supply changed. Refresh the match.');
    }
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
      'kg': d['kg'],
      'parts': parts,
      'carrier': trip['owner'],
      'trip': trip['name'],
      'cost': trip['cost'],
      'solo': solo,
      'status': 'Accepted',
      'score': trip['score'],
      'updated': now.toIso8601String(),
      'location': d['location'],
    });
    d['kg'] = 0;
    if (demo && d['round'] != null) {
      for (final t in rows('trips')) {
        if (t['round'] == d['round']) t['capacity'] = 0;
      }
    }
  }
  if (action == 'pickup' || action == 'deliver') {
    final o = rows('orders').where((x) => x['id'] == p['orderId']).firstOrNull;
    if (o == null) reject('Order not found');
    final pickup = action == 'pickup';
    if (o[pickup ? 'carrier' : 'owner'] != uid ||
        o['status'] != (pickup ? 'Accepted' : 'Collected'))
      reject('Not permitted at this stage');
    o['status'] = pickup ? 'Collected' : 'Delivered';
    o['updated'] = now.toIso8601String();
    o[pickup ? 'collectedAt' : 'deliveredAt'] = o['updated'];
  }
  if (![
    'edit',
    'close',
    'renew',
    'profile',
    'bid',
    'counter',
    'agree',
    'decideOffer',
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
  return {
    'user': profile(user),
    'communityKg': rows('orders')
        .where((x) => x['status'] == 'Delivered')
        .fold<int>(0, (v, x) => v + (x['kg'] as int)),
    'judging': judging,
    'locked': locked,
    'host': host,
    'offers': [
      for (final o in rows('offers'))
        if (o['seller'] == uid || o['owner'] == uid)
          {
            ...o,
            'buyer': o['name'],
            'cost': o['cost'] ?? 180,
            'material':
                o['material'] ?? getRow('supplies', o['supplyId'])['material'],
          },
    ],
    'history': rows('supplies').where((x) => x['owner'] == uid).toList(),
    'supplies': rows('supplies').where((x) => x['kg'] > 0).toList(),
    'demands': rows('demands').where((x) => x['kg'] > 0).toList(),
    'trips': rows('trips').where((x) => x['capacity'] > 0).toList(),
    'orders': rows('orders')
        .where(
          (x) =>
              x['owner'] == uid ||
              x['carrier'] == uid ||
              x['parts'].any((v) => v['owner'] == uid),
        )
        .toList(),
  };
}
