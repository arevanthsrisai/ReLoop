part of 'main.dart';

extension _Collector on _ExchangeState {
  Future<void> loadCollectorOpportunities() async {
    if (!mounted || state.isEmpty || !isCollector || loadingOpportunities) {
      return;
    }
    final session = token;
    final epoch = searchEpoch;
    updateState(() {
      loadingOpportunities = true;
      collectorError = false;
    });
    try {
      final res = await send('collectorOpportunities', {});
      if (mounted) {
        updateState(() {
          if (session == token && epoch == searchEpoch) collectorData = res;
          loadingOpportunities = false;
        });
      }
    } catch (_) {
      if (mounted) {
        updateState(() {
          loadingOpportunities = false;
          collectorError = session == token && epoch == searchEpoch;
        });
      }
    }
  }

  Future<void> inspectAndAcceptOpportunity(J opp) async {
    final suppliers = (opp['suppliers'] as List).cast<J>();
    final selected = <int, bool>{
      for (final s in suppliers) s['supplyId'] as int: true,
    };
    final qtyValues = <int, String>{
      for (final s in suppliers) s['supplyId'] as int: '${s['takeKg']}',
    };
    var model = 'aggregation';
    final reloopTerms = _Terms({
      'deliveryMethod': 'ReLoop',
      'payer': 'requester',
    }, allowRequester: true);
    var feeText = opp['transportationFee'] != null
        ? '${opp['transportationFee']}'
        : '';
    var expText = opp['estimatedExpenses'] != null
        ? '${opp['estimatedExpenses']}'
        : '';
    final form = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          var combinedKg = 0;
          var supplierPay = 0;
          for (final s in suppliers) {
            final sid = s['supplyId'] as int;
            if (selected[sid] != true) continue;
            final q = int.tryParse(qtyValues[sid] ?? '') ?? 0;
            combinedKg += q;
            supplierPay += q * (s['unitPrice'] as int);
          }
          final reqKg = opp['requiredKg'] as int;
          final pct = reqKg == 0
              ? 0
              : (100 * combinedKg / reqKg).round().clamp(0, 100);
          final indPay = combinedKg * (opp['offeredPrice'] as int);
          final estExp = int.tryParse(expText.trim());
          final transFee = int.tryParse(feeText.trim());
          final int? net = model == 'aggregation'
              ? (estExp != null ? indPay - supplierPay - estExp : null)
              : (transFee != null && estExp != null ? transFee - estExp : null);

          return AlertDialog(
            scrollable: true,
            title: Text('${opp['buyerName']} · ${opp['material']}'),
            content: SizedBox(
              width: 520,
              child: Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${opp['location']} · Requires $reqKg kg at ₹${opp['offeredPrice']}/kg',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    if (opp['isRecurringPartner'] == true)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          'Recurring industry partner (${opp['priorDeliveries']} completed deliveries)',
                          style: TextStyle(
                            color: context.accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    Text(
                      'Operating model',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: context.accent,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Aggregation (Buy & sell)'),
                          selected: model == 'aggregation',
                          onSelected: (_) =>
                              refresh(() => model = 'aggregation'),
                        ),
                        ChoiceChip(
                          label: const Text('Transportation (Fee only)'),
                          selected: model == 'transportation',
                          onSelected: (_) =>
                              refresh(() => model = 'transportation'),
                        ),
                        ChoiceChip(
                          label: const Text('Hire ReLoop transporter'),
                          selected: model == 'reloop',
                          onSelected: (_) => refresh(() => model = 'reloop'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Adjust supplier cluster & pickup order',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: context.accent,
                      ),
                    ),
                    for (var idx = 0; idx < suppliers.length; idx++)
                      Builder(
                        builder: (context) {
                          final s = suppliers[idx];
                          return CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: selected[s['supplyId'] as int] ?? false,
                            onChanged: (v) => refresh(
                              () => selected[s['supplyId'] as int] = v ?? false,
                            ),
                            title: Text(
                              'Stop ${idx + 1}: ${s['name']} · ${s['location']}',
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${s['availableKg']} kg available at ₹${s['unitPrice']}/kg · ${s['distanceKm'] != null ? '${s['distanceKm']} km' : 'Distance unknown'}',
                                ),
                                if (suppliers.length > 1)
                                  Row(
                                    children: [
                                      if (idx > 0)
                                        TextButton(
                                          onPressed: () => refresh(() {
                                            final item = suppliers.removeAt(
                                              idx,
                                            );
                                            suppliers.insert(idx - 1, item);
                                          }),
                                          child: const Text('Move up'),
                                        ),
                                      if (idx < suppliers.length - 1)
                                        TextButton(
                                          onPressed: () => refresh(() {
                                            final item = suppliers.removeAt(
                                              idx,
                                            );
                                            suppliers.insert(idx + 1, item);
                                          }),
                                          child: const Text('Move down'),
                                        ),
                                    ],
                                  ),
                                if (selected[s['supplyId'] as int] == true)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 6),
                                    child: TextFormField(
                                      initialValue:
                                          qtyValues[s['supplyId'] as int],
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'Collect quantity (kg)',
                                      ),
                                      onChanged: (val) => refresh(
                                        () => qtyValues[s['supplyId'] as int] =
                                            val.trim(),
                                      ),
                                      validator: (val) {
                                        if (selected[s['supplyId'] as int] !=
                                            true) {
                                          return null;
                                        }
                                        final n = int.tryParse(val ?? '') ?? 0;
                                        if (n <= 0 ||
                                            n > (s['availableKg'] as int)) {
                                          return 'Enter 1–${s['availableKg']} kg';
                                        }
                                        return null;
                                      },
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    const SizedBox(height: 12),
                    if (model == 'reloop')
                      reloopTerms.fields(value: indPay)
                    else ...[
                      if (model == 'transportation')
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: TextFormField(
                            initialValue: feeText,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Agreed collection fee (₹)',
                            ),
                            onChanged: (val) =>
                                refresh(() => feeText = val.trim()),
                            validator: (val) {
                              if (model != 'transportation') return null;
                              final n = int.tryParse(val ?? '');
                              if (n == null || n <= 0) {
                                return 'Enter positive collection fee';
                              }
                              return null;
                            },
                          ),
                        ),
                      TextFormField(
                        initialValue: expText,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Estimated collection & transport expenses (₹, optional)',
                        ),
                        onChanged: (val) => refresh(() => expText = val.trim()),
                        validator: (val) {
                          if ((val ?? '').trim().isEmpty) return null;
                          final n = int.tryParse(val!.trim());
                          if (n == null || n < 0) {
                            return 'Enter 0 or positive amount';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),
                      Card(
                        color: context.soft,
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Combined: $combinedKg kg ($pct% of $reqKg kg demand)',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (model == 'aggregation') ...[
                                Text('Supplier payments: ₹$supplierPay'),
                                Text('Expected industry payment: ₹$indPay'),
                                Text('Gross spread: ₹${indPay - supplierPay}'),
                              ] else
                                Text(
                                  'Collection fee: ${transFee != null ? '₹$transFee' : 'Enter fee'}',
                                ),
                              Text(
                                'Expenses: ${estExp != null ? '₹$estExp' : 'Unknown (not assumed zero)'}',
                              ),
                              Text(
                                net != null ? 'Estimated net earnings: ₹$net' : 'Estimated net earnings: Unknown expenses',
                                style: TextStyle(
                                  color: context.accent,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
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
                  if (combinedKg <= 0 || combinedKg > reqKg) {
                    note('Combined quantity must be 1–$reqKg kg');
                    return;
                  }
                  if (form.currentState!.validate()) Navigator.pop(ctx, true);
                },
                child: const Text('Request agreement'),
              ),
            ],
          );
        },
      ),
    );

