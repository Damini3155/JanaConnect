import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/features/ai/models/pothole_detection.dart';

/// Final category / priority after combining the existing classifier with
/// the YOLO pothole model.
class PotholeDecision {
  final String category;
  final double confidence;
  final bool needsReview;
  final String source;
  final String? priority; // null = keep PriorityAgent result
  final int? severityScore;
  final String note;

  const PotholeDecision({
    required this.category,
    required this.confidence,
    required this.needsReview,
    required this.source,
    this.priority,
    this.severityScore,
    required this.note,
  });

  /// Rules (thresholds come with the model, chosen on its validation set):
  ///  * no model result (API off / unreachable) -> existing workflow unchanged
  ///  * confident pothole (>= auto-accept threshold) -> Road Damage / Pothole,
  ///    priority from estimated severity; review only if the citizen or the
  ///    classifier clearly said something else
  ///  * possible pothole (detected, below auto-accept) -> never auto-accepted:
  ///    goes to admin review. Category becomes Road Damage only if nothing
  ///    else specific was found; otherwise the existing category is kept
  ///  * no pothole -> never registered as a pothole; a "road damage" guess
  ///    from text / Gemini goes to admin review (may be a crack or wrong)
  static PotholeDecision apply({
    required String category,
    required double confidence,
    required bool needsReview,
    required String source,
    required String? citizenCategory,
    required PotholeDetection? pothole,
  }) {
    if (pothole == null) {
      return PotholeDecision(
        category: category,
        confidence: confidence,
        needsReview: needsReview,
        source: source,
        note: 'Pothole model not used',
      );
    }

    if (pothole.detected) {
      final agrees = category == ComplaintCategory.roadDamage;
      final citizenSaysOther = citizenCategory != null &&
          citizenCategory != ComplaintCategory.other &&
          citizenCategory != ComplaintCategory.roadDamage;
      final classifierSaysOther = !agrees && category != ComplaintCategory.other && confidence >= 0.70;

      final sev = pothole.overallSeverity ?? 'LOW';
      final many = pothole.totalPotholes >= 3;
      final priority = switch (sev) {
        'HIGH' => many ? ComplaintPriority.critical : ComplaintPriority.high,
        'MEDIUM' => ComplaintPriority.medium,
        _ => ComplaintPriority.low,
      };
      final score = (switch (sev) { 'HIGH' => 8, 'MEDIUM' => 6, _ => 3 } + (many ? 1 : 0)).clamp(1, 10);

      if (pothole.isConfident) {
        return PotholeDecision(
          category: ComplaintCategory.roadDamage,
          confidence: double.parse(
              (agrees ? (pothole.maxConfidence + 0.05).clamp(0.0, 0.99) : pothole.maxConfidence).toStringAsFixed(2)),
          needsReview: citizenSaysOther || classifierSaysOther,
          source: 'pothole_model+$source',
          priority: priority,
          severityScore: score,
          note: '${pothole.totalPotholes} pothole(s), severity $sev',
        );
      }

      // Possible pothole: admin decides.
      final keepExisting = classifierSaysOther || citizenSaysOther;
      return PotholeDecision(
        category: keepExisting ? category : ComplaintCategory.roadDamage,
        confidence: keepExisting ? confidence : pothole.maxConfidence,
        needsReview: true,
        source: 'pothole_model+$source',
        priority: keepExisting ? null : priority,
        severityScore: keepExisting ? null : score,
        note: 'Possible pothole (${(pothole.maxConfidence * 100).round()}%) — needs staff check',
      );
    }

    // No pothole in the photo.
    return PotholeDecision(
      category: category,
      confidence: category == ComplaintCategory.roadDamage ? confidence.clamp(0.0, 0.55) : confidence,
      needsReview: needsReview || category == ComplaintCategory.roadDamage,
      source: '$source+pothole_model',
      note: 'No pothole detected in photo',
    );
  }
}
