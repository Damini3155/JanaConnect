import 'package:flutter/material.dart';
import 'package:geo_tag_camera/app/theme.dart';
import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/core/utils/date_utils.dart';
import 'package:geo_tag_camera/core/widgets/local_photo.dart';
import 'package:geo_tag_camera/features/complaints/models/master_complaint.dart';

/// Card for one master complaint (work request) with its report count.
class MasterCard extends StatelessWidget {
  final MasterComplaint master;
  final String? photoPath;
  final VoidCallback? onTap;
  final Widget? footer;

  const MasterCard({super.key, required this.master, this.photoPath, this.onTap, this.footer});

  @override
  Widget build(BuildContext context) {
    final statusColor = AppTheme.getStatusColor(master.status);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.outline),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _Pill(text: ComplaintStatus.displayName(master.status), color: statusColor),
                  const SizedBox(width: 6),
                  _Pill(
                    text: ComplaintPriority.displayName(master.priority).toUpperCase(),
                    color: AppTheme.getPriorityColor(master.priority),
                  ),
                  const Spacer(),
                  Text(master.masterId,
                      style: const TextStyle(fontSize: 11, color: AppColors.onSurfaceMuted, fontWeight: FontWeight.w600)),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LocalPhoto(path: photoPath, width: 68, height: 68, zoomable: false),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(master.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        Text(
                          '${ComplaintCategory.emoji(master.category)} ${ComplaintCategory.displayName(master.category)} • ${master.department}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '📍 ${master.location.address}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.people_alt_outlined,
                      size: 15, color: master.reportCount > 1 ? AppColors.warning : AppColors.onSurfaceMuted),
                  const SizedBox(width: 4),
                  Text(
                    master.reportCount == 1 ? '1 report' : '${master.reportCount} citizen reports',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: master.reportCount > 1 ? AppColors.warning : AppColors.onSurfaceVariant,
                    ),
                  ),
                  const Spacer(),
                  if (master.assignment?.workerName != null)
                    Flexible(
                      child: Text(
                        '👷 ${master.assignment!.workerName}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant),
                      ),
                    )
                  else
                    Text(AppDateUtils.timeAgo(master.createdAt),
                        style: const TextStyle(fontSize: 11, color: AppColors.onSurfaceMuted)),
                ],
              ),
              if (footer != null) ...[const SizedBox(height: 8), footer!],
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String text;
  final Color color;
  const _Pill({required this.text, required this.color});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
      );
}
