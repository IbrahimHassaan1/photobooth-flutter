# Tasks: Cross-Platform Photo Booth

**Input**: Design documents from `/specs/001-photo-booth-dslr/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/camera-adapter-contract.md

**Tests**: INCLUDED — the spec (Principle III / AC-09) explicitly requires an
automated suite using mock adapters. Test tasks are written to fail before their
implementation.

**Organization**: grouped by user story so each story is independently
implementable and testable.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: parallelizable (different file, no dependency)
- **[Story]**: US1..US4 / FOUNDATION / POLISH

## Path Conventions

Single Flutter desktop project: Dart under `lib/`, tests under `test/`, optional
native C++ under `native/canon_bridge/`.

---

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: Project initialization

- [x] T001 Scaffold Flutter Windows desktop project (`flutter create --platforms windows`) at repo root
- [x] T002 [P] Add dependencies in pubspec.yaml: provider, camera, camera_windows, image, sqflite_common_ffi, path_provider, path, win32, ffi, open_filex
- [x] T003 [P] Configure analysis options / lint baseline

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: The vendor-neutral contract + manager + pipeline that every story needs

**⚠️ CRITICAL**: No user story work begins until this phase is complete.

- [x] T004 [FOUNDATION] Domain models in lib/domain/camera_models.dart (CameraDevice/Capabilities/CapturedPhoto/PreviewFrame/CameraEvent/CameraKind)
- [x] T005 [FOUNDATION] Error taxonomy + user-readable mapping in lib/domain/camera_errors.dart (FR-011)
- [x] T006 [FOUNDATION] State machine + legal transitions in lib/domain/camera_state.dart (BRD §11)
- [x] T007 [FOUNDATION] CameraAdapter contract in lib/domain/camera_adapter.dart
- [x] T008 [FOUNDATION] CameraManager (serialization, timeouts, bounded preview, event handling) in lib/camera/camera_manager.dart (NFR-01/02)
- [x] T009 [P] [FOUNDATION] Mock adapters with failure injection in lib/camera/adapters/mock_adapter.dart (AC-02/06/09)
- [x] T010 [P] [FOUNDATION] Diagnostics event log in lib/pipeline/diagnostics.dart (FR-015)
- [x] T011 [P] [FOUNDATION] PhotoRepository (file save + SQLite metadata + verified dims) in lib/pipeline/photo_repository.dart (FR-010, AC-05)
- [x] T012 [P] [FOUNDATION] StripRenderer (branded photo strip) in lib/pipeline/strip_renderer.dart (FR-013)
- [x] T013 [FOUNDATION] BoothController (countdown/shots/review/retake/finalize) in lib/pipeline/booth_controller.dart (FR-08/09)
- [x] T014 [P] [FOUNDATION] Settings store (adapter/countdown/shotCount/saveDir/mock) in lib/app/settings_store.dart (FR-014)

**Checkpoint**: Contract, manager, mocks, and pipeline exist and compile; story UI can be built on them.

---

## Phase 3: User Story 1 — Connect a camera and see it is ready (Priority: P1) 🎯 MVP

**Goal**: Select adapter family, enumerate devices, connect/disconnect, truthful state.

**Independent Test**: Mock adapters — enumerate→connect→Ready→disconnect→Disconnected; forced failure→Error with message (US1 spec).

### Tests for User Story 1 ⚠️ (write first, watch fail)

- [x] T015 [P] [US1] State-machine transition table tests in test/domain/camera_state_test.dart (AC-09)
- [x] T016 [P] [US1] Error-mapping tests (kind→message, normalizeCameraError) in test/domain/camera_errors_test.dart
- [x] T017 [US1] CameraManager connect/disconnect/retry + illegal-op tests in test/camera/camera_manager_test.dart (AC-02)

### Implementation for User Story 1

- [x] T018 [US1] CameraSelectScreen: Canon/Webcam tabs, device list, connect/disconnect, status chip in lib/ui/camera_select_screen.dart (FR-01/02/03)
- [x] T019 [US1] App bootstrap: providers (settings, manager, repo, controller) + MaterialApp shell in lib/main.dart (AC-01)
- [x] T020 [US1] Error banner with Retry/Dismiss wired to manager.lastError in lib/ui/widgets/error_banner.dart (FR-011)

**Checkpoint**: US1 fully functional and testable on mocks.

---

## Phase 4: User Story 2 — Run a booth session and keep the photos (Priority: P2)

**Goal**: Countdown → N captures → review/retake → finalize → saved with metadata.

**Independent Test**: Mock session (3 shots, retake #2, finalize) → 3 accepted images + strip on disk; every metadata row matches its file.

### Tests for User Story 2 ⚠️

- [x] T021 [P] [US2] PhotoRepository save + verified-dimension + metadata tests (in-memory SQLite) in test/pipeline/photo_repository_test.dart (AC-05)
- [x] T022 [P] [US2] BoothController session tests (countdown pacing injected, retake, finalize) in test/pipeline/booth_controller_test.dart (FR-08/09)

### Implementation for User Story 2

- [x] T023 [US2] BoothScreen: preview area (byte or texture), countdown overlay, capture trigger, per-shot review, retake, finalize in lib/ui/booth_screen.dart (FR-04/05/08/09)
- [x] T024 [US2] Preview area widget handling mock byte-frames vs webcam texture, honoring capability gating in lib/ui/widgets/preview_area.dart (FR-04, Principle VI)

**Checkpoint**: US1 + US2 both work independently; end-to-end booth session passes on mocks.

---

## Phase 5: User Story 4 — Recover from hardware faults mid-use (Priority: P2)

**Goal**: Unplug during preview/capture → recoverable error, cleanup, reconnect, no hang.

**Independent Test**: Mock `emitDeviceRemoved()` during capture → state Error, resources released, next connect succeeds.

### Tests for User Story 4 ⚠️

- [x] T025 [US4] Device-removed / timeout / reconnect recovery tests in test/camera/camera_recovery_test.dart (AC-06, FR-12)

### Implementation for User Story 4

- [x] T026 [US4] Wire manager deviceRemoved event → recoverable Error + reconnect affordance (already in CameraManager._listenEvents); ensure UI surfaces retry without restart in lib/ui/booth_screen.dart + error_banner.dart

**Checkpoint**: Fault path proven recoverable on mocks; hardware soak remains pending (AC-06/07).

---

## Phase 6: User Story 3 — Branded photo strip & gallery (Priority: P3)

**Goal**: Compose a strip from accepted shots; browse recent photos.

**Independent Test**: Accepted mock photos → strip is a valid decodable PNG of expected size; gallery lists recent saved photos newest-first.

### Tests for User Story 3 ⚠️

- [x] T027 [P] [US3] StripRenderer output (decodable PNG, size, letterbox) in test/pipeline/strip_renderer_test.dart (FR-013)

### Implementation for User Story 3

- [x] T028 [US3] GalleryScreen: recent photos from metadata, open-file action in lib/ui/gallery_screen.dart (US3)
- [x] T029 [US3] SettingsScreen: adapter/countdown/shotCount/save-dir/mock toggles + diagnostics tail in lib/ui/settings_screen.dart (FR-014/015)

**Checkpoint**: All four user stories independently functional on mocks.

---

## Phase 7: Real Adapters (P1/P2 hardware paths — code-complete, sign-off pending)

**Purpose**: The non-mock adapters behind the same contract.

- [x] T030 [P] [REAL] WebcamAdapter (camera_windows enumerate/preview/capture, capability-honest) in lib/camera/adapters/webcam_adapter.dart (FR-04/07, AC-03 pending hardware)
- [x] T031 [P] [REAL] CanonEosAdapter (dart:ffi to bridge, dependencyMissing graceful, live-view gated) in lib/camera/adapters/canon_adapter.dart (FR-06, AC-04 pending hardware)
- [x] T032 [P] [REAL] Native bridge C ABI header in native/canon_bridge/include/pb_canon_bridge.h
- [x] T033 [REAL] Bridge skeleton impl (LoadLibrary EDSDK at runtime; deterministic cleanup) in native/canon_bridge/src/canon_bridge.cpp
- [x] T034 [P] [REAL] Bridge build config + no-Canon-binaries policy in native/canon_bridge/CMakeLists.txt and native/canon_bridge/README.md

**Checkpoint**: Real paths compile and degrade safely; physical acceptance tracked in quickstart.

---

## Phase 8: Polish & Cross-Cutting Concerns

- [x] T035 [P] [POLISH] README.md: run instructions, architecture, Canon SDK setup pointer, deferred AC list
- [x] T036 [POLISH] `flutter analyze` clean gate across lib/ + test/
- [x] T037 [POLISH] `flutter test` green (AC-02/05/09)
- [x] T038 [POLISH] `flutter build windows` succeeds (AC-01/AC-10 Windows slice)

---

## Dependencies & Execution Order

- **Setup (P1)** → none.
- **Foundational (P2)** → depends on Setup; **BLOCKS** all stories.
- **US1 (P3)**, **US2 (P4)**, **US4 (P5)**, **US3 (P6)** → all depend on Foundational; US2/US4/US3 build on US1's connected camera; US4 shares the manager event path.
- **Real Adapters (P7)** → depend on Foundational contract only; independent of UI stories.
- **Polish (P8)** → depends on all desired stories.

### Within Each Story
Tests written first (fail) → models → services/manager wiring → UI → integrate.

### Parallel Opportunities
- T015/T016 parallel; T021/T022/T027 parallel (different test files).
- T030–T034 real-adapter/bridge tasks are independent of the UI stories.

---

## Notes

- Verify each test fails before implementing (red → green, Principle III).
- Hardware-only criteria (AC-03/04/06/07/10) stay PENDING — marked so in quickstart.md; code-complete is not hardware-verified.
- Commit after each checkpoint.
