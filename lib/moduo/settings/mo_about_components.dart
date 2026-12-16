import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show LicenseEntry, LicenseParagraph, LicenseRegistry;
import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_anti_leech.dart';
import 'package:nipaplay/moduo/download/components/mo_component_manifest.dart' show moBundledQbitVersion;
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/settings/mo_open_source_licenses.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart' show moContentPaddingX;
import 'package:nipaplay/moduo/theme/mo_theme.dart' show MoThemeContext;
import 'package:nipaplay/moduo/theme/mo_tokens.dart' show MoFont, MoRadius, MoSize, MoSpace, MoText;
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:url_launcher/url_launcher.dart';

export 'package:nipaplay/moduo/download/components/mo_component_manifest.dart' show moBundledQbitVersion;

/// 关于摩多里的一个组件（12.18「关于摩多里的『内置的组件』」）。
@immutable
class MoComponent {
  const MoComponent(this.name, this.purpose, {this.licenseFile, required this.licenseUrl, required this.sourceUrl});

  final String name;

  /// 第二行：它管什么和版本。
  final String purpose;

  /// exe 旁边的许可证文件（相对路径）；不在时打开 [licenseUrl]。
  final String? licenseFile;
  final String licenseUrl;
  final String sourceUrl;
}

abstract final class MoAboutComponentsText {
  static const group = '内置的组件';
  static const license = '许可证';
  static const source = '源码';
  static const all = '全部组件和许可证';
  static const back = '关于摩多';
  static const allTitle = '全部组件和许可证';
  static const allLead = '摩多带的、或开启功能时另外下载的开源组件';
  static String download(String version) => '下载和做种 · $version';
  static const pbh = '反吸血 · 开启时另外下载';
  static String pbhVersion(String v) => '反吸血 · $v';
  static String jre(String v) => '反吸血用的 Java 运行时 · $v';
  static const play = '播放';
  static const ui = '播放界面 · 5.13.0';
  static const thumbs = '进度条缩略图';
  static const webTorrent = 'WebTorrent 连接 · 0.24.1';
  static const licenses = '许可证全文';
  static const licensesDescription = '上面这些和摩多用到的其他开源库';
  static String licensesLead(String? version) =>
      version == null || version.isEmpty ? '摩多用到的全部开源组件' : '摩多 $version 用到的全部开源组件';
  static const licensesLoading = '正在读取…';
  static const licensesFailed = '读取失败';
  static const licensesEmpty = '没有找到许可证';
}

/// 先列的三个：qBittorrent、PeerBanHelper、libmpv。PeerBanHelper 下载了以后写版本（[pbhVersion]）。
List<MoComponent> moMainComponents(String qbitVersion, {String? pbhVersion}) => [
      MoComponent('qBittorrent', MoAboutComponentsText.download(qbitVersion),
          licenseFile: r'qbittorrent-nox\licenses\COPYING',
          licenseUrl: 'https://github.com/qbittorrent/qBittorrent/blob/release-$moBundledQbitVersion/COPYING',
          sourceUrl: 'https://github.com/qbittorrent/qBittorrent/tree/release-$moBundledQbitVersion'),
      MoComponent('PeerBanHelper', pbhVersion == null ? MoAboutComponentsText.pbh : MoAboutComponentsText.pbhVersion(pbhVersion),
          licenseUrl: 'https://github.com/PBH-BTN/PeerBanHelper/blob/v9.5.5/LICENSE',
          sourceUrl: 'https://github.com/PBH-BTN/PeerBanHelper/tree/v9.5.5'),
      const MoComponent('libmpv', MoAboutComponentsText.play,
          licenseFile: r'licenses\texts\GPL-3.0.txt',
          licenseUrl: 'https://github.com/mpv-player/mpv/blob/bcde6b93c/Copyright',
          sourceUrl: 'https://github.com/mpv-player/mpv/tree/bcde6b93c'),
    ];

