import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:reloop_client/reloop_client.dart';
import 'package:image_picker/image_picker.dart';

import 'brand.dart';
import 'city_stub.dart' if (dart.library.js_interop) 'city_web.dart';
part 'workflows.dart';
part 'circularity.dart';
part 'operations.dart';
part 'hubs.dart';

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
  'PET',
  'HDPE',
  'Plastic',
  'Wood',
  'Textiles',
  'Reusable',
  'Metal',
  'Other',
  'Glass',
  'Aluminium',
  'Steel',
  'Paper',
  'Cardboard',
];
void main() => runApp(
  MaterialApp(
    title: 'ReLoop',
    theme: loopTheme(),
    debugShowCheckedModeBanner: false,
    home: const Exchange(),
  ),
);

class Exchange extends StatefulWidget {
  const Exchange({super.key, this.exchange, this.pickPhoto});
  final Future<XFile?> Function(ImageSource)? pickPhoto;
  final Future<J> Function(String, J)? exchange;
  @override
  State<Exchange> createState() => _ExchangeState();
}

class _ExchangeState extends State<Exchange> {
  Client? api;
  String token = '', filter = 'All', role = 'Household';
  String hubFilter = '';
  bool ownOnly = false;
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
              style: const TextStyle(
                color: forest,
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
    if (MediaQuery.textScalerOf(context).scale(14) > 18 &&
        MediaQuery.sizeOf(context).width < 620) {
      return IconButton(tooltip: label, onPressed: activate, icon: Icon(icon));
    }
    return TextButton(onPressed: activate, child: Text(label));
  }

  final searches = <String, String>{};
  int searchEpoch = 0;
  void resetFilters() {
    searchEpoch++;
    searches.clear();
    pages.clear();
    filter = 'All';
    hubFilter = '';
    ownOnly = false;
  }

