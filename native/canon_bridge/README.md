# Canon Bridge (native/canon_bridge)

A small, stable C-ABI DLL that isolates the Canon **EDSDK** from the Flutter
app. The Dart side (`lib/camera/adapters/canon_adapter.dart`) binds exactly the
seven functions declared in [`include/pb_canon_bridge.h`](include/pb_canon_bridge.h).

**This is a P2 skeleton.** It compiles and degrades safely today, but the
capture/enumerate bodies are `TODO(AC-04)` and must be completed and validated
against a **physical EOS 60D + a Canon-supported SDK** before Canon is called
"supported" (BRD §6, §12.1, AC-04).

> **Target body:** the deployed camera is an **EOS 60D** (firmware 1.1.1, Magic
> Lantern installed on the card). The BRD was written against an 80D, so its text
> still says 80D; EDSDK supports the 60D, so nothing here changes except the name
> you verify against.

## Why a separate DLL?

- Canon's public SDK terms do **not** allow redistributing EDSDK binaries/headers
  in this repository (BRD §12.1, Risk "SDK redistribution limits"). We therefore
  never `#include EDSDK.h` or link `EDSDK.lib`.
- `canon_bridge.cpp` binds `EDSDK.dll` **at runtime** with `LoadLibrary` +
  `GetProcAddress`. If EDSDK.dll is absent, every entry point returns
  `PB_ERR_SDK_MISSING` and the app shows a friendly "Canon support not installed"
  message instead of crashing — the webcam path keeps working (AC-02).
- EDSDK's opaque `EdsRef` handles and single-threaded message pump are owned
  entirely inside the bridge (deterministic cleanup, NFR-03).

## Build (Windows, requires Visual Studio Build Tools + CMake)

```powershell
cd native\canon_bridge
cmake -S . -B build -A x64
cmake --build build --config Release
# Produces build\Release\CanonBridge.dll
```

No Canon files are needed to build the bridge itself.

## Enable real Canon capture (hardware spike, AC-04)

1. Obtain the official Canon SDK (EDSDK / Camera API Package) from Canon's
   developer resources and confirm the release lists the **EOS 60D**. Review the
   license before distributing anything.
2. Place `EDSDK.dll` (and any required Canon runtime DLLs) on the app's DLL
   search path (e.g. beside the built Flutter executable).
3. Implement the `TODO(AC-04)` bodies in `src/canon_bridge.cpp`:
   - `pb_enumerate`: `EdsGetCameraList` → child count → product name property.
   - `pb_connect`: resolve the device to an `EdsCameraRef` → `EdsOpenSession`.
   - `pb_capture_jpeg`: `EdsSendCommand(kEdsCommandTakePicture)` → wait for the
     `DirItemRequestTransfer` event → `EdsCreateImageRef` → `EdsSaveImageToFile`
     → read bytes → release all `EdsRef`s. Pump the SDK message loop while
     waiting so the thread cannot deadlock.
4. Rebuild `CanonBridge.dll` and drop it beside the Flutter executable. The Dart
   `CanonEosAdapter` will now find it and expose the Canon tab for real use.

## Verification for this spike

Follow AC-04: detect the 60D, open/close a session, trigger capture, transfer an
image, and save a valid file; then soak repeated connect/disconnect for handle
leaks (AC-07). Record the outcomes in the feature's acceptance log.

## Status

| Item | State |
|------|-------|
| C ABI header | ✅ defined |
| Bridge compiles without Canon files | ✅ by design (runtime LoadLibrary) |
| `dependencyMissing` graceful fallback in Dart | ✅ wired |
| Live view on 60D | ⛔ gated off until hardware-verified (§12.1) |
| enumerate / connect / capture bodies | ⚠️ TODO(AC-04) — needs physical 60D + SDK |
| 60D over WiFi (no cable) | ⛔ impossible — the 60D has no radio; see `docs/MAGIC_LANTERN_SETUP.md` |
