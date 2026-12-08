import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:geo_tag_camera/app/routes.dart';
import 'package:geo_tag_camera/app/theme.dart';
import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/core/widgets/custom_error_widget.dart';
import 'package:geo_tag_camera/core/widgets/street_map.dart';
import 'package:geo_tag_camera/features/auth/services/auth_service.dart';
import 'package:geo_tag_camera/features/complaints/services/complaint_service.dart';
import 'package:geo_tag_camera/features/complaints/widgets/master_card.dart';

/// All work requests assigned to the logged-in in-charge, by status.
class AssignedComplaintsScreen extends StatelessWidget {
  const AssignedComplaintsScreen({super.key});

  static const _tabs = [
    ComplaintStatus.assigned,
    ComplaintStatus.inProgress,
    ComplaintStatus.resolved,
    ComplaintStatus.rejected,
  ];

  @override
  Widget build(BuildContext context) {
    final user = Provider.of<AuthService>(context).currentUser;
    final service = Provider.of<ComplaintService>(context);
    final tasks = user == null ? const [] : service.getWorkerMasters(user.uid);

    return DefaultTabController(
      length: _tabs.length,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('My Tasks'),
          bottom: TabBar(
            isScrollable: true,
            tabs: _tabs
                .map((s) => Tab(text: '${ComplaintStatus.displayName(s)} (${tasks.where((m) => m.status == s).length})'))
                .toList(),
          ),
        ),
        body: TabBarView(
          children: _tabs.map((s) {
            final list = tasks.where((m) => m.status == s).toList();
            if (list.isEmpty) {
              return const EmptyStateWidget(
                title: 'Nothing here',
                subtitle: 'Tasks assigned to you by the municipal admin appear in these tabs.',
                icon: Icons.task_outlined,
              );
            }
            return ListView(
              padding: const EdgeInsets.all(16),
              children: list
                  .map((m) => MasterCard(
                        master: m,
                        photoPath: service.complaintById(m.primaryComplaintId)?.images.geoTaggedUrl,
                        onTap: () => Navigator.pushNamed(context, AppRoutes.masterDetail, arguments: m.masterId),
                        footer: m.isOpen
                            ? Align(
                                alignment: Alignment.centerRight,
                                child: TextButton.icon(
                                  onPressed: () => openDirections(m.location.latitude, m.location.longitude),
                                  icon: const Icon(Icons.directions, size: 18),
                                  label: const Text('Navigate'),
                                ),
                              )
                            : null,
                      ))
                  .toList(),
            );
          }).toList(),
        ),
      ),
    );
  }
}
