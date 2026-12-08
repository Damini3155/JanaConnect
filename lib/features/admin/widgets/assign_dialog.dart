import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:geo_tag_camera/app/theme.dart';
import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/core/constants/staff_directory.dart';
import 'package:geo_tag_camera/features/auth/services/auth_service.dart';
import 'package:geo_tag_camera/features/complaints/models/master_complaint.dart';
import 'package:geo_tag_camera/features/complaints/services/complaint_service.dart';

/// Assign (or re-assign) a work request to one department in-charge.
Future<void> showAssignDialog(BuildContext context, MasterComplaint master) {
  final service = Provider.of<ComplaintService>(context, listen: false);
  final admin = Provider.of<AuthService>(context, listen: false).currentUser;

  var dept = master.department;
  if (!StaffDirectory.departments.contains(dept)) dept = Department.general;
  StaffMember? staff = StaffDirectory.byId(master.assignment?.workerId) ?? StaffDirectory.forDepartment(dept).firstOrNull;

  return showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.engineering_rounded, color: AppColors.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(master.assignment?.workerId == null ? 'Assign In-charge' : 'Re-assign In-charge')),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${master.masterId} • ${master.reportCount} report(s)',
                  style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
              const SizedBox(height: 12),
              const Text('Department', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                initialValue: dept,
                isExpanded: true,
                items: StaffDirectory.departments
                    .map((d) => DropdownMenuItem(value: d, child: Text(d, overflow: TextOverflow.ellipsis)))
                    .toList(),
                onChanged: (v) {
                  if (v == null) return;
                  setState(() {
                    dept = v;
                    staff = StaffDirectory.forDepartment(v).firstOrNull;
                  });
                },
              ),
              const SizedBox(height: 14),
              const Text('Department In-charge', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              RadioGroup<String>(
                groupValue: staff?.id,
                onChanged: (id) => setState(() => staff = StaffDirectory.byId(id)),
                child: Column(
                  children: StaffDirectory.forDepartment(dept)
                      .map((s) => RadioListTile<String>(
                            value: s.id,
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: Text(s.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text('${s.designation} • ${s.id}\n📞 ${s.phone}'),
                            isThreeLine: true,
                          ))
                      .toList(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: staff == null
                ? null
                : () async {
                    final s = staff!;
                    await service.assignMaster(
                      masterId: master.masterId,
                      department: dept,
                      workerId: s.id,
                      workerName: s.name,
                      assignedBy: admin?.name ?? 'Admin',
                    );
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text('Assigned to ${s.name} (${s.department})')));
                    }
                  },
            child: const Text('Assign'),
          ),
        ],
      ),
    ),
  );
}

/// Ask for a reason, then reject the work request.
Future<void> showRejectDialog(BuildContext context, MasterComplaint master, {required String by}) async {
  final controller = TextEditingController();
  final service = Provider.of<ComplaintService>(context, listen: false);
  final reason = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Reject work request'),
      content: TextField(
        controller: controller,
        autofocus: true,
        maxLines: 3,
        decoration: const InputDecoration(hintText: 'Reason (e.g. private property, not municipal scope)'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
          onPressed: () {
            final r = controller.text.trim();
            if (r.isNotEmpty) Navigator.pop(ctx, r);
          },
          child: const Text('Reject'),
        ),
      ],
    ),
  );
  controller.dispose();
  if (reason == null) return;
  await service.rejectMaster(master.masterId, reason: reason, by: by);
}
