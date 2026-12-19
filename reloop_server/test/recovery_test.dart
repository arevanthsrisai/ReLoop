import 'package:test/test.dart';
import 'package:reloop_server/src/market.dart';

void main() {
  late J s;
  J call(String who, String action, [J args = const {}]) =>
      apply(s, action, {'token': who, ...args});
  const lot = {
    'material': 'PET',
    'location': 'Hyderabad',
    'kg': 20,
    'price': 24,
  };
  setUp(() {
    s = initial();
    for (final role in [
      'Commercial',
      'Manufacturer',
      'Municipal',
      'Repairer',
      'Aggregator',
      'Household',
    ]) {
      s['users'].add({
        'id': s['next']++,
        'role': role,
        'name': role,
        'location': 'Hyderabad',
        'session': hash(role),
        'expires': 4102444800000,
      });
    }
  });
  const h = 'Commercial', b = 'Manufacturer', c = 'Municipal', r = 'Repairer';
  test('quality, locality, partial booking, custody and single recovery', () {
    call(h, 'supply', {...lot, 'quality': 'Mixed'});
    call(h, 'supply', {...lot, 'quality': 'Ready', 'location': 'Pune'});
    call(h, 'supply', {...lot, 'quality': 'Sorted'});
    final d = {
      'demandId': call(b, 'demand', {
        ...lot,
        'minQuality': 'Sorted',
        'kg': 50,
        'localOnly': true,
        'recovery': 'Recycle',
      })['demands'].single['id'],
    };
    call(c, 'trip', {
      'capacity': 21,
      'cost': 150,
      'km': 4,
      'location': 'Hyderabad',
    });
    final m = call(b, 'match', d);
    expect(m['bookableKg'], 20);
    expect(m['left'], 30);
    expect(m['parts'].single['quality'], 'Sorted');
    final booking = {
      ...d,
      'parts': m['parts'],
      'expectedKg': 50,
      'tripId': m['options'].first['id'],
    };
    final result = call(b, 'accept', booking);
    expect(result['demands'].single['kg'], 30);
    expect(result['trips'].single['capacity'], 1);
    expect(() => call(b, 'accept', booking), throwsFormatException);
    final ref = {'orderId': result['orders'].single['id'], 'method': 'Recycle'};
    expect(() => call(b, 'recover', ref), throwsFormatException);
    call(c, 'pickup', {
      ...ref,
      'code': call(h, 'issueCode', {
        ...ref,
        'stage': 'pickup',
      })['orders'].single['handoffCode'],
    });
    call(b, 'deliver', {
      ...ref,
      'code': call(c, 'issueCode', {
        ...ref,
        'stage': 'deliver',
      })['orders'].single['handoffCode'],
    });
    expect(() => call(r, 'recover', ref), throwsFormatException);
    expect(
      () => call(b, 'recover', {...ref, 'method': 'Disposed'}),
      throwsFormatException,
    );
    final a = call(b, 'recover', ref)['impact'];
    expect(a['recycledKg'], 20);
    expect(a['value'], 480);
    expect(a['rate'], 100);
    expect(a['co2Kg'], closeTo(23.37, 0.02));
    expect(() => call(b, 'recover', ref), throwsFormatException);
    expect(call(c, 'snapshot')['earnings'], 150);
    expect(call(h, 'snapshot')['proceeds'], 480);
    expect(call(r, 'snapshot')['orders'], isEmpty);
  });
  test('role permissions, requirements, invalid fields', () {
    expect(() => call(c, 'demand', lot), throwsFormatException);
    expect(
      () => call(b, 'trip', {
        'km': 1,
        'capacity': 9,
        'cost': 11,
        'location': 'Hyd',
      }),
      throwsFormatException,
    );
    expect(
      () => call(h, 'supply', {...lot, 'quality': 'bogus'}),
      throwsFormatException,
    );
    expect(
      () => call(r, 'demand', {...lot, 'recovery': 'Burn'}),
      throwsFormatException,
    );
    call('Aggregator', 'trip', {
      'km': 2,
      'capacity': 8,
      'cost': 90,
      'location': 'Hyderabad',
    });
    call(h, 'supply', {...lot, 'material': 'Reusable', 'quality': 'Ready'});
    final d = call(r, 'demand', {
      ...lot,
      'material': 'Reusable',
    })['demands'].single;
    final m = call(r, 'match', {'demandId': d['id']});
    expect(m['explanation'], contains('Reuse'));
  });
  test('a create request retried after close never recreates the lot', () {
    final input = {...lot, 'requestId': 'test-2026-12-19'};
    final first = call(h, 'supply', input)['supplies'].single;
    expect(call(h, 'supply', input)['supplies'].length, 1);
    call(h, 'close', {'id': first['id'], 'kind': 'supplies'});
    expect(call(h, 'supply', input)['supplies'], isEmpty);
    expect(call(b, 'supply', input)['supplies'].length, 1);
  });
  test('private and live notifications are scoped to the participant', () {
    final id = call(h, 'supply', lot)['supplies'].single['id'];
    call(b, 'bid', {'supplyId': id, 'price': 25, 'kg': 10, 'cost': 40});
    expect(call(h, 'snapshot')['notifications'].length, 1);
    expect(call(c, 'snapshot')['notifications'], isEmpty);
    expect(call(h, 'snapshot', {'demo': true})['notifications'], isEmpty);
  });
  test(
    'recovery with no applicable carbon factor retains weight but never invents CO2',
    () {
      final x = call(h, 'supply', {
        ...lot,
        'material': 'Wood',
      })['supplies'].single;
      final offer = call(r, 'bid', {
        'supplyId': x['id'],
        'price': 24,
        'kg': 15,
        'cost': 15,
      })['offers'].single;
      final order = call(h, 'agree', {'offerId': offer['id']})['orders'].single;
      final ref = {'orderId': order['id']};
      call(r, 'pickup', {
        ...ref,
        'code': call(h, 'issueCode', {
          ...ref,
          'stage': 'pickup',
        })['orders'].single['handoffCode'],
      });
      call(r, 'deliver', {
        ...ref,
        'code': call(r, 'issueCode', {
          ...ref,
          'stage': 'deliver',
        })['orders'].single['handoffCode'],
      });
      final out = call(r, 'recover', {...ref, 'method': 'Repair'});
      expect(out['orders'].single['co2Kg'], isNull);
      expect(out['impact']['coveredKg'], 0);
      expect(out['impact']['repairedKg'], 15);
    },
  );
  test(
    'compatible purchasing requests consolidate without double counting',
    () {
      final id = call(b, 'demand', lot)['demands'].single['id'];
      call(b, 'demand', {...lot, 'kg': 8});
      call(r, 'demand', lot);
      call(b, 'demand', {...lot, 'price': 30});
      final args = {'demandId': id};
      expect(() => call(r, 'combine', args), throwsFormatException);
      final demand = call(b, 'combine', args)['demands'];
      expect(demand.length, 3);
      expect(demand.first['kg'], 28);
      expect(() => call(b, 'combine', args), throwsFormatException);
    },
  );
}
