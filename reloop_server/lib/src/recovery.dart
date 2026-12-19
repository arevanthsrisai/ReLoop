part of 'market.dart';

const _grades = ['Any', 'Mixed', 'Sorted', 'Ready'];
const _methods = [
  'Reuse',
  'Repair',
  'Refurbish',
  'Remanufacture',
  'Recycle',
  'Dispose',
];
String _choice(J data, String key, List<String> choices, String fallback) {
  final v = data[key] ?? fallback;
  if (!choices.contains(v)) reject('Check $key');
  return v;
}

int _grade(J v) => _grades.indexOf(v['quality'] ?? 'Mixed');
String _place(J x) => (x['location'] as String).trim().toLowerCase();
bool _near(J x, J d) => _place(x) == _place(d);
String _route(J lot) {
  final kind = lot['material'];
  if (['Reusable', 'Wood', 'Textiles'].contains(kind))
    return _grade(lot) == 3 ? 'Reuse' : 'Repair';
  if (['Steel', 'Aluminium', 'Metal'].contains(kind) && _grade(lot) >= 2)
    return 'Remanufacture';
  return 'Recycle';
}

String _plan(J demand, J lot) =>
    demand['recovery'] == null || demand['recovery'] == 'Auto'
    ? _route(lot)
    : demand['recovery'];
// Use a comparable cost per kg for the ordering, not an actual freight quote.
num _priority(J lot, J d) {
  final route = _route(lot);
  final preferred = _plan(d, lot);
  final fit = preferred == route ? 0 : 1;
  final grade = _grade(lot);
  final price = d['price'] == 0 ? 0 : lot['price'] / d['price'];
  return fit * 0.4 +
      _methods.indexOf(route) * 0.10 +
      (3 - grade) * 0.06 +
      (_near(lot, d) ? 0 : 0.15) +
      price * 0.35;
}

// EPA WARM v16 Exhibit 5-3, landfill minus recycling, metric tons per US short ton.
double? _avoided(String material, String? method, int kg) {
  if (method != 'Recycle') return null;
  final factor = const {'PET': 1.06, 'HDPE': 0.78}[material];
  return factor == null
      ? null
      : double.parse((kg * factor * 1000 / 907.18474).toStringAsFixed(2));
}

int _value(J o) => (o['parts'] as List).fold<int>(
  0,
  (n, p) => n + (p['kg'] as int) * ((p['price'] ?? 0) as int),
);
J _passport(J order) => {
  ...order,
  'value': _value(order),
  'co2Kg': _avoided(order['material'], order['method'], order['kg']),
};
J _metrics(List orders, int uid) {
  final counts = {for (final m in _methods) m: 0};
  final members = <int>{};
  int rejected = 0,
      collected = 0,
      delivered = 0,
      recovered = 0,
      covered = 0,
      value = 0,
      baseline = 0,
      freight = 0,
      earnings = 0,
      handling = 0,
      proceeds = 0;
  double carbon = 0;
  for (final J o in orders) {
    if (['Collected', 'Delivered', 'Rejected'].contains(o['status']))
      collected +=
          (o['kg'] as int) +
          (o['status'] == 'Delivered' ? (o['rejectedKg'] ?? 0) as int : 0);
    rejected += o['status'] == 'Rejected'
        ? o['kg'] as int
        : (o['rejectedKg'] ?? 0) as int;
    if (o['status'] != 'Delivered') continue;
    final kg = o['kg'] as int;
    delivered += kg;
    baseline += o['solo'] as int;
    freight += o['cost'] as int;
    members.addAll([o['owner'], o['carrier']]);
    if (o['carrier'] == uid && o['tripId'] != -1) earnings += o['cost'] as int;
    for (final p in o['parts']) {
      members.add(p['owner']);
      if (p['owner'] == uid) handling += (p['handlingShare'] ?? 0) as int;
      if (p['owner'] == uid)
        proceeds += (p['kg'] as int) * ((p['price'] ?? 0) as int);
    }
    final method = o['method'];
    if (!counts.containsKey(method) || o['recoveredAt'] == null) continue;
    counts[method] = counts[method]! + kg;
    if (method == 'Dispose') continue;
    recovered += kg;
    value += _value(o);
    final estimate = _avoided(o['material'], method, kg);
    if (estimate != null) {
      covered += kg;
      carbon += estimate;
    }
  }
  return {
    'communityKg': delivered,
    'earnings': earnings,
    'proceeds': proceeds,
    'handling': handling,
    'netProceeds': proceeds - handling,
    'impact': {
      'recoveredKg': recovered,
      'collectedKg': collected,
      'refurbishedKg': counts['Refurbish'],
      'disposedKg': counts['Dispose'],
      'rejectedKg': rejected,
      'reusedKg': counts['Reuse'],
      'repairedKg': counts['Repair'],
      'remanufacturedKg': counts['Remanufacture'],
      'recycledKg': counts['Recycle'],
      'co2Kg': double.parse(carbon.toStringAsFixed(2)),
      'coveredKg': covered,
      'value': value,
      'participants': members.length,
      'rate': delivered == 0 ? 0 : (100 * recovered / delivered).round(),
      'freight': freight,
      'baseline': baseline,
    },
  };
}

List<String> _notices(List orders, List offers, int uid) => [
  for (final o in orders.reversed)
    if (o['owner'] == uid ||
        o['carrier'] == uid ||
        o['parts'].any((p) => p['owner'] == uid || p['hubOwner'] == uid))
      "#${o['id']} · ${o['kg']} kg ${o['material']} · ${o['method'] ?? o['status']}${o['owner'] == uid && o['status'] == 'Delivered' && o['method'] == null ? ' — confirm recovery' : ''}",
  for (final o in offers.reversed)
    if (o['owner'] == uid || o['seller'] == uid)
      "Bid #${o['id']} · ${o['kg']} kg at ₹${o['price']}/kg · ${o['status']}",
];
