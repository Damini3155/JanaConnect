import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

/// Real street map (OpenStreetMap tiles via flutter_map; no API key needed).
class StreetMap extends StatelessWidget {
  final LatLng center;
  final double zoom;
  final List<Marker> markers;
  final MapController? controller;
  final List<Widget> extraLayers;
  final bool interactive;

  const StreetMap({
    super.key,
    required this.center,
    this.zoom = 15,
    this.markers = const [],
    this.controller,
    this.extraLayers = const [],
    this.interactive = true,
  });

  /// Pimpri-Chinchwad, used when there is no data to centre on.
  static const LatLng defaultCenter = LatLng(18.6298, 73.7997);

  @override
  Widget build(BuildContext context) {
    return FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: center,
        initialZoom: zoom,
        interactionOptions: InteractionOptions(
          flags: interactive ? InteractiveFlag.all & ~InteractiveFlag.rotate : InteractiveFlag.none,
        ),
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.example.geo_tag_camera',
          maxZoom: 19,
        ),
        ...extraLayers,
        MarkerLayer(markers: markers),
        const SimpleAttributionWidget(source: Text('OpenStreetMap contributors')),
      ],
    );
  }
}

/// A round pin used for complaint markers.
class MapPin extends StatelessWidget {
  final Color color;
  final IconData icon;
  final String? badge;
  final bool selected;

  const MapPin({super.key, required this.color, this.icon = Icons.place, this.badge, this.selected = false});

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        Container(
          width: selected ? 40 : 32,
          height: selected ? 40 : 32,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: selected ? 3 : 2),
            boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 4, offset: Offset(0, 2))],
          ),
          child: Icon(icon, color: Colors.white, size: selected ? 22 : 18),
        ),
        if (badge != null)
          Positioned(
            right: -6,
            top: -6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white, width: 1.5),
              ),
              child: Text(badge!, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
            ),
          ),
      ],
    );
  }
}

/// Opens turn-by-turn directions from the device's current location
/// (Google Maps app if installed, otherwise the browser).
Future<bool> openDirections(double lat, double lng) async {
  final nav = Uri.parse('google.navigation:q=$lat,$lng&mode=d');
  final web = Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$lat,$lng&travelmode=driving');
  try {
    if (await launchUrl(nav, mode: LaunchMode.externalApplication)) return true;
  } catch (_) {}
  try {
    return await launchUrl(web, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}
