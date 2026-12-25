# native/canon_bridge/CMakeLists.txt
#
# Builds CanonBridge.dll — the stable C-ABI bridge the Dart CanonEosAdapter
# loads at runtime. This target is NOT part of `flutter build`; it is built
# separately by the operator and dropped next to the app.
#
# Policy (BRD §12.1): Canon EDSDK binaries are not redistributable, so this
# project does NOT link Canon import libraries at build time. EDSDK.dll is bound
# dynamically via LoadLibrary inside canon_bridge.cpp, so the bridge compiles
# with only the Windows SDK and needs no Canon files present.

cmake_minimum_required(VERSION 3.22)
project(canon_bridge LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

add_library(canon_bridge SHARED
  src/canon_bridge.cpp
)

target_include_directories(canon_bridge PRIVATE include)

target_compile_definitions(canon_bridge PRIVATE PB_CANON_BRIDGE_EXPORTS)

if (WIN32)
  # No Canon .lib is linked; LoadLibrary/GetProcAddress come from user32/kernel32
  # which are available by default with the Windows SDK.
  target_link_libraries(canon_bridge PRIVATE kernel32)
  set_target_properties(canon_bridge PROPERTIES
    OUTPUT_NAME "CanonBridge"
    PREFIX ""
    SUFFIX ".dll")
else()
  message(WARNING "canon_bridge is Windows-only for the MVP (first production OS). "
                  "macOS/Linux EDSDK paths require separate validation (BRD §6, AC-10).")
endif()
