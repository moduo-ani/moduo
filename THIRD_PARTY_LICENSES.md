# 第三方组件和许可证 / Third-party components and licenses

摩多（Moduo）以 AGPL-3.0 发布（`LICENSE`），基于 NipaPlay-Reload（MIT，见 `NOTICE`）。
下面是 Windows 发版里带的第三方组件。许可证全文和各组件的声明在 `licenses/`（发版目录里同名文件夹）；
对应源码去哪拿见 `SOURCES.md`。发版目录里这份文件叫 `THIRD_PARTY_LICENSES.txt`。

Moduo is licensed under AGPL-3.0. Full license texts and notices: `licenses/`. Corresponding source: `SOURCES.md`.

## 播放 / Playback

| 组件 | 在发版目录里 | 版本 / 来源 | 许可证 | 声明、全文 |
|---|---|---|---|---|
| mpv（libmpv） | `libmpv-2.dll` | mpv v0.42.0-38-gbcde6b93c；shinchiro/mpv-winbuild-cmake 发布 `20261111` 的 `mpv-dev-x86_64-v3-20261111-git-bcde6b93cc.7z` | GPL 构建（含 x264、x265、OpenSSL），按 GPL-3.0-or-later | `licenses/texts/GPL-3.0.txt`、`GPL-2.0.txt` |
| FFmpeg 及 libmpv 里静态链接的其他库 | 同上 | FFmpeg N-128766-gcd4e96eb3；其余见 shinchiro 那次构建 | FFmpeg 为 GPL；其他库为 GPL / LGPL / 宽松许可，各自不同 | 同上；完整的依赖清单见 `SOURCES.md` |
| osc.lua（摩多改过） | `mpv-scripts\osc.lua` | 取自上面那份 libmpv 内置的 `player/lua/osc.lua`，改动见 `windows/mpv-scripts/说明.md` | 按 mpv 的 GPL-2.0-or-later | `licenses/texts/GPL-2.0.txt` |
| uosc（摩多改过） | `uosc\` | 5.13.0（tomasklaen/uosc），改动带日期列在 `windows/uosc/来源.md` | LGPL-2.1（整个目录，`scripts\thumbfast.lua` 除外） | `uosc\LICENSE.LGPL` |
| thumbfast（没改） | `uosc\scripts\thumbfast.lua` | po5/thumbfast 提交 3b02f84d（2026-11-25），来源和校验值见 `windows/uosc/来源.md` | MPL-2.0 | `licenses/components/thumbfast-MPL-2.0.txt` |
| uosc 图标字体（Material Icons Round） | `uosc\fonts\uosc_icons.otf`；也打进 `data\flutter_assets` | Copyright 2019 Google LLC | Apache-2.0 / CC BY 4.0 | `uosc\LICENSE-Apache-2.0.txt`、`uosc\LICENSE-CC-BY-4.0.txt`、`windows/uosc/图标署名.md` |
| ANGLE | `libEGL.dll`、`libGLESv2.dll` | alexmercerind/flutter-windows-ANGLE-OpenGL-ES v1.0.1（ANGLE 2.1.18844） | BSD-3-Clause | `licenses/components/ANGLE-BSD-3-Clause.txt` |
| SwiftShader | `vk_swiftshader.dll` | 同一个包，5.0.0 | Apache-2.0 | `licenses/texts/Apache-2.0.txt` |
| Vulkan Loader | `vulkan-1.dll` | 同一个包 | Apache-2.0 | `licenses/texts/Apache-2.0.txt` |
| zlib | `zlib.dll` | 同一个包 | Zlib | `licenses/components/zlib.txt` |
| d3dcompiler_47.dll | `d3dcompiler_47.dll` | 同一个包，10.0.20348.1（Windows SDK） | 微软可再发行文件，**不在 AGPL 授权范围内** | — |

## 下载器 / Downloader

| 组件 | 在发版目录里 | 版本 / 来源 | 许可证 | 声明、全文 |
|---|---|---|---|---|
| qBittorrent（无界面版，另外编译） | `qbittorrent-nox\qbittorrent-nox.exe` | 5.3.0（`release-5.3.0`，9213075d），没改代码 | 源码 GPL-2.0-or-later，二进制 GPL-3.0-or-later，附 OpenSSL 例外 | `qbittorrent-nox\licenses\COPYING*` |
| libtorrent（静态） | 同上 | 2.1.2（v2.1.2，6da363d2） | BSD-3-Clause | `qbittorrent-nox\licenses\libtorrent-LICENSE.txt` |
| libdatachannel、libjuice（静态，libtorrent 的 WebTorrent 支持） | 同上 | 0.24.1 及其子模块 | MPL-2.0 | `licenses/components/qbittorrent-nox-extra/` |
| usrsctp、plog、nlohmann/json、try_signal（静态 / 头文件） | 同上 | libtorrent 2.1.2 的子模块 | BSD-3-Clause / MIT | `licenses/components/qbittorrent-nox-extra/` |
| Lua、LuaBridge3、expected-lite（qBittorrent 自带） | 同上 | Lua 5.5.0 | MIT / MIT / BSL-1.0 | `licenses/components/qbittorrent-nox-extra/` |
| Qt（qtbase） | `qbittorrent-nox\Qt6*.dll`、`plugins\` | 6.10.3 官方预编译 | LGPL-3.0（动态链接，可替换） | `qbittorrent-nox\licenses\qt\` |
| OpenSSL（静态） | `qbittorrent-nox.exe` | 3.6.5（vcpkg） | Apache-2.0 | `qbittorrent-nox\licenses\openssl-copyright.txt` |
| zlib（静态） | 同上 | 1.3.2（vcpkg） | Zlib | `qbittorrent-nox\licenses\zlib-copyright.txt` |
| Boost（头文件） | 同上 | 1.91.0 | BSL-1.0 | `qbittorrent-nox\licenses\boost-LICENSE_1_0.txt` |
| PeerBanHelper、Eclipse Temurin JRE | **不随包**；用户在摩多里打开反吸血时从各自的官方发布处下载 | PeerBanHelper 9.5.5、Temurin 25.0.5+8 | GPL-3.0 / GPL-2.0 + Classpath Exception | 由各自的发布包带 |

## 应用本体用到的 / Used by the app itself

| 组件 | 在发版目录里 | 版本 / 来源 | 许可证 | 声明、全文 |
|---|---|---|---|---|
| Flutter 引擎（含 ICU、Skia 等） | `flutter_windows.dll`、`data\icudtl.dat` | Flutter 3.44.6 | BSD-3-Clause 等 | `data\flutter_assets\NOTICES.Z`（摩多里「设置 › 关于摩多 › 开源许可」可看） |
| Dart 包（pub，约 240 个） | `data\app.so`、各 `*_plugin.dll` | 见 `pubspec.lock` | 多为 BSD-3 / MIT / Apache-2.0；enough_convert、erika_flutter、dbus、upower 为 MPL-2.0 | `data\flutter_assets\NOTICES.Z` |
| universal_gamepad（手柄） | `universal_gamepad_plugin.dll` | 拷进 `third_party/universal_gamepad`（makabaka11/universal_gamepad 26e2c8a8） | GPL-3.0 | `licenses/components/universal_gamepad-GPL-3.0.txt` |
| SDL3（静态，手柄插件用） | 同上 | 3.2.8 | Zlib | `licenses/components/SDL3-zlib.txt` |
| Rust crate（约 350 个） | `rust_lib_nipaplay.dll` | 见 `rust/Cargo.lock` | 多为 MIT / Apache-2.0；另有 Unicode-3.0、ISC、Zlib、BSD、CDLA-Permissive-2.0；option-ext 为 MPL-2.0 | `licenses/rust-crates.txt` |
| libsmb2（静态） | `nipaplay_smb2.dll` | sahlberg/libsmb2 d2c69861，源码在 `packages/nipaplay_smb2/third_party/libsmb2` | LGPL-2.1-or-later（`lib/`、`include/`）；其中 md4c.c 实现了 RSA Data Security, Inc. MD4 Message-Digest Algorithm | `licenses/components/libsmb2-COPYING.txt`、`licenses/texts/LGPL-2.1.txt` |
| pugixml、RapidJSON | `nipaplay_native.dll` | 源码在 `cpp_native/third_party/` | MIT（RapidJSON 内含 BSD-3 的 msinttypes） | `licenses/components/pugixml-MIT.txt`、`rapidjson.txt` |
| QuickJS | `quickjs_c_bridge.dll` | flutter_js 0.8.7 自带的预编译件（QuickJS 2021-03-27） | MIT | `licenses/components/QuickJS-MIT.txt`、`flutter_js-MIT.txt` |
| SQLite | `sqlite3.dll` | 3.50.1，取自 sqflite_common_ffi 2.3.7+1 | 公有领域 | — |
| Droid Sans Fallback | `data\flutter_assets\assets\subfont.ttf`；也嵌进 `rust_lib_nipaplay.dll` | 2.56，Digitized data copyright Google Corporation © 2006 | Apache-2.0 | `licenses/texts/Apache-2.0.txt`、`assets/FONTS.md` |
| Noto Sans Yi / Georgian / Lao | 嵌进 `rust_lib_nipaplay.dll` | Copyright 2017 Google Inc. / 2019 Google LLC | OFL-1.1 | `licenses/texts/OFL-1.1.txt`、`rust/assets/next2_fonts/OFL.txt` |
| Material Icons | `data\flutter_assets\fonts\MaterialIcons-Regular.otf` | Flutter SDK 自带，Copyright 2019 Google LLC | CC BY 4.0（Flutter 附的那一份）/ Apache-2.0 | `licenses/components/Material-Icons-CC-BY-4.0.txt` |
| bangumi-data 节选 | `data\flutter_assets\assets\moduo\bangumi_data_mikan.json` | bangumi-data | CC BY 4.0 | 署名在「关于摩多」 |
| Anime4K 着色器 | `data\flutter_assets\assets\shaders\anime4k\` | bloc97 | MIT（文件头） | 文件头 |
| hls.js | `data\flutter_assets\packages\media_kit\assets\web\hls1.4.10.js` | 1.4.10（只在网页端用） | Apache-2.0 | `licenses/texts/Apache-2.0.txt` |
| MSVC 运行库 | 静态链接进 `moduo-update.exe`；其余程序动态链接、不随包 | Visual Studio 2022 | 微软可再发行代码；按 GPL / AGPL 的「系统库」例外处理 | — |

## 构建时自动下载、不进发版目录的 / Downloaded at build time, not shipped as such

- media-kit/libmpv-win32-video-cmake 的 `mpv-dev-x86_64-20241021-git-0f78584.7z`（media_kit 插件编译用；发版时换成上面那份 libmpv）。
- NuGet 的 `nuget.exe` 和 `Microsoft.Windows.ImplementationLibrary`（MIT，只用头文件，audioplayers、permission_handler 插件编译用）。
- SDL3 3.2.8 源码包（手柄插件编译用，见上）。

## 安装包 / Installer

安装程序由 Inno Setup 6 编出来（Inno Setup 自己的宽松许可证，安装程序可以自由分发）；
`windows/installer/ChineseSimplified.isl` 照 Inno Setup 6.7.4 的 `Default.isl` 译写。
