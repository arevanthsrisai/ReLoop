import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:reloop_client/reloop_client.dart';
import 'package:image_picker/image_picker.dart';

import 'brand.dart';
import 'transfer_qr.dart';
import 'camera_stub.dart' if (dart.library.js_interop) 'camera_web.dart';
import 'city_stub.dart' if (dart.library.js_interop) 'city_web.dart';
part 'workflows.dart';
part 'circularity.dart';
part 'operations.dart';
part 'handover.dart';
part 'hubs.dart';
part 'discover.dart';
part 'collector.dart';
part 'recurring.dart';
part 'location.dart';
part 'profile.dart';
part 'freight.dart';
part 'demo_guide.dart';
part 'listing_detail.dart';

const qualities = ['Mixed', 'Sorted', 'Ready'];
const methods = [
  'Reuse',
  'Repair',
  'Remanufacture',
  'Recycle',
  'Refurbish',
  'Dispose',
];

typedef J = Map<String, dynamic>;
const kinds = [
  'Floral Waste',
  'Agricultural Waste',
  'Waste Oils',
  'Textiles',
  'Plastics',
  'Paper & Cardboard',
  'E-Waste',
  'Metals',
  'Glass',
  'Wood Waste',
  'Construction Waste',
  'Need Repairs',
  'Industrial Byproducts',
  'Miscellaneous',
];
String categoryOf(dynamic material) =>
    const {
      'PET': 'Plastics',
      'HDPE': 'Plastics',
      'Plastic': 'Plastics',
      'Paper': 'Paper & Cardboard',
      'Cardboard': 'Paper & Cardboard',
      'Metal': 'Metals',
      'Steel': 'Metals',
      'Aluminium': 'Metals',
      'Reusable': 'Need Repairs',
      'Reusable Goods': 'Need Repairs',
      'Wood': 'Wood Waste',
      'Other': 'Miscellaneous',
    }[material] ??
    (kinds.contains(material) ? material as String : 'Miscellaneous');
void main() => runApp(const ReLoopApp());

class ReLoopApp extends StatefulWidget {
  const ReLoopApp({super.key, this.home = const Exchange()});
  final Widget home;
  @override
  State<ReLoopApp> createState() => _ReLoopAppState();
}

class _ReLoopAppState extends State<ReLoopApp> {
  final light = loopTheme(), dark = loopTheme(Brightness.dark);
  late ThemeMode mode =
      ThemeMode.values.asNameMap()[readAppearance()] ?? ThemeMode.system;
  void select(ThemeMode value) {
    if (mode == value) return;
    storeAppearance(value.name);
    setState(() => mode = value);
  }

  @override
  Widget build(BuildContext context) => Appearance(
    mode: mode,
    select: select,
    child: MaterialApp(
      title: 'ReLoop',
      theme: light,
      darkTheme: dark,
      themeMode: mode,
      themeAnimationDuration: Duration.zero,
      debugShowCheckedModeBanner: false,
      home: widget.home,
    ),
  );
}

class Exchange extends StatefulWidget {
  const Exchange({super.key, this.exchange, this.pickPhoto});
  final Future<XFile?> Function(ImageSource)? pickPhoto;
  final Future<J> Function(String, J)? exchange;
  @override
  State<Exchange> createState() => _ExchangeState();
}

class _ExchangeState extends State<Exchange> {
  final shell = GlobalKey<LoopShellState>();
  J examples = {};
  bool loadingExamples = false;
  void refreshExamples([bool loading = false]) =>
      setState(() => loadingExamples = loading);
  void updateState(VoidCallback fn) => setState(fn);
  Client? api;
  String token = '', filter = 'All', role = 'Household';
  String hubFilter = '';
  final myPostTabs = <String>{};
  final pages = <String, int>{};

