part of 'main.dart';

String estimate(List supplies, String material, int? kg, [String unit = 'kg']) {
  final prices = [
    for (final lot in supplies)
      if ((lot['unit'] ?? 'kg') == unit &&
          categoryOf(lot['material']) == categoryOf(material) &&
          lot['kg'] > 0 &&
          lot['price'] > 0)
        lot['price'] as int,
  ]..sort();
  if (prices.isEmpty) return 'No active $material asking prices yet.';
  final average = prices.reduce((a, b) => a + b) / prices.length;
  return '$material · ₹${average.toStringAsFixed(2)}/$unit average ask across ${prices.length} active ${prices.length == 1 ? 'lot' : 'lots'}${kg != null && kg > 0 ? '\nEstimated value: ₹${(average * kg).round()} for $kg $unit before transport' : ''}';
}

extension _Workflows on _ExchangeState {
  List get offers => state['offers'] ?? [];
  List get history => state['history'] ?? [];
  bool mine(J v) => user['id'] != null && v['owner'] == user['id'];
  Future<void> transact(
    String action,
    J v, {
    String? kind,
    int? initialSupplyId,
    int? initialKg,
    int? initialPrice,
    String? initialDeliveryMethod,
    int? initialTripId,
    int? initialCost,
  }) async {
    final profile = action == 'profile',
        bid = action == 'bid',
        proposeSale = action == 'proposeSale',
        edit = action == 'edit',
        counter = action == 'counter';
    final labels = <String, String>{
      'profile': 'Save profile',
      'bid': 'Send offer',
      'proposeSale': 'Send selling proposal',
      'counter': 'Send counteroffer',
      'edit': 'Save listing',
      'close': 'Close post',
      'agree': 'Confirm order',
      'replay': 'Repeat PET demo',
      'renew': 'Renew listing',
    };
    final values = <String, String>{
      if (profile) ...{'name': user['name'], 'location': user['location']},
      if (bid || edit || proposeSale) 'kg': '${initialKg ?? v['kg']}',
      if (bid || edit || counter || proposeSale)
        'price': '${initialPrice ?? v['price']}',
      if (bid || proposeSale) 'cost': '${initialCost ?? 0}',
    };
    final fields = {
      'name': 'Name or organisation',
      'location': 'City',
      'kg': 'Quantity (${v['unit'] ?? 'kg'})',
      'price': 'Price (₹/${v['unit'] ?? 'kg'})',
      'cost': 'Estimated transport cost (₹)',
    };
    final trips = ((state['trips'] as List?) ?? []).cast<J>();
    var deliveryMethod =
        initialDeliveryMethod ??
        (v['deliveryMethod'] as String? ?? 'Buyer pickup');
    var selectedTripId =
        initialTripId ??
        (v['tripId'] as int?) ??
        (trips.isNotEmpty ? trips.first['id'] as int : -1);
    final myMatchingSupplies = proposeSale
        ? ((state['supplies'] as List?) ?? [])
              .cast<J>()
              .where(
                (s) =>
                    mine(s) &&
                    (s['unit'] ?? 'kg') == (v['unit'] ?? 'kg') &&
                    (s['kg'] as int? ?? 0) > 0 &&
                    categoryOf(s['material']) == categoryOf(v['material']),
              )
              .toList()
        : <J>[];
    int? selectedSupplyId =
        initialSupplyId ??
        (myMatchingSupplies.isNotEmpty
            ? myMatchingSupplies.first['id'] as int
            : null);
    final form = GlobalKey<FormState>();
    J? profileGeo = profile && user['geo'] is J
        ? J.from(user['geo'] as J)
        : null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          scrollable: true,
          title: Text(switch (action) {
            'profile' => 'Edit profile',
            'bid' => 'Make purchase proposal',
            'proposeSale' => 'Send selling proposal',
            'counter' => 'Counteroffer',
            'edit' => 'Edit listing',
            _ => labels[action]!,
          }),
          content: SizedBox(
            width: 420,
            child: Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (profile) Text('Account type: ${user['role']}'),
                  if (action == 'close')
                    Text(
                      'Remove ${v['listingTitle'] ?? v['material'] ?? v['location']} from the active market?',
                    ),
                  if (action == 'replay')
                    const Text(
                      'Start another private PET collection with sample listings, demand and transport. Previous orders stay in your history.',
                    ),
                  if (action == 'renew')
                    Text(
                      'List the next ${v['cadence']} batch of ${v['material']}?',
                    ),
                  if (bid || edit)
                    Text(
                      '${v['material']} · ${v['kg']} ${v['unit'] ?? 'kg'} at ₹${v['price']}/${v['unit'] ?? 'kg'}',
                    ),
                  if (proposeSale)
                    Text(
                      'Buyer: ${v['buyerName'] ?? v['name'] ?? 'Buyer'} · Needs ${v['kg'] ?? v['requiredKg']} ${v['unit'] ?? 'kg'} ${v['material']} up to ₹${v['price'] ?? v['offeredPrice']}/${v['unit'] ?? 'kg'}',
                    ),
                  if (counter || action == 'agree')
                    Text(
                      '${v['kg']} ${v['unit'] ?? 'kg'} ${v['material'] ?? v['title']} at ₹${v['price']}/${v['unit'] ?? 'kg'} · ₹${(v['price'] as int) * (v['kg'] as int)} for material\n${v['deliveryMethod'] ?? 'Buyer pickup'} · ₹${v['cost'] ?? '—'} estimated transport',
                    ),
                  if (action == 'agree')
                    const Text(
                      'This books the order and reserves the material atomically.',
                    ),
                  if (proposeSale && myMatchingSupplies.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int?>(
                      isExpanded: true,
                      initialValue: selectedSupplyId,
                      decoration: const InputDecoration(
                        labelText: 'Link your supply listing (optional)',
                      ),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('Direct proposal (no linked listing)'),
                        ),
                        for (final s in myMatchingSupplies)
                          DropdownMenuItem<int?>(
                            value: s['id'] as int,
                            child: Text(
                              '${s['listingTitle'] ?? s['material']} (${s['kg']} ${s['unit'] ?? 'kg'})',
                            ),
                          ),
                      ],
                      onChanged: (val) => refresh(() => selectedSupplyId = val),
                    ),
                  ],
                  if (bid || proposeSale || counter) ...[
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: deliveryMethod,
                      decoration: const InputDecoration(
                        labelText: 'Delivery arrangement',
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: 'Buyer pickup',
                          child: Text('Buyer pickup'),
                        ),
                        const DropdownMenuItem(
                          value: 'Seller delivery',
                          child: Text('Seller delivery'),
                        ),
                        if (trips.isNotEmpty && (v['unit'] ?? 'kg') == 'kg')
                          const DropdownMenuItem(
                            value: 'Collector',
                            child: Text(
                              'Collection through available collector',
                            ),
                          ),
                      ],
                      onChanged: (val) {
                        if (val == null) return;
                        refresh(() {
                          deliveryMethod = val;
                          if (val == 'Collector' &&
                              selectedTripId <= 0 &&
                              trips.isNotEmpty) {
                            selectedTripId = trips.first['id'] as int;
                          }
                          if (val == 'Collector' && selectedTripId > 0) {
                            final t = trips
                                .where((e) => e['id'] == selectedTripId)
                                .firstOrNull;
                            if (t != null) values['cost'] = '${t['cost']}';
                          } else if (val == 'Buyer pickup' &&
                              (values['cost'] == null ||
                                  values['cost']!.isEmpty)) {
                            values['cost'] = '0';
                          }
                        });
                      },
                    ),
                    if (deliveryMethod == 'Collector' && trips.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int>(
                        isExpanded: true,
                        initialValue:
                            trips.any((t) => t['id'] == selectedTripId)
                            ? selectedTripId
                            : trips.first['id'] as int,
                        decoration: const InputDecoration(
                          labelText: 'Available collector route',
                        ),
                        items: [
                          for (final t in trips)
                            DropdownMenuItem<int>(
                              value: t['id'] as int,
                              child: Text(
                                '${t['name']} · ₹${t['cost']} (${t['capacity']} kg cap)',
                              ),
                            ),
                        ],
                        onChanged: (val) {
                          if (val == null) return;
                          refresh(() {
                            selectedTripId = val;
                            final t = trips
                                .where((e) => e['id'] == val)
                                .firstOrNull;
                            if (t != null) values['cost'] = '${t['cost']}';
                          });
                        },
                      ),
                    ],
                  ],
                  for (final key in values.keys)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: TextFormField(
                        initialValue: values[key],
                        decoration: InputDecoration(labelText: fields[key]),
                        keyboardType: profile
                            ? TextInputType.text
                            : TextInputType.number,
                        onChanged: (val) =>
                            refresh(() => values[key] = val.trim()),
                        validator: (val) {
                          if (profile) {
                            return (val ?? '').trim().isEmpty
                                ? 'Required'
                                : null;
                          }
                          final n = int.tryParse(val ?? '');
                          if (key == 'cost') {
                            if (n == null || n < 0) {
                              return 'Enter 0 or a positive whole number';
                            }
                            return null;
                          }
                          if (n == null || n <= 0) {
                            return 'Enter a positive whole number';
                          }
                          if ((bid || edit) && key == 'kg' && n > v['kg']) {
                            return 'Only ${v['kg']} ${v['unit'] ?? 'kg'} available';
                          }
                          if (proposeSale &&
                              key == 'kg' &&
                              n > (v['kg'] ?? v['requiredKg'] ?? 1000000)) {
                            return 'Exceeds required ${v['kg'] ?? v['requiredKg']} ${v['unit'] ?? 'kg'}';
                          }
                          return null;
                        },
                      ),
                    ),
                  if (profile)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.map_outlined),
                        label: Text(
                          profileGeo != null
                              ? 'Pinned: ${formatGeoLabel(profileGeo!, fallback: values['location'])}'
                              : 'Pick on map / GPS',
                        ),
                        onPressed: () async {
                          final picked = await pickLocationDialog(
                            initialGeo: profileGeo,
                            initialCity: values['location'],
                          );
                          if (picked != null && ctx.mounted) {
                            refresh(() {
                              profileGeo = picked['geo'] as J;
                              values['location'] = picked['label'] as String;
                            });
                          }
                        },
                      ),
                    ),
                  if (bid || edit || counter || proposeSale)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Text(
                        'Material total: ₹${(int.tryParse(values['kg'] ?? '${v['kg']}') ?? 0) * (int.tryParse(values['price'] ?? '0') ?? 0)}',
                        style: TextStyle(
                          color: context.accent,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (form.currentState!.validate()) Navigator.pop(ctx, true);
              },
              child: Text(labels[action]!),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    await run(() async {
      state = await send(action, {
        'kind': ?kind,
        if (action != 'replay' && !profile)
          (bid
                  ? 'supplyId'
                  : proposeSale
                  ? 'demandId'
                  : counter || action == 'agree'
                  ? 'offerId'
                  : 'id'):
              v['id'] ?? v['demandId'],
        if (proposeSale && selectedSupplyId != null)
          'supplyId': selectedSupplyId,
        if (bid || proposeSale || counter) 'deliveryMethod': deliveryMethod,
        if ((bid || proposeSale || counter) &&
            deliveryMethod == 'Collector' &&
            selectedTripId > 0)
          'tripId': selectedTripId,
        if (profile && profileGeo != null) 'geo': profileGeo,
        for (final entry in values.entries)
          entry.key: profile ? entry.value.trim() : int.parse(entry.value),
      });
      if (action == 'replay') resetFilters();
      note(switch (action) {
        'agree' =>
          isIndividual
              ? 'Order booked! Track handover below.'
              : 'Order booked. See Orders for pickup.',
        'replay' => 'PET demo ready. Match suppliers in Demand.',
        'profile' => 'Profile saved',
        'bid' => 'Purchase proposal sent',
        'proposeSale' => 'Selling proposal sent',
        'counter' => 'Counteroffer sent',
        'close' => 'Post closed',
        'edit' => 'Listing saved',
        _ => 'Listing renewed',
      });
    });
  }

  Future<void> showBuyerMatchesDialog(J supply, List<J> initialMatches) async {
    var sortBy = 'net';
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final sorted = List<J>.from(initialMatches)
            ..sort((a, b) {
              if (sortBy == 'price') {
                return (b['offeredPrice'] as int).compareTo(
                  a['offeredPrice'] as int,
                );
              }
              if (sortBy == 'distance') {
                final da = a['distanceKm'] as num?;
                final db = b['distanceKm'] as num?;
                if (da != null && db != null) return da.compareTo(db);
                if (da != null) return -1;
                if (db != null) return 1;
                return 0;
              }
              final na = a['netEarnings'] as int?;
              final nb = b['netEarnings'] as int?;
              if (na != null && nb != null && na != nb) return nb.compareTo(na);
              if (na != null && nb == null) return -1;
              if (na == null && nb != null) return 1;
              return (b['grossValue'] as int).compareTo(a['grossValue'] as int);
            });
          return AlertDialog(
            scrollable: true,
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    'Matching buyers · ${supply['listingTitle'] ?? supply['material']} (${supply['kg']} ${supply['unit'] ?? 'kg'})',
                  ),
                ),
                demoTip(
                  'Buyer Recommendations',
                  'Buyers are ranked by recurring history, estimated net earnings after transport, stakeholder fit, distance and quantity compatibility.',
                ),
              ],
            ),
            content: SizedBox(
              width: 520,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (initialMatches.isEmpty)
                    const Text(
                      'No active demand requests match this material, quality and location yet. Your listing is live for incoming offers.',
                    )
                  else ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final entry in const {
                          'net': 'Best net earnings',
                          'price': 'Highest offered price',
                          'distance': 'Nearest distance',
                        }.entries)
                          ChoiceChip(
                            label: Text(entry.value),
                            selected: sortBy == entry.key,
                            onSelected: (_) =>
                                refresh(() => sortBy = entry.key),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    for (final b in sorted.take(12))
                      Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                children: [
                                  Text(
                                    '${b['buyerName']} · ${b['buyerRole']}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: context.accent,
                                    ),
                                  ),
                                  Chip(
                                    label: Text(
                                      '${b['matchType']} match · ${b['bookableKg']} of ${b['requiredKg']} ${b['unit'] ?? 'kg'}',
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${b['location']} · ${b['distanceKm'] != null ? '${b['distanceKm']} km away' : 'Distance unknown'}',
                              ),
                              Text(
                                'Offered price: ₹${b['offeredPrice']}/${b['unit'] ?? 'kg'} · Material value: ₹${b['grossValue']}',
                              ),
                              Text(
                                b['transportKnown'] == true
                                    ? 'Est. transport: ₹${b['transportCost']} (${b['transportMode']})'
                                    : 'Est. transport: Unknown (buyer pickup or quote needed)',
                              ),
                              const SizedBox(height: 4),
                              Text(
                                b['netEarnings'] != null
                                    ? 'Estimated net earnings: ₹${b['netEarnings']}'
                                    : 'Estimated net earnings: Unknown transport (₹${b['grossValue']} gross)',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: context.accent,
                                ),
                              ),
                              if (b['reasons'] is List &&
                                  (b['reasons'] as List).isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (final reason in (b['reasons'] as List))
                                      statusPill(
                                        context,
                                        '$reason',
                                        accent: true,
                                      ),
                                  ],
                                ),
                              ],
                              const SizedBox(height: 8),
                              FilledButton(
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  transact(
                                    'proposeSale',
                                    {
                                      'id': b['demandId'],
                                      'demandId': b['demandId'],
                                      'buyerName': b['buyerName'],
                                      'material': b['material'],
                                      'kg': b['requiredKg'],
                                      'unit': b['unit'] ?? 'kg',
                                      'price': b['offeredPrice'],
                                    },
                                    initialSupplyId: supply['id'] as int,
                                    initialKg: b['bookableKg'] as int,
                                    initialPrice: b['offeredPrice'] as int,
                                    initialDeliveryMethod: b['tripId'] != null
                                        ? 'Collector'
                                        : 'Buyer pickup',
                                    initialTripId: b['tripId'] as int?,
                                    initialCost:
                                        (b['transportCost'] as int?) ?? 0,
                                  );
                                },
                                child: const Text('Send selling proposal'),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget offerTile(J o) {
    final isSellProposal = o['direction'] == 'sell';
    final seller = (o['sellerId'] ?? o['seller']) == user['id'];
    final pending = o['status'] == 'Pending';
    final awaiting =
        o['awaitingParty'] ??
        (o['status'] == 'Countered'
            ? (o['buyerId'] ?? o['owner'])
            : (o['sellerId'] ?? o['seller']));
    final activeStatus = [
      'Pending',
      'Shortlisted',
      'Countered',
    ].contains(o['status']);
    final canRespond = activeStatus && awaiting == user['id'];
    final total = o['totalValue'] ?? ((o['kg'] as int) * (o['price'] as int));
    final linkedSupply = o['supplyId'] != null
        ? ((state['supplies'] as List?) ?? const [])
              .whereType<J>()
              .where((s) => s['id'] == o['supplyId'])
              .firstOrNull
        : null;
    final nextLabel = !activeStatus
        ? '${o['status']}'
        : canRespond
        ? 'Action needed: Your response'
        : 'Waiting for ${awaiting == (o['buyerId'] ?? o['owner']) ? 'buyer' : 'seller'}';
    return tile(
      "${isSellProposal ? 'Sale proposal' : 'Purchase proposal'} · ${o['title'] ?? o['material']} · ₹${o['price']}/${o['unit'] ?? 'kg'}",
      [
        if (seller)
          'Buyer: ${o['buyer'] ?? o['buyerName'] ?? o['name'] ?? 'buyer'}'
        else
          'Seller: ${o['sellerName'] ?? 'seller'}',
        "${o['kg']} ${o['unit'] ?? 'kg'} · Material total ₹$total · ${o['status']}",
        "${o['deliveryMethod'] ?? 'Buyer pickup'} · ₹${o['cost'] ?? '—'} transport",
      ].join('\n'),
      image: linkedSupply?['image'] as String?,
      icon: Icons.handshake_outlined,
      badges: [
        statusPill(
          context,
          nextLabel,
          icon: canRespond
              ? Icons.notifications_active_outlined
              : Icons.schedule,
          accent: canRespond,
          caution: o['status'] == 'Declined' || o['status'] == 'Expired',
        ),
      ],
      button: canRespond
          ? Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  onPressed: () => transact('agree', o),
                  child: const Text('Accept offer'),
                ),
                if (o['price'] != 0)
                  OutlinedButton(
                    onPressed: () => transact('counter', o),
                    child: const Text('Counter'),
                  ),
                if (pending)
                  TextButton(
                    onPressed: () => update('decideOffer', {
                      'offerId': o['id'],
                      'shortlist': true,
                    }),
                    child: const Text('Shortlist'),
                  ),
                TextButton(
                  onPressed: () => update('decideOffer', {
                    'offerId': o['id'],
                    'shortlist': false,
                  }),
                  child: const Text('Decline'),
                ),
              ],
            )
          : null,
    );
  }

  Widget historyTile(J h) {
    final due = DateTime.tryParse(h['nextDue'] ?? '')?.toLocal();
    final ready = due != null && !DateTime.now().isBefore(due);
    return tile(
      h['listingTitle'] ?? h['material'],
      [
        "${h['originalKg'] ?? h['kg']} ${h['unit'] ?? 'kg'} listed · ${h['closed'] == true ? 'Closed' : '${h['kg']} ${h['unit'] ?? 'kg'} available'}",
        if (logistics(h).isNotEmpty) logistics(h),
        if (due != null)
          "Next batch: ${due.toString().substring(0, 16)} local time",
      ].join('\n'),
      image: h['image'],
      button: ready
          ? FilledButton(
              onPressed: () => transact('renew', h),
              child: const Text('Renew listing'),
            )
          : null,
    );
  }

  Widget management(J v, String key) => Wrap(
    spacing: 8,
    children: [
      if (key == 'supplies' && v['price'] != 0)
        OutlinedButton(
          onPressed: () => transact('edit', v),
          child: const Text('Edit listing'),
        ),
      TextButton(
        onPressed: () => transact('close', v, kind: key),
        child: const Text('Close post'),
      ),
    ],
  );
  String logistics(J v) => [
    if (v['deadline'] != null) 'Deadline: ${localTime(v['deadline'])}',
    if (v['availableAt'] != null) 'Available: ${localTime(v['availableAt'])}',
    if (v['fuelPrice'] != null)
      '₹${v['fuelPrice']}/L · ${v['efficiency']} km/L · ₹${v['overhead']} overhead',
    if ((v['hub'] ?? '') != '') 'Hub: ${v['hub']}',
    if ((v['cadence'] ?? 'Once') != 'Once') v['cadence'],
    if ((v['deliveryCost'] ?? 0) > 0) 'Seller delivery ₹${v['deliveryCost']}',
  ].join(' · ');
  Widget chart(
    String heading,
    Map<String, int> values, {
    String unit = ' kg',
    bool share = false,
  }) {
    final max = values.values.fold<int>(
      0,
      (a, b) => share
          ? a + b
          : a > b
          ? a
          : b,
    );
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              heading,
              style: TextStyle(
                color: context.accent,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
            for (final e in values.entries) ...[
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text(e.key),
                  Text(
                    unit == '₹' ? '₹${e.value}' : '${e.value}$unit',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: max > 0 ? e.value / max : 0,
                semanticsLabel: e.key,
                minHeight: 10,
                backgroundColor: context.soft,
                color: context.accent,
                borderRadius: BorderRadius.circular(5),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
