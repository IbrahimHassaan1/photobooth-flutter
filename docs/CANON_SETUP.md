# Canon EOS 60D Setup Guide

> **Deployed body = EOS 60D** (firmware 1.1.1, running Magic Lantern). The BRD
> was written against an EOS 80D, so the requirements PDF still says 80D;
> everywhere in this guide refers to the actual camera you own. EDSDK supports
> the 60D, so the USB path is unchanged — only the model name differs.

This guide explains how to enable the **Canon EOS** camera path. It is optional:
the app runs fully with **USB webcams** and **mock devices** without any Canon
software. Until the steps below are completed, selecting the **Canon EOS** tab
shows a clear, non-crashing *"Canon SDK support is not installed"* message and a
Retry/switch option (this graceful behavior is required by the BRD, AC-02).

> ⚠️ **Legal note:** The Canon EDSDK is distributed by Canon under its own
> license and **cannot be redistributed** with this project. You must download it
> yourself from Canon's developer resources and confirm the release explicitly
> lists the **EOS 60D** (BRD §12.1). This repository never bundles or links the
> Canon SDK.

---

## How the Canon path works

```
Flutter app (Dart)
   └─ CanonEosAdapter            lib/camera/adapters/canon_adapter.dart
        └─ dart:ffi (C ABI)
             └─ CanonBridge.dll   native/canon_bridge  (we build this)
                  └─ LoadLibrary("EDSDK.dll") at runtime   (you install this)
                       └─ Canon EOS 60D over USB
```

The bridge is a tiny, stable C-ABI DLL that isolates all Canon EDSDK detail
(opaque `EdsRef` handles, the single-threaded message pump) from Dart. If
`EDSDK.dll` is missing, every bridge entry point returns `PB_ERR_SDK_MISSING`,
which the app maps to a friendly message.

---

## Prerequisites

- Visual Studio Build Tools 2022 with **Desktop development with C++**
  (provides MSVC + the bundled CMake + Ninja).
- Windows 10/11 x64.
- A physical **Canon EOS 60D**, a fully-charged battery / AC adapter, and a
  USB cable.
- The official **Canon EDSDK / Camera Control Pro SDK package** (obtain from
  Canon; verify EOS 60D support and review the license).

---

## Step 1 — Build `CanonBridge.dll`

No Canon files are needed to *compile* the bridge (it binds EDSDK at runtime).

```powershell
cd native\canon_bridge
cmake -S . -B build -A x64
cmake --build build --config Release
# Output: build\Release\CanonBridge.dll
```

> If `cmake` is not on your PATH, open the **"Developer PowerShell for VS 2022"**
> start-menu shortcut (it puts MSVC, CMake and Ninja on the PATH) and re-run the
> commands above.

## Step 2 — Install the Canon SDK runtime

1. From the Canon SDK package, copy **`EDSDK.dll`** (and any runtime DLLs the
   package documents, e.g. `CUSDK.dll`) onto the application's DLL search path.
2. Copy the **`CanonBridge.dll`** you built in Step 1 to the **same folder**.

The simplest reliable location is beside the built Flutter executable:

```
build\windows\x64\runner\Release\
    photo_booth.exe
    CanonBridge.dll      <- from Step 1
    EDSDK.dll            <- from Canon SDK
    (other Canon runtime DLLs if required)
```

For a packaged/install deployment, place them next to the app's `.exe` in its
install directory. The Dart side loads the bridge by name (`CanonBridge.dll`),
which the OS resolves from the executable's directory first.

## Step 3 — Enable Canon in the app

1. Launch the app.
2. **Settings → Camera → Canon EOS** and turn **off** *Use mock devices*.
3. Go to the **Cameras** screen and press **Refresh / Enumerate**.
4. With the 60D powered on and connected via USB, it should be listed. Select it
   and press **Connect** — the status chip should read **Ready**.

If the list is empty or a *"Canon SDK support is not installed"* banner appears,
the bridge or EDSDK was not found on the DLL path — recheck Step 2.

---

## Step 4 — Hardware spike: finish the `TODO(AC-04)` bridge bodies

The shipped bridge is a **P2 skeleton**: it compiles and degrades safely, but
`pb_enumerate`, `pb_connect` and `pb_capture_jpeg` contain `TODO(AC-04)` bodies
that must be implemented and validated against a **physical** 60D before Canon
can be called "supported". See
[`native/canon_bridge/README.md`](../native/canon_bridge/README.md) for the exact
EDSDK call sequence (`EdsGetCameraList`, `EdsOpenSession`,
`EdsSendCommand(kEdsCommandTakePicture)`, the `DirItemRequestTransfer` event,
`EdsCreateImageRef` / `EdsSaveImageToFile`, and pumping the SDK message loop so
the thread cannot deadlock). Rebuild `CanonBridge.dll` after implementing.

**Live view / preview is intentionally disabled** for Canon until it is
verified on real hardware (BRD §12.1). The booth therefore runs the Canon path
as **capture-only** today — this is a deliberate, honest capability gate, not a
bug.

---

## Acceptance checklist (BRD AC-04 / AC-06 / AC-07)

Record real outcomes before declaring support:

- [ ] **AC-04** — Detect the EOS 60D, open a session, trigger a remote capture,
      transfer the image, and save a valid file with correct dimensions.
- [ ] **AC-06** — Unplug the USB cable mid-capture and mid-preview; the app
      shows a recoverable error and Retry restores it — **no hang, no crash**.
- [ ] **AC-07** — Repeatedly connect/disconnect (and switch between Canon and
      webcam) many times; confirm no leaked handles and no app restart needed.

Until all three are checked on physical hardware, Canon remains **PENDING
HARDWARE SIGN-OFF** (BRD §6). Mock-based tests already prove the surrounding
state machine, error handling and pipeline behave correctly.

## Troubleshooting

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| "Canon SDK support is not installed" banner | `CanonBridge.dll` or `EDSDK.dll` not on the DLL path | Copy both next to `photo_booth.exe` (Step 2) |
| Bridge builds but device never listed | 60D not in a host-reachable mode / cable / driver | Use a data USB cable, power on, set the 60D USB mode per Canon docs |
| Capture hangs | SDK message loop not pumped | Implement/verify the wait loop in `pb_capture_jpeg` (Step 4) |
| Works locally, fails in a packaged install | DLLs not included in the package | Ensure the DLLs ship with the installer next to the exe |
