cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME} WIN32
  "crash_note.cpp"
  "file_dialogs.cpp"
  "flutter_window.cpp"
  "image_clipboard.cpp"
  "main.cpp"
  "platform_channels.cpp"
  "trackpad_signature.cpp"
  "utils.cpp"
  "windows_drop.cpp"
  "win32_window.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the build version.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

# Disable Windows macros that collide with C++ standard library functions.
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")

# Add dependency libraries and include directories. Add any application-specific
# dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE "dwmapi.lib")
# win32_window.cpp reads the Windows light/dark preference from the registry.
target_link_libraries(${BINARY_NAME} PRIVATE "advapi32.lib")
# image_clipboard.cpp: WIC (PNG<->DIB) plus COM stream helpers.
target_link_libraries(${BINARY_NAME} PRIVATE "windowscodecs.lib" "ole32.lib")
# file_dialogs.cpp: the common-item open/save dialogs (IFileDialog lives in
# shell32; ole32 is already linked above for COM itself).
target_link_libraries(${BINARY_NAME} PRIVATE "shell32.lib")
# trackpad_signature.cpp: HidP_* parsing of Precision Touchpad reports.
target_link_libraries(${BINARY_NAME} PRIVATE "hid.lib")
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)
