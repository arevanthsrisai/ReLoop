part of 'main.dart';

String estimate(List supplies, String material, int? kg) {
  final prices = [
    for (final lot in supplies)
      if (categoryOf(lot['material']) == categoryOf(material) &&
          lot['kg'] > 0 &&
          lot['price'] > 0)
        lot['price'] as int,
  ]..sort();
  if (prices.isEmpty) return 'No active $material asking prices yet.';
  final average = prices.reduce((a, b) => a + b) / prices.length;
  return '$material · ₹${average.toStringAsFixed(2)}/kg average ask across ${prices.length} active ${prices.length == 1 ? 'lot' : 'lots'}${kg != null && kg > 0 ? '\nEstimated value: ₹${(average * kg).round()} for $kg kg before transport' : ''}';
}

extension _Workflows on _ExchangeState {
  List get offers => state['offers'] ?? [];
  List get history => state['history'] ?? [];
  bool mine(J v) => user['id'] != null && v['owner'] == user['id'];
  Future<void> transact(String action, J v, {String? kind}) async {
    final profile = action == 'profile',
        bid = action == 'bid',
        edit = action == 'edit',
        counter = action == 'counter';
    final labels = <String, String>{
      'profile': 'Save profile',
      'bid': 'Send offer',
      'counter': 'Send counteroffer',
      'edit': 'Save listing',
      'close': 'Close post',
      'agree': 'Confirm order',
      'replay': 'Repeat PET demo',
      'renew': 'Renew listing',
    };
    final values = <String, String>{
      if (profile) ...{'name': user['name'], 'location': user['location']},
      if (bid || edit) 'kg': '${v['kg']}',
      if (bid || edit || counter) 'price': '${v['price']}',
      if (bid) 'cost': '',
    };
    final fields = {
      'name': 'Name or organisation',
      'location': 'City',
      'kg': 'Quantity (kg)',
      'price': 'Price (₹/kg)',
      'cost': 'Estimated pickup cost (₹)',
    };
    final form = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          scrollable: true,
          title: Text(switch (action) {
            'profile' => 'Edit profile',
            'bid' => 'Make offer',
            'counter' => 'Counteroffer',
            'edit' => 'Edit listing',
            _ => labels[action]!,
          }),
          content: SizedBox(
            width: 400,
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
                      '${v['material']} · ${v['kg']} kg at ₹${v['price']}/kg',
                    ),
                  if (counter || action == 'agree')
                    Text(
                      '${v['kg']} kg ${v['material'] ?? v['title']} at ₹${v['price']}/kg · ₹${v['price'] * v['kg']} for material\nBuyer pickup · ₹${v['cost'] ?? '—'} estimated transport',
                    ),
                  if (action == 'agree')
                    const Text(
                      'This books the order and reserves the material.',
                    ),
                  if (bid)
                    const Text(
                      'You arrange pickup. Enter the total estimated cost for the trip.',
                    ),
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
                          final n = int.tryParse(val ?? '') ?? 0;
                          if (n <= 0) return 'Enter a positive whole number';
                          if ((bid || edit) && key == 'kg' && n > v['kg']) {
                            return 'Only ${v['kg']} kg available';
                          }
                          return null;
                        },
                      ),
                    ),
                  if (bid || edit || counter)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Text(
                        'Material total: ₹${(int.tryParse(values['kg'] ?? '${v['kg']}') ?? 0) * (int.tryParse(values['price']!) ?? 0)}',
                        style: const TextStyle(
                          color: forest,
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
                  : counter || action == 'agree'
                  ? 'offerId'
                  : 'id'):
              v['id'],
        for (final entry in values.entries)
          entry.key: profile ? entry.value.trim() : int.parse(entry.value),
      });
      if (action == 'replay') resetFilters();
      note(switch (action) {
        'agree' => 'Order booked. See Orders for pickup.',
        'replay' => 'PET demo ready. Match suppliers in Demand.',
        'profile' => 'Profile saved',
        'bid' => 'Offer sent',
        'counter' => 'Counteroffer sent',
        'close' => 'Post closed',
        'edit' => 'Listing saved',
        _ => 'Listing renewed',
      });
    });
  }

  Widget offerTile(J o) {
    final seller = o['seller'] == user['id'],
        pending = o['status'] == 'Pending';
    final canAgree =
        seller && (pending || o['status'] == 'Shortlisted') ||
        mine(o) && o['status'] == 'Countered';
    return tile(
      "${o['title'] ?? o['material']} · ₹${o['price']}/kg",
      [
        if (seller)
          'From ${o['buyer'] ?? o['name'] ?? 'buyer'}'
        else
          'Sent by you',
        "${o['kg']} kg · ${o['status']}",
        if (o['cost'] != null) 'Buyer pickup · ₹${o['cost']} estimate',
      ].join('\n'),
      icon: Icons.handshake_outlined,
      button: canAgree
          ? Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  onPressed: () => transact('agree', o),
                  child: const Text('Accept offer'),
                ),
                if (!seller || !pending)
                  TextButton(
                    onPressed: () => update('decideOffer', {
                      'offerId': o['id'],
                      'shortlist': false,
                    }),
                    child: const Text('Decline'),
                  ),
                if (seller && pending) ...[
                  if (o['price'] != 0)
                    OutlinedButton(
                      onPressed: () => transact('counter', o),
                      child: const Text('Counter'),
                    ),
                  for (final yes in [true, false])
                    TextButton(
                      onPressed: () => update('decideOffer', {
                        'offerId': o['id'],
                        'shortlist': yes,
                      }),
                      child: Text(yes ? 'Shortlist' : 'Decline'),
                    ),
                ],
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
        "${h['originalKg'] ?? h['kg']} kg listed · ${h['closed'] == true ? 'Closed' : '${h['kg']} kg available'}",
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
              style: const TextStyle(
                color: forest,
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
                backgroundColor: const Color(0xffe5f1e1),
                color: forest,
                borderRadius: BorderRadius.circular(5),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
