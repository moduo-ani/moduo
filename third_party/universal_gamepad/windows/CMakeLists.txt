# The Flutter tooling requires that developers have a version of Visual Studio
# installed that includes CMake 3.14 or later. You should not increase this
# version, as doing so will cause the plugin to be incompatible with some
# temporary versions of Flutter.
cmake_minimum_required(VERSION 3.14)

# Project-level configuration.
set(PROJECT_NAME "universal_gamepad")
project(${PROJECT_NAME} LANGUAGES CXX)

# The plugin library target name must be "universal_gamepad_plugin" to match what
# Flutter's generated_plugins.cmake expects (plugin name + "_plugin").
set(PLUGIN_NAME "universal_gamepad_plugin")

# Invoke flutter tooling for plugin setup.
# This must be included before any other rules.
# It defines the flutter_plugin_add_* functions used below.
include(${EPHEMERAL_DIR}/generated_plugin_registrant.cmake OPTIONAL)

# Fetch SDL3 at build time (static library, no runtime DLL needed).
# Moduo: the archive is checked against its SHA-256; set MODUO_SDL3_ZIP to a local SDL3-3.2.8.zip to build offline.
include(FetchContent)
if(DEFINED ENV{MODUO_SDL3_ZIP})
  file(TO_CMAKE_PATH "$ENV{MODUO_SDL3_ZIP}" MODUO_SDL3_URL)
else()
  set(MODUO_SDL3_URL "https://github.com/libsdl-org/SDL/releases/download/release-3.2.8/SDL3-3.2.8.zip")
endif()
FetchContent_Declare(
  SDL3
  URL "${MODUO_SDL3_URL}"
  URL_HASH SHA256=7f8ff5c8246db4145301bc122601a5f8cef25ee2c326eddb3e88668849c61ddf
  DOWNLOAD_EXTRACT_TIMESTAMP TRUE
)
set(SDL_SHARED OFF CACHE BOOL "" FORCE)
set(SDL_STATIC ON CACHE BOOL "" FORCE)
set(SDL_TEST_LIBRARY OFF CACHE BOOL "" FORCE)
set(SDL_TESTS OFF CACHE BOOL "" FORCE)
FetchContent_MakeAvailable(SDL3)

# Define the plugin library target.
add_library(${PLUGIN_NAME} SHARED
  "gamepad_plugin.cpp"
  "gamepad_stream_handler.cpp"
  "sdl_manager.cpp"
  "button_mapping.cpp"
)

# Apply standard Flutter plugin settings.
apply_standard_settings(${PLUGIN_NAME})

# Symbols are hidden by default to reduce the chance of accidental conflicts
# between plugins. Explicitly export the plugin registration symbol.
set_target_properties(${PLUGIN_NAME} PROPERTIES
  CXX_VISIBILITY_PRESET hidden
  CXX_STANDARD 17
  CXX_STANDARD_REQUIRED ON
)

target_compile_definitions(${PLUGIN_NAME} PRIVATE FLUTTER_PLUGIN_IMPL)

# Source include directories and library dependencies.
target_include_directories(${PLUGIN_NAME} INTERFACE
  "${CMAKE_CURRENT_SOURCE_DIR}/include"
)

target_link_libraries(${PLUGIN_NAME} PRIVATE
  flutter
  flutter_wrapper_plugin
  SDL3::SDL3-static
)
