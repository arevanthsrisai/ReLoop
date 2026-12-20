part of 'market.dart';

const _modes = ['Buyer pickup', 'Seller delivery', 'ReLoop'];

// Never hold the workspace lock during routing. A concurrent revision wins.
Future<void> _roadDistance(J job, String? key) async {
  try {
    final stops = <J>[];
    for (final J stop in [...job['parts'], job]) {
      final point = coordsOf(stop);
      if (point == null) return;
      stops.add({'lat': point.$1, 'lng': point.$2});
    }
    if (stops.length > 25) return;
    final route = await computeRoute({
      'stops': stops,
    }, orsKey: key).timeout(const Duration(seconds: 6));
    if (route['distanceType'] != 'road') return;
    final update = {'km': route['distanceKm'], 'distanceSource': 'Road route'};
    final rows = await pool.execute(
      Sql.named(
        "UPDATE public.rl_record SET body=body || CAST(@delta AS jsonb) WHERE id=@id AND scope=@scope AND kind='offers' AND body->>'revision'='1' AND body->>'status'='Open' RETURNING id",
      ),
      parameters: {
        'id': job['id'],
        'scope': job['scope'],
        'delta': jsonEncode(update),
      },
    );
    if (rows.isNotEmpty) job.addAll(update);
  } on Exception {
    // The committed request still carries its labelled fallback.
    return;
  }
}

const _freightActions = {
  'freightQuote',
  'freightSelect',
  'freightCounter',
  'freightReject',
  'freightApprove',
  'recordExpense',
};

J _terms(J p, String mode, J? prior) {
  if (!_modes.contains(mode)) reject('Choose a transportation arrangement');
  final hired = mode == 'ReLoop';
  final volume = _cost(p, 'volume', prior?['volume'] ?? 0);
  if (hired && volume == 0) reject('Add the load volume in litres');
  final fallbackPayer = const ['buyer', 'supplier', 'requester'].contains(prior?['payer'])
      ? prior!['payer'] as String
      : 'buyer';
  return {
    'deliveryMethod': mode,
    'volume': volume,
    'payer': hired
        ? _choice(p, 'payer', const [
            'buyer',
            'supplier',
            'requester',
          ], fallbackPayer)
        : 'none',
    'cost': hired
        ? _cost(p, 'cost', prior?['cost'] ?? prior?['budget'] ?? 0)
        : 0,
  };
}

Set<int> _parties(J j) => {
  j['buyerId'] as int,
  if (j['requesterId'] is int) j['requesterId'] as int,
  for (final x in j['parts']) x['owner'] as int,
};
J _stop(J x) => {
  'location': x['location'],
  if (x['geo'] != null)
    'geo': publicGeo(
      x['geo'],
      isHousehold: x['sellerRole'] == 'Household',
      isOwner: false,
    ),
};

void _openFreight(
  J terms,
  J dest,
  List<J> parts,
  J Function(String, J) add,
  List offers,
  DateTime now, {
  J? offer,
  bool standalone = false,
  int? requesterId,
}) {
  final kg = parts.fold<int>(0, (v, x) => v + (x['kg'] as int));
  final buyer = offer?['buyerId'] ?? dest['owner'];
  final demand = offer == null ? dest['id'] : offer['demandId'];
  if (!standalone &&
      offers.any(
        (o) =>
            o['freight'] == true &&
            o['status'] == 'Open' &&
            o['buyerId'] == buyer &&
            o['demandId'] == demand &&
            (o['parts'] as List).any(
              (a) =>
                  (a['id'] ?? 0) > 0 &&
                  parts.any(
                    (b) => b['id'] == a['id'] && a['owner'] == b['owner'],
                  ),
            ),
      ))
    reject('A transport request is already open for this load');
  final stops = [...parts, dest];
  double km = 0;
  for (var i = 1; i < stops.length; i++) {
    final distance = haversineKm(coordsOf(stops[i - 1]), coordsOf(stops[i]));
    if (distance == null) {
      km = 0;
      break;
    }
    km += distance;
  }
  final job = add('offers', {
    'freight': true,
    if (standalone) 'standalone': true,
    if (requesterId != null) 'requesterId': requesterId,
    'status': 'Open',
    'revision': 1,
    'parts': parts,
    'buyerId': buyer,
    'buyerName': offer?['buyerName'] ?? dest['name'] ?? 'Recipient',
    if (demand != null) 'demandId': demand,
    if (offer != null) 'offerId': offer['id'],
    ..._stop(dest),
    'material': offer?['material'] ?? dest['material'],
    'unit': _unit(offer ?? dest),
    'kg': kg,
    'km': double.parse(km.toStringAsFixed(1)),
    'distanceSource': km == 0 ? 'Unavailable' : 'Straight-line estimate',
    ...terms,
    'quotes': <J>[],
    'approved': <int>[],
    'expiresAt': now.add(const Duration(days: 3)).toIso8601String(),
  });
  if (offer != null) {
    offer['status'] = 'Transport pending';
    offer['jobId'] = job['id'];
  }
}

