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
    return img.bakeOrientation(image);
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
  final uncertain = best < forest.length * 350 || label == 'Trash' || f[36] < 4;
  final category = uncertain ? 'Unknown' : label;
  const tips = {
    'Cardboard': 'Flatten dry boxes',
    'Glass': 'Separate glass by colour',
    'Plastic': 'Check the resin code',
    'Metal': 'Separate ferrous and nonferrous items',
    'Paper': 'Keep dry paper separate',
  };
  return {
    'source': 'ReLoop classifier',
    'materialCategory': category,
    'listingTitle': uncertain
        ? 'Material for sorting'
        : '$category for recovery',
    'probableSubtype': '',
    'visibleCondition': '',
    'suggestedRecoveryMethods': [
      tips[category] ?? 'Confirm material with a recycler',
    ],
    'description': uncertain
        ? 'Material uncertain. Please identify manually.'
        : 'Possible ${category.toLowerCase()} batch. Confirm grade and condition before pickup.',
  };
}
