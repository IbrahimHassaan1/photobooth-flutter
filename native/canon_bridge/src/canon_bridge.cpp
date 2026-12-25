/*
 * canon_bridge.cpp — Implementation skeleton for pb_canon_bridge.
 *
 * Photo Booth (feature 001-photo-booth-dslr), BRD §7 / §12.1.
 *
 * IMPORTANT: This file intentionally does NOT #include Canon's EDSDK header or
 * link Canon's import library. Canon SDK binaries are not redistributable, so
 * EDSDK.dll is bound at runtime with LoadLibrary/GetProcAddress. The operator
 * supplies a Canon-approved EDSDK install (see README.md); this project ships
 * only this source and the documented build steps.
 *
 * The typedefs below mirror the small subset of the EDSDK C API the photo
 * booth needs. Function pointers are resolved lazily in ensure_sdk(). When the
 * SDK is unavailable every entry point returns PB_ERR_SDK_MISSING so the Dart
 * CanonEosAdapter surfaces a friendly "Canon support not installed" error
 * instead of crashing (AC-02 safe-fail).
 *
 * The bodies marked TODO are the physical-camera spike (AC-04): they are wired
 * once a supported Canon SDK + a real EOS 60D are present (the BRD names an
 * 80D; the deployed body is a 60D), exactly as the BRD requires
 * ("tested rather than inferred from device detection").
 */
#include "pb_canon_bridge.h"

#if defined(_WIN32)
#include <windows.h>
#endif

#include <cstring>
#include <string>

/*
 * SD_CALLBACK is Canon's calling-convention macro from EDSDK.h. We do not
 * include Canon's header (redistribution policy), so mirror its x86 Windows
 * value here; on x64 it is __cdecl. Override by defining it before including
 * if a specific SDK release requires otherwise.
 */
#ifndef SD_CALLBACK
#define SD_CALLBACK __cdecl
#endif

/* --- Minimal EDSDK surface (opaque handles + a few entry points) ---------- */
using EdsError = ::std::int32_t;
using EdsRef = void*;
using EdsCameraRef = EdsRef;
using EdsImageRef = EdsRef;
using EdsVolumeRef = EdsRef;

using EdsInitializeSDKFn = EdsError(SD_CALLBACK*)();
using EdsTerminateSDKFn = EdsError(SD_CALLBACK*)();
using EdsGetCameraListFn = EdsError(EdsRef* outList);
using EdsCreateCameraRefFn = EdsError(EdsCameraRef* outCamera, EdsRef childList, ::std::int32_t index);
using EdsOpenSessionFn = EdsError(EdsCameraRef camera);
using EdsCloseSessionFn = EdsError(EdsCameraRef camera);
using EdsSendCommandFn = EdsError(EdsCameraRef camera, ::std::int32_t inCommand, ::std::uintptr_t param);
using EdsCreateImageRefFn = EdsError(EdsVolumeRef volume, EdsImageRef* outImage);
using EdsSaveImageToFileFn = EdsError(EdsImageRef image, ::std::int32_t option, EdsRef dirItem, const WCHAR* inFileName);

/* --- Runtime-bound function pointers --------------------------------------- */
namespace {

struct EdsdkApi {
  HMODULE module = nullptr;
  EdsInitializeSDKFn* initialize = nullptr;
  EdsTerminateSDKFn* terminate = nullptr;
  EdsGetCameraListFn* getCameraList = nullptr;
  EdsOpenSessionFn* openSession = nullptr;
  EdsCloseSessionFn* closeSession = nullptr;
  EdsSendCommandFn* sendCommand = nullptr;
  bool loaded = false;
  bool attempted = false;
};

EdsdkApi g_api;
EdsCameraRef g_camera = nullptr;
bool g_initialized = false;
std::string g_last_error = "ok";

constexpr ::std::int32_t kEdsCommandTakePicture = 0x00000001;  // placeholder id

void set_error(const char* msg) { g_last_error = msg ? msg : "unknown"; }

// Load EDSDK.dll and resolve the entry points actually used. Returns false if
// the SDK is not present on this machine.
bool ensure_sdk() {
  if (g_api.attempted) return g_api.loaded;
  g_api.attempted = true;
#if defined(_WIN32)
  g_api.module = ::LoadLibraryA("EDSDK.dll");
  if (!g_api.module) {
    set_error("EDSDK.dll not found. Install the Canon SDK (see native/canon_bridge/README.md).");
    return false;
  }
  g_api.initialize = reinterpret_cast<EdsInitializeSDKFn*>(::GetProcAddress(g_api.module, "EdsInitializeSDK"));
  g_api.terminate = reinterpret_cast<EdsTerminateSDKFn*>(::GetProcAddress(g_api.module, "EdsTerminateSDK"));
  g_api.getCameraList = reinterpret_cast<EdsGetCameraListFn*>(::GetProcAddress(g_api.module, "EdsGetCameraList"));
  g_api.openSession = reinterpret_cast<EdsOpenSessionFn*>(::GetProcAddress(g_api.module, "EdsOpenSession"));
  g_api.closeSession = reinterpret_cast<EdsCloseSessionFn*>(::GetProcAddress(g_api.module, "EdsCloseSession"));
  g_api.sendCommand = reinterpret_cast<EdsSendCommandFn*>(::GetProcAddress(g_api.module, "EdsSendCommand"));
  if (g_api.initialize && g_api.terminate && g_api.getCameraList &&
      g_api.openSession && g_api.closeSession && g_api.sendCommand) {
    g_api.loaded = true;
  } else {
    set_error("EDSDK.dll present but required symbols missing (SDK version mismatch?).");
  }
#endif
  return g_api.loaded;
}

}  // namespace

