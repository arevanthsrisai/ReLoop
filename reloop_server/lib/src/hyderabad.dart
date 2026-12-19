part of 'market.dart';

/// Fictional Hyderabad activity. Never restore consumed inventory on sign-in.
void seedHyderabad(J s, int uid, int scope) {
  final shared = scope == -26;
  if (shared &&
      (s['judging26']?['host'] != uid ||
          !(s['users'] as List).any(
            (u) =>
                u['id'] == uid &&
                u['role'] == 'Household' &&
                u['judgingOnly'] != true,
          )))
    return;
  if (!shared && (scope != -uid - 1000 || uid <= 0)) return;
  final marker = 'hyderabadV1:$scope';
  if (s[marker] == true) return;

  // Never grant demo activity to an ordinary account with a similar email.
  final actors = {'host': uid};
  for (final entry in const {
    'household': 'Household',
    'collector': 'Collector',
    'transport': 'Transporter',
    'industry': 'Industry',
    'recycler': 'Recycler',
  }.entries) {
    if (!shared) {
      actors[entry.key] = uid;
      continue;
    }
    final actor = (s['users'] as List)
        .where(
          (u) =>
              u['judgingOnly'] == true &&
              u['role'] == entry.value &&
              u['email'] == '${entry.key}@test.com',
        )
        .firstOrNull;
    if (actor == null) return; // Retry after the base judging fixture exists.
    actors[entry.key] = actor['id'];
  }
  const names = {
    'host': 'Mango Court household',
    'household': 'Amara Heights residents',
    'collector': 'Ward 8 municipal collection crew',
    'transport': 'Twin City Freight',
    'industry': 'Deccan Rebuild Works',
    'recycler': 'Musi Materials Co-op',
  };
  const works = 'Balanagar, Hyderabad', yard = 'Jeedimetla, Hyderabad';
  const homes = 'Kukatpally, Hyderabad', depot = 'Moosapet, Hyderabad';
  const images = {
    'HDPE': 'jug',
    'Cardboard': 'box',
    'Reusable': 'chair',
    'Wood': 'wood',
    'Steel': 'metal',
    'Textiles': 'cloth',
    'Aluminium': 'can',
  };
  String destination(String buyer) => buyer == 'industry' ? works : yard;
  J add(String type, String actor, String location, J values) {
    final row = <String, dynamic>{
      'id': s['next']++,
      'scope': scope,
      'region': 'HYD',
      'demo': true,
      'owner': actors[actor],
      'name': 'DEMO • ${names[actor]}',
      'sellerRole': switch (actor) {
        'industry' => 'Manufacturer',
        'recycler' => 'Recycler',
        'collector' => 'Collector',
        'transport' => 'Transporter',
        _ => 'Household',
      },
      'location': location,
      ...values,
    };
    (s[type] ??= []).add(row);
    return row;
  }

  J lot(
    String actor,
    String material,
    int kg,
    int price,
    String quality,
    String title,
    String condition, {
    String? hub,
  }) => add('supplies', actor, actor == 'collector' ? depot : homes, {
    'material': material,
    'kg': kg,
    'originalKg': kg,
    'price': price,
    'quality': quality,
    'listingTitle': title,
    'image': images[material],
    'visibleCondition': condition,
    'condition': condition,
    'description': condition,
    'cadence': 'Once',
    if (hub != null) 'hub': hub,
  });
  J need(
    String buyer,
    String material,
    int kg,
    int price,
    String minimum,
    String recovery,
    String purpose,
  ) => add('demands', buyer, destination(buyer), {
    'material': material,
    'kg': kg,
    'originalKg': kg,
    'price': price,
    'minQuality': minimum,
    'recovery': recovery,
    'description': purpose,
  });
  J trip(String driver, String to, int capacity, int cost, int km) =>
      add('trips', driver, to, {
        'origin': homes,
        'capacity': capacity,
        'originalCapacity': capacity,
        'cost': cost,
        'km': km,
      });
  void bid(String buyer, J x, int price, int cost, {int? initial}) {
    add('offers', buyer, destination(buyer), {
      'seller': x['owner'],
      'supplyId': x['id'],
      'title': x['listingTitle'],
      'material': x['material'],
      'kg': x['kg'],
      'price': price,
      'cost': cost,
      if (initial != null) 'initialPrice': initial,
      'status': initial == null ? 'Pending' : 'Countered',
    });
  }

  const gate = 'Kukatpally • Gate 2 dry waste hub';
  const shed = 'Moosapet • Ward sorting shed';
  if (!shared) {
    final cuts = lot(
      'industry',
      'Steel',
      48,
      31,
      'Sorted',
      'Steel sheet offcuts',
      'Deburred mild steel from a shelving workshop.',
    );
    cuts['location'] = works;
    need(
      'recycler',
      'Steel',
      48,
      39,
      'Sorted',
      'Recycle',
      'Clean offcuts for a consolidated metal recovery run.',
    );
    trip('transport', yard, 80, 175, 7)['origin'] = works;
  }
  final jugs = lot(
    'host',
    'HDPE',
    12,
    25,
    'Sorted',
    'Detergent jugs',
    'Rinsed, dry and separated by resin.',
    hub: gate,
  );
  lot(
    'household',
    'HDPE',
    28,
    26,
    'Ready',
    'Natural HDPE cans',
    'Labels removed; caps packed separately.',
    hub: gate,
  );
  lot(
    'collector',
    'HDPE',
    60,
    27,
    'Sorted',
    'Ward HDPE bale',
    'Dry household containers, colour sorted.',
    hub: shed,
  );
  lot(
    'collector',
    'HDPE',
    24,
    15,
    'Mixed',
    'Unsorted HDPE sacks',
    'Mixed colours and closures; requires sorting.',
    hub: shed,
  );
  need(
    'recycler',
    'HDPE',
    100,
    35,
    'Sorted',
    'Recycle',
    'Pool clean HDPE for a non-food pellet run.',
  );
  final chairs = lot(
    'host',
    'Reusable',
    18,
    42,
    'Sorted',
    'Three dining chairs',
    'Loose joints; intact hardwood frames.',
  );
  lot(
    'household',
    'Reusable',
    24,
    39,
    'Sorted',
    'Four study chairs',
    'Replace seat pads and tighten fasteners.',
  );
  need(
    'industry',
    'Reusable',
    42,
    55,
    'Sorted',
    'Repair',
    'Repair seating for a community reading room.',
  );
  lot(
    'collector',
    'Wood',
    65,
    14,
    'Sorted',
    'Pallet stringers',
    'Untreated timber, nails removed.',
    hub: shed,
  );
  lot(
    'household',
    'Wood',
    35,
    15,
    'Ready',
    'Pine packing boards',
    'Dry, trimmed to length and bundled.',
  );
  need(
    'industry',
    'Wood',
    100,
    22,
    'Sorted',
    'Remanufacture',
    'Machine recovered boards into modular shelving.',
  );
  lot(
    'host',
    'Cardboard',
    9,
    9,
    'Ready',
    'Moving cartons',
    'Dry double-wall cartons with intact flaps.',
    hub: gate,
  );
  lot(
    'household',
    'Cardboard',
    51,
    10,
    'Ready',
    'Apartment move-out boxes',
    'Folded, tape removed; ready to repack.',
    hub: gate,
  );
  need(
    'industry',
    'Cardboard',
    60,
    16,
    'Ready',
    'Reuse',
    'Reuse intact cartons for local dispatches.',
  );
  final cans = lot(
    'collector',
    'Aluminium',
    36,
    95,
    'Mixed',
    'Municipal can drive',
    'Mixed beverage cans; sort and compact at yard.',
    hub: shed,
  );
  need(
    'recycler',
    'Aluminium',
    36,
    115,
    'Any',
    'Auto',
    'Sort cans for secondary aluminium production.',
  );
  bid('industry', jugs, 28, 65);
  bid('recycler', jugs, 29, 75);
  bid('industry', chairs, 44, 110, initial: 38);
  bid('recycler', cans, 98, 160);
  for (final to in [works, yard]) {
    trip('collector', to, 300, to == works ? 210 : 270, to == works ? 8 : 13);
    trip('transport', to, 500, to == works ? 320 : 390, to == works ? 10 : 15);
  }

  // Each historical transaction consumes its own lots, demand and vehicle slot.
  final now = DateTime.now().toUtc();
  void history(
    int hoursAgo,
    String stage,
    String buyer,
    String driver,
    String method,
    List<J> lots, {
    bool recovered = false,
  }) {
    final kg = lots.fold<int>(0, (sum, x) => sum + (x['kg'] as int));
    final material = lots.first['material'] as String;
    final ceiling = lots.map((x) => x['price'] as int).reduce(max) + 12;
    final d = need(
      buyer,
      material,
      kg,
      ceiling,
      'Sorted',
      method,
      '$method • $material collection',
    )..['kg'] = 0;
    final t = trip(
      driver,
      destination(buyer),
      kg,
      driver == 'collector' ? 190 : 260,
      buyer == 'industry' ? 8 : 13,
    )..['capacity'] = 0;
    final parts = <J>[];
    for (final x in lots) {
      parts.add({
        for (final key in [
          'id',
          'owner',
          'name',
          'location',
          'kg',
          'price',
          'quality',
          'condition',
          'visibleCondition',
          'region',
          'demo',
        ])
          key: x[key],
      });
      x['kg'] = 0;
    }
    String at(int offset) =>
        now.subtract(Duration(hours: hoursAgo - offset)).toIso8601String();
    final times = {
      'acceptedAt': at(0),
      if (stage != 'Accepted') 'collectedAt': at(1),
      if (stage == 'Delivered') 'deliveredAt': at(3),
      if (recovered) 'recoveredAt': at(24),
    };
    add('orders', buyer, destination(buyer), {
      'demandId': d['id'],
      'buyerId': d['owner'],
      'tripId': t['id'],
      'trip': t['name'],
      'carrier': t['owner'],
      'material': material,
      'kg': kg,
      'parts': parts,
      'cost': t['cost'],
      'solo': 180 * parts.length,
      'status': stage,
      'recovery': method,
      if (recovered) 'method': method,
      ...times,
      'updated': times.values.last,
    });
  }

  history(340, 'Delivered', 'industry', 'transport', 'Remanufacture', [
    lot(
      'host',
      'Wood',
      14,
      16,
      'Sorted',
      'Cot frame rails',
      'Dry hardwood, hardware removed.',
    ),
    lot(
      'collector',
      'Wood',
      46,
      13,
      'Sorted',
      'Salvaged battens',
      'Nails removed; bundled by width.',
    ),
  ], recovered: true);
  history(240, 'Delivered', 'recycler', 'collector', 'Recycle', [
    lot(
      'host',
      'Aluminium',
      4,
      96,
      'Sorted',
      'Kitchen cans',
      'Empty, rinsed and crushed.',
    ),
    lot(
      'household',
      'Aluminium',
      22,
      94,
      'Sorted',
      'Canteen cans',
      'Compacted beverage cans.',
    ),
  ], recovered: true);
  history(160, 'Delivered', 'industry', 'transport', 'Repair', [
    lot(
      'host',
      'Reusable',
      28,
      38,
      'Sorted',
      'Study desk',
      'Drawer runners need replacement.',
    ),
  ], recovered: true);
  history(96, 'Delivered', 'industry', 'collector', 'Reuse', [
    lot(
      'household',
      'Cardboard',
      42,
      10,
      'Ready',
      'Archive cartons',
      'Dry, undamaged lids.',
    ),
  ], recovered: true);
  history(16, 'Delivered', 'recycler', 'transport', 'Recycle', [
    lot(
      'collector',
      'Steel',
      80,
      32,
      'Sorted',
      'Steel shelf panels',
      'Separated from fixings.',
    ),
  ]);
  history(2, 'Collected', 'industry', 'collector', 'Remanufacture', [
    lot(
      'host',
      'Textiles',
      8,
      14,
      'Sorted',
      'Cotton curtains',
      'Clean fabric, hems frayed.',
    ),
    lot(
      'household',
      'Textiles',
      25,
      15,
      'Sorted',
      'Cotton sheets',
      'Laundered, sorted by colour.',
    ),
  ]);
  history(1, 'Accepted', 'recycler', 'transport', 'Recycle', [
    lot(
      'host',
      'HDPE',
      6,
      24,
      'Sorted',
      'Laundry containers',
      'Empty, rinsed and drained.',
    ),
    lot(
      'collector',
      'HDPE',
      44,
      25,
      'Sorted',
      'Ward collection drums',
      'Dry natural HDPE.',
    ),
  ]);
  s[marker] = true;
}
