import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:reloop_client/reloop_client.dart';
import 'package:image_picker/image_picker.dart';

import 'brand.dart';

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
  const Exchange({super.key});
  @override
  State<Exchange> createState() => _ExchangeState();
}

class _ExchangeState extends State<Exchange> {
  Client? api;
  String token = '', filter = 'All', role = 'Household';
  bool register = true, busy = false, demo = false;
  J state = {};
  bool live = false;
  bool get judging => state['judging'] == true;
  bool get buyer => ['Industry', 'Recycler'].contains(user['role']);
  bool get carrier => ['Transporter', 'Collector'].contains(user['role']);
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
      await api!.market.exchange(
        action,
        jsonEncode({'token': token, 'demo': demo, 'live': live, ...data}),
      ),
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
    state = await send(a, data);
  });
  Widget field(
    TextEditingController c,
    String label, {
    bool secret = false,
    bool numeric = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextField(
      controller: c,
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
      decoration: InputDecoration(labelText: label),
      items: [
        for (final v in names) DropdownMenuItem(value: v, child: Text(v)),
      ],
      onChanged: (v) => change(v!),
    ),
  );
  Widget title(String t) => Text(
    t,
    style: const TextStyle(
      fontSize: 26,
      fontWeight: FontWeight.w800,
      letterSpacing: -.8,
      color: forest,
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
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.all_inclusive, size: 42, color: forest),
                        SizedBox(width: 10),
                        Text(
                          'ReLoop',
                          style: TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w900,
                            color: forest,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Pool small batches of recyclables to fill industrial orders and share pickup costs.',
                    ),
                    const SizedBox(height: 26),
                    if (register) ...[
                      field(name, 'Name or organisation'),
                      field(city, 'City'),
                      dropdown(
                        ['Household', 'Industry', 'Transporter'],
                        role,
                        'Account type',
                        (v) => setState(() => role = v),
                      ),
                    ],
                    field(email, 'Email'),
                    field(password, 'Password · 8+ characters', secret: true),
                    FilledButton(
                      onPressed: () => run(() async {
                        final r = await send(register ? 'register' : 'login', {
                          'name': name.text,
                          'email': email.text,
                          'password': password.text,
                          'location': city.text,
                          'role': role,
                        });
                        token = r['token'];
                        password.clear();
                        state = await send('snapshot');
                      }),
                      child: Text(register ? 'Create account' : 'Sign in'),
                    ),
                    TextButton(
                      onPressed: () => setState(() => register = !register),
                      child: Text(
                        register
                            ? 'Already registered? Sign in'
                            : 'Create an account',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  Future<void> create(String type) async {
    final trip = type == 'trip', supply = type == 'supply';
    final loc = TextEditingController(text: user['location']),
        kg = TextEditingController(),
        price = TextEditingController(),
        km = TextEditingController(),
        desc = TextEditingController(),
        listingTitle = TextEditingController(),
        subtype = TextEditingController(),
        condition = TextEditingController(),
        recovery = TextEditingController();
    String mat = 'PET', msg = '';
    bool scanning = false;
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
                  OutlinedButton.icon(
                    icon: const Icon(Icons.add_a_photo_outlined),
                    label: Text(scanning ? 'Identifying…' : 'Scan a photo'),
                    onPressed: scanning
                        ? null
                        : () async {
                            refresh(() => scanning = true);
                            try {
                              final f = await ImagePicker().pickImage(
                                source: ImageSource.gallery,
                                maxWidth: 720,
                                maxHeight: 720,
                                imageQuality: 70,
                              );
                              if (f == null) return;
                              final bytes = base64Encode(await f.readAsBytes());
                              final mime = f.mimeType ?? 'image/jpeg';
                              if (bytes.length > 440000) {
                                throw const FormatException(
                                  'Use a smaller photo or enter details manually.',
                                );
                              }
                              final result = await send('scan', {
                                'image': bytes,
                                'mime': mime,
                              });
                              if (!ctx.mounted) return;
                              final known = kinds.contains(
                                result['materialCategory'],
                              );
                              mat = known
                                  ? result['materialCategory']
                                  : 'Other';
                              listingTitle.text = result['listingTitle'];
                              subtype.text = result['probableSubtype'];
                              condition.text = result['visibleCondition'];
                              recovery.text =
                                  (result['suggestedRecoveryMethods'] as List)
                                      .join('; ');
                              desc.text = result['description'];
                              msg = known
                                  ? "${result['source'] ?? 'NVIDIA'} suggestion. Verify material and fill in any missing details."
                                  : 'Material uncertain. Select the correct category.';
                            } on FormatException catch (e) {
                              msg = e.message;
                            } catch (_) {
                              msg = 'Could not classify this photo. Select the material manually.';
                            } finally {
                              if (ctx.mounted) refresh(() => scanning = false);
                            }
                          },
                  ),
                  const Text(
                    'ReLoop sends your photo to NVIDIA. If unavailable, a backup classifier estimates material only. Avoid personal information.',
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
                field(
                  kg,
                  trip ? 'Capacity (kg)' : 'Quantity (kg)',
                  numeric: true,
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
                if (supply) ...[
                  field(listingTitle, 'Listing title'),
                  field(subtype, 'Probable subtype'),
                  field(condition, 'Visible condition'),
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
                      Navigator.pop(ctx, {
                        'material': mat,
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
    final chosen = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text('${d['material']} • ${d['kg']} kg requested'),
        content: SizedBox(
          width: 460,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              title('${d['kg'] - r['left']} kg matched'),
              const Text('Same material, within budget • lowest price first'),
              const Divider(),
              for (final x in r['parts'])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(x['name']),
                  subtitle: Text(x['location']),
                  trailing: Text("${x['kg']} kg"),
                ),
              if (r['left'] > 0)
                Text("Still needed: ${r['left']} kg. Add more supply to book.")
              else ...[
                Text(
                  "Separate pickups: ₹${r['solo']} estimated at ₹180 per supplier.",
                ),
                if (r['options'].isEmpty)
                  const Text('No vehicle with enough capacity for this city.'),
                for (final t in r['options'])
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            "${t['name']} · ₹${t['cost']}",
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            "${t['km']} km detour · ₹${d['kg'] * d['price'] - t['cost']} net after transport (est.)",
                          ),
                          if (d['owner'] == user['id'])
                            FilledButton(
                              onPressed: () => Navigator.pop(ctx, t['id']),
                              child: const Text('Accept trip'),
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
    );
    if (chosen != null) {
      await update('accept', {
        'demandId': d['id'],
        'tripId': chosen,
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
        padding: const EdgeInsets.all(20),
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [title(heading), ?action],
          ),
          const SizedBox(height: 8),
          Text(subtitle),
          const SizedBox(height: 20),
          ...items,
        ],
      ),
    ),
  );
  Widget tile(
    String label,
    String detail, {
    Widget? button,
    String? image,
    IconData icon = Icons.recycling,
  }) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 5),
                Text(detail),
                ?button,
              ],
            ),
          ),
        ],
      ),
    ),
  );
  Widget market(
    String key,
    String heading,
    String type,
    String label,
    String hint,
  ) {
    final trip = type == 'trip', supply = type == 'supply';
    final rows = (state[key] as List).reversed.where(
      (v) => !supply || filter == 'All' || v['material'] == filter,
    );
    return page(
      heading,
      hint,
      [
        if (supply && judging) ...[
          tile(
            'Your collection board',
            "${user['location']}  •  ${user['role']}\n${(state['history'] as List).where((v) => v['kg'] > 0).length} active lots  ·  ${(state['offers'] as List).where((v) => v['status'] == 'Pending').length} pending offers",
            icon: Icons.home_outlined,
          ),
          if ((state['offers'] as List).isNotEmpty)
            ExpansionTile(
              initiallyExpanded: true,
              title: Text(buyer ? 'Sent offers' : 'Incoming offers'),
              children: [
                for (final o in state['offers'])
                  tile(
                    "${o['title']} · ₹${o['price']}/kg",
                    "${o['name']} • ${o['kg']} kg • ${o['status']}",
                    button:
                        o['status'] == 'Pending' && o['seller'] == user['id']
                        ? Wrap(
                            children: [
                              for (final yes in [true, false])
                                TextButton(
                                  onPressed: () => update('decideOffer', {
                                    'offerId': o['id'],
                                    'shortlist': yes,
                                  }),
                                  child: Text(yes ? 'Shortlist' : 'Decline'),
                                ),
                            ],
                          )
                        : null,
                  ),
              ],
            ),
          if ((state['history'] as List).isNotEmpty)
            ExpansionTile(
              title: const Text('My listing history'),
              children: [
                for (final h in state['history'])
                  tile(
                    h['listingTitle'] ?? h['material'],
                    "${h['originalKg'] ?? h['kg']} kg listed  ·  ${h['kg']} kg available",
                    image: h['image'],
                  ),
              ],
            ),
          if (!buyer)
            ExpansionTile(
              title: const Text('Buyer opportunities'),
              children: [
                for (final d in state['demands'])
                  if ((state['history'] as List).any(
                    (v) =>
                        v['kg'] > 0 &&
                        v['material'] == d['material'] &&
                        v['price'] <= d['price'],
                  ))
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
        if (supply)
          dropdown(
            ['All', ...kinds],
            filter,
            'Filter by material',
            (v) => setState(() => filter = v),
          ),
        if (rows.isEmpty)
          tile(
            'No matching posts',
            'Publish a post or switch to the PET demo.',
          ),
        for (final v in rows)
          trip
              ? tile(
                  "${v['name']} · ₹${v['cost']}",
                  "${v['origin'] ?? 'Pickup'} → ${v['location']} · ${v['capacity']} kg available · ${v['km']} km estimated detour",
                  icon: Icons.local_shipping_outlined,
                )
              : tile(
                  "${v['listingTitle'] ?? v['material']}  ·  ${v['kg']} kg",
                  "${v['name']} • ${v['location']}\n₹${v['price']}/kg  ${v['description'] ?? ''}\n${[if (v['listingTitle'] != null) v['material'], v['probableSubtype'], v['visibleCondition'], ...?(v['suggestedRecoveryMethods'] as List?)].whereType<String>().join(' · ')}",
                  image: v['image'],
                  button: supply
                      ? null
                      : TextButton.icon(
                          icon: const Icon(Icons.hub_outlined),
                          onPressed: () => match(v),
                          label: const Text('Match suppliers'),
                        ),
                ),
      ],
      action: demo || supply || (trip ? carrier : buyer)
          ? FilledButton.icon(
              onPressed: () => create(type),
              icon: const Icon(Icons.add),
              label: Text(label),
            )
          : null,
    );
  }

  Widget home() {
    final orders = state['orders'] as List;
    final done = orders.where((x) => x['status'] == 'Delivered');
    final kg = done.fold<int>(0, (n, x) => n + (x['kg'] as int));
    final savings = done.fold<int>(
      0,
      (n, x) => n + (x['solo'] as int) - (x['cost'] as int),
    );
    return LoopShell(
      actions: [
        if (state['host'] == true && !demo)
          TextButton(
            onPressed: () => run(() async {
              final next = !live;
              state = await send('snapshot', {'live': next});
              live = next;
              filter = 'All';
            }),
            child: Text(live ? 'Judging' : 'Live'),
          ),
        if (state['locked'] != true && !judging)
          TextButton(
            onPressed: () => run(() async {
              final target = !demo;
              final data = await send(target ? 'seed' : 'snapshot', {
                'demo': target,
              });
              demo = target;
              filter = 'All';
              state = data;
            }),
            child: Text(demo ? 'Exit demo' : 'PET demo'),
          ),
        IconButton(
          tooltip: 'Refresh',
          onPressed: () => update('snapshot'),
          icon: const Icon(Icons.refresh),
        ),
        PopupMenuButton<String>(
          tooltip: 'Profile',
          onSelected: (x) => run(() async {
            await send('logout');
            state = {};
            token = '';
            demo = false;
            register = false;
            live = false;
            filter = 'All';
          }),
          itemBuilder: (_) => [
            PopupMenuItem(
              enabled: false,
              child: Text(
                "${user['name']}\n${user['role']} · ${user['location']}",
              ),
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
          'Browse recyclable material by type and asking price.',
        ),
        market(
          'demands',
          'Demand',
          'demand',
          'Request material',
          'Match one industrial request with several suppliers.',
        ),
        market(
          'trips',
          'Trips',
          'trip',
          'Offer transport',
          'Transport quotes by destination, remaining capacity and estimated detour.',
        ),
        page('Orders', 'Confirm pickup as carrier, then delivery as buyer.', [
          if (orders.isEmpty)
            tile('No orders yet', 'Choose a full match under Demand.'),
          for (final o in orders.reversed)
            tile(
              "#${o['id']} · ${o['status']}",
              "${o['material']} · ${o['kg']} kg → ${o['location']}\n${o['trip']} · ₹${o['cost']}",
              button:
                  o['status'] == 'Accepted' &&
                      (o['carrier'] == user['id'] || judging && carrier)
                  ? TextButton(
                      onPressed: () => update('pickup', {'orderId': o['id']}),
                      child: const Text('Confirm pickup'),
                    )
                  : o['status'] == 'Collected' &&
                        (o['owner'] == user['id'] || judging && buyer)
                  ? TextButton(
                      onPressed: () => update('deliver', {'orderId': o['id']}),
                      child: const Text('Confirm delivery'),
                    )
                  : null,
            ),
        ]),
        page(
          'Impact',
          judging
              ? 'Simulated orders only. These are not real environmental achievements.'
              : 'Only confirmed deliveries count. Savings compare quotes with an illustrative ₹180 per separate pickup.',
          [
            tile(
              '$kg kg delivered',
              '${done.length} completed orders · ₹$savings estimated transport savings',
              icon: Icons.eco,
            ),
            for (final o in done)
              tile(
                "Material passport #${o['id']}",
                "${o['kg']} kg ${o['material']} • ${o['location']}\n${(o['parts'] as List).map((p) => "${p['name']}: ${p['kg']} kg").join(' • ')}\nDelivered ${o['updated']}",
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (judging)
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
      if (demo)
        const Material(
          color: forest,
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              width: double.infinity,
              child: Padding(
                padding: EdgeInsets.all(6),
                child: Text(
                  'DEMO  /  Illustrative costs • all roles enabled',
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
