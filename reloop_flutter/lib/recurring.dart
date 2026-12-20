part of 'main.dart';

class RecurringPage extends StatefulWidget {
  final int uid;
  final String? preferredTransport;
  final Future<J> Function(String, J) send;
  const RecurringPage({
    super.key,
    required this.uid,
    this.preferredTransport,
    required this.send,
  });
  @override
  State<RecurringPage> createState() => _RecurringPageState();
}

class _RecurringPageState extends State<RecurringPage> {
  J data = {};
  bool busy = false;
  String error = '';
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load([
    String action = 'recurringView',
    J args = const {},
  ]) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final result = await widget.send(action, args);
      if (mounted) setState(() => data = result);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException
              ? e.message
              : 'Connection failed. Please refresh.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String summary(J p) =>
      "${p['quantity']} ${p['unit']} · ${p['frequency']} · ₹${p['price']}/${p['unit']} · ${p['quality']}${p['direction'] == 'Require' ? ' · ${_arrangement(p)}' : ''}";
  Future<void> form(String action, J initial, {bool agreement = false}) async {
    final draft = Map<String, dynamic>.of(initial);
    final terms = _Terms({
      'deliveryMethod': widget.preferredTransport,
      ...initial,
    });
    final key = GlobalKey<FormState>();
    Widget choice(String k, String label, List<String> values) {
      draft[k] ??= values.first;
      return DropdownButtonFormField<String>(
        decoration: InputDecoration(labelText: label),
        initialValue: draft[k],
        items: [
          for (final v in values) DropdownMenuItem(value: v, child: Text(v)),
        ],
        onChanged: (v) => draft[k] = v,
      );
    }

    Widget field(String k, String label, {bool numeric = false}) =>
        TextFormField(
          initialValue: draft[k]?.toString(),
          decoration: InputDecoration(labelText: label),
          maxLength: k == 'terms' ? 500 : 100,
          keyboardType: numeric
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          validator: (s) {
            if (s == null || s.trim().isEmpty) return 'Required';
            if (numeric) {
              final n = num.tryParse(s);
              if (n == null ||
                  !n.isFinite ||
                  n < 0 ||
                  n > 1000000 ||
                  (k == 'quantity' && n == 0)) {
                return 'Enter a valid amount';
              }
            }
            return null;
          },
          onChanged: (s) => draft[k] = numeric ? num.tryParse(s) : s.trim(),
        );
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text(
          agreement ? 'Partnership terms' : '${draft['direction']} regularly',
        ),
        content: Form(
          key: key,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: agreement
                ? [
                    field('terms', 'Schedule, quantity and pricing'),
                    choice('collection', 'Collection arrangements', [
                      'Buyer pickup',
                      'Supplier delivery',
                      'ReLoop',
                      if (draft['collection'] == 'Collector transport')
                        'Collector transport',
                      if (draft['collection'] == 'Seller delivery')
                        'Seller delivery',
                    ]),
                  ]
                : [
                    choice('category', 'Material category', kinds),
                    field('specific', 'Specific material'),
                    field('quantity', 'Quantity per cycle', numeric: true),
                    choice('unit', 'Unit', ['kg', 'pieces', 'litres']),
                    choice('frequency', 'Frequency', [
                      'Daily',
                      'Weekly',
                      'Monthly',
                      'Quarterly',
                    ]),
                    field(
                      'price',
                      'Preferred price per unit (₹)',
                      numeric: true,
                    ),
                    field('quality', 'Quality requirements'),
                    if (draft['direction'] == 'Require')
                      terms.fields(demand: true),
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
              if (key.currentState!.validate()) Navigator.pop(c, true);
            },
            child: Text(agreement ? 'Send terms' : 'Save'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await load(action, {
        ...{
          for (final e in draft.entries)
            if (!['budget', 'volume'].contains(e.key)) e.key: e.value,
        },
        if (!agreement && draft['direction'] == 'Require')
          ...terms.payload(demand: true),
      });
    }
  }

  Widget button(String label, VoidCallback fn) =>
      TextButton(onPressed: busy ? null : fn, child: Text(label));
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Recurring materials & partners'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: busy ? null : () => load(),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (busy) const LinearProgressIndicator(),
        if (error.isNotEmpty) Text(error),
        const Text('Which materials do you regularly require or generate?'),
        const Text(
          'These preferences do not publish stock, reserve inventory or create orders. Use them to discover compatible recurring partners and agree on ongoing collection terms.',
        ),
        Wrap(
          children: [
            button(
              'Add required material',
              () => form('recurringSave', {'direction': 'Require'}),
            ),
            button(
              'Add generated material',
              () => form('recurringSave', {'direction': 'Generate'}),
            ),
          ],
        ),
        for (final p in data['profiles'] ?? [])
          ListTile(
            title: Text("${p['direction']} · ${p['specific']}"),
            subtitle: Text(summary(p)),
            trailing: button('Edit', () => form('recurringSave', p)),
          ),
        const Divider(),
        const Text('Recommended suppliers and buyers'),
        if ((data['matches'] ?? []).isEmpty)
          const Text('No compatible recurring profiles yet.'),
        for (final m in data['matches'] ?? [])
          ListTile(
            title: Text(
              "${m['profile']['name']} · ${m['profile']['direction'] == 'Require' ? 'Buyer' : 'Supplier'} · ${m['profile']['specific']}",
            ),
            subtitle: Text(summary(m['profile'])),
            trailing: button(
              'Propose',
              () => form('recurringPropose', {
                'source': m['source'],
                'target': m['target'],
              }, agreement: true),
            ),
          ),
        const Divider(),
        const Text('Partnerships'),
        for (final a in data['partnerships'] ?? [])
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "${a['owner'] == widget.uid ? a['partnerName'] : a['name']} · ${a['specific']} · ${a['status']}",
                  ),
                  Text("${a['terms']} · ${a['collection']}"),
                  if (a['status'] != 'Terminated')
                    Wrap(
                      children: [
                        for (final op in [
                          'Edit',
                          if (a['status'] == 'Pending' &&
                              a['author'] != widget.uid)
                            'Accept',
                          if (a['status'] == 'Active') 'Pause',
                          if (a['status'] == 'Paused') 'Resume',
                          'Terminate',
                        ])
                          button(op, () async {
                            final args = {
                              'id': a['id'],
                              'revision': a['revision'],
                              'operation': op,
                            };
                            if (op == 'Edit') {
                              await form('recurringChange', {
                                ...args,
                                'terms': a['terms'],
                                'collection': a['collection'],
                              }, agreement: true);
                            } else {
                              if (op == 'Terminate') {
                                final yes = await showDialog<bool>(
                                  context: context,
                                  builder: (c) => AlertDialog(
                                    title: const Text('End this partnership?'),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(c),
                                        child: const Text('Cancel'),
                                      ),
                                      TextButton(
                                        onPressed: () => Navigator.pop(c, true),
                                        child: const Text('End partnership'),
                                      ),
                                    ],
                                  ),
                                );
                                if (yes != true || !mounted) return;
                              }
                              await load('recurringChange', args);
                            }
                          }),
                      ],
                    ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}
