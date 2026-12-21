<p align="center">
  <img src="docs/images/banner.webp" alt="摩多。所看过的，在追的，都有归处。夏风吹向晚，番话夜未央。">
</p>

<p align="center">
  <a href="#功能">功能</a> ·
  <a href="#现状">现状</a> ·
  <a href="docs/building.md">构建</a> ·
  <a href="#许可与来源">许可</a>
</p>

摩多是看番、追番用的桌面软件：整理本机和网络上的番剧文件，记下看到第几集，自带播放器、在线弹幕和 BT 下载。

*Moduo is a Windows desktop app for watching and tracking anime: local and network libraries, an mpv-based player with
danmaku, and a built-in BitTorrent client. The interface is in Simplified Chinese.*

<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/images/home-light.webp">
  <img src="docs/images/home.webp" alt="摩多的首页：继续观看和每日放送">
</picture>

## 功能

- **媒体库**：收纳本机文件夹、WebDAV、SMB 共享，以及另一台电脑上的摩多。从文件名里认出番剧与集数，配好封面和资料。
- **追番**：记录在看、想看、看过、搁置、抛弃，以及进度和评分；可以连接 Bangumi 同步。
- **找番**：首页有每日放送和本季新番，也可以按季度、类型、制作公司浏览。番剧页列出剧集、角色和关联作品。
- **播放**：由 mpv 播放，支持内封和外挂字幕、多音轨、倍速、选集，自动从上次的位置继续。
- **弹幕**：在线弹幕来自弹弹play开放弹幕网络，不用登录，也能加载本地弹幕文件。可以调整字号、透明度、位置、速度和屏蔽词。
- **订阅与下载**：内置 BT 下载工具（qBittorrent）。订阅后，新的一集会自动下载并加入媒体库，下载完成后默认继续做种。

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

摩多仍在开发，还没有正式版和公开的安装包，可以[自行构建](docs/building.md)。

- 系统：Windows 10 / 11，64 位，处理器支持 AVX2。
- 问题与建议，请写在 [Issues](https://github.com/moduo-ani/moduo/issues)。

## 联网

- 番剧资料与封面取自摩多服务（[moduo-server](https://github.com/moduo-ani/moduo-server)），源头是 [Bangumi 番组计划](https://bgm.tv)。
- 在线弹幕取自弹弹play开放弹幕网络（[www.dandanplay.com](https://www.dandanplay.com)）。播放已认出的剧集时，直接向其请求弹幕，只发送番剧的 Bangumi 条目号和弹弹play 的集编号；可以在 设置 › 弹幕 中关闭。

## 许可与来源

- 摩多以 [AGPL-3.0](LICENSE) 开源。
- 摩多基于 [NipaPlay-Reload](https://github.com/AimesSoft/NipaPlay-Reload)（MIT）改写，感谢原项目。上游的许可声明与仓库内的第三方代码，见 [NOTICE](NOTICE)。
- 随发行版附带的第三方组件与许可证，见 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)；许可证全文收在 [licenses/](licenses/)；GPL / LGPL / MPL 部分的对应源码从何处取得，见 [SOURCES.md](SOURCES.md)。

## 开发

构建、测试和打包见 [docs/building.md](docs/building.md)。服务端在 [moduo-server](https://github.com/moduo-ani/moduo-server)；随附的 qBittorrent 由 [qbittorrent-nox-windows](https://github.com/moduo-ani/qbittorrent-nox-windows) 编译。
