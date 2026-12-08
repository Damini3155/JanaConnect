import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/features/ai/models/pothole_detection.dart';

/// Nested complaint location object
class ComplaintLocation {
  final double latitude;
  final double longitude;
  final String address;
  final double? accuracy;

  const ComplaintLocation({
    required this.latitude,
    required this.longitude,
    required this.address,
    this.accuracy,
  });

  Map<String, dynamic> toMap() {
    return {
      'latitude': latitude,
      'longitude': longitude,
      'address': address,
      'accuracy': accuracy,
    };
  }

  factory ComplaintLocation.fromMap(Map<String, dynamic> map) {
    return ComplaintLocation(
      latitude: (map['latitude'] as num?)?.toDouble() ?? 0.0,
      longitude: (map['longitude'] as num?)?.toDouble() ?? 0.0,
      address: map['address'] as String? ?? '',
      accuracy: (map['accuracy'] as num?)?.toDouble(),
    );
  }
}

/// Nested complaint images object
class ComplaintImages {
  final String originalUrl;
  final String geoTaggedUrl;

  const ComplaintImages({
    required this.originalUrl,
    required this.geoTaggedUrl,
  });

  Map<String, dynamic> toMap() {
    return {
      'originalUrl': originalUrl,
      'geoTaggedUrl': geoTaggedUrl,
    };
  }

  factory ComplaintImages.fromMap(Map<String, dynamic> map) {
    return ComplaintImages(
      originalUrl: map['originalUrl'] as String? ?? '',
      geoTaggedUrl: map['geoTaggedUrl'] as String? ?? '',
    );
  }
}

/// Nested AI Analysis object populated by Gemini AI Agents
class AIAnalysisResult {
  final String category;
  final double confidence;
  final String priority;
  final int severityScore;
  final double duplicateProbability;
  final String recommendedDepartment;
  final bool isDuplicate;
  final String? linkedComplaintId;

  /// Which classifier produced [category]: 'gemini', 'keywords', 'gemini+keywords',
  /// 'pothole_model', ...
  final String source;

  /// Result of the YOLO pothole model, if the inference API was reachable.
  final PotholeDetection? pothole;

  const AIAnalysisResult({
    required this.category,
    required this.confidence,
    required this.priority,
    required this.severityScore,
    required this.duplicateProbability,
    required this.recommendedDepartment,
    this.isDuplicate = false,
    this.linkedComplaintId,
    this.source = 'keywords',
    this.pothole,
  });

  Map<String, dynamic> toMap() {
    return {
      'source': source,
      if (pothole != null) 'pothole': pothole!.toMap(),
      'category': category,
      'confidence': confidence,
      'priority': priority,
      'severityScore': severityScore,
      'duplicateProbability': duplicateProbability,
      'recommendedDepartment': recommendedDepartment,
      'isDuplicate': isDuplicate,
      'linkedComplaintId': linkedComplaintId,
    };
  }

  factory AIAnalysisResult.fromMap(Map<String, dynamic> map) {
    return AIAnalysisResult(
      category: map['category'] as String? ?? ComplaintCategory.other,
      confidence: (map['confidence'] as num?)?.toDouble() ?? 0.0,
      priority: map['priority'] as String? ?? ComplaintPriority.medium,
      severityScore: (map['severityScore'] as num?)?.toInt() ?? 5,
      duplicateProbability: (map['duplicateProbability'] as num?)?.toDouble() ?? 0.0,
      recommendedDepartment: map['recommendedDepartment'] as String? ?? Department.general,
      isDuplicate: map['isDuplicate'] as bool? ?? false,
      linkedComplaintId: map['linkedComplaintId'] as String?,
      source: map['source'] as String? ?? 'keywords',
      pothole: map['pothole'] is Map
          ? PotholeDetection.fromMap(Map<String, dynamic>.from(map['pothole'] as Map))
          : null,
    );
  }
}

/// The best existing master complaint a new submission may duplicate,
/// with the individual signals that produced [score] (0..1).
class DuplicateCandidate {
  final String masterId;
  final double score;
  final double distanceMeters;
  final int? imageHashDistance; // null when either photo has no hash
  final bool sameCategory;
  final String reason;

  const DuplicateCandidate({
    required this.masterId,
    required this.score,
    required this.distanceMeters,
    this.imageHashDistance,
    required this.sameCategory,
    required this.reason,
  });

