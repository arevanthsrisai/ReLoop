part of 'main.dart';

const _modes = {
  'Buyer pickup': 'Buyer pickup',
  'Seller delivery': 'Supplier delivery',
  'ReLoop': 'ReLoop transport',
};
String _arrangement(J row) {
  final mode = row['deliveryMethod'];
  return [
    _modes[mode] ?? 'Transport by agreement',
    if (mode == 'ReLoop' && row['cost'] == null)
      (row['budget'] ?? 0) > 0
          ? '₹${row['budget']} budget'
          : 'Quotes requested',
    if ((row['volume'] ?? 0) > 0) '${row['volume']} L',
  ].join(' · ');
}

int _materialValue(J j) => ((j['parts'] as List?) ?? []).fold<int>(
  0,
  (sum, p) => sum + (p['kg'] as int) * ((p['price'] ?? 0) as int),
);
String _payerLabel(dynamic payer) => switch (payer) {
  'supplier' => 'Supplier',
  'requester' => 'Requester',
  'buyer' => 'Buyer',
  _ => 'None',
};

String _balance(J terms, int value) {
  final hired = terms['deliveryMethod'] == 'ReLoop';
  final fee = hired ? terms['cost'] ?? terms['budget'] ?? 0 : 0;
  final payer = terms['payer'] ?? 'buyer';
  final standalone = terms['standalone'] == true;
  final feeLine = hired
      ? '₹$fee freight · ${_payerLabel(payer)} pays'
      : 'No transport fee';
  if (standalone) {
    return '$feeLine\nStandalone transport · no material sale';
  }
  final sellerFee = payer == 'supplier' ? fee : 0;
  final buyerFee = payer == 'buyer' ? fee : 0;
  return [
    feeLine,
    'Supplier net ₹${value - sellerFee} · Buyer total ₹${value + buyerFee}',
  ].join('\n');
}

class _Terms {
  _Terms(J row, {this.allowRequester = false})
    : mode = _modes.containsKey(row['deliveryMethod'])
          ? row['deliveryMethod']
          : 'Buyer pickup',
      payer = const ['buyer', 'supplier', 'requester'].contains(row['payer'])
          ? row['payer'] as String
          : 'buyer',
      volume = row['volume'],
      cost = row['cost'] ?? row['budget'];
  final bool allowRequester;
  String mode, payer;
  int? volume, cost;
  bool get hired => mode == 'ReLoop';
  J payload({bool demand = false}) => {
    'deliveryMethod': mode,
    if ((volume ?? 0) > 0) 'volume': volume,
    if (demand) ...{
      if (hired && cost != null) 'budget': cost,
    } else ...{
      'payer': payer,
      'cost': hired ? cost ?? 0 : 0,
    },
  };
  Widget fields({
    bool demand = false,
    int? value,
    bool weighed = true,
    bool hiredOnly = false,
  }) => StatefulBuilder(
    builder: (context, refresh) {
      if (hiredOnly && mode != 'ReLoop') mode = 'ReLoop';
      final payers = <String, String>{
        'buyer': 'Buyer',
        'supplier': 'Supplier',
        if (allowRequester || payer == 'requester')
          'requester': 'Requester (me)',
      };
      final availableModes = hiredOnly
          ? const {'ReLoop': 'ReLoop transport'}
          : _modes;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: availableModes.containsKey(mode) ? mode : 'ReLoop',
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Delivery arrangement',
            ),
            items: [
              for (final e in availableModes.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) => refresh(() => mode = v!),
            validator: (_) => hired && !weighed
                ? 'ReLoop requires a load measured in kg'
                : null,
          ),
          const SizedBox(height: 8),
          Text(switch (mode) {
            'Buyer pickup' =>
              'Buyer collects using their own transport. No freight charge.',
            'Seller delivery' =>
              'Supplier arranges delivery. No freight charge.',
            _ => 'Transporters quote for this load. Everyone must approve the final fee before stock is reserved.',
          }),
          if (hired) ...[
            const SizedBox(height: 14),
            _integer(
              'Load volume (litres)',
              volume,
              (n) => volume = n,
              optional: demand,
            ),
            const SizedBox(height: 14),
            _integer(
              'Transport budget (₹, optional)',
              cost,
              (n) => refresh(() => cost = n),
              optional: true,
              minimum: 0,
            ),
            if (!demand) ...[
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                decoration: const InputDecoration(
                  labelText: 'Who pays transport?',
                ),
                initialValue: payers.containsKey(payer) ? payer : 'buyer',
                isExpanded: true,
                items: [
                  for (final e in payers.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => refresh(() => payer = v!),
              ),
            ],
          ],
          if (value != null) ...[
            const SizedBox(height: 10),
            Text(
              _balance(payload(), value),
              style: TextStyle(
                color: context.accent,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (hired)
              const Text('Estimates only. Changes require fresh approvals.'),
          ],
        ],
      );
    },
  );
}

