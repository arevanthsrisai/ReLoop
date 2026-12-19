import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:image/image.dart' as img;

const _maxPixels = 48000000;
const groqMaxBase64Bytes = 3800000; // Strictly under Groq's 4 MB base64 limit.
const groqMaxImagesPerRequest = 3; // Groq's verified 3-image-per-request limit.

int maxUploadBytes() {
  final raw = Platform.environment['MAX_IMAGE_UPLOAD_BYTES']?.trim();
  final parsed = raw != null ? int.tryParse(raw) : null;
  if (parsed != null && parsed >= 1024 * 1024 && parsed <= 100 * 1024 * 1024) {
    return parsed;
  }
  return 50 * 1024 * 1024; // 50 MB default
}

String detectImageFormat(Uint8List bytes) {
  if (bytes.length < 12) {
    throw const FormatException(
      'Image file is too small or corrupted. Choose a valid photo.',
    );
  }
  if (bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255) {
    return 'image/jpeg';
  }
  if (bytes[0] == 137 && String.fromCharCodes(bytes, 1, 4) == 'PNG') {
    return 'image/png';
  }
  if (String.fromCharCodes(bytes, 0, 4) == 'RIFF' &&
      String.fromCharCodes(bytes, 8, 12) == 'WEBP') {
    return 'image/webp';
  }
  if (bytes[0] == 66 && bytes[1] == 77) {
    return 'image/bmp';
  }
  if ((bytes[0] == 73 && bytes[1] == 73 && bytes[2] == 42 && bytes[3] == 0) ||
      (bytes[0] == 77 && bytes[1] == 77 && bytes[2] == 0 && bytes[3] == 42)) {
    return 'image/tiff';
  }
  if (String.fromCharCodes(bytes, 0, 3) == 'GIF') {
    return 'image/gif';
  }
  if (String.fromCharCodes(bytes, 4, 8) == 'ftyp') {
    final brand = String.fromCharCodes(bytes, 8, 12).toLowerCase();
    if (['heic', 'heix', 'hevc', 'hevx', 'mif1', 'msf1'].contains(brand)) {
      return 'image/heic';
    }
  }
  throw const FormatException(
    'Unsupported image format. Please upload JPEG, PNG, WebP, BMP, TIFF, or GIF.',
  );
}

img.Image decodeUpload(String encoded, String? mime) {
  try {
    return decodePhoto(base64Decode(encoded), mime: mime);
  } on FormatException {
    rethrow;
  } catch (_) {
    throw const FormatException(
      'Invalid or corrupted image data. Choose a valid photo.',
    );
  }
}

img.Image decodePhoto(Uint8List bytes, {String? mime}) {
  final limit = maxUploadBytes();
  if (bytes.length > limit) {
    throw FormatException(
      'Image exceeds the ${(limit / (1024 * 1024)).round()} MB upload limit.',
    );
  }
  final actual = detectImageFormat(bytes);
  if (actual == 'image/heic') {
    throw const FormatException(
      'HEIC/HEIF photo cannot be decoded directly by the server. Please convert to JPEG or PNG in your device camera/browser.',
    );
  }
  try {
    final img.Decoder decoder = switch (actual) {
      'image/jpeg' => img.JpegDecoder(maxPixels: _maxPixels),
      'image/png' => img.PngDecoder(maxPixels: _maxPixels),
      'image/webp' => img.WebPDecoder()..maxPixels = _maxPixels,
      'image/bmp' => img.BmpDecoder(),
      'image/tiff' => img.TiffDecoder(),
      'image/gif' => img.GifDecoder(),
      _ => throw const FormatException('Unsupported image format.'),
    };
    final info = decoder.startDecode(bytes);
    if (info == null ||
        min(info.width, info.height) < 32 ||
        info.width * info.height > _maxPixels) {
      throw const FormatException(
        'Image dimensions must be at least 32px and under 48 megapixels.',
      );
    }
    final image = decoder.decodeFrame(0);
    if (image == null) {
      throw const FormatException('Could not decode image frame.');
    }
    final oriented = img.bakeOrientation(image);
    if (oriented.hasAlpha) {
      final opaque = img.Image(width: oriented.width, height: oriented.height)
        ..clear(img.ColorRgb8(255, 255, 255));
      return img.compositeImage(
        opaque,
        oriented.convert(format: img.Format.uint8, numChannels: 4),
      );
    }
    return oriented.convert(format: img.Format.uint8, numChannels: 3);
  } on FormatException {
    rethrow;
  } catch (_) {
    throw const FormatException(
      'Corrupted or unreadable image. Choose a valid JPEG, PNG, WebP, BMP, or TIFF photo.',
    );
  }
}

Uint8List encodeStrippedJpeg(
  img.Image photo, {
  int maxEdge = 1600,
  int quality = 85,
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
  // Do not unnecessarily shrink smaller images; adaptively fit Groq's 4 MB base64 cap.
  for (final (edge, q) in const [
    (2048, 86),
    (1600, 82),
    (1200, 78),
    (800, 74),
  ]) {
    final bytes = encodeStrippedJpeg(photo, maxEdge: edge, quality: q);
    final b64 = base64Encode(bytes);
    if (b64.length <= groqMaxBase64Bytes) return b64;
  }
  throw const FormatException('Photo is too large to analyze. Try a clearer crop.');
}

/// For a single high-resolution image (>= 2400px), produces the overview image
/// plus up to 2 detail crops (staying within Groq's 3-image-per-request limit).
List<String> prepareVisionImages(List<img.Image> photos) {
  if (photos.isEmpty) return const [];
  if (photos.length > 1) {
    return [
      for (final p in photos.take(groqMaxImagesPerRequest)) visionJpeg(p),
    ];
  }
  final photo = photos.single;
  final out = <String>[visionJpeg(photo)];
  final longEdge = max(photo.width, photo.height);
  if (longEdge >= 2400 && min(photo.width, photo.height) >= 1200) {
    final cw = (photo.width * 0.6).round();
    final ch = (photo.height * 0.6).round();
    final leftCrop = img.copyCrop(
      photo,
      x: 0,
      y: (photo.height - ch) ~/ 2,
      width: cw,
      height: ch,
    );
    final rightCrop = img.copyCrop(
      photo,
      x: photo.width - cw,
      y: (photo.height - ch) ~/ 2,
      width: cw,
      height: ch,
    );
    out.add(visionJpeg(leftCrop));
    out.add(visionJpeg(rightCrop));
  }
  return out;
}
