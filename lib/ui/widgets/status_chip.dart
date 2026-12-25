/// Maps a [CameraPhase] to a truthful status chip (BRD §11). Color + label
/// reflect the real state machine, never an optimistic assumption.
library;

import 'package:flutter/material.dart';

import '../../domain/camera_state.dart';

class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.phase});

  final CameraPhase phase;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (color, fg, label) = switch (phase) {
      CameraPhase.disconnected => (
          scheme.surfaceContainerHighest,
          scheme.onSurfaceVariant,
          'Disconnected'
        ),
      CameraPhase.connecting => (
          scheme.tertiaryContainer,
          scheme.onTertiaryContainer,
          'Connecting…'
        ),
      CameraPhase.ready => (
          scheme.primaryContainer,
          scheme.onPrimaryContainer,
          'Ready'
        ),
      CameraPhase.previewing => (
          scheme.primaryContainer,
          scheme.onPrimaryContainer,
          'Previewing'
        ),
      CameraPhase.capturing => (
          scheme.secondaryContainer,
          scheme.onSecondaryContainer,
          'Capturing…'
        ),
      CameraPhase.processing => (
          scheme.secondaryContainer,
          scheme.onSecondaryContainer,
          'Processing…'
        ),
      CameraPhase.error => (
          scheme.errorContainer,
          scheme.onErrorContainer,
          'Error'
        ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Text(label, style: TextStyle(color: fg)),
        ],
      ),
    );
  }
}