Widget _integer(
  String label,
  int? initial,
  ValueChanged<int?> change, {
  int minimum = 1,
  bool optional = false,
}) => TextFormField(
  initialValue: initial?.toString(),
  keyboardType: TextInputType.number,
  decoration: InputDecoration(labelText: label),
  onChanged: (s) => change(int.tryParse(s.trim())),
  validator: (s) {
    if (optional && (s ?? '').trim().isEmpty) return null;
    return (int.tryParse(s?.trim() ?? '') ?? -1) < minimum
        ? 'Enter a whole number ≥ $minimum'
        : null;
  },
);

J _fleet(J u) => {
  for (final k in ['vehicle', 'vehicleCapacity', 'volume', 'radius', 'rate'])
    if (u[k] != null) k: u[k],
  'pricing': u['pricing'] ?? 'Negotiated',
  'available': u['available'] ?? true,
  'materials': List<String>.from(u['materials'] ?? []),
};
Widget _fleetFields(J fleet, {bool register = false}) => StatefulBuilder(
  builder: (context, rebuild) {
    final materials = fleet['materials'] as List<String>;
    Widget field(String k, String label) => Padding(
      padding: const EdgeInsets.only(top: 14),
      child: TextFormField(
        initialValue: fleet[k],
        decoration: InputDecoration(labelText: label),
        onChanged: (s) => fleet[k] = s.trim(),
        validator: (s) => (s ?? '').trim().isEmpty ? 'Required' : null,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Vehicle & service area',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const Text(
          'Carry materials without buying them. Your location is the centre of your service area.',
        ),
        if (register) field('phone', 'Contact phone'),
        field('vehicle', 'Vehicle type'),
        for (final e in {
          'vehicleCapacity': 'Maximum weight (kg)',
          'volume': 'Maximum volume (litres)',
          'radius': 'Service radius (km)',
        }.entries)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: _integer(e.value, fleet[e.key], (n) => fleet[e.key] = n),
          ),
        const SizedBox(height: 14),
        const Text('Supported materials'),
        FormField<bool>(
          validator: (_) =>
              materials.isEmpty ? 'Choose at least one material' : null,
          builder: (f) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                children: [
                  for (final m in kinds)
                    FilterChip(
                      label: Text(m),
                      selected: materials.contains(m),
                      onSelected: (yes) => rebuild(() {
                        if (yes) {
                          materials.add(m);
                        } else {
                          materials.remove(m);
                        }
                        f.didChange(materials.isNotEmpty);
                      }),
                    ),
                ],
              ),
              if (f.hasError)
                Text(
                  f.errorText!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          initialValue: fleet['pricing'],
          decoration: const InputDecoration(labelText: 'Pricing preference'),
          isExpanded: true,
          items: [
            for (final p in ['Per km', 'Fixed', 'Negotiated'])
              DropdownMenuItem(value: p, child: Text(p)),
          ],
          onChanged: (p) => rebuild(() {
            fleet['pricing'] = p;
            if (p == 'Negotiated') fleet['rate'] = 0;
          }),
        ),
        if (fleet['pricing'] != 'Negotiated')
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: _integer(
              fleet['pricing'] == 'Fixed' ? 'Trip fee (₹)' : 'Rate (₹/km)',
              fleet['rate'],
              (n) => fleet['rate'] = n,
            ),
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Available for jobs'),
          value: fleet['available'],
          onChanged: (v) => rebuild(() => fleet['available'] = v),
        ),
      ],
    );
  },
);
Widget _preference(J data) => DropdownButtonFormField<String>(
  isExpanded: true,
  initialValue: data['preferredTransport'] ?? 'Buyer pickup',
  decoration: const InputDecoration(labelText: 'Preferred transportation'),
  items: [
    for (final e in _modes.entries)
      DropdownMenuItem(value: e.key, child: Text(e.value)),
  ],
  onChanged: (v) => data['preferredTransport'] = v,
);

