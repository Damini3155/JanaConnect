import 'package:flutter/foundation.dart';
import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/features/complaints/models/complaint_model.dart';
import 'package:geo_tag_camera/features/complaints/models/master_complaint.dart';
import 'package:geo_tag_camera/features/complaints/services/complaint_repository.dart';

/// Complaint workflow on top of [ComplaintRepository].
///
///  * Every citizen submission is stored as its own complaint — never deleted
///    or overwritten when duplicates are merged.
///  * Each physical issue is one [MasterComplaint] (municipal work request).
///    Assignment, status and resolution happen once, on the master, and are
///    mirrored onto every linked submission so citizens see the progress.
///  * Suspected duplicates and uncertain AI categories wait for admin review.
///  * Every change is written to `complaint_status_history`.
class ComplaintService extends ChangeNotifier {
  final ComplaintRepository _repo = ComplaintRepository();
  bool _isLoading = false;
  int _idCounter = 0;
  late final Future<void> ready;

  ComplaintService() {
    ready = _init();
  }

  Future<void> _init() async {
    await _repo.load();
    notifyListeners();
  }

  // ── Read access ───────────────────────────────────────────────────────────

  bool get isLoading => _isLoading;

  /// Individual submissions, newest first.
  List<ComplaintModel> get complaints =>
      List.unmodifiable(_repo.complaints.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt)));

  /// Master complaints (work requests), newest activity first.
  List<MasterComplaint> get masters =>
      List.unmodifiable(_repo.masters.toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)));

  List<AssignmentRecord> get assignments => List.unmodifiable(_repo.assignments);
  List<StatusHistoryEntry> get history => List.unmodifiable(_repo.history);

  Map<String, ComplaintModel> get complaintsById => {for (final c in _repo.complaints) c.complaintId: c};

  ComplaintModel? complaintById(String id) =>
      _repo.complaints.where((c) => c.complaintId == id).firstOrNull;

  MasterComplaint? masterById(String? id) =>
      id == null ? null : _repo.masters.where((m) => m.masterId == id).firstOrNull;

  List<ComplaintModel> complaintsForMaster(String masterId) =>
      _repo.complaints.where((c) => c.masterId == masterId).toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  List<StatusHistoryEntry> historyForMaster(String masterId) =>
      _repo.history.where((h) => h.masterId == masterId).toList()
        ..sort((a, b) => a.changedAt.compareTo(b.changedAt));

  List<AssignmentRecord> assignmentsForMaster(String masterId) =>
      _repo.assignments.where((a) => a.masterId == masterId).toList()
        ..sort((a, b) => a.assignedAt.compareTo(b.assignedAt));

  /// Submissions waiting for an admin to confirm / reject a suspected duplicate.
  List<ComplaintModel> get pendingDuplicateReview =>
      complaints.where((c) => c.isPendingReview).toList();

  /// Submissions whose AI category is uncertain.
  List<ComplaintModel> get pendingClassificationReview =>
      complaints.where((c) => c.needsClassificationReview).toList();

  List<ComplaintModel> getCitizenComplaints(String userId) =>
      complaints.where((c) => c.userId == userId).toList();

  /// Master complaints currently assigned to a field worker.
  List<MasterComplaint> getWorkerMasters(String workerId) =>
      masters.where((m) => m.assignment?.workerId == workerId).toList();

  // ── Submission ────────────────────────────────────────────────────────────

  /// Store a new citizen submission. If the AI found a likely duplicate it
  /// waits for admin review; otherwise it starts a new master complaint.
  Future<ComplaintModel> submitComplaint(ComplaintModel draft, {required String by}) async {
    _setLoading(true);
    try {
      final candidate = draft.duplicateCandidate;
      final candidateMaster = masterById(candidate?.masterId);
      late ComplaintModel saved;

      if (candidate != null && candidateMaster != null && candidateMaster.isOpen) {
        saved = draft.copyWith(
          linkStatus: LinkStatus.pendingReview,
          status: ComplaintStatus.underReview,
        );
        _repo.complaints.add(saved);
        _log('complaint', saved.complaintId, null, null, ComplaintStatus.underReview, by,
            'Possible duplicate of ${candidate.masterId} (score ${candidate.score}): ${candidate.reason}');
      } else {
        saved = draft.copyWith(linkStatus: LinkStatus.linked, clearDuplicateCandidate: true);
        _repo.complaints.add(saved);
        saved = _createMasterFrom(saved, by: by);
      }

      await _repo.saveAll();
      notifyListeners();
      return saved;
    } finally {
      _setLoading(false);
    }
  }

  ComplaintModel _createMasterFrom(ComplaintModel c, {required String by}) {
    final master = MasterComplaint(
      masterId: _newId('WR'),
      title: c.title,
      category: c.category,
      department: c.aiAnalysis?.recommendedDepartment ?? Department.forCategory(c.category),
      priority: c.priority,
      status: ComplaintStatus.submitted,
      location: c.location,
      primaryComplaintId: c.complaintId,
      complaintIds: [c.complaintId],
      createdAt: c.createdAt,
      updatedAt: DateTime.now(),
    );
    _repo.masters.add(master);
    final linked = c.copyWith(
      masterId: master.masterId,
      linkStatus: LinkStatus.linked,
      status: master.status,
      assignment: ComplaintAssignment(department: master.department),
      clearDuplicateCandidate: true,
    );
    _replaceComplaint(linked);
    _log('master', master.masterId, master.masterId, null, master.status, by,
        'Work request created from ${c.complaintId}');
    return linked;
  }

  // ── Admin review: duplicates ──────────────────────────────────────────────

  /// Merge a suspected duplicate into its candidate master (or [intoMasterId]).
  /// The submission keeps its own photo, text, citizen and timestamp.
  Future<void> confirmDuplicate(String complaintId, {required String by, String? intoMasterId}) async {
    final c = complaintById(complaintId);
    final master = masterById(intoMasterId ?? c?.duplicateCandidate?.masterId);
    if (c == null || master == null) return;

    final updatedMaster = master.copyWith(complaintIds: [...master.complaintIds, c.complaintId]);
    _replaceMaster(updatedMaster);
    _replaceComplaint(c.copyWith(
      masterId: master.masterId,
      linkStatus: LinkStatus.linked,
      status: updatedMaster.status,
      assignment: updatedMaster.assignment ?? ComplaintAssignment(department: updatedMaster.department),
      resolution: updatedMaster.resolution,
    ));
    _log('complaint', c.complaintId, master.masterId, c.status, updatedMaster.status, by,
        'Merged into ${master.masterId} — now ${updatedMaster.reportCount} reports');
    await _repo.saveAll();
    notifyListeners();
  }

  /// Not a duplicate: the submission becomes its own master complaint.
  Future<void> rejectDuplicate(String complaintId, {required String by}) async {
    final c = complaintById(complaintId);
    if (c == null) return;
    _log('complaint', c.complaintId, null, c.status, ComplaintStatus.submitted, by,
        'Reviewed: different issue from ${c.duplicateCandidate?.masterId}');
    _createMasterFrom(c, by: by);
    await _repo.saveAll();
    notifyListeners();
  }

  // ── Admin review: AI classification ───────────────────────────────────────

  Future<void> acceptClassification(String complaintId, {required String by}) async {
    final c = complaintById(complaintId);
    if (c == null) return;
    _replaceComplaint(c.copyWith(classificationStatus: ClassificationStatus.accepted));
    _log('complaint', c.complaintId, c.masterId, c.status, c.status, by,
        'AI category ${ComplaintCategory.displayName(c.category)} confirmed');
    await _repo.saveAll();
    notifyListeners();
  }

  /// Correct a wrong AI category. If the submission represents its master and
  /// the work has not been assigned yet, the master is re-routed too.
  Future<void> correctCategory(String complaintId, String category, {required String by}) async {
    final c = complaintById(complaintId);
    if (c == null) return;
    final old = c.category;
    _replaceComplaint(c.copyWith(category: category, classificationStatus: ClassificationStatus.corrected));

    final master = masterById(c.masterId);
    if (master != null && master.primaryComplaintId == c.complaintId) {
      final rerouteDept = master.assignment?.workerId == null;
      _replaceMaster(master.copyWith(
        category: category,
        department: rerouteDept ? Department.forCategory(category) : master.department,
      ));
    }
    _log('complaint', c.complaintId, c.masterId, c.status, c.status, by,
        'Category corrected: ${ComplaintCategory.displayName(old)} → ${ComplaintCategory.displayName(category)}');
    await _repo.saveAll();
    notifyListeners();
  }

  // ── Work request lifecycle (master level) ─────────────────────────────────

  /// Assign the master to a department in-charge. Previous assignments are
  /// kept (inactive) in `complaint_assignments`.
  Future<void> assignMaster({
    required String masterId,
    required String department,
    required String workerId,
    required String workerName,
    required String assignedBy,
  }) async {
    final master = masterById(masterId);
    if (master == null) return;

    for (var i = 0; i < _repo.assignments.length; i++) {
      final a = _repo.assignments[i];
      if (a.masterId == masterId && a.active) _repo.assignments[i] = a.deactivate();
    }
    final now = DateTime.now();
    _repo.assignments.add(AssignmentRecord(
      assignmentId: _newId('AS'),
      masterId: masterId,
      department: department,
      workerId: workerId,
      workerName: workerName,
      assignedBy: assignedBy,
      assignedAt: now,
    ));

    await _applyMaster(
      master.copyWith(
        status: ComplaintStatus.assigned,
        department: department,
        assignment: ComplaintAssignment(
          department: department,
          workerId: workerId,
          workerName: workerName,
          assignedBy: assignedBy,
          assignedAt: now,
        ),
      ),
      by: assignedBy,
      note: 'Assigned to $workerName ($department)',
    );
  }

  Future<void> updateMasterStatus(String masterId, String status, {required String by, String? note}) async {
    final master = masterById(masterId);
    if (master == null || master.status == status) return;
    await _applyMaster(master.copyWith(status: status), by: by, note: note);
  }

  Future<void> rejectMaster(String masterId, {required String reason, required String by}) async {
    final master = masterById(masterId);
    if (master == null) return;
    await _applyMaster(
      master.copyWith(status: ComplaintStatus.rejected, rejectionReason: reason),
      by: by,
      note: 'Rejected: $reason',
    );
  }

  /// Close the work request with the in-charge's completion photo.
  Future<void> resolveMaster({
    required String masterId,
    required String resolvedBy,
    required String notes,
    String? afterImage,
  }) async {
    final master = masterById(masterId);
    if (master == null) return;
    final primary = complaintById(master.primaryComplaintId);
    await _applyMaster(
      master.copyWith(
        status: ComplaintStatus.resolved,
        resolution: ComplaintResolution(
          resolvedBy: resolvedBy,
          resolutionNotes: notes,
          beforeImage: primary?.images.geoTaggedUrl,
          afterImage: afterImage,
          resolvedAt: DateTime.now(),
        ),
      ),
      by: resolvedBy,
      note: notes,
    );
  }

  /// Save a master change, log it, and mirror status / assignment /
  /// resolution onto every linked submission.
  Future<void> _applyMaster(MasterComplaint updated, {required String by, String? note}) async {
    final before = masterById(updated.masterId);
    _replaceMaster(updated);
    for (final c in complaintsForMaster(updated.masterId)) {
      _replaceComplaint(c.copyWith(
        status: updated.status,
        assignment: updated.assignment,
        resolution: updated.resolution,
      ));
    }
    _log('master', updated.masterId, updated.masterId, before?.status, updated.status, by, note);
    await _repo.saveAll();
    notifyListeners();
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  void _replaceComplaint(ComplaintModel c) {
    final i = _repo.complaints.indexWhere((x) => x.complaintId == c.complaintId);
    if (i == -1) {
      _repo.complaints.add(c);
    } else {
      _repo.complaints[i] = c;
    }
  }

  void _replaceMaster(MasterComplaint m) {
    final i = _repo.masters.indexWhere((x) => x.masterId == m.masterId);
    if (i == -1) {
      _repo.masters.add(m);
    } else {
      _repo.masters[i] = m;
    }
  }

  void _log(String type, String id, String? masterId, String? from, String to, String by, String? note) {
    _repo.history.add(StatusHistoryEntry(
      historyId: _newId('H'),
      entityType: type,
      entityId: id,
      masterId: masterId,
      fromStatus: from,
      toStatus: to,
      changedBy: by,
      note: note,
      changedAt: DateTime.now(),
    ));
  }

  String _newId(String prefix) {
    _idCounter = (_idCounter + 1) % 100;
    final ms = DateTime.now().millisecondsSinceEpoch.toString();
    return '$prefix-${ms.substring(ms.length - 8)}${_idCounter.toString().padLeft(2, '0')}';
  }

  void _setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }
}