List<J> _jobs(List offers, J user) {
  final uid = user['id'];
  final results = <J>[];
  for (final J j in offers) {
    if (j['freight'] != true) continue;
    if (_parties(j).contains(uid)) {
      results.add(j);
      continue;
    }
    if (user['role'] != 'Transporter' ||
        j['deliveryMethod'] != 'ReLoop' ||
        (j['carrier'] != uid && (j['status'] != 'Open' || !fleetFits(user, j))))
      continue;
    final pickup = haversineKm(coordsOf(user), coordsOf(j['parts'][0]));
    results.add({
      ...j,
      'pickupKm': pickup,
      'quotes': [
        for (final q in j['quotes'])
          if (q['carrier'] == uid) q,
      ],
    });
  }
  results.sort(
    (a, b) => ((a['pickupKm'] ?? 0) + (a['km'] ?? 0)).compareTo(
      (b['pickupKm'] ?? 0) + (b['km'] ?? 0),
    ),
  );
  return results;
}

void _freight(
  String action,
  J p,
  J user,
  List users,
  J Function(String, dynamic) get,
  J Function(String, J) add,
  void Function(int) invalidate,
  DateTime now,
) {
  final uid = user['id'];
  if (action == 'recordExpense') {
    final o = get('orders', p['orderId']);
    if (o['carrier'] != uid ||
        o['deliveryMethod'] != 'ReLoop' ||
        o['status'] != 'Delivered')
      reject('Select your completed trip');
    o['expense'] = _cost(p, 'expense', null);
    return;
  }
  final j = get('offers', p['jobId']);
  if (j['freight'] != true ||
      j['status'] != 'Open' ||
      j['revision'] != p['revision'])
    reject('Terms changed. Review the current request');
  final parties = _parties(j);
  final party = parties.contains(uid);
  final hired = j['deliveryMethod'] == 'ReLoop';
  final selected = hired && uid == j['carrier'];
  final quotes = j['quotes'] as List;
  final approved = j['approved'] as List;
  void reset() {
    approved.clear();
    j.remove('carrier');
  }

  switch (action) {
    case 'freightQuote':
      if (!hired ||
          party ||
          user['role'] != 'Transporter' ||
          !fleetFits(user, j))
        reject('Incompatible vehicle or service area');
      final cost = amount(p, 'cost');
      final pickupKm = haversineKm(coordsOf(user), coordsOf(j['parts'][0]));
      quotes.removeWhere((q) => q['carrier'] == uid);
      quotes.add({
        'carrier': uid,
        'name': user['name'],
        'vehicle': user['vehicle'],
        if (user['pricing'] != null) 'pricing': user['pricing'],
        if (user['rate'] != null) 'rate': user['rate'],
        if (user['vehicleCapacity'] != null) 'capacity': user['vehicleCapacity'],
        if (pickupKm != null) 'pickupKm': double.parse(pickupKm.toStringAsFixed(1)),
        'cost': cost,
      });
      quotes.sort((a, b) => a['cost'].compareTo(b['cost']));
      if (selected) reset();
    case 'freightSelect':
      if (!party || !hired) reject('Only material parties can choose a quote');
      final q =
          quotes.where((q) => q['carrier'] == p['carrier']).firstOrNull ??
          reject('Quote unavailable');
      reset();
      j['carrier'] = q['carrier'];
      j['cost'] = q['cost'];
    case 'freightCounter':
      if (!party) reject('Only material parties may change the arrangement');
      final terms = _terms(p, p['deliveryMethod'] ?? j['deliveryMethod'], j);
      if (terms['deliveryMethod'] == 'ReLoop' && _unit(j) != 'kg')
        reject('Use a weighed load');
      j.addAll(terms);
      reset();
      quotes.clear();
    case 'freightReject':
      if (!party && !selected) reject('Not a participant');
      if (selected) {
        quotes.removeWhere((q) => q['carrier'] == uid);
        reset();
      } else {
        j['status'] = 'Declined';
        if (j['offerId'] != null)
          get('offers', j['offerId'])['status'] = 'Declined';
      }
    case 'freightApprove':
      if ((!party && !selected) ||
          approved.contains(uid) ||
          (hired && j['carrier'] == null))
        reject('Review the selected quote and participants');
      final requiredIds = {...parties, if (hired) j['carrier']};
      if (requiredIds.every((id) => id == uid || approved.contains(id))) {
        if (hired) {
          final J? driver = users
              .where((u) => u['id'] == j['carrier'])
              .firstOrNull;
          if (driver == null ||
              driver['role'] != 'Transporter' ||
              !fleetFits(driver, j) ||
              !quotes.any(
                (q) => q['carrier'] == driver['id'] && q['cost'] == j['cost'],
              ))
            reject('Carrier unavailable. Request a new quote');
        }
        _bookFreight(j, get, add, invalidate, now);
      }
      approved.add(uid);
    default:
      reject('Unknown transport action');
  }
  j['revision']++;
}