  Map<String, dynamic> toMap() => {
        'masterId': masterId,
        'score': score,
        'distanceMeters': distanceMeters,
        'imageHashDistance': imageHashDistance,
        'sameCategory': sameCategory,
        'reason': reason,
      };

  factory DuplicateCandidate.fromMap(Map<String, dynamic> map) => DuplicateCandidate(
        masterId: map['masterId'] as String? ?? '',
        score: (map['score'] as num?)?.toDouble() ?? 0,
        distanceMeters: (map['distanceMeters'] as num?)?.toDouble() ?? 0,
        imageHashDistance: (map['imageHashDistance'] as num?)?.toInt(),
        sameCategory: map['sameCategory'] as bool? ?? false,
        reason: map['reason'] as String? ?? '',
      );
}

/// Nested Worker Assignment object
class ComplaintAssignment {
  final String department;
  final String? workerId;
  final String? workerName;
  final String? assignedBy;
  final DateTime? assignedAt;

  const ComplaintAssignment({
    required this.department,
    this.workerId,
    this.workerName,
    this.assignedBy,
    this.assignedAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'department': department,
      'workerId': workerId,
      'workerName': workerName,
      'assignedBy': assignedBy,
      'assignedAt': assignedAt?.toIso8601String(),
    };
  }

  factory ComplaintAssignment.fromMap(Map<String, dynamic> map) {
    return ComplaintAssignment(
      department: map['department'] as String? ?? Department.general,
      workerId: map['workerId'] as String?,
      workerName: map['workerName'] as String?,
      assignedBy: map['assignedBy'] as String?,
      assignedAt: map['assignedAt'] != null
          ? DateTime.tryParse(map['assignedAt'] as String)
          : null,
    );
  }
}

/// Nested Complaint Resolution object
class ComplaintResolution {
  final String? resolvedBy;
  final String? resolutionNotes;
  final String? beforeImage;
  final String? afterImage;
  final DateTime? resolvedAt;

  const ComplaintResolution({
    this.resolvedBy,
    this.resolutionNotes,
    this.beforeImage,
    this.afterImage,
    this.resolvedAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'resolvedBy': resolvedBy,
      'resolutionNotes': resolutionNotes,
      'beforeImage': beforeImage,
      'afterImage': afterImage,
      'resolvedAt': resolvedAt?.toIso8601String(),
    };
  }

  factory ComplaintResolution.fromMap(Map<String, dynamic> map) {
    return ComplaintResolution(
      resolvedBy: map['resolvedBy'] as String?,
      resolutionNotes: map['resolutionNotes'] as String?,
      beforeImage: map['beforeImage'] as String?,
      afterImage: map['afterImage'] as String?,
      resolvedAt: map['resolvedAt'] != null
          ? DateTime.tryParse(map['resolvedAt'] as String)
          : null,
    );
  }
}

/// Main Complaint Model
class ComplaintModel {
  final String complaintId;
  final String userId;
  final String citizenName;
  final String title;
  final String description;
  final String category;
  final String status;
  final String priority;
  final ComplaintLocation location;
  final ComplaintImages images;
  final AIAnalysisResult? aiAnalysis;
  final ComplaintAssignment? assignment;
  final ComplaintResolution? resolution;
  final String? audioPath;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Master complaint (municipal work request) this submission belongs to.
  /// Null while a suspected duplicate is waiting for admin review.
  final String? masterId;

  /// [LinkStatus.linked] or [LinkStatus.pendingReview].
  final String linkStatus;

  /// Set when duplicate detection found a likely matching master.
  final DuplicateCandidate? duplicateCandidate;

  /// 64-bit perceptual hash (dHash) of the photo, as 16 hex chars.
  final String? imageHash;

  /// [ClassificationStatus] of [category].
  final String classificationStatus;

  /// Category the citizen picked in the form (kept for review/audit).
  final String? citizenCategory;

  const ComplaintModel({
    required this.complaintId,
    required this.userId,
    required this.citizenName,
    required this.title,
    required this.description,
    required this.category,
    required this.status,
    required this.priority,
    required this.location,
    required this.images,
    this.aiAnalysis,
    this.assignment,
    this.resolution,
    this.audioPath,
    required this.createdAt,
    required this.updatedAt,
    this.masterId,
    this.linkStatus = LinkStatus.linked,
    this.duplicateCandidate,
    this.imageHash,
    this.classificationStatus = ClassificationStatus.accepted,
    this.citizenCategory,
  });

