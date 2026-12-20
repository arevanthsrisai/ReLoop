import 'dart:convert';
import 'dart:math';
import 'package:reloop_client/reloop_client.dart';

void main(List<String> args) async {
  final c = Client(args.first);
  final id = DateTime.now().microsecondsSinceEpoch;
  final pw = base64Url.encode(
    List.generate(20, (_) => Random.secure().nextInt(256)),
  );
  String token = '';
  bool demo = true;
  Future<Map> call(String a, [Map data = const {}, bool fail = false]) async {
    final r = jsonDecode(
      await c.market.exchange(
        a,
        jsonEncode({'token': token, 'demo': demo, ...data}),
      ),
    );
    if (r.containsKey('error') != fail)
      throw StateError('$a: ${r['error'] ?? 'unexpected success'}');
    return r;
  }

  void verify(bool b) {
    if (!b) throw StateError('Failed invariant');
  }

  final cred = {
    'email': 'test$id@example.invalid',
    'password': pw,
    'role': 'Industry',
    'location': 'Amaravati',
    'name': 'QA demo',
  };
  await call('register', cred);
  await call('login', {...cred, 'password': 'nottherightpass'}, true);
  token = (await call('login', cred))['token'];
  final seed = await call('seed');
  verify(seed['supplies'].length == 5);
  final d = {'demandId': seed['demands'][0]['id']};
  final m = await call('match', d);
  verify(
    m['left'] == 0 &&
        m['parts'].length == 5 &&
        m['options'].length == 3 &&
        m['options'].last['id'] == -1,
  );
  final booking = {...d, 'parts': m['parts'], 'tripId': m['options'][0]['id']};
  final race = await Future.wait(
    List.generate(
      2,
      (_) async => jsonDecode(
        await c.market.exchange(
          'accept',
          jsonEncode({'token': token, 'demo': true, ...booking}),
        ),
      ),
    ),
  );
  verify(race.where((v) => v['error'] != null).length == 1);
  final o = race.singleWhere((v) => v['error'] == null)['orders'].single;
  await call('accept', booking, true);
  final key = {'orderId': o['id']};
  await call('deliver', key, true);
  await call('pickup', key);
  await call('deliver', key);
  await call('deliver', key, true);
  final recover = {...key, 'method': 'Recycle'};
  final recovered = await call('recover', recover);
  verify(
    recovered['impact']['recycledKg'] == 100 &&
        recovered['impact']['coveredKg'] == 100 &&
        recovered['impact']['rate'] == 100,
  );
  await call('recover', recover, true);
  await call('logout');
  token = (await call('login', cred))['token'];
  final saved = (await call('snapshot'))['orders'][0];
  verify(
    saved['method'] == 'Recycle' &&
        saved['recoveredAt'] != null &&
        saved['co2Kg'] > 0,
  );
  verify(
    saved['status'] == 'Delivered' &&
        saved['kg'] == 100 &&
        saved['solo'] - saved['cost'] == 520,
  );
  await call('supply', {
    'material': 'Glass',
    'price': 8,
    'kg': 7,
    'location': 'Amaravati',
  });
  await call('demand', {
    'deliveryMethod': 'Buyer pickup',
    'material': 'Glass',
    'price': 9,
    'kg': 12,
    'location': 'Amaravati',
  });
  final state = await call('trip', {
    'capacity': 50,
    'km': 3,
    'cost': 120,
    'location': 'Amaravati',
  });
  verify(
    (await call('match', {'demandId': state['demands'].first['id']}))['left'] ==
        5,
  );
  final repeat = await call('replay');
  verify(
    repeat['communityKg'] == 100 &&
        repeat['supplies'].where((x) => x['material'] == 'PET').length == 5,
  );
  await call('replay', {}, true);
  demo = false;
  verify((await call('snapshot'))['orders'].isEmpty);
  final city = await call('snapshot', {'cityDemo': true});
  final again = await call('snapshot', {'cityDemo': true});
  verify(
    city['cityDemo'] == true &&
        city['orders'].isNotEmpty &&
        city['supplies'].isNotEmpty &&
        city['supplies'].length == again['supplies'].length &&
        city['impact']['recoveredKg'] > 0,
  );
  await call('logout');
  await call('snapshot', {}, true);
  print(
    'PASS: auth, demo isolation, inventory, partial and full match, transport, concurrent duplicate rejection, private replay, pickup, delivery, 100 kg / INR 520 estimated saving, recovery, re-login, Hyderabad idempotence, logout',
  );
  c.close();
}