void _bookFreight(
  J j,
  J Function(String, dynamic) get,
  J Function(String, J) add,
  void Function(int) invalidate,
  DateTime now,
) {
  final parts = (j['parts'] as List).cast<J>();
  final J? d = j['demandId'] == null ? null : get('demands', j['demandId']);
  if (d != null &&
      (d['owner'] != j['buyerId'] ||
          d['kg'] < j['kg'] ||
          d['closed'] == true ||
          d['location'] != j['location'] ||
          d['deadline'] != null && !DateTime.parse(d['deadline']).isAfter(now)))
    reject('Demand changed');
  final stock = <int, J>{};
  for (final a in parts) {
    if (a['id'] == 0 && (j['offerId'] != null || j['standalone'] == true)) {
      continue;
    }
    final x = get('supplies', a['id']);
    if (stock.containsKey(x['id']) ||
        x['owner'] != a['owner'] ||
        x['closed'] == true ||
        x['kg'] < a['kg'] ||
        x['location'] != a['location'] ||
        x['hubId'] != a['hubId'] ||
        _unit(x) != _unit(j) ||
        _categoryOf(x['material']) != _categoryOf(j['material']) ||
        (x['quality'] ?? 'Mixed') != a['quality'] ||
        x['price'] != (a['listedPrice'] ?? a['price']) ||
        x['intent'] == 'Donate' && a['price'] != 0)
      reject('Supply changed. Request a new agreement');
    stock[x['id']] = x;
  }
  final mode = j['deliveryMethod'];
  final buyer = j['buyerId'];
  final carrier = mode == 'ReLoop'
      ? j['carrier']
      : mode == 'Buyer pickup'
      ? buyer
      : parts.first['owner'];
  final manifest = <J>[];
  int remaining = j['cost'], weight = j['kg'];
  for (final a in parts) {
    final x = stock[a['id']];
    if (x != null) {
      x['kg'] -= a['kg'];
      invalidate(x['id']);
    }
    final share = j['payer'] == 'supplier' && j['standalone'] != true
        ? (remaining * (a['kg'] as int)) ~/ weight
        : 0;
    remaining -= share;
    weight -= a['kg'] as int;
    manifest.add({...a, 'freightShare': share});
  }
  if (d != null) d['kg'] -= j['kg'];
  final order = add('orders', {
    for (final key in [
      'buyerId',
      'requesterId',
      'standalone',
      'demandId',
      'offerId',
      'material',
      'unit',
      'kg',
      'volume',
      'km',
      'distanceSource',
      'cost',
      'payer',
      'deliveryMethod',
      'location',
      'geo',
    ])
      if (j[key] != null) key: j[key],
    'owner': buyer,
    'name': j['buyerName'],
    'parts': manifest,
    'jobId': j['id'],
    'carrier': carrier,
    'tripId': mode == 'Buyer pickup' ? -1 : -2,
    'trip': mode == 'ReLoop'
        ? (j['quotes'] as List).firstWhere(
            (q) => q['carrier'] == carrier,
          )['name']
        : mode,
    'solo': 0,
    if (j['standalone'] != true)
      'plannedMethod': d == null
          ? 'Recycle'
          : _plan(d, stock.values.firstOrNull ?? j),
    'status': 'Accepted',
    'secureHandoff': true,
    'acceptedAt': now.toIso8601String(),
    'updated': now.toIso8601String(),
    'expiresAt': now.add(const Duration(hours: 24)).toIso8601String(),
  });
  j['status'] = 'Confirmed';
  j['orderId'] = order['id'];
  if (j['offerId'] != null) get('offers', j['offerId'])['status'] = 'Agreed';
}