  bool get isPendingReview => linkStatus == LinkStatus.pendingReview;
  bool get needsClassificationReview => classificationStatus == ClassificationStatus.needsReview;

  ComplaintModel copyWith({
    String? category,
    String? status,
    String? priority,
    ComplaintAssignment? assignment,
    ComplaintResolution? resolution,
    DateTime? updatedAt,
    String? masterId,
    String? linkStatus,
    DuplicateCandidate? duplicateCandidate,
    bool clearDuplicateCandidate = false,
    String? classificationStatus,
  }) {
    return ComplaintModel(
      complaintId: complaintId,
      userId: userId,
      citizenName: citizenName,
      title: title,
      description: description,
      category: category ?? this.category,
      status: status ?? this.status,
      priority: priority ?? this.priority,
      location: location,
      images: images,
      aiAnalysis: aiAnalysis,
      assignment: assignment ?? this.assignment,
      resolution: resolution ?? this.resolution,
      audioPath: audioPath,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      masterId: masterId ?? this.masterId,
      linkStatus: linkStatus ?? this.linkStatus,
      duplicateCandidate:
          clearDuplicateCandidate ? null : (duplicateCandidate ?? this.duplicateCandidate),
      imageHash: imageHash,
      classificationStatus: classificationStatus ?? this.classificationStatus,
      citizenCategory: citizenCategory,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'complaintId': complaintId,
      'userId': userId,
      'citizenName': citizenName,
      'title': title,
      'description': description,
      'category': category,
      'status': status,
      'priority': priority,
      'location': location.toMap(),
      'images': images.toMap(),
      if (aiAnalysis != null) 'aiAnalysis': aiAnalysis!.toMap(),
      if (assignment != null) 'assignment': assignment!.toMap(),
      if (resolution != null) 'resolution': resolution!.toMap(),
      if (audioPath != null) 'audioPath': audioPath,
      'masterId': masterId,
      'linkStatus': linkStatus,
      if (duplicateCandidate != null) 'duplicateCandidate': duplicateCandidate!.toMap(),
      'imageHash': imageHash,
      'classificationStatus': classificationStatus,
      'citizenCategory': citizenCategory,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  factory ComplaintModel.fromMap(Map<String, dynamic> map, String id) {
    return ComplaintModel(
      complaintId: id,
      userId: map['userId'] as String? ?? '',
      citizenName: map['citizenName'] as String? ?? 'Anonymous',
      title: map['title'] as String? ?? '',
      description: map['description'] as String? ?? '',
      category: map['category'] as String? ?? ComplaintCategory.other,
      status: map['status'] as String? ?? ComplaintStatus.submitted,
      priority: map['priority'] as String? ?? ComplaintPriority.medium,
      location: ComplaintLocation.fromMap(
        (map['location'] as Map<String, dynamic>?) ?? {},
      ),
      images: ComplaintImages.fromMap(
        (map['images'] as Map<String, dynamic>?) ?? {},
      ),
      aiAnalysis: map['aiAnalysis'] != null
          ? AIAnalysisResult.fromMap(map['aiAnalysis'] as Map<String, dynamic>)
          : null,
      assignment: map['assignment'] != null
          ? ComplaintAssignment.fromMap(map['assignment'] as Map<String, dynamic>)
          : null,
      resolution: map['resolution'] != null
          ? ComplaintResolution.fromMap(map['resolution'] as Map<String, dynamic>)
          : null,
      audioPath: map['audioPath'] as String?,
      masterId: map['masterId'] as String?,
      linkStatus: map['linkStatus'] as String? ?? LinkStatus.linked,
      duplicateCandidate: map['duplicateCandidate'] != null
          ? DuplicateCandidate.fromMap(Map<String, dynamic>.from(map['duplicateCandidate'] as Map))
          : null,
      imageHash: map['imageHash'] as String?,
      classificationStatus: map['classificationStatus'] as String? ?? ClassificationStatus.accepted,
      citizenCategory: map['citizenCategory'] as String?,
      createdAt: map['createdAt'] != null
          ? DateTime.tryParse(map['createdAt'] as String) ?? DateTime.now()
          : DateTime.now(),
      updatedAt: map['updatedAt'] != null
          ? DateTime.tryParse(map['updatedAt'] as String) ?? DateTime.now()
          : DateTime.now(),
    );
  }
}