  bool register = true, busy = false, demo = false;
  J state = {};
  bool live = false;
  bool get cityDemo => state['cityDemo'] == true;
  bool get simulation => demo || cityDemo;
  bool get judging => state['judging'] == true;
  bool get buyer => [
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
      style: const TextStyle(
        fontSize: 28,
        fontWeight: FontWeight.w800,
        letterSpacing: -.8,
        color: forest,
      ),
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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        title(
                          register ? 'Create your account' : 'Welcome back',
                        ),
                        const SizedBox(height: 20),
                        if (register) ...[
                          field(name, 'Name or organisation'),
                          field(city, 'City'),
                          dropdown(
                            [
                              'Household',
                              'Industry',
                              'Recycler',
                              'Transporter',
                              'Collector',
                              'Commercial',
                              'Aggregator',
                              'Repairer',
                              'Manufacturer',
                              'Municipal',
                            ],
                            role,
                            'Account type',
                            (v) => setState(() => role = v),
                          ),
                        ],
                        field(email, 'Email'),
                        field(
                          password,
                          'Password · 8+ characters',
                          secret: true,
                        ),
                        FilledButton(
                          onPressed: busy
                              ? null
                              : () => run(() async {
                                  final r = await send(
                                    register ? 'register' : 'login',
                                    {
                                      'name': name.text,
                                      'email': email.text,
                                      'password': password.text,
                                      'location': city.text,
                                      'role': role,
                                    },
                                  );
                                  token = r['token'];
                                  password.clear();
                                  state = await send('snapshot');
                                }),
                          child: busy
                              ? Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Flexible(
                                      child: Text(
                                        register
                                            ? 'Creating account…'
                                            : 'Signing in…',
                                      ),
                                    ),
                                  ],
                                )
                              : Text(register ? 'Create account' : 'Sign in'),
                        ),
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => setState(() => register = !register),
                          child: Text(
                            register
                                ? 'Already registered? Sign in'
                                : 'Create an account',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  Future<void> create(String type, {bool guided = false}) async {
    final trip = type == 'trip', supply = type == 'supply';
    final loc = TextEditingController(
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
    final details = GlobalKey<FormState>();
    final extra = <String, dynamic>{};
    String mat = 'PET', msg = '', cadence = 'Once';
    bool scanning = false, allowFallback = false, localOnly = false;
    String grade = supply ? 'Mixed' : 'Any', plan = 'Auto';
    Future<void> scan(
      BuildContext ctx,
      StateSetter refresh,
      ImageSource source,
    ) async {
      refresh(() => scanning = true);
      try {
        final f = widget.pickPhoto != null
            ? await widget.pickPhoto!(source)
            : await ImagePicker().pickImage(
                source: source,
                maxWidth: 720,
                maxHeight: 720,
                imageQuality: 70,
              );
        if (!ctx.mounted || f == null) return;
        final bytes = base64Encode(await f.readAsBytes());
        if (!ctx.mounted) return;
        final mime = f.mimeType ?? 'image/jpeg';
        if (bytes.length > 440000) {
          throw const FormatException(
            'Use a smaller photo or enter details manually.',
          );
        }
        final result = await send('scan', {
          'image': bytes,
          'allowVisionFallback': allowFallback,
          'mime': mime,
        });
        if (!ctx.mounted) return;
        final known = kinds.contains(result['materialCategory']);
        mat = known ? result['materialCategory'] : 'Other';
        listingTitle.text = result['listingTitle'] ?? '';
        subtype.text = result['probableSubtype'] ?? '';
        condition.text = result['visibleCondition'] ?? '';
        recovery.text = (result['suggestedRecoveryMethods'] ?? const []).join(
          '; ',
        );
        desc.text = result['description'] ?? '';
        msg =
            "Source: ${result['source'] ?? 'not reported'}. ${known ? 'Check the suggestion' : 'Material uncertain. Try a brighter photo of one item, or choose Other'} and correct the fields below before publishing.${!known || mat == 'Plastic' || guided ? ' For bottles, use PET only for marking 1, HDPE for 2. Otherwise keep Plastic if confirmed.' : ''}";
      } on FormatException catch (e) {
        msg = e.message;
      } catch (_) {
        msg = 'Could not classify this photo. Select the material manually.';
      } finally {
        if (ctx.mounted) refresh(() => scanning = false);
      }
    }

    final data = await showDialog<J>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          scrollable: true,
          title: Text(
            trip
                ? 'Offer transport'
                : supply
                ? 'List material'
                : 'Request material',
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (supply) ...[
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: allowFallback,
                    onChanged: scanning
                        ? null
                        : (v) => refresh(() => allowFallback = v ?? false),
                    title: const Text(
                      'Allow another hosted vision provider if configured',
                    ),
                    subtitle: const Text(
                      'Optional. Otherwise only NVIDIA and the ReLoop classifier are used.',
                    ),
                  ),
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
                  if (scanning) ...[
                    const LinearProgressIndicator(),
                    const Text('Identifying…'),
                  ],
                  const Text(
                    'Photo optional. ReLoop sends it to NVIDIA; the backup classifier estimates material only. Avoid personal information. You can enter or correct all details manually.',
                  ),
                  if (msg.isNotEmpty)
                    Text(msg, style: const TextStyle(color: forest)),
                  const SizedBox(height: 12),
                ],
                if (!trip)
                  dropdown(
                    kinds,
                    mat,
                    'Material',
                    (v) => refresh(() => mat = v),
                  ),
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
                      subtitle: const Text('Match within the requested city.'),
                    ),
                  ],
                ],
                field(
                  kg,
                  trip ? 'Capacity (kg)' : 'Quantity (kg)',
                  onChanged: (_) => refresh(() {}),
                  numeric: true,
                ),
                if (!trip)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      estimate(state['supplies'], mat, int.tryParse(kg.text)),
                      style: const TextStyle(
                        color: forest,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                field(
                  price,
                  trip
                      ? 'Transport quote (₹)'
                      : supply
                      ? 'Asking price (₹/kg)'
                      : 'Buyer offer (₹/kg)',
                  numeric: true,
                ),
                field(loc, trip ? 'Destination city' : 'City'),
                if (trip) field(km, 'Estimated detour (km)', numeric: true),
                if (!supply)
                  Form(
                    key: details,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _ScheduleField(trip ? 'Available from' : 'Deadline', (
                          v,
                        ) {
                          if (v != null) {
                            extra[trip ? 'availableAt' : 'deadline'] = v;
                          }
                        }, optional: true),
                        if (trip) ...[
                          const Text(
                            'Detour costs · optional',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: forest,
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
                  field(delivery, 'Delivery fee (₹, optional)', numeric: true),
                  field(listingTitle, 'Listing title'),
                  field(subtype, 'Probable subtype'),
                  field(condition, 'Visible condition'),
                  const Text(
                    'Prefer safe reuse first, then repair. Separate damaged materials for a suitable recycler. Never reuse contaminated packaging for food.',
                  ),
                  field(recovery, 'Recovery methods (separate with ;)'),
                  field(desc, 'Description'),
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
                            price,
                            if (trip) km,
                            if (delivery.text.trim().isNotEmpty) delivery,
                          ].any((c) => (int.tryParse(c.text) ?? 0) <= 0) ||
                          loc.text.trim().isEmpty) {
                        refresh(
                          () => msg = 'Enter positive whole numbers and a city',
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
                        'material': mat,
                        if (supply) 'quality': grade,
                        if (!supply && !trip) ...{
                          'minQuality': grade,
                          'recovery': plan,
                          'localOnly': localOnly,
                        },
                        if (supply) ...{
                          'cadence': cadence,
                          if (hub.text.trim().isNotEmpty)
                            'hub': hub.text.trim(),
                          if (delivery.text.trim().isNotEmpty)
                            'deliveryCost': int.parse(delivery.text),
                        },
                        trip ? 'capacity' : 'kg': int.parse(kg.text),
                        trip ? 'cost' : 'price': int.parse(price.text),
                        'location': loc.text,
                        'km': int.tryParse(km.text),
                        'description': desc.text,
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
        ),
      ),
    );
    if (data != null) await update(type, data);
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
    var cost = '${r['solo']}';
    final chosen = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          scrollable: true,
          title: Text('${d['material']} • ${d['kg']} kg requested'),
          content: SizedBox(
            width: 460,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                title('${d['kg'] - r['left']} kg matched'),
                Text(
                  r['explanation'] ??
                      'Same material, within budget • lowest price first',
                ),
                if ((r['explanation'] ?? '').contains('CO₂'))
                  const Text(carbonNote),
                const Divider(),
                for (final x in r['parts'])
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(x['name']),
                    subtitle: Text(
                      "${x['location']}${(x['hub'] ?? '') == '' ? '' : ' · ${x['hub']}'} · ₹${x['price'] ?? d['price']}/kg${partInfo(x)}",
                    ),
                    trailing: Text("${x['kg']} kg"),
                  ),
                if (r['left'] > 0)
                  Text(
                    canBook
                        ? "Book $bookable kg now. ${r['left']} kg will remain open."
                        : "Still needed: ${r['left']} kg. Add more supply to book.",
                    style: const TextStyle(
                      color: forest,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                if (canBook) ...[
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
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: forest,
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
                                const Text(
                                  'Detour only · estimated',
                                  style: TextStyle(
                                    color: forest,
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
                                style: const TextStyle(
                                  color: Color(0xff944216),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            if (t['id'] == -1 &&
                                (int.tryParse(cost) ?? 0) > base)
                              const Text(
                                'Warning: Freight exceeds material value',
                                style: TextStyle(color: Color(0xff944216)),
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
                            landed(t, base, cost),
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
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.all(
          MediaQuery.sizeOf(context).width < 520 ? 14 : 28,
        ),
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [title(heading), ?action],
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: 15,
              height: 1.45,
              color: Color(0xff39584b),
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

  Widget tile(
    String label,
    String detail, {
    Widget? button,
    String? image,
    IconData icon = Icons.recycling,
  }) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 520 ? 14 : 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (MediaQuery.textScalerOf(context).scale(14) <= 21 ||
              MediaQuery.sizeOf(context).width >= 540) ...[
            if (image != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.network(
                  Uri.base.resolve('/lots/$image.png').toString(),
                  width: MediaQuery.sizeOf(context).width < 520 ? 52 : 94,
                  fit: BoxFit.cover,
                  semanticLabel: 'Material illustration',
                  errorBuilder: (_, e, t) => const Icon(Icons.recycling),
                ),
              )
            else
              CircleAvatar(
                backgroundColor: const Color(0xffe5f4dd),
                child: Icon(icon, color: forest),
              ),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: forest,
                    letterSpacing: -.25,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  detail.trim(),
                  style: const TextStyle(height: 1.5, color: Color(0xff39584b)),
                ),
                if (button != null) ...[const SizedBox(height: 12), button],
              ],
            ),
          ),
        ],
      ),
    ),
  );
  Set<String> get hubs => {
    for (final v in state['supplies'])
      if ((v['hub'] ?? '') != '') v['hub'] as String,
  };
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
    final rows = (state[key] as List).reversed.where(
      (v) =>
          (query.isEmpty ||
              [
                'name',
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
          (!supply ||
              ((filter == 'All' || v['material'] == filter) &&
                  (hubFilter.isEmpty || v['hub'] == hubFilter))),
    );
    return page(
      heading,
      hint,
      [
        if (supply) ...[
          if (cityDemo) collectionGuide(),
          dashboard(),
          if (canCreateHub || batches.isNotEmpty) hubPanel(),
          if (offers.isNotEmpty)
            ExpansionTile(
              key: const PageStorageKey('offers'),
              title: const Text('Offers'),
              initiallyExpanded:
                  !simulation &&
                  offers.any(
                    (o) =>
                        ['Pending', 'Shortlisted'].contains(o['status']) &&
                            o['seller'] == user['id'] ||
                        o['status'] == 'Countered' && mine(o),
                  ),
              children: paged<J>(
                'Offers',
                offers.reversed.cast<J>(),
                offerTile,
              ),
            ),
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
          if (!buyer && opportunities().isNotEmpty)
            ExpansionTile(
              key: const PageStorageKey('opportunities'),
              title: const Text('Buyer opportunities'),
              children: [
                for (final d in opportunities())
                  tile(
                    "${d['material']} · ${d['kg']} kg",
                    "${d['name']} • ${d['location']} • ₹${d['price']}/kg",
                    button: TextButton(
                      onPressed: () => match(d),
                      child: const Text('View collection'),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 16),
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
                        }),
                      ),
                      labelText: 'Search ${heading.toLowerCase()}',
                    ),
                    onChanged: (text) => setState(() {
                      searches[key] = text.trim().toLowerCase();
                      pages.remove(key);
                    }),
                  ),
                ),
              ),
            if (supply) ...[
              SizedBox(
                width: 210,
                child: dropdown(
                  ['All', ...kinds],
                  filter,
                  'Filter by material',
                  (v) => setState(() {
                    pages.remove('supplies');
                    filter = v;
                  }),
                ),
              ),
              if (hubs.isNotEmpty || hubFilter.isNotEmpty)
                SizedBox(
                  width: 210,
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
                  ownOnly = v;
                }),
                label: const Text('My posts'),
              ),
            ),
          ],
        ),
        if (supply && filter != 'All')
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(estimate(state['supplies'], filter, null)),
          ),
        if (rows.isEmpty)
          tile(
            'No matching posts',
            'Clear filters or refresh to check for new activity.',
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
                    ],
                  ),
                )
              : tile(
                  "${v['listingTitle'] ?? v['material']}  ·  ${v['kg']} kg",
                  "${v['name']} • ${v['location']}\n₹${v['price']}/kg  ${v['description'] ?? ''}${listingGrade(v, supply)}\n${[if (v['listingTitle'] != null) v['material'], v['probableSubtype'], v['visibleCondition'], ...?(v['suggestedRecoveryMethods'] as List?)].whereType<String>().where((s) => s.isNotEmpty).join(' · ')}${logistics(v).isEmpty ? '' : '\n${logistics(v)}'}",
                  image: v['image'],
                  button: Wrap(
                    spacing: 8,
                    children: [
                      cityButton(v),
                      if (mine(v) &&
                          v['round'] == null &&
                          v['guided'] != true &&
                          v['collectionId'] == null)
                        management(v, key),
                      if (supply &&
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
    icon: const Icon(Icons.map_outlined),
    label: const Text('City map'),
    onPressed: () => openCity(v['location']),
  );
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
    return LoopShell(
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
        if (state['locked'] != true && !judging && !cityDemo)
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
          onPressed: () => update('snapshot'),
          icon: const Icon(Icons.refresh),
        ),
        PopupMenuButton<String>(
          tooltip: 'Profile',
          icon: const Icon(Icons.account_circle_outlined),
          onSelected: (x) => x == 'city'
              ? toggleCity()
              : x == 'profile'
              ? transact('profile', user)
              : run(() async {
                  await send('logout');
                  state = {};
                  token = '';
                  demo = false;
                  register = false;
                  live = false;
                  resetFilters();
                }),
          itemBuilder: (_) => [
            PopupMenuItem(
              enabled: false,
              child: Text(
                "${user['name']}\n${user['role']} · ${user['location']}",
              ),
            ),
            if (state['locked'] != true && !simulation)
              const PopupMenuItem(value: 'city', child: Text('Hyderabad demo')),
            if (state['locked'] != true)
              const PopupMenuItem(
                value: 'profile',
                child: Text('Edit profile'),
              ),
            const PopupMenuItem(value: 'out', child: Text('Sign out')),
          ],
        ),
      ],
      pages: [
        market(
          'supplies',
          'Supply',
          'supply',
          'List material',
          cityDemo ? 'Follow the collection below or explore local offers.' : 'List a material or browse local asking prices. Try a private collection in Profile → Hyderabad demo.',
        ),
        market(
          'demands',
          'Demand',
          'demand',
          'Request material',
          'Compare eligible lots and transport costs. Book a full or partial match.',
        ),
        market(
          'trips',
          'Trips',
          'trip',
          'Offer transport',
          'Transport quotes by destination, remaining capacity and estimated detour.',
        ),
        page(
          'Orders',
          'Carriers confirm pickup. Buyers confirm delivery and record recovery.',
          [
            if (replay)
              FilledButton.icon(
                onPressed: () => transact('replay', {}),
                icon: const Icon(Icons.replay),
                label: const Text('Repeat PET demo'),
              ),
            if (orders.isEmpty)
              tile(
                'No orders yet',
                'Match suppliers under Demand or accept an offer.',
              ),
            ...paged<J>('Orders', orders.reversed.cast<J>(), orderCard),
          ],
        ),
        page(
          'Impact',
          judging || simulation || state['practiceGroup'] == true
              ? 'Simulated orders only. These are not real environmental achievements.'
              : 'Only confirmed deliveries count. Savings compare quotes with an illustrative ₹180 per separate pickup.',
          [
            if (replay)
              FilledButton.icon(
                onPressed: () => transact('replay', {}),
                icon: const Icon(Icons.replay),
                label: const Text('Repeat PET demo'),
              ),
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
            ...paged<J>(
              'Passports',
              done.toList().reversed.cast<J>(),
              passport,
            ),
          ],
        ),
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
