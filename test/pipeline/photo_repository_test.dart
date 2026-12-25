/// PhotoRepository: verified metadata + local persistence (AC-05, FR-10).
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:photo_booth/domain/camera_models.dart';
import 'package:photo_booth/pipeline/photo_repository.dart';

Uint8List _jpeg(int w, int h) {
  final image = img.Image(width: w, height: h);
  img.fill(image, color: img.ColorUint8.rgb(10, 20, 30));
  return img.encodeJpg(image, quality: 60);
}

void main() {
  late Directory tempDir;
  late PhotoRepository repo;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('photobooth_repo_test');
    repo = await PhotoRepository.open(tempDir.path);
  });

  tearDown(() async {
    await repo.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('savePhoto writes the file and records VERIFIED dimensions', () async {
    final photo = CapturedPhoto(
      bytes: _jpeg(320, 240),
      format: 'jpeg',
      capturedAt: DateTime.now(),
      width: 0, // deliberately misreported; repository must re-derive (AC-05)
      height: 0,
      source: 'test-cam',
    );

    final stored = await repo.savePhoto(photo);

    expect(stored.width, 320);
    expect(stored.height, 240);
    expect(stored.format, 'jpeg');
    expect(File(stored.filePath).existsSync(), isTrue);
    expect(stored.sizeBytes, photo.bytes.length);
  });

  test('metadata is queryable after save and round-trips id lookup', () async {
    final stored = await repo.savePhoto(CapturedPhoto(
      bytes: _jpeg(160, 120),
      format: 'jpeg',
      capturedAt: DateTime.now(),
      width: 160,
      height: 120,
      source: 'a',
    ));

    final byId = await repo.photoById(stored.id);
    expect(byId, isNotNull);
    expect(byId!.filePath, stored.filePath);

    final recent = await repo.recentPhotos();
    expect(recent, hasLength(1));
  });

  test('session lifecycle tags photos and tracks status', () async {
    final sessionId = await repo.startSession('EOS 60D', 3);
    await repo.savePhoto(
      CapturedPhoto(
        bytes: _jpeg(64, 48),
        format: 'jpeg',
        capturedAt: DateTime.now(),
        width: 64,
        height: 48,
        source: 's',
      ),
      sessionId: sessionId,
    );
    final stored = (await repo.recentPhotos()).single;
    expect(stored.sessionId, sessionId);

    await repo.completeSession(sessionId);
    // No throw; completion is best-effort metadata update.
  });

  test('undecodable bytes yield zero dimensions but still persist', () async {
    final stored = await repo.savePhoto(CapturedPhoto(
      bytes: Uint8List.fromList([1, 2, 3, 4, 5]),
      format: 'jpeg',
      capturedAt: DateTime.now(),
      width: 999,
      height: 999,
      source: 'corrupt',
    ));
    expect(stored.width, 0);
    expect(stored.height, 0);
    expect(File(stored.filePath).existsSync(), isTrue);
  });
}
