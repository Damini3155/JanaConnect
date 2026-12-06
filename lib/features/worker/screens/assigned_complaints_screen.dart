import 'dart:io';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:geo_tag_camera/app/routes.dart';
import 'package:geo_tag_camera/app/theme.dart';
import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/core/widgets/custom_error_widget.dart';
import 'package:geo_tag_camera/features/auth/services/auth_service.dart';
import 'package:geo_tag_camera/features/complaints/services/complaint_service.dart';
import 'package:geo_tag_camera/features/complaints/widgets/complaint_card.dart';

/// Assigned Complaints Screen for Field Workers
class AssignedComplaintsScreen extends StatelessWidget {
  const AssignedComplaintsScreen({super.key});

  void _showResolveDialog(BuildContext context, String complaintId) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CompleteTaskDialog(complaintId: complaintId, parentContext: context),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authService = Provider.of<AuthService>(context);
    final complaintService = Provider.of<ComplaintService>(context);

    final currentUser = authService.currentUser;
    final assignedList = currentUser != null
        ? complaintService.getWorkerComplaints(currentUser.uid)
        : complaintService.complaints;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Assigned Field Tasks'),
      ),
      body: SafeArea(
        child: assignedList.isEmpty
            ? const EmptyStateWidget(
                title: 'No tasks assigned',
                subtitle: 'Check back later or refresh when municipal admin dispatches new tickets.',
                icon: Icons.task_outlined,
              )
            : ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: assignedList.length,
                itemBuilder: (context, index) {
                  final complaint = assignedList[index];
                  final isResolved = complaint.status == ComplaintStatus.resolved;

                  return Column(
                    children: [
                      ComplaintCard(
                        complaint: complaint,
                        onTap: () => Navigator.pushNamed(
                          context,
                          AppRoutes.complaintDetail,
                          arguments: complaint.complaintId,
                        ),
                      ),
                      if (!isResolved) ...[
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () async {
                                  await complaintService.updateComplaintStatus(
                                    complaint.complaintId,
                                    ComplaintStatus.inProgress,
                                  );
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text('Status updated to IN PROGRESS')),
                                    );
                                  }
                                },
                                icon: const Icon(Icons.build_outlined, size: 16),
                                label: const Text('Start Work', style: TextStyle(fontSize: 12)),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                              const SizedBox(width: 8),
                              ElevatedButton.icon(
                                onPressed: () => _showResolveDialog(context, complaint.complaintId),
                                icon: const Icon(Icons.check_circle_outline, size: 16),
                                label: const Text('Complete Task', style: TextStyle(fontSize: 12)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.success,
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
      ),
    );
  }
}

/// Completion dialog: the in-charge must photograph the finished work.
/// Submitting closes the complaint with the after-photo as proof.
class _CompleteTaskDialog extends StatefulWidget {
  final String complaintId;
  final BuildContext parentContext;

  const _CompleteTaskDialog({required this.complaintId, required this.parentContext});

  @override
  State<_CompleteTaskDialog> createState() => _CompleteTaskDialogState();
}

class _CompleteTaskDialogState extends State<_CompleteTaskDialog> {
  final _notesController = TextEditingController();
  String? _photoPath;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _takePhoto() async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.camera,
        imageQuality: 80,
        maxWidth: 1600,
      );
      if (picked == null) return;

      // Copy out of the temp cache so the proof photo survives.
      final dir = await getApplicationDocumentsDirectory();
      final saveDir = Directory(p.join(dir.path, 'resolution_photos'));
      if (!await saveDir.exists()) await saveDir.create(recursive: true);
      final savedPath = p.join(
        saveDir.path,
        'DONE_${widget.complaintId}_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      await File(picked.path).copy(savedPath);

      if (!mounted) return;
      setState(() {
        _photoPath = savedPath;
        _error = null;
      });
    } catch (e) {
      debugPrint('Completion photo error: $e');
      if (mounted) setState(() => _error = 'Could not open camera: $e');
    }
  }

  Future<void> _submit() async {
    if (_photoPath == null) {
      setState(() => _error = 'Take a photo of the completed work first.');
      return;
    }
    setState(() => _busy = true);

    final authService = Provider.of<AuthService>(context, listen: false);
    final complaintService = Provider.of<ComplaintService>(context, listen: false);

    await complaintService.resolveComplaint(
      complaintId: widget.complaintId,
      resolvedBy: authService.currentUser?.name ?? 'Field In-charge',
      notes: _notesController.text.trim().isEmpty
          ? 'Work completed. Photo proof attached.'
          : _notesController.text.trim(),
      afterImage: _photoPath,
    );

    if (mounted) Navigator.pop(context);
    final parent = widget.parentContext;
    if (parent.mounted) {
      ScaffoldMessenger.of(parent).showSnackBar(
        const SnackBar(
          content: Text('Task closed ✓ Completion photo sent to citizen.'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Row(
        children: [
          Icon(Icons.check_circle_outline_rounded, color: AppColors.success),
          SizedBox(width: 8),
          Expanded(child: Text('Complete Task')),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '1. Photo of completed work *',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
            const SizedBox(height: 8),
            if (_photoPath != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.file(File(_photoPath!), height: 160, fit: BoxFit.cover),
              ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _takePhoto,
              icon: const Icon(Icons.photo_camera_outlined),
              label: Text(_photoPath == null ? 'Take Completion Photo' : 'Retake Photo'),
            ),
            const SizedBox(height: 14),
            const Text(
              '2. Notes (optional)',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _notesController,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText: 'e.g. Cleared garbage and sanitised the spot.',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: AppColors.error, fontSize: 12)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _busy || _photoPath == null ? null : _submit,
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.success),
          child: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Close Task'),
        ),
      ],
    );
  }
}
