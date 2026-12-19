import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:image/image.dart' as img;

const _maxPixels = 4000000;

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
      'Choose a valid single JPEG, PNG or WebP photo under 4 megapixels.',
    );
  }
}

// Never transmit the original container or its location metadata.
Uint8List encodeStrippedJpeg(
  img.Image photo, {
  int maxEdge = 1200,
  int quality = 82,
}) {
  final resized = max(photo.width, photo.height) <= maxEdge
      ? photo
      : img.copyResize(
          photo,
          width: photo.width >= photo.height ? maxEdge : null,
          height: photo.height > photo.width ? maxEdge : null,
          interpolation: img.Interpolation.average,
        );
  resized.exif = img.ExifData();
  resized.iccProfile = null;
  return Uint8List.fromList(img.encodeJpg(resized, quality: quality));
}

String visionJpeg(img.Image photo) {
  for (final edge in [1600, 1200, 800, 512]) {
    final bytes = encodeStrippedJpeg(photo, maxEdge: edge, quality: 80);
    if (bytes.length <= 174000) return base64Encode(bytes);
  }
  throw const FormatException('Use a smaller photo.');
}
