/// Camera selection screen (FR-01/02/03, AC-01/02).
///
/// Two tabs choose the adapter family; the list shows discovered devices with
/// name + capability hints; a status chip reflects the real state machine, and
/// connect/disconnect act on the tapped device.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app/settings_store.dart';
import '../domain/camera_models.dart';
import '../domain/camera_state.dart';
import 'app_state.dart';
import 'widgets/error_banner.dart';
import 'widgets/status_chip.dart';

class CameraSelectScreen extends StatelessWidget {
  const CameraSelectScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return Column(
      children: [
        ErrorBanner(
          error: app.lastError,
          onRetry: app.retry,
          onDismiss: () => app.retry(),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: SegmentedButton<CameraKind>(
                  segments: const [
                    ButtonSegment(
                      value: CameraKind.webcam,
                      label: Text('USB Webcam'),
                      icon: Icon(Icons.usb),
                    ),
                    ButtonSegment(
                      value: CameraKind.canonEos,
                      label: Text('Canon EOS'),
                      icon: Icon(Icons.photo_camera),
                    ),
                    ButtonSegment(
                      value: CameraKind.magicLantern,
                      label: Text('ML WiFi'),
                      icon: Icon(Icons.wifi),
                    ),
                  ],
                  selected: {app.kind},
                  onSelectionChanged: (s) => app.selectKind(s.first),
                ),
              ),
            ],
          ),
        ),
        if (app.kind == CameraKind.magicLantern &&
            !context.read<AppSettings>().useMockDevices)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Network target: ${context.read<AppSettings>().mlHost}:'
              '${context.read<AppSettings>().mlPort} — set it in Settings.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Connection', style: Theme.of(context).textTheme.titleMedium),
              StatusChip(phase: app.phase),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: app.busy
              ? const Center(child: CircularProgressIndicator())
              : app.devices.isEmpty
                  ? _EmptyDevices(kind: app.kind)
                  : ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: app.devices.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final device = app.devices[index];
                        final isConnected = app.selected?.id == device.id;
                        return _DeviceTile(
                          device: device,
                          connected: isConnected,
                          busy: app.busy,
                          phase: app.phase,
                          onConnect: () => app.connect(device),
                          onDisconnect: app.disconnect,
                        );
                      },
                    ),
        ),
      ],
    );
  }
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({
    required this.device,
    required this.connected,
    required this.busy,
    required this.phase,
    required this.onConnect,
    required this.onDisconnect,
  });

  final CameraDevice device;
  final bool connected;
  final bool busy;
  final CameraPhase phase;
  final VoidCallback onConnect;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    final canConnect = !connected &&
        !busy &&
        (phase == CameraPhase.disconnected ||
            phase == CameraPhase.ready ||
            phase == CameraPhase.error);
    return Card(
      child: ListTile(
        leading: Icon(switch (device.kind) {
          CameraKind.canonEos => Icons.photo_camera,
          CameraKind.magicLantern => Icons.wifi,
          CameraKind.webcam => Icons.web,
        }),
        title: Text(device.name),
        subtitle: Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            _CapChip(label: 'Capture', on: device.capabilities.supportsCapture),
            _CapChip(label: 'Preview', on: device.capabilities.supportsPreview),
            _CapChip(
                label: 'Full-res', on: device.capabilities.supportsFullResStills),
          ],
        ),
        trailing: connected
            ? FilledButton.tonal(
                onPressed: busy ? null : onDisconnect,
                child: const Text('Disconnect'),
              )
            : OutlinedButton(
                onPressed: canConnect ? onConnect : null,
                child: const Text('Connect'),
              ),
      ),
    );
  }
}

class _CapChip extends StatelessWidget {
  const _CapChip({required this.label, required this.on});

  final String label;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: on ? scheme.primaryContainer : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        on ? label : '$label ✕',
        style: TextStyle(
          fontSize: 11,
          color: on ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _EmptyDevices extends StatelessWidget {
  const _EmptyDevices({required this.kind});

  final CameraKind kind;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.usb_off_outlined, size: 48),
          const SizedBox(height: 12),
          Text('No ${kind.label} devices found'),
          const SizedBox(height: 4),
          Text(
            kind == CameraKind.magicLantern
                ? 'The 60D has no WiFi hardware, so nothing can answer this '
                    'socket unless an Eye-Fi card or access point is set up and '
                    'a Lua remote module is running on the camera. Check the '
                    'address in Settings, or enable mock devices to try the '
                    'workflow (see docs/MAGIC_LANTERN_SETUP.md).'
                : 'Connect hardware, or enable mock devices in Settings.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
