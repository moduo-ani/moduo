# Project-level configuration.
cmake_minimum_required(VERSION 3.14)
project(nipaplay LANGUAGES CXX)

# The name of the executable created for the application. Change this to change
# the on-disk name of your application.
set(BINARY_NAME "Moduo")

# Explicitly opt in to modern CMake behaviors to avoid warnings with recent
# versions of CMake.
cmake_policy(VERSION 3.14...3.25)

# Define build configuration option.
get_property(IS_MULTICONFIG GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
if(IS_MULTICONFIG)
  set(CMAKE_CONFIGURATION_TYPES "Debug;Profile;Release"
    CACHE STRING "" FORCE)
else()
  if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE "Debug" CACHE
      STRING "Flutter build mode" FORCE)
    set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS
      "Debug" "Profile" "Release")
  endif()
endif()
# Define settings for the Profile build mode.
set(CMAKE_EXE_LINKER_FLAGS_PROFILE "${CMAKE_EXE_LINKER_FLAGS_RELEASE}")
set(CMAKE_SHARED_LINKER_FLAGS_PROFILE "${CMAKE_SHARED_LINKER_FLAGS_RELEASE}")
set(CMAKE_C_FLAGS_PROFILE "${CMAKE_C_FLAGS_RELEASE}")
set(CMAKE_CXX_FLAGS_PROFILE "${CMAKE_CXX_FLAGS_RELEASE}")

# Use Unicode and keep the Windows SDK from shadowing std::min/std::max in
# plugin sources, including Erika's system media controls bridge.
add_definitions(-DUNICODE -D_UNICODE -DNOMINMAX)

# Suppress deprecated experimental/coroutine warning in newer MSVC
add_definitions(-D_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)

# Compilation settings that should be applied to most targets.
#
# Be cautious about adding new options here, as plugins use this function by
# default. In most cases, you should add new options to specific targets instead
# of modifying this function.
function(APPLY_STANDARD_SETTINGS TARGET)
  target_compile_features(${TARGET} PUBLIC cxx_std_17)
  target_compile_options(${TARGET} PRIVATE /W4 /WX /wd"4100")
  target_compile_options(${TARGET} PRIVATE /EHsc)
  target_compile_definitions(${TARGET} PRIVATE "_HAS_EXCEPTIONS=0")
  target_compile_definitions(${TARGET} PRIVATE "$<$<CONFIG:Debug>:_DEBUG>")
endfunction()

# Extract version from pubspec.yaml for Windows build
if(NOT FLUTTER_VERSION)
  file(READ "${CMAKE_CURRENT_SOURCE_DIR}/../pubspec.yaml" PUBSPEC_CONTENT)
  string(REGEX MATCH "version: ([0-9]+\\.[0-9]+\\.[0-9]+)" VERSION_MATCH "${PUBSPEC_CONTENT}")
  if(VERSION_MATCH)
    set(FLUTTER_VERSION "${CMAKE_MATCH_1}")
    string(REPLACE "." ";" VERSION_LIST "${FLUTTER_VERSION}")
    list(GET VERSION_LIST 0 FLUTTER_VERSION_MAJOR)
    list(GET VERSION_LIST 1 FLUTTER_VERSION_MINOR)
    list(GET VERSION_LIST 2 FLUTTER_VERSION_PATCH)
    set(FLUTTER_VERSION_BUILD "0")
    message(STATUS "Extracted version from pubspec.yaml: ${FLUTTER_VERSION}")
  else()
    set(FLUTTER_VERSION "1.0.0")
    set(FLUTTER_VERSION_MAJOR "1")
    set(FLUTTER_VERSION_MINOR "0")
    set(FLUTTER_VERSION_PATCH "0")
    set(FLUTTER_VERSION_BUILD "0")
    message(WARNING "Could not extract version from pubspec.yaml, using default: ${FLUTTER_VERSION}")
  endif()
endif()

