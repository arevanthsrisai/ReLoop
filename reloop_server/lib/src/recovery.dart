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

String _categoryOf(dynamic material) =>
    const {
      'PET': 'Plastics',
      'HDPE': 'Plastics',
      'Plastic': 'Plastics',
      'Paper': 'Paper & Cardboard',
      'Cardboard': 'Paper & Cardboard',
      'Metal': 'Metals',
      'Steel': 'Metals',
      'Aluminium': 'Metals',
      'Reusable': 'Need Repairs',
      'Reusable Goods': 'Need Repairs',
      'Wood': 'Wood Waste',
      'Other': 'Miscellaneous',
    }[material] ??
    (materials.contains(material) ? material as String : 'Miscellaneous');

const _areaCoords = <String, (double, double)>{
  'kukatpally': (17.4849, 78.4138),
  'jeedimetla': (17.5150, 78.4580),
  'balanagar': (17.4694, 78.4480),
  'miyapur': (17.4968, 78.3614),
  'uppal': (17.4018, 78.5602),
  'nacharam': (17.4328, 78.5522),
  'gachibowli': (17.4401, 78.3489),
  'lb nagar': (17.3457, 78.5522),
  'secunderabad': (17.4399, 78.4983),
  'kondapur': (17.4622, 78.3568),
  'begumpet': (17.4447, 78.4664),
  'kompally': (17.5356, 78.4856),
  'malkajgiri': (17.4508, 78.5260),
  'tarnaka': (17.4281, 78.5326),
  'moosapet': (17.4682, 78.4265),
  'hyderabad': (17.3850, 78.4867),
  'amaravati': (16.5131, 80.5165),
};

