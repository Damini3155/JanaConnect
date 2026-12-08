import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:geo_tag_camera/app/routes.dart';
import 'package:geo_tag_camera/app/theme.dart';
import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/core/constants/staff_directory.dart';
import 'package:geo_tag_camera/core/widgets/local_photo.dart';
import 'package:geo_tag_camera/core/widgets/street_map.dart';
import 'package:geo_tag_camera/features/auth/services/auth_service.dart';
import 'package:geo_tag_camera/features/complaints/models/master_complaint.dart';
import 'package:geo_tag_camera/features/complaints/services/complaint_service.dart';

/// Real street map of work requests at their GPS locations.
/// Markers are coloured by category or status; tap one for details.
/// Field in-charges see only their own assigned work.
class ComplaintMapScreen extends StatefulWidget {
  const ComplaintMapScreen({super.key});

  @override
  State<ComplaintMapScreen> createState() => _ComplaintMapScreenState();
}

class _ComplaintMapScreenState extends State<ComplaintMapScreen> {
  final _map = MapController();
  MasterComplaint? _selected;
  bool _colorByStatus = false;
  String? _status;
  String? _category;
  String? _department;
  bool _openOnly = false;

  @override
  Widget build(BuildContext context) {
    final service = Provider.of<ComplaintService>(context);
    final user = Provider.of<AuthService>(context).currentUser;
    final isWorker = user?.isWorker ?? false;

    final source = isWorker ? service.getWorkerMasters(user!.uid) : service.masters;
    final shown = source.where((m) {
      if (m.location.latitude == 0 && m.location.longitude == 0) return false;
      if (_openOnly && !m.isOpen) return false;
      if (_status != null && m.status != _status) return false;
      if (_category != null && m.category != _category) return false;
      if (_department != null && m.department != _department) return false;
      return true;
    }).toList();

    final center = shown.isEmpty
        ? StreetMap.defaultCenter
        : LatLng(
            shown.map((m) => m.location.latitude).reduce((a, b) => a + b) / shown.length,
            shown.map((m) => m.location.longitude).reduce((a, b) => a + b) / shown.length,
          );

    return Scaffold(
      appBar: AppBar(
        title: Text(isWorker ? 'My Tasks Map' : 'Complaint Map'),
        actions: [
          IconButton(
            tooltip: 'Filters',
            icon: Badge(
              isLabelVisible: _status != null || _category != null || _department != null || _openOnly,
              child: const Icon(Icons.filter_list_rounded),
            ),
            onPressed: () => _showFilters(context, isWorker),
          ),
        ],
      ),
      body: Stack(
        children: [
          StreetMap(
            controller: _map,
            center: center,
            zoom: shown.length <= 1 ? 15 : 13,
            markers: shown.map((m) {
              final color = _colorByStatus ? AppTheme.getStatusColor(m.status) : AppTheme.getCategoryColor(m.category);
              final sel = _selected?.masterId == m.masterId;
              return Marker(
                point: LatLng(m.location.latitude, m.location.longitude),
                width: 48,
                height: 48,
                child: GestureDetector(
                  onTap: () => setState(() => _selected = m),
                  child: MapPin(
                    color: color,
                    selected: sel,
                    icon: _categoryIcon(m.category),
                    badge: m.reportCount > 1 ? '${m.reportCount}' : null,
                  ),
                ),
              );
            }).toList(),
          ),

          // Count + colour mode
          Positioned(
            top: 10,
            left: 10,
            right: 10,
            child: Row(children: [
              _glass(Text('${shown.length} issue${shown.length == 1 ? '' : 's'} on map',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12))),
              const Spacer(),
              _glass(SegmentedButton<bool>(
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Category', style: TextStyle(fontSize: 11))),
                  ButtonSegment(value: true, label: Text('Status', style: TextStyle(fontSize: 11))),
                ],
                selected: {_colorByStatus},
                onSelectionChanged: (s) => setState(() => _colorByStatus = s.first),
              )),
            ]),
          ),

          if (shown.isNotEmpty)
            Positioned(
              right: 12,
              bottom: _selected == null ? 20 : 200,
              child: FloatingActionButton.small(
                heroTag: 'fit',
                tooltip: 'Show all',
                onPressed: () => _fitAll(shown),
                child: const Icon(Icons.zoom_out_map),
              ),
            ),

          if (_selected != null) Positioned(left: 12, right: 12, bottom: 16, child: _detailsCard(context, service)),
        ],
      ),
    );
  }

  void _fitAll(List<MasterComplaint> list) {
    if (list.length == 1) {
      _map.move(LatLng(list.first.location.latitude, list.first.location.longitude), 16);
      return;
    }
    _map.fitCamera(CameraFit.bounds(
      bounds: LatLngBounds.fromPoints(
          list.map((m) => LatLng(m.location.latitude, m.location.longitude)).toList()),
      padding: const EdgeInsets.all(60),
    ));
  }

  Widget _detailsCard(BuildContext context, ComplaintService service) {
    final m = service.masterById(_selected!.masterId) ?? _selected!;
    final photo = service.complaintById(m.primaryComplaintId)?.images.geoTaggedUrl;
    return Card(
      elevation: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            LocalPhoto(path: photo, width: 70, height: 70),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(m.title,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                Text('${ComplaintCategory.emoji(m.category)} ${ComplaintCategory.displayName(m.category)} • ${m.masterId}',
                    style: const TextStyle(fontSize: 12)),
                Text(
                  '${ComplaintStatus.displayName(m.status)} • ${m.reportCount} report(s)'
                  '${m.assignment?.workerName != null ? ' • ${m.assignment!.workerName}' : ''}',
                  style: TextStyle(fontSize: 12, color: AppTheme.getStatusColor(m.status), fontWeight: FontWeight.w700),
                ),
                Text(m.location.address,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant)),
              ]),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.close),
              onPressed: () => setState(() => _selected = null),
            ),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => openDirections(m.location.latitude, m.location.longitude),
                icon: const Icon(Icons.directions, size: 18),
                label: const Text('Directions'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ElevatedButton(
                onPressed: () => Navigator.pushNamed(context, AppRoutes.masterDetail, arguments: m.masterId),
                child: const Text('Open details'),
              ),
            ),
          ]),
        ]),
      ),
    );
  }

  void _showFilters(BuildContext context, bool isWorker) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          void update(VoidCallback f) {
            setState(f);
            setSheet(() {});
          }

          Widget chips<T>(String title, List<T> values, T? current, String Function(T) label, void Function(T?) set) {
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 4, children: [
                ChoiceChip(label: const Text('All'), selected: current == null, onSelected: (_) => update(() => set(null))),
                ...values.map((v) => ChoiceChip(
                    label: Text(label(v)), selected: current == v, onSelected: (_) => update(() => set(v)))),
              ]),
              const SizedBox(height: 14),
            ]);
          }

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Open issues only'),
                  value: _openOnly,
                  onChanged: (v) => update(() => _openOnly = v),
                ),
                chips<String>(
                  'Status',
                  const [
                    ComplaintStatus.submitted,
                    ComplaintStatus.assigned,
                    ComplaintStatus.inProgress,
                    ComplaintStatus.resolved,
                    ComplaintStatus.rejected,
                  ],
                  _status,
                  ComplaintStatus.displayName,
                  (v) => _status = v,
                ),
                chips<String>('Category', ComplaintCategory.all, _category,
                    (c) => '${ComplaintCategory.emoji(c)} ${ComplaintCategory.displayName(c)}', (v) => _category = v),
                if (!isWorker)
                  chips<String>('Department', StaffDirectory.departments, _department,
                      (d) => d.replaceAll(' Department', ''), (v) => _department = v),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done')),
                ),
              ]),
            ),
          );
        },
      ),
    );
  }

  Widget _glass(Widget child) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(12),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
        ),
        child: child,
      );

  static IconData _categoryIcon(String c) => switch (c) {
        ComplaintCategory.roadDamage => Icons.add_road,
        ComplaintCategory.garbageWaste => Icons.delete_outline,
        ComplaintCategory.illegalDumping => Icons.delete_sweep_outlined,
        ComplaintCategory.streetlight => Icons.lightbulb_outline,
        ComplaintCategory.waterLeakage => Icons.water_drop_outlined,
        ComplaintCategory.drainageProblem => Icons.waves,
        ComplaintCategory.publicProperty => Icons.account_balance_outlined,
        ComplaintCategory.treeEnvironment => Icons.park_outlined,
        ComplaintCategory.animalRelated => Icons.pets,
        _ => Icons.report_outlined,
      };
}
