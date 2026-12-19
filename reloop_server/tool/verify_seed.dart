import 'dart:io';
import 'dart:convert';
import 'package:reloop_server/src/market.dart';

void check(bool ok) {
  if (!ok) throw StateError('Demo contract failed');
}

void main() {
  final J s = jsonDecode(stdin.readLineSync()!);
  J call(String role, String action, [J data = const {}]) {
    final u = s['users'].firstWhere(
      (x) =>
          x['email'] == '$role@test.com' ||
          role == 'host' && x['id'] == s['judging26']['host'],
    );
    u['session'] = hash(role);
    u['expires'] = DateTime.now()
        .add(Duration(minutes: 1))
        .millisecondsSinceEpoch;
    return apply(s, action, {'token': role, ...data});
  }

  final h = call('host', 'snapshot');
  check(
    h['judging'] &&
        h['history'].length > 5 &&
        h['offers'].length >= 2 &&
        h['orders'].length == 4,
  );
  check(call('host', 'snapshot', {'live': true})['supplies'].isEmpty);
  final ind = call('industry', 'snapshot', {'live': true});
  check(
    ind['judging'] &&
        ind['supplies'].length == 26 &&
        ind['demands'].length == 9,
  );
  for (final d in ind['demands']) {
    final args = {'demandId': d['id']};
    final m = call('industry', 'match', args);
    check(m['left'] == 0 && m['options'].length >= 2);
    if (d['material'] == 'PET') {
      check(m['parts'].length == 5);
      final order = call('industry', 'accept', {
        ...args,
        'tripId': m['options'][0]['id'],
        'parts': m['parts'],
      })['orders'].last;
      final key = {'orderId': order['id']};
      call('transport', 'pickup', key);
      call('industry', 'deliver', key);
      check(call('host', 'snapshot')['orders'].last['status'] == 'Delivered');
    }
  }
  print(
    'PASS: seeded household, scope separation, nine matches, two quotes each, five-source booking, pickup and delivery',
  );
}
