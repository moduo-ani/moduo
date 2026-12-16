# moduo-update.exe：摩多自己的更新程序（见 moduo_update.cpp 开头）。
# 只用 Win32（ws2_32、bcrypt、shell32、user32 都是系统自带），CRT 静态链接：不要 VC++ 运行库，单独拷出去也能跑
# （安装、卸载时 Inno 把它解到临时目录去跑）。构建后和 Moduo.exe 放在一起。
cmake_minimum_required(VERSION 3.14)
project(moduo_update LANGUAGES CXX)

# 顶层 project() 时 CMP0091 还是旧行为，运行库开关写在 CMAKE_CXX_FLAGS_<配置> 里：只在这个目录里把 /MD 换成 /MT
foreach(flag_var CMAKE_CXX_FLAGS CMAKE_CXX_FLAGS_DEBUG CMAKE_CXX_FLAGS_PROFILE CMAKE_CXX_FLAGS_RELEASE
        CMAKE_CXX_FLAGS_MINSIZEREL CMAKE_CXX_FLAGS_RELWITHDEBINFO)
  if(DEFINED ${flag_var})
    string(REPLACE "/MDd" "/MTd" ${flag_var} "${${flag_var}}")
    string(REPLACE "/MD" "/MT" ${flag_var} "${${flag_var}}")
  endif()
endforeach()

add_executable(moduo_update WIN32
  "moduo_update.cpp"
  "moduo_update.rc"
  "moduo-update.exe.manifest"
)
set_target_properties(moduo_update PROPERTIES
  OUTPUT_NAME "moduo-update"
  MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>"
)
apply_standard_settings(moduo_update)
target_compile_options(moduo_update PRIVATE /utf-8)
target_compile_definitions(moduo_update PRIVATE
  "FLUTTER_VERSION=\"${FLUTTER_VERSION}\""
  "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}"
  "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}"
  "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}"
  "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}"
)
target_link_libraries(moduo_update PRIVATE ws2_32 bcrypt shell32 user32)
target_link_options(moduo_update PRIVATE
  $<$<CONFIG:Release>:/OPT:REF>
  $<$<CONFIG:Release>:/OPT:ICF>
)
