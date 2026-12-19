// Exercise the real private snapshot and opportunity engine on disposable PostgreSQL.
import 'dart:convert';
import 'dart:io';
import 'package:reloop_server/src/market.dart';

Future<void> main() async {
  if (Platform.environment['PGHOST'] != '127.0.0.1')
    throw StateError('Loopback only');
  final tag = DateTime.now().microsecondsSinceEpoch;
  var token = '';
  Future<J> call(String action, J data) async {
    final r =
        jsonDecode(
              await exchangeMarket(
                action,
                jsonEncode({'token': token, 'cityDemo': true, ...data}),
              ),
            )
            as J;
    if (r['error'] != null) throw StateError('$action: ${r['error']}');
    return r;
  }

  try {
    final registered = await call('register', {
      'email': 'activity$tag@example.invalid',
      'name': 'Local catalog QA',
      'password': 'local-only-$tag',
      'role': 'Collector',
      'location': 'Miyapur, Hyderabad',
    });
    token = registered['token'];
    for (var i = 0; i < 2; i++) {
      await call('snapshot', {});
    }
    final opportunities =
        (await call('collectorOpportunities', {}))['opportunities'] as List;
    final clusters = opportunities
        .where((v) => v['supplierCount'] > 1)
        .toList();
    final partial = clusters
        .where((v) => v['combinedKg'] < v['requiredKg'])
        .length;
    if (clusters.length < 15 || partial == 0 || partial == clusters.length)
      throw StateError('Missing distinct full/partial clusters');
    print(
      '${opportunities.length} opportunities; ${clusters.length} multi-listing clusters (${clusters.length - partial} full, $partial partial)',
    );
  } finally {
    await pool.close();
  }
}
