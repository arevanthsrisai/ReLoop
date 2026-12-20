part of 'main.dart';

const _specLabels = <String, String>{
  'probableSubtype': 'Subtype',
  'primaryMaterial': 'Primary composition',
  'secondaryMaterial': 'Secondary material',
  'visibleCondition': 'Condition',
  'contamination': 'Contamination',
  'moisture': 'Moisture',
  'damage': 'Visible damage',
  'missingComponents': 'Missing components',
  'dimensions': 'Dimensions',
  'weightRange': 'Estimated weight range',
  'volumeRange': 'Estimated volume range',
  'visibleCount': 'Visible count',
  'colour': 'Colour',
  'brand': 'Brand',
  'model': 'Model',
  'features': 'Features',
  'packaging': 'Packaging',
  'storageConditions': 'Storage conditions',
  'materialSource': 'Material source',
  'handlingRequirements': 'Handling requirements',
  'safetyConcerns': 'Safety precautions',
  'confidence': 'AI confidence',
  'estimationBasis': 'Estimation basis',
};

List<String> _categorySpecKeys(String category) => switch (category) {
  'Waste Oils' => const [
    'probableSubtype',
    'primaryMaterial',
    'volumeRange',
    'contamination',
    'moisture',
    'packaging',
    'storageConditions',
    'materialSource',
    'handlingRequirements',
    'safetyConcerns',
  ],
  'E-Waste' || 'Need Repairs' => const [
    'probableSubtype',
    'brand',
    'model',
    'visibleCondition',
    'damage',
    'missingComponents',
    'dimensions',
    'features',
    'packaging',
    'storageConditions',
    'materialSource',
    'handlingRequirements',
    'safetyConcerns',
  ],
  'Floral Waste' || 'Agricultural Waste' => const [
    'probableSubtype',
    'primaryMaterial',
    'moisture',
    'contamination',
    'packaging',
    'storageConditions',
    'materialSource',
    'handlingRequirements',
    'safetyConcerns',
  ],
  _ => const [
    'probableSubtype',
    'primaryMaterial',
    'secondaryMaterial',
    'visibleCondition',
    'contamination',
    'moisture',
    'damage',
    'dimensions',
    'packaging',
    'storageConditions',
    'materialSource',
    'handlingRequirements',
    'safetyConcerns',
  ],
};

const _aiDefaultKeys = {
  'probableSubtype',
  'primaryMaterial',
  'secondaryMaterial',
  'visibleCount',
  'weightRange',
  'volumeRange',
  'colour',
  'brand',
  'model',
  'features',
  'safetyConcerns',
  'confidence',
  'estimationBasis',
};

String _fieldProvenance(J row, String key) {
  final val = row[key];
  final hasVal = val != null && val.toString().trim().isNotEmpty;
  if (!hasVal) return 'Unknown';
  final confirmed = (row['confirmedFields'] as List? ?? const [])
      .map((e) => e.toString())
      .toSet();
  if (confirmed.contains(key)) return 'Supplier-confirmed';
  final ai = (row['aiFields'] as List? ?? const [])
      .map((e) => e.toString())
      .toSet();
  if (ai.contains(key)) return 'AI-detected';
  if (row['demo'] != true && _aiDefaultKeys.contains(key)) {
    return 'AI-detected';
  }
  return 'Supplier-confirmed';
}

String _categorySafetyNote(String category) => switch (category) {
  'Waste Oils' => 'Store in sealed, leak-proof containers away from heat and drains. Never mix with food-grade containers.',
  'E-Waste' => 'Keep dry and intact. Handle batteries, capacitors and broken screens carefully; avoid crushing.',
  'Glass' => 'Pack intact glass separately from broken shards. Label sharp edges clearly before pickup.',
  'Metals' => 'Bundle sharp offcuts or sheet edges securely. Keep dry to limit surface oxidation.',
  'Floral Waste' || 'Agricultural Waste' => 'Keep ventilated and separate from plastics or non-compostable contaminants.',
  'Construction Waste' =>
    'Separate inert rubble from treated wood, asbestos or hazardous coatings.',
  'Plastics' => 'Rinse and drain containers before storage. Never reuse chemical containers for food.',
  _ => 'Verify contamination and moisture before loading. Keep dry and clearly labelled for handover.',
};

