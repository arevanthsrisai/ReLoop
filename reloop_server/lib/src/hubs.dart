part of 'market.dart';

String _future(J p, String key, DateTime now) {
  final d = DateTime.tryParse(text(p, key));
  if (d == null ||
      !d.isUtc ||
      !d.isAfter(now) ||
      d.difference(now).inDays > 366)
    reject('Choose a future time within one year for $key');
  return d.toIso8601String();
}

int _cost(J p, String k, int? fallback, {int low = 0, int high = 1000000}) {
  final n = p[k] ?? fallback;
  if (n is! int || n < low || n > high) reject('Check $k');
  return n;
}

J _hubView(J hub, List lots, List demands, List orders, DateTime now) {
  final group = lots.where((x) => x['hubId'] == hub['id'] && x['kg'] > 0);
  final kg = group.fold<int>(0, (n, x) => n + (x['kg'] as int));
  final locked = orders
      .where((x) => ['Accepted', 'Failed', 'Disputed'].contains(x['status']))
      .expand((x) => x['parts'] as List)
      .where((x) => x['hubId'] == hub['id'])
      .fold<int>(0, (n, x) => n + (x['kg'] as int));
  final value = group.fold<int>(
    0,
    (n, x) => n + (x['kg'] as int) * (x['price'] as int),
  );
  final buyers = demands
      .where(
        (d) =>
            d['kg'] > 0 &&
            d['material'] == hub['material'] &&
            d['round'] == null &&
            d['region'] == hub['region'] &&
            (d['deadline'] == null ||
                d['deadline'].compareTo(hub['scheduledAt']) >= 0) &&
            group.any(
              (x) =>
                  x['price'] <= d['price'] &&
                  _grade(x) >= _grades.indexOf(d['minQuality'] ?? 'Any') &&
                  (d['localOnly'] != true || _near(x, d)),
            ),
      )
      .map((d) => d['owner'])
      .toSet();
  return {
    ...hub,
    'kg': kg,
    'reserved': locked,
    'value': value,
    'buyers': buyers.length,
    'viable':
        kg >= hub['target'] &&
        (hub['handlingCost'] == 0 || value > hub['handlingCost']) &&
        buyers.isNotEmpty &&
        DateTime.parse(hub['scheduledAt']).isAfter(now),
  };
}

void _quote(J trip, int kg, int materialCost) {
  final cost = trip['cost'] as int;
  trip['utilization'] = (100 * kg / trip['capacity']).round();
  if (trip['id'] > 0) {
    final litres = trip['km'] / (trip['efficiency'] ?? 12);
    final outlay =
        (litres * (trip['fuelPrice'] ?? 95)).round() + (trip['overhead'] ?? 0);
    trip.addAll({
      'fuelLitres': double.parse(litres.toStringAsFixed(2)),
      'dieselKg': double.parse((litres * 2.64).toStringAsFixed(2)),
      'operatingCost': outlay,
      'net': cost - outlay,
    });
  }
  trip['warning'] = cost > materialCost
      ? 'Freight exceeds material value'
      : (trip['net'] ?? 0) < 0
      ? 'Quoted fee is below estimated operating cost'
      : '';
}
