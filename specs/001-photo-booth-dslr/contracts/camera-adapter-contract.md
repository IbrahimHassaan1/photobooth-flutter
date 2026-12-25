# Contract: CameraAdapter (shared camera interface)

**Feature**: `001-photo-booth-dslr` | BRD §7 "Shared camera contract" / §12

This is the single seam between hardware and the rest of the app. It is the
guarantee that lets Canon and webcam adapters be swapped without touching the
UI or pipeline (Principle I).

## Dart interface (lib/domain/camera_adapter.dart)

```dart
abstract class CameraAdapter {
  CameraKind get kind;                       // canonEos | webcam
  String get adapterName;                     // diagnostics label
  bool get supportsPreviewWidget;             // texture-backed preview (webcam)

  Future<List<CameraDevice>> enumerate();     // FR-02
  Future<void> connect(String deviceId);      // FR-03
  Future<void> disconnect();                  // FR-03, releases native handles
  Future<void> startPreview();                // FR-04
  Future<void> stopPreview();                 // FR-04
  Stream<PreviewFrame> get previewStream;     // bounded, latest-wins (NFR-01)
  Future<CapturedPhoto> capture();            // FR-05/06/07
  Stream<CameraEvent> get events;             // FR-12 (deviceRemoved, …)
  Future<void> dispose();                     // NFR-03 shutdown
}
```

### Contract rules (all adapters MUST)

1. **Classified errors only.** Failures are thrown as
   `CameraOperationException(kind, detail, retryable)`; unknown errors are
   wrapped by `CameraManager.normalizeCameraError`. (FR-11)
2. **No optimistic success.** `connect`/`capture` complete only on a real device
   result; the manager drives state from the return value, never from intent. (§11)
3. **Deterministic cleanup.** `disconnect`/`dispose` release sessions, handles,
   callbacks, and buffers on success, failure, cancellation, and shutdown paths,
   and are safe to call when already disconnected. (NFR-03, AC-07)
4. **Bounded preview.** `previewStream` may drop stale frames; it MUST NOT
   accumulate unbounded buffers. (NFR-01, AC-08)
5. **Capability honesty.** `enumerate` reports `CameraCapabilities` reflecting
   what was verified; absent/failed hardware yields `noDevice`, not a crash. (§12)
6. **Non-blocking.** Long SDK/native work happens off the UI isolate (async
   boundary); the Dart future completes when the result is ready. (NFR-01)

### Per-adapter obligations

- **Mock** (`mock_adapter.dart`): emits real decodable JPEG bytes; supports
  failure injection (`connectFails`, `captureFails`, `enumerateFails`) and a
  `emitDeviceRemoved()` hook to drive AC-02/AC-06/AC-09 without hardware.
- **Webcam** (`webcam_adapter.dart` → `camera_windows`): texture preview via
  `supportsPreviewWidget`; `takePicture()` → JPEG; permission/no-device errors
  mapped to `connectionFailed`/`noDevice`. `supportsFullResStills=false` until
  hardware-verified (AC-03 pending).
- **Canon** (`canon_adapter.dart` → EDSDK bridge): capture-only until live view
  is verified; `startPreview` throws non-retryable `illegalState`; missing bridge
  yields `dependencyMissing` with the setup doc pointer (AC-04 pending).

## Native C ABI (native/canon_bridge/include/pb_canon_bridge.h)

A stable, minimal C surface so the Canon SDK's callback/threading model never
leaks past the bridge. All functions return `0` on success or a negative error
code retrievable via `pb_last_error`.

```c
// Lifecycle — owns EdsInitializeSDK / EdsTerminateSDK.
int32_t pb_boot_init(void);
int32_t pb_boot_shutdown(void);

// Enumeration: writes a compact JSON array into outJson (<= bufLen bytes).
//   [{"id":"<handle>","name":"Canon EOS 80D"}]
int32_t pb_enumerate(char* outJson, int32_t bufLen);

// Session lifecycle for a single camera.
int32_t pb_connect(const char* deviceId);
int32_t pb_disconnect(void);

// Remote capture: triggers the shot, downloads the JPEG into outBuffer,
// writes the byte length to *outLen. Blocking-safe (pumps SDK messages).
int32_t pb_capture_jpeg(uint8_t* outBuffer, int32_t bufLen, int32_t* outLen);

// Last error text for diagnostics.
const char* pb_last_error(void);
```

**Bridge rules**:
- `EDSDK.dll` is located at runtime via `LoadLibrary` from a Canon-provided
  install; the bridge never hard-links Canon import libraries, so the repo ships
  no redistributable Canon binaries (§12.1).
- `EdsRef` handle lifetime and the SDK's single-threaded message pump are owned
  entirely inside the bridge; Dart sees only the calls above (Principle I, IV).
- If any symbol/`LoadLibrary` fails, `CanonEosAdapter` marks the bridge
  unavailable and every call throws `dependencyMissing` — the app keeps running
  the webcam path (AC-02 safe-fail).

## Verification hooks

- `CameraManager` serialization + timeouts are the enforcement layer that turns
  adapter misbehavior into recoverable states (tested in AC-09 suite).
- The `image`-based dimension re-check in `PhotoRepository` validates the
  "recorded metadata matches the file" clause independent of any adapter (AC-05).
