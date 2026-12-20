part of 'market.dart';

// Receipts and outstanding challenges live on the order. The existing workspace
// row lock serializes redemption, status changes and Neon audit writes together.
const _transferActions = {'issueTransfer', 'reviewTransfer', 'confirmTransfer'};
final _entropy = Random.secure();
String _randomId() =>
    base64Url.encode(List.generate(18, (_) => _entropy.nextInt(256)));

List<J> _receipts(J order) =>
    (order['transfers'] as List? ?? const []).cast<J>();

List<J> _legs(J order) {
  final accepted = order['status'] == 'Accepted';
  if (!accepted && order['status'] != 'Collected') return [];
  final buyer = order['owner'] as int, mover = order['carrier'] as int;
  final parts = (order['parts'] as List).cast<J>();
  final simulatedRoute =
      (order['tripId'] ?? 0) > 0 &&
      (order['scope'] == mover || order['scope'] == -1000 - mover);
  final ownPickup = mover == buyer && !simulatedRoute;
  final sellerDelivery =
      !simulatedRoute &&
      !ownPickup &&
      (order['deliveryMethod'] == 'Seller delivery' ||
          parts.every((x) => x['owner'] == mover));
  final delivery = !accepted || sellerDelivery;
  final loads = <int, int>{};
  for (final part in parts) {
    final supplier = part['owner'] as int;
    loads[supplier] = (loads[supplier] ?? 0) + (part['kg'] as int);
  }
  if (loads.isEmpty ||
      loads.values.fold<int>(0, (n, v) => n + v) != order['kg'])
    reject('Check the order manifest');
  final history = _receipts(order);
  final legs = <J>[];
  void leg(
    String key,
    int issuer,
    int scanner,
    int agreed,
    String from,
    String to,
  ) {
    final moved = history
        .where((x) => x['leg'] == key)
        .fold<int>(0, (n, x) => n + (x['quantity'] as int));
    if (moved >= agreed) return;
    legs.add({
      'leg': key,
      'stage': delivery ? 'delivery' : 'pickup',
      'issuer': issuer,
      'scanner': scanner,
      'sender': delivery ? scanner : issuer,
      'recipient': delivery ? issuer : scanner,
      'from': from,
      'to': to,
      'agreed': agreed,
      'remaining': agreed - moved,
      'direct': ownPickup || sellerDelivery,
    });
  }

  if (order['standalone'] == true && !delivery) {
    for (final (i, part) in parts.indexed) {
      final owner = part['owner'] as int;
      final name = part['name'] ?? 'Pickup ${i + 1}';
      final loc = part['location'] ?? '';
      leg(
        'pickup:$i',
        owner,
        mover,
        part['kg'] as int,
        '$name${loc.isEmpty ? '' : ' ($loc)'}',
        ownPickup
            ? 'Buyer #$buyer'
            : order['deliveryMethod'] == 'ReLoop'
            ? 'Transporter #$mover'
            : 'Collector #$mover',
      );
    }
  } else if (sellerDelivery && loads.length > 1) {
    for (final e in loads.entries) {
      leg(
        'delivery:${e.key}',
        buyer,
        e.key,
        e.value,
        'Supplier #${e.key}',
        'Buyer #$buyer',
      );
    }
  } else if (delivery) {
    // A pre-upgrade buyer pickup may still be awaiting its last confirmation.
    final scanner = ownPickup && loads.length == 1 ? loads.keys.single : mover;
    leg(
      'delivery',
      buyer,
      scanner,
      order['kg'],
      sellerDelivery ? 'Seller #$scanner' : 'Carrier #$scanner',
      'Buyer #$buyer',
    );
  } else {
    for (final e in loads.entries) {
      final name =
          parts.firstWhere((x) => x['owner'] == e.key)['name'] ?? 'Supplier';
      leg(
        'pickup:${e.key}',
        e.key,
        mover,
        e.value,
        '$name #${e.key}',
        ownPickup
            ? 'Buyer #$buyer'
            : order['deliveryMethod'] == 'ReLoop'
            ? 'Transporter #$mover'
            : 'Collector #$mover',
      );
    }
  }
  return legs;
}

J orderView(J o, int uid, DateTime now, {bool practice = false}) {
  final view = J.from(o)
    ..remove('_handoff')
    ..remove('_challenges');
  view['handoverSteps'] = [
    for (final leg in _legs(o))
      if (practice || leg['issuer'] == uid || leg['scanner'] == uid)
        {
          ...leg,
          'canShow': practice || leg['issuer'] == uid,
          'canScan': practice || leg['scanner'] == uid,
        },
  ];
  if (uid != o['carrier']) view.remove('expense');
  view['ownership'] = o['standalone'] == true
      ? 'requester'
      : (o['status'] == 'Delivered' ? 'buyer' : 'suppliers');
  view['custody'] = {
    'suppliers':
        o['kg'] -
        (o['pickedQuantity'] ??
            (o['status'] == 'Delivered' || o['status'] == 'Collected'
                ? o['kg']
                : 0)),
    'carrier':
        (o['pickedQuantity'] ?? (o['status'] == 'Collected' ? o['kg'] : 0)) -
        (o['deliveredQuantity'] ?? 0),
    'buyer':
        o['deliveredQuantity'] ?? (o['status'] == 'Delivered' ? o['kg'] : 0),
  };
  view['practiceTransfer'] = practice;
  return view;
}

