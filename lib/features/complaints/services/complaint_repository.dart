import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/features/complaints/models/complaint_model.dart';
import 'package:geo_tag_camera/features/complaints/models/master_complaint.dart';

/// On-device database with four tables, stored as one JSON file each:
///
/// | table                       | contents                                   |
/// |-----------------------------|--------------------------------------------|
/// | `complaints`                | individual citizen submissions             |
/// | `master_complaints`         | consolidated municipal work requests       |
/// | `complaint_assignments`     | department / field-worker assignments      |
/// | `complaint_status_history`  | every status change (append-only)          |
///
/// The record shapes match Firestore documents, so each table can become a
/// Firestore collection of the same name when the backend is connected.
class ComplaintRepository {
  static const String complaintsTable = 'complaints';
  static const String mastersTable = 'master_complaints';
  static const String assignmentsTable = 'complaint_assignments';
  static const String historyTable = 'complaint_status_history';

  final List<ComplaintModel> complaints = [];
  final List<MasterComplaint> masters = [];
  final List<AssignmentRecord> assignments = [];
  final List<StatusHistoryEntry> history = [];

  Directory? _dir;

  Future<Directory> _dbDir() async {
    if (_dir != null) return _dir!;
    final docs = await getApplicationDocumentsDirectory();
    _dir = Directory(p.join(docs.path, 'db'));
    await _dir!.create(recursive: true);
    return _dir!;
  }

  Future<List<Map<String, dynamic>>> _readTable(String table) async {
    final file = File(p.join((await _dbDir()).path, '$table.json'));
    if (!await file.exists()) return [];
    final raw = jsonDecode(await file.readAsString()) as List<dynamic>;
    return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<void> _writeTable(String table, List<Map<String, dynamic>> rows) async {
    final file = File(p.join((await _dbDir()).path, '$table.json'));
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(rows));
    await tmp.rename(file.path); // atomic replace: never a half-written table
  }

  /// Load all tables (and migrate data saved by older app versions).
  Future<void> load() async {
    try {
      complaints
        ..clear()
        ..addAll((await _readTable(complaintsTable))
            .map((m) => ComplaintModel.fromMap(m, m['complaintId'] as String)));
      masters
        ..clear()
        ..addAll((await _readTable(mastersTable)).map(MasterComplaint.fromMap));
      assignments
        ..clear()
        ..addAll((await _readTable(assignmentsTable)).map(AssignmentRecord.fromMap));
      history
        ..clear()
        ..addAll((await _readTable(historyTable)).map(StatusHistoryEntry.fromMap));

      if (complaints.isEmpty) await _migrateLegacyStore();
    } catch (e) {
      debugPrint('ComplaintRepository.load: $e');
    }
  }

  Future<void> saveComplaints() =>
      _safeWrite(complaintsTable, complaints.map((c) => c.toMap()).toList());
  Future<void> saveMasters() => _safeWrite(mastersTable, masters.map((m) => m.toMap()).toList());
  Future<void> saveAssignments() =>
      _safeWrite(assignmentsTable, assignments.map((a) => a.toMap()).toList());
  Future<void> saveHistory() => _safeWrite(historyTable, history.map((h) => h.toMap()).toList());

  Future<void> saveAll() async {
    await saveComplaints();
    await saveMasters();
    await saveAssignments();
    await saveHistory();
  }

  Future<void> _safeWrite(String table, List<Map<String, dynamic>> rows) async {
    try {
      await _writeTable(table, rows);
    } catch (e) {
      debugPrint('ComplaintRepository: could not save $table: $e');
    }
  }

  /// Earlier versions kept every complaint in one file without masters.
  /// Give each old complaint its own master so nothing is lost.
  Future<void> _migrateLegacyStore() async {
    final docs = await getApplicationDocumentsDirectory();
    final legacy = File(p.join(docs.path, 'complaints', 'complaints.json'));
    if (!await legacy.exists()) return;

    final rows = jsonDecode(await legacy.readAsString()) as List<dynamic>;
    for (final row in rows) {
      final map = Map<String, dynamic>.from(row as Map);
      final old = ComplaintModel.fromMap(map, map['complaintId'] as String);
      final masterId = 'WR-${old.complaintId.replaceAll(RegExp(r'\D'), '')}';
      complaints.add(old.copyWith(masterId: masterId, linkStatus: LinkStatus.linked));
      masters.add(MasterComplaint(
        masterId: masterId,
        title: old.title,
        category: old.category,
        department: old.assignment?.department ?? Department.forCategory(old.category),
        priority: old.priority,
        status: old.status,
        location: old.location,
        primaryComplaintId: old.complaintId,
        complaintIds: [old.complaintId],
        assignment: old.assignment,
        resolution: old.resolution,
        createdAt: old.createdAt,
        updatedAt: old.updatedAt,
      ));
    }
    await saveAll();
    await legacy.rename('${legacy.path}.migrated');
    debugPrint('ComplaintRepository: migrated ${rows.length} legacy complaints');
  }
}
