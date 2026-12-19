import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:reloop_flutter/main.dart';
import 'package:reloop_flutter/transfer_qr.dart';

import 'circularity_test.dart' show launch, snapshot, order;
import 'exchange_test.dart' show tapLabel;

void main() {
  const qr = 'RL1:Ax9b725rPq6TDM_52Ga41s-F';
  test('QR matrix decodes from a camera-format square with quiet zone', () {
    final matrix = TransferQr(qr).symbol.matrix!;
    const size = 384;
    final pixels = Int32List(size * size)..fillRange(0, size * size, -1);
    final cell = size ~/ (matrix.width + 8),
        start = (size - (size ~/ (matrix.width + 8)) * matrix.width) ~/ 2;
    for (var x = 0; x < matrix.width; x++) {
      for (var y = 0; y < matrix.height; y++) {
        if (matrix.get(x, y) == 1) {
          for (var i = 0; i < cell; i++) {
            final offset = (start + y * cell + i) * size + start + x * cell;
            pixels.fillRange(offset, offset + cell, 0);
          }
        }
      }
    }
    expect(decodeFrame(size, pixels), qr);
  });
  testWidgets(
    'Practice QR requires a review before confirmation on a small phone',
    (t) async {
      const leg = {
        'leg': 'pickup:1',
        'stage': 'pickup',
        'canShow': true,
        'canScan': true,
        'agreed': 6,
        'remaining': 6,
        'from': 'Supplier',
        'to': 'Driver',
      };
      final ticket = {
        'expiresAt': DateTime.now()
            .toUtc()
            .add(const Duration(minutes: 10))
            .toIso8601String(),
        'reference': 'ref',
        'quantity': 6,
      };
      int confirmations = 0;
      await launch(t, 320, (a, p) async {
        if (a == 'login') return {'token': 'test'};
        if (a == 'issueTransfer') {
          return {...ticket, 'qr': qr, 'manual': 'ABC23456'};
        }
        if (a == 'reviewTransfer') {
          expect(p['code'], qr);
          return {...ticket, ...leg};
        }
        if (a == 'confirmTransfer') {
          expect(p['quantity'], 6);
          expect(p['reference'], 'ref');
          confirmations++;
        }
        return {
          ...snapshot('Industry'),
          'orders': <J>[
            {
              ...order,
              'practiceTransfer': true,
              'status': confirmations == 0 ? 'Accepted' : 'Collected',
              'handoverSteps': confirmations == 0 ? [leg] : [],
            },
          ],
        };
      });
      for (final label in [
        'Sign in',
        'Orders',
        'Show QR Code',
        'Generate QR code',
        'Simulate scan',
      ]) {
        await tapLabel(t, label);
      }
      expect(confirmations, 0);
      expect(find.text('Actual transfer: 6 kg'), findsOneWidget);
      await tapLabel(t, 'Confirm handover');
      expect(confirmations, 1);
      expect(find.text('Show QR Code'), findsNothing);
    },
  );
}
