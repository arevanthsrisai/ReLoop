// For a disposable local PostgreSQL only. Never point at production.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:reloop_server/src/market.dart';

Future<void> main() async {
  if (Platform.environment['PGHOST'] != '127.0.0.1')
    throw StateError('Local only');
  void check(bool ok) {
    if (!ok) throw StateError('Invariant failed');
  }

  final tag = DateTime.now().microsecondsSinceEpoch;
  final pw = base64Url.encode(
    List.generate(24, (_) => Random.secure().nextInt(256)),
  );
  final tokens = <String, String>{};
  const h = 'Household', a = 'Collector', b = 'Industry', c = 'Transporter';
  Future<J> call(
    String role,
    String action, [
    J data = const {},
    bool fail = false,
  ]) async {
    final out =
        jsonDecode(
              await exchangeMarket(
                action,
                jsonEncode({'token': tokens[role], ...data}),
              ),
            )
            as J;
    if (out.containsKey('error') != fail)
      throw StateError('$role $action: ${out['error'] ?? 'not denied'}');
    return out;
  }

  final city = 'Area$tag';
  J cred(String role) => {
    'role': role,
    'name': 'QA $role',
    if (role == c) ...{
      'phone': '0000000100',
      'vehicle': 'van',
      'materials': ['HDPE'],
      'vehicleCapacity': 100,
      'radius': 50,
      'volume': 220,
      'pricing': 'Fixed',
      'rate': 100,
      'available': true,
    },
    'email': '$role$tag@example.invalid',
    'password': pw,
    'location': city,
  };
  final lot = {
    'location': city,
    'kg': 18,
    'price': 12,
    'material': 'HDPE',
    'quality': 'Sorted',
    'requestId': 'lot-$tag',
  };
  try {
    for (final role in [a, h, b, c]) {
      tokens[role] = (await call(role, 'register', cred(role)))['token'];
      check((await call(role, 'snapshot'))['user']['role'] == role);
    }
    await call(h, 'scan', {'image': 'invalid', 'mime': 'image/jpeg'}, true);
    await call(h, 'trip', {}, true);
    final hub = (await call(a, 'createHub', {
      ...lot,
      'name': city,
      'target': 15,
      'handlingCost': 20,
      'capacity': 40,
      'scheduledAt': DateTime.now()
          .toUtc()
          .add(Duration(hours: 4))
          .toIso8601String(),
    }))['hubs'].last;
    final id = (await call(h, 'supply', lot))['history'].single['id'];
    check((await call(h, 'supply', lot))['history'].single['id'] == id);
    await call(a, 'joinHub', {'id': id, 'hubId': hub['id']}, true);
    await call(h, 'joinHub', {'id': id, 'hubId': hub['id']});
    final demand = (await call(b, 'demand', {
      ...lot,
      'localOnly': true,
      'price': 25,
      'deliveryMethod': 'ReLoop',
      'volume': 100,
    }))['demands'].last;
    final d = {'demandId': demand['id']};
    final match = await call(b, 'match', d);
    check(match['parts'].single['id'] == id);
    final job = (await call(b, 'requestTransport', {
      ...d,
      'parts': match['parts'],
      'deliveryMethod': 'ReLoop',
      'volume': 100,
    }))['freight'].last;
    J refJob(J j) => {'jobId': j['id'], 'revision': j['revision']};
    final q = (await call(c, 'freightQuote', {
      ...refJob(job),
      'cost': 100,
    }))['freight'].firstWhere((j) => j['id'] == job['id']);
    J current = (await call(b, 'freightSelect', {
      ...refJob(q),
      'carrier': q['quotes'].single['carrier'],
    }))['freight'].last;
    for (final role in [h, b]) {
      current = (await call(
        role,
        'freightApprove',
        refJob(current),
      ))['freight'].last;
    }
    final booking = refJob(current);
    final race = await Future.wait(
      List.generate(
        8,
        (_) async => jsonDecode(
          await exchangeMarket(
            'freightApprove',
            jsonEncode({'token': tokens[c], ...booking}),
          ),
        ),
      ),
    );
    check(race.where((x) => x['error'] == null).length == 1);
    check(race.where((x) => x['error'] != null).length == 7);
    final ref = {'orderId': (await call(a, 'snapshot'))['orders'].single['id']};
    await call(b, 'deliver', ref, true);
    for (final (issuer, quantity) in [(h, 18), (b, 16), (b, 2)]) {
      final step = (await call(
        issuer,
        'snapshot',
      ))['orders'].single['handoverSteps'].single;
      final args = {...ref, 'leg': step['leg'], 'quantity': quantity};
      final ticket = await call(issuer, 'issueTransfer', args);
      final proof = {
        ...args,
        'code': ticket['qr'],
        'reference': ticket['reference'],
      };
      await call(a, 'confirmTransfer', proof, true);
      await call(c, 'reviewTransfer', proof);
      final race = await Future.wait(
        List.generate(
          2,
          (_) async => jsonDecode(
            await exchangeMarket(
              'confirmTransfer',
              jsonEncode({...proof, 'token': tokens[c]}),
            ),
          ),
        ),
      );
      check(race.where((r) => r['confirmedTransfer'] != null).length == 1);
      if (quantity == 16)
        await call(b, 'recover', {...ref, 'method': 'Recycle'}, true);
    }
    final report = {...ref, 'method': 'Recycle'};
    await call(h, 'recover', report, true);
    await call(b, 'recover', report);
    await call(b, 'recover', report, true);
    await call(h, 'logout');
    await call(h, 'snapshot', {}, true);
    check((await call(h, 'scan', {}, true))['error'] == 'Sign in again');
    tokens[h] = (await call(h, 'login', cred(h)))['token'];
    final o = (await call(h, 'snapshot'))['orders'].single;
    check((await call(h, 'snapshot'))['netProceeds'] == 196);
    check(
      o['method'] == 'Recycle' && o['kg'] == 18 && o['transfers'].length == 3,
    );
    final cityDemo = await call(h, 'snapshot', {'cityDemo': true});
    check(cityDemo['orders'].length >= 7);
    check(
      (await call(h, 'snapshot', {'cityDemo': true}))['orders'].length ==
          cityDemo['orders'].length,
    );
    final ms = <int>[];
    await Future.wait(
      List.generate(20, (i) async {
        final clock = Stopwatch()..start();
        await call([a, b, c, h][i % 4], 'snapshot');
        ms.add(clock.elapsedMilliseconds);
      }),
    );
    ms.sort();
    print(
      'PASS 4 roles, 1/8 won, 18/18 recovered, logout and city; order ${o['id']}; 20 simultaneous snapshots p50=${ms[9]} p95=${ms[18]} ms',
    );
  } finally {
    for (final role in tokens.keys) {
      await call(role, 'logout');
    }
    await pool.close();
  }
}
