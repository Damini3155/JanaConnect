import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:geo_tag_camera/app/theme.dart';
import 'package:geo_tag_camera/features/admin/services/dashboard_metrics.dart';
import 'package:geo_tag_camera/features/complaints/services/complaint_service.dart';

/// Analytics computed live from the stored complaint tables.
class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  int _range = 0; // 0 daily, 1 weekly, 2 monthly

  @override
  Widget build(BuildContext context) {
    final m = DashboardMetrics.from(Provider.of<ComplaintService>(context));
    final trend = [m.daily, m.weekly, m.monthly][_range];

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Analytics & Reports')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('All figures are calculated from complaints stored in the system.',
                style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
            const SizedBox(height: 12),
            _grid([
              _Metric('Citizen reports', '${m.totalReports}', Icons.inbox_rounded, AppColors.info),
              _Metric('Distinct issues', '${m.totalIssues}', Icons.layers_outlined, AppColors.primary),
              _Metric('Duplicate reports', '${m.duplicateReports}', Icons.copy_all_rounded, AppColors.warning,
                  sub: '${m.multiReportIssues} issue(s) with 2+ reports'),
              _Metric('Awaiting review', '${m.awaitingReview}', Icons.pending_actions, AppColors.statusUnderReview),
              _Metric('Pending', '${m.pending}', Icons.hourglass_empty_rounded, AppColors.statusSubmitted),
              _Metric('Assigned / in progress', '${m.active}', Icons.engineering_rounded, AppColors.statusInProgress),
              _Metric('Resolved', '${m.resolved}', Icons.task_alt_rounded, AppColors.success,
                  sub: m.totalIssues == 0 ? null : '${(m.resolutionRate * 100).toStringAsFixed(0)}% of issues'),
              _Metric('Rejected', '${m.rejected}', Icons.block, AppColors.error),
              _Metric('Avg response time', formatDuration(m.avgResponse), Icons.timer_outlined, AppColors.accent,
                  sub: 'reported → assigned'),
              _Metric('Avg resolution time', formatDuration(m.avgResolution), Icons.timelapse, AppColors.success,
                  sub: 'reported → resolved'),
            ]),
            const SizedBox(height: 20),
            _card(
              title: 'Trend',
              trailing: SegmentedButton<int>(
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 0, label: Text('Daily', style: TextStyle(fontSize: 11))),
                  ButtonSegment(value: 1, label: Text('Weekly', style: TextStyle(fontSize: 11))),
                  ButtonSegment(value: 2, label: Text('Monthly', style: TextStyle(fontSize: 11))),
                ],
                selected: {_range},
                onSelectionChanged: (s) => setState(() => _range = s.first),
              ),
              child: _TrendChart(points: trend),
            ),
            const SizedBox(height: 16),
            _card(
              title: 'By department',
              child: m.departments.isEmpty
                  ? const Text('No data yet.')
                  : Column(children: m.departments.map((d) => _DeptRow(d)).toList()),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _grid(List<_Metric> items) => LayoutBuilder(builder: (context, c) {
        final w = (c.maxWidth - 10) / 2;
        return Wrap(spacing: 10, runSpacing: 10, children: items.map((i) => SizedBox(width: w, child: i)).toList());
      });

  Widget _card({required String title, Widget? trailing, required Widget child}) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.outline),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
            ?trailing,
          ]),
          const SizedBox(height: 14),
          child,
        ]),
      );
}

class _Metric extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final String? sub;
  const _Metric(this.label, this.value, this.icon, this.color, {this.sub});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(height: 6),
          Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color)),
          Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          if (sub != null) Text(sub!, style: const TextStyle(fontSize: 10, color: AppColors.onSurfaceVariant)),
        ]),
      );
}

class _TrendChart extends StatelessWidget {
  final List<TrendPoint> points;
  const _TrendChart({required this.points});

  @override
  Widget build(BuildContext context) {
    final maxV = points.fold<int>(0, (mx, p) => math.max(mx, math.max(p.reported, p.resolved)));
    const h = 130.0;
    double bar(int v) => maxV == 0 ? 0 : h * v / maxV;

    return Column(children: [
      SizedBox(
        height: h + 34,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: points.map((p) {
            return Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                Text(p.reported == 0 && p.resolved == 0 ? '' : '${p.reported}/${p.resolved}',
                    style: const TextStyle(fontSize: 9, color: AppColors.onSurfaceVariant)),
                const SizedBox(height: 2),
                Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  _bar(bar(p.reported), AppColors.info),
                  const SizedBox(width: 2),
                  _bar(bar(p.resolved), AppColors.success),
                ]),
                const SizedBox(height: 4),
                Text(p.label, style: const TextStyle(fontSize: 10), overflow: TextOverflow.clip, maxLines: 1),
              ]),
            );
          }).toList(),
        ),
      ),
      const SizedBox(height: 8),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        _legend('Reported', AppColors.info),
        const SizedBox(width: 16),
        _legend('Resolved', AppColors.success),
      ]),
      if (maxV == 0)
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text('No activity in this period.', style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
        ),
    ]);
  }

  Widget _bar(double height, Color color) => Container(
        width: 9,
        height: math.max(height, 1),
        decoration: BoxDecoration(
          color: height == 0 ? AppColors.outline : color,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
        ),
      );

  Widget _legend(String t, Color c) => Row(children: [
        Container(width: 10, height: 10, color: c),
        const SizedBox(width: 4),
        Text(t, style: const TextStyle(fontSize: 11)),
      ]);
}

class _DeptRow extends StatelessWidget {
  final DepartmentStats d;
  const _DeptRow(this.d);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(d.department, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
            Text('${d.resolved}/${d.total} resolved', style: const TextStyle(fontSize: 12)),
          ]),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: d.resolvedRate,
              minHeight: 7,
              backgroundColor: AppColors.surfaceVariant,
              color: AppColors.success,
            ),
          ),
          const SizedBox(height: 3),
          Text('Open ${d.open} • Rejected ${d.rejected} • Avg resolution ${formatDuration(d.avgResolution)}',
              style: const TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant)),
        ]),
      );
}
