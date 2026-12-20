part of 'market.dart';

const _recurringCategories = [
  'Floral Waste',
  'Agricultural Waste',
  'Waste Oils',
  'Textiles',
  'Plastics',
  'Paper & Cardboard',
  'E-Waste',
  'Metals',
  'Glass',
  'Wood Waste',
  'Construction Waste',
  'Need Repairs',
  'Industrial Byproducts',
  'Miscellaneous',
];
J _recurring(
  String action,
  J p,
  J user,
  List Function(String) rows,
  J Function(String, J) add,
) {
  if (_marketRole(user['role']) != 'Industry') reject('Requires Industry account');
  final uid = user['id'];
  List<J> profiles() => rows('recurringProfiles').cast<J>();
  List<J> agreements() => rows('partnerships').cast<J>();
  String pick(String k, List<String> options) {
    final v = text(p, k);
    if (!options.contains(v)) reject('Check $k');
    return v;
  }

  num number(String k, {bool zero = false}) {
    final v = p[k];
    if (v is! num || !v.isFinite || v < 0 || (!zero && v == 0) || v > 1000000)
      reject('Check $k');
    return v;
  }

  bool compatible(J a, J b) =>
      a['owner'] != b['owner'] &&
      a['direction'] != b['direction'] &&
      a['category'] == b['category'] &&
      a['unit'] == b['unit'] &&
      a['specific'].toString().toLowerCase() ==
          b['specific'].toString().toLowerCase();
  J terms() => {
    'terms': text(p, 'terms', max: 500),
    'collection': pick('collection', [
      'Buyer pickup',
      'Supplier delivery',
      'Collector transport',
      'Seller delivery',
      'ReLoop',
    ]),
  };
  bool party(J a) => a['owner'] == uid || a['partner'] == uid;
  switch (action) {
    case 'recurringView':
      break;
    case 'recurringSave':
      final fields = {
        'category': pick('category', _recurringCategories),
        'specific': text(p, 'specific'),
        'quantity': number('quantity'),
        'unit': pick('unit', ['kg', 'pieces', 'litres']),
        'direction': pick('direction', ['Require', 'Generate']),
        'frequency': pick('frequency', [
          'Daily',
          'Weekly',
          'Monthly',
          'Quarterly',
        ]),
        'price': number('price', zero: true),
        'quality': text(p, 'quality'),
        if (p['direction'] == 'Require') ...{
          'buyerRole': 'Industry',
          ..._demandTransport({
            ...p,
            // An edit may echo the previous budget when switching to direct.
            if (p['id'] != null && p['deliveryMethod'] != 'ReLoop') 'budget': null,
          }),
        },
      };
      if (p['id'] == null) {
        add('recurringProfiles', fields);
      } else {
        final a =
            profiles()
                .where((a) => a['owner'] == uid && a['id'] == p['id'])
                .firstOrNull ??
            reject('Profile unavailable');
        for (final key in ['deliveryMethod', 'budget', 'volume', 'buyerRole']) {
          a.remove(key);
        }
        a.addAll(fields);
      }
      break;
    case 'recurringPropose':
      final a =
          profiles()
              .where((v) => v['id'] == p['source'] && v['owner'] == uid)
              .firstOrNull ??
          reject('Profile unavailable');
      final b =
          profiles().where((v) => v['id'] == p['target']).firstOrNull ??
          reject('Partner unavailable');
      if (!compatible(a, b)) reject('Profiles no longer match');
      if (agreements().any(
        (v) =>
            v['status'] != 'Terminated' &&
            ((v['source'] == a['id'] && v['target'] == b['id']) ||
                (v['source'] == b['id'] && v['target'] == a['id'])),
      ))
        reject('Proposal already exists');
      add('partnerships', {
        'source': a['id'],
        'target': b['id'],
        'sourceProfile': Map.of(a),
        'targetProfile': Map.of(b),
        'partner': b['owner'],
        'partnerName': b['name'],
        'specific': a['specific'],
        'author': uid,
        'status': 'Pending',
        'revision': 1,
        ...terms(),
      });
      break;
    case 'recurringChange':
      final a =
          agreements()
              .where((v) => v['id'] == p['id'] && party(v))
              .firstOrNull ??
          reject('Partnership unavailable');
      if (a['revision'] != p['revision'])
        reject('Terms changed. Refresh and review.');
      final status = a['status'];
      if (status == 'Terminated') reject('Partnership ended');
      switch (p['operation']) {
        case 'Edit':
          a.addAll({...terms(), 'author': uid, 'status': 'Pending'});
          break;
        case 'Accept':
          if (status != 'Pending' || a['author'] == uid)
            reject('The other party must accept');
          a['status'] = 'Active';
          break;
        case 'Pause':
          if (status != 'Active') reject('Not active');
          a['status'] = 'Paused';
          break;
        case 'Resume':
          if (status != 'Paused') reject('Not paused');
          a.addAll({'status': 'Pending', 'author': uid});
          break;
        case 'Terminate':
          a['status'] = 'Terminated';
          break;
        default:
          reject('Unknown partnership action');
      }
      a['revision']++;
      break;
    default:
      reject('Unknown recurring action');
  }
  final mine = profiles().where((v) => v['owner'] == uid).toList();
  return {
    'profiles': mine,
    'matches': [
      for (final a in mine)
        for (final b in profiles())
          if (compatible(a, b))
            {'source': a['id'], 'target': b['id'], 'profile': b, 'mine': a},
    ],
    'partnerships': agreements().where(party).toList(),
  };
}