# Flutter library and tool build rules.
set(FLUTTER_MANAGED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/flutter")
add_subdirectory(${FLUTTER_MANAGED_DIR})

# Application build; see runner/CMakeLists.txt.
add_subdirectory("runner")

# 摩多自己的更新程序 moduo-update.exe（见 updater/moduo_update.cpp）：安装、卸载时请摩多退出，自动更新时换文件。
add_subdirectory("updater")

# 做缩略图用的无界面播放器 moduo-thumb.exe（见 thumb/moduo_thumb.cpp）：进度条悬停缩略图、来源目录的视频截图。
add_subdirectory("thumb")


# Generated plugin build rules, which manage building the plugins and adding
# them to the application.
include(flutter/generated_plugins.cmake)

# universal_gamepad（git 依赖）源码含 UTF-8 无 BOM 字符（em-dash 等），
# 代码页 936 下 MSVC 触发 C4819，且被 /WX 升级为错误；为其追加 /utf-8。
if(MSVC AND TARGET universal_gamepad_plugin)
  target_compile_options(universal_gamepad_plugin PRIVATE /utf-8)
endif()

if(TARGET media_kit_libs_windows_video_LIBMPV_EXTRACT)
  add_dependencies(${BINARY_NAME} media_kit_libs_windows_video_LIBMPV_EXTRACT)
  add_dependencies(moduo_thumb media_kit_libs_windows_video_LIBMPV_EXTRACT)
endif()

# === Installation ===
# Support files are copied into place next to the executable, so that it can
# run in place. This is done instead of making a separate bundle (as on Linux)
# so that building and running from within Visual Studio will work.
set(BUILD_BUNDLE_DIR "$<TARGET_FILE_DIR:${BINARY_NAME}>")
# Make the "install" step default, as it's required to run.
set(CMAKE_VS_INCLUDE_INSTALL_TO_DEFAULT_BUILD 1)
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
  set(CMAKE_INSTALL_PREFIX "${BUILD_BUNDLE_DIR}" CACHE PATH "..." FORCE)
endif()

set(INSTALL_BUNDLE_DATA_DIR "${CMAKE_INSTALL_PREFIX}/data")
set(INSTALL_BUNDLE_LIB_DIR "${CMAKE_INSTALL_PREFIX}")

install(TARGETS ${BINARY_NAME} RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime)

install(TARGETS moduo_update RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime)

install(TARGETS moduo_thumb RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_ICU_DATA_FILE}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

if(PLUGIN_BUNDLED_LIBRARIES)
  install(FILES "${PLUGIN_BUNDLED_LIBRARIES}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()

# Copy the native assets provided by the build.dart from all packages.
# 本项目没有任何包提供 hook/build.dart，Flutter 也就不会创建该目录；
# 加 OPTIONAL 避免 install 因源目录不存在而中断整个构建。
set(NATIVE_ASSETS_DIR "${PROJECT_BUILD_DIR}native_assets/windows/")
install(DIRECTORY "${NATIVE_ASSETS_DIR}"
   DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
   COMPONENT Runtime
   OPTIONAL)

# Fully re-copy the assets directory on each build to avoid having stale files
# from a previous install.
set(FLUTTER_ASSET_DIR_NAME "flutter_assets")
install(CODE "
  file(REMOVE_RECURSE \"${INSTALL_BUNDLE_DATA_DIR}/${FLUTTER_ASSET_DIR_NAME}\")
  " COMPONENT Runtime)
install(DIRECTORY "${PROJECT_BUILD_DIR}/${FLUTTER_ASSET_DIR_NAME}"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)

# ──── 摩多自带的下载器：qbittorrent-nox（另外编译的成品，二进制不进 git）────
# 编好的目录用 CMake 变量或环境变量 MODUO_QBT_NOX_DIR 指过来（README「构建」一节），拷到 exe 旁边的
# qbittorrent-nox\。没给或者目录里没有 qbittorrent-nox.exe 时构建照常通过，应用里显示「下载组件缺失」。
# 空白网页界面（浏览器打开它的 WebUI 端口时只看到空白页）随仓库带，一起拷进去。
if(NOT DEFINED MODUO_QBT_NOX_DIR AND DEFINED ENV{MODUO_QBT_NOX_DIR})
  set(MODUO_QBT_NOX_DIR "$ENV{MODUO_QBT_NOX_DIR}")
endif()
if(NOT DEFINED MODUO_QBT_NOX_DIR OR MODUO_QBT_NOX_DIR STREQUAL "")
  message(STATUS "没给 MODUO_QBT_NOX_DIR：这次构建不带下载器，应用里会显示「下载组件缺失」。")
elseif(EXISTS "${MODUO_QBT_NOX_DIR}/qbittorrent-nox.exe")
  install(DIRECTORY "${MODUO_QBT_NOX_DIR}/"
    DESTINATION "${CMAKE_INSTALL_PREFIX}/qbittorrent-nox"
    COMPONENT Runtime)
  install(DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/qbt-blank-ui/"
    DESTINATION "${CMAKE_INSTALL_PREFIX}/qbittorrent-nox/blank-ui"
    COMPONENT Runtime)
else()
  message(WARNING "没找到 qbittorrent-nox（MODUO_QBT_NOX_DIR=${MODUO_QBT_NOX_DIR}）：构建照常，应用里会显示「下载组件缺失」。")
endif()

# Install the AOT library on non-Debug builds only.
# 随包带 SQLite：sqflite_common_ffi 包里那份 sqlite3.dll，和开发构建、测试用的是同一版。
# 不带的话，发版构建会退到系统的 winsqlite3.dll（版本跟着 Windows 走）。lib/utils/mo_sqlite.dart 在 Windows 上
# 只加载 Moduo.exe 旁边这份。包的位置从 .dart_tool/package_config.json 读（pub 缓存因机器而异）。
set(MODUO_PKG_CONFIG_FILE "${CMAKE_CURRENT_SOURCE_DIR}/../.dart_tool/package_config.json")
set(MODUO_SQLITE3_DLL "")
if(EXISTS "${MODUO_PKG_CONFIG_FILE}")
  file(READ "${MODUO_PKG_CONFIG_FILE}" MODUO_PKG_CONFIG)
  string(JSON MODUO_PKG_COUNT LENGTH "${MODUO_PKG_CONFIG}" packages)
  math(EXPR MODUO_PKG_LAST "${MODUO_PKG_COUNT} - 1")
  foreach(MODUO_PKG_I RANGE ${MODUO_PKG_LAST})
    string(JSON MODUO_PKG_NAME GET "${MODUO_PKG_CONFIG}" packages ${MODUO_PKG_I} name)
    if(MODUO_PKG_NAME STREQUAL "sqflite_common_ffi")
      string(JSON MODUO_PKG_ROOT GET "${MODUO_PKG_CONFIG}" packages ${MODUO_PKG_I} rootUri)
      string(REGEX REPLACE "^file:///" "" MODUO_PKG_ROOT "${MODUO_PKG_ROOT}")
      string(REPLACE "%2B" "+" MODUO_PKG_ROOT "${MODUO_PKG_ROOT}")
      string(REPLACE "%20" " " MODUO_PKG_ROOT "${MODUO_PKG_ROOT}")
      set(MODUO_SQLITE3_DLL "${MODUO_PKG_ROOT}/lib/src/windows/sqlite3.dll")
    endif()
  endforeach()
endif()
if(MODUO_SQLITE3_DLL STREQUAL "" OR NOT EXISTS "${MODUO_SQLITE3_DLL}")
  message(FATAL_ERROR "没找到 sqflite_common_ffi 包里的 sqlite3.dll（${MODUO_SQLITE3_DLL}）：先 flutter pub get")
endif()
install(FILES "${MODUO_SQLITE3_DLL}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}" COMPONENT Runtime)

# 第三方组件的清单和许可证全文（仓库根目录的 THIRD_PARTY_LICENSES.md 和 licenses/），装到 exe 旁边。
install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/../THIRD_PARTY_LICENSES.md"
  DESTINATION "${CMAKE_INSTALL_PREFIX}" RENAME "THIRD_PARTY_LICENSES.txt" COMPONENT Runtime)
install(DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/../licenses/"
  DESTINATION "${CMAKE_INSTALL_PREFIX}/licenses" COMPONENT Runtime)

# 摩多带的 mpv 脚本（由 mpv 接管播放时用的 osc.lua，见 mpv-scripts/说明.md）
install(DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/mpv-scripts/"
  DESTINATION "${CMAKE_INSTALL_PREFIX}/mpv-scripts"
  COMPONENT Runtime
  FILES_MATCHING PATTERN "*.lua")
# uosc（默认的播放界面；MODUO_PLAYER_UI=osc 时换回 mpv-scripts/osc.lua，见 uosc/来源.md）
install(DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/uosc/"
  DESTINATION "${CMAKE_INSTALL_PREFIX}/uosc"
  COMPONENT Runtime)

install(FILES "${AOT_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  CONFIGURATIONS Profile;Release
  COMPONENT Runtime)

# ──── cpp_native: C++ → Dart FFI ────
set(NP_LIB_TYPE SHARED)  # Windows 使用 DLL
add_subdirectory("${CMAKE_CURRENT_SOURCE_DIR}/../cpp_native" cpp_native_build)

# 链接 nipaplay_native 到主可执行文件
add_dependencies(${BINARY_NAME} nipaplay_native)
target_link_libraries(${BINARY_NAME} PRIVATE nipaplay_native)

# 将 DLL 安装到与 exe 同目录（使用 install 而非 POST_BUILD，
# 因为 add_custom_command(TARGET) 不能跨目录使用）
install(FILES "$<TARGET_FILE:nipaplay_native>"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