/* --- C ABI entry points ---------------------------------------------------- */

extern "C" PB_API ::std::int32_t pb_boot_init(void) {
  if (!ensure_sdk()) return PB_ERR_SDK_MISSING;
  if (g_initialized) return PB_OK;
  const EdsError err = g_api.initialize();
  if (err != 0) {
    set_error("EdsInitializeSDK failed");
    return PB_ERR_INIT_FAILED;
  }
  g_initialized = true;
  return PB_OK;
}

extern "C" PB_API ::std::int32_t pb_boot_shutdown(void) {
  // Deterministic cleanup on all paths (NFR-03).
  if (g_camera && g_api.closeSession) {
    g_api.closeSession(g_camera);
    g_camera = nullptr;
  }
  if (g_initialized && g_api.terminate) {
    g_api.terminate();
    g_initialized = false;
  }
  g_last_error = "ok";
  return PB_OK;
}

extern "C" PB_API ::std::int32_t pb_enumerate(char* outJson, ::std::int32_t bufLen) {
  if (!ensure_sdk()) return PB_ERR_SDK_MISSING;
  if (!g_initialized) return PB_ERR_INIT_FAILED;
  if (!outJson || bufLen <= 0) return PB_ERR_BUFFER_TOO_SMALL;

  EdsRef cameraList = nullptr;
  const EdsError listErr = g_api.getCameraList(&cameraList);
  if (listErr != 0 || !cameraList) {
    set_error("EdsGetCameraList failed");
    return PB_ERR_NO_CAMERA;
  }

  // TODO(AC-04 physical spike): read the camera count and product name via
  // EdsGetChildCount / EdsGetChildRef / EdsGetPropertyData(kEdsPropCodeProductName),
  // then emit [{"id":"<index-or-handle>","name":"Canon EOS 60D"}].
  // Until validated on a real 60D we report no camera rather than fabricate one
  // (Principle VI: capability-gated claims).
  const char* json = "[]";
  const ::std::size_t n = std::strlen(json);
  if (static_cast<::std::int32_t>(n + 1) > bufLen) return PB_ERR_BUFFER_TOO_SMALL;
  std::memcpy(outJson, json, n + 1);
  return PB_OK;
}

extern "C" PB_API ::std::int32_t pb_connect(const char* deviceId) {
  if (!ensure_sdk()) return PB_ERR_SDK_MISSING;
  if (!g_initialized) return PB_ERR_INIT_FAILED;
  if (!deviceId) return PB_ERR_NO_CAMERA;

  // TODO(AC-04): resolve deviceId to an EdsCameraRef and call openSession.
  set_error("Canon connect not yet validated on physical hardware");
  return PB_ERR_SESSION;
}

extern "C" PB_API ::std::int32_t pb_disconnect(void) {
  if (g_camera && g_api.closeSession) {
    g_api.closeSession(g_camera);
    g_camera = nullptr;
  }
  return PB_OK;
}

extern "C" PB_API ::std::int32_t pb_capture_jpeg(uint8_t* outBuffer,
                                                 ::std::int32_t bufLen,
                                                 ::std::int32_t* outLen) {
  if (!ensure_sdk()) return PB_ERR_SDK_MISSING;
  if (!g_camera) return PB_ERR_NOT_CONNECTED;
  if (!outBuffer || bufLen <= 0 || !outLen) return PB_ERR_BUFFER_TOO_SMALL;

  // TODO(AC-04): EdsSendCommand(kEdsCommandTakePicture) -> wait for the
  // DirItemRequestTransfer event -> EdsCreateImageRef -> EdsSaveImageToFile to
  // a temp path -> read bytes into outBuffer, set *outLen, and release all
  // EdsRefs. Pump the SDK message loop while waiting so this thread cannot
  // deadlock.
  set_error("Canon capture not yet validated on physical hardware");
  return PB_ERR_CAPTURE;
}

extern "C" PB_API const char* pb_last_error(void) { return g_last_error.c_str(); }
