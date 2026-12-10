/// One pothole found by the YOLO model (ml/pothole).
class PotholeBox {
  final double confidence;

  /// [x1, y1, x2, y2] in pixels of the (EXIF-corrected) uploaded photo.
  final List<int> boundingBox;

  /// LOW / MEDIUM / HIGH — provisional heuristic estimate, not a trained label.
  final String severity;
  final double severityConfidence;

  const PotholeBox({
    required this.confidence,
    required this.boundingBox,
    required this.severity,
    required this.severityConfidence,
  });

  factory PotholeBox.fromMap(Map<String, dynamic> m) => PotholeBox(
        confidence: (m['confidence'] as num?)?.toDouble() ?? 0,
        boundingBox: ((m['bounding_box'] as List?) ?? const []).map((v) => (v as num).round()).toList(),
        severity: m['severity'] as String? ?? 'LOW',
        severityConfidence: (m['severity_confidence'] as num?)?.toDouble() ?? 0,
      );

  Map<String, dynamic> toMap() => {
        'confidence': confidence,
        'bounding_box': boundingBox,
        'severity': severity,
        'severity_confidence': severityConfidence,
      };
}

/// Response of the pothole inference API, stored with the complaint's AI analysis.
class PotholeDetection {
  final bool detected;
  final int totalPotholes;
  final List<PotholeBox> detections;
  final String? overallSeverity;
  final double maxConfidence;
  final int imageWidth;
  final int imageHeight;
  final String modelVersion;
  final String severityMethod;
  final List<String> notes;

  /// Confidence at or above which a pothole may be registered automatically
  /// (chosen on the validation set; shipped with the model).
  final double autoAcceptConfidence;

  bool get isConfident => detected && maxConfidence >= autoAcceptConfidence;

  const PotholeDetection({
    required this.detected,
    required this.totalPotholes,
    required this.detections,
    required this.overallSeverity,
    required this.maxConfidence,
    required this.imageWidth,
    required this.imageHeight,
    required this.modelVersion,
    this.severityMethod = 'heuristic-v1',
    this.notes = const [],
    this.autoAcceptConfidence = 0.5,
  });

  factory PotholeDetection.fromMap(Map<String, dynamic> m) {
    final dets = ((m['detections'] as List?) ?? const [])
        .map((d) => PotholeBox.fromMap(Map<String, dynamic>.from(d as Map)))
        .toList();
    return PotholeDetection(
      detected: m['detected'] as bool? ?? dets.isNotEmpty,
      totalPotholes: (m['total_potholes'] as num?)?.toInt() ?? dets.length,
      detections: dets,
      overallSeverity: m['overall_severity'] as String?,
      maxConfidence: (m['max_confidence'] as num?)?.toDouble() ??
          dets.fold<double>(0, (mx, d) => d.confidence > mx ? d.confidence : mx),
      imageWidth: (m['image_width'] as num?)?.toInt() ?? 0,
      imageHeight: (m['image_height'] as num?)?.toInt() ?? 0,
      modelVersion: m['model_version'] as String? ?? 'unknown',
      severityMethod: m['severity_method'] as String? ?? 'heuristic-v1',
      notes: List<String>.from(m['notes'] as List? ?? const []),
      autoAcceptConfidence: (m['auto_accept_confidence'] as num?)?.toDouble() ?? 0.5,
    );
  }

  Map<String, dynamic> toMap() => {
        'detected': detected,
        'category': detected ? 'POTHOLE' : null,
        'total_potholes': totalPotholes,
        'detections': detections.map((d) => d.toMap()).toList(),
        'overall_severity': overallSeverity,
        'max_confidence': maxConfidence,
        'image_width': imageWidth,
        'image_height': imageHeight,
        'model_version': modelVersion,
        'severity_method': severityMethod,
        'notes': notes,
        'auto_accept_confidence': autoAcceptConfidence,
      };
}
