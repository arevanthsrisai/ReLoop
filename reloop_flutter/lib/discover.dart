part of 'main.dart';

extension _Discover on _ExchangeState {
  bool get publicMarket =>
      !simulation &&
      !judging &&
      state['practiceGroup'] != true &&
      state['locked'] != true;
  Future<void> fetchExamples() async {
    if (!publicMarket || loadingExamples) return;
    if (mounted) refreshExamples(true);
    final session = token;

    try {
      final data = await send('snapshot', {
        'cityDemo': true,
        'live': false,
        'demo': false,
      });
      if (mounted &&
          token == session &&
          data['cityDemo'] == true &&
          !simulation) {
        examples = data;
      }
    } catch (_) {
      /* Real marketplace stays usable when the preview is unavailable. */
    } finally {
      if (mounted && session == token) refreshExamples();
    }
  }

  List<J> items(J source, String key) =>
      (source[key] as List? ?? const []).cast<J>();
  List<J> varied(Iterable<J> rows, String key) {
    final seen = <String>{};
    final first = <J>[], rest = <J>[];
    for (final row in [
      ...rows.where((r) => r['catalog'] != null),
      ...rows.where((r) => r['catalog'] == null),
    ]) {
      final subject = key == 'trips' ? row['name'] : row['material'];
      (seen.add('$subject') ? first : rest).add(row);
    }
    return [...first, ...rest];
  }

  String organisation(J row) {
    final name = (row['name'] as String? ?? 'Local seller').replaceFirst(
      'DEMO • ',
      '',
    );
    final role =
        row['sellerRole'] ??
        switch (name) {
          'Deccan Rebuild Works' => 'Manufacturer',
          'Musi Materials Co-op' => 'Recycler',
          _ => null,
        };
    return role == null ? name : '$name · $role';
  }

