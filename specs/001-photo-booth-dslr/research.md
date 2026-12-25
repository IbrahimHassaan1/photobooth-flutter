# Phase 0 Research: Camera Backends & Key Decisions

**Feature**: `001-photo-booth-dslr` | **Date**: 2026-10-27

## R1. Canon EOS 80D path — EDSDK vs CCAPI vs Webcam Utility

**Decision**: Use Canon **EDSDK** reached through a small native C-ABI bridge
(`native/canon_bridge`), bound in Dart with `dart:ffi`.

**Rationale**:
- BRD §12.1 explicitly says USB tethered EDSDK control is the target and warns
  *not* to assume the Canon EOS Webcam Utility provides EDSDK still-capture
  capability.
- EDSDK requires initializing the SDK on a message-pump thread, opening a
  session, sending a remote-capture command, and pulling the image over a
  `Download` callback — this is native, callback-heavy work that belongs behind
  a C ABI, not inline in Dart (Principle I, BRD §7 "Native C++ bridge").
- Canon SDK headers/binaries are **not redistributable** in a public repo
  (BRD §12.1, Risk "SDK redistribution limits"). The bridge therefore loads
  `EDSDK.dll` at runtime via `LoadLibrary` from a Canon-supplied install the
  operator provides; the repo ships only the bridge source + documented build
  steps, never Canon binaries.

**Alternatives rejected**:
- *Canon EOS Webcam Utility*: exposes the camera as a UVC webcam only; no remote
  trigger / full-res download / session control. Would collapse the DSLR's value.
- *CCAPI (Camera Control API)*: network/PTP-over-IP oriented and feature-dependent;
  heavier to validate than the USB EDSDK path the BRD names first. Kept as a
  future adapter candidate.
- *Direct `dart:ffi` against EDSDK.dll* (no bridge): EDSDK uses opaque
  `EdsRef` handles, C callbacks, and `EdsInitializeSDK`/`Term` global lifecycle
  with threading rules; a thin C bridge owns that lifetime deterministically
  (Principle IV) and keeps the Dart side trivial.

**Capability gating**: The 80D is enumerated as capture-capable. **Live view is
left disabled** (`startPreview` throws an illegal-state, non-retryable error)
until verified on physical hardware, exactly as BRD §12.1 requires ("tested
rather than inferred").

## R2. USB webcam path — `camera` plugin vs OpenCV vs win32 Media Foundation

**Decision**: Use the federated Flutter **`camera`** package (resolves to
`camera_windows` on Windows) for enumeration/preview/capture; keep `win32` as an
available helper for friendly device names.

**Rationale**:
- `camera_windows` is the maintained, first-party desktop webcam backend; it
  gives `availableCameras()`, a texture-based `CameraController` for live
  preview (FR-04), and `takePicture()` (FR-07) with the least custom native code.
- OpenCV would add a large native dependency and still need per-OS backend
  validation (BRD §12.2) for no gain over the sanctioned plugin for the MVP.

**Honesty constraint (BRD §12.2)**: The adapter reports
`supportsFullResStills: false` and does **not** promise full-resolution stills;
actual resolution/behavior is device- and driver-dependent and must be validated
on hardware (AC-03 pending sign-off).

## R3. Preview transport — texture vs byte frames

**Decision**: The `CameraAdapter` contract exposes a bounded
`Stream<PreviewFrame>` of encoded JPEG bytes (mocks + any byte-capable backend),
AND an `supportsPreviewWidget` flag so texture-based backends (`camera_windows`)
can render a native preview widget instead.

**Rationale**: NFR-01 requires bounded buffers and a non-blocking UI. Byte
preview is trivially bounded by latest-wins coalescing in `CameraManager`;
texture preview is delegated to the platform layer which is already bounded.
Mock adapters use the byte path so the workflow and preview UI are testable with
zero hardware (Principle III).

## R4. Metadata store — SQLite via `sqflite_common_ffi`

**Decision**: `sqflite_common_ffi` with a file DB beside the photos; in-memory
DB in tests.

**Rationale**: Proven desktop FFI SQLite, no native build step in the Flutter
app, and `databaseFactory`/`inMemoryDatabasePath` give deterministic pipeline
tests (AC-05, AC-09). Dimensions/format are re-derived from the saved bytes with
package `image` so recorded metadata is verified, not trusted from the adapter.

## R5. Photo-strip rendering — `image` package

**Decision**: Pure-Dart composition with package `image` (`copyResize` +
`compositeImage` + shape drawing), no font assets.

**Rationale**: Runs headless in tests and off the UI isolate; branding drawn as
bars/ticks avoids bundling font files (keeps MVP simple, Principle: simplicity).

## R6. Threads & native resource safety

**Decision**: All adapter operations are serialized in `CameraManager`
(single in-flight gate) with per-op timeouts; teardown runs on success, failure,
cancellation, and dispose.

**Rationale**: BRD Risk "Native interop complexity" (crashes/callback faults)
and "Camera disconnect mid-capture". Serialization removes races; timeouts +
`deviceRemoved` events guarantee a recoverable Error instead of a hang (AC-06).

## Open Questions deferred to hardware phase (not blockers for P0/P3)

- Exact Canon SDK release that lists the 80D, and JPEG vs RAW/both save (BRD §17).
- Automatic-save-every-shot vs require-approval (BRD §17) — MVP implements a
  review/retake-before-finalize pass; auto-save toggle is a settings extension.
- Printer model/layout (FR-16) — out of scope this build.
