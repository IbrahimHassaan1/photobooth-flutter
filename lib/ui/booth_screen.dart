/// Booth screen (US2/US3 workflow, FR-04/05/08/09/13, BRD §10).
///
/// Drives [BoothController]: idle → capture pass (countdown + N shots) →
/// review/retake → finalize (photo strip). Preview reflects the real device;
/// the countdown overlay uses the controller's bounded value.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../pipeline/booth_controller.dart';
import '../domain/camera_state.dart';
import 'app_state.dart';
import 'widgets/error_banner.dart';
import 'widgets/preview_area.dart';
import 'widgets/status_chip.dart';

class BoothScreen extends StatelessWidget {
  const BoothScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final booth = context.watch<BoothController>();

    if (app.phase == CameraPhase.disconnected || app.selected == null) {
      return const _NeedCamera();
    }

    return Column(
      children: [
        ErrorBanner(
          error: booth.error ?? app.lastError,
          onRetry: () {
            booth.resetSession();
            app.retry();
          },
          onDismiss: booth.resetSession,
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: switch (booth.stage) {
              ShotStage.reviewing || ShotStage.done =>
                _ReviewGrid(booth: booth),
              _ => _LiveView(app: app, booth: booth),
            },
          ),
        ),
        _Controls(app: app, booth: booth),
      ],
    );
  }
}

class _LiveView extends StatelessWidget {
  const _LiveView({required this.app, required this.booth});

  final AppState app;
  final BoothController booth;

  @override
  Widget build(BuildContext context) {
    final counting = booth.stage == ShotStage.countdown;
    return Stack(
      fit: StackFit.expand,
      children: [
        PreviewArea(manager: app.manager),
        if (counting)
          Container(
            color: Colors.black54,
            alignment: Alignment.center,
            child: Text(
              '${booth.countdownRemaining}',
              style: const TextStyle(
                fontSize: 140,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ),
        if (booth.stage == ShotStage.capturing)
          const Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.only(bottom: 24),
              child: Text('Capturing…',
                  style: TextStyle(color: Colors.white, fontSize: 20)),
            ),
          ),
      ],
    );
  }
}

class _ReviewGrid extends StatelessWidget {
  const _ReviewGrid({required this.booth});

  final BoothController booth;

  @override
  Widget build(BuildContext context) {
    final shots = booth.shots;
    if (shots.isEmpty) {
      return const Center(child: Text('No shots yet.'));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          booth.stage == ShotStage.done
              ? 'Session complete ✔'
              : 'Review your shots — tap one to retake it',
          style: Theme.of(context).textTheme.titleMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 12),
        Expanded(
          child: GridView.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 220, childAspectRatio: 1.2),
            itemCount: shots.length,
            itemBuilder: (context, index) {
              final shot = shots[index];
              return Padding(
                padding: const EdgeInsets.all(6),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: booth.stage == ShotStage.reviewing
                      ? () => _confirmRetake(context, booth, shot.number)
                      : null,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.memory(shot.photo.bytes, fit: BoxFit.cover),
                        Positioned(
                          top: 4,
                          left: 4,
                          child: Chip(
                            label: Text('#${shot.number}',
                                style: const TextStyle(color: Colors.white)),
                            backgroundColor: Colors.black54,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (booth.strip != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Photo strip saved: ${booth.strip!.filePath}',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall),
          ),
      ],
    );
  }

  Future<void> _confirmRetake(
      BuildContext context, BoothController booth, int number) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Retake shot #$number?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Retake')),
        ],
      ),
    );
    if (yes == true) await booth.retakeShot(number);
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.app, required this.booth});

  final AppState app;
  final BoothController booth;

  @override
  Widget build(BuildContext context) {
    final stage = booth.stage;
    final busy = stage == ShotStage.countdown ||
        stage == ShotStage.capturing ||
        stage == ShotStage.composing;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            StatusChip(phase: app.phase),
            Row(
              children: [
                if (stage == ShotStage.reviewing) ...[
                  OutlinedButton(
                    onPressed: booth.resetSession,
                    child: const Text('Discard'),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.icon(
                    onPressed: busy ? null : booth.finalize,
                    icon: const Icon(Icons.auto_awesome),
                    label: const Text('Finalize'),
                  ),
                ] else ...[
                  FilledButton.icon(
                    onPressed: booth.canStartSession && !busy
                        ? booth.runCapturePass
                        : null,
                    icon: const Icon(Icons.photo_camera),
                    label: Text(
                        stage == ShotStage.done ? 'New session' : 'Start session'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _NeedCamera extends StatelessWidget {
  const _NeedCamera();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.link_off, size: 48),
          const SizedBox(height: 12),
          const Text('Connect a camera first'),
          const SizedBox(height: 4),
          Text('Use the Cameras tab to select and connect a device.',
              style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}
