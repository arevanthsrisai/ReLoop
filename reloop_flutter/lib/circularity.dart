part of 'main.dart';

const carbonNote =
    'US EPA WARM v16 proxy for recycled PET and HDPE only, compared with landfill. Not measured.';

String listingGrade(J lot, bool supply) {
  final fields = [
    if (supply && lot['quality'] != null) '${lot['quality']} quality',
    if (!supply && lot['minQuality'] != null) 'Minimum: ${lot['minQuality']}',
    if (!supply && lot['recovery'] != null) 'Recovery: ${lot['recovery']}',
    if (lot['localOnly'] == true) 'Local only',
  ];
  return fields.isEmpty ? '' : '\n${fields.join(' · ')}';
}

String partInfo(J part) {
  final details = [
    part['quality'],
    part['condition'],
    part['reason'],
  ].whereType<String>().where((s) => s.trim().isNotEmpty);
  return details.isEmpty ? '' : '\n${details.join(' · ')}';
}

Widget landed(J option, int base, String cost) {
  final quoted = option['cost'] as int;
  final fee = option['id'] == -1 ? int.tryParse(cost) : quoted;
  if (fee == null || fee <= 0) return const SizedBox.shrink();
  final adjustment = fee - quoted;
  final amount = (option['landedCost'] ?? (base + quoted)) + adjustment;
  final delta = (option['budgetDelta'] as int? ?? 0) - adjustment;
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Landed cost: ₹$amount',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        if (option['budgetDelta'] != null)
          Text(
            delta == 0
                ? 'On budget'
                : '₹${delta.abs()} ${delta < 0 ? 'over' : 'under'} budget',
            style: TextStyle(
              color: delta < 0 ? const Color(0xff944216) : forest,
            ),
          ),
      ],
    ),
  );
}

extension _Circularity on _ExchangeState {
  Future<void> toggleCity() => run(() async {
    final target = !cityDemo;
    final next = await send('snapshot', {
      'cityDemo': target,
      'demo': false,
      'live': false,
    });
    if (target && next['cityDemo'] != true) {
      throw const FormatException('Hyderabad demo is unavailable.');
    }
    state = next;
    demo = live = false;
    resetFilters();
  });

  Iterable opportunities() => (state['demands'] as List).where(
    (d) => history.any(
      (v) =>
          v['kg'] > 0 &&
          (simulation || !mine(d)) &&
          v['round'] == d['round'] &&
          v['region'] == d['region'] &&
          v['material'] == d['material'] &&
          v['price'] <= d['price'] &&
          qualities.indexOf(v['quality'] ?? 'Mixed') >=
              qualities.indexOf(d['minQuality'] ?? 'Any') &&
          (d['localOnly'] != true ||
              v['location'].trim().toLowerCase() ==
                  d['location'].trim().toLowerCase()),
    ),
  );

  Map<int, List<J>> mergeGroups() {
    final reserved = (state['orders'] as List)
        .map((o) => o['demandId'])
        .toSet();
    final groups = <Record, List<J>>{};
    for (final J d in state['demands']) {
      if (!mine(d) ||
          d['kg'] <= 0 ||
          d['round'] != null ||
          reserved.contains(d['id'])) {
        continue;
      }
      final key = (
        d['material'],
        d['location'].trim().toLowerCase(),
        d['price'],
        d['minQuality'],
        d['localOnly'],
        d['recovery'],
        d['region'],
      );
      (groups[key] ??= []).add(d);
    }
    return {
      for (final group in groups.values)
        if (group.length > 1)
          for (final d in group) d['id'] as int: group,
    };
  }