  Widget quickActions() => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          onPressed: () => create('supply', photo: true),
          icon: const Icon(Icons.photo_camera_outlined),
          label: const Text('Identify item'),
        ),
        OutlinedButton.icon(
          onPressed: () => create('supply', purpose: 'Donate'),
          icon: const Icon(Icons.volunteer_activism_outlined),
          label: const Text('Donate'),
        ),
        OutlinedButton.icon(
          onPressed: () => create('supply', purpose: 'Collect'),
          icon: const Icon(Icons.local_shipping_outlined),
          label: const Text('Request pickup'),
        ),
        if (buyer)
          OutlinedButton.icon(
            onPressed: () => create('demand'),
            icon: const Icon(Icons.shopping_bag_outlined),
            label: const Text('Buy material'),
          ),
        TextButton(
          onPressed: () => shell.currentState?.select(1),
          child: const Text('Find buyers'),
        ),
      ],
    ),
  );
  Widget activity() {
    if (loadingExamples) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 14),
        child: Text('Loading Hyderabad examples…'),
      );
    }
    if (examples.isEmpty) {
      return TextButton.icon(
        icon: const Icon(Icons.refresh),
        onPressed: fetchExamples,
        label: const Text('Load Hyderabad examples'),
      );
    }
    final recovered = examples['impact']?['recoveredKg'] ?? 0;
    final active = items(
      examples,
      'orders',
    ).where((o) => ['Accepted', 'Collected'].contains(o['status'])).length;
    return Container(
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: forest,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Hyderabad · Demo marketplace',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 18,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            '${items(examples, 'supplies').length} listings   ·   ${items(examples, 'demands').length} requests   ·   ${items(examples, 'trips').length} routes',
            style: const TextStyle(color: mint),
          ),
          Text(
            '$active orders in progress   ·   $recovered kg recovered',
            style: const TextStyle(color: mint),
          ),
          const SizedBox(height: 8),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 4,
            children: [
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: mint,
                  foregroundColor: forest,
                ),
                onPressed: toggleCity,
                child: const Text('Try demo'),
              ),
              const Text(
                'Examples only. Your public posts stay separate.',
                style: TextStyle(color: Colors.white, fontSize: 13),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget exampleCard(String key, J row) {
    final trip = key == 'trips', supply = key == 'supplies';
    final title = trip
        ? '${row['capacity']} kg available · ₹${row['cost']}'
        : supply
        ? "${row['listingTitle'] ?? row['material']} · ${row['kg']} kg"
        : "${categoryOf(row['material'])} wanted · ${row['kg']} kg";
    final text = trip
        ? "${row['origin'] ?? 'Pickup'} → ${row['location']}"
        : "${row['location']} · ₹${row['price']}/kg";
    return tile(
      title,
      '${organisation(row)}\n${key == 'demands' ? '${_arrangement(row)}\n' : ''}$text${trip ? '' : ' · ${categoryOf(row['material'])}'}',
      image: row['image'],
      icon: trip ? Icons.local_shipping_outlined : Icons.factory_outlined,
      button: TextButton(
        onPressed: () => openExample(key, row),
        child: Text(
          supply
              ? 'View in demo'
              : trip
              ? 'Explore route in demo'
              : 'Match in demo',
        ),
      ),
    );
  }

  Future<void> openExample(String key, J row) async {
    await toggleCity();
    if (!mounted || !cityDemo) return;
    final current = items(
      state,
      key,
    ).where((v) => v['id'] == row['id']).firstOrNull;
    if (current == null) {
      note('This example changed. Choose another listing.');
      return;
    }
    if (key == 'demands') {
      await match(current);
      return;
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(organisation(current)),
        content: Text(
          key == 'trips'
              ? "${current['origin'] ?? 'Pickup'} → ${current['location']}\n${current['capacity']} kg available · ₹${current['cost']}\nChoose a buyer request under Demand to compare eligible routes."
              : "${current['listingTitle'] ?? current['material']} · ${current['kg']} kg\n${current['location']} · ₹${current['price']}/kg\n${current['description'] ?? ''}",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              shell.currentState?.select(1);
            },
            child: const Text('View demand'),
          ),
        ],
      ),
    );
  }

  List<Widget> exampleHistory(bool impact) {
    if (!publicMarket || examples.isEmpty) return [];
    final rows = items(
      examples,
      'orders',
    ).where((o) => impact ? o['method'] != null : o['status'] != 'Delivered');
    return [
      activity(),
      for (final o in rows.take(3))
        tile(
          "Demo · ${o['material']} · ${o['kg']} kg",
          "${o['method'] ?? o['status']} · ${o['trip'] ?? o['location']}",
          button: TextButton(
            onPressed: toggleCity,
            child: const Text('Open demo'),
          ),
        ),
    ];
  }

  Future<void> requestDonation(J lot) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Request this donation?'),
        content: Text(
          "${lot['kg']} kg of ${lot['material']} in ${lot['location']}. The material is free. You arrange pickup if the owner accepts. No transport is booked.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Send request'),
          ),
        ],
      ),
    );
    if (confirm == true && mounted) {
      await update('bid', {
        'supplyId': lot['id'],
        'kg': lot['kg'],
        'price': 0,
        'cost': 0,
      });
    }
  }

  Future<void> pickupClaim(J lot) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Collect this listing?'),
        content: Text(
          "${lot['kg']} kg of ${lot['material']} in ${lot['location']}. You agree to collect at no charge and confirm receipt in Orders.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Accept pickup'),
          ),
        ],
      ),
    );
    if (yes == true) {
      await update('claimPickup', {'id': lot['id']});
      if (mounted && state.isNotEmpty) shell.currentState?.select(3);
    }
  }

  void showBuyers(String material) {
    final matches = items(state, 'demands').where(
      (x) =>
          categoryOf(x['material']) == categoryOf(material) &&
          (simulation || !mine(x)),
    );
    final simulated = publicMarket
        ? items(
            examples,
            'demands',
          ).where((x) => categoryOf(x['material']) == categoryOf(material))
        : <J>[];
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text('Who wants $material?'),
        content: SizedBox(
          width: 400,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (matches.isEmpty && simulated.isEmpty)
                const Text(
                  'No requests for this material yet. Post your item to reach buyers.',
                ),
              for (final d in [...matches, ...simulated])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${simulated.contains(d) ? 'Demo · ' : ''}${organisation(d)}',
                  ),
                  subtitle: Text(
                    "${d['location']} · ${d['kg']} kg · up to ₹${d['price']}/kg\n${_arrangement(d)} · ${d['description'] ?? ''}",
                  ),
                ),
              const Text(
                'Confirm the material and quantity before publishing. A request is not a confirmed sale.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Back to listing'),
          ),
        ],
      ),
    );
  }

  String reuseTip(String material) => switch (material) {
    'Reusable' || 'Wood' => 'Try repairing loose joints or offering usable pieces to a workshop. Donate clean, sturdy items.',
    'Cardboard' || 'Paper' => 'Keep it dry. Offer intact boxes for packing or save clean sheets for drawing.',
    'Textiles' => 'Mend usable clothes before donating. Separate worn fabric for cleaning cloths.',
    'Glass' => 'Offer intact, clean jars for storage. Keep broken glass separate and clearly marked.',
    'Metal' || 'Steel' || 'Aluminium' =>
      'Offer safe, intact parts for repair. Keep sharp scraps separate.',
    _ => 'Check labels and contamination first. Never use chemical containers for food. Ask a recycler about uncertain materials.',
  };

  static const _areaCoords = <String, (double, double)>{
    'kukatpally': (17.4849, 78.4138),
    'jeedimetla': (17.5150, 78.4580),
    'balanagar': (17.4694, 78.4480),
    'miyapur': (17.4968, 78.3614),
    'uppal': (17.4018, 78.5602),
    'nacharam': (17.4328, 78.5522),
    'gachibowli': (17.4401, 78.3489),
    'lb nagar': (17.3457, 78.5522),
    'secunderabad': (17.4399, 78.4983),
    'kondapur': (17.4622, 78.3568),
    'begumpet': (17.4447, 78.4664),
    'kompally': (17.5356, 78.4856),
    'malkajgiri': (17.4508, 78.5260),
    'tarnaka': (17.4281, 78.5326),
    'moosapet': (17.4682, 78.4265),
    'hyderabad': (17.3850, 78.4867),
    'amaravati': (16.5131, 80.5165),
  };

  double? distanceKm(String? a, String? b) {
    final sa = (a ?? '').trim().toLowerCase();
    final sb = (b ?? '').trim().toLowerCase();
    if (sa.isEmpty || sb.isEmpty) return null;
    if (sa == sb) return 1.0;
    (double, double)? lookup(String s) {
      for (final e in _areaCoords.entries) {
        if (s.contains(e.key)) return e.value;
      }
      return null;
    }

    final ca = lookup(sa), cb = lookup(sb);
    if (ca == null || cb == null) return null;
    const r = 6371.0;
    final dLat = (cb.$1 - ca.$1) * math.pi / 180;
    final dLon = (cb.$2 - ca.$2) * math.pi / 180;
    final h =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(ca.$1 * math.pi / 180) *
            math.cos(cb.$1 * math.pi / 180) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    final km = 2 * r * math.asin(math.sqrt(h));
    return double.parse((km < 1.0 ? 1.0 : km).toStringAsFixed(1));
  }
}
