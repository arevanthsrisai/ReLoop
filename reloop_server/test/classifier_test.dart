import 'dart:io';
import 'package:test/test.dart';
import 'package:image/image.dart' as img;
import 'package:reloop_server/src/fallback.dart';

void main() {
  test('No material claim for a flat blank image', () {
    expect(
      classify(
        img.encodePng(img.Image(width: 80, height: 80)),
      )['materialCategory'],
      'Unknown',
    );
  });
  final dir = Platform.environment['TRASHNET_TEST_DIR'];
  if (dir != null) {
    test('Evaluate held-out TrashNet photos', () {
      int hits = 0, classified = 0;
      for (final type in ['cardboard', 'glass', 'plastic', 'metal', 'paper']) {
        for (final id in [1, 6, 11, 16, 21, 26, 31, 36, 41, 46]) {
          final file = File('$dir/$type$id.jpg');
          final result = classify(file.readAsBytesSync());
          final guess = result['materialCategory'];
          if (guess != 'Unknown') classified++;
          if (guess.toLowerCase() == type) hits++;
          if (id == 1 || id == 11) print('$type$id: $guess');
        }
      }
      print('50 photos: $classified classified, $hits correct');
      expect(hits, greaterThan(20));
    });
  }
}
