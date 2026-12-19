part of 'market.dart';

const _handoffLifetime = Duration(minutes: 10);

// Failed requests roll back the market transaction. Keep a separate per-process
// limit on guesses until the issuer replaces the code or it expires.
final _handoffFailures = <(int, int, String), (DateTime, int)>{};

String? _handoffStage(J o) => switch (o['status']) {
  'Accepted' => 'pickup',
  'Collected' => 'deliver',
  _ => null,
};

int _issuer(J o, String stage) {
  if (stage == 'deliver') return o['carrier'];
  final parts = o['parts'] as List;
  return parts.length == 1 ? parts.single['owner'] : o['owner'];
}

J? _activeHandoff(J o, DateTime now) {
  final h = o['_handoff'];
  if (h is! J ||
      _expired(o, now) ||
      h['stage'] != _handoffStage(o) ||
      !DateTime.parse(h['expiresAt']).isAfter(now))
    return null;
  return h;
}

J orderView(J o, int uid, DateTime now) {
  final view = J.from(o)..remove('_handoff');
  final h = _activeHandoff(o, now);
  if (h != null && _issuer(o, h['stage']) == uid) {
    view['handoffCode'] = h['code'];
    view['codeExpiresAt'] = h['expiresAt'];
    view['codeStage'] = h['stage'];
  }
  return view;
}

void _verifyHandoff(J o, J p, DateTime now) {
  final h = _activeHandoff(o, now);
  if (h == null) reject('Ask for a new handoff code');
  _handoffFailures.removeWhere((_, entry) => !entry.$1.isAfter(now));
  final key = (o['scope'] as int, o['id'] as int, h['stage'] as String);
  final failures = _handoffFailures[key]?.$2 ?? 0;
  if (failures >= 5) reject('Too many attempts. Ask for a new handoff code');
  if (text(p, 'code', max: 6) != h['code']) {
    _handoffFailures[key] = (DateTime.parse(h['expiresAt']), failures + 1);
    reject('Check the handoff code');
  }
  _handoffFailures.remove(key);
}

bool _reserved(J o) => o['status'] == 'Accepted' || o['status'] == 'Failed';

DateTime? _reservationDeadline(J o) => _reserved(o) && o['expiresAt'] is String
    ? DateTime.tryParse(o['expiresAt'])?.toUtc()
    : null;

bool _expired(J o, DateTime now) =>
    _reservationDeadline(o)?.isAfter(now) == false;

void _transition(J o, String status, String event, DateTime now) {
  o.remove('_handoff');
  o['status'] = status;
  o['updated'] = now.toUtc().toIso8601String();
  o[event] = o['updated'];
}

// Only an uncollected reservation can be released. Never reactivate a listing
// the owner withdrew while the order was pending. Keep any exception visible.
void _release(J s, J o) {
  final unreleased = <J>[];
  void restore(String kind, int id, int kg) {
    final J? row = (s[kind] as List)
        .where((x) => x['scope'] == o['scope'] && x['id'] == id)
        .firstOrNull;
    if (row == null || row['closed'] == true || row['combinedInto'] != null) {
      unreleased.add({'kind': kind, 'id': id, 'kg': kg});
      return;
    }
    row[kind == 'trips' ? 'capacity' : 'kg'] += kg;
  }

  for (final J part in o['parts']) {
    if ((part['id'] ?? 0) > 0) restore('supplies', part['id'], part['kg']);
  }
  if (o['demandId'] != null) restore('demands', o['demandId'], o['kg']);
  if ((o['tripId'] ?? 0) > 0) restore('trips', o['tripId'], o['kg']);
  if (unreleased.isNotEmpty) o['unreleased'] = unreleased;
}

void expireOrders(J s, int scope, DateTime now) {
  for (final J o in s['orders']) {
    if (o['scope'] != scope) continue;
    if (_expired(o, now)) {
      _release(s, o);
      _transition(o, 'Expired', 'expiredAt', now);
    } else if (o['_handoff'] != null && _activeHandoff(o, now) == null) {
      o.remove('_handoff');
    }
  }
}

DateTime _pickupSchedule(J p, DateTime now) {
  final input = text(p, 'schedule');
  final date = DateTime.parse(_future(p, 'schedule', now));
  // DateTime.parse alone silently normalizes invalid days and clock times.
  final match = RegExp(
    r'^(\d{4})-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])T'
    r'([01]\d|2[0-3]):[0-5]\d(?::[0-5]\d(?:\.\d+)?)?'
    r'(?:Z|[+-](?:[01]\d|2[0-3]):?[0-5]\d)$',
  ).firstMatch(input);
  if (match == null ||
      int.parse(match[3]!) >
          DateTime.utc(int.parse(match[1]!), int.parse(match[2]!) + 1, 0).day) {
    reject('Choose a valid pickup date and time');
  }
  return date;
}

