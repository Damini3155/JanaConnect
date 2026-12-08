import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:geo_tag_camera/app/routes.dart';
import 'package:geo_tag_camera/app/theme.dart';
import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/core/constants/staff_directory.dart';
import 'package:geo_tag_camera/features/auth/services/auth_service.dart';
import 'package:geo_tag_camera/features/complaints/services/complaint_service.dart';
import 'package:geo_tag_camera/features/complaints/widgets/master_card.dart';

/// Field in-charge dashboard: counts by status, a map of tasks and the
/// open assigned work requests.
class WorkerHomeScreen extends StatelessWidget {
  const WorkerHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthService>(context);
    final service = Provider.of<ComplaintService>(context);
    final user = auth.currentUser;
    final staff = StaffDirectory.byId(user?.uid);

    final tasks = user == null ? const [] : service.getWorkerMasters(user.uid);
    int count(String s) => tasks.where((m) => m.status == s).length;
    final open = tasks.where((m) => m.isOpen).toList()
      ..sort((a, b) => _priorityRank(b.priority).compareTo(_priorityRank(a.priority)));

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Field In-charge'),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            icon: const Icon(Icons.logout_rounded),
            tooltip: 'Logout',
            onPressed: () async {
              await auth.logout();
              if (context.mounted) Navigator.pushReplacementNamed(context, AppRoutes.login);
            },
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(20)),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(user?.name ?? 'Field In-charge',
                        style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text(
                      staff != null ? '${staff.designation}\n${staff.department}' : AppConstants.appName,
                      style: const TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ]),
                ),
                const Icon(Icons.engineering_rounded, color: Colors.white30, size: 48),
              ]),
            ),
            const SizedBox(height: 16),
            Row(children: [
              _stat('Assigned', count(ComplaintStatus.assigned), AppColors.statusAssigned),
              _stat('In Progress', count(ComplaintStatus.inProgress), AppColors.statusInProgress),
              _stat('Resolved', count(ComplaintStatus.resolved), AppColors.statusResolved),
              _stat('Rejected', count(ComplaintStatus.rejected), AppColors.statusRejected),
            ]),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.pushNamed(context, AppRoutes.complaintMap),
                  icon: const Icon(Icons.map_outlined),
                  label: const Text('Tasks Map'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => Navigator.pushNamed(context, AppRoutes.assignedComplaints),
                  icon: const Icon(Icons.assignment_outlined),
                  label: const Text('All My Tasks'),
                ),
              ),
            ]),
            const SizedBox(height: 20),
            Text('Open tasks (${open.length})', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            if (open.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 30),
                child: Center(
                  child: Text('No open tasks. New assignments from the admin appear here.',
                      textAlign: TextAlign.center, style: TextStyle(color: AppColors.onSurfaceVariant)),
                ),
              )
            else
              ...open.map((m) => MasterCard(
                    master: m,
                    photoPath: service.complaintById(m.primaryComplaintId)?.images.geoTaggedUrl,
                    onTap: () => Navigator.pushNamed(context, AppRoutes.masterDetail, arguments: m.masterId),
                  )),
          ],
        ),
      ),
    );
  }

  static int _priorityRank(String p) => ComplaintPriority.all.indexOf(p);

  Widget _stat(String label, int value, Color color) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withValues(alpha: 0.3)),
          ),
          child: Column(children: [
            Text('$value', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: color)),
            Text(label, style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600)),
          ]),
        ),
      );
}
