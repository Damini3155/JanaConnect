import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/features/complaints/models/complaint_model.dart';

/// A consolidated municipal work request.
///
/// One physical issue (e.g. one pothole) = one master complaint, no matter how
/// many citizens report it. Individual submissions keep their own photos,
/// descriptions and timestamps in the `complaints` table and point here via
/// [ComplaintModel.masterId]. Assignment, status and resolution live here, so
/// a verified issue gets exactly one work request and one field assignment.
///
/// Table: `master_complaints`
class MasterComplaint {
  final String masterId;
  final String title;
  final String category;
  final String department;
  final String priority;
  final String status;
  final ComplaintLocation location;

  /// The first submission, whose photo and location represent the issue.
  final String primaryComplaintId;

  /// All linked individual submissions (one-to-many).
  final List<String> complaintIds;

  /// Current assignment (also recorded in `complaint_assignments`).
  final ComplaintAssignment? assignment;
  final ComplaintResolution? resolution;
  final String? rejectionReason;

  final DateTime createdAt;
  final DateTime updatedAt;

  const MasterComplaint({
    required this.masterId,
    required this.title,
    required this.category,
    required this.department,
    required this.priority,
    required this.status,
    required this.location,
    required this.primaryComplaintId,
    required this.complaintIds,
    this.assignment,
    this.resolution,
    this.rejectionReason,
    required this.createdAt,
    required this.updatedAt,
  });

  int get reportCount => complaintIds.length;

  bool get isOpen =>
      status != ComplaintStatus.resolved &&
      status != ComplaintStatus.closed &&
      status != ComplaintStatus.rejected;

  MasterComplaint copyWith({
    String? title,
    String? category,
    String? department,
    String? priority,
    String? status,
    List<String>? complaintIds,
    ComplaintAssignment? assignment,
    ComplaintResolution? resolution,
    String? rejectionReason,
    DateTime? updatedAt,
  }) {
    return MasterComplaint(
      masterId: masterId,
      title: title ?? this.title,
      category: category ?? this.category,
      department: department ?? this.department,
      priority: priority ?? this.priority,
      status: status ?? this.status,
      location: location,
      primaryComplaintId: primaryComplaintId,
      complaintIds: complaintIds ?? this.complaintIds,
      assignment: assignment ?? this.assignment,
      resolution: resolution ?? this.resolution,
      rejectionReason: rejectionReason ?? this.rejectionReason,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() => {
        'masterId': masterId,
        'title': title,
        'category': category,
        'department': department,
        'priority': priority,
        'status': status,
        'location': location.toMap(),
        'primaryComplaintId': primaryComplaintId,
        'complaintIds': complaintIds,
        if (assignment != null) 'assignment': assignment!.toMap(),
        if (resolution != null) 'resolution': resolution!.toMap(),
        'rejectionReason': rejectionReason,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory MasterComplaint.fromMap(Map<String, dynamic> map) => MasterComplaint(
        masterId: map['masterId'] as String,
        title: map['title'] as String? ?? 'Civic issue',
        category: map['category'] as String? ?? ComplaintCategory.other,
        department: map['department'] as String? ?? Department.general,
        priority: map['priority'] as String? ?? ComplaintPriority.medium,
        status: map['status'] as String? ?? ComplaintStatus.submitted,
        location: ComplaintLocation.fromMap(Map<String, dynamic>.from(map['location'] as Map? ?? {})),
        primaryComplaintId: map['primaryComplaintId'] as String? ?? '',
        complaintIds: List<String>.from(map['complaintIds'] as List? ?? const []),
        assignment: map['assignment'] != null
            ? ComplaintAssignment.fromMap(Map<String, dynamic>.from(map['assignment'] as Map))
            : null,
        resolution: map['resolution'] != null
            ? ComplaintResolution.fromMap(Map<String, dynamic>.from(map['resolution'] as Map))
            : null,
        rejectionReason: map['rejectionReason'] as String?,
        createdAt: DateTime.tryParse(map['createdAt'] as String? ?? '') ?? DateTime.now(),
        updatedAt: DateTime.tryParse(map['updatedAt'] as String? ?? '') ?? DateTime.now(),
      );
}

/// One department / field-worker assignment of a master complaint.
/// Re-assigning keeps the old record (active = false) for the audit trail.
///
/// Table: `complaint_assignments`
class AssignmentRecord {
  final String assignmentId;
  final String masterId;
  final String department;
  final String workerId;
  final String workerName;
  final String assignedBy;
  final DateTime assignedAt;
  final bool active;

  const AssignmentRecord({
    required this.assignmentId,
    required this.masterId,
    required this.department,
    required this.workerId,
    required this.workerName,
    required this.assignedBy,
    required this.assignedAt,
    this.active = true,
  });

  AssignmentRecord deactivate() => AssignmentRecord(
        assignmentId: assignmentId,
        masterId: masterId,
        department: department,
        workerId: workerId,
        workerName: workerName,
        assignedBy: assignedBy,
        assignedAt: assignedAt,
        active: false,
      );

  Map<String, dynamic> toMap() => {
        'assignmentId': assignmentId,
        'masterId': masterId,
        'department': department,
        'workerId': workerId,
        'workerName': workerName,
        'assignedBy': assignedBy,
        'assignedAt': assignedAt.toIso8601String(),
        'active': active,
      };

  factory AssignmentRecord.fromMap(Map<String, dynamic> map) => AssignmentRecord(
        assignmentId: map['assignmentId'] as String,
        masterId: map['masterId'] as String,
        department: map['department'] as String? ?? Department.general,
        workerId: map['workerId'] as String? ?? '',
        workerName: map['workerName'] as String? ?? '',
        assignedBy: map['assignedBy'] as String? ?? '',
        assignedAt: DateTime.tryParse(map['assignedAt'] as String? ?? '') ?? DateTime.now(),
        active: map['active'] as bool? ?? false,
      );
}

/// One status change of a master complaint or individual submission.
/// Never edited or deleted — this is the complete complaint history.
///
/// Table: `complaint_status_history`
class StatusHistoryEntry {
  final String historyId;

  /// 'master' or 'complaint'
  final String entityType;
  final String entityId;
  final String? masterId;
  final String? fromStatus;
  final String toStatus;
  final String changedBy;
  final String? note;
  final DateTime changedAt;

  const StatusHistoryEntry({
    required this.historyId,
    required this.entityType,
    required this.entityId,
    this.masterId,
    this.fromStatus,
    required this.toStatus,
    required this.changedBy,
    this.note,
    required this.changedAt,
  });

  Map<String, dynamic> toMap() => {
        'historyId': historyId,
        'entityType': entityType,
        'entityId': entityId,
        'masterId': masterId,
        'fromStatus': fromStatus,
        'toStatus': toStatus,
        'changedBy': changedBy,
        'note': note,
        'changedAt': changedAt.toIso8601String(),
      };

  factory StatusHistoryEntry.fromMap(Map<String, dynamic> map) => StatusHistoryEntry(
        historyId: map['historyId'] as String,
        entityType: map['entityType'] as String? ?? 'master',
        entityId: map['entityId'] as String? ?? '',
        masterId: map['masterId'] as String?,
        fromStatus: map['fromStatus'] as String?,
        toStatus: map['toStatus'] as String? ?? '',
        changedBy: map['changedBy'] as String? ?? '',
        note: map['note'] as String?,
        changedAt: DateTime.tryParse(map['changedAt'] as String? ?? '') ?? DateTime.now(),
      );
}
