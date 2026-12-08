import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/features/complaints/models/master_complaint.dart';
import 'package:geo_tag_camera/features/complaints/services/complaint_service.dart';

class DepartmentStats {
  final String department;
  int total = 0;
  int open = 0;
  int resolved = 0;
  int rejected = 0;
  final List<Duration> _resolution = [];

  DepartmentStats(this.department);

  Duration? get avgResolution => _avg(_resolution);
  double get resolvedRate => total == 0 ? 0 : resolved / total;
}

class TrendPoint {
  final String label;
  final int reported;
  final int resolved;
  const TrendPoint(this.label, this.reported, this.resolved);
}

/// Dashboard figures computed from the stored tables — no hardcoded values.
class DashboardMetrics {
  /// Individual citizen submissions.
  final int totalReports;

  /// Distinct issues (master complaints / work requests).
  final int totalIssues;

  /// Reports linked to an issue that already had a report.
  final int duplicateReports;

  /// Issues reported by more than one citizen.
  final int multiReportIssues;
  final int awaitingReview;

  final int pending; // open, not yet assigned
  final int active; // assigned or in progress
  final int resolved;
  final int rejected;

  /// Issue opened -> first assignment.
  final Duration? avgResponse;

  /// Issue opened -> resolved.
  final Duration? avgResolution;

  final List<DepartmentStats> departments;
  final List<TrendPoint> daily;
  final List<TrendPoint> weekly;
  final List<TrendPoint> monthly;

  const DashboardMetrics._({
    required this.totalReports,
    required this.totalIssues,
    required this.duplicateReports,
    required this.multiReportIssues,
    required this.awaitingReview,
    required this.pending,
    required this.active,
    required this.resolved,
    required this.rejected,
    required this.avgResponse,
    required this.avgResolution,
    required this.departments,
    required this.daily,
    required this.weekly,
    required this.monthly,
  });

  double get resolutionRate => totalIssues == 0 ? 0 : resolved / totalIssues;

  factory DashboardMetrics.from(ComplaintService s, {DateTime? now}) {
    final today = now ?? DateTime.now();
    final masters = s.masters;
    final reports = s.complaints;

    // First assignment time per master.
    final firstAssigned = <String, DateTime>{};
    for (final a in s.assignments) {
      final prev = firstAssigned[a.masterId];
      if (prev == null || a.assignedAt.isBefore(prev)) firstAssigned[a.masterId] = a.assignedAt;
    }

    final responses = <Duration>[];
    final resolutions = <Duration>[];
    final depts = <String, DepartmentStats>{};
    var pending = 0, active = 0, resolved = 0, rejected = 0;

    for (final m in masters) {
      final d = depts.putIfAbsent(m.department, () => DepartmentStats(m.department));
      d.total++;
      final assignedAt = firstAssigned[m.masterId];
      if (assignedAt != null) responses.add(assignedAt.difference(m.createdAt));

      switch (m.status) {
        case ComplaintStatus.resolved || ComplaintStatus.closed:
          resolved++;
          d.resolved++;
          final at = _resolvedAt(m);
          if (at != null) {
            resolutions.add(at.difference(m.createdAt));
            d._resolution.add(at.difference(m.createdAt));
          }
        case ComplaintStatus.rejected:
          rejected++;
          d.rejected++;
        case ComplaintStatus.assigned || ComplaintStatus.inProgress:
          active++;
          d.open++;
        default:
          pending++;
          d.open++;
      }
    }

    // ── Trends ──
    final dayStart = DateTime(today.year, today.month, today.day);
    TrendPoint bucket(String label, DateTime from, DateTime to) => TrendPoint(
          label,
          reports.where((c) => !c.createdAt.isBefore(from) && c.createdAt.isBefore(to)).length,
          masters.where((m) {
            final at = _resolvedAt(m);
            return at != null && !at.isBefore(from) && at.isBefore(to);
          }).length,
        );

    const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const mn = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final daily = List.generate(7, (i) {
      final from = dayStart.subtract(Duration(days: 6 - i));
      return bucket(wd[from.weekday - 1], from, from.add(const Duration(days: 1)));
    });
    final weekStart = dayStart.subtract(Duration(days: dayStart.weekday - 1));
    final weekly = List.generate(8, (i) {
      final from = weekStart.subtract(Duration(days: 7 * (7 - i)));
      return bucket('${from.day}/${from.month}', from, from.add(const Duration(days: 7)));
    });
    final monthly = List.generate(6, (i) {
      final from = DateTime(today.year, today.month - (5 - i));
      return bucket(mn[from.month - 1], from, DateTime(from.year, from.month + 1));
    });

    return DashboardMetrics._(
      totalReports: reports.length,
      totalIssues: masters.length,
      duplicateReports: masters.fold(0, (sum, m) => sum + m.reportCount - 1),
      multiReportIssues: masters.where((m) => m.reportCount > 1).length,
      awaitingReview: s.pendingDuplicateReview.length + s.pendingClassificationReview.length,
      pending: pending,
      active: active,
      resolved: resolved,
      rejected: rejected,
      avgResponse: _avg(responses),
      avgResolution: _avg(resolutions),
      departments: depts.values.toList()..sort((a, b) => b.total.compareTo(a.total)),
      daily: daily,
      weekly: weekly,
      monthly: monthly,
    );
  }

  static DateTime? _resolvedAt(MasterComplaint m) =>
      (m.status == ComplaintStatus.resolved || m.status == ComplaintStatus.closed)
          ? (m.resolution?.resolvedAt ?? m.updatedAt)
          : null;
}

Duration? _avg(List<Duration> list) {
  if (list.isEmpty) return null;
  final total = list.fold<int>(0, (sum, d) => sum + d.inSeconds);
  return Duration(seconds: total ~/ list.length);
}

/// "2d 4h", "3h 10m", "12m" or "—".
String formatDuration(Duration? d) {
  if (d == null) return '—';
  if (d.inDays > 0) return '${d.inDays}d ${d.inHours % 24}h';
  if (d.inHours > 0) return '${d.inHours}h ${d.inMinutes % 60}m';
  if (d.inMinutes > 0) return '${d.inMinutes}m';
  return '<1m';
}
