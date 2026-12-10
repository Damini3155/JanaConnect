import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:geo_tag_camera/core/constants/api_constants.dart';
import 'package:geo_tag_camera/features/ai/models/pothole_detection.dart';

/// Client for the pothole inference API (ml/pothole/api/server.py).
///
/// Tries each configured base URL in order and remembers the one that worked.
/// Returns null when the API is not configured, unreachable or fails, so the
/// existing classification workflow continues unchanged.
class PotholeDetectionService {
  final http.Client _client;
  PotholeDetectionService({http.Client? client}) : _client = client ?? http.Client();

  static String? _workingUrl;

  bool get isConfigured => ApiConstants.potholeApiUrls.isNotEmpty;

  Future<PotholeDetection?> detect(String imagePath) async {
    if (!isConfigured || imagePath.isEmpty || !File(imagePath).existsSync()) return null;
    final urls = [
      if (_workingUrl != null) _workingUrl!,
      ...ApiConstants.potholeApiUrls.where((u) => u != _workingUrl),
    ];
    for (final base in urls) {
      try {
        final req = http.MultipartRequest('POST', Uri.parse('$base/v1/pothole/detect'))
          ..files.add(await http.MultipartFile.fromPath('image', imagePath));
        final streamed = await _client.send(req).timeout(ApiConstants.potholeApiTimeout);
        final body = await streamed.stream.bytesToString();
        if (streamed.statusCode != 200) {
          debugPrint('Pothole API $base -> ${streamed.statusCode}: $body');
          continue;
        }
        _workingUrl = base;
        return PotholeDetection.fromMap(jsonDecode(body) as Map<String, dynamic>);
      } catch (e) {
        debugPrint('Pothole API $base unavailable: $e');
      }
    }
    return null;
  }
}
