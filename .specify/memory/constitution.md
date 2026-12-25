# Photo Booth Constitution

## Core Principles

### I. Adapter-Isolated Hardware (NON-NEGOTIABLE)
All vendor/OS-specific camera code lives behind the shared `CameraAdapter`
contract. UI, session, and pipeline code MUST NOT reference Canon EDSDK,
`camera_windows`, or any native type directly. Adding a camera model means
adding an adapter, never editing the workflow. (BRD §2, NFR-04, NFR-06)

### II. State Truth Over UI Optimism (NON-NEGOTIABLE)
The camera state machine (Disconnected/Connecting/Ready/Previewing/Capturing/
Processing/Error) advances only on real adapter results. Invalid operations are
rejected with a classified error, never silently queued. (BRD §11, NFR-02)

### III. Test-First for Domain Logic
State transitions, error mapping, session rules, and the photo pipeline are
proven by automated tests against mock adapters before UI wiring. Mocks are for
workflow confidence; they NEVER substitute hardware acceptance. (AC-02, AC-09,
BRD §6)

### IV. Bounded Resources & Recoverability (NON-NEGOTIABLE)
Preview buffers are bounded (latest-wins, stale frames dropped). Native
sessions, handles, callbacks, and buffers are released on success, failure,
cancellation, and shutdown. Camera removal mid-operation must yield a
recoverable error, not a hang. (NFR-01, NFR-03, FR-12, AC-06, AC-07)

### V. Local-By-Default Privacy
Photos and metadata stay on the operator's machine. Export/sharing/upload are
explicit, visible operator actions. Diagnostics log timestamps/outcomes but no
unnecessary personal data. (NFR-05, FR-15)

### VI. Capability-Gated Claims
Preview, live view, full-resolution stills, and settings control are advertised
only when the connected device/API is verified to support them. Never promise a
capability from device detection alone. (BRD §12, FR-04, FR-09)

## Constraints

- Primary stack: Flutter + Dart; native C++ bridge for vendor SDK calls across a
  stable C ABI / platform-channel boundary. (BRD §7)
- Canon EDSDK/CCAPI binaries and headers come from Canon's official developer
  resources and are NOT committed or redistributed unless Canon's license
  permits. The app degrades to a clear "SDK not installed" state. (BRD §12.1)
- First production OS is Windows; macOS/Linux are separate builds that must each
  be validated on hardware before being called "supported". (BRD §6, §17, AC-10)
- No cloud accounts, AI effects, payments, or fleet management in the MVP.
  (BRD §5.2)

## Development Workflow

- Every feature begins with `/speckit-specify` → `/speckit-plan` →
  `/speckit-tasks` → `/speckit-implement`; the constitution gate is checked
  before planning and re-checked after design.
- `flutter analyze` must be clean and `flutter test` green before a task is
  marked done.
- Hardware-dependent acceptance criteria (AC-03/04/06/07/10) are tracked as
  pending until signed off on a physical device; code-complete ≠ hardware-verified.

## Governance

This constitution supersedes ad-hoc practices. Amendments require a documented
rationale, a version bump, and a migration note. Reviewers must reject changes
that violate Principles I–VI unless justified in the plan's Complexity
Tracking table.

**Version**: 1.0.0 | **Ratified**: 2026-10-27 | **Last Amended**: 2026-10-27
