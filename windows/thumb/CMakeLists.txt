# moduo-thumb.exe：做缩略图用的无界面播放器（见 moduo_thumb.cpp 开头）。进度条悬停缩略图（thumbfast 把它当 mpv 起）
# 和来源目录的视频截图都用它。链接随包的 libmpv-2.dll（和 Moduo.exe 同一份导入库、头文件），CRT 静态链接。
# 构建后和 Moduo.exe 放在一起。
cmake_minimum_required(VERSION 3.14)
project(moduo_thumb LANGUAGES CXX)

# 顶层 project() 时 CMP0091 还是旧行为，运行库开关写在 CMAKE_CXX_FLAGS_<配置> 里：只在这个目录里把 /MD 换成 /MT
foreach(flag_var CMAKE_CXX_FLAGS CMAKE_CXX_FLAGS_DEBUG CMAKE_CXX_FLAGS_PROFILE CMAKE_CXX_FLAGS_RELEASE
        CMAKE_CXX_FLAGS_MINSIZEREL CMAKE_CXX_FLAGS_RELWITHDEBINFO)
  if(DEFINED ${flag_var})
    string(REPLACE "/MDd" "/MTd" ${flag_var} "${${flag_var}}")
    string(REPLACE "/MD" "/MT" ${flag_var} "${${flag_var}}")
  endif()
endforeach()

add_executable(moduo_thumb WIN32
  "moduo_thumb.cpp"
  "moduo_thumb.rc"
  "moduo-thumb.exe.manifest"
)
set_target_properties(moduo_thumb PROPERTIES
  OUTPUT_NAME "moduo-thumb"
  MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>"
)
apply_standard_settings(moduo_thumb)
target_compile_options(moduo_thumb PRIVATE /utf-8)
target_compile_definitions(moduo_thumb PRIVATE
  "NOMINMAX"
  "FLUTTER_VERSION=\"${FLUTTER_VERSION}\""
  "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}"
  "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}"
  "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}"
  "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}"
)
target_include_directories(moduo_thumb PRIVATE "${CMAKE_BINARY_DIR}/libmpv/include")
target_link_libraries(moduo_thumb PRIVATE "${CMAKE_BINARY_DIR}/libmpv/libmpv.dll.a" shell32)
target_link_options(moduo_thumb PRIVATE
  $<$<CONFIG:Release>:/OPT:REF>
  $<$<CONFIG:Release>:/OPT:ICF>
)