extension _ListingDetail on _ExchangeState {
  int ownerCompletedCount(dynamic ownerId) {
    if (ownerId == null) return 0;
    final map = state['ownerCompletedOrders'];
    if (map is Map) {
      final v = map['$ownerId'];
      if (v is num) return v.toInt();
    }
    return 0;
  }

  int reservedQtyForSupply(dynamic supplyId) {
    if (supplyId == null) return 0;
    final map = state['reservedBySupply'];
    if (map is Map) {
      final v = map['$supplyId'];
      if (v is num) return v.toInt();
    }
    return 0;
  }

  J? marketPriceStats(String material, String unit) {
    final cat = categoryOf(material);
    final prices = <int>[];
    for (final listKey in const ['supplies', 'demands']) {
      for (final row in (state[listKey] as List? ?? const [])) {
        if (row is! Map) continue;
        if ((row['unit'] ?? 'kg') != unit) continue;
        if (categoryOf(row['material']) != cat) continue;
        final kg = row['kg'] as int? ?? 0;
        final price = row['price'] as int? ?? 0;
        if (kg > 0 && price > 0) prices.add(price);
      }
    }
    if (prices.length < 2) return null;
    prices.sort();
    final avg = (prices.reduce((a, b) => a + b) / prices.length).round();
    return {
      'min': prices.first,
      'max': prices.last,
      'avg': avg,
      'count': prices.length,
    };
  }

  String? userMatchIndicator(J row, bool isSupply) {
    if (mine(row)) return null;
    final cat = categoryOf(row['material']);
    final unit = row['unit'] ?? 'kg';
    final rowKg = row['kg'] as int? ?? 0;
    final rowPrice = row['price'] as int? ?? 0;
    if (rowKg <= 0) return null;
    if (isSupply) {
      final qIdx = qualities.indexOf((row['quality'] ?? 'Mixed').toString());
      for (final d in (state['demands'] as List? ?? const [])) {
        if (d is! J || !mine(d)) continue;
        if ((d['unit'] ?? 'kg') != unit || categoryOf(d['material']) != cat) {
          continue;
        }
        final dKg = d['kg'] as int? ?? 0;
        final dPrice = d['price'] as int? ?? 0;
        final minIdx = [
          'Any',
          ...qualities,
        ].indexOf((d['minQuality'] ?? 'Any').toString());
        if (dKg <= 0 || qIdx < minIdx - 1) continue;
        if (rowPrice > 0 && dPrice > 0 && rowPrice > dPrice) continue;
        return rowKg >= dKg ? 'Full demand match' : 'Partial demand match';
      }
    } else {
      final minIdx = [
        'Any',
        ...qualities,
      ].indexOf((row['minQuality'] ?? 'Any').toString());
      for (final s in (state['supplies'] as List? ?? const [])) {
        if (s is! J || !mine(s)) continue;
        if ((s['unit'] ?? 'kg') != unit || categoryOf(s['material']) != cat) {
          continue;
        }
        final sKg = s['kg'] as int? ?? 0;
        final sPrice = s['price'] as int? ?? 0;
        final qIdx = qualities.indexOf((s['quality'] ?? 'Mixed').toString());
        if (sKg <= 0 || qIdx < minIdx - 1) continue;
        if (sPrice > 0 && rowPrice > 0 && sPrice > rowPrice) continue;
        return sKg >= rowKg ? 'Full supply match' : 'Partial supply match';
      }
    }
    return null;
  }