    final parts = [
      for (final s in suppliers)
        if (selected[s['supplyId'] as int] == true)
          {
            'supplyId': s['supplyId'],
            'kg': int.parse(qtyValues[s['supplyId'] as int]!),
          },
    ];
    final fee = int.tryParse(feeText.trim());
    final exp = int.tryParse(expText.trim());

    if (confirmed != true || !mounted) return;
    if (model == 'reloop') {
      await update('requestTransport', {
        'demandId': opp['demandId'],
        'parts': [
          for (final p in parts) {'id': p['supplyId'], 'kg': p['kg']},
        ],
        ...reloopTerms.payload(),
      });
    } else {
      await update('acceptOpportunity', {
        'demandId': opp['demandId'],
        'model': model,
        'parts': parts,
        'tripId': ?opp['tripId'],
        if (model == 'transportation' && fee != null) 'collectionFee': fee,
        'estimatedExpenses': ?exp,
      });
    }
    await loadCollectorOpportunities();
    shell.currentState?.select(1);
  }

  Widget collectorOpportunitiesPage() {
    if (collectorData == null && !collectorError && !loadingOpportunities) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        loadCollectorOpportunities();
      });
    }
    final opps = ((collectorData?['opportunities'] as List?) ?? []).cast<J>();
    final requests = ((collectorData?['collectionRequests'] as List?) ?? [])
        .cast<J>()
        .where(
          (r) => filter == 'All' || _categoryOfSafe(r['material']) == filter,
        )
        .toList();
    final filtered = opps.where((o) {
      if (filter != 'All' && _categoryOfSafe(o['material']) != filter) {
        return false;
      }
      return true;
    }).toList();

    filtered.sort((a, b) {
      if (collectorSort == 'Distance') {
        final da = a['estimatedDistanceKm'] as num?;
        final db = b['estimatedDistanceKm'] as num?;
        if (da != null && db != null) return da.compareTo(db);
        if (da != null) return -1;
        if (db != null) return 1;
      } else if (collectorSort == 'Quantity') {
        return (b['combinedKg'] as int).compareTo(a['combinedKg'] as int);
      } else if (collectorSort == 'Demand fulfillment') {
        return (b['fulfillmentPct'] as int).compareTo(
          a['fulfillmentPct'] as int,
        );
      }
      final na = a['aggregationNetEarnings'] as int?;
      final nb = b['aggregationNetEarnings'] as int?;
      if (na != null && nb != null && na != nb) return nb.compareTo(na);
      if (na != null && nb == null) return -1;
      if (na == null && nb != null) return 1;
      return (b['grossSpread'] as int).compareTo(a['grossSpread'] as int);
    });

    return page(
      'Opportunities',
      'Bridge household supply and bulk industrial demand, or claim ordinary pickup requests.',
      [
        demoWalkthroughBanner(),
        if (loadingOpportunities) const LinearProgressIndicator(),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: MediaQuery.sizeOf(context).width < 520
                  ? double.infinity
                  : 210,
              child: dropdown(
                ['All', ...kinds],
                filter,
                'Filter by material',
                (v) => updateState(() => filter = v),
              ),
            ),
            SizedBox(
              width: MediaQuery.sizeOf(context).width < 520
                  ? double.infinity
                  : 210,
              child: dropdown(
                const [
                  'Profitability',
                  'Distance',
                  'Quantity',
                  'Demand fulfillment',
                ],
                collectorSort,
                'Sort by',
                (v) => updateState(() => collectorSort = v),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: OutlinedButton.icon(
                onPressed: loadingOpportunities
                    ? null
                    : loadCollectorOpportunities,
                icon: const Icon(Icons.refresh),
                label: const Text('Refresh opportunities'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: demoTip(
                'Material Aggregation',
                'ReLoop combines multiple nearby household supply listings into one bulk load to fulfill an industrial demand. You can earn a fee as a transporter or buy and resell the consolidated load.',
              ),
            ),
          ],
        ),
        if (collectorError)
          tile(
            'Could not refresh opportunities',
            collectorData == null ? 'Check your connection, then retry.' : 'Showing the last available results. Refresh before choosing a route.',
            icon: Icons.cloud_off_outlined,
            button: TextButton(
              onPressed: loadCollectorOpportunities,
              child: const Text('Retry'),
            ),
          ),
        if (collectorData != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${filtered.length} clusters · ${requests.length} pickup requests',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (filter != 'All' || collectorSort != 'Profitability')
                  TextButton(
                    onPressed: () => updateState(() {
                      filter = 'All';
                      collectorSort = 'Profitability';
                    }),
                    child: const Text('Reset filters'),
                  ),
              ],
            ),
          ),
        if (filtered.isEmpty &&
            !loadingOpportunities &&
            !collectorError &&
            collectorData != null &&
            requests.isEmpty)
          tile(
            'No aggregation opportunities right now',
            'Add a transport route under Trips or check back as new supplies and demands are posted.',
          ),
        for (final opp in filtered)
          Card(
            margin: const EdgeInsets.only(bottom: 14),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: [
                      Text(
                        '${opp['buyerName']} · ${opp['material']}',
                        style: TextStyle(
                          color: context.accent,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Chip(
                        label: Text(
                          '${opp['fulfillmentPct']}% fulfilled · ${opp['combinedKg']} / ${opp['requiredKg']} kg',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${opp['buyerRole']} · ${opp['location']} · ${opp['supplierCount']} matching ${opp['supplierCount'] == 1 ? 'supplier' : 'suppliers'}',
                  ),
                  if (opp['isRecurringPartner'] == true)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Recurring industry relationship · ${opp['priorDeliveries']} completed ${opp['priorDeliveries'] == 1 ? 'delivery' : 'deliveries'}',
                        style: TextStyle(
                          color: context.accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  for (final s in (opp['suppliers'] as List).cast<J>()) ...[
                    Builder(
                      builder: (ctx) {
                        final sThumb = lotImageUrl(
                          s['image'] as String?,
                          thumb: true,
                        );
                        final sFull = lotImageUrl(
                          s['image'] as String?,
                          thumb: false,
                        );
                        final sDemo =
                            s['image'] is String &&
                            !(s['image'] as String).startsWith('db:');
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            children: [
                              if (sThumb != null && sFull != null) ...[
                                InkWell(
                                  borderRadius: BorderRadius.circular(6),
                                  onTap: () => showFullImage(
                                    sFull,
                                    title: s['name'] as String?,
                                    isDemo: sDemo,
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(6),
                                    child: Image.network(
                                      sThumb,
                                      width: 28,
                                      height: 28,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) =>
                                          const Icon(Icons.recycling, size: 20),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],
                              Expanded(
                                child: Text(
                                  '${s['name']} (${s['location']}): ${s['takeKg']} kg at ₹${s['unitPrice']}/kg',
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                  if (opp['reasons'] is List &&
                      (opp['reasons'] as List).isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final reason in (opp['reasons'] as List))
                          statusPill(context, '$reason', accent: true),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    _arrangement(
                      (state['demands'] as List)
                              .cast<J>()
                              .where((d) => d['id'] == opp['demandId'])
                              .firstOrNull ??
                          opp,
                    ),
                  ),
                  Text(
                    'Supplier payments: ₹${opp['totalSupplierPayments']} · Expected industry payment: ₹${opp['expectedIndustryPayment']}',
                  ),
                  Text(
                    'Distance: ${opp['estimatedDistanceKm'] != null ? '${opp['estimatedDistanceKm']} km' : 'Unknown'} · Expenses: ${opp['expensesKnown'] == true ? '₹${opp['estimatedExpenses']}' : 'Unknown (not assumed zero)'}',
                  ),
                  Text(
                    opp['aggregationNetEarnings'] != null
                        ? 'Aggregation net earnings: ₹${opp['aggregationNetEarnings']}'
                        : 'Aggregation gross spread: ₹${opp['grossSpread']} (expenses unknown)',
                    style: TextStyle(
                      color: context.accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (opp['transportationFee'] != null)
                    Text(
                      opp['transportationNetEarnings'] != null
                          ? 'Transportation model: ₹${opp['transportationFee']} fee · ₹${opp['transportationNetEarnings']} net'
                          : 'Transportation model: ₹${opp['transportationFee']} fee (expenses unknown)',
                    ),
                  for (final w in (opp['shortfalls'] as List).cast<String>())
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Note: $w',
                        style: TextStyle(color: context.caution, fontSize: 13),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: () => inspectAndAcceptOpportunity(opp),
                        icon: const Icon(Icons.tune),
                        label: const Text('Inspect & accept opportunity'),
                      ),
                      if ((state['demands'] as List)
                              .cast<J>()
                              .where((d) => d['id'] == opp['demandId'])
                              .firstOrNull
                          case final demand?)
                        OutlinedButton.icon(
                          icon: const Icon(Icons.local_shipping_outlined),
                          label: const Text('Sell my stock with ReLoop'),
                          onPressed: () => transact('proposeSale', {
                            ...demand,
                            'deliveryMethod': 'ReLoop',
                            'payer': 'supplier',
                          }, initialKg: opp['combinedKg']),
                        ),
                      OutlinedButton.icon(
                        onPressed: () {
                          final stops = <J>[
                            for (final s
                                in (opp['suppliers'] as List).cast<J>())
                              if (s['geo'] is J && s['geo']['lat'] is num)
                                {
                                  'lat': s['geo']['lat'],
                                  'lng': s['geo']['lng'],
                                  'label': '${s['name']} (${s['location']})',
                                },
                            if (opp['destGeo'] is J &&
                                opp['destGeo']['lat'] is num)
                              {
                                'lat': opp['destGeo']['lat'],
                                'lng': opp['destGeo']['lng'],
                                'label':
                                    '${opp['buyerName']} (${opp['location']})',
                              },
                          ];
                          showRouteMapDialog(
                            title: '${opp['buyerName']} · Pickup Route',
                            stops: stops,
                            optimize: true,
                          );
                        },
                        icon: const Icon(Icons.route_outlined),
                        label: const Text('View route on map'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        if (requests.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Ordinary collection requests',
            style: TextStyle(
              color: context.accent,
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          for (final v in requests)
            tile(
              '${v['listingTitle'] ?? v['material']} · ${v['kg']} kg',
              '${organisation(v)} • ${v['location']}\nPickup requested · Free',
              image: v['image'],
              button: FilledButton(
                onPressed: () => pickupClaim(v),
                child: const Text('Accept pickup'),
              ),
            ),
        ],
      ],
    );
  }

  String _categoryOfSafe(dynamic m) => categoryOf(m);

  List<Widget> collectorAgreementCards() => [
    for (final a in (state['collectorAgreements'] as List? ?? []).reversed)
      Card(
        child: ExpansionTile(
          title: Text('Collection proposal #${a['id']} · ${a['status']}'),
          subtitle: Text(
            '${a['terms']['kg']} kg ${a['terms']['material']} → ${a['terms']['location']}',
          ),
          children: [
            ListTile(
              title: Text(
                '${a['terms']['collectorModel']} · ${a['terms']['trip']}',
              ),
              subtitle: Text(
                'Buyer payment ₹${a['terms']['industryPayment']} · Supplier payments ₹${a['terms']['supplierPayments']} · Transport ₹${a['terms']['cost']}',
              ),
            ),
            for (final part in a['terms']['parts'])
              ListTile(
                title: Text('${part['name']} · ${part['location']}'),
                subtitle: Text('${part['kg']} kg at ₹${part['price']}/kg'),
              ),
            if (a['status'] == 'Awaiting consent')
              Wrap(
                children: [
                  for (final choice in [
                    if (a['owner'] == user['id']) 'cancel',
                    if ((a['parties'] as List).contains(user['id'])) ...[
                      if (!(a['approvals'] as List).contains(user['id']))
                        'approve',
                      'reject',
                    ],
                  ])
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => update('collectorDecision', {
                              'id': a['id'],
                              'decision': choice,
                            }),
                      child: Text(choice),
                    ),
                ],
              ),
          ],
        ),
      ),
  ];

  Widget collectorTripsPage() {
    final orders = (state['orders'] as List).cast<J>();
    final myTrips = (state['trips'] as List).cast<J>().where(mine).toList();
    return page(
      'Trips',
      'Manage accepted opportunities, pickups, deliveries and your vehicle routes.',
      [
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: OutlinedButton.icon(
              onPressed: () => requestTransportDialog(),
              icon: const Icon(Icons.local_shipping_outlined),
              label: const Text('Request transport'),
            ),
          ),
        ),
        ...freightPanel(),
        ...collectorAgreementCards(),
        if (orders.isEmpty && myTrips.isEmpty)
          tile(
            'No active trips yet',
            'Accept an opportunity under Opportunities or publish a vehicle route.',
          ),
        if (orders.isNotEmpty) ...[
          Text(
            'Active & completed collections',
            style: TextStyle(
              color: context.accent,
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          ...orderList('CollectorOrders', orders),
        ],
        if (myTrips.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Your transport routes',
            style: TextStyle(
              color: context.accent,
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          for (final v in myTrips)
            tile(
              '${v['name']} · ₹${v['cost']}',
              '${v['origin'] ?? 'Pickup'} → ${v['location']} · ${v['capacity']} kg available · ${v['km']} km estimated detour${logistics(v).isEmpty ? '' : '\n${logistics(v)}'}',
              icon: Icons.local_shipping_outlined,
              button: management(v, 'trips'),
            ),
        ],
      ],
      action: FilledButton.icon(
        onPressed: () => create('trip'),
        icon: const Icon(Icons.add),
        label: const Text('Offer transport'),
      ),
    );
  }

  Widget collectorImpactPage() {
    final stats = state['collector'] as J? ?? const {};
    final byMat = <String, int>{
      for (final e in (stats['byMaterial'] as Map? ?? const {}).entries)
        e.key.toString(): (e.value as num).toInt(),
    };
    final partners = <String, int>{
      for (final e in (stats['partnerDeliveries'] as Map? ?? const {}).entries)
        e.key.toString(): (e.value as num).toInt(),
    };
    return page(
      'Impact',
      'Only completed collections count toward collector earnings, expenses and recurring industry partnerships.',
      [
        ...responsiveRows([
          tile(
            '₹${stats['earnings'] ?? 0}',
            'Total earnings from ${stats['completedCollections'] ?? 0} completed collections',
            icon: Icons.payments_outlined,
          ),
          tile(
            '₹${stats['expenses'] ?? 0}',
            'Recorded collection & transport expenses (Net: ₹${stats['netEarnings'] ?? 0})',
            icon: Icons.local_gas_station_outlined,
          ),
        ]),
        ...responsiveRows([
          tile(
            '${stats['transportedKg'] ?? 0} kg transported',
            'Delivered across completed aggregation and transport orders',
            icon: Icons.local_shipping_outlined,
          ),
          tile(
            '${stats['recurringPartners'] ?? 0} recurring partners',
            'Industries with 2 or more completed deliveries',
            icon: Icons.handshake_outlined,
          ),
        ]),
        if (byMat.isNotEmpty || partners.isNotEmpty)
          ...responsiveRows([
            if (byMat.isNotEmpty)
              chart('Transported materials', byMat, share: true),
            if (partners.isNotEmpty)
              chart(
                'Deliveries by industry partner',
                partners,
                unit: ' orders',
              ),
          ]),
      ],
    );
  }
}
