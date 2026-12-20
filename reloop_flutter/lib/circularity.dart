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
    if (part['handlingShare'] != null)
      'Supplier handling deduction: ₹${part['handlingShare']}',
  ].whereType<String>().where((s) => s.trim().isNotEmpty);
  return details.isEmpty ? '' : '\n${details.join(' · ')}';
}

Widget landed(BuildContext context, J option, int base, String cost) {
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
              color: delta < 0 ? context.caution : context.accent,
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
      'live': target ? false : live,
    });
    if (target && next['cityDemo'] != true) {
      throw const FormatException('Hyderabad demo is unavailable.');
    }
    if (!target) examples = state;
    state = next;
    demo = false;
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
          d['collectionId'] != null ||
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
        d['deadline'],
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
    final unread = state['unread'] as int?;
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
              o['standalone'] != true &&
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
        "$lots active lots · ₹${state['proceeds'] ?? 0} estimated gross sales${(state['handling'] ?? 0) > 0 ? ' · ₹${state['netProceeds']} estimated after handling' : ''}",
      if (buyer || simulation)
        '${(state['demands'] as List).where((d) => mine(d)).length} open requests · $recovery awaiting recovery',
      if (carrier || simulation || pickups > 0 || (state['earnings'] ?? 0) > 0)
        "$pickups ${pickups == 1 ? 'pickup' : 'pickups'} due · ₹${state['earnings'] ?? 0} estimated gross freight",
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
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  for (final line in summary)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0x18ffffff),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        line,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          height: 1.35,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (cityDemo)
                const Text(
                  'Practice estimates only. You play every role.',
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
        if (notifications.isNotEmpty || (unread ?? 0) > 0)
          ExpansionTile(
            key: const PageStorageKey('inbox'),
            leading: const Icon(Icons.notifications_none),
            title: Text('Notifications (${unread ?? notifications.length})'),
            subtitle: unread == null
                ? null
                : Text(unread == 0 ? 'All caught up' : '$unread unread'),
            children: [
              if ((unread ?? 0) > 0)
                TextButton.icon(
                  onPressed: () => update('markRead'),
                  icon: const Icon(Icons.done_all),
                  label: const Text('Mark all as read'),
                ),
              ...paged<String>(
                'Notifications',
                notifications,
                (message) => ListTile(title: Text(message)),
              ),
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
                  'Confirm what happened to the delivered material. Only accepted material counts. Disposal is not recovery.',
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

  Widget orderCard(J o) {
    final matValue = (o['parts'] as List).fold<int>(
      0,
      (sum, p) => sum + ((p['kg'] as int? ?? 0) * (p['price'] as int? ?? 0)),
    );
    final unit = o['unit'] ?? 'kg';
    return tile(
      "#${o['id']} · ${o['status']}",
      "${o['material']} · ${o['kg']} $unit → ${o['location']}\n${o['trip']} · ₹${o['cost']} freight${matValue > 0 ? ' · ₹$matValue material' : ''}${o['score'] == null ? '' : ' · ${o['score']}/100'}\n${(o['parts'] as List).map((p) => "${p['name']}: ${p['kg']} $unit${(p['hub'] ?? '') == '' ? '' : ' at ${p['hub']}'}").join(' • ')}${o['method'] != null
          ? o['method'] == 'Dispose'
                ? '\nDisposed'
                : '\nRecovered · ${o['method']}'
          : o['plannedMethod'] == null
          ? ''
          : '\nPlanned · ${o['plannedMethod']}'}",
      icon: Icons.receipt_long_outlined,
      button: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          orderProgressSummary(o),
          if (o['deliveryMethod'] != null) ...[
            Text(
              'Transport confirmed · ${_arrangement(o)}',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: context.accent,
              ),
            ),
            Text(switch (o['status']) {
              'Accepted' => 'Pickup pending',
              'Collected' => 'Picked up · Delivery pending',
              'Delivered' => 'Delivery confirmed',
              _ => '${o['status']}',
            }),
            if (!isTransporter) ...[
              for (final p in o['parts'])
                Text(
                  '${p['name']} · ${p['kg']} ${o['unit'] ?? 'kg'}${o['standalone'] == true ? '' : ' × ₹${p['price'] ?? 0}'}${p['freightShare'] == null || o['standalone'] == true ? '' : ' · ₹${p['freightShare']} freight'}',
                ),
              Text(
                o['standalone'] == true
                    ? _balance(o, 0)
                    : 'Material total ₹${_materialValue(o)}\n${_balance(o, _materialValue(o))}',
              ),
            ] else
              Text(
                'Carrier only · ${_payerLabel(o['payer'])} pays ₹${o['cost']}',
              ),
            if ((o['km'] ?? 0) > 0)
              Text('${o['km']} km · ${o['distanceSource'] ?? 'Estimated'}'),
            const SizedBox(height: 10),
          ],
          if (o['handoverSteps'] == null &&
              ['Accepted', 'Collected', 'Delivered'].contains(o['status']))
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: LinearProgressIndicator(
                minHeight: 6,
                borderRadius: BorderRadius.circular(4),
                backgroundColor: context.soft,
                value: o['method'] != null
                    ? 1
                    : o['status'] == 'Delivered'
                    ? 0.75
                    : o['status'] == 'Collected'
                    ? 0.5
                    : 0.25,
                semanticsLabel: 'Order progress: ${o['method'] ?? o['status']}',
              ),
            ),
          if ((o['rejectedKg'] ?? 0) > 0)
            Text('${o['rejectedKg']} kg rejected'),
          if (o['expiresAt'] != null &&
              ['Accepted', 'Failed'].contains(o['status']))
            Text('Reservation expires: ${localTime(o['expiresAt'])}'),
          if (o['deadline'] != null)
            Text('Deadline: ${localTime(o['deadline'])}'),
          if (o['schedule'] != null)
            Text('Pickup: ${localTime(o['schedule'])}'),
          ...handoff(o),
          if (o['standalone'] != true &&
              o['status'] == 'Delivered' &&
              mine(o) &&
              o['recoveredAt'] == null &&
              o['method'] == null)
            FilledButton(
              onPressed: () => confirmRecovery(o),
              child: const Text('Record recovery'),
            ),
          TextButton.icon(
            icon: const Icon(Icons.directions_outlined),
            label: const Text('Get Directions'),
            onPressed: () {
              final stops = <J>[
                for (final p in (o['parts'] as List).cast<J>())
                  if (p['geo'] is J && p['geo']['lat'] is num)
                    {
                      'lat': p['geo']['lat'],
                      'lng': p['geo']['lng'],
                      'label': p['location'] ?? p['name'] ?? 'Pickup',
                    },
                if ((o['destGeo'] ?? o['geo']) is J &&
                    (o['destGeo'] ?? o['geo'])['lat'] is num)
                  {
                    'lat': (o['destGeo'] ?? o['geo'])['lat'],
                    'lng': (o['destGeo'] ?? o['geo'])['lng'],
                    'label': o['location'] ?? 'Delivery',
                  },
              ];
              if (stops.length >= 2) {
                showRouteMapDialog(
                  title: 'Order #${o['id']} Route',
                  stops: stops,
                );
              } else {
                showDirectionsMenu(
                  (o['destGeo'] ?? o['geo']) as J?,
                  o['location'] as String?,
                );
              }
            },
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
  }

  Widget passport(J o) {
    final events = (o['events'] as List? ?? []).whereType<J>().toList();
    // Older snapshots carried only the latest timestamp for each step.
    if (events.isEmpty) {
      const keys = {
        'Accepted': 'acceptedAt',
        'Failed': 'failedAt',
        'Rescheduled': 'rescheduledAt',
        'Collected': 'collectedAt',
        'Delivered': 'deliveredAt',
        'Cancelled': 'cancelledAt',
        'Expired': 'expiredAt',
        'Disputed': 'disputedAt',
        'Rejected': 'rejectedAt',
      };
      for (final entry in keys.entries) {
        if (o[entry.value] != null || entry.key == o['status']) {
          events.add({'type': entry.key, 'at': o[entry.value] ?? o['updated']});
        }
      }
      events.sort((a, b) => '${a['at']}'.compareTo('${b['at']}'));
    }
    final disposed = o['method'] == 'Dispose';
    if (o['method'] != null &&
        !events.any(
          (e) => const ['Recovered', 'Disposed'].contains(e['type']),
        )) {
      events.add({
        'type': disposed ? 'Disposed' : 'Recovered',
        'at': o['recoveredAt'],
      });
    }
    final receipts = (o['transfers'] as List? ?? const [])
        .whereType<J>()
        .toList();
    final custody = switch (o['status']) {
      'Accepted' => 'With supplier(s) · awaiting pickup',
      'Collected' => 'In transit with ${o['trip'] ?? 'carrier'}',
      'Delivered' => 'With buyer (${o['name'] ?? o['location']})',
      'Failed' => 'With supplier(s) · pickup failed',
      'Cancelled' || 'Expired' => 'Released back to supplier(s)',
      _ => '${o['status']}',
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    "Material passport #${o['id']}",
                    style: TextStyle(
                      color: context.accent,
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                    ),
                  ),
                ),
                statusPill(
                  context,
                  o['method'] != null
                      ? (disposed ? 'Outcome: Disposed' : 'Outcome: Recovered')
                      : '${o['status']}',
                  accent: o['method'] != null && !disposed,
                  caution: disposed || o['status'] == 'Rejected',
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              "${o['kg']} ${o['unit'] ?? 'kg'} ${o['material']} → ${o['location']}",
            ),
            Text("${o['trip']} · ₹${o['cost']} freight"),
            Text("Physical custody: $custody"),
            if (o['plannedMethod'] != null)
              Text("Planned: ${o['plannedMethod']}"),
            const Divider(height: 24),
            Text(
              'Origin & supplier lots',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: context.accent,
              ),
            ),
            const SizedBox(height: 6),
            for (final p in o['parts'])
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  "${p['name']} (${p['location'] ?? o['location']}) · ${p['kg']} ${o['unit'] ?? 'kg'}${(p['hub'] ?? '') == '' ? '' : ' · ${p['hub']}'}${partInfo(p)}",
                ),
              ),
            if ((o['rejectedKg'] ?? 0) > 0)
              Text('${o['rejectedKg']} kg rejected'),
            for (final key in [
              'failureReason',
              'disputeReason',
              'rejectionReason',
            ])
              if (o[key] != null) Text('Reason: ${o[key]}'),
            if (receipts.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Verified QR handovers (${receipts.length})',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: context.accent,
                ),
              ),
              const SizedBox(height: 4),
              for (final r in receipts)
                Text(
                  '• ${r['quantity']} ${r['unit'] ?? 'kg'} · ${r['from']} → ${r['to']} (${localTime(r['at'])})',
                  style: const TextStyle(fontSize: 12.5),
                ),
              const SizedBox(height: 8),
            ],
            for (final event in events)
              timelineStep(
                disposed && event['type'] == 'Recovered'
                    ? 'Disposed'
                    : event['type'],
                event['at'],
                !disposed && event['type'] == 'Recovered' ? o['method'] : null,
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
              color: timestamp == null ? context.subdued : context.accent,
            ),
            if (label != 'Recovered' && label != 'Disposed')
              Container(
                width: 2,
                height: 36,
                color: context.palette.outlineVariant,
              ),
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
                  style: TextStyle(color: context.subdued),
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
      "${i['rate']}% of marketplace deliveries · ${i['participants']} participating accounts\n₹${i['value']} material value",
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
      'Refurbished': i['refurbishedKg'] ?? 0,
    }, share: true),
    if (i['disposedKg'] != null || i['rejectedKg'] != null)
      tile(
        'Outside recovery',
        '${i['disposedKg'] ?? 0} kg disposed · ${i['rejectedKg'] ?? 0} kg rejected',
        icon: Icons.remove_circle_outline,
      ),
    chart('Marketplace freight', {
      'Separate pickups': i['baseline'],
      'Booked transport': i['freight'],
    }, unit: '₹'),
  ]);
}
