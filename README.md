# 摩多（Moduo）

番剧播放和追番的 Windows 桌面应用：本地和网络片库、BT 下载（内置 qBittorrent）、播放（mpv）。

*Moduo is a Windows desktop app for watching and tracking anime: local and network libraries, built-in BitTorrent downloads and an mpv-based player.*

还在开发中，没有正式版。

在线弹幕接入了弹弹play开放弹幕网络（[www.dandanplay.com](https://www.dandanplay.com)）。播放认出来的集时直接从那里取弹幕，只发送番剧的
Bangumi 条目号和弹弹play 的集编号；可以在 设置 › 弹幕 里关掉。用到的密钥不在仓库里，自己构建时要用自己申请的，填法见
[docs/dandanplay-app.sample.json](docs/dandanplay-app.sample.json)，放到 `%APPDATA%\moduo\dandanplay-app.json`。

## 许可证

- 摩多以 [AGPL-3.0](LICENSE) 发布。
- 摩多基于 [NipaPlay-Reload](https://github.com/AimesSoft/NipaPlay-Reload)（MIT），上游的许可声明和仓库里带的第三方代码见 [NOTICE](NOTICE)。
- 发版里带的第三方组件和许可证见 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)，许可证全文在 [licenses/](licenses/)，
  GPL / LGPL / MPL 部分的对应源码去哪拿见 [SOURCES.md](SOURCES.md)。

## 在 Windows 上构建

### 要装的

- Flutter 3.44.6（stable）
- Rust 1.93（MSVC 工具链，版本写在 `rust/rust-toolchain.toml`）
- Visual Studio 2022 的「使用 C++ 的桌面开发」
- Python 3（发版脚本用）；编安装包还要 Pillow 和 Inno Setup 6.7 以上

### 取源码

```
git clone --recurse-submodules <仓库地址>
```

`third_party/media-kit-upstream` 是子模块，Windows 构建要用。

### 外部二进制（不在仓库里）

| 什么 | 要不要 | 去哪拿 | 怎么给 |
|---|---|---|---|
| 带 Lua 的 libmpv | 必须 | shinchiro/mpv-winbuild-cmake 的发布 `20261111`，`mpv-dev-x86_64-v3-20261111-git-bcde6b93cc.7z` 里的 `libmpv-2.dll`（大小和 sha256 写在 `tool/release/build_release.py`） | `--libmpv <路径>` 或环境变量 `MODUO_LIBMPV` |
| qbittorrent-nox | 可选 | 单独的构建仓库编出的目录（里面有 `qbittorrent-nox.exe`）；不给时应用里显示「下载组件缺失」 | `--qbt-nox <目录>` 或环境变量 `MODUO_QBT_NOX_DIR` |

构建时还会自动下载这几样（都带校验）：media_kit 插件的 `mpv-dev-x86_64-20241021-git-0f78584.7z` 和 `ANGLE.7z`
（放在 `build\windows\x64\`）、audioplayers / permission_handler 插件用的 NuGet 包、手柄插件的 SDL3 3.2.8 源码包。
离线构建时：前两个先放进 `build\windows\x64\`，`nuget.exe` 放进 PATH 并预先装好 `Microsoft.Windows.ImplementationLibrary`，
SDL3 用环境变量 `MODUO_SDL3_ZIP` 指到本地的 `SDL3-3.2.8.zip`。

### 编

```
flutter pub get
python tool/release/build_release.py --libmpv <libmpv-2.dll> [--qbt-nox <qbittorrent-nox 目录>]
```

产物在 `build\windows\x64\runner\Release\`。不要直接用 `flutter build windows` 的结果：里面的 libmpv 是 media_kit
自带、没有 Lua 的那份，播放界面和按键会不工作。

### 测试

```
flutter analyze lib test tool
flutter test
```

### 安装包

```
python tool/release/make_installer.py --build-dir build\windows\x64\runner\Release --out <输出目录>
```

## 其他平台

仓库里还留着上游的 Android、iOS、macOS、Linux 和网页的平台目录，摩多现在只做 Windows，这些目录没有维护。
