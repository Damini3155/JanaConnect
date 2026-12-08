import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:geo_tag_camera/app/routes.dart';
import 'package:geo_tag_camera/app/theme.dart';
import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/core/utils/date_utils.dart';
import 'package:geo_tag_camera/core/widgets/custom_error_widget.dart';
import 'package:geo_tag_camera/core/widgets/local_photo.dart';
import 'package:geo_tag_camera/features/auth/services/auth_service.dart';
import 'package:geo_tag_camera/features/complaints/models/complaint_model.dart';
import 'package:geo_tag_camera/features/complaints/services/complaint_service.dart';

/// Admin review queue:
///  * suspected duplicates — compare side by side, then merge or keep separate
///  * uncertain AI categories — confirm or correct
class ReviewQueueScreen extends StatelessWidget {
  const ReviewQueueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = Provider.of<ComplaintService>(context);
    final dups = service.pendingDuplicateReview;
    final cls = service.pendingClassificationReview;

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('Review Queue'),
          bottom: TabBar(tabs: [
            Tab(text: 'Duplicates (${dups.length})'),
            Tab(text: 'AI Category (${cls.length})'),
          ]),
        ),
        body: TabBarView(children: [
          dups.isEmpty
              ? const EmptyStateWidget(
                  title: 'No suspected duplicates',
                  subtitle: 'New reports near an open issue of the same type appear here.',
                  icon: Icons.copy_all_outlined,
                )
              : ListView(padding: const EdgeInsets.all(16), children: dups.map((c) => _DuplicateCard(c)).toList()),
          cls.isEmpty
              ? const EmptyStateWidget(
                  title: 'Nothing to verify',
                  subtitle: 'Low-confidence or conflicting AI categories appear here.',
                  icon: Icons.fact_check_outlined,
                )
              : ListView(padding: const EdgeInsets.all(16), children: cls.map((c) => _ClassificationCard(c)).toList()),
        ]),
      ),
    );
  }
}

class _DuplicateCard extends StatelessWidget {
  final ComplaintModel complaint;
  const _DuplicateCard(this.complaint);

  @override
  Widget build(BuildContext context) {
    final service = Provider.of<ComplaintService>(context, listen: false);
    final by = Provider.of<AuthService>(context, listen: false).currentUser?.name ?? 'Admin';
    final cand = complaint.duplicateCandidate!;
    final master = service.masterById(cand.masterId);
    final existing = master == null ? null : service.complaintById(master.primaryComplaintId);

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 14),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AppColors.outline)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.copy_all_rounded, color: AppColors.warning, size: 18),
            const SizedBox(width: 6),
            Expanded(
              child: Text('Match score ${(cand.score * 100).round()}%',
                  style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.warning)),
            ),
            Text(AppDateUtils.timeAgo(complaint.createdAt),
                style: const TextStyle(fontSize: 11, color: AppColors.onSurfaceMuted)),
          ]),
          const SizedBox(height: 4),
          Text(cand.reason, style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
          const SizedBox(height: 12),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: _side(
                context,
                'NEW REPORT',
                complaint.images.geoTaggedUrl,
                '${ComplaintCategory.displayName(complaint.category)}\n${complaint.citizenName}',
                complaint.description,
                () => Navigator.pushNamed(context, AppRoutes.complaintDetail, arguments: complaint.complaintId),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: master == null
                  ? const Text('Existing issue no longer available')
                  : _side(
                      context,
                      'EXISTING ${master.masterId}',
                      existing?.images.geoTaggedUrl,
                      '${ComplaintCategory.displayName(master.category)}\n${master.reportCount} report(s) • '
                          '${ComplaintStatus.displayName(master.status)}',
                      existing?.description ?? '',
                      () => Navigator.pushNamed(context, AppRoutes.masterDetail, arguments: master.masterId),
                    ),
            ),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () async {
                  await service.rejectDuplicate(complaint.complaintId, by: by);
                  if (context.mounted) _toast(context, 'Kept separate — new work request created');
                },
                child: const Text('Different issue'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton(
                onPressed: master == null || !master.isOpen
                    ? null
                    : () async {
                        await service.confirmDuplicate(complaint.complaintId, by: by);
                        if (context.mounted) _toast(context, 'Linked to ${master.masterId}');
                      },
                child: const Text('Same issue — link'),
              ),
            ),
          ]),
        ]),
      ),
    );
  }

  Widget _side(BuildContext context, String label, String? photo, String meta, String desc, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.primary)),
        const SizedBox(height: 4),
        LocalPhoto(path: photo, height: 110, width: double.infinity),
        const SizedBox(height: 4),
        Text(meta, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        if (desc.isNotEmpty)
          Text(desc, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
      ]),
    );
  }
}

class _ClassificationCard extends StatefulWidget {
  final ComplaintModel complaint;
  const _ClassificationCard(this.complaint);

  @override
  State<_ClassificationCard> createState() => _ClassificationCardState();
}

class _ClassificationCardState extends State<_ClassificationCard> {
  late String _category = widget.complaint.category;

  @override
  Widget build(BuildContext context) {
    final c = widget.complaint;
    final service = Provider.of<ComplaintService>(context, listen: false);
    final by = Provider.of<AuthService>(context, listen: false).currentUser?.name ?? 'Admin';
    final ai = c.aiAnalysis;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 14),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AppColors.outline)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            LocalPhoto(path: c.images.geoTaggedUrl, width: 96, height: 96),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('#${c.complaintId}', style: const TextStyle(fontSize: 11, color: AppColors.onSurfaceMuted)),
                Text(
                  'AI: ${ComplaintCategory.displayName(c.category)} (${((ai?.confidence ?? 0) * 100).round()}%)',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                if (c.citizenCategory != null && c.citizenCategory != ComplaintCategory.other)
                  Text('Citizen chose: ${ComplaintCategory.displayName(c.citizenCategory!)}',
                      style: const TextStyle(fontSize: 12)),
                if (ai != null) Text('Source: ${ai.source}', style: const TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant)),
                if (ai?.pothole != null)
                  Text(
                    ai!.pothole!.detected
                        ? 'Pothole model: ${ai.pothole!.totalPotholes} found (${(ai.pothole!.maxConfidence * 100).round()}%)'
                        : 'Pothole model: no pothole in photo',
                    style: const TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant),
                  ),
                if (c.description.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('"${c.description}"', maxLines: 3, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic)),
                  ),
              ]),
            ),
          ]),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _category,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Correct category', isDense: true),
            items: ComplaintCategory.all
                .map((k) => DropdownMenuItem(
                    value: k, child: Text('${ComplaintCategory.emoji(k)}  ${ComplaintCategory.displayName(k)}')))
                .toList(),
            onChanged: (v) => setState(() => _category = v ?? _category),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () async {
                if (_category == c.category) {
                  await service.acceptClassification(c.complaintId, by: by);
                  if (context.mounted) _toast(context, 'AI category confirmed');
                } else {
                  await service.correctCategory(c.complaintId, _category, by: by);
                  if (context.mounted) _toast(context, 'Category corrected');
                }
              },
              child: Text(_category == c.category ? 'Confirm AI category' : 'Save correction'),
            ),
          ),
        ]),
      ),
    );
  }
}

void _toast(BuildContext context, String msg) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
