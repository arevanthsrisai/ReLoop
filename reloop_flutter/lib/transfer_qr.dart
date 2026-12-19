import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:zxing2/qrcode.dart' as zx;

String? decodeFrame(int size, Int32List pixels) {
  try {
    final image = zx.RGBLuminanceSource(size, size, pixels);
    return zx.QRCodeReader()
        .decode(zx.BinaryBitmap(zx.HybridBinarizer(image)))
        .text;
  } catch (_) {
    return null;
  } // No complete symbol in this frame.
}

// QR contrast and the four-module quiet zone must not follow the app theme.
class TransferQr extends CustomPainter {
  TransferQr(this.value)
    : symbol = zx.Encoder.encode(value, zx.ErrorCorrectionLevel.m);
  final String value;
  final zx.QRCode symbol;
  @override
  void paint(Canvas canvas, Size size) {
    final matrix = symbol.matrix!;
    final cell = (size.shortestSide / (matrix.width + 8)).floorToDouble();
    final offset = (size.shortestSide - cell * matrix.width) ~/ 2;
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final ink = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (var y = 0; y < matrix.height; y++) {
      for (var x = 0; x < matrix.width; x++) {
        if (matrix.get(x, y) == 1) {
          canvas.drawRect(
            Rect.fromLTWH(offset + x * cell, offset + y * cell, cell, cell),
            ink,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(TransferQr oldDelegate) => value != oldDelegate.value;
}
