import 'package:reloop_server/src/market.dart';
import 'package:test/test.dart';

void main() {
  late J state;
  const account = {
    'name': 'Fleet',
    'location': 'Hyderabad',
    'role': 'Transporter',
    'email': 'van@example.org',
    'password': 'practice123',
  };
  const van = {
    ...account,
    'phone': '+91 90000 00000',
    'vehicle': 'Van',
    'vehicleCapacity': 500,
    'volume': 800,
    'radius': 30,
    'materials': ['Plastics'],
    'pricing': 'Per km',
    'rate': 12,
    'available': true,
  };
  const lot = {
    'material': 'PET',
    'location': 'Hyderabad',
    'kg': 10,
    'price': 20,
  };
  setUp(() => state = initial());
  test('fleet eligibility checks each stop, weight, litres and materials', () {
    const job = {
      ...lot,
      'volume': 800,
      'parts': [
        {'location': 'Balanagar'},
        {'location': 'Kukatpally'},
      ],
    };
    expect(fleetFits(van, job), isTrue);
    for (final changes in [
      {'volume': 801},
      {'kg': 501},
      {'material': 'Glass'},
      {
        'parts': [
          {'location': 'Hyderabad'},
          {'location': 'Amaravati'},
        ],
      },
    ]) {
      expect(fleetFits(van, {...job, ...changes}), isFalse);
    }
    expect(fleetFits({...van, 'available': false}, job), isFalse);
  });
  J act(String token, String action, [J args = const {}]) =>
      apply(state, action, {'token': token, ...args});
  test('demand requires explicit transport and ranks viable small buyers', () {
    for (final role in ['Household', 'Collector', 'Recycler']) {
      state['users'].add({
        'id': state['next']++,
        'role': role,
        'name': role,
        'location': 'Hyderabad',
        'session': hash(role),
        'expires': 4102444800000,
      });
    }
    for (final fields in [
      lot,
      {...lot, 'deliveryMethod': 'Other'},
      {...lot, 'deliveryMethod': 'ReLoop', 'volume': -1},
    ]) {
      expect(() => act('Collector', 'demand', fields), throwsFormatException);
    }
    act('Recycler', 'demand', {
      ...lot,
      'deliveryMethod': 'ReLoop',
      'volume': 50,
      'budget': 80,
      'kg': 200,
    });
    act('Collector', 'demand', {
      ...lot,
      'deliveryMethod': 'Buyer pickup',
      'buyerRole': 'Transporter',
    });
    final matches = act('Household', 'supply', lot)['buyerMatches'];
    expect(matches.first['buyerRole'], 'Collector');
    expect(matches.first['netEarnings'], 200);
    expect(matches.last['buyerRole'], 'Industry');
    expect(matches.last['budget'], 80);
    expect(matches.last['acquisitionCost'], 280);
    expect(matches.last['transportKnown'], false);
  });
  test(
    'legacy industry preference survives edits without changing identity',
    () {
      state['users'].add({
        'id': state['next']++,
        'role': 'Manufacturer',
        'name': 'Mill',
        'location': 'Hyderabad',
        'session': hash('mill'),
        'expires': 4102444800000,
      });
      final updated = act('mill', 'profile', {
        'name': 'Mill',
        'location': 'Hyderabad',
        'preferredTransport': 'ReLoop',
        'role': 'Transporter',
      });
      expect(updated['user']['role'], 'Industry');
      expect(state['users'].single['role'], 'Manufacturer');
      expect(act('mill', 'snapshot')['user']['preferredTransport'], 'ReLoop');
      expect(() => act('mill', 'demand', lot), throwsFormatException);
    },
  );
  test('transporter registration, profile persistence and role boundary', () {
    for (final invalid in [
      account,
      {...van, 'materials': []},
      {...van, 'radius': 0},
      {...van, 'rate': -1},
    ]) {
      expect(() => apply(state, 'register', invalid), throwsFormatException);
    }
    final session = apply(state, 'register', van);
    final key = session['token'] as String;
    expect(session['user']['volume'], 800);
    for (final action in [
      'demand',
      'supply',
      'claimPickup',
      'trip',
      'collectorOpportunities',
    ]) {
      expect(
        () => act(key, action, {
          ...lot,
          'demo': true,
          'deliveryMethod': 'Buyer pickup',
        }),
        throwsFormatException,
      );
    }
    act(key, 'profile', {
      'name': 'Van',
      'location': 'Hyderabad',
      'available': false,
    });
    final user = apply(state, 'login', account)['user'];
    expect(user['available'], false);
    expect(user['materials'], ['Plastics']);
    expect(user['rate'], 12);
  });
}