  List<Widget> paged<T>(
    String name,
    Iterable<T> source,
    Widget Function(T) item, {
    bool columns = false,
  }) {
    const size = 12;
    final rows = source.toList(growable: false);
    final page = (pages[name] ?? 0).clamp(
      0,
      rows.isEmpty ? 0 : (rows.length - 1) ~/ size,
    );
    final first = page * size;
    final cards = rows.skip(first).take(size).map(item).toList();
    final end = first + cards.length;
    Widget controls() => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          IconButton(
            tooltip: 'Previous page',
            onPressed: page == 0
                ? null
                : () => setState(() => pages[name] = page - 1),
            icon: const Icon(Icons.chevron_left),
          ),
          Semantics(
            liveRegion: true,
            child: Text(
              '${first + 1}–$end of ${rows.length}',
              style: TextStyle(
                color: context.accent,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Next page',
            onPressed: end == rows.length
                ? null
                : () => setState(() => pages[name] = page + 1),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
    return [
      if (rows.length > size) controls(),
      ...columns ? responsiveRows(cards) : cards,
    ];
  }

  Widget modeAction(String label, IconData icon, VoidCallback activate) {
    final width = MediaQuery.sizeOf(context).width;
    if (MediaQuery.textScalerOf(context).scale(14) > 18 && width < 620) {
      return IconButton(tooltip: label, onPressed: activate, icon: Icon(icon));
    }
    return TextButton(
      style: width < 440
          ? TextButton.styleFrom(
              minimumSize: const Size(44, 48),
              padding: const EdgeInsets.symmetric(horizontal: 6),
            )
          : null,
      onPressed: activate,
      child: Text(label),
    );
  }

  final searches = <String, String>{};
  int searchEpoch = 0;
  bool _demoGuideDismissed = false;
  int _demoGuideStep = 0;
  void resetFilters() {
    searchEpoch++;
    searches.clear();
    pages.clear();
    filter = 'All';
    marketSort.clear();
    marketKinds.clear();
    orderFilter = 'All';
    collectorError = false;
    collectorSort = 'Profitability';
    collectorData = null;
    mappedTabs.clear();
    mapSelections.clear();
    hubFilter = '';
    myPostTabs.clear();
  }

  final marketSort = <String, String>{}, marketKinds = <String, String>{};
  String orderFilter = 'All';
  bool collectorError = false;
  String collectorSort = 'Profitability';
  J? collectorData;
  bool loadingOpportunities = false;
  final mappedTabs = <String>{};
  final mapSelections = <String, J?>{};
  J? regGeo;
  final registrationForm = GlobalKey<FormState>();
  J registrationFleet = _fleet({});
  int collectorView = 0;
  bool register = false, busy = false, demo = false;
  J state = {};
  bool live = false;
  bool get cityDemo => state['cityDemo'] == true;
  bool get simulation => demo || cityDemo;
  bool get judging => state['judging'] == true;
  bool get legacyPetPractice =>
      demo &&
          (state['demands'] as List? ?? []).any(
            (d) => d['round'] != null || d['name'] == 'DEMO • River Polymers',
          ) ||
      demo && state['legacyPetPractice'] == true;
  bool get isIndividual => user['role'] == 'Household' && !legacyPetPractice;
  bool get isCollector => user['role'] == 'Collector' && !legacyPetPractice;
  bool get isTransporter => user['role'] == 'Transporter';
  bool get buyer => [
    'Collector',
    'Household',
    'Commercial',
    'Industry',
    'Recycler',
    'Aggregator',
    'Manufacturer',
    'Repairer',
  ].contains(user['role']);
  bool get carrier => [
    'Transporter',
    'Collector',
    'Municipal',
    'Aggregator',
  ].contains(user['role']);
  final email = TextEditingController(),
      password = TextEditingController(),
      name = TextEditingController(),
      city = TextEditingController();
  J get user => state['user'];
  @override
  void dispose() {
    for (final c in [email, password, name, city]) {
      c.dispose();
    }
    api?.close();
    super.dispose();
  }

  Future<J> send(String action, [J data = const {}]) async {
    final payload = {
      'token': token,
      'demo': demo,
      'live': live,
      if (cityDemo) 'cityDemo': true,
      ...data,
    };
    if (widget.exchange != null) return widget.exchange!(action, payload);
    if (api == null) {
      var host = const String.fromEnvironment('API_URL');
      if (host.isEmpty) {
        final res = await http.get(Uri.base.resolve('/config.json'));
        host = jsonDecode(res.body)['apiUrl'];
      }
      api = Client(
        host.endsWith('/') ? host : '$host/',
        connectionTimeout: const Duration(seconds: 85),
      );
    }
    final result = jsonDecode(
      await api!.market.exchange(action, jsonEncode(payload)),
    );
    if (result['error'] == 'Sign in again' && mounted) {
      setState(forget);
    }
    if (result['error'] != null) throw FormatException(result['error']);
    return result;
  }

  void note(String msg) {
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> run(Future<void> Function() fn) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await fn();
    } on FormatException catch (e) {
      note(e.message);
    } catch (_) {
      note('Connection failed. Please retry.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> update(String a, [J data = const {}]) => run(() async {
    while (true) {
      try {
        state = await send(a, data);
        break;
      } on FormatException {
        rethrow;
      } catch (_) {
        if (!data.containsKey('requestId') || !mounted) rethrow;
        final retry = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            scrollable: true,
            title: const Text('Publication not confirmed'),
            content: const Text(
              'The connection was interrupted. Retry the same post without creating a duplicate.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Close'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Retry post'),
              ),
            ],
          ),
        );
        if (!mounted || retry != true) return;
      }
    }
    final confirmation = switch (a) {
      'cancel' => 'Order cancelled.',
      'dispute' => 'Dispute opened.',
      'failPickup' => 'Pickup reported as failed.',
      'reject' => 'Delivery rejected.',
      'reschedule' => 'Pickup rescheduled.',
      'markRead' => 'Notifications read.',
      'createHub' => 'Collection hub created.',
      'joinHub' => 'Lot added to hub.',
      'leaveHub' => 'Lot removed from hub.',
      'combine' => 'Requests combined.',
      'bid' => 'Request sent. Check Offers for the reply.',
      'claimPickup' =>
        isCollector
            ? 'Pickup accepted. Open Trips for the handoff.'
            : 'Pickup accepted. Open Orders for the handoff.',
      'requestTransport' =>
        'Request sent. Review approvals under Transport agreements.',
      'freightApprove' =>
        'Approval recorded. Check the agreement or confirmed order.',
      'freightQuote' => 'Quote sent.',
      'recordExpense' => 'Expenses saved.',
      'accept' => 'Order booked. See Orders for pickup.',
      'pickup' => 'Pickup confirmed. The buyer can now confirm delivery.',
      'deliver' => 'Delivery confirmed. Record recovery in Orders.',
      'recover' => 'Recovery recorded. See Impact for the updated passport.',
      'supply' || 'demand' || 'trip' => 'Post published.',
      'decideOffer' =>
        data['shortlist'] == true ? 'Offer shortlisted.' : 'Offer declined.',
      _ => null,
    };
    if (confirmation != null) note(confirmation);
    if (mounted && isCollector && a != 'snapshot') {
      await loadCollectorOpportunities();
    }
  });
  Widget field(
    TextEditingController c,
    String label, {
    bool secret = false,
    bool numeric = false,
    ValueChanged<String>? onChanged,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextField(
      controller: c,
      onChanged: onChanged,
      obscureText: secret,
      keyboardType: numeric ? TextInputType.number : TextInputType.text,
      decoration: InputDecoration(labelText: label),
    ),
  );
  Widget dropdown(
    List<String> names,
    String value,
    String label,
    ValueChanged<String> change,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: DropdownButtonFormField<String>(
      key: ValueKey('$label$value'),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final v in names) DropdownMenuItem(value: v, child: Text(v)),
      ],
      onChanged: (v) => change(v!),
    ),
  );
  Widget title(String t) => Semantics(
    header: true,
    child: Text(
      t,
      style: TextStyle(
        fontSize: 28,
        fontWeight: FontWeight.w800,
        letterSpacing: -.8,
        color: context.accent,
      ),
    ),
  );
  String authError = '', group = 'Individual / Household';
  bool visible = false;
  static const groups = {
    'Individual / Household': ['Household'],
    'Business / Industry': [
      'Industry',
      'Commercial',
      'Manufacturer',
      'Recycler',
      'Repairer',
      'Aggregator',
    ],
    'Collector / Logistics': ['Collector', 'Municipal'],
    'Transporter': ['Transporter'],
  };
  @override
  void initState() {
    super.initState();
    token = readSession();
    if (token.isNotEmpty) enterMarket();
  }

  void forget() {
    examples = {};
    loadingExamples = false;
    token = '';
    storeSession('');
    state = {};
    password.clear();
    name.clear();
    city.clear();
    registrationFleet = _fleet({});
    regGeo = null;
    collectorView = 0;
    register = demo = live = visible = false;
    group = groups.keys.first;
    role = 'Household';
    authError = '';
    resetFilters();
  }

  Future<void> signOut() => run(() async {
    try {
      await send('logout');
    } finally {
      forget();
      email.clear();
    }
  });
  Future<void> enterMarket() async {
    if (busy) return;
    setState(() {
      busy = true;
      authError = '';
    });
    try {
      if (register &&
          token.isEmpty &&
          role == 'Transporter' &&
          registrationForm.currentState?.validate() != true) {
        throw const FormatException(
          'Complete your vehicle and service details.',
        );
      }
      final onboardIndustry = token.isEmpty && register && role == 'Industry';
      if (token.isEmpty) {
        final result = await send(register ? 'register' : 'login', {
          'email': email.text.trim().toLowerCase(),
          'password': password.text,
          if (register) ...{
            'name': name.text.trim(),
            'role': role,
            'location': city.text.trim(),
            if (role == 'Transporter') ...{
              ...registrationFleet,
              'rate': registrationFleet['rate'] ?? 0,
            },
            if (role == 'Industry')
              'preferredTransport':
                  registrationFleet['preferredTransport'] ?? 'Buyer pickup',
            'geo': ?regGeo,
          },
        });
        token = result['token'];
        storeSession(token);
        password.clear();
        visible = false;
      }
      final current = await send('snapshot', {'live': true});
      if (!mounted) return;
      state = current;
      live = current['host'] == true && !judging;
      if (current['locked'] == false && publicMarket) fetchExamples();
      if (onboardIndustry) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) openRecurring();
        });
      }
    } on FormatException catch (e) {
      if (e.message == 'Sign in again') {
        forget();
        authError = 'Your session ended. Please sign in again.';
      } else if (e.message == 'Email already registered') {
        register = false;
        authError = 'You already have an account. Sign in with your password.';
      } else {
        authError = e.message;
      }
    } catch (_) {
      authError = token.isNotEmpty
          ? 'Signed in, but the marketplace could not load. Retry without signing in again.'
          : 'Could not connect. Check your connection and try again.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void openRecurring() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RecurringPage(
          uid: user['id'],
          send: send,
          preferredTransport: user['preferredTransport'],
        ),
      ),
    );
  }

  Widget loginFields() => AutofillGroup(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (token.isEmpty) ...[
          title(register ? 'Create your account' : 'Welcome back'),
          const SizedBox(height: 16),
          if (register) ...[
            field(name, 'Name or organisation'),
            field(city, 'City'),
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.map_outlined),
                label: Text(
                  regGeo != null
                      ? 'Location pinned (${formatGeoLabel(regGeo!)})'
                      : 'Pick on map / GPS',
                ),
                onPressed: () async {
                  final picked = await pickLocationDialog(
                    initialGeo: regGeo,
                    initialCity: city.text,
                  );
                  if (picked != null && mounted) {
                    setState(() {
                      regGeo = picked['geo'] as J;
                      city.text = picked['label'] as String;
                    });
                  }
                },
              ),
            ),
            dropdown(
              groups.keys.toList(),
              group,
              'Account type',
              (v) => setState(() {
                group = v;
                role = groups[v]!.first;
              }),
            ),
            if (groups[group]!.length > 1)
              dropdown(
                groups[group]!,
                role,
                'Speciality',
                (v) => setState(() => role = v),
              ),
            if (role == 'Transporter')
              Form(
                key: registrationForm,
                child: _fleetFields(registrationFleet, register: true),
              ),
            if (role == 'Industry')
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: _preference(registrationFleet),
              ),
          ],
          TextField(
            controller: email,
            autocorrect: false,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.username, AutofillHints.email],
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Email'),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: password,
            autocorrect: false,
            enableSuggestions: false,
            obscureText: !visible,
            autofillHints: [
              register ? AutofillHints.newPassword : AutofillHints.password,
            ],
            onSubmitted: (_) => enterMarket(),
            decoration: InputDecoration(
              labelText: 'Password',
              helperText: register ? '8–64 characters' : null,
              suffixIcon: IconButton(
                tooltip: visible ? 'Hide password' : 'Show password',
                icon: Icon(
                  visible
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
                onPressed: () => setState(() => visible = !visible),
              ),
            ),
          ),
        ] else
          title('Opening your marketplace'),
        if (authError.isNotEmpty)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                authError,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: busy ? null : enterMarket,
          child: Text(
            busy
                ? (token.isNotEmpty
                      ? 'Loading marketplace…'
                      : register
                      ? 'Creating account…'
                      : 'Signing in…')
                : token.isNotEmpty
                ? 'Retry loading'
                : register
                ? 'Create account'
                : 'Sign in',
          ),
        ),
        TextButton(
          onPressed: busy
              ? null
              : token.isNotEmpty
              ? signOut
              : () => setState(() {
                  register = !register;
                  authError = '';
                  visible = false;
                }),
          child: Text(
            token.isNotEmpty
                ? 'Sign out'
                : register
                ? 'Already registered? Sign in'
                : 'Create an account',
          ),
        ),
      ],
    ),
  );
  Widget auth() => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ColoredBox(
                    color: forest,
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Icon(Icons.all_inclusive, size: 42, color: mint),
                              SizedBox(width: 10),
                              Text(
                                'ReLoop',
                                style: TextStyle(
                                  fontSize: 30,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                ),
                              ),
                              IconTheme(
                                data: IconThemeData(color: Colors.white),
                                child: ThemePicker(),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Sell reusable materials, find local buyers and share the cost of collection.',
                            style: TextStyle(color: mint, fontSize: 16),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: loginFields(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  Future<void> create(
    String type, {
    bool guided = false,
    bool photo = false,
    String purpose = 'Sell',
    String? material,
    J? scanDraft,
    String? draftImage,
    Uint8List? draftBytes,
  }) async {
    final trip = type == 'trip', supply = type == 'supply';
    final loc = TextEditingController(
          text: cityDemo ? 'Hyderabad' : user['location'],
        ),
        origin = TextEditingController(
          text: cityDemo ? 'Hyderabad' : user['location'],
        ),
        kg = TextEditingController(text: guided ? '5' : null),
        price = TextEditingController(text: guided ? '24' : null),
        km = TextEditingController(),
        desc = TextEditingController(),
        listingTitle = TextEditingController(),
        subtype = TextEditingController(),
        condition = TextEditingController(),
        recovery = TextEditingController();
    final hub = TextEditingController(), delivery = TextEditingController();
    final packaging = TextEditingController(),
        storageConditions = TextEditingController(),
        moisture = TextEditingController(),
        handlingRequirements = TextEditingController(),
        materialSource = TextEditingController();
    final details = GlobalKey<FormState>();
    final extra = <String, dynamic>{};
    final deliveryTerms = _Terms({
      'deliveryMethod': user['preferredTransport'],
    });
    String mat = material == null ? 'Plastics' : categoryOf(material),
        msg = '',
        cadence = 'Once';
    bool scanning = false,
        localOnly = false,
        categoryEdited = false,
        negotiable = true;
    final scanQueue = <J>[];
    final observationInputs = <String, TextEditingController>{};
    final aiFields = {
      'listingTitle': listingTitle,
      'description': desc,
      'probableSubtype': subtype,
      'visibleCondition': condition,
    };
    final suggested = <String, String>{};
    String? cachedImage;
    List<J>? cachedItems;
    J? currentScanItem = scanDraft;
    String? activeInsightKey;
    bool loadingInsight = false;
    String insightError = '';
    final insightCache = <String, J>{};
    String? previewB64 = draftBytes == null ? null : base64Encode(draftBytes);
    String sellingUnit = 'kg';
    bool unitEdited = false;
    void applyItem(J item) {
      if (!unitEdited &&
          !guided &&
          ['kg', 'pieces', 'litres'].contains(item['recommendedUnit'])) {
        sellingUnit = item['recommendedUnit'];
      }
      for (final e in suggested.entries.toList()) {
        if (!item.containsKey(e.key)) {
          final c = aiFields[e.key] ?? observationInputs[e.key];
          if (c?.text == e.value) c?.clear();
          suggested.remove(e.key);
        }
      }
      if (!categoryEdited && kinds.contains(item['materialCategory'])) {
        mat = item['materialCategory'];
      }
      for (final entry in item.entries) {
        if (entry.key == 'materialCategory' ||
            entry.key == 'recommendedUnit' ||
            entry.value is! String) {
          continue;
        }
        final c =
            aiFields[entry.key] ??
            observationInputs.putIfAbsent(
              entry.key,
              () => TextEditingController(),
            );
        if (c.text == (suggested[entry.key] ?? '')) {
          c.text = entry.value;
          suggested[entry.key] = c.text;
        }
      }
    }

    if (scanDraft != null) applyItem(scanDraft);
    String grade = supply ? 'Mixed' : 'Any', plan = 'Auto';
    Uint8List? previewBytes = draftBytes;
    String? uploadedImage = draftImage;
    String scanStage = '';
    double? uploadProgress;

    final extraPhotos = <Uint8List>[];
    final uploadedImageIds = <int>[];
    J? itemGeo = user['geo'] is J ? J.from(user['geo'] as J) : null;

    J? priceGuide;
    var guideKey = '';
    var dialogOpen = true;
    Future<void> loadGuide(StateSetter refresh) async {
      if (!supply || purpose != 'Sell') return;
      final nextKey = '$mat|$sellingUnit|$grade|${loc.text.trim()}';
      if (guideKey == nextKey) return;
      guideKey = nextKey;
      try {
        final res = await send('priceGuide', {
          'unit': sellingUnit,
          'material': mat,
          'quality': grade,
          'location': loc.text.trim(),
        });
        if (dialogOpen && mounted && guideKey == nextKey) {
          refresh(() => priceGuide = res);
        }
      } catch (_) {}
    }

    Future<void> scan(
      BuildContext ctx,
      StateSetter refresh,
      ImageSource source, {
      bool append = false,
    }) async {
      refresh(() {
        scanning = true;
        scanStage = 'Choose a clear photo';
        uploadProgress = null;
      });
      try {
        final f = widget.pickPhoto != null
            ? await widget.pickPhoto!(source)
            : await ImagePicker().pickImage(source: source);
        if (!ctx.mounted || f == null) return;
        final rawBytes = await f.readAsBytes();
        if (rawBytes.length > 50 * 1024 * 1024) {
          throw const FormatException('Use a photo under 50 MB.');
        }
        final bytes = base64Encode(rawBytes);
        if (!ctx.mounted) return;
        final mime = f.mimeType ?? 'image/jpeg';
        refresh(() {
          scanStage = 'Uploading photo…';
          if (!append || previewBytes == null) {
            applyItem(const {});
            if (!categoryEdited) {
              mat = material == null ? 'Plastics' : categoryOf(material);
            }
            if (!unitEdited) sellingUnit = 'kg';
            previewBytes = rawBytes;
            previewB64 = bytes;
            extraPhotos.clear();
            uploadedImage = null;
            scanQueue.clear();
            msg = '';
            uploadedImageIds.clear();
            currentScanItem = null;
            activeInsightKey = null;
            insightError = '';
          } else if (extraPhotos.length < 2) {
            extraPhotos.add(rawBytes);
          }
        });
        try {
          J up;
          if (bytes.length <= 240000) {
            up = await send('uploadImage', {'image': bytes, 'mime': mime});
          } else {
            const chunkSize = 240000;
            final total = (bytes.length / chunkSize).ceil();
            final uploadId = '${DateTime.now().microsecondsSinceEpoch}';
            for (var i = 0; i < total; i++) {
              if (!ctx.mounted) return;
              refresh(() {
                uploadProgress = i / total;
                scanStage = 'Uploading photo · ${(100 * i / total).round()}%';
              });
              final start = i * chunkSize;
              final end = (start + chunkSize).clamp(0, bytes.length);
              await send('uploadImageChunk', {
                'uploadId': uploadId,
                'index': i,
                'total': total,
                'data': bytes.substring(start, end),
              });
            }
            up = await send('uploadImageFinish', {
              'uploadId': uploadId,
              'mime': mime,
            });
          }
          if (ctx.mounted && up['image'] is String) {
            refresh(() {
              uploadedImage ??= up['image'] as String;

              if (up['imageId'] is int &&
                  !uploadedImageIds.contains(up['imageId'])) {
                uploadedImageIds.add(up['imageId'] as int);
              }
            });
          }
        } catch (_) {
          if (append && extraPhotos.isNotEmpty) {
            extraPhotos.removeLast();
            throw const FormatException(
              'Could not save this angle. Your previous photos are still attached.',
            );
          }
        }
        if (!ctx.mounted) return;
        refresh(() {
          uploadProgress = null;
          scanStage = 'Groq is checking the material and condition…';
        });
        final List<J> items;
        if (cachedImage == bytes && cachedItems != null && !append) {
          items = cachedItems!;
        } else {
          final result = await send(
            'scan',
            uploadedImageIds.isNotEmpty
                ? {'imageIds': uploadedImageIds}
                : {'image': bytes, 'mime': mime},
          );
          items = (result['items'] as List)
              .cast<J>()
              .where(
                (item) =>
                    item['materialCategory'] != 'Unknown' &&
                    item['listingTitle'] != 'Unknown',
              )
              .toList();
          cachedImage = append ? null : bytes;
          cachedItems = items;
        }
        if (!ctx.mounted) return;
        if (items.isEmpty) {
          msg = 'No identifiable material. Enter details manually.';
          return;
        }
        final selected = <int>{0};
        if (items.length > 1) {
          final ok = await showDialog<bool>(
            context: ctx,
            builder: (c) => StatefulBuilder(
              builder: (c, change) => AlertDialog(
                title: const Text('Select listing drafts'),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < items.length; i++)
                        CheckboxListTile(
                          title: Text(items[i]['listingTitle']),
                          value: selected.contains(i),
                          onChanged: (v) => change(() {
                            if (v == true) {
                              selected.add(i);
                            } else {
                              selected.remove(i);
                            }
                          }),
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
                    onPressed: selected.isEmpty
                        ? null
                        : () => Navigator.pop(c, true),
                    child: const Text('Review drafts'),
                  ),
                ],
              ),
            ),
          );
          if (ok != true || !ctx.mounted) return;
        }
        final picks = selected.map((i) => items[i]).toList();
        currentScanItem = picks.first;
        applyItem(picks.first);
        scanQueue
          ..clear()
          ..addAll(picks.skip(1));
        msg =
            'Source: Groq · Check the suggestions and enter the actual quantity.${picks.length > 1 ? ' Review and publish each of the ${picks.length} drafts separately.' : ''}';
      } on FormatException catch (e) {
        msg = e.message;
      } catch (_) {
        msg = 'Could not classify this photo. Select the material manually.';
      } finally {
        if (ctx.mounted) refresh(() => scanning = false);
      }
    }

    const insightChips = <(String, String)>[
      ('what_is_this', 'What is this?'),
      ('what_can_i_do', 'What can I do with it?'),
      ('who_can_use', 'Who can use this?'),
      ('how_to_prepare', 'How should I prepare it?'),
      ('is_valuable', 'Is it valuable?'),
      ('is_safe', 'Is it safe to handle?'),
      ('what_next', 'What should I do next?'),
    ];

    String insightCacheKey(String qKey) {
      final imgSig = uploadedImageIds.isNotEmpty
          ? uploadedImageIds.join(',')
          : (previewB64?.hashCode.toString() ?? 'none');
      return '$imgSig:$qKey:$mat';
    }

    Future<void> askInsight(
      BuildContext ctx,
      StateSetter refresh,
      String qKey,
    ) async {
      if (loadingInsight || previewBytes == null) return;
      final key = insightCacheKey(qKey);
      if (insightCache.containsKey(key)) {
        refresh(() {
          activeInsightKey = qKey;
          insightError = '';
        });
        return;
      }
      refresh(() {
        loadingInsight = true;
        activeInsightKey = qKey;
        insightError = '';
      });
      try {
        final analysis = <String, dynamic>{
          ...?currentScanItem,
          'materialCategory': mat,
          if (listingTitle.text.trim().isNotEmpty)
            'listingTitle': listingTitle.text.trim(),
          if (desc.text.trim().isNotEmpty) 'description': desc.text.trim(),
          'recommendedUnit': sellingUnit,
        };
        final res = await send('imageInsight', {
          'questionKey': qKey,
          if (uploadedImageIds.isNotEmpty)
            'imageIds': uploadedImageIds
          else
            'image': ?previewB64,
          'analysis': analysis,
        });
        if (!ctx.mounted) return;
        refresh(() {
          insightCache[key] = res;
          insightError = '';
        });
      } on FormatException catch (e) {
        if (ctx.mounted) refresh(() => insightError = e.message);
      } catch (_) {
        if (ctx.mounted) {
          refresh(() => insightError = 'AI insights unavailable right now.');
        }
      } finally {
        if (ctx.mounted) refresh(() => loadingInsight = false);
      }
    }

    final data = await showDialog<J>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          loadGuide(refresh);
          return AlertDialog(
            scrollable: true,
            title: Text(
              trip
                  ? 'Offer transport'
                  : supply
                  ? (photo ? 'Identify item' : 'List material')
                  : 'Request material',
            ),
            content: SizedBox(
              width: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (supply) ...[
                    Text(
                      'Photo identification',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                        color: context.accent,
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.camera_alt_outlined),
                      label: const Text('Take photo'),
                      onPressed: scanning
                          ? null
                          : () => scan(ctx, refresh, ImageSource.camera),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Scan a photo'),
                      onPressed: scanning
                          ? null
                          : () => scan(ctx, refresh, ImageSource.gallery),
                    ),
                    if (previewBytes != null) ...[
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          onTap: () => showMemoryImage(
                            previewBytes!,
                            title: listingTitle.text.trim().isNotEmpty
                                ? listingTitle.text.trim()
                                : mat,
                          ),
                          child: Image.memory(
                            previewBytes!,
                            height: 180,
                            width: double.infinity,
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) => Padding(
                              padding: EdgeInsets.all(16),
                              child: Icon(
                                Icons.image_outlined,
                                size: 48,
                                color: context.accent,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        children: [
                          TextButton.icon(
                            icon: const Icon(Icons.zoom_in),
                            label: const Text('Enlarge'),
                            onPressed: () => showMemoryImage(
                              previewBytes!,
                              title: listingTitle.text.trim().isNotEmpty
                                  ? listingTitle.text.trim()
                                  : mat,
                            ),
                          ),
                          TextButton.icon(
                            icon: const Icon(Icons.swap_horiz),
                            label: const Text('Replace'),
                            onPressed: scanning
                                ? null
                                : () => scan(ctx, refresh, ImageSource.gallery),
                          ),
                          if (extraPhotos.length < 2 &&
                              uploadedImageIds.isNotEmpty)
                            TextButton.icon(
                              icon: const Icon(Icons.add_a_photo_outlined),
                              label: const Text('Add angle'),
                              onPressed: scanning
                                  ? null
                                  : () => scan(
                                      ctx,
                                      refresh,
                                      ImageSource.gallery,
                                      append: true,
                                    ),
                            ),
                          TextButton.icon(
                            icon: const Icon(Icons.delete_outline),
                            label: const Text('Remove'),
                            onPressed: scanning
                                ? null
                                : () => refresh(() {
                                    previewBytes = null;
                                    previewB64 = null;
                                    extraPhotos.clear();
                                    uploadedImage = null;
                                    scanQueue.clear();
                                    msg = '';
                                    uploadedImageIds.clear();
                                    cachedImage = null;
                                    cachedItems = null;
                                    currentScanItem = null;
                                    activeInsightKey = null;
                                    insightError = '';
                                  }),
                          ),
                        ],
                      ),
                      if (extraPhotos.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Wrap(
                            spacing: 8,
                            children: [
                              for (final pBytes in extraPhotos)
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: InkWell(
                                    onTap: () => showMemoryImage(pBytes),
                                    child: Image.memory(
                                      pBytes,
                                      width: 56,
                                      height: 56,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) =>
                                          const Icon(Icons.image_outlined),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                    if (scanning) ...[
                      LinearProgressIndicator(value: uploadProgress),
                      Semantics(liveRegion: true, child: Text(scanStage)),
                    ],
                    const Text(
                      'Optional · Up to 50 MB per photo. Groq analyses your photos. Keep personal details out of frame.',
                    ),
                    if (msg.isNotEmpty)
                      Semantics(
                        liveRegion: true,
                        child: Container(
                          margin: const EdgeInsets.only(top: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: msg.startsWith('Source:')
                                ? context.soft
                                : context.cautionSurface,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(msg),
                        ),
                      ),
                    if (!scanning &&
                        previewBytes != null &&
                        uploadedImage == null)
                      Text(
                        'Photo not saved. Replace it to retry, or publish without a photo.',
                        style: TextStyle(color: context.caution),
                      ),
                    if (previewBytes != null && !scanning) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: context.soft,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: context.palette.outlineVariant,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.auto_awesome_outlined,
                                  size: 18,
                                  color: context.accent,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'AI Image Insights',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: context.accent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              currentScanItem != null
                                  ? '${currentScanItem!['listingTitle'] ?? mat} · ${currentScanItem!['materialCategory'] ?? mat}${currentScanItem!['visibleCondition'] != null ? ' · ${currentScanItem!['visibleCondition']}' : ''}'
                                  : 'Photo attached · Select a question below to inspect this material.',
                              style: Theme.of(ctx).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final (qKey, qLabel) in insightChips)
                                  ChoiceChip(
                                    label: Text(qLabel),
                                    selected: activeInsightKey == qKey,
                                    onSelected: loadingInsight
                                        ? null
                                        : (_) => askInsight(ctx, refresh, qKey),
                                  ),
                              ],
                            ),
                            if (loadingInsight) ...[
                              const SizedBox(height: 10),
                              const LinearProgressIndicator(),
                            ],
                            if (insightError.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text(
                                insightError,
                                style: TextStyle(color: context.caution),
                              ),
                            ],
                            if (!loadingInsight &&
                                activeInsightKey != null &&
                                insightCache[insightCacheKey(
                                      activeInsightKey!,
                                    )] !=
                                    null) ...[
                              const SizedBox(height: 10),
                              Builder(
                                builder: (_) {
                                  final ans =
                                      insightCache[insightCacheKey(
                                        activeInsightKey!,
                                      )]!;
                                  final bullets =
                                      (ans['bullets'] as List? ?? const [])
                                          .whereType<String>()
                                          .toList();
                                  final caution = ans['caution'] as String?;
                                  final actions =
                                      (ans['recommendedActions'] as List? ??
                                              const [])
                                          .whereType<String>()
                                          .toList();
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${ans['summary'] ?? ''}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      for (final b in bullets)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 4,
                                          ),
                                          child: Text('• $b'),
                                        ),
                                      if (caution != null &&
                                          caution.trim().isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 6,
                                          ),
                                          child: Text(
                                            'Caution: $caution',
                                            style: TextStyle(
                                              color: context.caution,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: [
                                          if (actions.contains(
                                            'create_listing',
                                          ))
                                            OutlinedButton.icon(
                                              icon: const Icon(
                                                Icons.edit_note_outlined,
                                                size: 16,
                                              ),
                                              label: const Text(
                                                'Create Listing',
                                              ),
                                              onPressed: () => refresh(() {
                                                purpose = 'Sell';
                                              }),
                                            ),
                                          if (actions.contains('find_buyers'))
                                            OutlinedButton.icon(
                                              icon: const Icon(
                                                Icons.storefront_outlined,
                                                size: 16,
                                              ),
                                              label: const Text('Find Buyers'),
                                              onPressed: () {
                                                Navigator.pop(ctx);
                                                shell.currentState?.select(1);
                                              },
                                            ),
                                          if (actions.contains(
                                            'find_collectors',
                                          ))
                                            OutlinedButton.icon(
                                              icon: const Icon(
                                                Icons.recycling_outlined,
                                                size: 16,
                                              ),
                                              label: const Text(
                                                'Find Collectors',
                                              ),
                                              onPressed: () => refresh(() {
                                                deliveryTerms.mode =
                                                    'Buyer pickup';
                                              }),
                                            ),
                                          if (actions.contains(
                                            'arrange_transport',
                                          ))
                                            OutlinedButton.icon(
                                              icon: const Icon(
                                                Icons.local_shipping_outlined,
                                                size: 16,
                                              ),
                                              label: const Text(
                                                'Arrange Transport',
                                              ),
                                              onPressed: () => refresh(() {
                                                deliveryTerms.mode = 'ReLoop';
                                              }),
                                            ),
                                        ],
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                  ],
                  if (!trip)
                    dropdown(
                      kinds,
                      mat,
                      'Material',
                      (v) => refresh(() {
                        mat = v;
                        categoryEdited = true;
                      }),
                    ),
                  if (supply && !guided) ...[
                    const Text(
                      'What would you like to do?',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final x in const {
                          'Sell': 'Sell',
                          'Donate': 'Donate',
                          'Collect': 'Request pickup',
                        }.entries)
                          ChoiceChip(
                            label: Text(x.value),
                            selected: purpose == x.key,
                            onSelected: (_) => refresh(() => purpose = x.key),
                          ),
                      ],
                    ),
                    if (purpose != 'Sell')
                      Text(
                        purpose == 'Donate'
                            ? 'Offer this material for free. The recipient arranges transport.'
                            : 'Offer this item for free to a collector. Pickup is pending until accepted.',
                      ),
                    Wrap(
                      children: [
                        TextButton(
                          onPressed: () => showBuyers(mat),
                          child: const Text('Interested buyers'),
                        ),
                        TextButton(
                          onPressed: () => showDialog<void>(
                            context: ctx,
                            builder: (c) => AlertDialog(
                              title: Text('Reuse $mat'),
                              content: Text(reuseTip(mat)),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(c),
                                  child: const Text('Close'),
                                ),
                                TextButton(
                                  onPressed: () {
                                    Navigator.pop(c);
                                    refresh(() => purpose = 'Donate');
                                  },
                                  child: const Text('Donate instead'),
                                ),
                              ],
                            ),
                          ),
                          child: const Text('Reuse ideas'),
                        ),
                      ],
                    ),
                  ],
                  if (!trip) ...[
                    dropdown(
                      [if (!supply) 'Any', ...qualities],
                      grade,
                      supply ? 'Material quality' : 'Minimum quality',
                      (v) => refresh(() => grade = v),
                    ),
                    if (!supply) ...[
                      dropdown(
                        ['Auto', ...methods],
                        plan,
                        'Planned recovery',
                        (v) => refresh(() => plan = v),
                      ),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        value: localOnly,
                        onChanged: (v) => refresh(() => localOnly = v),
                        title: const Text('Local suppliers only'),
                        subtitle: const Text(
                          'Match within the requested city.',
                        ),
                      ),
                    ],
                  ],
                  if (!guided && !trip)
                    DropdownButtonFormField<String>(
                      key: ValueKey(sellingUnit),
                      initialValue: sellingUnit,
                      decoration: const InputDecoration(
                        labelText: 'Selling unit',
                      ),
                      items: [
                        for (final v in ['kg', 'pieces', 'litres'])
                          DropdownMenuItem(value: v, child: Text(v)),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          refresh(() {
                            unitEdited = true;
                            sellingUnit = v;
                            priceGuide = null;
                          });
                          loadGuide(refresh);
                        }
                      },
                    ),
                  field(
                    kg,
                    trip ? 'Capacity (kg)' : 'Quantity ($sellingUnit)',
                    onChanged: (_) => refresh(() {}),
                    numeric: true,
                  ),
                  if (!trip && purpose == 'Sell') ...[
                    if (supply &&
                        priceGuide != null &&
                        priceGuide!.containsKey('sufficient'))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Card(
                          color: context.soft,
                          margin: EdgeInsets.zero,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (priceGuide!['sufficient'] == true) ...[
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'Competitive range: ₹${priceGuide!['minPrice']} – ₹${priceGuide!['maxPrice']}/$sellingUnit · Suggested: ₹${priceGuide!['suggestedPrice']}/$sellingUnit',
                                          style: TextStyle(
                                            color: context.accent,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      demoTip(
                                        'Competitive Pricing',
                                        'ReLoop checks active supply listings and demand offers for this material and condition to suggest a fair market price range.',
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Based on ${priceGuide!['sampleCount']} comparable records (${priceGuide!['supplyCount']} supplies, ${priceGuide!['demandCount']} demands) · ${priceGuide!['isDemoData'] == true ? 'Demonstration prices' : 'Live market data'}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  const SizedBox(height: 6),
                                  ActionChip(
                                    label: Text(
                                      'Use ₹${priceGuide!['suggestedPrice']}/$sellingUnit',
                                    ),
                                    onPressed: () {
                                      price.text =
                                          '${priceGuide!['suggestedPrice']}';
                                    },
                                  ),
                                ] else
                                  const Text(
                                    'Insufficient comparable market data — enter your price manually.',
                                    style: TextStyle(fontSize: 12),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Text(
                          estimate(
                            state['supplies'],
                            mat,
                            int.tryParse(kg.text),
                            sellingUnit,
                          ),
                          style: TextStyle(
                            color: context.accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                  if (purpose == 'Sell')
                    field(
                      price,
                      trip
                          ? 'Transport quote (₹)'
                          : supply
                          ? 'Asking price (₹/$sellingUnit)'
                          : 'Buyer offer (₹/$sellingUnit)',
                      numeric: true,
                    ),
                  if (trip) field(origin, 'From location'),
                  field(loc, trip ? 'Destination city' : 'City'),
                  if (!trip)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.map_outlined),
                        label: Text(
                          itemGeo != null
                              ? 'Pinned: ${formatGeoLabel(itemGeo!, fallback: loc.text)}'
                              : 'Change pickup/delivery location on map',
                        ),
                        onPressed: () async {
                          final picked = await pickLocationDialog(
                            initialGeo: itemGeo,
                            initialCity: loc.text,
                          );
                          if (picked != null && ctx.mounted) {
                            refresh(() {
                              itemGeo = picked['geo'] as J;
                              loc.text = picked['label'] as String;
                            });
                          }
                        },
                      ),
                    ),
                  if (trip) field(km, 'Estimated detour (km)', numeric: true),
                  if (!supply)
                    Form(
                      key: details,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!trip)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 14),
                              child: deliveryTerms.fields(
                                demand: true,
                                weighed: sellingUnit == 'kg',
                              ),
                            ),
                          _ScheduleField(trip ? 'Available from' : 'Deadline', (
                            v,
                          ) {
                            if (v != null) {
                              extra[trip ? 'availableAt' : 'deadline'] = v;
                            }
                          }, optional: true),
                          if (trip) ...[
                            Text(
                              'Detour costs · optional',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: context.accent,
                              ),
                            ),
                            const Text(
                              'Defaults: ₹95/L, 12 km/L and ₹0 overhead.',
                            ),
                            const SizedBox(height: 12),
                            _numberInput(
                              'Fuel price (₹/L)',
                              (v) => extra['fuelPrice'] = v,
                              optional: true,
                              maximum: 500,
                            ),
                            _numberInput(
                              'Efficiency (km/L)',
                              (v) => extra['efficiency'] = v,
                              optional: true,
                              maximum: 100,
                            ),
                            _numberInput(
                              'Overhead (₹)',
                              (v) => extra['overhead'] = v,
                              optional: true,
                              minimum: 0,
                            ),
                          ],
                        ],
                      ),
                    ),
                  if (supply) ...[
                    field(listingTitle, 'Listing title (optional)'),
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: const Text('More details'),
                      children: [
                        dropdown(
                          ['Once', 'Weekly', 'Monthly'],
                          cadence,
                          'Frequency',
                          (v) => refresh(() => cadence = v),
                        ),
                        if (cadence != 'Once')
                          const Padding(
                            padding: EdgeInsets.only(bottom: 16),
                            child: Text(
                              'Renew manually in My listing history when the next batch is due.',
                            ),
                          ),
                        field(hub, 'Pickup hub (optional)'),
                        if (purpose == 'Sell')
                          field(
                            delivery,
                            'Delivery fee (₹, optional)',
                            numeric: true,
                          ),

                        field(subtype, 'Probable subtype'),
                        field(condition, 'Visible condition'),
                        field(materialSource, 'Material source (optional)'),
                        field(packaging, 'Packaging (optional)'),
                        field(
                          storageConditions,
                          'Storage conditions (optional)',
                        ),
                        if ([
                          'Floral Waste',
                          'Agricultural Waste',
                          'Waste Oils',
                          'Paper & Cardboard',
                          'Wood Waste',
                          'Textiles',
                        ].contains(mat))
                          field(moisture, 'Moisture level (optional)'),
                        field(
                          handlingRequirements,
                          'Handling & safety notes (optional)',
                        ),
                        if (purpose == 'Sell')
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            value: negotiable,
                            onChanged: (v) => refresh(() => negotiable = v),
                            title: const Text('Price negotiable'),
                            subtitle: const Text(
                              'Allow buyers to send offers and counteroffers.',
                            ),
                          ),
                        _ScheduleField(
                          'Available until',
                          (v) {
                            if (v != null) extra['availableUntil'] = v;
                          },
                          optional: true,
                          onChanged: (v) {
                            if (v == null) {
                              extra.remove('availableUntil');
                            } else {
                              extra['availableUntil'] = v;
                            }
                          },
                        ),
                        const Text(
                          'Prefer safe reuse first, then repair. Separate damaged materials for a suitable recycler. Never reuse contaminated packaging for food.',
                        ),
                        field(recovery, 'Recovery methods (separate with ;)'),
                        field(desc, 'Description'),
                        for (final e in observationInputs.entries)
                          field(
                            e.value,
                            '${_specLabels[e.key] ?? e.key} (${suggested[e.key] == e.value.text ? 'AI-detected' : 'Supplier-confirmed'})',
                          ),
                      ],
                    ),
                  ],
                  if (supply &&
                      (previewBytes != null ||
                          listingTitle.text.trim().isNotEmpty ||
                          kg.text.trim().isNotEmpty)) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Listing preview',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: context.accent,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Card(
                      color: context.palette.surfaceContainerLow,
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (previewBytes != null)
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.memory(
                                  previewBytes!,
                                  width: 56,
                                  height: 56,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => CircleAvatar(
                                    backgroundColor: context.soft,
                                    child: Icon(
                                      Icons.recycling,
                                      color: context.accent,
                                    ),
                                  ),
                                ),
                              )
                            else
                              CircleAvatar(
                                backgroundColor: context.soft,
                                child: Icon(
                                  Icons.recycling,
                                  color: context.accent,
                                ),
                              ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${listingTitle.text.trim().isNotEmpty ? listingTitle.text.trim() : mat} · ${kg.text.trim().isEmpty ? '—' : kg.text.trim()} $sellingUnit',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: context.accent,
                                    ),
                                  ),
                                  Text(
                                    purpose == 'Sell'
                                        ? '₹${price.text.trim().isEmpty ? '—' : price.text.trim()}/$sellingUnit · $grade'
                                        : purpose,
                                  ),
                                  if (desc.text.trim().isNotEmpty)
                                    Text(
                                      desc.text.trim(),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                ],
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
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: scanning
                    ? null
                    : () {
                        if ([
                              kg,
                              if (purpose == 'Sell') price,
                              if (trip) km,
                              if (purpose == 'Sell' &&
                                  delivery.text.trim().isNotEmpty)
                                delivery,
                            ].any((c) => (int.tryParse(c.text) ?? 0) <= 0) ||
                            loc.text.trim().isEmpty ||
                            (trip && origin.text.trim().isEmpty)) {
                          refresh(
                            () =>
                                msg = 'Enter positive whole numbers and a city',
                          );
                          showDialog(
                            context: ctx,
                            builder: (c) => AlertDialog(
                              content: Text(msg),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(c),
                                  child: const Text('OK'),
                                ),
                              ],
                            ),
                          );
                          return;
                        }
                        if (!supply) {
                          if (!details.currentState!.validate()) return;
                          details.currentState!.save();
                        }
                        Navigator.pop(ctx, {
                          ...extra,
                          'requestId': DateTime.now().microsecondsSinceEpoch
                              .toString(),
                          'material': guided && mat == 'Plastics' ? 'PET' : mat,
                          if (supply) 'quality': grade,
                          if (!supply && !trip) ...{
                            ...deliveryTerms.payload(demand: true),
                            'minQuality': grade,
                            'recovery': plan,
                            'localOnly': localOnly,
                          },
                          if (supply) ...{
                            'intent': purpose,
                            'cadence': cadence,
                            if (purpose == 'Sell') 'negotiable': negotiable,
                            if (hub.text.trim().isNotEmpty)
                              'hub': hub.text.trim(),
                            if (packaging.text.trim().isNotEmpty)
                              'packaging': packaging.text.trim(),
                            if (storageConditions.text.trim().isNotEmpty)
                              'storageConditions': storageConditions.text
                                  .trim(),
                            if (moisture.text.trim().isNotEmpty)
                              'moisture': moisture.text.trim(),
                            if (handlingRequirements.text.trim().isNotEmpty)
                              'handlingRequirements': handlingRequirements.text
                                  .trim(),
                            if (materialSource.text.trim().isNotEmpty)
                              'materialSource': materialSource.text.trim(),
                            if (purpose == 'Sell' &&
                                delivery.text.trim().isNotEmpty)
                              'deliveryCost': int.parse(delivery.text),
                            'aiFields': [
                              for (final e in suggested.entries)
                                if ((aiFields[e.key] ??
                                            observationInputs[e.key])
                                        ?.text
                                        .trim() ==
                                    e.value.trim())
                                  e.key,
                            ],
                            'confirmedFields': [
                              'quality',
                              if (packaging.text.trim().isNotEmpty) 'packaging',
                              if (storageConditions.text.trim().isNotEmpty)
                                'storageConditions',
                              if (moisture.text.trim().isNotEmpty) 'moisture',
                              if (handlingRequirements.text.trim().isNotEmpty)
                                'handlingRequirements',
                              if (materialSource.text.trim().isNotEmpty)
                                'materialSource',
                              for (final e in aiFields.entries)
                                if (e.value.text.trim().isNotEmpty &&
                                    e.value.text.trim() !=
                                        (suggested[e.key] ?? '').trim())
                                  e.key,
                              for (final e in observationInputs.entries)
                                if (e.value.text.trim().isNotEmpty &&
                                    e.value.text.trim() !=
                                        (suggested[e.key] ?? '').trim())
                                  e.key,
                            ],
                          },
                          if (!trip) 'unit': sellingUnit,
                          'image': ?uploadedImage,
                          trip ? 'capacity' : 'kg': int.parse(kg.text),
                          trip ? 'cost' : 'price': purpose == 'Sell'
                              ? int.parse(price.text)
                              : 0,
                          'location': loc.text,
                          if (trip) 'origin': origin.text.trim(),
                          'geo': ?itemGeo,
                          'km': int.tryParse(km.text),
                          'description': desc.text,
                          for (final e in observationInputs.entries)
                            if (e.value.text.trim().isNotEmpty)
                              e.key: e.value.text.trim(),
                          'listingTitle': listingTitle.text,
                          'probableSubtype': subtype.text,
                          'visibleCondition': condition.text,
                          'suggestedRecoveryMethods': recovery.text
                              .split(';')
                              .map((x) => x.trim())
                              .where((x) => x.isNotEmpty)
                              .toList(),
                        });
                      },
                child: const Text('Publish'),
              ),
            ],
          );
        },
      ),
    );
    dialogOpen = false;
    if (data != null) {
      await update(type, data);
      if (mounted &&
          state.isNotEmpty &&
          (state[trip
                      ? 'trips'
                      : supply
                      ? 'supplies'
                      : 'demands']
                  as List)
              .any((x) => mine(x))) {
        setState(resetFilters);
        if (isCollector && !trip) {
          setState(() => collectorView = supply ? 1 : 2);
        }
        shell.currentState?.select(
          isCollector
              ? (trip ? 1 : 0)
              : trip
              ? 2
              : supply
              ? 0
              : 1,
        );
        if (supply &&
            state['createdSupply'] is J &&
            state['buyerMatches'] is List) {
          await showBuyerMatchesDialog(
            state['createdSupply'] as J,
            (state['buyerMatches'] as List).cast<J>(),
          );
        }
      }
    }
    if (data != null) {
      for (final item in scanQueue) {
        if (!mounted) break;
        await create(
          'supply',
          purpose: purpose,
          scanDraft: item,
          draftImage: uploadedImage,
          draftBytes: previewBytes,
        );
      }
    }
  }

  Future<void> match(J d) async {
    J? result;
    await run(() async {
      result = await send('match', {'demandId': d['id']});
    });
    final r = result;
    if (!mounted || r == null) return;
    final pickup = GlobalKey<FormState>();
    final base = (r['parts'] as List).fold<int>(
      0,
      (n, x) => n + (x['kg'] as int) * ((x['price'] ?? d['price']) as int),
    );
    final bookable = r['bookableKg'] ?? (r['left'] == 0 ? d['kg'] : 0);
    final fixture =
        demo && (d['round'] != null || d['name'] == 'DEMO • River Polymers');
    final canBook = bookable > 0 && (r['left'] == 0 || !fixture);
    final modern = d['deliveryMethod'] != null;
    final terms = _Terms(d);
    var cost = '${r['solo']}';
    final chosen = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          scrollable: true,
          title: Text(
            '${d['material']} • ${d['kg']} ${d['unit'] ?? 'kg'} requested',
          ),
          content: SizedBox(
            width: 460,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: title(
                        '${d['kg'] - r['left']} ${d['unit'] ?? 'kg'} matched',
                      ),
                    ),
                    demoTip(
                      'Matching & Transport Ranking',
                      'ReLoop matches compatible materials by recovery suitability, quality grade, location and price, then compares direct pickup, seller delivery and available carrier routes.',
                    ),
                  ],
                ),
                Text(
                  r['explanation'] ??
                      'Same material, within budget • lowest price first',
                ),
                if ((r['explanation'] ?? '').contains('CO₂'))
                  const Text(carbonNote),
                Text(_arrangement(d)),
                const Divider(),
                for (final x in r['parts'])
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(x['name']),
                    subtitle: Text(
                      "${x['location']}${(x['hub'] ?? '') == '' ? '' : ' · ${x['hub']}'} · ₹${x['price'] ?? d['price']}/${d['unit'] ?? 'kg'}${partInfo(x)}",
                    ),
                    trailing: Text("${x['kg']} ${d['unit'] ?? 'kg'}"),
                  ),
                if (r['left'] > 0)
                  Text(
                    canBook
                        ? "Book $bookable ${d['unit'] ?? 'kg'} now. ${r['left']} ${d['unit'] ?? 'kg'} will remain open."
                        : "Still needed: ${r['left']} ${d['unit'] ?? 'kg'}. Add more supply to book.",
                    style: TextStyle(
                      color: context.accent,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                if (canBook && modern) ...[
                  Text('Material total: ₹$base'),
                  if (mine(d)) ...[
                    Form(
                      key: pickup,
                      child: terms.fields(
                        value: base,
                        weighed: (d['unit'] ?? 'kg') == 'kg',
                      ),
                    ),
                    FilledButton(
                      onPressed: () {
                        if (pickup.currentState!.validate()) {
                          Navigator.pop(ctx, 0);
                        }
                      },
                      child: const Text('Request agreement'),
                    ),
                  ],
                ] else if (canBook) ...[
                  Text(
                    "Separate pickups: ₹${r['solo']} estimated at ₹180 per pickup point. Lots at the same city hub share one stop.",
                  ),
                  Text(
                    'Material total: ₹$base. Scores weigh cost, coverage, logistics and carrier history.',
                  ),
                  if (r['options'].isEmpty)
                    const Text(
                      'No vehicle with enough capacity for this city.',
                    ),
                  for (final t in r['options'])
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              "${t['name']}${t['score'] == null ? '' : ' · ${t['score']}/100'}",
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: context.accent,
                                fontSize: 17,
                              ),
                            ),
                            if (t['id'] == -1 && mine(d)) ...[
                              const Text(
                                'Score based on the initial pickup estimate.',
                              ),
                              const SizedBox(height: 12),
                              Form(
                                key: pickup,
                                child: TextFormField(
                                  initialValue: cost,
                                  keyboardType: TextInputType.number,
                                  onChanged: (v) => refresh(() => cost = v),
                                  validator: (v) =>
                                      (int.tryParse(v ?? '') ?? 0) > 0
                                      ? null
                                      : 'Enter a positive whole number',
                                  decoration: const InputDecoration(
                                    labelText: 'Pickup estimate (₹)',
                                  ),
                                ),
                              ),
                            ] else
                              Text(
                                "₹${t['cost']} transport${t['id'] > 0 ? ' · ${t['km']} km detour' : ''}",
                              ),
                            if (t['id'] > 0) ...[
                              if (t['availableAt'] != null)
                                Text(
                                  'Available ${localTime(t['availableAt'])}',
                                ),
                              if (t['fuelLitres'] != null) ...[
                                const Divider(),
                                Text(
                                  'Detour only · estimated',
                                  style: TextStyle(
                                    color: context.accent,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  '${t['fuelLitres']} L fuel · ${t['utilization']}% capacity used',
                                ),
                                Text(
                                  'Operating cost ₹${t['operatingCost']} · net ₹${t['net']}',
                                ),
                              ],
                              if (t['dieselKg'] != null)
                                Text(
                                  'Diesel scenario: ${t['dieselKg']} kg CO₂ tailpipe (2.64 kg/L)',
                                ),
                            ],
                            if ((t['warning'] ?? '').isNotEmpty &&
                                t['id'] != -1)
                              Text(
                                'Warning: ${t['warning']}',
                                style: TextStyle(
                                  color: context.caution,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            if (t['id'] == -1 &&
                                (int.tryParse(cost) ?? 0) > base)
                              Text(
                                'Warning: Freight exceeds material value',
                                style: TextStyle(color: context.caution),
                              ),
                            if (t['id'] > 0 && r['solo'] != null)
                              Text(
                                (r['solo'] - t['cost']) >= 0
                                    ? '₹${r['solo'] - t['cost']} less than separate pickup estimates'
                                    : '₹${t['cost'] - r['solo']} above separate pickup estimates',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            if (t['reasons'] is List &&
                                (t['reasons'] as List).isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final reason in (t['reasons'] as List))
                                    statusPill(
                                      context,
                                      '$reason',
                                      accent: true,
                                    ),
                                ],
                              ),
                            ],
                            landed(context, t, base, cost),
                            if (mine(d))
                              FilledButton(
                                onPressed: () {
                                  if (t['id'] != -1 ||
                                      pickup.currentState!.validate()) {
                                    Navigator.pop(ctx, t['id']);
                                  }
                                },
                                child: Text(switch (t['id']) {
                                  -1 => 'Book pickup',
                                  -2 => 'Book delivery',
                                  _ => 'Accept trip',
                                }),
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
        ),
      ),
    );
    if (chosen != null) {
      if (modern) {
        await update('requestTransport', {
          'demandId': d['id'],
          'parts': r['parts'],
          ...terms.payload(),
        });
        return;
      }
      await update('accept', {
        'demandId': d['id'],
        'tripId': chosen,
        'expectedKg': d['kg'],
        if (chosen == -1) 'pickupCost': int.parse(cost),
        'parts': r['parts'],
      });
    }
  }

  Widget page(
    String heading,
    String subtitle,
    List<Widget> items, {
    Widget? action,
  }) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1020),
      child: ListView(
        key: PageStorageKey(heading),
        scrollCacheExtent: ScrollCacheExtent.pixels(
          MediaQuery.textScalerOf(context).scale(14) > 21 ? 850 : 420,
        ),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          MediaQuery.sizeOf(context).width < 520 ? 14 : 28,
          MediaQuery.sizeOf(context).width < 520 ? 14 : 28,
          MediaQuery.sizeOf(context).width < 520 ? 14 : 28,
          action != null
              ? 88
              : (MediaQuery.sizeOf(context).width < 520 ? 14 : 28),
        ),
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                children: [
                  title(heading),
                  if (showDemoGuide)
                    demoTip('How to use $heading', pageHelp(heading)),
                ],
              ),
              ?action,
            ],
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 15,
              height: 1.45,
              color: context.subdued,
            ),
          ),
          const SizedBox(height: 20),
          ...items,
        ],
      ),
    ),
  );
  // Pair cards only where both columns have room for the listing controls.
  List<Widget> responsiveRows(List<Widget> cards) {
    if (MediaQuery.sizeOf(context).width < 1140 ||
        MediaQuery.textScalerOf(context).scale(14) > 21) {
      return cards;
    }
    return [
      for (var i = 0; i < cards.length; i += 2)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: cards[i]),
            const SizedBox(width: 14),
            Expanded(
              child: i + 1 < cards.length
                  ? cards[i + 1]
                  : const SizedBox.shrink(),
            ),
          ],
        ),
    ];
  }

  String? lotImageUrl(String? image, {bool thumb = false}) {
    if (image == null || image.trim().isEmpty) return null;
    if (image.startsWith('db:')) {
      final id = image.substring(3);
      final localWeb =
          Uri.base.host == 'localhost' || Uri.base.host == '127.0.0.1';
      final base = localWeb ? Uri.parse('http://localhost:8082/') : Uri.base;
      return base
          .resolve('/lot-image?id=$id${thumb ? '&thumb=1' : ''}')
          .toString();
    }
    return Uri.base.resolve('/lots/$image.png').toString();
  }

  Future<void> showFullImage(
    String url, {
    String? title,
    bool isDemo = false,
  }) => showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 680),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${title ?? 'Listing image'}${isDemo ? ' · Demo image' : ''}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: context.accent,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
            Flexible(
              child: InteractiveViewer(
                child: Image.network(
                  url,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Padding(
                    padding: EdgeInsets.all(32),
                    child: Icon(Icons.broken_image_outlined, size: 48),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    ),
  );

  Future<void> showMemoryImage(Uint8List bytes, {String? title}) =>
      showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720, maxHeight: 680),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          title ?? 'Uploaded photo',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: context.accent,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: InteractiveViewer(
                    child: Image.memory(bytes, fit: BoxFit.contain),
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      );

  Widget tile(
    String label,
    String detail, {
    Widget? button,
    String? image,
    IconData icon = Icons.recycling,
    List<Widget> badges = const [],
  }) {
    final thumbUrl = lotImageUrl(image, thumb: true);
    final fullUrl = lotImageUrl(image, thumb: false);
    final demoImage = image != null && !image.startsWith('db:');
    final compact = MediaQuery.sizeOf(context).width < 520;
    final hasPhoto = thumbUrl != null && fullUrl != null;
    final metric = label.startsWith('₹') || icon == Icons.verified_outlined;
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasPhoto)
            Tooltip(
              message: 'View full image',
              child: InkWell(
                onTap: () =>
                    showFullImage(fullUrl, title: label, isDemo: demoImage),
                child: SizedBox(
                  height: compact ? 154 : 184,
                  child: ColoredBox(
                    color: context.palette.surfaceContainer,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.network(
                          thumbUrl,
                          fit: demoImage ? BoxFit.contain : BoxFit.cover,
                          semanticLabel: demoImage
                              ? 'Demonstration material image'
                              : 'Listing photo',
                          frameBuilder: (_, child, frame, _) => frame == null
                              ? const Center(
                                  child: SizedBox.square(
                                    dimension: 24,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                )
                              : child,
                          errorBuilder: (_, _, _) =>
                              const Center(child: Text('Preview unavailable')),
                        ),
                        Positioned(
                          right: 10,
                          bottom: 10,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: forest,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(7),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (demoImage)
                                    const Text(
                                      'Demo image  ',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Colors.white,
                                      ),
                                    ),
                                  const Icon(
                                    Icons.open_in_full,
                                    size: 16,
                                    color: Colors.white,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.all(compact ? 14 : 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    if (!hasPhoto &&
                        MediaQuery.textScalerOf(context).scale(14) <= 21) ...[
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: context.soft,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(9),
                          child: Icon(icon, size: 21, color: context.accent),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          color: context.accent,
                          letterSpacing: -.35,
                          fontSize: metric ? 23 : 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                Text(
                  detail.trim(),
                  style: TextStyle(height: 1.5, color: context.subdued),
                ),
                if (badges.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(spacing: 6, runSpacing: 6, children: badges),
                ],
                if (button != null) ...[const Divider(height: 26), button],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Set<String> get hubs => {
    for (final v in state['supplies'])
      if ((v['hub'] ?? '') != '') v['hub'] as String,
  };
  bool get ordersExist => (state['orders'] as List).isNotEmpty;
  Widget market(
    String key,
    String heading,
    String type,
    String label,
    String hint,
  ) {
    final trip = type == 'trip', supply = type == 'supply';
    final groups = type == 'demand' && (buyer || simulation)
        ? mergeGroups()
        : const <int, List<J>>{};
    final query = searches[key] ?? '';
    final filter = marketKinds[key] ?? 'All';
    final sortOrder = marketSort[key] ?? 'Default';
    final mapView = mappedTabs.contains(key);
    void clearTab() => setState(() {
      searches.remove(key);
      marketKinds.remove(key);
      marketSort.remove(key);
      myPostTabs.remove(key);
      mapSelections.remove(key);
      if (supply) hubFilter = '';
      pages.remove(key);
      pages.remove('examples$key');
    });
    final ownOnly = myPostTabs.contains(key);
    bool matches(dynamic v) =>
        (query.isEmpty ||
            [
              'name',
              'sellerRole',
              'material',
              'listingTitle',
              'location',
              'origin',
              'description',
              'hub',
            ].any(
              (k) => (v[k] ?? '').toString().toLowerCase().contains(query),
            )) &&
        (!ownOnly || mine(v)) &&
        (trip || filter == 'All' || categoryOf(v['material']) == filter) &&
        (!supply || hubFilter.isEmpty || v['hub'] == hubFilter);
    List<J> applySort(Iterable<J> input) {
      final list = input.toList();
      if (trip || sortOrder == 'Default') return list;
      list.sort((a, b) {
        if (sortOrder == 'Price: Low to High') {
          return (a['price'] as int? ?? 0).compareTo(b['price'] as int? ?? 0);
        }
        if (sortOrder == 'Price: High to Low') {
          return (b['price'] as int? ?? 0).compareTo(a['price'] as int? ?? 0);
        }
        if (sortOrder == 'Availability (kg)') {
          return (b['kg'] as int? ?? 0).compareTo(a['kg'] as int? ?? 0);
        }
        if (sortOrder == 'Nearest distance') {
          final myLoc = user['location']?.toString();
          final da = distanceKm(myLoc, a['location']?.toString());
          final db = distanceKm(myLoc, b['location']?.toString());
          if (da != null && db != null) return da.compareTo(db);
          if (da != null) return -1;
          if (db != null) return 1;
        }
        return 0;
      });
      return list;
    }

    final rows = applySort(
      (state[key] as List).reversed.cast<J>().where(matches),
    );
    final samples = publicMarket && !ownOnly
        ? applySort(varied(items(examples, key).where(matches), key))
        : <J>[];
    final supplyOffers = isIndividual
        ? offers
              .where((o) => o['direction'] != 'sell' || o['supplyId'] != null)
              .cast<J>()
              .toList()
        : offers.cast<J>();
    final demandOffers = offers
        .where((o) => o['direction'] == 'sell' || o['demandId'] != null)
        .cast<J>()
        .toList();
    final allOrders = (state['orders'] as List).cast<J>();
    final supplyOrders = allOrders
        .where(
          (o) =>
              o['demandId'] == null || (o['parts'] as List).any((p) => mine(p)),
        )
        .toList();
    final demandOrders = allOrders.where((o) => o['demandId'] != null).toList();
    return page(
      heading,
      hint,
      [
        if (supply && MediaQuery.sizeOf(context).width >= 520)
          demoWalkthroughBanner(),
        if (!trip && !isCollector) ...freightPanel(),
        if (supply) ...collectorAgreementCards(),
        if (supply) ...[
          if (cityDemo) collectionGuide(),
          if (publicMarket && offers.isEmpty) quickActions(),
          if (publicMarket &&
              !ownOnly &&
              !ordersExist &&
              offers.isEmpty &&
              (examples.isNotEmpty || loadingExamples))
            activity(),
          if (!publicMarket ||
              ordersExist ||
              history.isNotEmpty ||
              offers.isNotEmpty ||
              (state['notifications'] as List?)?.isNotEmpty == true ||
              state['unread'] != null && state['unread'] > 0 ||
              carrier ||
              (state['demands'] as List).any((x) => mine(x)) ||
              (state['earnings'] ?? 0) > 0 ||
              (state['proceeds'] ?? 0) > 0)
            dashboard(),
          if (MediaQuery.sizeOf(context).width < 520) demoWalkthroughBanner(),

          if (canCreateHub || batches.isNotEmpty) hubPanel(),
          if (supplyOffers.isNotEmpty)
            ExpansionTile(
              key: const PageStorageKey('offers'),
              title: Text(isIndividual ? 'Supply proposals' : 'Offers'),
              initiallyExpanded:
                  !simulation &&
                  supplyOffers.any(
                    (o) =>
                        [
                          'Pending',
                          'Shortlisted',
                          'Countered',
                        ].contains(o['status']) &&
                        (o['awaitingParty'] == user['id'] ||
                            o['seller'] == user['id'] &&
                                o['status'] != 'Countered' ||
                            mine(o) && o['status'] == 'Countered'),
                  ),
              children: paged<J>(
                'Offers',
                supplyOffers.reversed.toList(),
                offerTile,
              ),
            ),
          if (isIndividual && supplyOrders.isNotEmpty)
            ExpansionTile(
              key: const PageStorageKey('supplyOrders'),
              title: const Text('Supply transactions & handovers'),
              initiallyExpanded: supplyOrders.any(
                (o) => o['status'] != 'Delivered',
              ),
              children: paged<J>(
                'SupplyOrders',
                supplyOrders.reversed.toList(),
                orderCard,
              ),
            ),
          if (publicMarket && offers.isNotEmpty) quickActions(),

          if (publicMarket &&
              !ownOnly &&
              !ordersExist &&
              offers.isEmpty &&
              examples.isEmpty &&
              !loadingExamples)
            activity(),
          if (publicMarket && !ownOnly && !ordersExist && offers.isNotEmpty)
            activity(),
          if (history.isNotEmpty)
            ExpansionTile(
              key: const PageStorageKey('listingHistory'),
              title: const Text('My listing history'),
              children: paged<J>(
                'History',
                history.reversed.cast<J>(),
                historyTile,
              ),
            ),
          if (opportunities().isNotEmpty)
            ExpansionTile(
              key: const PageStorageKey('opportunities'),
              title: const Text('Buyer opportunities'),
              children: [
                for (final d in opportunities())
                  tile(
                    "${d['material']} · ${d['kg']} ${d['unit'] ?? 'kg'}",
                    "${d['name']} • ${d['location']} • ₹${d['price']}/${d['unit'] ?? 'kg'}",
                    button: TextButton(
                      onPressed: () => match(d),
                      child: const Text('View collection'),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 16),
        ],
        if (!supply && !trip && isIndividual) ...[
          if (demandOffers.isNotEmpty)
            ExpansionTile(
              key: const PageStorageKey('demandOffers'),
              title: const Text('Demand proposals'),
              initiallyExpanded: demandOffers.any(
                (o) =>
                    [
                      'Pending',
                      'Shortlisted',
                      'Countered',
                    ].contains(o['status']) &&
                    o['awaitingParty'] == user['id'],
              ),
              children: paged<J>(
                'DemandOffers',
                demandOffers.reversed.toList(),
                offerTile,
              ),
            ),
          if (demandOrders.isNotEmpty)
            ExpansionTile(
              key: const PageStorageKey('demandOrders'),
              title: const Text('Demand transactions & handovers'),
              initiallyExpanded: demandOrders.any(
                (o) => o['status'] != 'Delivered',
              ),
              children: paged<J>(
                'DemandOrders',
                demandOrders.reversed.toList(),
                orderCard,
              ),
            ),
        ],
        Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (!searches.containsKey(key))
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: OutlinedButton.icon(
                  onPressed: () => setState(() => searches[key] = ''),
                  icon: const Icon(Icons.search),
                  label: const Text('Search'),
                ),
              )
            else
              SizedBox(
                width: MediaQuery.sizeOf(context).width < 520
                    ? double.infinity
                    : 260,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: TextFormField(
                    key: ValueKey('$key-$searchEpoch'),
                    initialValue: searches[key],
                    autofocus: true,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() {
                          searches.remove(key);
                          pages.remove(key);
                          pages.remove('examples$key');
                        }),
                      ),
                      labelText: 'Search ${heading.toLowerCase()}',
                    ),
                    onChanged: (text) => setState(() {
                      searches[key] = text.trim().toLowerCase();
                      pages.remove(key);
                      pages.remove('examples$key');
                    }),
                  ),
                ),
              ),
            if (!trip) ...[
              SizedBox(
                width: MediaQuery.sizeOf(context).width < 520
                    ? double.infinity
                    : 210,
                child: dropdown(
                  ['All', ...kinds],
                  filter,
                  'Filter by material',
                  (v) => setState(() {
                    pages.remove(key);
                    pages.remove('examples$key');
                    marketKinds[key] = v;
                  }),
                ),
              ),
              SizedBox(
                width: MediaQuery.sizeOf(context).width < 520
                    ? double.infinity
                    : 210,
                child: dropdown(
                  const [
                    'Default',
                    'Price: Low to High',
                    'Price: High to Low',
                    'Nearest distance',
                    'Availability (kg)',
                  ],
                  sortOrder,
                  'Sort by',
                  (v) => setState(() {
                    pages.remove(key);
                    pages.remove('examples$key');
                    marketSort[key] = v;
                  }),
                ),
              ),
              if (supply && (hubs.isNotEmpty || hubFilter.isNotEmpty))
                SizedBox(
                  width: MediaQuery.sizeOf(context).width < 520
                      ? double.infinity
                      : 210,
                  child: dropdown(
                    [
                      'All hubs',
                      ...({...hubs, if (hubFilter.isNotEmpty) hubFilter}
                        ..remove('All hubs')),
                    ],
                    hubFilter.isEmpty ? 'All hubs' : hubFilter,
                    'Pickup hub',
                    (v) => setState(() {
                      pages.remove('supplies');
                      pages.remove('examplessupplies');
                      hubFilter = v == 'All hubs' ? '' : v;
                    }),
                  ),
                ),
            ],
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: FilterChip(
                selected: ownOnly,
                onSelected: (v) => setState(() {
                  pages.clear();
                  v ? myPostTabs.add(key) : myPostTabs.remove(key);
                }),
                label: const Text('My posts'),
              ),
            ),
            if (!trip)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: ChoiceChip(
                  avatar: Icon(
                    mapView ? Icons.view_list : Icons.map_outlined,
                    size: 18,
                  ),
                  label: Text(mapView ? 'List view' : 'Map view'),
                  selected: mapView,
                  onSelected: (v) => setState(() {
                    v ? mappedTabs.add(key) : mappedTabs.remove(key);
                    mapSelections.remove(key);
                  }),
                ),
              ),
            if (supply && !isTransporter)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: OutlinedButton.icon(
                  onPressed: () => requestTransportDialog(),
                  icon: const Icon(Icons.local_shipping_outlined, size: 18),
                  label: const Text('Request transport'),
                ),
              ),
          ],
        ),
        if (supply && filter != 'All')
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(estimate(state['supplies'], filter, null)),
          ),
        if (rows.isNotEmpty || samples.isNotEmpty || mapView)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${rows.length} ${trip ? 'routes' : 'posts'}${samples.isEmpty ? '' : '  ·  ${samples.length} examples'}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (ownOnly ||
                    query.isNotEmpty ||
                    filter != 'All' ||
                    sortOrder != 'Default' ||
                    (supply && hubFilter.isNotEmpty))
                  TextButton.icon(
                    onPressed: clearTab,
                    icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                    label: const Text('Reset filters'),
                  ),
              ],
            ),
          ),
        if (loadingExamples && rows.isEmpty)
          const LinearProgressIndicator(semanticsLabel: 'Loading examples'),
        if (mapView && !trip)
          marketplaceMapView(
            [...rows, ...samples],
            isSupply: supply,
            samples: samples,
            selectedRow: [...rows, ...samples].contains(mapSelections[key])
                ? mapSelections[key]
                : null,
            onSelect: (r) => setState(() => mapSelections[key] = r),
          )
        else ...[
          if (rows.isEmpty && samples.isEmpty && !loadingExamples)
            tile(
              ownOnly ? 'You have no matching posts' : 'No matching posts',
              'Clear filters or refresh to check for new activity.',
              button: TextButton(
                onPressed: clearTab,
                child: const Text('Clear filters'),
              ),
            ),
          ...paged<J>(
            key,
            rows.cast<J>(),
            (v) => trip
                ? tile(
                    "${v['name']} · ₹${v['cost']}",
                    "${v['origin'] ?? 'Pickup'} → ${v['location']} · ${v['capacity']} kg available · ${v['km']} km estimated detour${logistics(v).isEmpty ? '' : '\n${logistics(v)}'}",
                    icon: Icons.local_shipping_outlined,
                    button: Wrap(
                      children: [
                        cityButton(v),
                        if (mine(v) &&
                            v['round'] == null &&
                            v['guided'] != true &&
                            v['collectionId'] == null)
                          management(v, key),
                        if (supply && mine(v) && (v['kg'] as int? ?? 0) > 0)
                          OutlinedButton.icon(
                            icon: const Icon(Icons.person_search_outlined),
                            onPressed: () => run(() async {
                              final res = await send('matchBuyers', {
                                'supplyId': v['id'],
                              });
                              if (!mounted) return;
                              await showBuyerMatchesDialog(
                                res['supply'] as J,
                                (res['buyers'] as List).cast<J>(),
                              );
                            }),
                            label: const Text('Find buyers'),
                          ),
                      ],
                    ),
                  )
                : tile(
                    "${v['listingTitle'] ?? v['material']}  ·  ${v['kg']} ${v['unit'] ?? 'kg'}",
                    "${organisation(v)} • ${v['location']}\n${v['intent'] == 'Collect'
                        ? 'Pickup requested · Free'
                        : v['intent'] == 'Donate'
                        ? 'Free donation'
                        : '₹${v['price']}/${v['unit'] ?? 'kg'}'}  ${v['description'] ?? ''}${listingGrade(v, supply)}${supply ? '' : '\n${_arrangement(v)}'}\n${[if (v['listingTitle'] != null) v['material'], v['probableSubtype'], v['visibleCondition'], ...?(v['suggestedRecoveryMethods'] as List?)].whereType<String>().where((s) => s.isNotEmpty).join(' · ')}${logistics(v).isEmpty ? '' : '\n${logistics(v)}'}",
                    image: v['image'],
                    badges: listingBadges(v, supply),
                    button: Wrap(
                      spacing: 8,
                      children: [
                        TextButton.icon(
                          icon: const Icon(Icons.info_outline),
                          label: const Text('Details'),
                          onPressed: () =>
                              showListingDetailDialog(v, isSupply: supply),
                        ),
                        cityButton(v),
                        if (mine(v) &&
                            v['round'] == null &&
                            v['guided'] != true &&
                            v['collectionId'] == null)
                          management(v, key),
                        if (supply && mine(v) && (v['kg'] as int? ?? 0) > 0)
                          OutlinedButton.icon(
                            icon: const Icon(Icons.person_search_outlined),
                            onPressed: () => run(() async {
                              final res = await send('matchBuyers', {
                                'supplyId': v['id'],
                              });
                              if (!mounted) return;
                              await showBuyerMatchesDialog(
                                res['supply'] as J,
                                (res['buyers'] as List).cast<J>(),
                              );
                            }),
                            label: const Text('Find buyers'),
                          ),
                        if (supply &&
                            mine(v) &&
                            (v['kg'] as int? ?? 0) > 0 &&
                            (v['unit'] ?? 'kg') == 'kg' &&
                            v['hubId'] == null)
                          OutlinedButton.icon(
                            icon: const Icon(Icons.local_shipping_outlined),
                            onPressed: () =>
                                requestTransportDialog(initialSupply: v),
                            label: const Text('Arrange transport'),
                          ),
                        if (supply &&
                            v['intent'] == 'Collect' &&
                            v['hubId'] == null &&
                            (carrier || simulation) &&
                            (!mine(v) || simulation))
                          FilledButton(
                            onPressed: () => pickupClaim(v),
                            child: const Text('Accept pickup'),
                          ),
                        if (supply &&
                            v['intent'] == 'Donate' &&
                            v['hubId'] == null &&
                            !simulation &&
                            !offers.any(
                              (o) =>
                                  mine(o) &&
                                  o['supplyId'] == v['id'] &&
                                  [
                                    'Pending',
                                    'Shortlisted',
                                    'Countered',
                                  ].contains(o['status']),
                            ) &&
                            (buyer || simulation) &&
                            (!mine(v) || simulation))
                          TextButton(
                            onPressed: () => requestDonation(v),
                            child: const Text('Request this material'),
                          ),
                        if (supply &&
                            v['price'] > 0 &&
                            v['hubId'] == null &&
                            (cityDemo || !mine(v)) &&
                            (buyer || simulation) &&
                            !offers.any(
                              (o) =>
                                  mine(o) &&
                                  o['supplyId'] == v['id'] &&
                                  [
                                    'Pending',
                                    'Countered',
                                    'Shortlisted',
                                  ].contains(o['status']),
                            ))
                          OutlinedButton(
                            onPressed: () => transact('bid', v),
                            child: const Text('Make offer'),
                          ),
                        if (groups[v['id']] case final group?)
                          TextButton(
                            onPressed: () => combine(v, group),
                            child: const Text('Combine requests'),
                          ),
                        if (!supply && (cityDemo || !mine(v)))
                          OutlinedButton(
                            onPressed: () => transact('proposeSale', v),
                            child: const Text('Send selling proposal'),
                          ),
                        if (!supply && !mine(v) && !simulation)
                          TextButton(
                            onPressed: () =>
                                create('supply', material: v['material']),
                            child: const Text('I have this material'),
                          ),
                        if (!supply)
                          TextButton.icon(
                            icon: const Icon(Icons.hub_outlined),
                            onPressed: () => match(v),
                            label: const Text('Match suppliers'),
                          ),
                      ],
                    ),
                  ),
            columns: true,
          ),
          if (samples.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                supply
                    ? 'Hyderabad · Demo listings'
                    : trip
                    ? 'Hyderabad · Demo collectors'
                    : 'Hyderabad · Demo buyers',
                style: TextStyle(
                  color: context.accent,
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
              ),
            ),
            ...paged<J>(
              'examples$key',
              samples,
              (x) => exampleCard(key, x),
              columns: true,
            ),
          ],
        ],
      ],
      action: simulation || supply || (trip ? carrier : buyer)
          ? FilledButton.icon(
              onPressed: () => create(type),
              icon: const Icon(Icons.add),
              label: Text(label),
            )
          : null,
    );
  }

  Widget cityButton(J v) => TextButton.icon(
    icon: const Icon(Icons.directions_outlined),
    label: const Text('Open in Maps'),
    onPressed: () =>
        showDirectionsMenu(v['geo'] as J?, v['location'] as String?),
  );
  List<Widget> orderList(String key, List<J> orders) {
    if (orders.isEmpty) return [];
    final statuses = orders.map((o) => o['status'].toString()).toSet();
    if (statuses.length == 1) {
      return paged<J>(key, orders.reversed.toList(), orderCard);
    }
    final selected = statuses.contains(orderFilter) ? orderFilter : 'All';
    final visible = orders.reversed
        .where((o) => selected == 'All' || o['status'] == selected)
        .toList();
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final status in ['All', ...statuses])
              ChoiceChip(
                label: Text(
                  '$status · ${status == 'All' ? orders.length : orders.where((o) => o['status'] == status).length}',
                ),
                selected: status == selected,
                onSelected: (v) => setState(() {
                  orderFilter = v ? status : 'All';
                  pages.remove(key);
                }),
              ),
          ],
        ),
      ),
      ...paged<J>(key, visible, orderCard),
    ];
  }

  Widget home() {
    final orders = state['orders'] as List;
    final done = orders.where((x) => x['status'] == 'Delivered');
    int handled(J order) {
      if (mine(order) || order['carrier'] == user['id']) return order['kg'];
      return (order['parts'] as List)
          .where((p) => mine(p) || p['hubOwner'] == user['id'])
          .fold<int>(0, (n, p) => n + (p['kg'] as int));
    }

    final kg = done.fold<int>(0, (n, x) => n + handled(x));
    final savings = done.fold<int>(
      0,
      (n, x) => n + (x['solo'] as int) - (x['cost'] as int),
    );
    final byMaterial = <String, int>{};
    int solo = 0, actual = 0;
    for (final o in done) {
      byMaterial[o['material']] = (byMaterial[o['material']] ?? 0) + handled(o);
      solo += o['solo'] as int;
      actual += o['cost'] as int;
    }
    final replay =
        demo &&
        done.any((o) => o['material'] == 'PET' && o['demandId'] != null) &&
        !(state['demands'] as List).any(
          (d) => d['name'] == 'DEMO • River Polymers',
        ) &&
        !orders.any(
          (o) =>
              o['material'] == 'PET' &&
              o['demandId'] != null &&
              o['status'] != 'Delivered',
        );
    final supplyPage = market(
      'supplies',
      'Supply',
      'supply',
      'List material',
      cityDemo ? 'Follow the collection below or explore local offers.' : 'Browse, purchase and sell materials. Manage your listings and proposals.',
    );
    final demandPage = market(
      'demands',
      'Demand',
      'demand',
      'Request material',
      'Browse buyer requirements, send selling proposals or create your own requests.',
    );
    final personal = state['personal'] as J? ?? const {};
    final soldByMat = <String, int>{
      for (final e in (personal['soldByMaterial'] as Map? ?? const {}).entries)
        e.key.toString(): (e.value as num).toInt(),
    };
    final purchasedByMat = <String, int>{
      for (final e
          in (personal['purchasedByMaterial'] as Map? ?? const {}).entries)
        e.key.toString(): (e.value as num).toInt(),
    };
    final impactPage = page(
      'Impact',
      judging || simulation || state['practiceGroup'] == true
          ? 'Simulated orders only. These are not real environmental achievements.'
          : isIndividual
          ? 'Only completed deliveries count toward earnings and spending. Environmental impact is counted only after recovery is confirmed.'
          : 'Only confirmed deliveries count. Savings compare quotes with an illustrative ₹180 per separate pickup.',
      [
        if (done.isEmpty && !simulation && !judging)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Card(
              color: context.soft,
              child: ListTile(
                leading: Icon(Icons.eco_outlined, color: context.accent),
                title: const Text('Your first delivery'),
                subtitle: Text(
                  isIndividual
                      ? 'Start with a listing or check your handovers in Supply.'
                      : 'Track handovers in Orders. After delivery, the buyer can record recovery.',
                ),
                trailing: const Icon(Icons.arrow_forward),
                onTap: () => shell.currentState?.select(isIndividual ? 0 : 3),
              ),
            ),
          ),
        if (replay)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: () => transact('replay', {}),
                icon: const Icon(Icons.replay),
                label: const Text('Repeat PET demo'),
              ),
              const SizedBox(width: 6),
              demoTip(
                'Confirmed Impact Tracking',
                'ReLoop only counts earnings, spending and environmental recovery after a handover/delivery is confirmed — pending proposals are never counted as completed impact.',
              ),
            ],
          ),
        if (isIndividual) ...[
          ...responsiveRows([
            tile(
              '₹${personal['salesEarnings'] ?? state['netProceeds'] ?? 0}',
              'Total earnings from ${personal['completedSales'] ?? 0} completed sales (${personal['soldKg'] ?? 0} kg sold)',
              icon: Icons.payments_outlined,
            ),
            tile(
              '₹${personal['purchaseSpend'] ?? 0}',
              'Total spending on ${personal['completedPurchases'] ?? 0} completed purchases (${personal['purchasedKg'] ?? 0} kg purchased)',
              icon: Icons.shopping_bag_outlined,
            ),
          ]),
          ...responsiveRows([
            tile(
              '${personal['completedTransactions'] ?? done.length} completed',
              'Pending transactions are excluded until delivery is confirmed.',
              icon: Icons.verified_outlined,
            ),
            tile(
              '${personal['recoveredKg'] ?? 0} kg confirmed recovered',
              (personal['co2Kg'] ?? 0) > 0
                  ? '${personal['co2Kg']} kg CO₂e estimated avoided ($carbonNote)'
                  : 'Environmental impact is shown only after recovery is confirmed for supported materials (recycled PET/HDPE).',
              icon: Icons.eco,
            ),
          ]),
          if (soldByMat.isNotEmpty || purchasedByMat.isNotEmpty)
            ...responsiveRows([
              if (soldByMat.isNotEmpty)
                chart('Materials sold', soldByMat, share: true),
              if (purchasedByMat.isNotEmpty)
                chart('Materials purchased', purchasedByMat, share: true),
            ]),
        ] else ...[
          if (done.isEmpty) ...exampleHistory(true),
          tile(
            '$kg kg delivered',
            '${done.length} completed orders · order-wide ₹${savings.abs()} ${savings < 0 ? 'above separate pickup estimates' : 'estimated transport savings'}',
            icon: Icons.eco,
          ),
          if (state['impact'] != null) ...impactCards(state['impact']),
          if (state['communityKg'] != null)
            tile(
              'Community deliveries',
              "${state['communityKg']} kg delivered across the marketplace",
              icon: Icons.groups_outlined,
            ),
          if (done.isNotEmpty) ...[
            ...responsiveRows([
              chart('Delivered weight by material', byMaterial, share: true),
              chart('Your orders · transport costs', {
                'Separate pickups': solo,
                'Booked transport': actual,
              }, unit: '₹'),
            ]),
          ],
        ],
        ...paged<J>('Passports', done.toList().reversed.cast<J>(), passport),
      ],
    );
    return LoopShell(
      key: shell,
      tabs: isTransporter
          ? const ['Opportunities', 'Trips', 'Earnings', 'Profile']
          : isIndividual
          ? const ['Supply', 'Demand', 'Impact']
          : isCollector
          ? const ['Opportunities', 'Trips', 'Impact']
          : LoopShell.defaultTabs,
      icons: isTransporter
          ? const [
              Icons.explore_outlined,
              Icons.local_shipping_outlined,
              Icons.account_balance_wallet_outlined,
              Icons.person_outline,
            ]
          : isIndividual
          ? const [
              Icons.storefront,
              Icons.inventory_2_outlined,
              Icons.eco_outlined,
            ]
          : isCollector
          ? const [
              Icons.hub_outlined,
              Icons.local_shipping_outlined,
              Icons.eco_outlined,
            ]
          : LoopShell.defaultIcons,
      actions: [
        if (state['host'] == true && !simulation)
          modeAction(
            live ? 'Judging' : 'Live',
            live ? Icons.science_outlined : Icons.public,
            () => run(() async {
              final next = !live;
              state = await send('snapshot', {'live': next});
              live = next;
              resetFilters();
            }),
          ),
        if (cityDemo) modeAction('Exit demo', Icons.exit_to_app, toggleCity),
        if (!isTransporter &&
            state['locked'] != true &&
            !judging &&
            !cityDemo &&
            (demo || state['locked'] != false || !publicMarket))
          modeAction(
            demo ? 'Exit demo' : 'PET demo',
            demo ? Icons.exit_to_app : Icons.science_outlined,
            () => run(() async {
              final target = !demo;
              final data = await send(target ? 'seed' : 'snapshot', {
                'demo': target,
              });
              demo = target;
              resetFilters();
              state = data;
            }),
          ),
        IconButton(
          tooltip: 'Refresh',
          onPressed: () async {
            await update('snapshot');
            if (mounted && isCollector) await loadCollectorOpportunities();
          },
          icon: const Icon(Icons.refresh),
        ),
        if (MediaQuery.sizeOf(context).width >= 480)
          IconButton(
            tooltip: 'My profile',
            onPressed: openProfile,
            icon:
                user['avatar'] is String &&
                    (user['avatar'] as String).isNotEmpty
                ? CircleAvatar(
                    radius: 13,
                    backgroundImage: NetworkImage(
                      lotImageUrl(user['avatar'] as String, thumb: true)!,
                    ),
                  )
                : const Icon(Icons.person_outline),
          ),
        PopupMenuButton<String>(
          tooltip: 'Profile',
          icon: Icon(
            MediaQuery.sizeOf(context).width >= 480
                ? Icons.more_vert
                : Icons.account_circle_outlined,
          ),
          onSelected: (x) => x == 'view_profile'
              ? openProfile()
              : x == 'recurring'
              ? openRecurring()
              : x == 'pet'
              ? run(() async {
                  final next = await send('seed', {'demo': true});
                  demo = true;
                  state = next;
                  resetFilters();
                })
              : x == 'city'
              ? toggleCity()
              : x == 'profile'
              ? transact('profile', user)
              : signOut(),
          itemBuilder: (_) => [
            PopupMenuItem(
              enabled: false,
              child: Text(
                "${user['name']}\n${user['role']} · ${user['location']}",
              ),
            ),
            const PopupMenuItem(
              value: 'view_profile',
              child: Text('Profile & settings'),
            ),
            if (user['role'] == 'Industry')
              const PopupMenuItem(
                value: 'recurring',
                child: Text('Recurring materials & partners'),
              ),
            if (state['locked'] != true && !simulation)
              const PopupMenuItem(value: 'city', child: Text('Hyderabad demo')),
            if (!isTransporter && publicMarket && state['locked'] == false)
              const PopupMenuItem(value: 'pet', child: Text('100 kg PET demo')),
            if (!isTransporter && state['locked'] != true)
              const PopupMenuItem(
                value: 'profile',
                child: Text('Edit profile'),
              ),
            const PopupMenuItem(value: 'out', child: Text('Sign out')),
          ],
        ),
      ],
      pages: isTransporter
          ? [
              freightBoard(),
              driverTrips(),
              driverEarnings(),
              profilePage(embedded: true),
            ]
          : isIndividual
          ? [supplyPage, demandPage, impactPage]
          : isCollector
          ? [
              Column(
                children: [
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final (i, label) in const [
                        'Clusters',
                        'Buy & sell',
                        'Requests',
                      ].indexed)
                        ChoiceChip(
                          label: Text(label),
                          selected: collectorView == i,
                          onSelected: (_) => setState(() => collectorView = i),
                        ),
                    ],
                  ),
                  Expanded(
                    child: [
                      collectorOpportunitiesPage(),
                      supplyPage,
                      demandPage,
                    ][collectorView],
                  ),
                ],
              ),
              collectorTripsPage(),
              collectorImpactPage(),
            ]
          : [
              supplyPage,
              demandPage,
              market(
                'trips',
                'Trips',
                'trip',
                'Offer transport',
                'Find collectors by route, available capacity and price.',
              ),
              page(
                'Orders',
                'Show or scan a code at each handover. The buyer records recovery separately.',
                [
                  ...freightPanel(),
                  if (replay)
                    FilledButton.icon(
                      onPressed: () => transact('replay', {}),
                      icon: const Icon(Icons.replay),
                      label: const Text('Repeat PET demo'),
                    ),
                  if (orders.isEmpty) ...exampleHistory(false),
                  if (orders.isEmpty && examples.isEmpty)
                    tile(
                      'No orders yet',
                      'Match suppliers under Demand or accept an offer.',
                    ),
                  ...orderList('Orders', orders.cast<J>()),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8, bottom: 12),
                      child: OutlinedButton.icon(
                        onPressed: () => requestTransportDialog(),
                        icon: const Icon(Icons.local_shipping_outlined),
                        label: const Text('Request transport'),
                      ),
                    ),
                  ),
                ],
              ),
              impactPage,
            ],
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if ((judging && !cityDemo) || state['practiceGroup'] == true)
        const Material(
          color: forest,
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              width: double.infinity,
              child: Padding(
                padding: EdgeInsets.all(7),
                child: Text(
                  'JUDGING DEMO  /  Simulated trades, impact and images',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
            ),
          ),
        ),
      if (simulation)
        Material(
          color: forest,
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              width: double.infinity,
              child: Padding(
                padding: EdgeInsets.all(6),
                child: Text(
                  cityDemo
                      ? 'HYDERABAD  /  Private simulation • all roles enabled'
                      : 'DEMO  /  Illustrative costs • all roles enabled',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      Expanded(
        child: Stack(
          children: [
            AbsorbPointer(
              absorbing: busy,
              child: state.isEmpty ? auth() : home(),
            ),
            if (busy) const LinearProgressIndicator(),
          ],
        ),
      ),
    ],
  );
}
