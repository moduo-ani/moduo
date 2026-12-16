# 对应源码 / Corresponding source

摩多的发版里带了 GPL、LGPL、MPL 授权的二进制组件。这些组件的对应源码按下面找；摩多发布某个版本的二进制期间，
这里列的源码都要能拿到。版本号以发版目录里的文件为准（libmpv 的大小、sha256 写在 `tool/release/build_release.py`）。

Moduo ships binaries covered by GPL, LGPL and MPL. Their corresponding source is listed below and stays available for as
long as the matching Moduo binaries are offered.

## 摩多本体 / Moduo

- 本仓库对应的标签或提交。构建办法见 `README.md`。
- 仓库里以源码形式带的第三方代码（`packages/`、`third_party/`、`cpp_native/third_party/`、`rust/third_party/`、
  `windows/uosc/`、`windows/mpv-scripts/`）都在仓库里，许可证见各目录和 `NOTICE`。

## libmpv（mpv + FFmpeg 及静态依赖，GPL）

- 二进制：shinchiro/mpv-winbuild-cmake 的发布 `20261111`，文件 `mpv-dev-x86_64-v3-20261111-git-bcde6b93cc.7z`
  （33,056,349 字节，sha256 `19d9bb4c5f8249f48c2413a0b7c473116552b8cf55404a67a5a568b2d8b09bcb`），取里面的 `libmpv-2.dll`。
- 源码：
  - mpv：https://github.com/mpv-player/mpv 提交 `bcde6b93c`（v0.42.0-38）。
  - FFmpeg：git 快照 `N-128766-gcd4e96eb3`（https://git.ffmpeg.org/ffmpeg.git 提交 `cd4e96eb3`）。
  - 构建脚本和其余静态依赖的版本：https://github.com/shinchiro/mpv-winbuild-cmake 生成 `20261111` 那次构建的提交。
- 已备好的源码包（发版时和二进制放在一起提供；都是官方仓库的提交或标签归档，sha256 是 2026-12-16 下载的那一份）：

  | 源码 | 地址 | 字节 | sha256 |
  |---|---|---|---|
  | mpv `bcde6b93c` | https://github.com/mpv-player/mpv/archive/bcde6b93cca4d128d84e1a60d1a6db2cd81c889e.tar.gz | 7,522,816 | `d87d17a4a6fde0c963db1425cae6d4b413788bb935353d3cfedb376acd15cd5f` |
  | FFmpeg `cd4e96eb3` | https://github.com/FFmpeg/FFmpeg/archive/cd4e96eb314630788b7ff2f9820c395788c023e2.tar.gz | 18,170,864 | `e3976ef0636e9c12d68c193abc4898ab50f05be3a4996026abc60c18be7447d4` |
  | 构建脚本 `20261111`（提交 `bda10a28`） | https://github.com/shinchiro/mpv-winbuild-cmake/archive/refs/tags/20261111.tar.gz | 82,200 | `b7319ade51d400a6c5d1c2be63d2bbb438c338bbcbec448d3f28c51e694df630` |

- **还缺**：构建脚本里约 60 个静态依赖是构建时取各自仓库分支上最新的代码（没有钉版本），那次构建用的确切源码从上游拼不出来。
  正式发版前要么改用自己编、依赖都钉版本的 libmpv，要么换一个能给出全部对应源码的构建。

## qbittorrent-nox（GPL / LGPL / MPL）

摩多带的无界面 qBittorrent 用单独的构建仓库编（构建脚本、vcpkg triplet、说明；没有改上游代码），用到的源码：

| 源码 | 版本 |
|---|---|
| qBittorrent | 5.3.0，标签 `release-5.3.0`（9213075d） |
| libtorrent（含全部子模块：libdatachannel 0.24.1 及其 deps、usrsctp、libjuice、plog、json、try_signal） | 2.1.2，标签 `v2.1.2`（6da363d2） |
| Boost | 1.91.0（`boost_1_91_0.tar.gz`） |
| Qt qtbase | 6.10.3（`qtbase-everywhere-src-6.10.3.tar.xz`；二进制用的是官方预编译） |
| OpenSSL | 3.6.5（vcpkg 2026.10.16 / 9eec002d 的端口和补丁） |
| zlib | 1.3.2（同一个 vcpkg 端口） |
| vcpkg | 2026.10.16（9eec002d） |

- OpenSSL、zlib 的源码包（vcpkg 端口编的就是这两个包，SHA-512 和端口里写的一致；sha256 是 2026-12-16 下载的那一份）：

  | 源码 | 地址 | 字节 | sha256 |
  |---|---|---|---|
  | OpenSSL 3.6.5 | https://github.com/openssl/openssl/archive/openssl-3.6.5.tar.gz | 55,261,814 | `f3091b7ccb41a11d877b7406b7afc9dd9c5003d299c6bb33cff882127bc06c91` |
  | zlib 1.3.2 | https://github.com/madler/zlib/archive/v1.3.2.tar.gz | 1,566,911 | `b99a0b86c0ba9360ec7e78c4f1e43b1cbdf1e6936c8fa0f6835c0cd694a495a1` |

- 构建仓库公开后在这里写上地址。

## 其他 / Others

| 组件 | 许可证 | 源码 |
|---|---|---|
| universal_gamepad | GPL-3.0 | 本仓库 `third_party/universal_gamepad`（原仓库 makabaka11/universal_gamepad 提交 26e2c8a8） |
| SDL3（手柄插件静态链接） | Zlib | https://github.com/libsdl-org/SDL/releases/tag/release-3.2.8（`SDL3-3.2.8.zip`，sha256 写在插件的 `windows/CMakeLists.txt`） |
| libsmb2 | LGPL-2.1-or-later | 本仓库 `packages/nipaplay_smb2/third_party/libsmb2`（sahlberg/libsmb2 提交 d2c69861）；`nipaplay_smb2.dll` 可以从本仓库单独重编替换 |
| uosc | LGPL-2.1 | 发版目录里的 `uosc\` 就是源码；本仓库 `windows/uosc`；上游 tomasklaen/uosc 5.13.0 |
| thumbfast（没改） | MPL-2.0 | 发版目录里的 `uosc\scripts\thumbfast.lua` 就是源码（和上游逐字节相同）；本仓库 `windows/uosc/scripts/thumbfast.lua`；上游 https://github.com/po5/thumbfast 提交 3b02f84d6f1fd2fd94110357e06b989883420a8c |
| osc.lua | GPL-2.0-or-later | 发版目录里的 `mpv-scripts\osc.lua` 就是源码；本仓库 `windows/mpv-scripts` |
| enough_convert 1.6.0、dbus 0.7.14、upower 0.7.0 | MPL-2.0 | https://pub.dev 上对应版本的包 |
| erika_flutter 0.3.2（改过的拷贝） | MPL-2.0 | 本仓库 `packages/erika_flutter` |
| option-ext 0.2.0 | MPL-2.0 | https://crates.io/crates/option-ext/0.2.0 |
| PeerBanHelper、Eclipse Temurin JRE | GPL-3.0 / GPL-2.0 + Classpath Exception | 摩多不分发，用户在摩多里打开反吸血时从各自的官方发布处下载；源码见 PBH-BTN/PeerBanHelper 和 adoptium |
