part of 'main.dart';

extension _Transfers on _ExchangeState {
  Future<void> openTransfer(J order, J leg, bool show) async {
    final result = await showDialog<J>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          _TransferDialog(order: order, leg: leg, show: show, send: send),
    );
    if (!mounted || state.isEmpty || result == null) return;
    updateState(() => state = result);
    note('Handover verified. Order #${order['id']} updated.');
    if (isCollector) await loadCollectorOpportunities();
  }

  List<Widget> transferSteps(J o) {
    final steps = (o['handoverSteps'] as List).cast<J>();
    final receipts = (o['transfers'] as List? ?? const []).cast<J>();
    final unit = o['unit'] ?? 'kg';
    final delivered = o['status'] == 'Delivered';
    final picked =
        delivered || o['collectedAt'] != null || o['status'] == 'Collected';
    final active = ['Accepted', 'Collected'].contains(o['status']);
    Widget mark(String label, bool done, dynamic stamp, dynamic quantity) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Icon(
                done ? Icons.check_circle : Icons.radio_button_unchecked,
                size: 19,
                color: done ? context.accent : context.subdued,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  '$label${done && stamp != null
                      ? ' · ${localTime(stamp)}'
                      : quantity != null
                      ? ' · $quantity / ${o['kg']} $unit'
                      : ''}',
                ),
              ),
            ],
          ),
        );
    return [
      mark('Order confirmed', true, o['acceptedAt'], null),
      mark('Pickup', picked, o['collectedAt'], o['pickedQuantity']),
      mark('Delivery', delivered, o['deliveredAt'], o['deliveredQuantity']),
      if (receipts.isNotEmpty)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text('Handover receipts (${receipts.length})'),
          children: [
            for (final r in receipts)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${r['quantity']} $unit · ${r['from']} → ${r['to']}',
                ),
                subtitle: Text(
                  '${localTime(r['at'])} · ${r['balance']} $unit left on this step\nRef ${r['reference']}',
                ),
              ),
          ],
        ),
      if (delivered && o['method'] == null)
        const Text('Delivered. Recovery has not been recorded.'),
      if (active && steps.isEmpty)
        const Text('Waiting for the other participants. Refresh for updates.'),
      if (active && (showDemoGuide || state['practiceGroup'] == true))
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            o['practiceTransfer'] == true
                ? 'Practice only · Show a QR, enter the quantity, then simulate the scan and review it. No live stock changes.'
                : 'Demo · Suppliers show pickup codes. The buyer shows the delivery code. The person moving the load scans and confirms each transfer.',
          ),
        ),
      for (final leg in steps)
        Container(
          margin: const EdgeInsets.only(top: 10, bottom: 6),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: context.soft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${leg['direct'] == true ? 'Direct ' : ''}${leg['stage']} · ${leg['remaining']} $unit remaining',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  demoTip(
                    'QR Handover Verification',
                    'The party handing over material generates a single-use QR or 8-character code for the exact quantity transferred. The receiving party scans or enters it to verify custody.',
                  ),
                ],
              ),
              Text('${leg['from']} → ${leg['to']}'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (leg['canShow'] == true)
                    FilledButton.icon(
                      onPressed: () => openTransfer(o, leg, true),
                      icon: const Icon(Icons.qr_code),
                      label: const Text('Show QR Code'),
                    ),
                  if (leg['canScan'] == true)
                    OutlinedButton.icon(
                      onPressed: () => openTransfer(o, leg, false),
                      icon: const Icon(Icons.qr_code_scanner),
                      label: const Text('Scan QR Code'),
                    ),
                ],
              ),
            ],
          ),
        ),
    ];
  }
}

class _TransferDialog extends StatefulWidget {
  const _TransferDialog({
    required this.order,
    required this.leg,
    required this.show,
    required this.send,
  });
  final J order, leg;
  final bool show;
  final Future<J> Function(String, J) send;
  @override
  State<_TransferDialog> createState() => _TransferDialogState();
}

class _TransferDialogState extends State<_TransferDialog> {
  late final quantity = TextEditingController(
    text: '${widget.leg['remaining']}',
  );
  final manual = TextEditingController();
  J? ticket, review;
  String proof = '', error = '';
  bool busy = false, polling = false;
  late bool camera = !widget.show;
  Timer? clock;
  J get ref => {'orderId': widget.order['id'], 'leg': widget.leg['leg']};
  int get remaining =>
      DateTime.parse((review ?? ticket)!['expiresAt'])
          .difference(DateTime.now())
          .inSeconds;
  @override
  void dispose() {
    clock?.cancel();
    quantity.dispose();
    manual.dispose();
    super.dispose();
  }

  void track() {
    clock?.cancel();
    clock = Timer.periodic(const Duration(seconds: 1), (timer) async {
      if (!mounted) return;
      if (remaining <= 0) {
        timer.cancel();
      }
      setState(() {});
      if (timer.tick % 6 != 0 ||
          busy ||
          polling ||
          review != null ||
          ticket == null ||
          !timer.isActive) {
        return;
      }
      polling = true;
      final id = ticket!['reference'];
      try {
        final latest = await widget.send('snapshot', {});
        if (!mounted || busy || ticket?['reference'] != id || review != null) {
          return;
        }
        final order = (latest['orders'] as List)
            .where((o) => o['id'] == widget.order['id'])
            .firstOrNull;
        if ((order?['transfers'] as List? ?? []).any(
          (r) => r['reference'] == id,
        )) {
          timer.cancel();
          Navigator.pop(context, latest);
        }
      } catch (_) {
        /* A transient refresh error does not invalidate the QR. */
      } finally {
        polling = false;
      }
    });
  }