// Largest remainders allocate indivisible kg without rounding the total up.
// Ties follow the original manifest. Keep zero shares for supplier visibility.
void _receive(J o, int received) {
  final total = o['kg'] as int;
  if (received > total) reject('Received weight exceeds collected weight');
  if (received == total) return;
  final parts = (o['parts'] as List).cast<J>();
  if (parts.any((x) => x['kg'] is! int || x['kg'] <= 0) ||
      parts.fold<int>(0, (sum, x) => sum + (x['kg'] as int)) != total) {
    reject('Check the collected weights before recording a partial delivery');
  }
  final shares = <J>[];
  final remainders = <int>[];
  var left = received;
  for (final part in parts) {
    final scaled = (part['kg'] as int) * received;
    final kg = scaled ~/ total;
    shares.add({...part, 'kg': kg});
    remainders.add(scaled % total);
    left -= kg;
  }
  final ranked = List.generate(parts.length, (i) => i)
    ..sort((a, b) {
      final diff = remainders[b].compareTo(remainders[a]);
      return diff != 0 ? diff : a.compareTo(b);
    });
  for (final i in ranked.take(left)) {
    shares[i]['kg']++;
  }
  o.addAll({
    'originalKg': total,
    'originalParts': o['parts'],
    'kg': received,
    'parts': shares,
    'rejectedKg': total - received,
  });
}

bool operate(
  J s,
  String action,
  J p,
  int scope,
  int uid,
  bool demo,
  DateTime now,
) {
  if (!const [
    'issueCode',
    'pickup',
    'deliver',
    'cancel',
    'failPickup',
    'reschedule',
    'reject',
    'dispute',
  ].contains(action))
    return false;
  final id = p['orderId'];
  if (id is! int) reject('Record unavailable');
  final J o =
      (s['orders'] as List)
          .where((x) => x['scope'] == scope && x['id'] == id)
          .firstOrNull ??
      reject('Record unavailable');
  if (_expired(o, now)) reject('Reservation expired');
  final buyer = uid == o['owner'];
  final carrier = uid == o['carrier'];
  void require(bool allowed) {
    if (!allowed) reject('Not permitted at this stage');
  }

  String? reason() => p['reason'] == null ? null : text(p, 'reason', max: 240);
  switch (action) {
    case 'dispute':
      require(
        _handoffStage(o) != null &&
            (buyer ||
                carrier ||
                (o['parts'] as List).any(
                  (x) => x['owner'] == uid || x['hubOwner'] == uid,
                )),
      );
      o['disputeReason'] = reason();
      o['disputedBy'] = uid;
      o['disputedFrom'] = o['status'];
      _transition(o, 'Disputed', 'disputedAt', now);
      return true;
    case 'reject':
      require(buyer && o['status'] == 'Collected');
      o['rejectionReason'] = reason();
      o['rejectedKg'] = o['kg'];
      _transition(o, 'Rejected', 'rejectedAt', now);
      return true;
    case 'cancel':
      require(buyer && _reserved(o));
      _release(s, o);
      _transition(o, 'Cancelled', 'cancelledAt', now);
      return true;
    case 'failPickup':
      require(carrier && o['status'] == 'Accepted');
      o['failureReason'] = reason();
      _transition(o, 'Failed', 'failedAt', now);
      return true;
    case 'reschedule':
      require(buyer && o['status'] == 'Failed');
      final at = _pickupSchedule(p, now);
      if (o['deadline'] != null && at.isAfter(DateTime.parse(o['deadline']))) {
        reject('Choose a pickup before the demand deadline');
      }
      o['schedule'] = at.toIso8601String();
      if (o['expiresAt'] != null) {
        o['expiresAt'] = at.add(const Duration(hours: 24)).toIso8601String();
      }
      _transition(o, 'Accepted', 'rescheduledAt', now);
      return true;
  }
  final secure = !demo && o['secureHandoff'] == true;
  final stage = _handoffStage(o);
  if (action == 'issueCode') {
    if (!secure ||
        stage == null ||
        p['stage'] != stage ||
        uid != _issuer(o, stage)) {
      reject('Not permitted at this stage');
    }
    final random = Random.secure();
    String code;
    do {
      code = (100000 + random.nextInt(900000)).toString();
    } while (code == o['_handoff']?['code']);
    _handoffFailures.remove((scope, id, stage));
    final deadline = _reservationDeadline(o);
    var expires = now.toUtc().add(_handoffLifetime);
    if (deadline != null && deadline.isBefore(expires)) expires = deadline;
    o['_handoff'] = {
      'stage': stage,
      'code': code,
      'expiresAt': expires.toIso8601String(),
    };
    return true;
  }
  final pickup = action == 'pickup';
  require(stage == action && (pickup ? carrier : buyer));
  if (secure) _verifyHandoff(o, p, now);
  if (!pickup && p.containsKey('receivedKg'))
    _receive(o, amount(p, 'receivedKg'));
  _transition(
    o,
    pickup ? 'Collected' : 'Delivered',
    pickup ? 'collectedAt' : 'deliveredAt',
    now,
  );
  return true;
}
