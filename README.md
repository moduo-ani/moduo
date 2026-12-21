<p align="center">
  <img src="docs/images/banner.webp" alt="摩多，Windows 上的番剧应用。所看过的，在追的，都有归处。">
</p>

<p align="center">
  <a href="#功能">功能</a> ·
  <a href="#现状">现状</a> ·
  <a href="docs/building.md">构建</a> ·
  <a href="#许可与来源">许可</a>
</p>

硬盘里的，网络上的，都收在一处；看到哪一集，摩多替你记着。播放、弹幕、追番与下载，也都在同一个窗口里。

*Moduo is a Windows desktop app for watching and tracking anime: local and network libraries, an mpv-based player with
danmaku, and a built-in BitTorrent client. The interface is in Simplified Chinese.*

<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/images/home-light.webp">
  <img src="docs/images/home.webp" alt="摩多的首页：继续观看和每日放送">
</picture>

## 功能

- **媒体库**：收纳本机文件夹、WebDAV、SMB 共享，以及另一台电脑上的摩多。从文件名里认出番剧与集数，配好封面和资料。
- **追番**：在看、想看、看过、搁置、抛弃，看到第几集，打了几分，一一记下。可以连接 Bangumi 同步。
- **找番**：今天放送什么，这一季有哪些新番，打开便知；也可以按季度、类型、制作公司浏览。剧集、角色与关联作品，都在番剧页里。
- **播放**：由 mpv 播放，支持内封与外挂字幕、多音轨、倍速和选集。上次停在哪里，便从哪里接着看。
- **弹幕**：在线弹幕来自弹弹play开放弹幕网络，无需登录；本地弹幕文件同样可用。字号、透明度、位置、速度与屏蔽词，均可调整。
- **订阅与下载**：内置 BT 下载工具（qBittorrent）。订阅之后，新的一集自动下载、自动入库；下载完成，默认继续做种。

<table>
  <tr>
    <td width="50%"><img src="docs/images/library.webp" alt="媒体库概览"></td>
    <td width="50%"><img src="docs/images/series.webp" alt="番剧页"></td>
  </tr>
  <tr>
    <td>媒体库</td>
    <td>番剧页</td>
  </tr>
</table>

<img src="docs/images/player.webp" alt="播放和弹幕">

<sub>截图中的番剧资料来自 Bangumi 番组计划，弹幕以色条示意；封面与画面的版权归各作品的权利人所有，此处仅作界面展示。</sub>

## 现状

摩多仍在开发，尚无正式版，安装包也未公开。想先睹为快，可以[自行构建](docs/building.md)。

- 系统：Windows 10 / 11，64 位，处理器支持 AVX2。
- 问题与建议，请写在 [Issues](https://github.com/moduo-ani/moduo/issues)。

## 联网

- 番剧资料与封面取自摩多服务（[moduo-server](https://github.com/moduo-ani/moduo-server)），源头是 [Bangumi 番组计划](https://bgm.tv)。
- 在线弹幕取自弹弹play开放弹幕网络（[www.dandanplay.com](https://www.dandanplay.com)）。播放已认出的剧集时，直接向其请求弹幕，只发送番剧的 Bangumi 条目号和弹弹play 的集编号；可以在 设置 › 弹幕 中关闭。

## 许可与来源

- 摩多以 [AGPL-3.0](LICENSE) 开源。
- 摩多基于 [NipaPlay-Reload](https://github.com/AimesSoft/NipaPlay-Reload)（MIT）改写而来，谨此致谢。上游的许可声明与仓库内的第三方代码，见 [NOTICE](NOTICE)。
- 随发行版附带的第三方组件与许可证，见 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)；许可证全文收在 [licenses/](licenses/)；GPL / LGPL / MPL 部分的对应源码从何处取得，见 [SOURCES.md](SOURCES.md)。

## 开发

构建、测试与打包的办法，见 [docs/building.md](docs/building.md)。服务端在 [moduo-server](https://github.com/moduo-ani/moduo-server)；随附的 qBittorrent，由 [qbittorrent-nox-windows](https://github.com/moduo-ani/qbittorrent-nox-windows) 编译而成。
