# Photo Booth — Canon EOS 60D + USB Webcam

A cross-platform **desktop** photo booth built with Flutter + Dart and a native
C++ camera bridge. It drives three camera paths — a **Canon EOS 60D** over the
Canon EDSDK (USB), a **Canon EOS 60D via Magic Lantern over the network**
(SD-card ML build + Lua remote module), and generic **USB webcams** — behind one
shared `CameraAdapter` contract, with an explicit camera state machine, a
countdown / multi-shot / review-and-retake workflow, local photo saving with
SQLite metadata, branded photo strips, operator settings, and structured
diagnostics.

> **Deployed camera is an EOS 60D**, not the EOS 80D named in the BRD. The
> requirements PDF (`Photo_Booth_BRD_Canon_EOS_80D.pdf`) keeps its original
> wording; code and docs here target the 60D you actually own. One consequence
> matters a lot: **the 60D has no built-in WiFi**, so the cable-free path needs
> an Eye-Fi card or an attached access point — see
> [`docs/MAGIC_LANTERN_SETUP.md`](docs/MAGIC_LANTERN_SETUP.md).

This repository implements the full Business Requirements Document
(`Photo_Booth_BRD_Canon_EOS_80D.pdf`) using the **GitHub Spec Kit**
(spec-driven) workflow. Canonical requirements, plan, data model, contracts and
tasks live under [`specs/001-photo-booth-dslr/`](specs/001-photo-booth-dslr/)
and the project principles under
[`.specify/memory/constitution.md`](.specify/memory/constitution.md).

> **Windows is the first production OS** (BRD §17). macOS/Linux are scaffolded
> but are **not** yet hardware-verified — see the acceptance notes below.

---

## Features (mapped to the BRD)

- **Three camera families, one contract** — Canon EOS (EDSDK via FFI bridge),
  **Magic Lantern network** (Lua remote module on the SD card; needs Eye-Fi or
  an access point on the 60D, see
  [`docs/MAGIC_LANTERN_SETUP.md`](docs/MAGIC_LANTERN_SETUP.md)), USB
  webcam (`camera`/`camera_windows`), plus headless **mock** adapters for
  development and CI (FR-01/02/03).
- **Truthful state machine** — `Disconnected → Connecting → Ready → Previewing →
  Capturing → Processing` with validated transitions; the UI only ever reflects
  real adapter results (§11, NFR-02).
- **Bounded, non-blocking operation** — one serialized in-flight camera op,
  per-operation timeouts, and a latest-wins preview stream (NFR-01, FR-12).
- **Booth workflow** — configurable countdown, multi-shot pass, per-shot
  review/retake, then finalize (FR-08/09/10).
- **Local persistence** — images written to a configurable folder; verified
  dimensions/format/timestamps stored in SQLite (FR-10, AC-05, NFR-05).
- **Branded photo strip** — vertical multi-cell PNG composed headlessly with
  `package:image` (FR-13).
- **Recoverable errors** — every failure is classified and shown as clear
  operator text with a Retry path; no crashes or hangs (FR-11/12, AC-02/06).
- **Diagnostics** — JSON-lines event log (no image bytes, no guest PII) with an
  in-app tail viewer (FR-15, NFR-05/08).

---

## Requirements

- Flutter 3.44+ (Dart 3.12+) with Windows desktop enabled
- Visual Studio Build Tools 2022 with *Desktop development with C++*
- Windows 10/11

```powershell
flutter config --enable-windows-desktop
```

## Run

```powershell
flutter pub get
flutter run -d windows
```

On first launch, open **Settings → Use mock devices** to explore the whole
workflow without any physical camera (BRD §6 permits mocks for UI/workflow).

## Verify (CI gate — constitution Principle III)

```powershell
flutter analyze   # must report "No issues found!"
flutter test      # state machine, errors, manager, recovery, repo, session, strip
flutter build windows
```

---

## Project layout

