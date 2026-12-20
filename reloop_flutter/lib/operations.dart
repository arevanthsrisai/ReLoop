part of 'main.dart';

String localTime(dynamic stamp) {
  final t = DateTime.tryParse('$stamp')?.toLocal();
  return t == null
      ? 'Not scheduled'
      : '${t.toString().substring(0, 16)} local time';
}

// Accept keyboard input as well as the native pickers. Round-trip the
// calendar fields so e.g. 31 February cannot silently become a March date.
class _ScheduleField extends StatefulWidget {
  const _ScheduleField(
    this.label,
    this.onSaved, {
    this.optional = false,
    this.deadline,
    this.onChanged,
  });
  final String label;
  final bool optional;
  final DateTime? deadline;
  final ValueChanged<String?> onSaved;
  final ValueChanged<String?>? onChanged;
  @override
  State<_ScheduleField> createState() => _ScheduleFieldState();
}

class _ScheduleFieldState extends State<_ScheduleField> {
  final input = TextEditingController();
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> choose() async {
    final now = DateTime.now();
    final prior = DateTime.tryParse(input.text);
    final initial =
        prior != null &&
            prior.isAfter(now) &&
            prior.difference(now).inDays < 366
        ? prior
        : now.add(const Duration(hours: 1));
    final day = await showDatePicker(
      context: context,
      firstDate: now,
      lastDate: now.add(const Duration(days: 366)),
      initialDate: initial,
    );
    if (!mounted || day == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (!mounted || time == null) return;
    input.text = DateTime(
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    ).toString().substring(0, 16);
    final parsed = DateTime.tryParse(input.text);
    if (parsed != null && parsed.isAfter(DateTime.now())) {
      widget.onChanged?.call(parsed.toUtc().toIso8601String());
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: TextFormField(
      controller: input,
      onChanged: (raw) {
        final s = raw.trim();
        if (s.isEmpty) {
          widget.onChanged?.call(null);
          return;
        }
        final date = DateTime.tryParse(s);
        if (date != null &&
            date.toString().substring(0, 16) == s &&
            date.isAfter(DateTime.now())) {
          widget.onChanged?.call(date.toUtc().toIso8601String());
        }
      },
      decoration: InputDecoration(
        labelText: widget.label,
        helperText:
            'YYYY-MM-DD HH:mm · local time${widget.optional ? ' · optional' : ''}',
        helperMaxLines: 4,
        suffixIcon: IconButton(
          tooltip: 'Choose date and time',
          icon: const Icon(Icons.event_outlined),
          onPressed: choose,
        ),
      ),
      validator: (raw) {
        final s = raw!.trim();
        if (s.isEmpty && widget.optional) return null;
        final date = DateTime.tryParse(s);
        if (date == null || date.toString().substring(0, 16) != s) {
          return 'Use YYYY-MM-DD HH:mm';
        }
        final now = DateTime.now();
        if (!date.isAfter(now)) return 'Choose a future time';
        if (date.difference(now).inDays > 366) {
          return 'Choose a date within one year';
        }
        if (widget.deadline != null && date.isAfter(widget.deadline!)) {
          return 'Choose a time before the deadline';
        }
        return null;
      },
      onSaved: (v) => widget.onSaved(
        v!.trim().isEmpty
            ? null
            : DateTime.parse(v.trim()).toUtc().toIso8601String(),
      ),
    ),
  );
}

extension _Operations on _ExchangeState {
  Future<void> orderAction(
    J o,
    String action,
    String label,
    String explanation, {
    bool secure = false,
  }) async {
    final form = GlobalKey<FormState>();
    final data = <String, dynamic>{'orderId': o['id']};
    final delivery = action == 'deliver';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        void submit() {
          if (!form.currentState!.validate()) return;
          form.currentState!.save();
          Navigator.pop(ctx, true);
        }

        return AlertDialog(
          scrollable: true,
          title: Text('$label?'),
          content: SizedBox(
            width: 400,
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '#${o['id']} · ${o['kg']} kg ${o['material']} → ${o['location']}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(explanation),
                  if (const [
                    'dispute',
                    'failPickup',
                    'reject',
                  ].contains(action)) ...[
                    const SizedBox(height: 16),
                    TextFormField(
                      maxLength: 240,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Reason (optional)',
                        helperText: 'Visible to order participants. Do not include handoff codes.',
                        helperMaxLines: 5,
                      ),
                      onSaved: (v) {
                        if (v!.trim().isNotEmpty) data['reason'] = v.trim();
                      },
                    ),
                  ],
                  if (secure) ...[
                    const SizedBox(height: 16),
                    TextFormField(
                      autofocus: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      keyboardType: TextInputType.number,
                      textInputAction: delivery
                          ? TextInputAction.next
                          : TextInputAction.done,
                      onFieldSubmitted: delivery ? null : (_) => submit(),
                      decoration: InputDecoration(
                        labelText: delivery ? 'Delivery code' : 'Pickup code',
                      ),
                      validator: (s) => RegExp(r'^\d{6}$').hasMatch(s!.trim())
                          ? null
                          : 'Enter the six-digit code',
                      onSaved: (s) => data['code'] = s!.trim(),
                    ),
                  ],
                  if (delivery) ...[
                    const SizedBox(height: 16),
                    TextFormField(
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Received (kg)',
                        helperText:
                            'Leave blank for all ${o['kg']} kg. The remainder is marked rejected.',
                        helperMaxLines: 6,
                      ),
                      validator: (s) {
                        if (s!.trim().isEmpty) return null;
                        final kg = int.tryParse(s.trim()) ?? 0;
                        return kg > 0 && kg <= o['kg']
                            ? null
                            : 'Enter 1–${o['kg']} whole kg';
                      },
                      onSaved: (s) {
                        if (s!.trim().isNotEmpty) {
                          data['receivedKg'] = int.parse(s.trim());
                        }
                      },
                      onFieldSubmitted: (_) => submit(),
                    ),
                  ],
                  if (action == 'reschedule') ...[
                    if (o['deadline'] != null)
                      Text('Deadline: ${localTime(o['deadline'])}'),
                    _ScheduleField(
                      'Pickup time',
                      (v) => data['schedule'] = v,
                      deadline: DateTime.tryParse('${o['deadline']}'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(action == 'cancel' ? 'Keep order' : 'Back'),
            ),
            FilledButton(
              onPressed: submit,
              child: Text(action == 'reschedule' ? 'Save schedule' : label),
            ),
          ],
        );
      },
    );
    if (ok == true && mounted) await update(action, data);
  }

