/// Preview surface (FR-04, NFR-01, Principle VI).
///
/// Three truthful states:
///  - Device does not advertise preview → a "preview unavailable" placeholder
///    (never a frozen/fake frame).
///  - Texture-backed webcam → native [CameraPreview].
///  - Byte-frame adapters (mocks) → the bounded latest frame from the manager.
library;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../../camera/adapters/webcam_adapter.dart';
import '../../camera/camera_manager.dart';
import '../../domain/camera_models.dart';

class PreviewArea extends StatelessWidget {
  const PreviewArea({super.key, required this.manager});

  final CameraManager manager;

  @override
  Widget build(BuildContext context) {
    final device = manager.device;
    if (device == null || !device.capabilities.supportsPreview) {
      return const _PreviewPlaceholder(
        icon: Icons.no_photography_outlined,
        label: 'Live preview not available for this device',
      );
    }

    final adapter = manager.adapter;
    // Webcam delivers a platform texture; nothing to pump into the byte stream.
    if (adapter is WebcamAdapter && adapter.controller != null) {
      final controller = adapter.controller!;
      if (!controller.value.isInitialized) {
        return const _PreviewPlaceholder(
          icon: Icons.hourglass_top_outlined,
          label: 'Starting preview…',
        );
      }
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: CameraPreview(controller),
      );
    }

    // Byte-frame path (mocks and any encoded-preview backend): bounded stream.
    return StreamBuilder<PreviewFrame>(
      stream: manager.preview,
      builder: (context, snapshot) {
        final frame = snapshot.data;
        if (frame == null) {
          return const _PreviewPlaceholder(
            icon: Icons.videocam_outlined,
            label: 'Waiting for preview frames…',
          );
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.memory(
            frame.jpegBytes,
            fit: BoxFit.cover,
            gaplessPlayback: true, // avoid flicker between bounded frames
          ),
        );
      },
    );
  }
}

class _PreviewPlaceholder extends StatelessWidget {
  const _PreviewPlaceholder({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 40, color: scheme.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(label, style: TextStyle(color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}
