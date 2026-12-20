import 'package:reloop_server/src/market.dart';
import 'package:test/test.dart';
import 'transfer_helper.dart';

void main() {
  late J state;
  J call(String who, String action, [J args = const {}]) =>
      apply(state, action, {'token': who, ...args});
  const lot = {'material': 'PET', 'location': 'Guntur', 'price': 20, 'kg': 10};
  setUp(() {
    state = initial();
    for (final role in [
      'Industry',
      'Household',
      'Collector',
      'Transporter',
      'Recycler',
    ]) {
      state['users'].add({
        'id': state['next']++,
        'name': role,
        'session': hash(role),
        'role': role,
        'location': 'Guntur',
        'expires': 4102444800000,
        if (role == 'Transporter') ...{
          'vehicle': 'Van',
          'available': true,
          'materials': ['PET'],
          'vehicleCapacity': 100,
          'volume': 500,
          'radius': 90,
        },
      });
    }
  });
  const b = 'Industry', s = 'Household', c = 'Collector', t = 'Transporter';
  J job() => state['offers'].last;
  J act(String who, String action, [J data = const {}]) => call(who, action, {
    'jobId': job()['id'],
    'revision': job()['revision'],
    ...data,
  });
  void request(String mode) {
    call(s, 'supply', lot);
    call(c, 'supply', lot);
    final d = call(b, 'demand', {
      ...lot,
      'kg': 20,
      'deliveryMethod': mode,
      'volume': 90,
    })['demands'].single;
    final args = {'demandId': d['id']};
    final parts = call(b, 'match', args)['parts'];
    expect(parts, hasLength(2));
    expect(
      () => call(b, 'accept', {...args, 'parts': parts, 'tripId': -1}),
      throwsFormatException,
    );
    call(b, 'requestTransport', {
      ...args,
      'parts': parts,
      'volume': 90,
      'cost': 120,
      'deliveryMethod': mode,
    });
  }

  test(
    'ReLoop counter invalidates consent; reserve once, QR custody and recovery',
    () {
      request('ReLoop');
      expect(call(t, 'snapshot')['freight'], hasLength(1));
      expect(() => act(b, 'freightApprove'), throwsFormatException);
      expect(
        () => act('Recycler', 'freightQuote', {'cost': 80}),
        throwsFormatException,
      );
      act(t, 'freightQuote', {'cost': 150});
      final driver = job()['quotes'].single['carrier'];
      act(b, 'freightSelect', {'carrier': driver});
      act(s, 'freightApprove');
      act(b, 'freightCounter', {'cost': 130, 'payer': 'supplier'});
      expect(job()['approved'], isEmpty);
      expect(job()['quotes'], isEmpty);
      expect(
        () => act(s, 'freightApprove', {'revision': 1}),
        throwsFormatException,
      );
      act(t, 'freightQuote', {'cost': 130});
      act(b, 'freightSelect', {'carrier': driver});
      for (final role in [b, s, c]) {
        act(role, 'freightApprove');
      }
      expect(state['orders'], isEmpty);
      expect(state['demands'].single['kg'], 20);
      final o = act(t, 'freightApprove')['orders'].single;
      expect(o['parts'].first['freightShare'], 65);
      expect(state['demands'].single['kg'], 0);
      expect(() => act(t, 'freightApprove'), throwsFormatException);
      final id = o['id'];
      handover(call, s, t, id);
      expect(() => handover(call, s, t, id), throwsStateError);
      handover(call, c, t, id);
      final collected = call(t, 'snapshot')['orders'].single;
      expect(collected['ownership'], 'suppliers');
      expect(collected['custody']['carrier'], 20);
      handover(call, b, t, id);
      expect(call(b, 'snapshot')['orders'].single['ownership'], 'buyer');
      final ref = {'orderId': id, 'method': 'Recycle'};
      expect(() => call(t, 'recover', ref), throwsFormatException);
      call(b, 'recover', ref);
      expect(() => call(b, 'recover', ref), throwsFormatException);
      expect(
        call(t, 'recordExpense', {
          'orderId': id,
          'expense': 45,
        })['orders'].single['expense'],
        45,
      );
    },
  );
  for (final mode in ['Buyer pickup', 'Seller delivery']) {
    test('No charge for multi-party $mode', () {
      request(mode);
      for (final role in [b, s, c]) {
        act(role, 'freightApprove');
      }
      final o = state['orders'].single;
      expect(o['cost'], 0);
      for (final seller in [s, c]) {
        if (mode == 'Buyer pickup') {
          handover(call, seller, b, o['id']);
        } else {
          final step =
              (call(b, 'snapshot')['orders'].single['handoverSteps'] as List)
                  .first;
          handover(
            call,
            b,
            state['users'].firstWhere(
              (u) => u['id'] == step['scanner'],
            )['name'],
            o['id'],
          );
        }
      }
      expect(o['status'], 'Delivered');
    });
  }
  test('Material agreement alone cannot book hired transport', () {
    final id = call(s, 'supply', lot)['supplies'].single['id'];
    final offer = call(b, 'bid', {
      'supplyId': id,
      'price': 20,
      'kg': 10,
      'volume': 50,
      'cost': 100,
      'deliveryMethod': 'ReLoop',
    })['offers'].single;
    call(s, 'agree', {'offerId': offer['id']});
    expect(state['orders'], isEmpty);
    expect(job()['status'], 'Open');
    act(s, 'freightCounter', {
      'deliveryMethod': 'Seller delivery',
      'cost': 100,
    });
    act(b, 'freightApprove');
    act(s, 'freightApprove');
    expect(state['orders'].single['cost'], 0);
  });
  test(
    'Standalone multi-pickup transport works for Individual without marketplace order',
    () {
      call(s, 'requestTransport', {
        'standalone': true,
        'material': 'PET',
        'volume': 120,
        'cost': 140,
        'payer': 'requester',
        'location': 'Guntur',
        'recipientName': 'Guntur Depot',
        'pickups': [
          {'name': 'Home Stop 1', 'location': 'Guntur', 'kg': 12},
          {'name': 'Home Stop 2', 'location': 'Guntur', 'kg': 8},
        ],
      });
      expect(job()['standalone'], true);
      expect(job()['payer'], 'requester');
      expect(call(t, 'snapshot')['freight'], hasLength(1));
      act(t, 'freightQuote', {'cost': 135});
      final driver = job()['quotes'].single['carrier'];
      act(s, 'freightSelect', {'carrier': driver});
      act(s, 'freightApprove');
      final o = act(t, 'freightApprove')['orders'].single;
      expect(o['standalone'], true);
      expect(o['payer'], 'requester');
      expect(o['cost'], 135);
      expect(o['kg'], 20);
      final id = o['id'];
      // Two separate pickup QR handovers, then delivery QR handover.
      handover(call, s, t, id);
      expect(call(t, 'snapshot')['orders'].single['status'], 'Accepted');
      handover(call, s, t, id);
      expect(call(t, 'snapshot')['orders'].single['status'], 'Collected');
      handover(call, s, t, id);
      final done = call(s, 'snapshot');
      expect(done['orders'].single['status'], 'Delivered');
      expect(done['orders'].single['ownership'], 'requester');
      expect(done['personal']['completedPurchases'], 0);
      expect(done['personal']['completedSales'], 0);
      expect(
        () => call(s, 'recover', {'orderId': id, 'method': 'Recycle'}),
        throwsFormatException,
      );
      expect(call(t, 'snapshot')['earnings'], 135);
    },
  );
  test(
    'Supplier and buyer can hire transporters directly for single or multiple supply lots',
    () {
      final s1 = call(s, 'supply', lot)['supplies'].last['id'];
      final s2 = call(c, 'supply', lot)['supplies'].last['id'];
      // Supplier hires transporter directly for their own supply lot.
      call(s, 'requestTransport', {
        'supplyId': s1,
        'kg': 5,
        'volume': 40,
        'cost': 60,
        'payer': 'supplier',
        'location': 'Guntur',
      });
      act(t, 'freightQuote', {'cost': 55});
      act(s, 'freightSelect', {'carrier': job()['quotes'].single['carrier']});
      act(s, 'freightApprove');
      final supplierOrder = act(t, 'freightApprove')['orders'].single;
      expect(supplierOrder['payer'], 'supplier');
      expect(supplierOrder['cost'], 55);
      expect(
        call(s, 'snapshot')['supplies'].firstWhere((x) => x['id'] == s1)['kg'],
        5,
      );
      // Buyer (Individual) hires transporter directly for multiple supply lots without a demand.
      call(s, 'requestTransport', {
        'parts': [
          {'id': s2, 'kg': 6},
        ],
        'volume': 50,
        'cost': 70,
        'payer': 'buyer',
        'location': 'Guntur',
      });
      act(t, 'freightQuote', {'cost': 65});
      act(s, 'freightSelect', {'carrier': job()['quotes'].single['carrier']});
      act(s, 'freightApprove');
      act(c, 'freightApprove');
      final buyerOrder = act(t, 'freightApprove')['orders'].last;
      expect(buyerOrder['payer'], 'buyer');
      expect(buyerOrder['cost'], 65);
    },
  );
  test(
    'Collector can hire a ReLoop transporter for a consolidated multi-pickup demand',
    () {
      final s1 = call(s, 'supply', lot)['supplies'].last['id'];
      final d = call(b, 'demand', {
        ...lot,
        'kg': 10,
        'deliveryMethod': 'ReLoop',
        'volume': 80,
      })['demands'].single;
      call(c, 'requestTransport', {
        'demandId': d['id'],
        'parts': [
          {'id': s1, 'kg': 10},
        ],
        'volume': 80,
        'cost': 90,
        'payer': 'requester',
        'deliveryMethod': 'ReLoop',
      });
      act(t, 'freightQuote', {'cost': 85});
      act(c, 'freightSelect', {'carrier': job()['quotes'].single['carrier']});
      act(c, 'freightApprove');
      act(b, 'freightApprove');
      act(s, 'freightApprove');
      final o = act(t, 'freightApprove')['orders'].single;
      expect(o['payer'], 'requester');
      expect(o['requesterId'], job()['requesterId']);
      expect(o['cost'], 85);
    },
  );
}