  Future<void> combine(J d, List<J> group) async {
    final total = group.fold<int>(0, (kg, item) => kg + (item['kg'] as int));
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Combine requests?'),
        content: Text(
          'Merge ${group.length} open requests into #${d['id']} for $total kg of ${d['material']} in ${d['location']} at ₹${d['price']}/kg. The other requests will close. Booked requests are excluded.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm merge'),
          ),
        ],
      ),
    );
    if (confirm == true && mounted) {
      await update('combine', {'demandId': d['id']});
    }
  }

  Widget dashboardAction(String type, IconData icon, String text) =>
      TextButton.icon(
        onPressed: () => create(type),
        style: TextButton.styleFrom(
          foregroundColor: mint,
          padding: EdgeInsets.zero,
        ),
        icon: Icon(icon),
        label: Text(text),
      );

  Widget dashboard() {
    final notifications = (state['notifications'] as List? ?? [])
        .whereType<String>();
    final lots = history.where((x) => x['kg'] > 0).length;
    final pending = offers
        .where(
          (o) => ['Pending', 'Countered', 'Shortlisted'].contains(o['status']),
        )
        .length;
    final orders = state['orders'] as List;
    final pickups = orders
        .where((o) => o['carrier'] == user['id'] && o['status'] == 'Accepted')
        .length;
    final recovery = orders
        .where(
          (o) =>
              mine(o) &&
              o['status'] == 'Delivered' &&
              o['recoveredAt'] == null &&
              o['method'] == null,
        )
        .length;
    final summary = [
      if (!buyer && !carrier ||
          lots > 0 ||
          (state['proceeds'] ?? 0) > 0 ||
          simulation)
        '$lots active lots · ₹${state['proceeds'] ?? 0} gross sales',
      if (buyer || simulation)
        '${(state['demands'] as List).where((d) => mine(d)).length} open requests · $recovery awaiting recovery',
      if (carrier || simulation || pickups > 0 || (state['earnings'] ?? 0) > 0)
        '$pickups pickups due · ₹${state['earnings'] ?? 0} gross freight',
      if (pending > 0) '$pending open offers',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: forest,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "${user['name']} · ${user['role']}",
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                cityDemo ? 'Hyderabad · All roles' : '${user['location']}',
                style: const TextStyle(color: mint),
              ),
              const Divider(color: Color(0x44ffffff), height: 22),
              Text(
                summary.join('\n'),
                style: const TextStyle(
                  color: Colors.white,
                  height: 1.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (cityDemo)
                const Text(
                  'Open Demand to match a request. Follow the order through pickup, delivery and recovery.',
                  style: TextStyle(color: mint),
                ),
              if (!simulation && (buyer || carrier))
                Wrap(
                  spacing: 12,
                  children: [
                    if (buyer)
                      dashboardAction(
                        'demand',
                        Icons.inventory_2_outlined,
                        'New request',
                      ),
                    if (carrier)
                      dashboardAction(
                        'trip',
                        Icons.local_shipping_outlined,
                        'New trip',
                      ),
                  ],
                ),
              if (state['locked'] != true && !simulation)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: mint,
                    padding: EdgeInsets.zero,
                  ),
                  onPressed: toggleCity,
                  icon: const Icon(Icons.location_city_outlined),
                  label: const Text('Hyderabad demo'),
                ),
            ],
          ),
        ),
        if (notifications.isNotEmpty)
          ExpansionTile(
            leading: const Icon(Icons.notifications_none),
            title: Text('Notifications (${notifications.length})'),
            children: [
              for (final message in notifications)
                ListTile(title: Text(message)),
            ],
          ),
      ],
    );
  }

  Future<void> confirmRecovery(J order) async {
    String method = methods.contains(order['plannedMethod'])
        ? order['plannedMethod']
        : 'Recycle';
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          scrollable: true,
          title: const Text('Record recovery'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "#${order['id']} · ${order['kg']} kg ${order['material']}",
                ),
                const SizedBox(height: 12),
                const Text(
                  'Confirm what happened to the delivered material. This records the outcome for the full order.',
                ),
                const SizedBox(height: 20),
                dropdown(
                  methods,
                  method,
                  'Recovery method',
                  (v) => refresh(() => method = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, method),
              child: const Text('Confirm recovery'),
            ),
          ],
        ),
      ),
    );
    if (choice != null && mounted) {
      await update('recover', {'orderId': order['id'], 'method': choice});
    }
  }

  Widget orderCard(J o) => tile(
    "#${o['id']} · ${o['status']}",
    "${o['material']} · ${o['kg']} kg → ${o['location']}\n${o['trip']} · ₹${o['cost']}${o['score'] == null ? '' : ' · ${o['score']}/100'}\n${(o['parts'] as List).map((p) => "${p['name']}: ${p['kg']} kg${(p['hub'] ?? '') == '' ? '' : ' at ${p['hub']}'}").join(' • ')}${o['method'] != null
        ? '\nRecovered · ${o['method']}'
        : o['plannedMethod'] == null
        ? ''
        : '\nPlanned · ${o['plannedMethod']}'}",
    icon: Icons.receipt_long_outlined,
    button: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (o['status'] == 'Accepted' && o['carrier'] == user['id'])
          FilledButton(
            onPressed: () => update('pickup', {'orderId': o['id']}),
            child: const Text('Confirm pickup'),
          ),
        if (o['status'] == 'Collected' && mine(o))
          FilledButton(
            onPressed: () => update('deliver', {'orderId': o['id']}),
            child: const Text('Confirm delivery'),
          ),
        if (o['status'] == 'Delivered' &&
            mine(o) &&
            o['recoveredAt'] == null &&
            o['method'] == null)
          FilledButton(
            onPressed: () => confirmRecovery(o),
            child: const Text('Record recovery'),
          ),
        TextButton(
          onPressed: () => showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              scrollable: true,
              content: SizedBox(width: 440, child: passport(o)),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
          child: const Text('View passport'),
        ),
      ],
    ),
  );

  Widget passport(J o) {
    final events = {
      'Accepted': o['acceptedAt'],
      'Collected': o['collectedAt'],
      'Delivered': o['deliveredAt'],
      'Recovered': o['recoveredAt'],
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "Material passport #${o['id']}",
              style: const TextStyle(
                color: forest,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
            Text("${o['kg']} kg ${o['material']} → ${o['location']}"),
            Text("${o['trip']} · ₹${o['cost']} freight"),
            if (o['plannedMethod'] != null)
              Text("Planned: ${o['plannedMethod']}"),
            const Divider(height: 24),
            for (final p in o['parts'])
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  "${p['name']} · ${p['kg']} kg${(p['hub'] ?? '') == '' ? '' : ' · ${p['hub']}'}${partInfo(p)}",
                ),
              ),
            for (final e in events.entries)
              timelineStep(
                e.key,
                e.value,
                e.key == 'Recovered' ? o['method'] : null,
              ),
            if (o['value'] != null) Text("Material value: ₹${o['value']}"),
            if (o['recoveredAt'] != null)
              Text(
                o['co2Kg'] == null
                    ? 'No emissions estimate. $carbonNote'
                    : "Estimated avoided emissions: ${o['co2Kg']} kg CO₂e. $carbonNote",
              ),
          ],
        ),
      ),
    );
  }

  Widget timelineStep(String label, dynamic timestamp, String? method) {
    final date = DateTime.tryParse('$timestamp')?.toLocal();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Icon(
              timestamp == null
                  ? Icons.radio_button_unchecked
                  : Icons.check_circle,
              size: 18,
              color: timestamp == null ? Colors.blueGrey : forest,
            ),
            if (label != 'Recovered')
              Container(width: 2, height: 36, color: const Color(0xffcce4d3)),
          ],
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  method == null ? label : '$label · $method',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                Text(
                  date == null
                      ? 'Not recorded'
                      : '${date.toString().substring(0, 16)} local time',
                  style: const TextStyle(color: Color(0xff456354)),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> impactCards(J i) => responsiveRows([
    tile(
      "${i['recoveredKg']} kg recovered",
      "${i['rate']}% of marketplace deliveries · ${i['participants']} participants\n₹${i['value']} material value",
      icon: Icons.loop,
    ),
    tile(
      i['co2Kg'] == null || i['coveredKg'] == 0
          ? 'No emissions estimate'
          : "${i['co2Kg']} kg CO₂e avoided",
      "$carbonNote Covers ${i['coveredKg']} kg.",
      icon: Icons.cloud_outlined,
    ),
    chart('Marketplace recovery', {
      'Reused': i['reusedKg'],
      'Repaired': i['repairedKg'],
      'Remanufactured': i['remanufacturedKg'],
      'Recycled': i['recycledKg'],
    }, share: true),
    chart('Marketplace freight', {
      'Separate pickups': i['baseline'],
      'Booked transport': i['freight'],
    }, unit: '₹'),
  ]);
}
