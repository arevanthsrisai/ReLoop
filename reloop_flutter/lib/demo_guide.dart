part of 'main.dart';

extension _DemoGuide on _ExchangeState {
  static const _driverSteps = [
    (
      '1. Check your service area',
      'Set vehicle capacity, supported materials, radius and availability in Profile.',
    ),
    (
      '2. Quote for the route',
      'Review all pickups and the destination. Quote one total fee, then approve once selected. Changes reset approval.',
    ),
    (
      '3. Scan and track costs',
      'Use Trips for pickup and delivery QR codes. Record expenses in Earnings after delivery.',
    ),
  ];
  static const _individualSteps = [
    (
      '1. List or scan materials with AI',
      'Upload a photo when creating a supply listing. Groq Vision suggests a material and condition. Check the suggestions and enter the actual quantity before publishing.',
    ),
    (
      '2. Compare prices & match buyers',
      'ReLoop shows a competitive price range from active listings and automatically recommends matching buyers ranked by your estimated net earnings after transport costs.',
    ),
    (
      '3. Negotiate & complete delivery',
      'Send or accept purchase/selling proposals, choose buyer pickup, supplier delivery or a ReLoop quote, and confirm handover. Your Impact tab counts recovery only after completion.',
    ),
  ];

  static const _collectorSteps = [
    (
      '1. Spot aggregation opportunities',
      'ReLoop groups nearby household supply listings that can together fulfill a bulk industrial demand, showing distance, supplier payouts and expected net earnings.',
    ),
    (
      '2. Choose Transportation or Aggregation',
      'Earn a collection fee as a transporter without buying stock, or buy from multiple suppliers, consolidate the load and sell directly to an industry.',
    ),
    (
      '3. Follow multi-stop routes & track impact',
      'Inspect and adjust your pickup cluster, view the numbered route map with travel distance, confirm pickups and deliveries under Trips, and track net profit under Impact.',
    ),
  ];

  static const _industrySteps = [
    (
      '1. Set up recurring material streams',
      'In Recurring materials & partners, specify what raw materials you regularly need and what factory waste you regularly generate, along with frequency and price.',
    ),
    (
      '2. Connect with compatible partners',
      'ReLoop recommends compatible suppliers, buyers and collectors and lets you establish recurring partnerships through mutual agreement.',
    ),
    (
      '3. Manage bulk supply, demand & orders',
      'Post bulk demand requests or surplus supply, negotiate offers, approve transporter quotes and track verified material recovery in Impact.',
    ),
  ];

  bool get showDemoGuide => simulation || judging;

  String pageHelp(String heading) => switch (heading) {
    'Supply' => 'List material to sell, donate or request pickup. A clear photo can fill in the details. Check the weight and price, then use My posts to find buyers.',
    'Opportunities' when isTransporter =>
      'Quote for compatible loads and approve the selected price.',
    'Trips' when isTransporter =>
      'Scan each pickup and then delivery. You never own the material.',
    'Earnings' => 'Record costs on completed trips to see your net earnings.',
    'Demand' => 'Each request shows what a buyer needs. Compare the unit and price before proposing a sale. Use Map view to check the pickup area, or Request material to post your own need.',
    'Opportunities' => 'Compare estimated earnings with distance. Inspect a cluster and check each stop before requesting consent. Transportation pays a fee; aggregation means buying the stock first.',
    'Trips' =>
      isCollector
          ? 'Offer transport with your available capacity. Scan each supplier’s pickup QR, then scan the buyer’s delivery QR. Check the amount before confirming.'
          : 'Compare where vehicles start and finish, then check the spare capacity and detour. A route is an offer of transport, not a confirmed booking.',
    'Orders' => 'Open an order to check its stops. Suppliers show pickup codes and buyers show delivery codes. The person moving the material scans. For direct pickup or delivery, one exchange completes both steps. A delivery alone does not count as recovery.',
    'Impact' =>
      isCollector
          ? 'Compare completed trips with estimated earnings in Opportunities. Transport fees and resale proceeds represent different ways of earning.'
          : 'Compare delivered weight with confirmed recovery. Open the material passport on an order to trace its journey. Demo totals are illustrative.',
    _ => 'Use the controls below to explore this demo without changing the live market.',
  };

  void restartDemoGuide() {
    shell.currentState?.select(0);
    updateState(() {
      _demoGuideDismissed = false;
      _demoGuideStep = 0;
    });
  }

  Widget demoTip(String title, String explanation) {
    if (!showDemoGuide) return const SizedBox.shrink();
    return Tooltip(
      message: explanation,
      child: IconButton(
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        icon: Icon(
          Icons.help_outline,
          size: 18,
          color: context.accent.withValues(alpha: 0.8),
        ),
        tooltip: title,
        onPressed: () {
          showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              scrollable: true,
              title: Row(
                children: [
                  Icon(
                    Icons.lightbulb_outline,
                    color: context.accent,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(title, style: const TextStyle(fontSize: 17)),
                  ),
                ],
              ),
              content: Text(explanation),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Got it'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget demoWalkthroughBanner() {
    if (!showDemoGuide || _demoGuideDismissed) return const SizedBox.shrink();
    final role = '${user['role'] ?? 'Household'}';
    final steps = isTransporter
        ? _driverSteps
        : role == 'Collector'
        ? _collectorSteps
        : role == 'Industry'
        ? _industrySteps
        : _individualSteps;
    final idx = _demoGuideStep.clamp(0, steps.length - 1);
    final current = steps[idx];

    return Card(
      color: context.soft,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.explore_outlined, size: 18, color: context.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Demo Guide (${role == 'Household' ? 'Individual' : role}) · Step ${idx + 1} of ${steps.length}',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: context.accent,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () =>
                      updateState(() => _demoGuideDismissed = true),
                  child: const Text('Skip'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              current.$1,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
            const SizedBox(height: 4),
            Text(current.$2, style: const TextStyle(fontSize: 13.5)),
            const SizedBox(height: 10),
            Row(
              children: [
                if (idx > 0)
                  TextButton(
                    onPressed: () =>
                        updateState(() => _demoGuideStep = idx - 1),
                    child: const Text('Back'),
                  ),
                const Spacer(),
                if (idx < steps.length - 1)
                  FilledButton.tonal(
                    onPressed: () =>
                        updateState(() => _demoGuideStep = idx + 1),
                    child: const Text('Next tip'),
                  )
                else
                  FilledButton(
                    onPressed: () =>
                        updateState(() => _demoGuideDismissed = true),
                    child: const Text('Finish guide'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
