/*
 * pb_canon_bridge.h — Stable C ABI between the Flutter app and Canon EDSDK.
 *
 * Photo Booth (feature 001-photo-booth-dslr). See
 * specs/001-photo-booth-dslr/contracts/camera-adapter-contract.md.
 *
 * Design goals (BRD §7 "Native C++ bridge", §12.1):
 *   - No Canon SDK types cross this boundary. Callers pass/see only POD types.
 *   - The bridge owns EdsInitializeSDK/EdsTerminateSDK and all EdsRef lifetimes
 *     (deterministic cleanup: NFR-03).
 *   - EDSDK.dll is resolved at RUNTIME via LoadLibrary so the repository ships
 *     no redistributable Canon binaries (§12.1).
 *
 * All entry points return 0 on success or a negative code on failure; the last
 * failure text is retrievable via pb_last_error().
 */
#ifndef PB_CANON_BRIDGE_H
#define PB_CANON_BRIDGE_H

#include <stdint.h>

#if defined(_WIN32)
#if defined(PB_CANON_BRIDGE_EXPORTS)
#define PB_API __declspec(dllexport)
#else
#define PB_API __declspec(dllimport)
#endif
#else
#define PB_API __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

/* Error codes returned by every function. */
enum {
  PB_OK = 0,
  PB_ERR_SDK_MISSING = -1,   /* EDSDK.dll could not be loaded */
  PB_ERR_INIT_FAILED = -2,   /* EdsInitializeSDK failed */
  PB_ERR_NO_CAMERA = -3,     /* no compatible camera found */
  PB_ERR_SESSION = -4,       /* open/close session failed */
  PB_ERR_CAPTURE = -5,       /* remote capture / download failed */
  PB_ERR_BUFFER_TOO_SMALL = -6,
  PB_ERR_NOT_CONNECTED = -7
};

/* Initialize the SDK. Call once at startup. Returns PB_OK or negative. */
PB_API int32_t pb_boot_init(void);

/* Terminate the SDK and release all resources. Call at shutdown. */
PB_API int32_t pb_boot_shutdown(void);

/*
 * Enumerate compatible cameras. Writes a compact JSON array into outJson:
 *   [{"id":"<opaque>","name":"Canon EOS 60D"}]
 * Returns PB_OK, or PB_ERR_BUFFER_TOO_SMALL if bufLen is insufficient,
 * or PB_ERR_NO_CAMERA if nothing is attached.
 */
PB_API int32_t pb_enumerate(char* outJson, int32_t bufLen);

/* Open a session to the device id returned by pb_enumerate. */
PB_API int32_t pb_connect(const char* deviceId);

/* Close the active session (safe to call when not connected). */
PB_API int32_t pb_disconnect(void);

/*
 * Trigger a remote still capture and download the resulting JPEG into
 * outBuffer (capacity bufLen). Writes the byte count to *outLen.
 * Returns PB_OK or a negative code. Pumps the SDK message loop internally so
 * the caller's thread does not deadlock on the EDSDK single-thread model.
 */
PB_API int32_t pb_capture_jpeg(uint8_t* outBuffer, int32_t bufLen,
                               int32_t* outLen);

/* Human-readable text for the most recent failure (never NULL). */
PB_API const char* pb_last_error(void);

#ifdef __cplusplus
} /* extern "C" */
#endif

#endif /* PB_CANON_BRIDGE_H */
