import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/features/complaints/models/complaint_model.dart';

/// Complaint Service
/// Handles submission, querying, updating status, worker assignment, and resolution.
/// Maintains an in-memory/local store for dev testing and bridges to Firestore.
class ComplaintService extends ChangeNotifier {
  final List<ComplaintModel> _complaints = [];
  bool _isLoading = false;
  late final Future<void> ready;

  ComplaintService() {
    ready = _loadFromDisk();
  }

  // ── Persistence: complaints are saved on the device so they survive
  //    closing and reopening the app. ─────────────────────────────────────
  Future<File> _storeFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File(p.join(dir.path, 'complaints', 'complaints.json'));
  }

  Future<void> _loadFromDisk() async {
    try {
      final file = await _storeFile();
      if (!await file.exists()) return;
      final list = jsonDecode(await file.readAsString()) as List<dynamic>;
      _complaints
        ..clear()
        ..addAll(list.map((m) {
          final map = Map<String, dynamic>.from(m as Map);
          return ComplaintModel.fromMap(map, map['complaintId'] as String);
        }));
      _complaints.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      notifyListeners();
    } catch (e) {
      debugPrint('ComplaintService: could not load saved complaints: $e');
    }
  }

  Future<void> _saveToDisk() async {
    try {
      final file = await _storeFile();
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(jsonEncode(_complaints.map((c) => c.toMap()).toList()));
      await tmp.rename(file.path); // atomic replace: no half-written file
    } catch (e) {
      debugPrint('ComplaintService: could not save complaints: $e');
    }
  }

  List<ComplaintModel> get complaints => List.unmodifiable(_complaints);
  bool get isLoading => _isLoading;

  /// Submit a new complaint
  Future<void> submitComplaint(ComplaintModel complaint) async {
    _setLoading(true);
    await Future.delayed(const Duration(milliseconds: 800));

    _complaints.insert(0, complaint);
    await _saveToDisk();

    _setLoading(false);
    notifyListeners();
  }

  /// Get complaints submitted by a specific citizen
  List<ComplaintModel> getCitizenComplaints(String userId) {
    return _complaints.where((c) => c.userId == userId).toList();
  }

  /// Get complaints assigned to a specific field worker
  List<ComplaintModel> getWorkerComplaints(String workerId) {
    return _complaints.where((c) => c.assignment?.workerId == workerId).toList();
  }

  /// Get all complaints filtered by status or category (for Admin)
  List<ComplaintModel> filterComplaints({
    String? status,
    String? category,
    String? priority,
  }) {
    return _complaints.where((c) {
      if (status != null && c.status != status) return false;
      if (category != null && c.category != category) return false;
      if (priority != null && c.priority != priority) return false;
      return true;
    }).toList();
  }

  /// Update complaint status (Admin or Worker)
  Future<void> updateComplaintStatus(String complaintId, String newStatus) async {
    final index = _complaints.indexWhere((c) => c.complaintId == complaintId);
    if (index != -1) {
      final old = _complaints[index];
      _complaints[index] = ComplaintModel(
        complaintId: old.complaintId,
        userId: old.userId,
        citizenName: old.citizenName,
        title: old.title,
        description: old.description,
        category: old.category,
        status: newStatus,
        priority: old.priority,
        location: old.location,
        images: old.images,
        aiAnalysis: old.aiAnalysis,
        assignment: old.assignment,
        resolution: old.resolution,
        createdAt: old.createdAt,
        updatedAt: DateTime.now(),
      );
      notifyListeners();
      await _saveToDisk();
    }
  }

  /// Assign complaint to department and field worker (Admin action)
  Future<void> assignWorker({
    required String complaintId,
    required String department,
    required String workerId,
    required String workerName,
    required String assignedBy,
  }) async {
    final index = _complaints.indexWhere((c) => c.complaintId == complaintId);
    if (index != -1) {
      final old = _complaints[index];
      _complaints[index] = ComplaintModel(
        complaintId: old.complaintId,
        userId: old.userId,
        citizenName: old.citizenName,
        title: old.title,
        description: old.description,
        category: old.category,
        status: ComplaintStatus.assigned,
        priority: old.priority,
        location: old.location,
        images: old.images,
        aiAnalysis: old.aiAnalysis,
        assignment: ComplaintAssignment(
          department: department,
          workerId: workerId,
          workerName: workerName,
          assignedBy: assignedBy,
          assignedAt: DateTime.now(),
        ),
        resolution: old.resolution,
        createdAt: old.createdAt,
        updatedAt: DateTime.now(),
      );
      notifyListeners();
      await _saveToDisk();
    }
  }

  /// Resolve complaint with resolution notes and after photo (Worker action)
  Future<void> resolveComplaint({
    required String complaintId,
    required String resolvedBy,
    required String notes,
    String? afterImage,
  }) async {
    final index = _complaints.indexWhere((c) => c.complaintId == complaintId);
    if (index != -1) {
      final old = _complaints[index];
      _complaints[index] = ComplaintModel(
        complaintId: old.complaintId,
        userId: old.userId,
        citizenName: old.citizenName,
        title: old.title,
        description: old.description,
        category: old.category,
        status: ComplaintStatus.resolved,
        priority: old.priority,
        location: old.location,
        images: old.images,
        aiAnalysis: old.aiAnalysis,
        assignment: old.assignment,
        resolution: ComplaintResolution(
          resolvedBy: resolvedBy,
          resolutionNotes: notes,
          beforeImage: old.images.geoTaggedUrl,
          afterImage: afterImage,
          resolvedAt: DateTime.now(),
        ),
        createdAt: old.createdAt,
        updatedAt: DateTime.now(),
      );
      notifyListeners();
      await _saveToDisk();
    }
  }

  void _setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }
}