extension _FreightUI on _ExchangeState {
  List<J> get jobs => ((state['freight'] as List?) ?? []).cast<J>();
  Future<void> _revise(J j) async {
    final terms = _Terms(
      j,
      allowRequester: j['standalone'] == true || j['requesterId'] != null,
    );
    final form = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: const Text('Change transport terms'),
        content: Form(
          key: form,
          child: terms.fields(
            value: _materialValue(j),
            weighed: (j['unit'] ?? 'kg') == 'kg',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(c, true);
            },
            child: const Text('Send new terms'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await _jobAction(j, 'freightCounter', terms.payload());
    }
  }

  Future<void> _amountDialog(
    J row, {
    bool expense = false,
    int? initial,
  }) async {
    final form = GlobalKey<FormState>();
    int? amount = initial;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text(
          expense ? 'Record total expenses' : 'Quote for job #${row['id']}',
        ),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                expense ? 'Replaces this trip’s recorded expenses.' : 'Quote for all stops. A new selected price requires fresh approvals.',
              ),
              const SizedBox(height: 12),
              _integer(
                expense ? 'Trip expenses (₹)' : 'Total quote (₹)',
                amount,
                (n) => amount = n,
                minimum: expense ? 0 : 1,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(c, true);
            },
            child: Text(expense ? 'Save expenses' : 'Send quote'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (expense) {
      await update('recordExpense', {'orderId': row['id'], 'expense': amount});
    } else {
      await _jobAction(row, 'freightQuote', {'cost': amount});
    }
  }

  Future<void> _jobAction(J job, String action, [J extra = const {}]) => update(
    action,
    {'jobId': job['id'], 'revision': job['revision'], ...extra},
  );
  Future<void> requestTransportDialog({J? initialSupply}) async {
    final openSupplies = ((state['supplies'] as List?) ?? [])
        .cast<J>()
        .where(
          (s) =>
              (s['kg'] as int? ?? 0) > 0 &&
              (s['unit'] ?? 'kg') == 'kg' &&
              s['hubId'] == null &&
              s['closed'] != true,
        )
        .toList();
    var standalone = initialSupply == null;
    var mat = initialSupply != null
        ? categoryOf(initialSupply['material'])
        : 'Plastics';
    final destLoc = TextEditingController(text: '${user['location'] ?? ''}');
    final recipient = TextEditingController(text: '${user['name'] ?? ''}');
    J? destGeo = user['geo'] is J ? J.from(user['geo'] as J) : null;
    final pickups = <J>[
      {
        'name': TextEditingController(text: '${user['name'] ?? ''}'),
        'location': TextEditingController(
          text: '${initialSupply?['location'] ?? user['location'] ?? ''}',
        ),
        'kg': TextEditingController(
          text: initialSupply != null ? '${initialSupply['kg']}' : '',
        ),
        'geo': initialSupply?['geo'] is J
            ? J.from(initialSupply!['geo'] as J)
            : (user['geo'] is J ? J.from(user['geo'] as J) : null),
      },
    ];
    final selectedSupplies = <int, bool>{
      if (initialSupply != null) initialSupply['id'] as int: true,
    };
    final supplyKgs = <int, TextEditingController>{
      for (final s in openSupplies)
        s['id'] as int: TextEditingController(text: '${s['kg']}'),
    };
    final terms = _Terms({
      'deliveryMethod': 'ReLoop',
      'payer': initialSupply != null && mine(initialSupply)
          ? 'supplier'
          : initialSupply != null
          ? 'buyer'
          : 'requester',
    }, allowRequester: true);
    final form = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          scrollable: true,
          title: const Text('Request transportation'),
          content: SizedBox(
            width: 500,
            child: Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Arrange single or multiple pickups directly. Transporters submit quotes you can compare and negotiate.',
                  ),
                  if (openSupplies.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Standalone transport'),
                          selected: standalone,
                          onSelected: (_) => refresh(() {
                            standalone = true;
                            terms.payer = 'requester';
                          }),
                        ),
                        ChoiceChip(
                          label: const Text('From supply listings'),
                          selected: !standalone,
                          onSelected: (_) => refresh(() => standalone = false),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  if (standalone) ...[
                    dropdown(
                      kinds,
                      mat,
                      'Material',
                      (v) => refresh(() => mat = v),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Pickup stops (${pickups.length})',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: context.accent,
                      ),
                    ),
                    for (var i = 0; i < pickups.length; i++)
                      Card(
                        margin: const EdgeInsets.only(top: 8),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Pickup ${i + 1}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (pickups.length > 1)
                                    IconButton(
                                      tooltip: 'Remove pickup',
                                      icon: const Icon(Icons.close, size: 18),
                                      onPressed: () =>
                                          refresh(() => pickups.removeAt(i)),
                                    ),
                                ],
                              ),
                              TextFormField(
                                controller:
                                    pickups[i]['name'] as TextEditingController,
                                decoration: const InputDecoration(
                                  labelText: 'Pickup contact / label',
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextFormField(
                                controller:
                                    pickups[i]['location']
                                        as TextEditingController,
                                decoration: const InputDecoration(
                                  labelText: 'Pickup city / locality',
                                ),
                                validator: (s) => (s ?? '').trim().isEmpty
                                    ? 'Required'
                                    : null,
                              ),
                              const SizedBox(height: 8),
                              TextFormField(
                                controller:
                                    pickups[i]['kg'] as TextEditingController,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Weight (kg)',
                                ),
                                validator: (s) =>
                                    (int.tryParse(s?.trim() ?? '') ?? 0) <= 0
                                    ? 'Enter a positive whole number'
                                    : null,
                              ),
                              TextButton.icon(
                                icon: const Icon(Icons.place_outlined),
                                label: Text(
                                  pickups[i]['geo'] != null
                                      ? 'Pinned (${formatGeoLabel(pickups[i]['geo'] as J)})'
                                      : 'Pin pickup on map (optional)',
                                ),
                                onPressed: () async {
                                  final locCtrl =
                                      pickups[i]['location']
                                          as TextEditingController;
                                  final picked = await pickLocationDialog(
                                    initialGeo: pickups[i]['geo'] as J?,
                                    initialCity: locCtrl.text,
                                  );
                                  if (picked != null && ctx.mounted) {
                                    refresh(() {
                                      pickups[i]['geo'] = picked['geo'] as J;
                                      locCtrl.text = picked['label'] as String;
                                    });
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => refresh(
                          () => pickups.add({
                            'name': TextEditingController(
                              text: '${user['name'] ?? ''}',
                            ),
                            'location': TextEditingController(
                              text: '${user['location'] ?? ''}',
                            ),
                            'kg': TextEditingController(),
                            'geo': null,
                          }),
                        ),
                        icon: const Icon(Icons.add),
                        label: const Text('Add pickup stop'),
                      ),
                    ),
                  ] else ...[
                    Text(
                      'Select supply listings (compatible material)',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: context.accent,
                      ),
                    ),
                    for (final s in openSupplies)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: selectedSupplies[s['id'] as int] ?? false,
                        onChanged: (v) => refresh(
                          () => selectedSupplies[s['id'] as int] = v ?? false,
                        ),
                        title: Text(
                          '${s['listingTitle'] ?? s['material']} · ${s['name']}',
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${s['location']} · ${s['kg']} kg available · ₹${s['price']}/kg',
                            ),
                            if (selectedSupplies[s['id'] as int] == true)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: TextFormField(
                                  controller: supplyKgs[s['id'] as int],
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'Pickup quantity (kg)',
                                  ),
                                  validator: (val) {
                                    if (selectedSupplies[s['id'] as int] !=
                                        true) {
                                      return null;
                                    }
                                    final n = int.tryParse(val ?? '') ?? 0;
                                    if (n <= 0 || n > (s['kg'] as int)) {
                                      return 'Enter 1–${s['kg']} kg';
                                    }
                                    return null;
                                  },
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: recipient,
                    decoration: const InputDecoration(
                      labelText: 'Delivery recipient / contact',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: destLoc,
                    decoration: const InputDecoration(
                      labelText: 'Delivery city / locality',
                    ),
                    validator: (s) =>
                        (s ?? '').trim().isEmpty ? 'Required' : null,
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.place_outlined),
                    label: Text(
                      destGeo != null
                          ? 'Destination pinned (${formatGeoLabel(destGeo!)})'
                          : 'Pin destination on map (optional)',
                    ),
                    onPressed: () async {
                      final picked = await pickLocationDialog(
                        initialGeo: destGeo,
                        initialCity: destLoc.text,
                      );
                      if (picked != null && ctx.mounted) {
                        refresh(() {
                          destGeo = picked['geo'] as J;
                          destLoc.text = picked['label'] as String;
                        });
                      }
                    },
                  ),
                  terms.fields(hiredOnly: standalone),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (!standalone &&
                    !selectedSupplies.values.any((v) => v == true)) {
                  note('Select at least one supply listing');
                  return;
                }
                if (form.currentState!.validate()) Navigator.pop(ctx, true);
              },
              child: const Text('Request transport'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    if (standalone) {
      await update('requestTransport', {
        'standalone': true,
        'material': mat,
        'location': destLoc.text.trim(),
        if (recipient.text.trim().isNotEmpty)
          'recipientName': recipient.text.trim(),
        'geo': ?destGeo,
        'pickups': [
          for (final p in pickups)
            {
              'name': (p['name'] as TextEditingController).text.trim(),
              'location': (p['location'] as TextEditingController).text.trim(),
              'kg': int.parse((p['kg'] as TextEditingController).text.trim()),
              'geo': ?p['geo'],
            },
        ],
        ...terms.payload(),
      });
    } else {
      await update('requestTransport', {
        'location': destLoc.text.trim(),
        if (recipient.text.trim().isNotEmpty)
          'recipientName': recipient.text.trim(),
        'geo': ?destGeo,
        'parts': [
          for (final s in openSupplies)
            if (selectedSupplies[s['id'] as int] == true)
              {
                'id': s['id'],
                'kg': int.parse(supplyKgs[s['id'] as int]!.text.trim()),
              },
        ],
        ...terms.payload(),
      });
    }
  }

  List<Widget> freightPanel() {
    final open = jobs.where((j) => j['status'] == 'Open').toList();
    final closed = jobs.where((j) => j['status'] != 'Open').toList();
    return [
      if (open.isNotEmpty) ...[
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text(
              'Transport agreements · ${open.length} pending',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            demoTip(
              'Transportation Negotiation',
              'Compare transporter quotes, select a carrier, or counter delivery terms and payer responsibility. All participants must approve before stock is reserved.',
            ),
            if (!isTransporter)
              TextButton.icon(
                onPressed: () => requestTransportDialog(),
                icon: const Icon(Icons.local_shipping_outlined, size: 18),
                label: const Text('New transport request'),
              ),
          ],
        ),
        ...paged<J>('freight', open, jobCard),
      ],
      if (closed.isNotEmpty)
        ExpansionTile(
          title: Text('Transport history (${closed.length})'),
          children: [for (final j in closed) jobCard(j)],
        ),
    ];
  }

