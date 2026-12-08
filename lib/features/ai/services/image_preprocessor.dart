import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// Result of [ImagePreprocessor.process].
class PreprocessedImage {
  /// PNG bytes, longest side [ImagePreprocessor.targetSize] px, orientation
  /// corrected — the same normalised input for every classification.
  final Uint8List normalizedPng;

  /// 64-bit difference hash (dHash) as 16 hex chars. Near-identical scenes
  /// give hashes that differ in only a few bits.
  final String dHash;

  const PreprocessedImage({required this.normalizedPng, required this.dHash});
}

/// Consistent image handling for AI classification and duplicate detection.
class ImagePreprocessor {
  ImagePreprocessor._();

  static const int targetSize = 768;

  /// Decode, orientation-correct and downscale the photo, then compute its
  /// perceptual hash. Returns null if the file is missing or unreadable.
  static Future<PreprocessedImage?> process(String path) async {
    try {
      if (path.isEmpty || !File(path).existsSync()) return null;
      final bytes = await File(path).readAsBytes();
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);

      // Native decoder (applies EXIF rotation) straight to the target size,
      // keeping the aspect ratio — fast even for 12 MP camera photos.
      final codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (w, h) {
          final scale = targetSize / math.max(w, h);
          if (scale >= 1) return ui.TargetImageSize(width: w, height: h);
          return ui.TargetImageSize(
            width: (w * scale).round(),
            height: (h * scale).round(),
          );
        },
      );
      final frame = await codec.getNextFrame();
      final image = frame.image;

      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final w = image.width, h = image.height;
      image.dispose();
      codec.dispose();
      if (png == null || rgba == null) return null;

      final hash = await compute(_dHash, _HashInput(rgba.buffer.asUint8List(), w, h));
      return PreprocessedImage(normalizedPng: png.buffer.asUint8List(), dHash: hash);
    } catch (e) {
      debugPrint('ImagePreprocessor: $e');
      return null;
    }
  }

  /// Number of differing bits between two hashes (0 = identical, 64 = opposite).
  static int hammingDistance(String a, String b) {
    if (a.length != b.length) return 64;
    var dist = 0;
    for (var i = 0; i < a.length; i += 8) {
      final end = math.min(i + 8, a.length);
      var x = int.parse(a.substring(i, end), radix: 16) ^ int.parse(b.substring(i, end), radix: 16);
      while (x != 0) {
        dist += x & 1;
        x >>= 1;
      }
    }
    return dist;
  }
}

class _HashInput {
  final Uint8List rgba;
  final int width;
  final int height;
  const _HashInput(this.rgba, this.width, this.height);
}

/// dHash: shrink to a 9x8 grayscale grid (box average, so it is robust to
/// noise and small shifts), then record whether each pixel is brighter than
/// its right-hand neighbour — 8 rows x 8 comparisons = 64 bits.
String _dHash(_HashInput input) {
  const gw = 9, gh = 8;
  final sums = List<double>.filled(gw * gh, 0);
  final counts = List<int>.filled(gw * gh, 0);

  for (var y = 0; y < input.height; y++) {
    final gy = y * gh ~/ input.height;
    for (var x = 0; x < input.width; x++) {
      final gx = x * gw ~/ input.width;
      final i = (y * input.width + x) * 4;
      final lum = 0.299 * input.rgba[i] + 0.587 * input.rgba[i + 1] + 0.114 * input.rgba[i + 2];
      sums[gy * gw + gx] += lum;
      counts[gy * gw + gx]++;
    }
  }
  final grid = List<double>.generate(gw * gh, (i) => counts[i] == 0 ? 0 : sums[i] / counts[i]);

  final sb = StringBuffer();
  var nibble = 0, bits = 0;
  for (var y = 0; y < gh; y++) {
    for (var x = 0; x < gw - 1; x++) {
      nibble = (nibble << 1) | (grid[y * gw + x] > grid[y * gw + x + 1] ? 1 : 0);
      if (++bits == 4) {
        sb.write(nibble.toRadixString(16));
        nibble = 0;
        bits = 0;
      }
    }
  }
  return sb.toString();
}
