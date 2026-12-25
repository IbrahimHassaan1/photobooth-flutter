/// Structured diagnostic event log (FR-15, NFR-08).
///
/// Records timestamps and outcomes for discovery, connect, preview, capture,
/// save, disconnect. Deliberately stores no image bytes and no guest personal
/// data (NFR-05).
library;

import 'dart:convert';

class DiagnosticsLog {
  DiagnosticsLog({DateTime Function()? clock, void Function(String line)? sink})
      : _clock = clock ?? DateTime.now,
        _sink = sink ?? _defaultSink;

  final DateTime Function() _clock;
  final void Function(String line) _sink;
  final List<_DiagEntry> _recent = [];
  static const _capacity = 500;

  static void _defaultSink(String line) {
    // dart:developer log keeps this visible in DevTools without stdout deps.
    // ignore: avoid_print
    print(line);
  }

  void log(String event, Map<String, Object?> details) {
    final entry = _DiagEntry(_clock(), event, details);
    _recent.add(entry);
    if (_recent.length > _capacity) _recent.removeAt(0);
    _sink(jsonEncode({
      'ts': entry.time.toIso8601String(),
      'event': event,
      ...details,
    }));
  }

  void logError(String event, String subject, Object error) {
    log(event, {'subject': subject, 'error': error.toString()});
  }

  /// Bounded in-memory tail for the diagnostics view in settings.
  List<String> recentLines() => _recent
      .map((e) =>
          '${e.time.toIso8601String()}  ${e.event}  ${jsonEncode(e.details)}')
      .toList(growable: false);
}

class _DiagEntry {
  _DiagEntry(this.time, this.event, this.details);
  final DateTime time;
  final String event;
  final Map<String, Object?> details;
}
