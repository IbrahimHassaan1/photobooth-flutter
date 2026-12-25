# Quickstart & Validation: Photo Booth

**Feature**: `001-photo-booth-dslr`

## Prerequisites

- Flutter 3.44+ stable with desktop enabled (`flutter config --enable-windows-desktop`)
- Visual Studio Build Tools 2022 with the "Desktop development with C++" workload
- Windows 10/11 (first production OS per BRD §17)

## Install & Run

```powershell
cd c:\Users\ibrah\Downloads\Photobooth
flutter pub get
flutter run -d windows
```

## Run the automated proof (no hardware needed)

```powershell
flutter analyze          # must be clean (constitution workflow gate)
flutter test             # state machine, error mapping, session, pipeline (AC-02/AC-05/AC-09)
```

Expected: all tests green. These exercise the full workflow against **mock**
adapters, which is exactly what BRD §6 permits for UI/workflow development.

## Try the app manually (mock mode)

1. Launch → the **Cameras** screen shows two tabs (Canon EOS / USB Webcam).
2. Open **Settings** → enable **Use mock devices**.
3. Back on Cameras → enumerate lists "Mock …"; connect → status turns **Ready**.
4. Open the **Booth** → Start session → countdown → captures N shots → review →
   retake a shot → finalize → a photo strip is composed.
5. **Gallery** lists the saved photos; the save folder is shown in Settings.
6. Force a failure in Settings (mock capture fails) → an error banner with
   **Retry** appears and the app does not hang (AC-06 style, on mocks).

## Hardware acceptance (deferred sign-off — BRD §6, AC-03/04/06/07/10)

These CANNOT be signed off by mocks and require a physical device. Mark each
"PENDING HARDWARE" until actually run:

- **AC-03 Webcam**: connect a real USB webcam → discover, preview frames,
  capture, save a valid file.
- **AC-04 Canon EOS 80D**: install the Canon SDK, build `native/canon_bridge`
  (see `native/canon_bridge/README.md`), drop `CanonBridge.dll` beside the app →
  detect camera, open/close session, remote-capture, transfer, save.
- **AC-06 Unplug mid-capture/preview** → recoverable error, no UI hang.
- **AC-07** Repeated connect/disconnect → no leaked handles, no restart needed.
- **AC-10** Build & test Windows, macOS, Linux targets independently before any
  is called "supported".

## Success-metric capture (BRD §16)

After hardware is available, measure per path: successful-capture rate, median
capture→saved time, connect/disconnect cycles without restart, unreleased
sessions during soak, and operator time for a standard session. Do **not** set
numeric targets before these baselines (BRD §16).
