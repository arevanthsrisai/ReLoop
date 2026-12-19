part of 'main.dart';

Widget _numberInput(
  String label,
  ValueChanged<int> save, {
  bool optional = false,
  int minimum = 1,
  int maximum = 1000000,
  ValueChanged<String>? onChanged,
  ValueGetter<int>? floor,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 14),
  child: TextFormField(
    onChanged: onChanged,
    keyboardType: TextInputType.number,
    textInputAction: TextInputAction.next,
    decoration: InputDecoration(labelText: label),
    validator: (s) {
      if (optional && s!.trim().isEmpty) return null;
      final v = int.tryParse(s!);
      final low = floor?.call() ?? minimum;
      if (v == null || v < low || v > maximum) {
        return 'Enter a whole number from $low to $maximum';
      }
      return null;
    },
    onSaved: (s) {
      if (s!.trim().isNotEmpty) save(int.parse(s));
    },
  ),
);

extension _Hubs on _ExchangeState {
  bool get canCreateHub =>
      simulation || const ['Aggregator', 'Municipal'].contains(user['role']);
  List<J> get batches => (state['hubs'] as List? ?? []).cast<J>();

  Future<void> createHub() async {
    if (!canCreateHub) return;
    final form = GlobalKey<FormState>();
    final data = <String, dynamic>{
      'material': kinds.first,
      'requestId': DateTime.now().microsecondsSinceEpoch.toString(),
    };
    var target = 1;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          scrollable: true,
          title: const Text('New collection hub'),
          content: SizedBox(
            width: 440,
            child: Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final entry in {
                    'name': 'Hub name',
                    'location': 'City',
                  }.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: TextFormField(
                        initialValue: entry.key == 'location'
                            ? (cityDemo ? 'Hyderabad' : user['location'])
                            : null,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(labelText: entry.value),
                        validator: (s) => s!.trim().isEmpty ? 'Required' : null,
                        onSaved: (s) => data[entry.key] = s!.trim(),
                      ),
                    ),
                  dropdown(
                    kinds,
                    data['material'],
                    'Material',
                    (s) => refresh(() => data['material'] = s),
                  ),
                  _numberInput(
                    'Target (kg)',
                    (v) => data['target'] = v,
                    onChanged: (s) => target = int.tryParse(s) ?? 1,
                  ),
                  _numberInput(
                    'Capacity (kg)',
                    (v) => data['capacity'] = v,
                    floor: () => target,
                  ),
                  _numberInput(
                    'Handling cost (₹)',
                    (v) => data['handlingCost'] = v,
                    minimum: 0,
                  ),
                  const Text(
                    'Enter the total handling cost for the batch. Each lot shares it in proportion to its weight.',
                  ),
                  _ScheduleField(
                    'Collection time',
                    (v) => data['scheduledAt'] = v,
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
                if (!form.currentState!.validate()) return;
                form.currentState!.save();
                Navigator.pop(ctx, true);
              },
              child: const Text('Create hub'),
            ),
          ],
        ),
      ),
    );
    if (confirm == true && mounted && canCreateHub) {
      await update('createHub', data);
    }
  }

  Widget hubPanel() => ExpansionTile(
    key: const PageStorageKey('collectionHubs'),
    leading: const Icon(Icons.warehouse_outlined),
    title: const Text('Collection hubs'),
    subtitle: Text(
      batches.isEmpty
          ? 'Schedule a shared pickup'
          : '${batches.length} batches · pool existing lots',
    ),
    children: [
      if (canCreateHub)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: FilledButton.icon(
            onPressed: createHub,
            icon: const Icon(Icons.add),
            label: const Text('Create hub'),
          ),
        ),
      ...paged<J>('Hubs', batches.reversed, hubCard),
    ],
  );

  String handling(J hub, J lot, {bool joining = false}) {
    final weight = lot['kg'] as int;
    final total = (hub['kg'] as int) + (joining ? weight : 0);
    return total == 0
        ? 'Not available'
        : '₹${(hub['handlingCost'] * weight / total).toStringAsFixed(2)}';
  }

  Widget hubCard(J h) {
    final kg = h['kg'] as int, reserved = (h['reserved'] ?? 0) as int;
    final available = h['capacity'] - kg - reserved;
    final lots = (state['supplies'] as List).cast<J>().where(
      (x) => mine(x) && x['kg'] > 0 && x['round'] == null,
    );
    final joined = lots.where((x) => x['hubId'] == h['id']);
    final eligible = lots
        .where(
          (x) =>
              x['hubId'] == null &&
              x['material'] == h['material'] &&
              x['region'] == h['region'] &&
              x['kg'] <= available,
        )
        .toList();
    final past =
        DateTime.tryParse('${h['scheduledAt']}')?.isAfter(DateTime.now()) !=
        true;
    return tile(
      '${h['name']} · ${h['material']}',
      [
        '${h['location']} · ${localTime(h['scheduledAt'])}',
        '${mine(h) ? 'Your hub · ' : ''}${past
            ? 'Collection time passed'
            : h['viable'] == true
            ? 'Ready to collect'
            : 'Not viable yet'} · ${h['buyers']} potential buyers',
        '$kg kg pooled · ${h['target']} kg target',
        '${h['capacity']} kg capacity · $reserved kg reserved',
        '₹${h['value']} material · ₹${h['handlingCost']} handling',
      ].join('\n'),
      icon: Icons.warehouse_outlined,
      button: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LinearProgressIndicator(
            value: (kg / h['target']).clamp(0.0, 1.0),
            semanticsLabel:
                'Collection target: $kg of ${h['target']} kilograms',
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
          ),
          const SizedBox(height: 10),
          for (final x in joined) ...[
            Text(
              'Lot #${x['id']} · ${x['kg']} kg · estimated handling ${handling(h, x)}',
            ),
            OutlinedButton(
              onPressed: () => changeHub(h, [x], leave: true),
              child: const Text('Leave hub'),
            ),
          ],
          if (!past && eligible.isNotEmpty)
            FilledButton(
              onPressed: () => changeHub(h, eligible),
              child: const Text('Join hub'),
            )
          else if (!past && joined.isEmpty)
            Text(
              available <= 0
                  ? 'Hub full'
                  : 'List a compatible ${h['material']} lot of up to $available kg to join.',
            ),
        ],
      ),
    );
  }

  Future<void> changeHub(J h, List<J> choices, {bool leave = false}) async {
    var selected = choices.first;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          scrollable: true,
          title: Text('${leave ? 'Leave' : 'Join'} ${h['name']}?'),
          content: SizedBox(
            width: 420,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${h['material']} · ${h['location']} · ${localTime(h['scheduledAt'])}',
                ),
                if (choices.length > 1)
                  RadioGroup<int>(
                    groupValue: selected['id'],
                    onChanged: (id) => refresh(
                      () => selected = choices.firstWhere((x) => x['id'] == id),
                    ),
                    child: Column(
                      children: [
                        for (final x in choices)
                          RadioListTile<int>(
                            contentPadding: EdgeInsets.zero,
                            value: x['id'],
                            title: Text('Lot #${x['id']} · ${x['kg']} kg'),
                            subtitle: Text(
                              '${x['location']} · ₹${x['price']}/kg',
                            ),
                          ),
                      ],
                    ),
                  )
                else
                  Text('Lot #${selected['id']} · ${selected['kg']} kg'),
                if (!leave)
                  Text(
                    'Estimated handling share: ${handling(h, selected, joining: true)}. Split by weight; this can change as lots join or leave.',
                    style: const TextStyle(
                      color: forest,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                const SizedBox(height: 10),
                const Text(
                  'This updates the existing listing and clears active offers. No stock is duplicated.',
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
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(leave ? 'Confirm leave' : 'Confirm join'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && mounted && mine(selected)) {
      await update(leave ? 'leaveHub' : 'joinHub', {
        'id': selected['id'],
        if (!leave) 'hubId': h['id'],
      });
    }
  }
}