  Widget statusPill(
    BuildContext context,
    String label, {
    IconData? icon,
    bool caution = false,
    bool accent = false,
  }) {
    final bg = caution
        ? context.cautionSurface
        : accent
        ? context.soft
        : context.palette.surfaceContainerHighest;
    final fg = caution
        ? context.caution
        : accent
        ? context.accent
        : context.palette.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: caution
              ? context.caution.withValues(alpha: 0.35)
              : accent
              ? context.accent.withValues(alpha: 0.25)
              : context.palette.outlineVariant,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> listingBadges(J v, bool isSupply) {
    final unit = (v['unit'] ?? 'kg').toString();
    final price = v['price'] as int? ?? 0;
    final dist = distanceKm(
      user['location']?.toString(),
      v['location']?.toString(),
    );
    final stats = price > 0 ? marketPriceStats('${v['material']}', unit) : null;
    final matchLabel = userMatchIndicator(v, isSupply);
    final reserved = isSupply ? reservedQtyForSupply(v['id']) : 0;
    final completed = ownerCompletedCount(v['owner']);
    final badges = <Widget>[];

    if (matchLabel != null) {
      badges.add(
        statusPill(
          context,
          matchLabel,
          icon: Icons.check_circle_outline,
          accent: true,
        ),
      );
    }
    if (isSupply && v['quality'] != null) {
      badges.add(
        statusPill(
          context,
          '${v['quality']} quality',
          icon: Icons.verified_outlined,
        ),
      );
    } else if (!isSupply &&
        v['minQuality'] != null &&
        v['minQuality'] != 'Any') {
      badges.add(
        statusPill(
          context,
          'Min: ${v['minQuality']}',
          icon: Icons.verified_outlined,
        ),
      );
    }
    if (stats != null && price > 0) {
      final avg = stats['avg'] as int;
      if (isSupply && price <= avg) {
        badges.add(
          statusPill(
            context,
            price < avg ? 'Below avg (₹$avg)' : 'Competitive price',
            icon: Icons.trending_down,
            accent: true,
          ),
        );
      } else if (!isSupply && price >= avg) {
        badges.add(
          statusPill(
            context,
            price > avg ? 'Above avg (₹$avg)' : 'Competitive offer',
            icon: Icons.trending_up,
            accent: true,
          ),
        );
      }
    }
    if (dist != null) {
      badges.add(
        statusPill(
          context,
          dist <= 10 ? 'Nearby · $dist km' : '$dist km away',
          icon: Icons.near_me_outlined,
          accent: dist <= 10,
        ),
      );
    }
    if ((v['cadence'] ?? 'Once') != 'Once') {
      badges.add(
        statusPill(
          context,
          '${v['cadence']} supply',
          icon: Icons.repeat,
          accent: true,
        ),
      );
    }
    if (isSupply && (v['deliveryCost'] ?? 0) > 0) {
      badges.add(
        statusPill(
          context,
          'Seller delivery ₹${v['deliveryCost']}',
          icon: Icons.local_shipping_outlined,
        ),
      );
    } else if (isSupply && (v['hub'] ?? '').toString().isNotEmpty) {
      badges.add(
        statusPill(context, 'Hub: ${v['hub']}', icon: Icons.warehouse_outlined),
      );
    }
    if (reserved > 0) {
      badges.add(
        statusPill(
          context,
          '$reserved $unit reserved',
          icon: Icons.lock_clock_outlined,
          caution: true,
        ),
      );
    }
    if (completed > 0) {
      badges.add(
        statusPill(
          context,
          '$completed completed ${completed == 1 ? 'order' : 'orders'}',
          icon: Icons.history,
        ),
      );
    }
    return badges;
  }

  ({String action, String actor, bool done, bool blocked}) nextOrderAction(
    J o,
  ) {
    final status = (o['status'] ?? '').toString();
    final parts = (o['parts'] as List? ?? const []).cast<J>();
    final uid = user['id'];
    final isBuyer = mine(o);
    final isCarrier = o['carrier'] == uid;
    final isSupplier = parts.any((p) => p['owner'] == uid);
    if (['Cancelled', 'Expired', 'Disputed', 'Rejected'].contains(status)) {
      return (
        action: 'Order $status — no further handover actions',
        actor: 'Closed',
        done: false,
        blocked: true,
      );
    }
    if (status == 'Failed') {
      return (
        action: isBuyer
            ? 'Reschedule pickup or cancel order'
            : 'Waiting for buyer to reschedule pickup',
        actor: 'Buyer',
        done: false,
        blocked: false,
      );
    }
    if (status == 'Accepted') {
      final steps = (o['handoverSteps'] as List? ?? const []).cast<J>();
      if (steps.isNotEmpty) {
        final leg = steps.first;
        final canShow = leg['canShow'] == true;
        final canScan = leg['canScan'] == true;
        return (
          action: canShow && canScan
              ? 'Show pickup QR and simulate scan'
              : canShow
              ? 'Show pickup QR code to carrier'
              : canScan
              ? 'Scan supplier pickup QR code'
              : 'Waiting for pickup handover',
          actor: leg['direct'] == true
              ? 'Supplier & Buyer'
              : 'Supplier & Carrier',
          done: false,
          blocked: false,
        );
      }
      return (
        action: isCarrier
            ? 'Confirm material pickup'
            : isSupplier
            ? 'Prepare material for pickup'
            : 'Waiting for carrier pickup',
        actor: 'Carrier',
        done: false,
        blocked: false,
      );
    }
    if (status == 'Collected') {
      final steps = (o['handoverSteps'] as List? ?? const []).cast<J>();
      if (steps.isNotEmpty) {
        final leg = steps.first;
        final canShow = leg['canShow'] == true;
        final canScan = leg['canScan'] == true;
        return (
          action: canShow && canScan
              ? 'Show delivery QR and simulate scan'
              : canShow
              ? 'Show delivery QR code to carrier'
              : canScan
              ? 'Scan buyer delivery QR code'
              : 'Waiting for delivery handover',
          actor: 'Carrier & Buyer',
          done: false,
          blocked: false,
        );
      }
      return (
        action: isBuyer
            ? 'Confirm delivery receipt'
            : 'In transit — waiting for buyer delivery confirmation',
        actor: 'Buyer',
        done: false,
        blocked: false,
      );
    }
    if (status == 'Delivered') {
      if (o['method'] == null && o['recoveredAt'] == null) {
        return (
          action: isBuyer
              ? 'Record final recovery method'
              : 'Delivered — waiting for buyer to record recovery',
          actor: 'Buyer',
          done: false,
          blocked: false,
        );
      }
      return (
        action: o['method'] == 'Dispose'
            ? 'Completed · Disposed (not counted as recovery)'
            : 'Completed · Recovery confirmed (${o['method']})',
        actor: 'Complete',
        done: true,
        blocked: false,
      );
    }
    return (
      action: 'Status: $status',
      actor: 'Participants',
      done: false,
      blocked: false,
    );
  }

  Widget orderProgressSummary(J o) {
    final next = nextOrderAction(o);
    final status = (o['status'] ?? '').toString();
    final collected =
        ['Collected', 'Delivered'].contains(status) || o['collectedAt'] != null;
    final delivered = status == 'Delivered' || o['deliveredAt'] != null;
    final recovered = o['recoveredAt'] != null || o['method'] != null;
    final stages = [
      ('Confirmed', true),
      ('Collected', collected),
      ('Delivered', delivered),
      (o['method'] == 'Dispose' ? 'Disposal' : 'Recovered', recovered),
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: next.blocked
            ? context.cautionSurface
            : next.done
            ? context.soft
            : context.palette.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: next.blocked
              ? context.caution.withValues(alpha: 0.4)
              : context.palette.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (label, done) in stages)
                statusPill(
                  context,
                  label,
                  icon: done
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                  accent: done,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                next.done
                    ? Icons.verified_outlined
                    : next.blocked
                    ? Icons.info_outline
                    : Icons.arrow_forward,
                size: 16,
                color: next.blocked ? context.caution : context.accent,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Next (${next.actor}): ${next.action}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: next.blocked ? context.caution : context.accent,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> showListingDetailDialog(J v, {required bool isSupply}) async {
    final cat = categoryOf(v['material']);
    final unit = (v['unit'] ?? 'kg').toString();
    final kg = v['kg'] as int? ?? 0;
    final origKg = v['originalKg'] as int? ?? kg;
    final reserved = isSupply ? reservedQtyForSupply(v['id']) : 0;
    final price = v['price'] as int? ?? 0;
    final totalValue = kg * price;
    final dist = distanceKm(
      user['location']?.toString(),
      v['location']?.toString(),
    );
    final stats = price > 0 ? marketPriceStats('${v['material']}', unit) : null;
    final completed = ownerCompletedCount(v['owner']);
    final thumbUrl = lotImageUrl(v['image'] as String?, thumb: false);
    final demoImage =
        v['image'] is String && !(v['image'] as String).startsWith('db:');
    final specKeys = _categorySpecKeys(cat);
    final recoveryMethods = (v['suggestedRecoveryMethods'] as List? ?? const [])
        .whereType<String>()
        .where((s) => s.trim().isNotEmpty)
        .toList();

    Widget provenanceTag(String prov) {
      final isAi = prov == 'AI-detected';
      final isUnknown = prov == 'Unknown';
      return statusPill(
        context,
        prov,
        icon: isAi
            ? Icons.auto_awesome_outlined
            : isUnknown
            ? Icons.help_outline
            : Icons.verified_outlined,
        accent: !isAi && !isUnknown,
        caution: isAi,
      );
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text('${v['listingTitle'] ?? v['material']} · $kg $unit'),
        content: SizedBox(
          width: 540,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (thumbUrl != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    onTap: () => showFullImage(
                      thumbUrl,
                      title: '${v['listingTitle'] ?? v['material']}',
                      isDemo: demoImage,
                    ),
                    child: Stack(
                      children: [
                        Image.network(
                          thumbUrl,
                          height: 210,
                          width: double.infinity,
                          fit: demoImage ? BoxFit.contain : BoxFit.cover,
                          errorBuilder: (_, _, _) => const SizedBox(
                            height: 120,
                            child: Center(child: Text('Preview unavailable')),
                          ),
                        ),
                        Positioned(
                          right: 10,
                          bottom: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: forest,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (demoImage)
                                  const Text(
                                    'Demo image  ',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                    ),
                                  ),
                                const Icon(
                                  Icons.open_in_full,
                                  size: 15,
                                  color: Colors.white,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  statusPill(
                    context,
                    cat,
                    icon: Icons.category_outlined,
                    accent: true,
                  ),
                  if (v['material'] != null && v['material'] != cat)
                    statusPill(context, '${v['material']}'),
                  ...listingBadges(v, isSupply),
                ],
              ),
              const SizedBox(height: 12),
              Card(
                margin: EdgeInsets.zero,
                color: context.soft,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isSupply
                            ? (v['intent'] == 'Collect'
                                  ? 'Pickup requested · Free'
                                  : v['intent'] == 'Donate'
                                  ? 'Free donation'
                                  : '₹$price/$unit · Total value ₹$totalValue')
                            : 'Buyer offer: up to ₹$price/$unit · Total budget ₹$totalValue',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: context.accent,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Available: $kg $unit${origKg > kg ? ' (of $origKg $unit listed)' : ''}${reserved > 0 ? ' · $reserved $unit reserved in active orders' : ''}',
                      ),
                      if (isSupply && price > 0)
                        Text(
                          v['negotiable'] == false ? 'Pricing: Fixed price' : 'Pricing: Negotiable (offers & counteroffers supported)',
                        ),
                      if (stats != null && price > 0)
                        Text(
                          'Market range: ₹${stats['min']}–₹${stats['max']}/$unit (avg ₹${stats['avg']}/$unit across ${stats['count']} active posts)',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: context.subdued,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                isSupply ? 'Supplier & Location' : 'Buyer & Location',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(organisation(v)),
              Text(
                '${v['location']}${dist != null ? ' · ~$dist km from your location' : ''}',
              ),
              Text(
                completed > 0
                    ? 'Completed transactions: $completed'
                    : 'Completed transactions: None recorded yet',
                style: TextStyle(color: context.subdued, fontSize: 13),
              ),
              if (v['createdAt'] != null ||
                  v['availableUntil'] != null ||
                  v['deadline'] != null ||
                  (v['cadence'] ?? 'Once') != 'Once') ...[
                const SizedBox(height: 10),
                Text(
                  'Availability & Schedule',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                if (v['createdAt'] != null)
                  Text('Listed: ${localTime(v['createdAt'])}'),
                if (v['availableUntil'] != null)
                  Text('Available until: ${localTime(v['availableUntil'])}'),
                if (v['deadline'] != null)
                  Text('Deadline: ${localTime(v['deadline'])}'),
                if ((v['cadence'] ?? 'Once') != 'Once')
                  Text('Generation frequency: ${v['cadence']}'),
                if ((v['hub'] ?? '').toString().isNotEmpty)
                  Text('Pickup hub: ${v['hub']}'),
                if ((v['deliveryCost'] ?? 0) > 0)
                  Text('Seller delivery available: ₹${v['deliveryCost']}'),
              ],
              if ((v['description'] ?? '').toString().trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  'Description',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text('${v['description']}'),
              ],
              if (isSupply) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Material Specifications ($cat)',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    demoTip(
                      'Information Provenance',
                      'ReLoop separates AI-detected observations from supplier-confirmed details and marks unverified specs as Unknown rather than guessing.',
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                for (final key in specKeys)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              style: Theme.of(context).textTheme.bodyMedium,
                              children: [
                                TextSpan(
                                  text: '${_specLabels[key] ?? key}: ',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                TextSpan(
                                  text:
                                      (v[key] ?? '')
                                          .toString()
                                          .trim()
                                          .isNotEmpty
                                      ? '${v[key]}'
                                      : 'Unknown',
                                  style: TextStyle(
                                    color:
                                        (v[key] ?? '')
                                            .toString()
                                            .trim()
                                            .isNotEmpty
                                        ? null
                                        : context.subdued,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        provenanceTag(_fieldProvenance(v, key)),
                      ],
                    ),
                  ),
                if (recoveryMethods.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Suggested recovery paths: ${recoveryMethods.join(' · ')}',
                    style: TextStyle(color: context.subdued, fontSize: 13),
                  ),
                ],
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: context.cautionSurface,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.health_and_safety_outlined,
                        size: 18,
                        color: context.caution,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _categorySafetyNote(cat),
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                const SizedBox(height: 10),
                Text(
                  'Buyer Requirements',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text('Minimum quality: ${v['minQuality'] ?? 'Any'}'),
                Text('Planned recovery: ${v['recovery'] ?? 'Auto'}'),
                Text(
                  v['localOnly'] == true
                      ? 'Locality rule: Local suppliers only (${v['location']})'
                      : 'Locality rule: Open to nearby & cross-city suppliers',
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
          TextButton.icon(
            icon: const Icon(Icons.directions_outlined),
            label: const Text('Open in Maps'),
            onPressed: () {
              Navigator.pop(ctx);
              showDirectionsMenu(v['geo'] as J?, v['location'] as String?);
            },
          ),
          if (isSupply && mine(v) && kg > 0)
            FilledButton.icon(
              icon: const Icon(Icons.person_search_outlined),
              label: const Text('Find buyers'),
              onPressed: () {
                Navigator.pop(ctx);
                run(() async {
                  final res = await send('matchBuyers', {'supplyId': v['id']});
                  if (!mounted) return;
                  await showBuyerMatchesDialog(
                    res['supply'] as J,
                    (res['buyers'] as List).cast<J>(),
                  );
                });
              },
            ),
          if (isSupply &&
              price > 0 &&
              v['hubId'] == null &&
              (cityDemo || !mine(v)) &&
              (buyer || simulation))
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                transact('bid', v);
              },
              child: const Text('Make offer'),
            ),
          if (!isSupply && (cityDemo || !mine(v)))
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                transact('proposeSale', v);
              },
              child: const Text('Send selling proposal'),
            ),
          if (!isSupply)
            OutlinedButton.icon(
              icon: const Icon(Icons.hub_outlined),
              label: const Text('Match suppliers'),
              onPressed: () {
                Navigator.pop(ctx);
                match(v);
              },
            ),
        ],
      ),
    );
  }
}
