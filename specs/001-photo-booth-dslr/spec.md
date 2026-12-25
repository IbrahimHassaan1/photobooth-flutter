# Feature Specification: Cross-Platform Photo Booth (Canon EOS 80D + USB Webcam)

**Feature Branch**: `001-photo-booth-dslr`

**Created**: 2026-10-27

**Status**: Draft

**Input**: User description: "Use the full Spec Kit spectrum to build the Cross-Platform Photo Booth Application defined in Photo_Booth_BRD_Canon_EOS_80D.pdf — Canon EOS 80D via Canon EDSDK and USB webcams behind a shared camera interface, on Flutter desktop."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Connect a camera and see it is ready (Priority: P1)

An operator launches the app, chooses a camera family (Canon EOS or USB
webcam), sees the list of discovered devices with names and connection state,
connects one, and the app shows a truthful readiness state (or a clear,
recoverable error).

**Why this priority**: Without reliable discovery + connect + accurate state,
nothing downstream works. It is the minimum valuable, independently testable
slice (it demos on mock adapters with zero hardware).

**Independent Test**: With mock adapters, selecting a family lists devices,
connecting transitions Disconnected→Connecting→Ready, disconnecting returns to
Disconnected, and a forced failure lands in Error with a readable message — all
without a physical camera.

**Acceptance Scenarios**:

1. **Given** the app is on the camera-select screen, **When** the operator picks the USB Webcam tab, **Then** only webcam devices are listed with names and a connection indicator.
2. **Given** a listed device, **When** the operator connects, **Then** the state advances to Ready only after the adapter reports success.
3. **Given** a connect that fails, **When** it errors, **Then** the app shows a human-readable reason and offers retry (no restart needed).

---

### User Story 2 - Run a booth session and keep the photos (Priority: P2)

A guest starts a session: a configurable countdown runs, the app captures a
configurable number of shots, the guest reviews each and may retake before
finalizing, and accepted photos are saved to a local folder with recorded
metadata (verified dimensions, format, timestamps).

**Why this priority**: This is the core product value — the repeatable capture
experience and reliable local saving — but it depends on US-1's connection.

**Independent Test**: Using mock adapters + an in-memory metadata store, run a
3-shot session, retake shot 2, finalize; assert 3 accepted images plus composed
output exist on disk and every metadata row's dimensions/format match the saved
file opened independently.

**Acceptance Scenarios**:

1. **Given** a Ready camera and countdown=3, **When** the session starts, **Then** a 3-2-1 countdown is shown before each capture.
2. **Given** a captured shot, **When** the guest chooses retake, **Then** that shot is replaced and the earlier accepted shots are kept.
3. **Given** a finalized session, **When** the operator opens the saved file, **Then** it opens independently and its recorded dimensions/format are correct.

---

### User Story 3 - Produce a branded photo strip and browse past shots (Priority: P3)

After a session the app composes a branded photo strip from the accepted photos
and the operator can browse a local gallery of recent sessions/photos.

**Why this priority**: Differentiating output + operator convenience; valuable
but built on US-2's saved photos.

**Independent Test**: Given accepted mock photos, render a strip and assert a
valid decodable PNG of expected size is produced and saved; gallery lists recent
saved photos from metadata.

**Acceptance Scenarios**:

1. **Given** 3 accepted shots, **When** the strip is composed, **Then** a single branded image containing all 3 is saved.
2. **Given** prior saved photos, **When** the operator opens the gallery, **Then** recent photos are listed newest-first.

---

### User Story 4 - Recover from hardware faults mid-use (Priority: P2)

If a camera is unplugged during preview or capture, the app surfaces a
recoverable error, cleans up, and lets the operator reconnect without the UI
hanging or the process restarting.

**Why this priority**: Real events drop cameras constantly; robustness is a
launch blocker for operators even though it is hard to see in a happy-path demo.

**Independent Test**: With a mock adapter that emits "device removed" during
capture, assert the state lands in Error (not hung), resources are released,
and a subsequent connect succeeds.

**Acceptance Scenarios**:

1. **Given** an active preview, **When** the device is removed, **Then** preview stops, state becomes Error with a reconnect prompt, and the UI stays responsive.
2. **Given** an Error state, **When** the operator retries connect, **Then** the cycle returns to Ready without an app restart.

---

### Edge Cases

