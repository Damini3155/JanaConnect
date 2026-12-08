import 'dart:io';
import 'package:flutter/material.dart';
import 'package:geo_tag_camera/app/theme.dart';

/// Shows a photo stored on the device (or an http URL), with a placeholder
/// when it is missing. Tapping opens it full screen.
class LocalPhoto extends StatelessWidget {
  final String? path;
  final double? width;
  final double? height;
  final BoxFit fit;
  final double radius;
  final bool zoomable;

  const LocalPhoto({
    super.key,
    required this.path,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.radius = 12,
    this.zoomable = true,
  });

  bool get _exists {
    final p = path;
    if (p == null || p.isEmpty) return false;
    return p.startsWith('http') || File(p).existsSync();
  }

  Widget _image(BoxFit fit) {
    final p = path!;
    return p.startsWith('http')
        ? Image.network(p, fit: fit, errorBuilder: (_, _, _) => _placeholder())
        : Image.file(File(p), fit: fit, errorBuilder: (_, _, _) => _placeholder());
  }

  Widget _placeholder() => Container(
        color: AppColors.surfaceVariant,
        alignment: Alignment.center,
        child: const Icon(Icons.image_not_supported_outlined, color: AppColors.onSurfaceMuted),
      );

  @override
  Widget build(BuildContext context) {
    final child = SizedBox(
      width: width,
      height: height,
      child: _exists ? _image(fit) : _placeholder(),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: zoomable && _exists
          ? GestureDetector(
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => Scaffold(
                  backgroundColor: Colors.black,
                  appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
                  body: Center(child: InteractiveViewer(child: _image(BoxFit.contain))),
                ),
              )),
              child: child,
            )
          : child,
    );
  }
}
