import 'package:reloop_server/src/market.dart';
import 'package:test/test.dart';

void main() {
  test(
    'recurring profiles lead to a versioned bilateral agreement, never stock',
    () {
      final s = initial();
      for (final name in ['buyer', 'seller', 'other']) {
        s['users'].add({
          'id': s['next']++,
          'name': name,
          'location': 'Hyd',
          'role': 'Industry',
          'session': hash(name),
          'expires': 4102444800000,
        });
      }
      J call(String who, String action, [J data = const {}]) =>
          apply(s, action, {'token': who, ...data});
      final fields = {
        'category': 'Plastics',
        'specific': 'PET flakes',
        'quantity': 12,
        'unit': 'kg',
        'frequency': 'Weekly',
        'price': 15,
        'quality': 'Clean',
      };
      final requirement = {...fields, 'direction': 'Require'};
      expect(
        () => call('buyer', 'recurringSave', requirement),
        throwsFormatException,
      );
      call('buyer', 'recurringSave', {
        ...requirement,
        'deliveryMethod': 'ReLoop',
        'budget': 200,
        'volume': 500,
      });
      call('seller', 'recurringSave', {...fields, 'direction': 'Generate'});
      final match = call('buyer', 'recurringView')['matches'].single;
      expect(match['mine']['budget'], 200);
      expect(match['mine']['volume'], 500);
      expect(match['mine']['deliveryMethod'], 'ReLoop');
      final revised = call('buyer', 'recurringSave', {
        ...match['mine'],
        'deliveryMethod': 'Seller delivery',
      })['profiles'].single;
      expect(revised.containsKey('budget'), false);
      expect(revised['deliveryMethod'], 'Seller delivery');
      final terms = {'terms': 'Weekly at gate 2', 'collection': 'Buyer pickup'};
      final p = call('buyer', 'recurringPropose', {
        ...terms,
        ...match,
      })['partnerships'].single;
      J act(String who, String op, int version, [J x = const {}]) => call(
        who,
        'recurringChange',
        {'id': p['id'], 'revision': version, 'operation': op, ...x},
      );
      expect(() => act('buyer', 'Accept', 1), throwsFormatException);
      expect(() => act('other', 'Accept', 1), throwsFormatException);
      act('seller', 'Edit', 1, {...terms, 'terms': 'Alternate Mondays'});
      expect(() => act('buyer', 'Accept', 1), throwsFormatException);
      expect(
        act('buyer', 'Accept', 2)['partnerships'].single['status'],
        'Active',
      );
      act('seller', 'Pause', 3);
      act('buyer', 'Resume', 4);
      act('seller', 'Accept', 5);
      act('seller', 'Terminate', 6);
      expect(() => act('buyer', 'Resume', 7), throwsFormatException);
      for (final k in ['orders', 'supplies', 'demands']) {
        expect(s[k], isEmpty);
      }
    },
  );
}
