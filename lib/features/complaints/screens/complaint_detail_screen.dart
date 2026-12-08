import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:geo_tag_camera/app/routes.dart';
import 'package:geo_tag_camera/app/theme.dart';
import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/core/utils/date_utils.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geo_tag_camera/core/widgets/local_photo.dart';
import 'package:geo_tag_camera/features/ai/widgets/pothole_overlay.dart';
import 'package:geo_tag_camera/core/widgets/street_map.dart';
import 'package:geo_tag_camera/features/auth/services/auth_service.dart';
import 'package:geo_tag_camera/features/complaints/services/complaint_service.dart';
import 'package:geo_tag_camera/features/complaints/widgets/status_timeline.dart';

/// Complaint Detail Screen
/// Displays geo-tagged image, AI classification, location map, timeline, and assignment info.
class ComplaintDetailScreen extends StatelessWidget {
  final String complaintId;

  const ComplaintDetailScreen({
    super.key,
    required this.complaintId,
  });

  @override
  Widget build(BuildContext context) {
    final complaintService = Provider.of<ComplaintService>(context);

    final complaint = complaintService.complaintById(complaintId);
    if (complaint == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Complaint')),
        body: const Center(child: Text('Complaint not found on this device.')),
      );
    }
    final master = complaintService.masterById(complaint.masterId);
    final user = Provider.of<AuthService>(context).currentUser;
    final isStaff = (user?.isAdmin ?? false) || (user?.isWorker ?? false);
    final hasGps = !(complaint.location.latitude == 0 && complaint.location.longitude == 0);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text('Complaint #${complaint.complaintId}'),
        actions: [
          IconButton(
            icon: const Icon(Icons.timeline_rounded),
            onPressed: () => Navigator.pushNamed(
              context,
              AppRoutes.complaintTracking,
              arguments: complaint.complaintId,
            ),
            tooltip: 'Track Status',
          ),
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Geo-Tagged Image Banner ──────────────────────────────────────
            SizedBox(
              height: 220,
              width: double.infinity,
              child: _buildImage(
                complaint.images.geoTaggedUrl.isNotEmpty
                    ? complaint.images.geoTaggedUrl
                    : complaint.images.originalUrl,
              ),
            ),

            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Badges: Category & Status & Priority
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppTheme.getStatusColor(complaint.status).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          ComplaintStatus.displayName(complaint.status),
                          style: TextStyle(
                            color: AppTheme.getStatusColor(complaint.status),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppTheme.getPriorityColor(complaint.priority).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          ComplaintPriority.displayName(complaint.priority).toUpperCase(),
                          style: TextStyle(
                            color: AppTheme.getPriorityColor(complaint.priority),
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        AppDateUtils.formatDateTime(complaint.createdAt),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.onSurfaceMuted,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 16),

                  // Title
                  Text(
                    complaint.title,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: AppColors.onSurface,
                      letterSpacing: -0.3,
                    ),
                  ),

                  const SizedBox(height: 12),

                  if (complaint.isPendingReview)
                    _banner(
                      Icons.copy_all_rounded,
                      AppColors.warning,
                      'A similar issue was already reported nearby. Municipal staff are verifying '
                      'whether this is the same problem before linking your report.',
                    )
                  else if (master != null)
                    _banner(
                      Icons.link_rounded,
                      AppColors.primary,
                      master.reportCount > 1
                          ? 'Work request ${master.masterId} • ${master.reportCount} citizens reported this issue. '
                              'It is handled once for everyone.'
                          : 'Work request ${master.masterId}',
                      onTap: isStaff
                          ? () => Navigator.pushNamed(context, AppRoutes.masterDetail, arguments: master.masterId)
                          : null,
                    ),
                  if (complaint.status == ComplaintStatus.rejected && master?.rejectionReason != null)
                    _banner(Icons.block, AppColors.error, 'Rejected: ${master!.rejectionReason}'),

                  // Location Card
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceVariant,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.outline),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.location_on, color: AppColors.accent, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                complaint.location.address,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const SizedBox(width: 28),
                            Text(
                              'Lat: ${complaint.location.latitude.toStringAsFixed(6)}  Lng: ${complaint.location.longitude.toStringAsFixed(6)}',
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  if (hasGps) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 160,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: StreetMap(
                          center: LatLng(complaint.location.latitude, complaint.location.longitude),
                          zoom: 16,
                          interactive: false,
                          markers: [
                            Marker(
                              point: LatLng(complaint.location.latitude, complaint.location.longitude),
                              width: 40,
                              height: 40,
                              child: MapPin(color: AppTheme.getCategoryColor(complaint.category)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],

                  const SizedBox(height: 20),

                  // Description
                  const Text(
                    'Description',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.onSurface,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    complaint.description,
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppColors.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),

                  const SizedBox(height: 24),

                  // AI Analysis Card (if available)
                  if (complaint.aiAnalysis != null) ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.secondary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.secondary.withValues(alpha: 0.3)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: const [
                              Icon(Icons.auto_awesome, color: AppColors.secondary, size: 20),
                              SizedBox(width: 8),
                              Text(
                                'AI Diagnostic Insights',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.secondary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          _aiInfoRow('AI Category', ComplaintCategory.displayName(complaint.aiAnalysis!.category)),
                          _aiInfoRow('Confidence Score', '${(complaint.aiAnalysis!.confidence * 100).toStringAsFixed(0)}%'),
                          _aiInfoRow(
                            'Verification',
                            switch (complaint.classificationStatus) {
                              ClassificationStatus.needsReview => 'Pending staff check',
                              ClassificationStatus.corrected =>
                                'Corrected to ${ComplaintCategory.displayName(complaint.category)}',
                              _ => 'Accepted',
                            },
                          ),
                          _aiInfoRow('Severity Level', '${complaint.aiAnalysis!.severityScore} / 10'),
                          _aiInfoRow('Recommended Dept.', complaint.aiAnalysis!.recommendedDepartment),
                          if (complaint.aiAnalysis!.pothole != null) ...[
                            const Divider(height: 20),
                            _aiInfoRow(
                              'Pothole model',
                              complaint.aiAnalysis!.pothole!.detected
                                  ? '${complaint.aiAnalysis!.pothole!.totalPotholes} pothole(s) detected'
                                  : 'No pothole detected',
                            ),
                            if (complaint.aiAnalysis!.pothole!.detected) ...[
                              _aiInfoRow('Estimated severity', complaint.aiAnalysis!.pothole!.overallSeverity ?? '-'),
                              const SizedBox(height: 6),
                              PotholeOverlayPhoto(
                                path: complaint.images.geoTaggedUrl,
                                detection: complaint.aiAnalysis!.pothole!,
                              ),
                              const SizedBox(height: 6),
                              ...complaint.aiAnalysis!.pothole!.detections.asMap().entries.map((e) => _aiInfoRow(
                                    'Pothole #${e.key + 1}',
                                    '${(e.value.confidence * 100).round()}% • ${e.value.severity} '
                                        '(${(e.value.severityConfidence * 100).round()}%)',
                                  )),
                              const Text(
                                'Severity is an automatic estimate from pothole size and appearance; staff should verify it.',
                                style: TextStyle(fontSize: 10, color: AppColors.onSurfaceVariant),
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],

                  // Timeline Section
                  const Text(
                    'Resolution Progress',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: AppColors.onSurface,
                    ),
                  ),
                  const SizedBox(height: 16),

                  StatusTimeline(
                    currentStatus: complaint.status,
                    createdAt: complaint.createdAt,
                    resolvedAt: complaint.resolution?.resolvedAt,
                  ),

                  const SizedBox(height: 24),

                  // Assigned in-charge
                  if (complaint.assignment?.workerName != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.outline),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.engineering_rounded, color: AppColors.primary),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Assigned to ${complaint.assignment!.workerName}\n${complaint.assignment!.department}',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],

                  // Completion proof uploaded by the in-charge
                  if (complaint.resolution?.afterImage != null) ...[
                    const Text(
                      'Work Completed — Photo Proof',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.onSurface),
                    ),
                    const SizedBox(height: 12),
                    LocalPhoto(path: complaint.resolution!.afterImage, width: double.infinity, height: 220, radius: 14),
                    const SizedBox(height: 8),
                    Text(
                      'Closed by ${complaint.resolution!.resolvedBy ?? 'in-charge'}'
                      '${complaint.resolution!.resolutionNotes != null ? ' • ${complaint.resolution!.resolutionNotes}' : ''}',
                      style: const TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant),
                    ),
                    const SizedBox(height: 24),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _banner(IconData icon, Color color, String text, {VoidCallback? onTap}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(text, style: TextStyle(fontSize: 13, color: color, fontWeight: FontWeight.w600))),
              if (onTap != null) Icon(Icons.chevron_right, color: color),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _aiInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
          Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.onSurface)),
        ],
      ),
    );
  }

  Widget _buildImage(String urlOrPath) {
    if (urlOrPath.startsWith('http')) {
      return Image.network(urlOrPath, fit: BoxFit.cover, errorBuilder: (ctx, err, stack) => _placeholder());
    } else if (urlOrPath.isNotEmpty && File(urlOrPath).existsSync()) {
      return Image.file(File(urlOrPath), fit: BoxFit.cover, errorBuilder: (ctx, err, stack) => _placeholder());
    }
    return _placeholder();
  }

  Widget _placeholder() {
    return Container(
      color: Colors.black87,
      child: const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.location_city_rounded, color: Colors.white38, size: 54),
            SizedBox(height: 8),
            Text('Geo-Tagged Photo Attached', style: TextStyle(color: Colors.white54, fontSize: 13)),
          ],
        ),
      ),
    );
  }
}
