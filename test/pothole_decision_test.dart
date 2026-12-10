import 'package:flutter_test/flutter_test.dart';
import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/features/ai/models/pothole_detection.dart';
import 'package:geo_tag_camera/features/ai/services/pothole_decision.dart';

/// Example response from the pothole API (same shape as ml/pothole/api/server.py).
Map<String, dynamic> apiJson({required List<Map<String, dynamic>> dets, String? overall}) => {
      'detected': dets.isNotEmpty,
      'category': dets.isNotEmpty ? 'POTHOLE' : null,
      'total_potholes': dets.length,
      'detections': dets,
      'overall_severity': overall,
      'max_confidence': dets.isEmpty ? 0.0 : dets.map((d) => d['confidence'] as double).reduce((a, b) => a > b ? a : b),
      'image_width': 640,
      'image_height': 640,
      'model_version': 'test',
      'severity_method': 'heuristic-v1',
      'notes': <String>[],
      'auto_accept_confidence': 0.5,
    };

Map<String, dynamic> det(double c, String sev) =>
    {'confidence': c, 'severity': sev, 'severity_confidence': 0.8, 'bounding_box': [10, 20, 110, 220]};

PotholeDecision decide(PotholeDetection? p, {String cat = ComplaintCategory.other, double conf = 0.35, String? citizen}) =>
    PotholeDecision.apply(
      category: cat,
      confidence: conf,
      needsReview: cat == ComplaintCategory.other,
      source: 'keywords',
      citizenCategory: citizen,
      pothole: p,
    );

void main() {
  test('parses API response and round-trips through storage map', () {
    final p = PotholeDetection.fromMap(apiJson(dets: [det(0.94, 'HIGH'), det(0.61, 'LOW')], overall: 'HIGH'));
    expect(p.totalPotholes, 2);
    expect(p.detections.first.boundingBox, [10, 20, 110, 220]);
    final again = PotholeDetection.fromMap(p.toMap());
    expect(again.overallSeverity, 'HIGH');
    expect(again.detections.length, 2);
  });

  test('API unreachable -> existing workflow unchanged', () {
    final d = decide(null, cat: ComplaintCategory.garbageWaste, conf: 0.8);
    expect(d.category, ComplaintCategory.garbageWaste);
    expect(d.priority, isNull);
  });

  test('one strong pothole -> road damage, priority from severity, accepted', () {
    final d = decide(PotholeDetection.fromMap(apiJson(dets: [det(0.9, 'MEDIUM')], overall: 'MEDIUM')));
    expect(d.category, ComplaintCategory.roadDamage);
    expect(d.priority, ComplaintPriority.medium);
    expect(d.needsReview, isFalse);
  });

  test('three HIGH potholes -> critical', () {
    final d = decide(PotholeDetection.fromMap(
        apiJson(dets: [det(0.9, 'HIGH'), det(0.8, 'HIGH'), det(0.7, 'LOW')], overall: 'HIGH')));
    expect(d.priority, ComplaintPriority.critical);
  });

  test('possible pothole on a photo the classifier calls garbage keeps garbage, goes to review', () {
    final d = decide(PotholeDetection.fromMap(apiJson(dets: [det(0.3, 'LOW')], overall: 'LOW')),
        cat: ComplaintCategory.garbageWaste, conf: 0.85);
    expect(d.category, ComplaintCategory.garbageWaste);
    expect(d.needsReview, isTrue);
    expect(d.priority, isNull);
  });

  test('auto-accept threshold comes from the model', () {
    final m = apiJson(dets: [det(0.6, 'LOW')], overall: 'LOW')..['auto_accept_confidence'] = 0.7;
    final d = decide(PotholeDetection.fromMap(m));
    expect(d.needsReview, isTrue); // 0.6 < 0.7: possible, not confident
  });

  test('weak detection goes to admin review', () {
    final d = decide(PotholeDetection.fromMap(apiJson(dets: [det(0.4, 'LOW')], overall: 'LOW')));
    expect(d.category, ComplaintCategory.roadDamage);
    expect(d.needsReview, isTrue);
  });

  test('citizen chose a different category -> review', () {
    final d = decide(PotholeDetection.fromMap(apiJson(dets: [det(0.9, 'LOW')], overall: 'LOW')),
        citizen: ComplaintCategory.waterLeakage);
    expect(d.needsReview, isTrue);
  });

  test('no pothole: garbage complaint continues unchanged', () {
    final d = decide(PotholeDetection.fromMap(apiJson(dets: [])), cat: ComplaintCategory.garbageWaste, conf: 0.85);
    expect(d.category, ComplaintCategory.garbageWaste);
    expect(d.needsReview, isFalse);
    expect(d.priority, isNull);
  });

  test('no pothole but text says road damage -> not auto-accepted', () {
    final d = decide(PotholeDetection.fromMap(apiJson(dets: [])), cat: ComplaintCategory.roadDamage, conf: 0.9);
    expect(d.needsReview, isTrue);
    expect(d.confidence, lessThanOrEqualTo(0.55));
  });
}
