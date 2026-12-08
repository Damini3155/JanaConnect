import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:geo_tag_camera/app/routes.dart';
import 'package:geo_tag_camera/app/theme.dart';
import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/core/constants/staff_directory.dart';
import 'package:geo_tag_camera/core/widgets/custom_error_widget.dart';
import 'package:geo_tag_camera/features/admin/widgets/assign_dialog.dart';
import 'package:geo_tag_camera/features/complaints/services/complaint_service.dart';
import 'package:geo_tag_camera/features/complaints/widgets/master_card.dart';

/// Admin list of master complaints (one per physical issue) with report
/// counts, search and status / category / department filters.
class AdminComplaintsScreen extends StatefulWidget {
  const AdminComplaintsScreen({super.key});

  @override
  State<AdminComplaintsScreen> createState() => _AdminComplaintsScreenState();
}

class _AdminComplaintsScreenState extends State<AdminComplaintsScreen> {
  String? _status;
  String? _category;
  String? _department;
  String _query = '';

  static const _statusFilters = [
    ComplaintStatus.submitted,
    ComplaintStatus.assigned,
    ComplaintStatus.inProgress,
    ComplaintStatus.resolved,
    ComplaintStatus.rejected,
  ];

  @override
  Widget build(BuildContext context) {
    final service = Provider.of<ComplaintService>(context);
    final q = _query.toLowerCase();
    final list = service.masters.where((m) {
      if (_status != null && m.status != _status) return false;
      if (_category != null && m.category != _category) return false;
      if (_department != null && m.department != _department) return false;
      if (q.isNotEmpty &&
          !m.title.toLowerCase().contains(q) &&
          !m.location.address.toLowerCase().contains(q) &&
          !m.masterId.toLowerCase().contains(q) &&
          !m.complaintIds.any((id) => id.toLowerCase().contains(q))) {
        return false;
      }
      return true;
    }).toList();
    final reviewCount = service.pendingDuplicateReview.length + service.pendingClassificationReview.length;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Work Requests'),
        actions: [
          IconButton(
            tooltip: 'Map',
            icon: const Icon(Icons.map_outlined),
            onPressed: () => Navigator.pushNamed(context, AppRoutes.complaintMap),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: TextField(
                onChanged: (v) => setState(() => _query = v),
                decoration: const InputDecoration(
                  hintText: 'Search by WR / complaint ID, title, location...',
                  prefixIcon: Icon(Icons.search_rounded),
                  isDense: true,
                ),
              ),
            ),
            if (reviewCount > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Material(
                  color: AppColors.warningLight,
                  borderRadius: BorderRadius.circular(12),
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.pending_actions, color: AppColors.warning),
                    title: Text('$reviewCount report(s) waiting for review',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('Suspected duplicates / uncertain AI category'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.pushNamed(context, AppRoutes.reviewQueue),
                  ),
                ),
              ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(children: [
                _chip('All', _status == null, () => setState(() => _status = null)),
                ..._statusFilters.map((s) =>
                    _chip(ComplaintStatus.displayName(s), _status == s, () => setState(() => _status = s))),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [
                Expanded(
                  child: _dropdown<String>(
                    hint: 'All categories',
                    value: _category,
                    items: ComplaintCategory.all,
                    label: (c) => '${ComplaintCategory.emoji(c)} ${ComplaintCategory.displayName(c)}',
                    onChanged: (v) => setState(() => _category = v),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _dropdown<String>(
                    hint: 'All departments',
                    value: _department,
                    items: StaffDirectory.departments,
                    label: (d) => d.replaceAll(' Department', ''),
                    onChanged: (v) => setState(() => _department = v),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: list.isEmpty
                  ? EmptyStateWidget(
                      title: 'No work requests',
                      subtitle: service.masters.isEmpty
                          ? 'No citizen complaints in the system yet.'
                          : 'Try clearing your filters or search terms.',
                      icon: Icons.inbox_outlined,
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: list.length,
                      itemBuilder: (context, i) {
                        final m = list[i];
                        return MasterCard(
                          master: m,
                          photoPath: service.complaintById(m.primaryComplaintId)?.images.geoTaggedUrl,
                          onTap: () => Navigator.pushNamed(context, AppRoutes.masterDetail, arguments: m.masterId),
                          footer: m.isOpen && m.assignment?.workerId == null
                              ? Align(
                                  alignment: Alignment.centerRight,
                                  child: OutlinedButton.icon(
                                    onPressed: () => showAssignDialog(context, m),
                                    icon: const Icon(Icons.engineering_rounded, size: 16),
                                    label: const Text('Assign In-charge', style: TextStyle(fontSize: 12)),
                                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                                  ),
                                )
                              : null,
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: FilterChip(label: Text(label), selected: selected, onSelected: (_) => onTap()),
      );

  Widget _dropdown<T>({
    required String hint,
    required T? value,
    required List<T> items,
    required String Function(T) label,
    required ValueChanged<T?> onChanged,
  }) {
    return DropdownButtonFormField<T?>(
      initialValue: value,
      isExpanded: true,
      decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10)),
      items: [
        DropdownMenuItem<T?>(value: null, child: Text(hint, style: const TextStyle(fontSize: 13))),
        ...items.map((i) => DropdownMenuItem<T?>(
            value: i, child: Text(label(i), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)))),
      ],
      onChanged: onChanged,
    );
  }
}
