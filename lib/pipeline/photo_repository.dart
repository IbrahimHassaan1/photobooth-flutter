/// Photo persistence + metadata (BRD §7 "Storage and photo pipeline").
///
/// Images go to a configurable local folder (NFR-05, local by default);
/// metadata (verified dimensions, format, timestamps, path) goes to SQLite.
/// FR-10, AC-05.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../domain/camera_models.dart';

class StoredPhoto {
  const StoredPhoto({
    required this.id,
    required this.filePath,
    required this.width,
    required this.height,
    required this.format,
    required this.sizeBytes,
    required this.capturedAt,
    required this.source,
    this.sessionId,
  });

  final int id;
  final String filePath;
  final int width;
  final int height;
  final String format;
  final int sizeBytes;
  final DateTime capturedAt;
  final String source;
  final int? sessionId;
}

class PhotoRepository {
  PhotoRepository({required this.photosDir, required this.db});

  /// Folder where accepted images are written (FR-10, configurable).
  final String photosDir;
  final Database db;

  static const _ddl = '''
    CREATE TABLE IF NOT EXISTS photos (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      file_path TEXT NOT NULL,
      width INTEGER NOT NULL,
      height INTEGER NOT NULL,
      format TEXT NOT NULL,
      size_bytes INTEGER NOT NULL,
      source TEXT NOT NULL,
      session_id INTEGER,
      captured_at TEXT NOT NULL,
      saved_at TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS sessions (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      created_at TEXT NOT NULL,
      device_name TEXT,
      shot_count INTEGER,
      status TEXT
    );
  ''';

  /// Open (or create) a repository backed by a SQLite file next to the photos.
  static Future<PhotoRepository> open(String photosDir) async {
    final dir = Directory(photosDir);
    if (!await dir.exists()) await dir.create(recursive: true);
    final db = await _factory().openDatabase(
      p.join(photosDir, 'photobooth.db'),
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, v) async => db.execute(_ddl.split(';').where((s) => s.trim().isNotEmpty).join(';')),
      ),
    );
    return PhotoRepository(photosDir: photosDir, db: db);
  }

  /// Desktop/test FFI factory, initialized without mutating sqflite's global
  /// default (avoids cross-library side effects and warning noise in tests).
  static DatabaseFactory _factory() {
    sqfliteFfiInit();
    return databaseFactoryFfi;
  }

  /// Create an in-memory repository for tests (AC-09).
  static Future<PhotoRepository> inMemory() async {
    final db = await _factory().openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, v) async => db.execute(_ddl.split(';').where((s) => s.trim().isNotEmpty).join(';')),
      ),
    );
    return PhotoRepository(photosDir: Directory.systemTemp.path, db: db);
  }

  /// Start a session row; returns its id for FK tagging of photos.
  Future<int> startSession(String deviceName, int shotCount) async {
    final id = await db.insert('sessions', {
      'created_at': DateTime.now().toIso8601String(),
      'device_name': deviceName,
      'shot_count': shotCount,
      'status': 'active',
    });
    return id;
  }

  Future<void> completeSession(int sessionId, {String status = 'completed'}) =>
      db.update('sessions', {'status': status},
          where: 'id = ?', whereArgs: [sessionId]);

  /// Write the JPEG/PNG to disk and record verified metadata.
  ///
  /// Dimensions are re-derived from the encoded bytes (not trusted from the
  /// adapter) so AC-05 "dimensions recorded correctly" holds even if an
  /// adapter misreports. Throws [FileSystemException] which the manager maps
  /// to storageFailed.
  Future<StoredPhoto> savePhoto(CapturedPhoto photo, {int? sessionId}) async {
    final verified = _verify(photo.bytes, photo.format);
    final dir = Directory(photosDir);
    if (!await dir.exists()) await dir.create(recursive: true);

    final stamp = photo.capturedAt
        .toIso8601String()
        .replaceAll(':', '-')
        .replaceAll('.', '-');
    final fileName = 'photo_${stamp}_${photo.source}.${verified.format}';
    final file = File(p.join(photosDir, fileName));
    await file.writeAsBytes(photo.bytes, flush: true);

    final id = await db.insert('photos', {
      'file_path': file.path,
      'width': verified.width,
      'height': verified.height,
      'format': verified.format,
      'size_bytes': photo.bytes.length,
      'source': photo.source,
      'session_id': sessionId,
      'captured_at': photo.capturedAt.toIso8601String(),
      'saved_at': DateTime.now().toIso8601String(),
    });

    return StoredPhoto(
      id: id,
      filePath: file.path,
      width: verified.width,
      height: verified.height,
      format: verified.format,
      sizeBytes: photo.bytes.length,
      capturedAt: photo.capturedAt,
      source: photo.source,
      sessionId: sessionId,
    );
  }

  Future<List<StoredPhoto>> recentPhotos({int limit = 100}) async {
    final rows = await db.query('photos',
        orderBy: 'captured_at DESC', limit: limit);
    return rows.map(_fromRow).toList(growable: false);
  }

  Future<StoredPhoto?> photoById(int id) async {
    final rows = await db.query('photos', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return _fromRow(rows.first);
  }

  Future<void> close() => db.close();

  _Dimensions _verify(Uint8List bytes, String declaredFormat) {
    // Dimensions are re-derived from the encoded bytes so AC-05 holds even if
    // an adapter misreports them. The container/format label is the declared
    // capture format (jpeg/png), which also picks the file extension.
    final fmt = (declaredFormat.isEmpty ? 'jpeg' : declaredFormat).toLowerCase();
    final decoded = img.decodeImage(bytes);
    if (decoded != null) {
      return _Dimensions(decoded.width, decoded.height, fmt);
    }
    return _Dimensions(0, 0, fmt);
  }

  StoredPhoto _fromRow(Map<String, Object?> row) => StoredPhoto(
        id: row['id'] as int,
        filePath: row['file_path'] as String,
        width: row['width'] as int,
        height: row['height'] as int,
        format: row['format'] as String,
        sizeBytes: row['size_bytes'] as int,
        capturedAt: DateTime.parse(row['captured_at'] as String),
        source: row['source'] as String,
        sessionId: row['session_id'] as int?,
      );
}

class _Dimensions {
  const _Dimensions(this.width, this.height, this.format);
  final int width;
  final int height;
  final String format;
}
