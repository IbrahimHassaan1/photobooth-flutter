/// Operator settings screen (FR-14) + diagnostics tail (FR-15/NFR-08).
///
/// Changing adapter family / mock toggle rebuilds the active adapter via
/// AppState; countdown / shot count / strip flow into the BoothController.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app/settings_store.dart';
import '../domain/camera_models.dart';
import '../pipeline/booth_controller.dart';
import '../pipeline/diagnostics.dart';
import 'app_state.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettings>();
    final app = context.read<AppState>();
    final booth = context.read<BoothController>();
    final diag = context.read<DiagnosticsLog>();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Camera', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        SegmentedButton<CameraKind>(
          segments: const [
            ButtonSegment(value: CameraKind.webcam, label: Text('USB Webcam')),
            ButtonSegment(value: CameraKind.canonEos, label: Text('Canon EOS')),
            ButtonSegment(
                value: CameraKind.magicLantern, label: Text('ML WiFi')),
          ],
          selected: {settings.adapterKind},
          onSelectionChanged: (s) async {
            await settings.setAdapterKind(s.first);
            await app.reloadAdapterFromSettings();
          },
        ),
        if (settings.adapterKind == CameraKind.magicLantern) ...[
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Camera address (host:port)'),
            subtitle: Text('${settings.mlHost}:${settings.mlPort}'),
            trailing: IconButton(
              icon: const Icon(Icons.edit),
              onPressed: () => _editMlTarget(context, app, settings),
            ),
          ),
          Text(
            'Magic Lantern WiFi: the camera runs an ML build '
            '(reticulatedpines/magiclantern_simplified) with a network Lua '
            'remote module streaming to this address. The EOS 60D has NO '
            'built-in WiFi — this path needs an Eye-Fi card or an attached '
            'access point, and is unverified on 60D hardware. See '
            'docs/MAGIC_LANTERN_SETUP.md.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        SwitchListTile(
          title: const Text('Use mock devices'),
          subtitle:
              const Text('Simulate cameras for workflow development & demos'),
          value: settings.useMockDevices,
          onChanged: (v) async {
            await settings.setUseMockDevices(v);
            await app.reloadAdapterFromSettings();
          },
        ),
        const Divider(height: 32),
        Text('Booth', style: Theme.of(context).textTheme.titleMedium),
        _SliderSetting(
          label: 'Countdown',
          value: settings.countdownSeconds.toDouble(),
          min: 1,
          max: 15,
          divisions: 14,
          format: (v) => '${v.round()}s',
          onChanged: (v) async {
            await settings.setCountdownSeconds(v.round());
            booth.config = settings.boothConfig;
          },
        ),
        _SliderSetting(
          label: 'Shots per session',
          value: settings.shotCount.toDouble(),
          min: 1,
          max: 8,
          divisions: 7,
          format: (v) => '${v.round()}',
          onChanged: (v) async {
            await settings.setShotCount(v.round());
            booth.config = settings.boothConfig;
          },
        ),
        SwitchListTile(
          title: const Text('Compose branded photo strip'),
          value: settings.enablePhotoStrip,
          onChanged: (v) async {
            await settings.setEnablePhotoStrip(v);
            booth.config = settings.boothConfig;
          },
        ),
        const Divider(height: 32),
        Text('Storage', style: Theme.of(context).textTheme.titleMedium),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Photo save folder'),
          subtitle: Text(settings.photosDir),
          trailing: IconButton(
            icon: const Icon(Icons.folder_open),
            onPressed: () => _editPhotosDir(context, settings),
          ),
        ),
        const Divider(height: 32),
        Text('Diagnostics', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        _DiagnosticsTail(log: diag),
      ],
    );
  }

  Future<void> _editMlTarget(
      BuildContext context, AppState app, AppSettings settings) async {
    final hostController = TextEditingController(text: settings.mlHost);
    final portController =
        TextEditingController(text: settings.mlPort.toString());
    final result = await showDialog<(String, int)>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Magic Lantern camera address'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: hostController,
              decoration: const InputDecoration(labelText: 'Host / IP'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: portController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'TCP port'),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(
                ctx, (hostController.text.trim(), int.tryParse(portController.text.trim()) ?? settings.mlPort)),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result != null && result.$1.isNotEmpty) {
      await settings.setMlHost(result.$1);
      await settings.setMlPort(result.$2.clamp(1, 65535));
      await app.reloadAdapterFromSettings();
    }
  }

  Future<void> _editPhotosDir(
      BuildContext context, AppSettings settings) async {
    final controller = TextEditingController(text: settings.photosDir);
    final dir = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Photo save folder'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: 'Absolute path'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Set (restart applies)'),
          ),
        ],
      ),
    );
    if (dir != null && dir.trim().isNotEmpty) {
      await settings.setPhotosDir(dir.trim());
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Save folder updated for future saves; '
                  'the metadata database location needs an app restart.')),
        );
      }
    }
  }
}

class _SliderSetting extends StatelessWidget {
  const _SliderSetting({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.format,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String Function(double) format;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [Text(label), Text(format(value))],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _DiagnosticsTail extends StatelessWidget {
  const _DiagnosticsTail({required this.log});

  final DiagnosticsLog log;

  @override
  Widget build(BuildContext context) {
    final lines = log.recentLines();
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(maxHeight: 220),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: SingleChildScrollView(
        child: SelectableText(
          lines.isEmpty ? 'No events yet.' : lines.reversed.join('\n'),
          style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
        ),
      ),
    );
  }
}