/// 「全部组件和许可证」里其余的（下载器用到的库）。
const List<MoComponent> moOtherComponents = [
  MoComponent('uosc', MoAboutComponentsText.ui,
      licenseFile: r'uosc\LICENSE.LGPL',
      licenseUrl: 'https://github.com/tomasklaen/uosc/blob/5.13.0/LICENSE.LGPL',
      sourceUrl: 'https://github.com/tomasklaen/uosc/tree/5.13.0'),
  MoComponent('thumbfast', MoAboutComponentsText.thumbs,
      licenseFile: r'licenses\components\thumbfast-MPL-2.0.txt',
      licenseUrl: 'https://github.com/po5/thumbfast/blob/3b02f84d6f1fd2fd94110357e06b989883420a8c/LICENSE',
      sourceUrl: 'https://github.com/po5/thumbfast/tree/3b02f84d6f1fd2fd94110357e06b989883420a8c'),
  MoComponent('libtorrent', 'BitTorrent 协议 · 2.1.2',
      licenseFile: r'qbittorrent-nox\licenses\libtorrent-LICENSE.txt',
      licenseUrl: 'https://github.com/arvidn/libtorrent/blob/v2.1.2/LICENSE',
      sourceUrl: 'https://github.com/arvidn/libtorrent/tree/v2.1.2'),
  MoComponent('libdatachannel', MoAboutComponentsText.webTorrent,
      licenseFile: r'licenses\components\qbittorrent-nox-extra\libdatachannel-MPL-2.0.txt',
      licenseUrl: 'https://github.com/paullouisageneau/libdatachannel/blob/v0.24.1/LICENSE',
      sourceUrl: 'https://github.com/paullouisageneau/libdatachannel/tree/v0.24.1'),
  MoComponent('Qt', '下载器用的基础库 · 6.10.3',
      licenseFile: r'qbittorrent-nox\licenses\qt\LGPL-3.0-only.txt',
      licenseUrl: 'https://doc.qt.io/qt-6/lgpl.html',
      sourceUrl: 'https://download.qt.io/official_releases/qt/6.10/6.10.3/submodules/'),
  MoComponent('OpenSSL', '加密 · 3.6.5',
      licenseFile: r'qbittorrent-nox\licenses\openssl-copyright.txt',
      licenseUrl: 'https://github.com/openssl/openssl/blob/master/LICENSE.txt',
      sourceUrl: 'https://github.com/openssl/openssl'),
  MoComponent('Boost', 'C++ 库 · 1.91.0',
      licenseFile: r'qbittorrent-nox\licenses\boost-LICENSE_1_0.txt',
      licenseUrl: 'https://www.boost.org/LICENSE_1_0.txt',
      sourceUrl: 'https://www.boost.org/releases/1.91.0/'),
  MoComponent('zlib', '压缩 · 1.3.2',
      licenseFile: r'qbittorrent-nox\licenses\zlib-copyright.txt',
      licenseUrl: 'https://zlib.net/zlib_license.html',
      sourceUrl: 'https://zlib.net/'),
];

/// 反吸血下载了以后还有 Java 运行时（Eclipse Temurin）。
List<MoComponent> moAntiLeechComponents(String? jreVersion) => [
      if (jreVersion != null)
        MoComponent('Eclipse Temurin', MoAboutComponentsText.jre(jreVersion),
            licenseUrl: 'https://openjdk.org/legal/gplv2+ce.html', sourceUrl: 'https://github.com/adoptium/temurin-build'),
    ];

/// 打开许可证：exe 旁边有文件就打开文件，没有就打开网页。
Future<void> moOpenLicense(MoComponent c) async {
  final rel = c.licenseFile;
  if (rel != null) {
    final f = File('${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}$rel');
    if (f.existsSync()) {
      await launchUrl(Uri.file(f.path));
      return;
    }
  }
  await launchUrl(Uri.parse(c.licenseUrl), mode: LaunchMode.externalApplication);
}

/// 一个组件一行：名字，第二行写它管什么和版本，行尾「许可证」「源码」两个幽灵键。
class MoComponentRow extends StatelessWidget {
  const MoComponentRow(this.component, {super.key});
  final MoComponent component;

  @override
  Widget build(BuildContext context) => MoSetRow(
        key: ValueKey('mo-about-component-${component.name}'),
        title: component.name,
        description: component.purpose,
        trailing: MoSetControls(children: [
          MoButton(
            label: MoAboutComponentsText.license,
            kind: MoButtonKind.ghost,
            small: true,
            onTap: () => unawaited(moOpenLicense(component)),
          ),
          MoButton(
            label: MoAboutComponentsText.source,
            kind: MoButtonKind.ghost,
            small: true,
            trailingIcon: Icons.open_in_new_rounded,
            onTap: () => unawaited(launchUrl(Uri.parse(component.sourceUrl), mode: LaunchMode.externalApplication)),
          ),
        ]),
      );
}

/// 关于摩多的「内置的组件」一组（三行加「全部组件和许可证」）。
class MoAboutComponentsGroup extends StatelessWidget {
  const MoAboutComponentsGroup({super.key, required this.onShowAll, this.downloads});
  final VoidCallback onShowAll;
  final MoDownloads? downloads;

