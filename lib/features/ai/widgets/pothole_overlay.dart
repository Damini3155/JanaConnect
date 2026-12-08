import 'dart:io';
import 'package:flutter/material.dart';
import 'package:geo_tag_camera/features/ai/models/pothole_detection.dart';

Color potholeSeverityColor(String s) => switch (s) {
      'HIGH' => const Color(0xFFDC2626),
      'MEDIUM' => const Color(0xFFF59E0B),
      _ => const Color(0xFF16A34A),
    };

/// The complaint photo with the model's pothole boxes drawn on top.
class PotholeOverlayPhoto extends StatelessWidget {
  final String path;
  final PotholeDetection detection;
  final double height;

  const PotholeOverlayPhoto({super.key, required this.path, required this.detection, this.height = 240});

  @override
  Widget build(BuildContext context) {
    if (path.isEmpty || !File(path).existsSync() || detection.imageWidth == 0) return const SizedBox.shrink();
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        color: Colors.black,
        height: height,
        width: double.infinity,
        child: LayoutBuilder(builder: (context, c) {
          // Image is shown with BoxFit.contain; compute where it lands.
          final iw = detection.imageWidth.toDouble(), ih = detection.imageHeight.toDouble();
          final scale = (c.maxWidth / iw) < (c.maxHeight / ih) ? c.maxWidth / iw : c.maxHeight / ih;
          final w = iw * scale, h = ih * scale;
          return Center(
            child: SizedBox(
              width: w,
              height: h,
              child: Stack(fit: StackFit.expand, children: [
                Image.file(File(path), fit: BoxFit.fill),
                CustomPaint(painter: _BoxPainter(detection, scale)),
              ]),
            ),
          );
        }),
      ),
    );
  }
}

class _BoxPainter extends CustomPainter {
  final PotholeDetection d;
  final double scale;
  _BoxPainter(this.d, this.scale);

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < d.detections.length; i++) {
      final det = d.detections[i];
      if (det.boundingBox.length != 4) continue;
      final b = det.boundingBox;
      final color = potholeSeverityColor(det.severity);
      final rect = Rect.fromLTRB(b[0] * scale, b[1] * scale, b[2] * scale, b[3] * scale);
      canvas.drawRect(rect, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = color);
      final tp = TextPainter(
        text: TextSpan(
          text: ' #${i + 1} ${(det.confidence * 100).round()}% ${det.severity} ',
          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final top = (rect.top - tp.height).clamp(0.0, size.height - tp.height);
      canvas.drawRect(Rect.fromLTWH(rect.left, top, tp.width, tp.height), Paint()..color = color);
      tp.paint(canvas, Offset(rect.left, top));
    }
  }

  @override
  bool shouldRepaint(covariant _BoxPainter old) => old.d != d || old.scale != scale;
}
