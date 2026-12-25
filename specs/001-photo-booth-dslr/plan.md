# Implementation Plan: Cross-Platform Photo Booth

**Branch**: `001-photo-booth-dslr` | **Date**: 2026-10-27 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `/specs/001-photo-booth-dslr/spec.md`

## Summary

A Flutter desktop photo booth that drives two interchangeable camera paths —
Canon EOS 80D (via Canon EDSDK behind a native C-ABI bridge) and USB webcams
(via the federated `camera` plugin) — through one shared `CameraAdapter`
contract. A `CameraManager` owns an explicit state machine, serializes
operations, enforces timeouts, and normalizes errors. A photo pipeline saves
accepted images to a local folder with SQLite metadata and composes branded
photo strips. The workflow (select → connect → preview → countdown → capture →
review/retake → finalize → gallery) is UI-driven and proven end-to-end with mock
adapters; physical-hardware acceptance is deferred per the BRD.

## Technical Context

**Language/Version**: Dart 3.12 / Flutter 3.44 (Windows desktop first); C++17 for the optional Canon native bridge

**Primary Dependencies**: `provider` (state), `camera` + `camera_windows` (webcam), `image` (strip + dimension verification), `sqflite_common_ffi` (metadata), `path_provider`, `path`, `win32` (device enumeration), `ffi` (Canon bridge bindings)

**Storage**: Local filesystem for images (configurable folder) + SQLite (`photobooth.db`) for photo/session metadata

**Testing**: `flutter_test` unit + widget tests against mock adapters; in-memory SQLite for pipeline tests; no wall-clock sleeps (injectable countdown pacing)

**Target Platform**: Windows 10/11 desktop (x64). macOS/Linux are later separate validated builds.

**Project Type**: desktop-app (single Flutter package + native bridge subproject)

**Performance Goals**: UI stays responsive during all camera ops; preview delivery bounded to latest-1 frame; capture-to-saved on the same order as the underlying device (no artificial lag)

**Constraints**: no Canon binaries in-repo; local-by-default privacy; adapter isolation (no vendor types above the adapter boundary); recoverable errors, no process restart for normal reconnect

**Scale/Scope**: 2 adapter families + mocks, 1 state machine, 1 metadata schema (2 tables), ~6 UI screens, 1 native C-ABI bridge skeleton

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

| Principle | Status | How the plan honors it |
|-----------|--------|------------------------|
| I. Adapter-Isolated Hardware | PASS | `CameraAdapter` contract in `lib/domain`; vendor code confined to `lib/camera/adapters/*` and `native/canon_bridge`. UI/pipeline use only domain models. |
| II. State Truth Over UI Optimism | PASS | `CameraManager` transitions only on adapter results; invalid ops rejected via `kLegalTransitions` + `_guard` serialization. |
| III. Test-First for Domain Logic | PASS | `tasks.md` schedules failing tests for state machine, error mapping, session, and pipeline before wiring; runs on mocks. |
| IV. Bounded Resources & Recoverability | PASS | Latest-wins preview coalescing in `_offerFrame`; timeouts on every adapter call; teardown on all paths; device-removed event → recoverable Error. |
| V. Local-By-Default Privacy | PASS | No network path in scope; diagnostics log no image bytes/PII; export deferred. |
| VI. Capability-Gated Claims | PASS | `CameraCapabilities` gates preview/full-res; Canon live view left disabled until hardware-verified. |

**Gate result**: PASS — no violations, so Complexity Tracking is empty.

## Project Structure

### Documentation (this feature)

```text
specs/001-photo-booth-dslr/
├── plan.md              # this file
├── research.md          # Phase 0: SDK/plugin decisions, risks
├── data-model.md        # Phase 1: entities + SQLite schema + state machine
├── quickstart.md        # Phase 1: run/validate + hardware sign-off steps
├── contracts/
│   └── camera-adapter-contract.md   # the shared adapter interface + C ABI
└── tasks.md             # Phase 2 (/speckit-tasks output)
```

### Source Code (repository root)

```text
lib/
├── main.dart                      # app bootstrap + providers + MaterialApp
├── app/
│   └── settings_store.dart        # FR-14 operator settings (JSON in %APPDATA%)
├── domain/                        # vendor-neutral contract layer (Principle I)
│   ├── camera_models.dart         # CameraDevice/Capabilities/CapturedPhoto/PreviewFrame/Event
│   ├── camera_adapter.dart        # CameraAdapter contract
│   ├── camera_state.dart          # CameraPhase + legal transitions (§11)
│   └── camera_errors.dart         # CameraFailureKind + user-readable mapping (FR-11)
├── camera/
│   ├── camera_manager.dart        # state machine driver, serialization, timeouts, bounded preview
│   └── adapters/
│       ├── mock_adapter.dart      # mock webcam + mock Canon (AC-02/09), failure injection
│       ├── webcam_adapter.dart    # real: camera/camera_windows (P1)
│       └── canon_adapter.dart     # real: EDSDK via dart:ffi bridge (P2), graceful if absent
├── pipeline/
│   ├── photo_repository.dart      # file save + SQLite metadata (FR-10, AC-05)
│   ├── booth_controller.dart      # session: countdown/shots/review/retake/finalize (FR-08/09/13)
│   ├── strip_renderer.dart        # branded photo strip (FR-13)
│   └── diagnostics.dart           # structured event log (FR-15, NFR-08)
└── ui/
    ├── camera_select_screen.dart  # FR-01/02/03 tabs + device list + connect
    ├── booth_screen.dart          # FR-04/05/08/09 preview + countdown + capture + review
    ├── gallery_screen.dart        # FR-13/US-3 recent photos
    └── settings_screen.dart       # FR-14 + diagnostics tail (FR-15)

native/canon_bridge/               # optional P2 C++ subproject (NOT built into the app)
├── include/pb_canon_bridge.h      # stable C ABI
├── src/canon_bridge.cpp           # EDSDK LoadLibrary-at-runtime skeleton
├── CMakeLists.txt
└── README.md                      # how to build against Canon-supplied EDSDK
```

**Structure Decision**: Single Flutter package with a strict `domain → camera/adapters → pipeline → ui`
dependency direction. The only place vendor symbols may appear is `lib/camera/adapters/*`
(Dart) and `native/canon_bridge/*` (C++). The native bridge is a separate, optional
CMake subproject so the Flutter build never requires Canon binaries.

## Complexity Tracking

> No constitution violations — table intentionally empty.

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|-------------------------------------|
| (none) | | |
