import 'package:flutter/foundation.dart';
import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/features/ai/services/classification_agent.dart';
import 'package:geo_tag_camera/features/ai/services/duplicate_agent.dart';
import 'package:geo_tag_camera/features/ai/services/image_preprocessor.dart';
import 'package:geo_tag_camera/features/ai/services/pothole_decision.dart';
import 'package:geo_tag_camera/features/ai/services/pothole_detection_service.dart';
import 'package:geo_tag_camera/features/ai/services/priority_agent.dart';
import 'package:geo_tag_camera/features/ai/services/routing_agent.dart';
import 'package:geo_tag_camera/features/complaints/models/complaint_model.dart';
import 'package:geo_tag_camera/features/complaints/models/master_complaint.dart';

/// Everything the AI pipeline learned about one submission.
class ComplaintAnalysis {
  final AIAnalysisResult ai;
  final String classificationStatus; // ClassificationStatus.*
  final String? imageHash;
  final DuplicateCandidate? duplicate;

  const ComplaintAnalysis({
    required this.ai,
    required this.classificationStatus,
    this.imageHash,
    this.duplicate,
  });
}

/// Runs the agents in order:
/// preprocess image -> classify (+ YOLO pothole model) -> priority ->
/// duplicate check -> routing.
class AIOrchestrator {
  final ClassificationAgent _classificationAgent = ClassificationAgent();
  final PriorityAgent _priorityAgent = PriorityAgent();
  final DuplicateAgent _duplicateAgent = DuplicateAgent();
  final RoutingAgent _routingAgent = RoutingAgent();
  final PotholeDetectionService _potholeService = PotholeDetectionService();

  Future<ComplaintAnalysis> analyzeComplaint({
    required String imagePath,
    required String description,
    required String? citizenCategory,
    required double latitude,
    required double longitude,
    required List<MasterComplaint> masters,
    required Map<String, ComplaintModel> complaintsById,
  }) async {
    // Pothole model runs on the server in parallel with on-device steps.
    final potholeFuture = _potholeService.detect(imagePath);

    // 0. Consistent preprocessing: orientation, size, perceptual hash.
    final image = await ImagePreprocessor.process(imagePath);

    // 1. Classification (ensemble + review flag), then the pothole model.
    final classification = await _classificationAgent.classify(
      description: description,
      normalizedImagePng: image?.normalizedPng,
      citizenCategory: citizenCategory,
    );
    final pothole = await potholeFuture;
    final decision = PotholeDecision.apply(
      category: classification.category,
      confidence: classification.confidence,
      needsReview: classification.needsReview,
      source: classification.source,
      citizenCategory: citizenCategory,
      pothole: pothole,
    );
    debugPrint('AI classify: ${decision.category} (${decision.confidence}, ${decision.source}, '
        'review=${decision.needsReview}) — ${decision.note}');

    // 2. Priority (pothole severity overrides when potholes were detected).
    final assessed = await _priorityAgent.assessPriority(
      category: decision.category,
      description: description,
      imagePath: imagePath,
    );
    final priority = PriorityResult(
      priority: decision.priority ?? assessed.priority,
      severityScore: decision.severityScore ?? assessed.severityScore,
      reasoning: decision.priority != null ? decision.note : assessed.reasoning,
    );

    // 3. Duplicate detection against open master complaints.
    final duplicate = _duplicateAgent.findCandidate(
      latitude: latitude,
      longitude: longitude,
      category: decision.category,
      imageHash: image?.dHash,
      submittedAt: DateTime.now(),
      masters: masters,
      complaintsById: complaintsById,
    );
    debugPrint('AI duplicate: ${duplicate == null ? 'new issue' : '${duplicate.masterId} score ${duplicate.score} (${duplicate.reason})'}');

    // 4. Department routing.
    final routing = _routingAgent.routeComplaint(
      category: decision.category,
      priority: priority.priority,
    );

    return ComplaintAnalysis(
      ai: AIAnalysisResult(
        category: decision.category,
        confidence: decision.confidence,
        priority: priority.priority,
        severityScore: priority.severityScore,
        duplicateProbability: duplicate?.score ?? 0,
        recommendedDepartment: routing.department,
        isDuplicate: duplicate != null,
        linkedComplaintId: duplicate?.masterId,
        source: decision.source,
        pothole: pothole,
      ),
      classificationStatus: decision.needsReview
          ? ClassificationStatus.needsReview
          : ClassificationStatus.accepted,
      imageHash: image?.dHash,
      duplicate: duplicate,
    );
  }
}
