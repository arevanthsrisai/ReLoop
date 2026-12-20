// Run via freight_seed.py without arguments; no network or database.
import 'dart:convert';
import 'dart:io';
import 'package:reloop_server/src/market.dart';

void check(bool value, String label) {
  if (!value) throw StateError(label);
}

void main() {
  final J s = {...initial(), ...jsonDecode(stdin.readLineSync()!)};
  final password = s.remove('password');
  final sessions = <int, String>{};
  J call(int id, String action, [J fields = const {}]) =>
      apply(s, action, {'token': sessions[id], ...fields});
  for (final J u in s['users']) {
    final auth = apply(s, 'login', {'email': u['email'], 'password': password});
    sessions[u['id']] = auth['token'];
    final view = call(u['id'], 'snapshot', {'live': true, 'cityDemo': true});
    check(view['judging'] && view['locked'] && !view['cityDemo'], 'scope');
    if (u['role'] == 'Transporter') {
      check(
        view['freight'].any((x) => x['status'] == 'Open'),
        'no compatible jobs',
      );
    }
  }
  for (final J job in s['offers']) {
    if (job['status'] != 'Open') continue;
    void act(int id, String action, [J fields = const {}]) {
      call(id, action, {
        'jobId': job['id'],
        'revision': job['revision'],
        ...fields,
      });
    }

    final buyer = job['buyerId'];
    if (job['deliveryMethod'] == 'ReLoop') {
      final driver = job['quotes'].last['carrier'];
      act(driver, 'freightQuote', {'cost': 395});
      act(buyer, 'freightSelect', {'carrier': driver});
      act(driver, 'freightApprove');
    } else {
      check(job['cost'] == 0, 'unexpected delivery charge');
    }
    for (final part in job['parts']) {
      act(part['owner'], 'freightApprove');
    }
    check(job['status'] == 'Open', 'premature confirmation');
    act(buyer, 'freightApprove');
    check(job['status'] == 'Confirmed', 'not booked');
  }
  check(
    s['orders'].length == 6 &&
        s['supplies'].every((x) => x['kg'] == 0) &&
        s['demands'].every((x) => x['kg'] == 0),
    'allocation mismatch',
  );
  print(
    'PASS: judging logins, fleet visibility, quotes, all three bookings and stock',
  );
}