  List<Widget> handoff(J o) {
    final uid = user['id'];
    final parts = o['parts'] as List;
    final supplier = parts.any((p) => p['owner'] == uid);
    final coordinator = parts.any((p) => p['hubOwner'] == uid);
    final receiver = mine(o), driver = o['carrier'] == uid;
    if (uid == null || !(supplier || receiver || driver || coordinator)) {
      return [];
    }
    final accepted = o['status'] == 'Accepted',
        collected = o['status'] == 'Collected',
        failed = o['status'] == 'Failed';
    final expiry = DateTime.tryParse('${o['expiresAt']}');
    if ((accepted || failed) &&
        expiry != null &&
        !expiry.isAfter(DateTime.now())) {
      return [const Text('Reservation expired. Refresh to check its status.')];
    }
    final qr = o['handoverSteps'] is List;
    final active = accepted || collected;
    final secure =
        active && !simulation && !judging && o['secureHandoff'] == true;
    final stage = accepted ? 'pickup' : 'deliver';
    final step = accepted ? 'pickup' : 'delivery';
    final issuer = accepted
        ? (parts.length == 1 ? supplier : receiver)
        : driver;
    final target = accepted ? 'carrier' : 'buyer';
    final from = collected
        ? 'carrier'
        : parts.length == 1
        ? 'supplier'
        : 'buyer';
    final expires = DateTime.tryParse('${o['codeExpiresAt']}');
    final showCode =
        secure &&
        issuer &&
        o['handoffCode'] != null &&
        (o['codeStage'] == null || o['codeStage'] == stage) &&
        (expires == null || expires.isAfter(DateTime.now()));
    Widget secondary(String action, String label, String detail) => TextButton(
      onPressed: () => orderAction(o, action, label, detail),
      child: Text(label),
    );
    return [
      if (qr) ...transferSteps(o),
      if (!qr && secure && issuer) ...[
        if (showCode)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: context.soft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(accepted ? 'Pickup code' : 'Delivery code'),
                Semantics(
                  liveRegion: true,
                  label: '${o['handoffCode']}'.split('').join(' '),
                  excludeSemantics: true,
                  child: Text(
                    '${o['handoffCode']}',
                    style: TextStyle(
                      color: context.accent,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 2,
                    ),
                  ),
                ),
                if (expires != null) Text('Expires ${localTime(expires)}'),
              ],
            ),
          ),
        Text('Share only with the $target at $step.'),
        OutlinedButton(
          onPressed: () =>
              update('issueCode', {'orderId': o['id'], 'stage': stage}),
          child: Text(showCode ? 'Replace $step code' : 'Issue $step code'),
        ),
      ],
      if (!qr && active && (accepted ? driver : receiver)) ...[
        if (secure && !issuer) Text('Ask the $from for the $step code.'),
        FilledButton(
          onPressed: () => secure
              ? orderAction(
                  o,
                  stage,
                  'Confirm $step',
                  'Enter the code from the $from at the handoff.',
                  secure: true,
                )
              : update(stage, {'orderId': o['id']}),
          child: Text('Confirm $step'),
        ),
        if (collected && !secure)
          secondary(
            'deliver',
            'Record partial delivery',
            'Confirm the weight received.',
          ),
      ],
      if (failed && receiver)
        FilledButton(
          onPressed: () => orderAction(
            o,
            'reschedule',
            'Reschedule pickup',
            'Choose the next pickup date and time.',
          ),
          child: const Text('Reschedule pickup'),
        ),
      if (active || (failed && receiver))
        Wrap(
          spacing: 8,
          children: [
            if (accepted && driver && o['pickedQuantity'] == null)
              secondary(
                'failPickup',
                'Report failed pickup',
                'The buyer can reschedule or cancel this pickup.',
              ),
            if ((accepted || failed) && receiver && o['pickedQuantity'] == null)
              secondary(
                'cancel',
                'Cancel order',
                'Cancel this booking before collection?',
              ),
            if (collected && receiver && o['deliveredQuantity'] == null)
              secondary(
                'reject',
                'Reject delivery',
                'Reject the whole shipment. To accept some material, record the received weight instead.',
              ),
            if (active)
              secondary(
                'dispute',
                'Open dispute',
                'This stops normal pickup and delivery. Only proceed if there is a problem with this order.',
              ),
          ],
        ),
    ];
  }
}