  @override
  Widget build(BuildContext context) {
    final d = downloads ?? MoDownloads.instance;
    final v = d.version?.display;
    final version = v == null || v.isEmpty ? moBundledQbitVersion : v;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const MoSetGroup(MoAboutComponentsText.group),
      MoSetCard(children: [
        for (final c in moMainComponents(version, pbhVersion: MoAntiLeech.instance.pbhVersion)) MoComponentRow(c),
        MoSetRow(
          key: const ValueKey('mo-about-components-all'),
          title: MoAboutComponentsText.all,
          trailing: MoIconButton(
            icon: Icons.chevron_right_rounded,
            tooltip: MoAboutComponentsText.all,
            small: true,
            onTap: onShowAll,
          ),
        ),
      ]),
    ]);
  }
}

/// 下一层：全部组件和许可证。
class MoAllComponentsBody extends StatelessWidget {
  const MoAllComponentsBody({super.key, required this.onBack, required this.qbitVersion, required this.onShowLicenses});
  final VoidCallback onBack;
  final String qbitVersion;

  /// 「许可证全文」：在设置内容栏里再进一层（[MoLicensesBody]），不整窗打开，免得盖住摩多自己画的标题栏。
  final VoidCallback onShowLicenses;

  @override
  Widget build(BuildContext context) => MoSetBody(
        title: MoAboutComponentsText.allTitle,
        lead: MoAboutComponentsText.allLead,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: MoButton(
              key: const ValueKey('mo-about-components-back'),
              label: MoAboutComponentsText.back,
              icon: Icons.arrow_back_rounded,
              kind: MoButtonKind.ghost,
              small: true,
              onTap: onBack,
            ),
          ),
          const SizedBox(height: 8),
          MoSetCard(children: [
            for (final c in [
              ...moMainComponents(qbitVersion, pbhVersion: MoAntiLeech.instance.pbhVersion),
              ...moOtherComponents,
              ...moAntiLeechComponents(MoAntiLeech.instance.installed?.jre.version),
            ])
              MoComponentRow(c),
          ]),
          const SizedBox(height: 8),
          MoSetCard(children: [
            MoSetRow(
              key: const ValueKey('mo-about-licenses'),
              title: MoAboutComponentsText.licenses,
              description: MoAboutComponentsText.licensesDescription,
              trailing: MoIconButton(
                icon: Icons.chevron_right_rounded,
                tooltip: MoAboutComponentsText.licenses,
                small: true,
                onTap: onShowLicenses,
              ),
            ),
          ]),
        ],
      );
}

/// 「全部组件和许可证」再下一层：许可证全文。在设置内容栏里画，样子照摩多的卡片和列表：
/// 左边一张卡片列组件名（选中是 `state.selected` 的底），右边一张卡片放选中那一项的全文，文字可以选中复制。
/// 读的是 Flutter 的 [LicenseRegistry]（pub 包、Flutter 引擎，加上 [moRegisterBundledLicenses] 补登的）。
/// 不用 Flutter 自带的许可证页：它的阴影在深色下是一圈黑边，选中是灰底，主题改不成摩多的样子。
class MoLicensesBody extends StatefulWidget {
  const MoLicensesBody({super.key, required this.onBack, this.version, this.licenses});
  final VoidCallback onBack;

  /// 摩多的版本号，写在页面说明里。
  final String? version;

  /// 测试换掉许可证的来源；默认读 [LicenseRegistry.licenses]。
  final Stream<LicenseEntry> Function()? licenses;

  @override
  State<MoLicensesBody> createState() => _MoLicensesBodyState();
}

/// 按组件名归好的许可证：名字不分大小写排序，一个名字可以有好几份。
class _MoLicenseData {
  const _MoLicenseData(this.names, this.byName);
  final List<String> names;
  final Map<String, List<LicenseEntry>> byName;
}

class _MoLicensesBodyState extends State<MoLicensesBody> {
  late final Future<_MoLicenseData> _data;
  int _selected = 0;

  @override
  void initState() {
    super.initState();
    if (widget.licenses == null) moRegisterBundledLicenses();
    _data = _load();
  }