J transfer(J o, String action, J p, int uid, DateTime now, bool practice) {
  if (!_transferActions.contains(action)) reject('Unknown handover action');
  final key = text(p, 'leg');
  if (practice && o['scope'] != uid && o['scope'] != -1000 - uid) {
    reject('Practice requires a private workspace.');
  }
  final leg =
      _legs(o).where((x) => x['leg'] == key).firstOrNull ??
      reject(
        'This handover is complete or no longer available. Refresh the order.',
      );
  final issuing = action == 'issueTransfer';
  if (!practice &&
      (leg['issuer'] == leg['scanner'] ||
          uid != leg[issuing ? 'issuer' : 'scanner']))
    reject('Only the assigned participant can perform this step.');
  if (_expired(o, now)) reject('Reservation expired.');
  final challenges = (o['_challenges'] as J?) ?? <String, dynamic>{};
  String digest(String secret, String id) =>
      hash('${o['scope']}:${o['id']}:$key:$id:$secret');
  if (issuing) {
    final quantity = amount(p, 'quantity');
    if (quantity > leg['remaining'])
      reject('Quantity exceeds the remaining amount.');
    final id = _randomId();
    final qr = 'RL1:${_randomId()}';
    const alphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
    final manual = List.generate(
      8,
      (_) => alphabet[_entropy.nextInt(alphabet.length)],
    ).join();
    var expires = now.add(_handoffLifetime);
    final limit = _reservationDeadline(o);
    if (limit != null && limit.isBefore(expires)) expires = limit;
    final ticket = <String, dynamic>{
      'reference': id,
      'quantity': quantity,
      'expiresAt': expires.toUtc().toIso8601String(),
    };
    challenges[key] = {
      ...ticket,
      'issuer': leg['issuer'],
      'scanner': leg['scanner'],
      'issuedBy': uid,
      'qrHash': digest(qr, id),
      'manualHash': digest(manual, id),
      'attempts': 0,
    };
    o['_challenges'] = challenges;
    return {...ticket, 'qr': qr, 'manual': manual};
  }
  final ticket = challenges[key] as J?;
  if (ticket == null)
    reject('Invalid or already used code. Ask for a fresh QR code.');
  if (!DateTime.parse(ticket['expiresAt']).isAfter(now))
    reject('Code expired. Ask for a new QR code.');
  if (ticket['issuer'] != leg['issuer'] ||
      ticket['scanner'] != leg['scanner'] ||
      ticket['quantity'] > leg['remaining'])
    reject('Order changed. Refresh this handover.');
  final id = ticket['reference'] as String;
  final code = text(p, 'code', max: 64);
  final verified = digest(code, id);
  if (ticket['attempts'] >= 5) reject('Code locked. Ask for a new QR code.');
  if (verified != ticket['qrHash'] && verified != ticket['manualHash']) {
    ticket['attempts']++;
    // Return, not throw: a rollback would undo the durable attempt limit.
    return {
      'error': ticket['attempts'] >= 5
          ? 'Code locked. Request a new QR code.'
          : 'Invalid code for this handover. Check the order and try again.',
    };
  }
  final quantity = ticket['quantity'] as int;
  if (action == 'reviewTransfer')
    return {
      ...leg,
      'quantity': quantity,
      'reference': id,
      'expiresAt': ticket['expiresAt'],
      'orderId': o['id'],
      'material': o['material'],
      'unit': _unit(o),
    };
  if (p['reference'] != id || amount(p, 'quantity') != quantity)
    reject('Quantity or code changed. Review the handover again.');
  final stamp = now.toUtc().toIso8601String();
  final receipt = {
    ...leg,
    'reference': id,
    'orderId': o['id'],
    'tripId': o['tripId'],
    'quantity': quantity,
    'unit': _unit(o),
    'material': o['material'],
    'at': stamp,
    'issuedBy': ticket['issuedBy'],
    'confirmedBy': uid,
    'practice': practice,
    'balance': (leg['remaining'] as int) - quantity,
  };
  (o['transfers'] ??= <J>[]).add(receipt);
  challenges.remove(key);
  o['updated'] = stamp;
  // Stock and vehicle space were reserved at booking. Never deduct them twice,
  // and never release a partly transferred order via timeout or cancellation.
  o.remove('expiresAt');
  final pickup = leg['stage'] == 'pickup';
  final direct = leg['direct'] == true;
  if (pickup || direct)
    o['pickedQuantity'] = (o['pickedQuantity'] ?? 0) + quantity;
  if (!pickup || direct)
    o['deliveredQuantity'] = (o['deliveredQuantity'] ?? 0) + quantity;
  if (_legs(o).isEmpty) {
    if (direct) o['collectedAt'] ??= stamp;
    if (pickup && !direct) {
      _transition(o, 'Collected', 'collectedAt', now);
    } else {
      _transition(o, 'Delivered', 'deliveredAt', now);
    }
  }
  return receipt;
}
