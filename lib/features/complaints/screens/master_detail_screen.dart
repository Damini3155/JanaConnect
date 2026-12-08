import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:geo_tag_camera/app/routes.dart';
import 'package:geo_tag_camera/app/theme.dart';
import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/core/services/location_service.dart';
import 'package:geo_tag_camera/core/utils/date_utils.dart';
import 'package:geo_tag_camera/core/widgets/local_photo.dart';
import 'package:geo_tag_camera/core/widgets/street_map.dart';
import 'package:geo_tag_camera/features/admin/widgets/assign_dialog.dart';
import 'package:geo_tag_camera/features/auth/services/auth_service.dart';
import 'package:geo_tag_camera/features/complaints/models/complaint_model.dart';
import 'package:geo_tag_camera/features/complaints/models/master_complaint.dart';
import 'package:geo_tag_camera/features/complaints/services/complaint_service.dart';

/// Work request (master complaint) detail, shared by admin and field in-charge:
/// location map + directions, every linked citizen report, assignment and
/// status history, and role-specific actions.
class MasterDetailScreen extends StatefulWidget {
  final String masterId;
  const MasterDetailScreen({super.key, required this.masterId});

  @override
  State<MasterDetailScreen> createState() => _MasterDetailScreenState();
}

class _MasterDetailScreenState extends State<MasterDetailScreen> {
  LatLng? _me;
  double? _distanceKm;

  @override
  void initState() {
    super.initState();
    final user = Provider.of<AuthService>(context, listen: false).currentUser;
    if (user?.isWorker ?? false) _locateMe();
  }

  Future<void> _locateMe() async {
    try {
      final pos = await LocationService.getBestPosition();
      if (!mounted) return;
      final master = Provider.of<ComplaintService>(context, listen: false).masterById(widget.masterId);
      setState(() {
        _me = LatLng(pos.latitude, pos.longitude);
        if (master != null) {
          _distanceKm = Geolocator.distanceBetween(
                  pos.latitude, pos.longitude, master.location.latitude, master.location.longitude) /
              1000;
        }
      });
    } catch (e) {
      debugPrint('Worker location unavailable: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = Provider.of<ComplaintService>(context);
    final user = Provider.of<AuthService>(context).currentUser;
    final master = service.masterById(widget.masterId);

    if (master == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Work Request')),
        body: const Center(child: Text('This work request no longer exists.')),
      );
    }

    final reports = service.complaintsForMaster(master.masterId);
    final primary = service.complaintById(master.primaryComplaintId);
    final isAdmin = user?.isAdmin ?? false;
    final isMyTask = (user?.isWorker ?? false) && master.assignment?.workerId == user?.uid;
    final target = LatLng(master.location.latitude, master.location.longitude);
    final hasLocation = !(target.latitude == 0 && target.longitude == 0);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(master.masterId)),
      bottomNavigationBar: _actions(context, master, isAdmin: isAdmin, isMyTask: isMyTask, by: user?.name ?? 'Staff'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ── Summary ──
          LocalPhoto(path: primary?.images.geoTaggedUrl, height: 190, width: double.infinity),
          const SizedBox(height: 12),
          Text(master.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            _chip(ComplaintStatus.displayName(master.status), AppTheme.getStatusColor(master.status)),
            _chip('${ComplaintCategory.emoji(master.category)} ${ComplaintCategory.displayName(master.category)}',
                AppTheme.getCategoryColor(master.category)),
            _chip(ComplaintPriority.displayName(master.priority), AppTheme.getPriorityColor(master.priority)),
            _chip('${master.reportCount} report${master.reportCount == 1 ? '' : 's'}',
                master.reportCount > 1 ? AppColors.warning : AppColors.onSurfaceVariant),
          ]),
          const SizedBox(height: 10),
          _kv('Department', master.department),
          _kv('Opened', AppDateUtils.formatDateTime(master.createdAt)),
          if (master.rejectionReason != null && master.status == ComplaintStatus.rejected)
            _kv('Rejection reason', master.rejectionReason!),

          // ── Map + navigation ──
          _section('Location'),
          Text('📍 ${master.location.address}', style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 8),
          if (hasLocation) ...[
            SizedBox(
              height: 220,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: StreetMap(
                  center: target,
                  zoom: 16,
                  markers: [
                    Marker(
                      point: target,
                      width: 44,
                      height: 44,
                      child: MapPin(color: AppTheme.getCategoryColor(master.category)),
                    ),
                    if (_me != null)
                      Marker(
                        point: _me!,
                        width: 30,
                        height: 30,
                        child: const MapPin(color: AppColors.info, icon: Icons.person_pin_circle),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: Text(
                  _distanceKm != null
                      ? 'You are ${_distanceKm!.toStringAsFixed(_distanceKm! < 10 ? 1 : 0)} km away'
                      : '${target.latitude.toStringAsFixed(5)}, ${target.longitude.toStringAsFixed(5)}',
                  style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant),
                ),
              ),
              ElevatedButton.icon(
                onPressed: () async {
                  final ok = await openDirections(target.latitude, target.longitude);
                  if (!ok && context.mounted) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(const SnackBar(content: Text('No maps app or browser available')));
                  }
                },
                icon: const Icon(Icons.directions_rounded, size: 18),
                label: const Text('Directions'),
              ),
            ]),
          ] else
            const Text('No GPS location recorded for this issue.', style: TextStyle(color: AppColors.error)),

