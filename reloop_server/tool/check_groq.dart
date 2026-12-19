import 'dart:convert';
import 'dart:io';
import 'package:reloop_server/src/market.dart';

Future<void> main(List<String> args) async {
  for (final path in args) {
    final timer = Stopwatch()..start();
    try {
      final result = await scanPhoto({
        'mime': 'image/jpeg',
        'image': base64Encode(await File(path).readAsBytes()),
      }, null);
      print(
        '${File(path).uri.pathSegments.last}: HTTP 200 ${result['model']} ${(result['items'] as List).map((i) => i['materialCategory']).toList()} ${timer.elapsedMilliseconds}ms',
      );
    } on FormatException catch (e) {
      print('Scan failed: ${e.message} (${timer.elapsedMilliseconds}ms)');
      exitCode = 1;
    }
  }
}