  Widget jobCard(J j) {
    final parts = (j['parts'] as List).cast<J>();
    final uid = user['id'];
    final driver = isTransporter;
    final hired = j['deliveryMethod'] == 'ReLoop';
    final selected = j['carrier'] == uid;
    final open = j['status'] == 'Open';
    final approved = j['approved'] as List;
    final quotes = (j['quotes'] as List).cast<J>();
    final quote = quotes.where((q) => q['carrier'] == uid).firstOrNull;
    final ready = !hired || j['carrier'] != null;
    final count = {
      j['buyerId'],
      if (j['requesterId'] is int) j['requesterId'],
      for (final p in parts) p['owner'],
      if (hired) j['carrier'],
    }.length;
    final km = j['km'] ?? 0;
    final unit = j['unit'] ?? 'kg';
    final fee = j['cost'] ?? 0;
    final standalone = j['standalone'] == true;
    final stops = [
      for (final p in [...parts, j])
        if (p['geo'] is J) {...p['geo'] as J, 'label': p['location'] ?? 'Stop'},
    ];
    final estimate = switch (user['pricing']) {
      'Per km' when km > 0 => ((user['rate'] ?? 0) * km as num).ceil(),
      'Fixed' => user['rate'],
      _ => null,
    };
    final nextFreightLabel = !open
        ? '${j['status']}'
        : !ready
        ? (driver
              ? (quote == null
                    ? 'Action needed: Submit quote'
                    : 'Waiting for quote selection')
              : (quotes.isEmpty
                    ? 'Waiting for transporter quotes'
                    : 'Action needed: Select a quote'))
        : ((!driver || selected) && !approved.contains(uid))
        ? 'Action needed: Your approval'
        : 'Waiting for ${count - approved.length} more approval(s)';
    final needsMe =
        open &&
        ((!ready && driver && quote == null) ||
            (!ready && !driver && quotes.isNotEmpty) ||
            (ready && (!driver || selected) && !approved.contains(uid)));
    return tile(
      "#${j['id']} · ${j['material']} · ${j['kg']} $unit${hired ? ' · ${j['volume']} L' : ''}",
      [
        '${standalone ? 'Standalone transport · ' : ''}${_modes[j['deliveryMethod']]} · ${open ? (ready ? 'Approval pending' : 'Transport cost pending') : j['status']}',
        for (final (i, p) in parts.indexed)
          '${i + 1}. ${p['name']} · ${p['location']} · ${p['kg']} $unit${driver || standalone ? '' : ' × ₹${p['price']}'}',
        'Deliver to ${j['location']}',
        if (j['pickupKm'] != null)
          '${(j['pickupKm'] as num).toStringAsFixed(1)} km to pickup',
        if (km > 0)
          '$km km · ${j['distanceSource'] ?? 'Estimated route'}'
        else
          'Distance unavailable',
        if (!driver) ...[
          if (!standalone) 'Material total ₹${_materialValue(j)}',
          _balance(j, _materialValue(j)),
        ],
        if (hired && !ready)
          fee > 0 ? 'Proposed budget ₹$fee' : 'Awaiting quotes · no budget set',
        if (driver)
          'Estimated gross ₹${quote?['cost'] ?? estimate ?? fee} · ${_payerLabel(j['payer'])} pays',
        if (open && ready)
          '${approved.length}/$count approved${approved.contains(uid) ? ' · You approved' : ''}',
        if (open && !ready && driver && quote != null)
          'Awaiting quote selection',
        if (open && j['expiresAt'] != null)
          'Expires ${localTime(j['expiresAt'])}',
        if (j['orderId'] != null) 'Order #${j['orderId']}',
      ].join('\n'),
      icon: ready ? Icons.local_shipping_outlined : Icons.schedule,
      badges: [
        statusPill(
          context,
          nextFreightLabel,
          icon: needsMe ? Icons.notifications_active_outlined : Icons.schedule,
          accent: needsMe,
          caution: j['status'] == 'Declined',
        ),
      ],
      button: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            children: [
              if (stops.length == parts.length + 1)
                TextButton.icon(
                  onPressed: () => showRouteMapDialog(
                    title: 'Route #${j['id']}',
                    stops: stops,
                  ),
                  icon: const Icon(Icons.route_outlined),
                  label: const Text('Road route'),
                ),
              for (final (i, p) in [...parts, j].indexed)
                TextButton(
                  onPressed: () => showDirectionsMenu(p['geo'], p['location']),
                  child: Text(
                    i == parts.length ? 'Destination' : 'Pickup ${i + 1}',
                  ),
                ),
            ],
          ),
          if (hired && quotes.isNotEmpty) ...[
            if (!driver)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 2),
                child: Text(
                  'Quotations (${quotes.length})',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            for (final q in quotes)
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${q['name']} · ₹${q['cost']}${q['vehicle'] == null ? '' : ' · ${q['vehicle']}'}${q['pickupKm'] == null ? '' : ' · ${q['pickupKm']} km away'}',
                  ),
                  if (j['carrier'] == q['carrier'])
                    const Text('✓ Selected')
                  else if (!driver && open)
                    OutlinedButton(
                      onPressed: () => _jobAction(j, 'freightSelect', {
                        'carrier': q['carrier'],
                      }),
                      child: const Text('Select quote'),
                    ),
                ],
              ),
          ],
          if (open)
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (driver && hired)
                  OutlinedButton(
                    onPressed: () => _amountDialog(
                      j,
                      initial:
                          quote?['cost'] ?? estimate ?? (fee > 0 ? fee : null),
                    ),
                    child: Text(quote == null ? 'Make quote' : 'Revise quote'),
                  ),
                if (!driver)
                  OutlinedButton(
                    onPressed: () => _revise(j),
                    child: const Text('Counter terms'),
                  ),
                if (ready && (!driver || selected) && !approved.contains(uid))
                  FilledButton(
                    onPressed: () => _jobAction(j, 'freightApprove'),
                    child: Text(hired ? 'Approve ₹$fee' : 'Approve handover'),
                  ),
                if (!driver || selected)
                  TextButton(
                    onPressed: () => _jobAction(j, 'freightReject'),
                    child: const Text('Decline'),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget freightBoard() {
    final open = jobs.where((j) => j['status'] == 'Open').toList();
    return page(
      'Opportunities',
      'Quote for the entire route. You carry the load; ownership stays with the material parties.',
      [
        demoWalkthroughBanner(),
        if (user['available'] == false)
          const Text('Unavailable · change availability in Profile.'),
        if (open.isEmpty)
          tile(
            'No compatible requests',
            'Check your vehicle, radius and materials in Profile.',
          ),
        ...paged<J>('carrierJobs', open, jobCard),
      ],
    );
  }

  Widget driverTrips() {
    final trips = (state['orders'] as List)
        .cast<J>()
        .where((o) => o['carrier'] == user['id'])
        .toList();
    return page(
      'Trips',
      'Scan each pickup QR and then the buyer’s delivery QR.',
      [
        for (final j in jobs)
          if (j['status'] == 'Open' && j['carrier'] == user['id']) jobCard(j),
        if (trips.isEmpty) const Text('No confirmed trips yet.'),
        ...orderList('driverTrips', trips),
      ],
    );
  }

  Widget driverEarnings() {
    final done = (state['orders'] as List)
        .cast<J>()
        .where((o) => o['carrier'] == user['id'] && o['status'] == 'Delivered')
        .toList();
    num sum(String key) => done.fold<num>(0, (v, o) => v + (o[key] ?? 0));
    final gross = sum('cost'), expenses = sum('expense');
    return page(
      'Earnings',
      'Agreed amounts only. ReLoop does not process payments.',
      [
        tile(
          'Net ₹${gross - expenses}',
          '${done.length} completed · ${sum('km').toStringAsFixed(1)} km estimated\nRevenue ₹$gross · Recorded expenses ₹$expenses',
          icon: Icons.account_balance_wallet_outlined,
        ),
        for (final o in done.reversed)
          tile(
            '#${o['id']} · ${o['material']} → ${o['location']}',
            '₹${o['cost']} revenue · ₹${o['expense'] ?? 0} expenses · ₹${o['cost'] - (o['expense'] ?? 0)} net',
            button: o['deliveryMethod'] == 'ReLoop'
                ? OutlinedButton(
                    onPressed: () =>
                        _amountDialog(o, expense: true, initial: o['expense']),
                    child: const Text('Record expenses'),
                  )
                : null,
          ),
      ],
    );
  }
}
