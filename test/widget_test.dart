// Widget smoke test: StatusChip truthfully reflects the state machine (§11).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_booth/domain/camera_state.dart';
import 'package:photo_booth/ui/widgets/status_chip.dart';

void main() {
  Future<void> pump(WidgetTester tester, CameraPhase phase) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: StatusChip(phase: phase)),
    ));
  }

  testWidgets('ready shows Ready', (tester) async {
    await pump(tester, CameraPhase.ready);
    expect(find.text('Ready'), findsOneWidget);
  });

  testWidgets('error shows Error', (tester) async {
    await pump(tester, CameraPhase.error);
    expect(find.text('Error'), findsOneWidget);
  });

  testWidgets('disconnected shows Disconnected', (tester) async {
    await pump(tester, CameraPhase.disconnected);
    expect(find.text('Disconnected'), findsOneWidget);
  });

  testWidgets('capturing shows a busy label', (tester) async {
    await pump(tester, CameraPhase.capturing);
    expect(find.text('Capturing…'), findsOneWidget);
  });
}