          // ── Resolution ──
          if (master.resolution != null && master.status == ComplaintStatus.resolved) ...[
            _section('Work completed'),
            Row(children: [
              Expanded(child: _labelledPhoto('Before', master.resolution!.beforeImage)),
              const SizedBox(width: 10),
              Expanded(child: _labelledPhoto('After', master.resolution!.afterImage)),
            ]),
            const SizedBox(height: 8),
            _kv('Resolved by', master.resolution!.resolvedBy ?? '-'),
            if (master.resolution!.resolvedAt != null)
              _kv('Resolved at', AppDateUtils.formatDateTime(master.resolution!.resolvedAt!)),
            if ((master.resolution!.resolutionNotes ?? '').isNotEmpty)
              _kv('Notes', master.resolution!.resolutionNotes!),
          ],

          // ── Linked reports ──
          _section('Citizen reports (${reports.length})'),
          const Text('Each submission is kept with its own photo and details.',
              style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
          const SizedBox(height: 8),
          ...reports.map((c) => _ReportTile(complaint: c, isPrimary: c.complaintId == master.primaryComplaintId)),

          // ── Assignments ──
          _section('Assignments'),
          if (service.assignmentsForMaster(master.masterId).isEmpty)
            const Text('Not assigned yet.', style: TextStyle(fontSize: 13)),
          ...service.assignmentsForMaster(master.masterId).reversed.map((a) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(a.active ? Icons.engineering : Icons.history,
                    color: a.active ? AppColors.success : AppColors.onSurfaceMuted),
                title: Text('${a.workerName} • ${a.department}',
                    style: TextStyle(fontWeight: a.active ? FontWeight.w700 : FontWeight.w400)),
                subtitle: Text('${a.active ? 'Current' : 'Previous'} • by ${a.assignedBy} • '
                    '${AppDateUtils.formatDateTime(a.assignedAt)}'),
              )),

          // ── History ──
          _section('History'),
          _HistoryList(entries: service.historyForMaster(master.masterId)),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget? _actions(BuildContext context, MasterComplaint m,
      {required bool isAdmin, required bool isMyTask, required String by}) {
    if (!m.isOpen) return null;
    final service = Provider.of<ComplaintService>(context, listen: false);
    final buttons = <Widget>[];

    if (isAdmin) {
      buttons.addAll([
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => showRejectDialog(context, m, by: by),
            style: OutlinedButton.styleFrom(foregroundColor: AppColors.error),
            icon: const Icon(Icons.block, size: 18),
            label: const Text('Reject'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: ElevatedButton.icon(
            onPressed: () => showAssignDialog(context, m),
            icon: const Icon(Icons.engineering_rounded, size: 18),
            label: Text(m.assignment?.workerId == null ? 'Assign In-charge' : 'Re-assign'),
          ),
        ),
      ]);
    } else if (isMyTask) {
      buttons.addAll([
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => showRejectDialog(context, m, by: by),
            style: OutlinedButton.styleFrom(foregroundColor: AppColors.error),
            icon: const Icon(Icons.block, size: 18),
            label: const Text('Reject'),
          ),
        ),
        const SizedBox(width: 8),
        if (m.status == ComplaintStatus.assigned) ...[
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => service.updateMasterStatus(m.masterId, ComplaintStatus.inProgress,
                  by: by, note: 'Work started'),
              icon: const Icon(Icons.build_outlined, size: 18),
              label: const Text('Start'),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          flex: 2,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.success),
            onPressed: () => showDialog(
              context: context,
              barrierDismissible: false,
              builder: (_) => CompleteWorkDialog(master: m, parentContext: context),
            ),
            icon: const Icon(Icons.check_circle_outline, size: 18),
            label: const Text('Resolved'),
          ),
        ),
      ]);
    }
    if (buttons.isEmpty) return null;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(children: buttons),
      ),
    );
  }

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 8),
        child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
      );

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
              width: 120,
              child: Text(k, style: const TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant))),
          Expanded(child: Text(v, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
        ]),
      );

  Widget _chip(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
      );

  Widget _labelledPhoto(String label, String? path) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          LocalPhoto(path: path, height: 130, width: double.infinity),
        ],
      );
}

class _ReportTile extends StatelessWidget {
  final ComplaintModel complaint;
  final bool isPrimary;
  const _ReportTile({required this.complaint, required this.isPrimary});