(double, double)? _coords(String location) {
  final lower = location.trim().toLowerCase();
  for (final entry in _areaCoords.entries) {
    if (lower.contains(entry.key)) return entry.value;
  }
  return null;
}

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
      proceeds = 0,
      personalSpend = 0,
      personalSoldKg = 0,
      personalPurchasedKg = 0,
      personalCompletedSales = 0,
      personalCompletedPurchases = 0,
      personalRecoveredKg = 0,
      collectorRevenue = 0,
      collectorExpenses = 0,
      collectorTransportedKg = 0,
      collectorCompleted = 0;
  double carbon = 0, personalCo2 = 0;
  final personalSoldByMaterial = <String, int>{};
  final personalPurchasedByMaterial = <String, int>{};
  final collectorByMaterial = <String, int>{};
  final collectorBuyerCounts = <String, int>{};
  for (final J o in orders) {
    final mass = _unit(o) == 'kg';
    if (mass && o['status'] == 'Accepted')
      collected += (o['pickedQuantity'] ?? 0) as int;
    if (mass && ['Collected', 'Delivered', 'Rejected'].contains(o['status']))
      collected +=
          (o['kg'] as int) +
          (o['status'] == 'Delivered' ? (o['rejectedKg'] ?? 0) as int : 0);
    if (mass)
      rejected += o['status'] == 'Rejected'
          ? o['kg'] as int
          : (o['rejectedKg'] ?? 0) as int;
    if (o['status'] != 'Delivered') continue;
    final kg = mass ? o['kg'] as int : 0;
    delivered += kg;
    baseline += o['solo'] as int;
    freight += o['cost'] as int;
    members.addAll([o['owner'], o['carrier']]);
    if (o['carrier'] == uid &&
        ((o['tripId'] ?? -1) > 0 || o['deliveryMethod'] == 'ReLoop'))
      earnings += o['cost'] as int;
    if (o['carrier'] == uid) {
      collectorCompleted++;
      collectorTransportedKg += kg;
      final mat = _categoryOf(o['material']);
      collectorByMaterial[mat] = (collectorByMaterial[mat] ?? 0) + kg;
      final bName = (o['name'] ?? 'Buyer #${o['owner']}').toString();
      collectorBuyerCounts[bName] = (collectorBuyerCounts[bName] ?? 0) + 1;
      if (o['collectorModel'] == 'aggregation') {
        final spread =
            ((o['industryPayment'] as int?) ?? 0) -
            ((o['supplierPayments'] as int?) ?? _value(o));
        collectorRevenue += spread;
        collectorExpenses += (o['operatingCost'] as int?) ?? 0;
      } else if ((o['tripId'] ?? -1) != -1 && (o['tripId'] ?? -1) != -2) {
        collectorRevenue += o['cost'] as int? ?? 0;
        collectorExpenses += (o['operatingCost'] as int?) ?? 0;
      }
    }
    final selfMove =
        o['demandId'] == null &&
        o['offerId'] == null &&
        (o['parts'] as List).every((p) => p['owner'] == o['owner']);
    final transportOnly = o['standalone'] == true || selfMove;
    final isBuyer =
        !transportOnly && (o['owner'] == uid || o['buyerId'] == uid);
    if (isBuyer) {
      personalCompletedPurchases++;
      personalPurchasedKg += kg;
      personalSpend +=
          _value(o) +
          ((o['payer'] == null || o['payer'] == 'buyer')
              ? (o['cost'] as int? ?? 0)
              : 0);
      final mat = _categoryOf(o['material']);
      personalPurchasedByMaterial[mat] =
          (personalPurchasedByMaterial[mat] ?? 0) + kg;
    }
    var soldInOrder = false;
    if (!transportOnly) {
      for (final p in o['parts']) {
        members.add(p['owner']);
        if (p['owner'] == uid) {
          soldInOrder = true;
          final pkg = p['kg'] as int;
          handling += (p['handlingShare'] ?? 0) as int;
          proceeds +=
              pkg * ((p['price'] ?? 0) as int) -
              (p['freightShare'] as int? ?? 0);
          personalSoldKg += mass ? pkg : 0;
          final mat = _categoryOf(o['material']);
          personalSoldByMaterial[mat] =
              (personalSoldByMaterial[mat] ?? 0) + (mass ? pkg : 0);
        }
      }
    }
    if (soldInOrder) personalCompletedSales++;
    if (o['standalone'] == true) continue;
    final method = o['method'];
    if (!mass || !counts.containsKey(method) || o['recoveredAt'] == null)
      continue;
    counts[method] = counts[method]! + kg;
    if (method == 'Dispose') continue;
    recovered += kg;
    value += _value(o);
    final estimate = _avoided(o['material'], method, kg);
    if (estimate != null) {
      covered += kg;
      carbon += estimate;
    }
    if (isBuyer || soldInOrder) {
      personalRecoveredKg += kg;
      if (estimate != null) personalCo2 += estimate;
    }
  }
  return {
    'communityKg': delivered,
    'earnings': earnings,
    'proceeds': proceeds,
    'handling': handling,
    'netProceeds': proceeds - handling,
    'personal': {
      'salesEarnings': proceeds - handling,
      'purchaseSpend': personalSpend,
      'completedSales': personalCompletedSales,
      'completedPurchases': personalCompletedPurchases,
      'completedTransactions':
          personalCompletedSales + personalCompletedPurchases,
      'soldKg': personalSoldKg,
      'purchasedKg': personalPurchasedKg,
      'recoveredKg': personalRecoveredKg,
      'co2Kg': double.parse(personalCo2.toStringAsFixed(2)),
      'soldByMaterial': personalSoldByMaterial,
      'purchasedByMaterial': personalPurchasedByMaterial,
    },
    'collector': {
      'earnings': collectorRevenue,
      'expenses': collectorExpenses,
      'netEarnings': collectorRevenue - collectorExpenses,
      'transportedKg': collectorTransportedKg,
      'completedCollections': collectorCompleted,
      'recurringPartners': collectorBuyerCounts.values
          .where((c) => c >= 2)
          .length,
      'partnerDeliveries': collectorBuyerCounts,
      'byMaterial': collectorByMaterial,
    },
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
      "#${o['id']} · ${o['kg']} ${o['unit'] ?? 'kg'} ${o['material']} · ${o['method'] ?? o['status']}${o['status'] == 'Accepted' && o['pickedQuantity'] != null
          ? ' · ${o['pickedQuantity']} picked up'
          : o['status'] == 'Collected' && o['deliveredQuantity'] != null
          ? ' · ${o['deliveredQuantity']} received'
          : ''}${o['standalone'] != true && o['owner'] == uid && o['status'] == 'Delivered' && o['method'] == null ? ' — confirm recovery' : ''}",
  for (final o in offers.reversed.where(
    (o) => o['agreement'] != true && o['freight'] != true,
  ))
    if (o['owner'] == uid ||
        o['seller'] == uid ||
        o['buyerId'] == uid ||
        o['sellerId'] == uid)
      "${o['direction'] == 'sell' ? 'Sale proposal' : 'Purchase proposal'} #${o['id']} · ${o['kg']} ${o['unit'] ?? 'kg'} ${o['material'] ?? ''} at ₹${o['price']}/${o['unit'] ?? 'kg'} · ${o['status']}${o['awaitingParty'] == uid && ['Pending', 'Countered', 'Shortlisted'].contains(o['status']) ? ' — your response needed' : ''}",
];
