import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:image/image.dart' as img;
import 'forest.dart';

final List forest = jsonDecode(
  utf8.decode(gzip.decode(base64Decode(modelData))),
);

// A decoded channel has 256 possible values. Count them instead of sorting
// thousands of doubles per crop. Keep gray as R+G+B until the last step.
class _Histogram {
  _Histogram(this.offset, int bins, [this.divisor = 1])
    : counts = Uint16List(bins);
  final Uint16List counts;
  final int offset, divisor;
  int n = 0, sum = 0, squares = 0;

  void add(int value) {
    counts[value + offset]++;
    n++;
    sum += value;
    squares += value * value;
  }

  void appendTo(List<double> out) {
    out.add(sum / (n * divisor));
    out.add(sqrt(n * squares - sum * sum) / (n * divisor));
    // Interpolate the same zero-based ranks as tools/train.py in one pass.
    var bin = 0, cumulative = counts.first;
    int at(int rank) {
      while (cumulative <= rank) {
        cumulative += counts[++bin];
      }
      return bin - offset;
    }

    for (final q in const [.1, .5, .9]) {
      final rank = q * (n - 1);
      final lower = at(rank.floor());
      final upper = at(rank.ceil());
      out.add((lower + (rank - rank.floor()) * (upper - lower)) / divisor);
    }
  }
}

List<double> features(img.Image image) {
  final out = <double>[];
  // decodePhoto already produces uint8; normalize direct callers too.
  if (image.format != img.Format.uint8) {
    image = image.convert(format: img.Format.uint8, numChannels: 3);
  }
  for (final margin in const [0, 12, 24]) {
    final channels = [
      for (var i = 0; i < 3; i++) _Histogram(0, 256),
      for (var i = 0; i < 3; i++) _Histogram(255, 511),
      _Histogram(0, 256),
      for (var i = 0; i < 3; i++) _Histogram(0, 766, 3),
    ];
    final last = List.filled(64, 0);
    for (var y = margin; y < 64 - margin; y++) {
      var prev = 0;
      for (var x = margin; x < 64 - margin; x++) {
        final pix = image.getPixel(
          x * image.width ~/ 64,
          y * image.height ~/ 64,
        );
        final r = pix.r.toInt(), g = pix.g.toInt(), b = pix.b.toInt();
        final v = r + g + b;
        channels[0].add(r);
        channels[1].add(g);
        channels[2].add(b);
        channels[3].add(r - g);
        channels[4].add(g - b);
        channels[5].add(r - b);
        channels[6].add(max(r, max(g, b)) - min(r, min(g, b)));
        channels[7].add(v);
        if (y > margin) channels[8].add((v - last[x]).abs());
        if (x > margin) channels[9].add((v - prev).abs());
        last[x] = prev = v;
      }
    }
    for (final c in channels) {
      c.appendTo(out);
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