  @override
  Widget build(BuildContext context) {
    final ai = complaint.aiAnalysis;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AppColors.outline)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.pushNamed(context, AppRoutes.complaintDetail, arguments: complaint.complaintId),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            LocalPhoto(path: complaint.images.geoTaggedUrl, width: 64, height: 64),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Text(complaint.citizenName,
                        style: const TextStyle(fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis),
                  ),
                  if (isPrimary)
                    const Text('FIRST REPORT',
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.primary)),
                ]),
                Text('#${complaint.complaintId} • ${AppDateUtils.formatDateTime(complaint.createdAt)}',
                    style: const TextStyle(fontSize: 11, color: AppColors.onSurfaceMuted)),
                if (complaint.description.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(complaint.description,
                        maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                  ),
                if (ai != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'AI: ${ComplaintCategory.displayName(complaint.category)} '
                      '${(ai.confidence * 100).round()}% • ${_classLabel(complaint.classificationStatus)}',
                      style: const TextStyle(fontSize: 11, color: AppColors.secondary, fontWeight: FontWeight.w600),
                    ),
                  ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  static String _classLabel(String s) => switch (s) {
        ClassificationStatus.needsReview => 'needs review',
        ClassificationStatus.corrected => 'corrected by admin',
        _ => 'accepted',
      };
}

class _HistoryList extends StatelessWidget {
  final List<StatusHistoryEntry> entries;
  const _HistoryList({required this.entries});

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const Text('No history yet.');
    return Column(
      children: entries.reversed.map((h) {
        final color = AppTheme.getStatusColor(h.toStatus);
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(top: 4, right: 10),
            child: Icon(Icons.circle, size: 10, color: color),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  h.fromStatus == null || h.fromStatus == h.toStatus
                      ? ComplaintStatus.displayName(h.toStatus)
                      : '${ComplaintStatus.displayName(h.fromStatus!)} → ${ComplaintStatus.displayName(h.toStatus)}',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: color),
                ),
                if (h.note != null) Text(h.note!, style: const TextStyle(fontSize: 12)),
                Text(
                    '${h.entityType == 'complaint' ? 'Report ${h.entityId} • ' : ''}${h.changedBy} • '
                    '${AppDateUtils.formatDateTime(h.changedAt)}',
                    style: const TextStyle(fontSize: 11, color: AppColors.onSurfaceMuted)),
              ]),
            ),
          ),
        ]);
      }).toList(),
    );
  }
}

/// The in-charge must photograph the finished work; this closes the work
/// request and every linked citizen report.
class CompleteWorkDialog extends StatefulWidget {
  final MasterComplaint master;
  final BuildContext parentContext;
  const CompleteWorkDialog({super.key, required this.master, required this.parentContext});

  @override
  State<CompleteWorkDialog> createState() => _CompleteWorkDialogState();
}

class _CompleteWorkDialogState extends State<CompleteWorkDialog> {
  final _notes = TextEditingController();
  String? _photo;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _takePhoto() async {
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 80, maxWidth: 1600);
      if (picked == null) return;
      final dir = await getApplicationDocumentsDirectory();
      final saveDir = Directory(p.join(dir.path, 'resolution_photos'));
      await saveDir.create(recursive: true);
      final saved = p.join(saveDir.path, 'DONE_${widget.master.masterId}_${DateTime.now().millisecondsSinceEpoch}.jpg');
      await File(picked.path).copy(saved);
      if (!mounted) return;
      setState(() {
        _photo = saved;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not open camera: $e');
    }
  }

  Future<void> _submit() async {
    setState(() => _busy = true);
    final user = Provider.of<AuthService>(context, listen: false).currentUser;
    await Provider.of<ComplaintService>(context, listen: false).resolveMaster(
      masterId: widget.master.masterId,
      resolvedBy: user?.name ?? 'Field In-charge',
      notes: _notes.text.trim().isEmpty ? 'Work completed. Photo proof attached.' : _notes.text.trim(),
      afterImage: _photo,
    );
    if (mounted) Navigator.pop(context);
    final parent = widget.parentContext;
    if (parent.mounted) {
      ScaffoldMessenger.of(parent).showSnackBar(SnackBar(
        backgroundColor: AppColors.success,
        content: Text('Resolved ✓ ${widget.master.reportCount} citizen report(s) updated.'),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text('Mark as Resolved'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('1. Photo of completed work *', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            const SizedBox(height: 8),
            if (_photo != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.file(File(_photo!), height: 160, fit: BoxFit.cover),
              ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _takePhoto,
              icon: const Icon(Icons.photo_camera_outlined),
              label: Text(_photo == null ? 'Take Completion Photo' : 'Retake Photo'),
            ),
            const SizedBox(height: 14),
            const Text('2. Completion details', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            const SizedBox(height: 8),
            TextField(
              controller: _notes,
              maxLines: 3,
              decoration: const InputDecoration(hintText: 'e.g. Pothole filled with cold-mix asphalt.'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: AppColors.error, fontSize: 12)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: _busy || _photo == null ? null : _submit,
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.success),
          child: _busy
              ? const SizedBox(
                  width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Close Task'),
        ),
      ],
    );
  }
}
