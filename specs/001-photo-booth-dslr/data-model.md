# Phase 1 Data Model: Photo Booth

**Feature**: `001-photo-booth-dslr` | **Date**: 2026-10-27

## In-Memory Domain Models (lib/domain)

| Model | Fields | Notes |
|-------|--------|-------|
| `CameraDevice` | `id: String`, `name: String`, `kind: CameraKind`, `capabilities` | `id` opaque to app (EDSDK handle / webcam name). |
| `CameraCapabilities` | `supportsPreview: bool`, `supportsCapture: bool`, `supportsFullResStills: bool` | Gates UI claims (Principle VI). |
| `CameraKind` | enum `canonEos`, `webcam` | FR-01 tab selection. |
| `CapturedPhoto` | `bytes: Uint8List`, `format: String`, `capturedAt`, `width`, `height`, `source` | Normalized capture result. Width/height advisory; repository re-verifies. |
| `PreviewFrame` | `jpegBytes: Uint8List`, `timestamp` | Bounded preview tick (NFR-01). |
| `CameraEvent` | `kind: CameraEventKind`, `detail?` | `deviceRemoved`, `sessionClosed`, `busy`, `sdkError` (FR-12). |
| `CameraFailureKind` | enum `noDevice`,`connectionFailed`,`deviceRemoved`,`captureFailed`,`timeout`,`illegalState`,`dependencyMissing`,`storageFailed`,`unknown` | Maps to `userMessage` (FR-11). |
| `SessionShot` | `number`, `photo`, `stored`, `accepted` | One shot in a booth session (FR-09). |
| `BoothConfig` | `countdownSeconds`, `shotCount`, `enablePhotoStrip` | From settings (FR-14). |

## Camera State Machine (BRD §11, Principle II)

States: `disconnected, connecting, ready, previewing, capturing, processing, error`

Legal transitions (`lib/domain/camera_state.dart` → `kLegalTransitions`):

```text
disconnected ──connect──▶ connecting
connecting ──ok──▶ ready
connecting ──cancel──▶ disconnected
connecting ──fail──▶ error
ready ──startPreview──▶ previewing
ready ──capture(no preview)──▶ capturing
ready ──disconnect──▶ disconnected
ready ──fail──▶ error
previewing ──capture──▶ capturing
previewing ──stopPreview──▶ ready
previewing ──unplug/disconnect──▶ disconnected
previewing ──fail──▶ error
capturing ──result──▶ processing
capturing ──abort──▶ ready
capturing ──unplug──▶ disconnected
capturing ──fail──▶ error
processing ──saved──▶ ready
processing ──fail──▶ error
error ──retry──▶ connecting
error ──reset──▶ disconnected
```

Any transition not listed is rejected with `CameraFailureKind.illegalState`.

## SQLite Schema (photobooth.db)

### Table `sessions`

| Column | Type | Notes |
|--------|------|-------|
| `id` | INTEGER PK AUTOINCREMENT | session id |
| `created_at` | TEXT | ISO-8601 |
| `device_name` | TEXT | human label of connected device |
| `shot_count` | INTEGER | configured shots for the session |
| `status` | TEXT | `active` / `completed` |

### Table `photos`

| Column | Type | Notes |
|--------|------|-------|
| `id` | INTEGER PK AUTOINCREMENT | |
| `file_path` | TEXT NOT NULL | absolute path in the configurable photos dir |
| `width` | INTEGER NOT NULL | **verified** from decoded bytes (AC-05) |
| `height` | INTEGER NOT NULL | **verified** from decoded bytes |
| `format` | INTEGER | declared container (`jpeg`/`png`), picks extension |
| `size_bytes` | INTEGER NOT NULL | |
| `source` | TEXT NOT NULL | `mock-webcam`/`camera_windows`/`EDSDK`/`strip` |
| `session_id` | INTEGER NULL | FK → `sessions.id` |
| `captured_at` | TEXT NOT NULL | ISO-8601 |
| `saved_at` | TEXT NOT NULL | ISO-8601 |

**Integrity rules**:
- `width`/`height` come from `image.decodeImage(bytes)` at save time, not from
  the adapter's claim, so AC-05 ("dimensions recorded correctly") holds even for
  a misreporting adapter (strip passes width/height 0 and is corrected here).
- Photos are files on disk; the DB is the index. Removing the DB does not
  orphan image files, and the operator can delete images directly (local-by-default).

## Validation Rules

- `countdownSeconds` clamped 1..30; `shotCount` clamped 1..8 (settings store).
- `capture()` requires a connected device and phase ∈ {ready, previewing}
  (FR-05, Principle II); otherwise `illegalState`.
- `startPreview()` requires `capabilities.supportsPreview`; otherwise the manager
  rejects and the UI hides preview rather than faking it (FR-04, Principle VI).
- Save failure raises `storageFailed`; the image is reported unsaved, never
  silently dropped (Edge case in spec).