```
lib/
  domain/          # pure contract + state machine + error taxonomy (no Flutter)
    camera_models.dart, camera_adapter.dart, camera_state.dart, camera_errors.dart
  camera/
    camera_manager.dart           # state machine enforcement, timeouts, serialization
    adapters/                      # mock (tests), webcam (camera pkg), canon (dart:ffi)
    adapter_factory.dart
  pipeline/        # capture → save → strip session orchestration + storage
    booth_controller.dart, photo_repository.dart, strip_renderer.dart, diagnostics.dart
  app/             # settings store
  ui/              # screens + widgets (Material 3) + AppState coordinator
  main.dart        # boot order + providers + navigation shell
native/canon_bridge/   # C-ABI DLL that loads EDSDK at runtime (see its README)
specs/001-photo-booth-dslr/   # Spec Kit artifacts (spec/plan/research/data-model/contracts/tasks)
.specify/memory/constitution.md
docs/CANON_SETUP.md            # end-user guide for enabling the Canon path
```

## Architecture in one paragraph

The **`CameraAdapter`** contract isolates every vendor detail. **`CameraManager`**
owns exactly one `CameraPhase` and only advances it when an adapter reports real
success; it serializes operations, applies timeouts, and coalesces preview
frames. **`BoothController`** wires the manager to the **`PhotoRepository`**
(SQLite + files) and **`StripRenderer`** to implement the guest-facing session.
UI screens bind through `provider` and never assume a state the hardware hasn't
confirmed. The Canon path reaches the EDSDK only through a **runtime-loaded
native bridge** so the SDK binaries are never bundled or redistributed.

---

## Hardware & acceptance status

Automated tests prove the state machine, error handling, session workflow,
storage verification and strip rendering against **mock** adapters. The
following require a **physical device** and are **PENDING HARDWARE SIGN-OFF**
(BRD §6):

| AC | Scope | Status |
|----|-------|--------|
| AC-02 | Safe-fail / recoverable errors (mocks) | ✅ covered by tests |
| AC-05 | Verified saved dimensions + metadata (mocks) | ✅ covered by tests |
| AC-09 | Automated suite green, headless | ✅ `flutter test` |
| AC-03 | Real USB webcam discover/preview/capture | ⏳ PENDING HARDWARE |
| AC-04 | Canon EOS 60D detect/session/capture/transfer | ⏳ PENDING HARDWARE + SDK |
| AC-04b | 60D via Magic Lantern network (Eye-Fi / AP required) | ⏳ PENDING HARDWARE (simulated-module tests ✅) |
| AC-06 | Unplug mid-capture → recoverable, no hang | ⏳ PENDING HARDWARE |
| AC-07 | Repeated connect/disconnect → no leaked handles | ⏳ PENDING HARDWARE |
| AC-10 | Per-OS build/test before "supported" | ⏳ Windows builds; macOS/Linux unverified |

## Enabling the Canon paths

The Canon EDSDK is **not** redistributable and is intentionally absent from this
repo. Build the native bridge and install the SDK as described in
**[`docs/CANON_SETUP.md`](docs/CANON_SETUP.md)** and
**[`native/canon_bridge/README.md`](native/canon_bridge/README.md)**. Without
the bridge, selecting Canon shows a clear "SDK not installed" message instead of
crashing.

For the **cable-free option**, install Magic Lantern
([`reticulatedpines/magiclantern_simplified`](https://github.com/reticulatedpines/magiclantern_simplified))
on the camera's SD card and follow
**[`docs/MAGIC_LANTERN_SETUP.md`](docs/MAGIC_LANTERN_SETUP.md)** — the app talks
to the camera's Lua network module over TCP. Because the 60D has no WiFi
hardware, that TCP link must ride an Eye-Fi card or a small access point; the
USB/EDSDK path is the reliable one. `install_ml_60d.ps1` in the repo root copies
Magic Lantern onto a mounted SD card and verifies the copy.

## License / notice

Canon EDSDK binaries must be obtained from Canon under their own license terms.
This project does not include or redistribute them.