  Future<_MoLicenseData> _load() async {
    final byName = <String, List<LicenseEntry>>{};
    final source = widget.licenses?.call() ?? LicenseRegistry.licenses;
    await for (final entry in source) {
      for (final name in entry.packages) {
        (byName[name] ??= <LicenseEntry>[]).add(entry);
      }
    }
    final names = byName.keys.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return _MoLicenseData(names, byName);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final padX = moContentPaddingX(context);
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MoSize.layout.readingMaxWidth + padX * 2),
        child: Padding(
          padding: EdgeInsets.fromLTRB(padX, MoSize.layout.contentPaddingTop, padX, MoSpace.s8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(MoAboutComponentsText.licenses,
                style: MoText.titleLg.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
            const SizedBox(height: MoSpace.s2),
            Text(MoAboutComponentsText.licensesLead(widget.version),
                style: MoText.bodySm.copyWith(color: c.textSecondary)),
            const SizedBox(height: MoSpace.s7),
            Align(
              alignment: Alignment.centerLeft,
              child: MoButton(
                key: const ValueKey('mo-about-licenses-back'),
                label: MoAboutComponentsText.allTitle,
                icon: Icons.arrow_back_rounded,
                kind: MoButtonKind.ghost,
                small: true,
                onTap: widget.onBack,
              ),
            ),
            const SizedBox(height: MoSpace.s4),
            Expanded(
              child: FutureBuilder<_MoLicenseData>(
                future: _data,
                builder: (context, snap) {
                  if (snap.hasError) return _note(context, MoAboutComponentsText.licensesFailed);
                  final data = snap.data;
                  if (data == null) return _note(context, MoAboutComponentsText.licensesLoading);
                  if (data.names.isEmpty) return _note(context, MoAboutComponentsText.licensesEmpty);
                  return _panes(context, data);
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _note(BuildContext context, String text) => Align(
        alignment: Alignment.topLeft,
        child: Text(text, style: MoText.bodySm.copyWith(color: context.mo.textTertiary)),
      );

  Widget _panes(BuildContext context, _MoLicenseData data) {
    final c = context.mo;
    final selected = _selected.clamp(0, data.names.length - 1);
    final name = data.names[selected];
    return LayoutBuilder(builder: (context, box) {
      final listWidth = (box.maxWidth * 0.36).clamp(180.0, 260.0);
      return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: listWidth,
          child: _MoLicenseCard(
            child: ListView.builder(
              key: const ValueKey('mo-about-licenses-list'),
              primary: false,
              padding: const EdgeInsets.symmetric(vertical: MoSpace.s2),
              itemCount: data.names.length,
              itemBuilder: (context, i) {
                final isSelected = i == selected;
                return MoPressable(
                  key: ValueKey('mo-about-license-${data.names[i]}'),
                  onTap: () => setState(() => _selected = i),
                  selected: isSelected,
                  focusInset: true,
                  focusRadius: MoRadius.none,
                  semanticLabel: data.names[i],
                  builder: (context, state) => Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5),
                    alignment: Alignment.centerLeft,
                    color: isSelected ? c.stateSelected : (state.hovered ? c.stateHover : Colors.transparent),
                    child: Text(data.names[i],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: MoText.bodySm.copyWith(color: c.textPrimary)),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(width: MoSpace.s6),
        Expanded(
          child: _MoLicenseCard(
            child: _MoLicenseText(key: ValueKey('mo-about-license-text-$name'), name: name, entries: data.byName[name]!),
          ),
        ),
      ]);
    });
  }
}

/// 和 [MoSetCard] 一样的卡片：`surface.raised`，`border.subtle` 细边，圆角 8。
class _MoLicenseCard extends StatelessWidget {
  const _MoLicenseCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Container(
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        border: Border.all(color: c.borderSubtle),
        borderRadius: BorderRadius.circular(MoRadius.lg),
      ),
      child: ClipRRect(borderRadius: BorderRadius.circular(MoRadius.lg), child: child),
    );
  }
}

/// 右边那张卡片：组件名，下面是它的全文（几份许可证之间一条细线）。缩进、居中照许可证文本里写的。
class _MoLicenseText extends StatelessWidget {
  const _MoLicenseText({super.key, required this.name, required this.entries});
  final String name;
  final List<LicenseEntry> entries;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final style = MoText.bodySm.copyWith(color: c.textSecondary);
    final children = <Widget>[];
    for (var i = 0; i < entries.length; i++) {
      if (i > 0) {
        children.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: MoSpace.s6),
          child: Divider(height: 1, thickness: 1, color: c.borderSubtle),
        ));
      }
      var first = true;
      for (final p in entries[i].paragraphs) {
        final top = first ? 0.0 : MoSpace.s4;
        first = false;
        if (p.indent == LicenseParagraph.centeredIndent) {
          children.add(Padding(
            padding: EdgeInsets.only(top: top),
            child: Text(p.text, style: style, textAlign: TextAlign.center),
          ));
        } else {
          children.add(Padding(
            padding: EdgeInsetsDirectional.only(top: top, start: MoSpace.s6 * p.indent),
            child: Text(p.text, style: style),
          ));
        }
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(MoSpace.s6, MoSpace.s5, MoSpace.s6, MoSpace.s5),
        child: Text(name, style: MoText.titleSm.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
      ),
      Divider(height: 1, thickness: 1, color: c.borderSubtle),
      Expanded(
        child: SelectionArea(
          child: ListView(
            primary: false,
            padding: const EdgeInsets.fromLTRB(MoSpace.s6, MoSpace.s5, MoSpace.s6, MoSpace.s6),
            children: children,
          ),
        ),
      ),
    ]);
  }
}