  Future<void> request(String action, J args) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
      camera = false;
    });
    try {
      final data = await widget.send(action, {...ref, ...args});
      if (!mounted) return;
      if (data['error'] != null) throw FormatException(data['error']);
      if (action == 'confirmTransfer') {
        clock?.cancel();
        Navigator.pop(context, data);
        return;
      }
      if (action == 'issueTransfer') {
        ticket = data;
      } else {
        review = data;
        proof = args['code'];
      }
      track();
    } on FormatException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Connection interrupted. Refresh the order before retrying.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void scan(String code) {
    if (!RegExp(r'^RL1:[a-zA-Z0-9_-]{24}$').hasMatch(code) &&
        !RegExp(r'^[A-HJ-NP-Z2-9]{8}$').hasMatch(code)) {
      setState(() {
        camera = false;
        error = 'Invalid code. Scan a ReLoop QR or enter all eight characters.';
      });
      return;
    }
    request('reviewTransfer', {'code': code});
  }

  void reset() {
    clock?.cancel();
    setState(() {
      review = null;
      ticket = null;
      error = '';
      proof = '';
      manual.clear();
      camera = !widget.show;
    });
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.order, leg = review ?? widget.leg;
    final unit = o['unit'] ?? 'kg';
    final current = review ?? ticket;
    final expired = current != null && remaining <= 0;
    final actual = current?['quantity'];
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        scrollable: true,
        title: Text(
          '${review != null
              ? 'Review'
              : widget.show
              ? 'Show'
              : 'Scan'} ${leg['stage']} · #${o['id']}',
        ),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${o['material']} · ${leg['agreed']} $unit agreed',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                'From: ${leg['from']}\nTo: ${leg['to']}\nRemaining: ${leg['remaining']} $unit',
              ),
              const SizedBox(height: 12),
              if (actual != null)
                Text(
                  'Actual transfer: $actual $unit',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              if (actual != null && actual < leg['remaining'])
                Text(
                  'Partial handover · ${leg['remaining'] - actual} $unit will stay open. Use a new code for the balance.',
                  style: TextStyle(color: context.caution),
                ),
              if (expired) ...[
                Text(
                  'Code expired. Request a new code.',
                  style: TextStyle(color: context.palette.error),
                ),
                TextButton(
                  onPressed: busy ? null : reset,
                  child: const Text('Start again'),
                ),
              ] else if (review != null) ...[
                Text('Ref ${review!['reference']}'),
                const Text(
                  'Confirm only the amount physically transferred. If it differs, ask for a replacement code. Delivery does not verify recovery.',
                ),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () => request('confirmTransfer', {
                          'code': proof,
                          'quantity': actual,
                          'reference': review!['reference'],
                        }),
                  child: const Text('Confirm handover'),
                ),
                TextButton(
                  onPressed: busy ? null : reset,
                  child: const Text('Quantity differs'),
                ),
              ] else if (ticket != null) ...[
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 240),
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: Semantics(
                        label: 'Single-use handover QR code',
                        child: CustomPaint(painter: TransferQr(ticket!['qr'])),
                      ),
                    ),
                  ),
                ),
                const Text('Manual code', textAlign: TextAlign.center),
                SelectableText(
                  ticket!['manual'],
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(letterSpacing: 3, fontWeight: FontWeight.bold),
                ),
                Text(
                  'Expires in ${remaining ~/ 60}:${(remaining % 60).toString().padLeft(2, '0')} · Share only at handover.',
                  textAlign: TextAlign.center,
                ),
                if (o['practiceTransfer'] == true)
                  FilledButton(
                    onPressed: busy ? null : () => scan(ticket!['qr']),
                    child: const Text('Simulate scan'),
                  ),
                TextButton(
                  onPressed: busy ? null : reset,
                  child: const Text('Change quantity or replace code'),
                ),
              ] else if (widget.show) ...[
                TextField(
                  controller: quantity,
                  enabled: !busy,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Actual quantity ($unit)',
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'A new code replaces any previous code for this step. Enter a smaller amount for a partial transfer.',
                ),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () {
                          final n = int.tryParse(quantity.text.trim());
                          if (n == null || n <= 0 || n > leg['remaining']) {
                            setState(
                              () => error =
                                  'Enter a whole number from 1 to ${leg['remaining']}.',
                            );
                            return;
                          }
                          request('issueTransfer', {'quantity': n});
                        },
                  child: const Text('Generate QR code'),
                ),
              ] else ...[
                if (camera) ...[
                  const Text(
                    'Centre the QR in the frame. Video stays on your device.',
                  ),
                  transferCamera(scan),
                ] else
                  TextButton.icon(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            camera = true;
                            error = '';
                          }),
                    icon: const Icon(Icons.camera_alt_outlined),
                    label: const Text('Retry camera'),
                  ),
                const SizedBox(height: 12),
                TextField(
                  controller: manual,
                  enabled: !busy,
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'Manual code',
                    hintText: '8 characters',
                  ),
                  onTap: () {
                    if (camera) setState(() => camera = false);
                  },
                ),
                OutlinedButton(
                  onPressed: busy
                      ? null
                      : () => scan(manual.text.trim().toUpperCase()),
                  child: const Text('Review code'),
                ),
              ],
              if (busy) const LinearProgressIndicator(),
              if (error.isNotEmpty)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    style: TextStyle(color: context.palette.error),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
