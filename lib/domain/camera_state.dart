/// Explicit camera state machine (BRD §11).
///
/// The manager holds exactly one [CameraPhase]; transitions are validated here
/// so invalid operations are rejected instead of racing the adapter.
library;

enum CameraPhase {
  disconnected,
  connecting,
  ready,
  previewing,
  capturing,
  processing,
  error,
}

/// Legal transitions. Anything absent is rejected with illegalState (FR-11).
///
/// Rationale:
///  - capture only from previewing OR ready (webcams may lack preview;
///    Canon may be capture-only until live view is verified — BRD §12.1).
///  - processing -> ready returns the camera for the next shot.
///  - error can retry (connecting) or reset (disconnected); every busy phase
///    can fail, and any live phase can drop to disconnected on unplug (FR-12).
const Map<CameraPhase, Set<CameraPhase>> kLegalTransitions = {
  CameraPhase.disconnected: {CameraPhase.connecting},
  CameraPhase.connecting: {
    CameraPhase.ready,
    CameraPhase.error,
    CameraPhase.disconnected, // cancel while connecting
  },
  CameraPhase.ready: {
    CameraPhase.previewing,
    CameraPhase.capturing,
    CameraPhase.disconnected,
    CameraPhase.error,
  },
  CameraPhase.previewing: {
    CameraPhase.capturing,
    CameraPhase.ready, // stop preview
    CameraPhase.disconnected, // unplug / disconnect
    CameraPhase.error,
  },
  CameraPhase.capturing: {
    CameraPhase.processing,
    CameraPhase.ready, // capture aborted, camera still usable
    CameraPhase.disconnected, // unplug mid-capture
    CameraPhase.error,
  },
  CameraPhase.processing: {
    CameraPhase.ready,
    CameraPhase.disconnected,
    CameraPhase.error,
  },
  CameraPhase.error: {
    CameraPhase.connecting, // retry
    CameraPhase.disconnected, // reset / switch adapter
  },
};

bool canTransition(CameraPhase from, CameraPhase to) =>
    kLegalTransitions[from]?.contains(to) ?? false;

/// Whether an operation is allowed to *start* from [phase].
bool allowsCapture(CameraPhase phase) =>
    phase == CameraPhase.previewing || phase == CameraPhase.ready;

bool allowsPreviewStart(CameraPhase phase) =>
    phase == CameraPhase.ready || phase == CameraPhase.previewing;
