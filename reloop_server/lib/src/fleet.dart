part of 'market.dart';

// Project legacy accounts without rewriting stored identities or losing hub rights.
String _marketRole(dynamic role) => switch (role) {
  'Individual' ||
  'Individual / Household' ||
  'Individual/Household' ||
  'Household' => 'Household',
  'Collector' || 'Aggregator' || 'Municipal' => 'Collector',
  'Industry' ||
  'Commercial' ||
  'Recycler' ||
  'Manufacturer' ||
  'Repairer' => 'Industry',
  'Transporter' => 'Transporter',
  _ => reject('Choose a role'),
};

const _carrierActions = {
  ..._transferActions,
  'freightQuote',
  'freightApprove',
  'freightReject',
  'recordExpense',
  'profile',
  'snapshot',
  'logout',
  'markRead',
  'dispute',
  'failPickup',
};
// Pricing is negotiable; a budget is not a hard ceiling on eligibility.
bool fleetFits(J user, J job) {
  final capacity = user['vehicleCapacity'],
      volume = user['volume'],
      radius = user['radius'];
  final supported = user['materials'], parts = job['parts'];
  final kg = job['kg'], litres = job['volume'];
  if (user['role'] != 'Transporter' ||
      user['available'] != true ||
      capacity is! num ||
      kg is! int ||
      kg <= 0 ||
      kg > capacity ||
      volume is! int ||
      litres is! int ||
      litres <= 0 ||
      litres > volume ||
      radius is! int ||
      radius <= 0 ||
      parts is! List ||
      parts.isEmpty ||
      supported is! List ||
      !materials.contains(job['material']) ||
      !(supported.contains(job['material']) ||
          supported.contains(_categoryOf(job['material']))))
    return false;
  final home = coordsOf(user);
  for (final stop in [...parts, job]) {
    if (stop is! J) return false;
    final distance = haversineKm(home, coordsOf(stop));
    if (distance != null) {
      if (distance > radius) return false;
    } else if (stop['location'] is! String ||
        user['location'] is! String ||
        !_near(user, stop)) {
      return false;
    }
  }
  return true;
}

J _demandTransport(J p) {
  final method = _arrangement(p, 'deliveryMethod');
  if (method != 'ReLoop' && p['budget'] != null)
    reject('Budget requires ReLoop transport');
  return {
    'deliveryMethod': method,
    if (p['budget'] != null) 'budget': _cost(p, 'budget', null),
    if (p['volume'] != null) 'volume': amount(p, 'volume'),
  };
}

String _buyerRole(J d) =>
    _marketRole(d['buyerRole'] ?? d['sellerRole'] ?? 'Industry');

J _demandView(J d, int uid) {
  final role = _buyerRole(d);
  return {
    ...d,
    'buyerRole': role,
    if (publicGeo(
          d['geo'] as J?,
          isHousehold: role == 'Household',
          isOwner: d['owner'] == uid,
        )
        case final J g)
      'geo': g,
  };
}

// All preferences are soft. Scale economics by the material value so a
// larger request cannot dominate by quoting a high price for a tiny share.
num _marketFit(J x, J d, {bool buying = false}) {
  final offered = x['kg'] as int, wanted = d['kg'] as int;
  final quantity = min(offered, wanted);
  final seller = _marketRole(x['sellerRole'] ?? 'Household'),
      buyer = _buyerRole(d);
  final bulk = _unit(x) == 'kg' && quantity >= 100;
  final preferred = buyer == 'Industry'
      ? bulk || seller != 'Household'
      : seller == 'Household' &&
            !bulk &&
            (buyer == 'Household' || buyer == 'Collector');
  final distance = haversineKm(coordsOf(x), coordsOf(d));
  final local = distance == null
      ? (_near(x, d) ? 1.0 : 0.25)
      : 10 / (10 + distance);
  final gross = quantity * ((buying ? x : d)['price'] as int);
  final sellerFee = d['deliveryMethod'] == 'Seller delivery'
      ? x['deliveryCost'] as int?
      : 0;
  final buyerFee = d['deliveryMethod'] == 'ReLoop' ? d['budget'] as int? : 0;
  final net = gross - (sellerFee ?? 0), landed = gross + (buyerFee ?? 0);
  final target = max(1, quantity * (x['price'] as int));
  final economics = buying
      ? (1 - landed / max(1, quantity * (d['price'] as int)))
      : (net - target) / target;
  final ready =
      d['deliveryMethod'] == 'Buyer pickup' ||
      (d['deliveryMethod'] == 'Seller delivery' && sellerFee != null);
  return (preferred ? 14 : 0) +
      18 * local +
      12 * quantity / (buying ? wanted : offered) +
      6 * quantity / max(offered, wanted) +
      (x['material'] == d['material'] ? 10 : 0) +
      3 * (_grade(x) - _grades.indexOf(d['minQuality'] ?? 'Any')) +
      (ready ? 7 : 0) +
      25 * economics.clamp(-1, 1) -
      15 * ((landed - net) / max(1, gross)).clamp(0, 2);
}

String _arrangement(J p, String key) {
  final value = text(p, key);
  if (!_modes.contains(value)) reject('Choose a transportation arrangement');
  return value;
}

J _fleetProfile(J p) {
  final supported = p['materials'];
  if (supported is! List ||
      supported.isEmpty ||
      supported.length > materials.length ||
      !supported.every(materials.contains))
    reject('Choose supported materials');
  if (p['available'] is! bool) reject('Specify availability');
  final pricing = text(p, 'pricing');
  if (!const ['Per km', 'Fixed', 'Negotiated'].contains(pricing))
    reject('Choose pricing');
  final phone = text(p, 'phone', max: 30);
  if (!RegExp(r'^[+0-9 ().-]+$').hasMatch(phone) ||
      phone.replaceAll(RegExp(r'\D'), '').length < 7)
    reject('Check phone');
  return {
    'phone': phone,
    'vehicle': text(p, 'vehicle', max: 80),
    'vehicleCapacity': amount(p, 'vehicleCapacity'),
    'volume': amount(p, 'volume'),
    'radius': amount(p, 'radius'),
    'materials': supported.cast<String>().toSet().toList(),
    'pricing': pricing,
    'rate': pricing == 'Negotiated' ? _cost(p, 'rate', 0) : amount(p, 'rate'),
    'available': p['available'],
  };
}
