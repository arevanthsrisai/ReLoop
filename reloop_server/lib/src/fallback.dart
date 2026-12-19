import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:image/image.dart' as img;
import 'forest.dart';

final List forest = jsonDecode(
  utf8.decode(gzip.decode(base64Decode(modelData))),
);
List<double> features(img.Image image) {
  final out = <double>[];
  for (final margin in [0, 12, 24]) {
    final channels = List.generate(10, (_) => <double>[]);
    final last = List.filled(64, 0.0);
    for (var y = margin; y < 64 - margin; y++) {
      var prev = 0.0;
      for (var x = margin; x < 64 - margin; x++) {
        final pix = image.getPixel(
          x * image.width ~/ 64,
          y * image.height ~/ 64,
        );
        final r = pix.r.toDouble(),
            g = pix.g.toDouble(),
            b = pix.b.toDouble(),
            v = (r + g + b) / 3;
        final vals = [
          r,
          g,
          b,
          r - g,
          g - b,
          r - b,
          max(r, max(g, b)) - min(r, min(g, b)),
          v,
        ];
        for (var i = 0; i < 8; i++) {
          channels[i].add(vals[i]);
        }
        if (y > margin) channels[8].add((v - last[x]).abs());
        if (x > margin) channels[9].add((v - prev).abs());
        last[x] = prev = v;
      }
    }
    for (final c in channels) {
      c.sort();
      final m = c.reduce((a, b) => a + b) / c.length;
      out.addAll([
        m,
        sqrt(c.fold<double>(0, (sum, v) => sum + (v - m) * (v - m)) / c.length),
      ]);
      for (final q in [.1, .5, .9]) {
        final k = q * (c.length - 1);
        out.add(c[k.floor()] + (k - k.floor()) * (c[k.ceil()] - c[k.floor()]));
      }
    }
  }
  return out;
}

const _maxPixels = 2000000;

img.Image decodeUpload(String encoded, String mime) {
  try {
    return decodePhoto(base64Decode(encoded), mime: mime);
  } on FormatException {
    throw const FormatException(
      'Invalid image. Choose a smaller single JPEG, PNG or WebP photo.',
    );
  }
}

// Only the three supported decoders may inspect untrusted uploads.
img.Image decodePhoto(Uint8List bytes, {String? mime}) {
  try {
    if (bytes.length < 16 || bytes.length > 330000)
      throw const FormatException();
    final img.Decoder decoder;
    final String actual;
    if (bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255) {
      actual = 'image/jpeg';
      decoder = img.JpegDecoder(maxPixels: _maxPixels);
    } else if (bytes[0] == 137 && String.fromCharCodes(bytes, 1, 4) == 'PNG') {
      actual = 'image/png';
      decoder = img.PngDecoder(maxPixels: _maxPixels);
    } else if (String.fromCharCodes(bytes, 0, 4) == 'RIFF' &&
        String.fromCharCodes(bytes, 8, 12) == 'WEBP') {
      actual = 'image/webp';
      decoder = img.WebPDecoder()..maxPixels = _maxPixels;
    } else {
      throw const FormatException();
    }
    if (mime != null && actual != mime) throw const FormatException();
    final info = decoder.startDecode(bytes);
    if (info == null ||
        info.numFrames != 1 ||
        min(info.width, info.height) < 32 ||
        info.width * info.height > _maxPixels)
      throw const FormatException();
    final image = decoder.decodeFrame(0);
    if (image == null) throw const FormatException();
    final oriented = img.bakeOrientation(image);
    // Composite before resizing: hidden RGB must not influence inference.
    if (oriented.hasAlpha) {
      final opaque = img.Image(width: oriented.width, height: oriented.height)
        ..clear(img.ColorRgb8(255, 255, 255));
      return img.compositeImage(
        opaque,
        oriented.convert(format: img.Format.uint8, numChannels: 4),
      );
    }
    return oriented.convert(format: img.Format.uint8, numChannels: 3);
  } catch (_) {
    throw const FormatException(
      'Choose a valid single JPEG, PNG or WebP photo under 2 megapixels.',
    );
  }
}

// Never transmit the original container or its location metadata.
String visionJpeg(img.Image photo) {
  for (final edge in [720, 512, 360]) {
    final resized = max(photo.width, photo.height) <= edge
        ? photo
        : img.copyResize(
            photo,
            width: photo.width >= photo.height ? edge : null,
            height: photo.height > photo.width ? edge : null,
            interpolation: img.Interpolation.average,
          );
    resized.exif = img.ExifData();
    resized.iccProfile = null;
    final bytes = img.encodeJpg(resized, quality: 80);
    if (bytes.length <= 174000) return base64Encode(bytes);
  }
  throw const FormatException('Use a smaller photo.');
}

Map<String, dynamic> classify(Uint8List bytes) =>
    classifyPhoto(decodePhoto(bytes));

Map<String, dynamic> uncertainScan(String source) => {
  'source': source,
  'materialCategory': 'Unknown',
  'listingTitle': 'Material for sorting',
  'probableSubtype': '',
  'visibleCondition': '',
  'suggestedRecoveryMethods': recoveryTips('Unknown'),
  'description':
      'Material uncertain. Confirm manually or retake a well-lit photo of one item and its markings.',
};

// Abstention heuristic, not a calibrated probability of correctness.
bool reliableVotes(List<int> scores, int total, double contrast) {
  final ranked = scores.toList()..sort();
  return contrast >= 4 &&
      ranked.last >= total * .50 &&
      ranked.last - ranked[ranked.length - 2] >= total * .15;
}

List<String> recoveryTips(String category) => switch (category) {
  'PET' ||
  'HDPE' ||
  'Plastic' => ['Check the resin code', 'Separate plastics by confirmed type'],
  'Cardboard' => ['Keep boxes dry', 'Flatten empty boxes'],
  'Glass' => [
    'Keep broken glass separate',
    'Check which glass types the recycler accepts',
  ],
  'Paper' => ['Keep paper dry', 'Separate coated or soiled sheets'],
  'Metal' || 'Aluminium' || 'Steel' => [
    'Check the metal marking',
    'Keep batteries and pressurised cans separate',
  ],
  'Textiles' => ['Separate dry, reusable fabrics from scraps'],
  'Wood' => ['Keep treated wood separate from untreated offcuts'],
  'Reusable' => ['Check condition and suitability for reuse'],
  _ => [
    'Check for a material marking',
    'Ask a recycler before mixing with sorted items',
  ],
};

Map<String, dynamic> classifyPhoto(img.Image image) {
  final f = features(image);
  final scores = List.filled(labels.length, 0);
  for (final tree in forest) {
    var i = 0;
    while (true) {
      final List node = tree[i];
      final int key = node[0];
      if (key < 0) {
        for (var j = 0; j < scores.length; j++) {
          scores[j] += node[j + 1] as int;
        }
        break;
      }
      i = f[key] <= node[1] ? i + 1 : node[2];
    }
  }
  final best = scores.reduce(max);
  final label = labels[scores.indexOf(best)];
  if (label == 'Trash' ||
      !reliableVotes(scores, scores.reduce((a, b) => a + b), f[36])) {
    return uncertainScan('ReLoop classifier');
  }
  return {
    'source': 'ReLoop classifier',
    'materialCategory': label,
    'listingTitle': 'Possible $label for recovery',
    'probableSubtype': '',
    'visibleCondition': '',
    'suggestedRecoveryMethods': recoveryTips(label),
    'description':
        'Possible ${label.toLowerCase()}. Confirm material and condition before listing.',
  };
}