- Adapter selected but no compatible device present → "No camera found" (retryable), not a crash.
- Canon SDK/bridge not installed on the machine → clear "Canon support not installed" guidance; the app still runs the webcam path.
- Operation requested while another is in flight → rejected with an "unavailable right now" message (no queue corruption).
- Webcam that advertises no preview → capture path still works; preview UI is hidden, not faked.
- Save folder not writable → storage error surfaced; captured image is reported as unsaved rather than silently lost.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: System MUST let the operator choose the Canon EOS adapter or the webcam adapter. (BRD FR-01)
- **FR-002**: System MUST enumerate available devices and display device name and connection state. (BRD FR-02)
- **FR-003**: System MUST connect to and disconnect from a selected device without restarting the app. (BRD FR-03)
- **FR-004**: System MUST display a live preview when the selected device and driver support preview, and MUST hide (not fake) preview when unsupported. (BRD FR-04)
- **FR-005**: System MUST trigger a still capture and receive a normalized photo result from the adapter. (BRD FR-05)
- **FR-006**: The Canon adapter MUST request remote capture and retrieve the resulting image via a native bridge to Canon's supported SDK; when the bridge/SDK is absent it MUST degrade to a readable, non-crashing error. (BRD FR-06, §12.1)
- **FR-007**: The webcam adapter MUST capture a frame/still through the selected OS backend. (BRD FR-07)
- **FR-008**: System MUST show a configurable countdown before capture. (BRD FR-08)
- **FR-009**: System MUST support a session of configurable shot count and allow review/retake before finalizing. (BRD FR-09)
- **FR-010**: System MUST save accepted images to a configurable local folder and record metadata (path, dimensions, format, size, timestamps, session). (BRD FR-10)
- **FR-011**: System MUST normalize adapter errors into user-readable messages and offer retry when safe. (BRD FR-11)
- **FR-012**: System MUST handle camera removal, failed capture, timeout, and reconnect without a permanent hang. (BRD FR-12)
- **FR-013**: System MUST render a basic branded photo strip/template from accepted photos. (BRD FR-13)
- **FR-014**: System MUST provide an operator settings screen for camera choice, countdown, shot count, and save location. (BRD FR-14)
- **FR-015**: System MUST log diagnostic events (timestamps + outcomes) without storing unnecessary personal information. (BRD FR-15)
- **FR-016**: Print/export integration is a later deliverable (out of scope for this build). (BRD FR-16)
- **FR-017**: System MUST enforce the explicit camera state model and reject operations invalid for the current state. (BRD §11)

### Key Entities

- **CameraDevice**: a discovered device — id (opaque), display name, kind (Canon/webcam), capabilities (preview, capture, full-res stills).
- **CameraCapabilities**: what a device is verified to do; gates UI claims (BRD §12).
- **CapturedPhoto**: normalized capture result — image bytes, declared format, dimensions, capture timestamp, source label.
- **PreviewFrame**: a bounded preview tick (encoded bytes + timestamp).
- **Session / SessionShot**: a booth run of N shots; each shot has a photo, its saved metadata, and an accept/retake decision.
- **StoredPhoto**: persistence record — file path, verified width/height, format, size, source, session id, captured/saved timestamps.
- **CameraFailure**: classified error kind + retryability + user-readable message.

### Assumptions

- First production OS is Windows (BRD §17 recommendation); macOS/Linux follow as separate validated builds.
- The operator has already installed any required Canon SDK per Canon's terms; the app does not bundle Canon binaries.
- Mock adapters are used for UI/workflow development and automated tests; final camera acceptance requires physical hardware (BRD §6).
- Photos are retained locally; retention/auto-delete policy and printing are deferred (BRD §17 open decisions).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: On mock adapters, 100% of connect→capture→disconnect cycles complete without an app restart, and every injected failure produces a readable message (proven by the automated suite). (AC-02, AC-09)
- **SC-002**: For every saved photo, the recorded dimensions and format match the file when re-opened independently, across 100% of test cases. (AC-05)
- **SC-003**: An operator completes a standard 3-photo session (countdown + review/retake + finalize) end-to-end in the app without developer help. (BRD §16 "time to complete a session")
- **SC-004**: Camera operations never freeze the UI: preview delivery stays bounded (max 1 pending frame) during a simulated burst. (AC-08)
- **SC-005**: With physical hardware, webcam and EOS 80D each discover→preview/capture→save a valid file; these remain "pending hardware sign-off" until run on a real device. (AC-03, AC-04)
