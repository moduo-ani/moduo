import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/home/mo_home_model.dart';
import 'package:nipaplay/moduo/library/mo_folder_index.dart';
import 'package:nipaplay/moduo/library/mo_folder_views.dart';
import 'package:nipaplay/moduo/library/mo_library_correction.dart';
import 'package:nipaplay/moduo/library/mo_library_folders.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_scope.dart';
import 'package:nipaplay/moduo/library/mo_remove_folder.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_play_progress.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/library/mo_video_stills.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/settings/mo_correction_dialog.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_open_file.dart';
import 'package:nipaplay/moduo/library/mo_folder_columns.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/settings/unified_settings_entries.dart';
import 'package:nipaplay/moduo/remote/mo_peer_sync.dart';
import 'package:nipaplay/moduo/settings/mo_settings_sources.dart' show moEditPeer, moRescanPeer;
import 'package:nipaplay/moduo/library/mo_source_name.dart';

/// 文件管理的文字。
abstract final class MoFolderText {
  // 原来叫「文件夹」，后来改名「文件管理」，再改名「来源目录」。
  static const files = '来源目录';
  static const filesCollapse = '收起来源目录';
  static const allSources = '全部来源';
  /// 文件管理的搜索框占位。
  static const search = '搜索';
  static const unrecognized = '未识别';
  static const unreachable = '连不上';
  static const rescan = '重新扫描';
  static const refresh = '刷新';
  static const reidentify = '重新识别该文件夹内容';
  static const scanning = '正在扫描…';
  static const openLocation = '打开位置';
  static const copyPath = '复制路径';
  static const copied = '已复制路径';
  static const openSeries = '打开番剧页';
  static const reassign = '重新指定番剧';
  static const assign = '指定番剧';
  static const assignOne = '指定';
  static const colName = '名称';
  static const colAs = '识别为';
  static const colSize = '大小';
  static const colType = '类型';
  static const colModified = '修改日期';
  static const restoreColumns = '恢复默认';
  static const typeFolder = '文件夹';
  static const typeVideo = '视频';
  static const typeAudio = '音频';
  static const typeSubtitle = '字幕';
  static const typeDanmaku = '弹幕';
  static const typeFile = '文件';

  /// 「修改日期」一格：今年「11 月 15 日 01:23」，往年「2025 年 3 月 2 日」不写时刻。
  static String modified(DateTime d, DateTime now) {
    String two(int n) => n.toString().padLeft(2, '0');
    return d.year == now.year ? '${d.month} 月 ${d.day} 日 ${two(d.hour)}:${two(d.minute)}' : '${d.year} 年 ${d.month} 月 ${d.day} 日';
  }

  static String colLabel(MoFolderCol col) => switch (col) {
        MoFolderCol.recognized => colAs,
        MoFolderCol.type => colType,
        MoFolderCol.size => colSize,
        MoFolderCol.modified => colModified,
      };
  static const play = '播放';
  static const more = '更多';
  static const up = '上一级';
  static const hidden = '收起来的几层';
  static const emptyFolder = '这个文件夹是空的';
  static const noFiles = '没有文件';
  static String nFiles(int n) => '$n 个文件';

  /// 地址栏下面的灰字：「6 个文件夹 · 40 个文件 · 49.9 GB · 8 个未识别」，是 0 的那几段不写。
  static String meta({required int dirs, required int files, required String size, required int unrecognized}) {
    if (dirs == 0 && files == 0) return noFiles;
    return [
      if (dirs > 0) '$dirs 个文件夹',
      if (files > 0) ...['$files 个文件', size],
      if (unrecognized > 0) '$unrecognized 个未识别',
    ].join(' · ');
  }

  static String unreachableBanner(String source, String? when) =>
      when == null ? '$source 现在连不上，显示的是上次扫描的结果' : '$source 现在连不上，显示的是$when 扫描的结果';
  static const retry = '重试';
  static const manageSources = '管理来源';
  static String summary(int sources, int folders) => '$sources 个来源 · $folders 个文件夹';
  static String scannedAt(String when) => '扫描于$when';
  static String folderCount(int n) => '$n 个文件夹';

  /// 全部来源里一块的第三行：「5 个文件夹 · 248 个视频 · 10 个未识别」，是 0 的那几段不写。文件夹是来源下面第一层的个数，
  /// 视频连同子目录（点进去那一页数的是所有文件，所以这里写「视频」，两边对得上）。
  static String sourceCounts({required int folders, required int videos, required int unrecognized}) {
    if (folders == 0 && videos == 0) return noFiles;
    return [
      if (folders > 0) '$folders 个文件夹',
      if (videos > 0) '$videos 个视频',
      if (unrecognized > 0) '$unrecognized 个未识别',
    ].join(' · ');
  }

  static String nUnrecognized(int n) => '$n 个未识别';

  /// 正在扫描的来源：扫描进度只数读过的文件夹。
  static String reidentified(int n) => '已重新识别 $n 个文件';
  static const notOneSeries = '选中的文件夹里不止一部番';
  static String sourceScanning(int dirs) => dirs > 0 ? '正在扫描… $dirs 个文件夹' : scanning;
  static String sourceUnreachable(String? day) => day == null ? unreachable : '$unreachable · 上次扫描 $day';
  static String unrecognizedCount(int n) => '$n 个文件未识别';

  // 另一台摩多。
  static String rescanStarted(String name) => '$name开始重新扫描';
  static const peerOld = '版本较旧，更新后番剧才会并进列表';
  static const peerTokenWrong = '访问令牌不对';
  static String peerDown(String name) => '连不上$name';
  static const peerDownBody = '那台电脑要开着摩多，并打开远程访问';
  static String peerTokenTitle(String name) => '$name的访问令牌不对';
  static const peerTokenBody = '在那台电脑的「设置 → 远程访问」复制';
  static const peerEdit = '编辑连接';
  static const local = '本机';
  static const webdav = 'WebDAV';
  static const smb = 'SMB';
}

/// 「今天 21:40」「昨天 09:12」「11 月 14 日 21:40」。
String moScanWhen(DateTime t, DateTime now) {
  final hm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  final day = DateTime(t.year, t.month, t.day);
  final diff = DateTime(now.year, now.month, now.day).difference(day).inDays;
  if (diff == 0) return '今天 $hm';
  if (diff == 1) return '昨天 $hm';
  return '${t.month} 月 ${t.day} 日 $hm';
}

/// 「今天」「昨天」「11 月 17 日」（连不上的来源写上次扫描是哪天）。
String moScanDay(DateTime t, DateTime now) {
  final day = DateTime(t.year, t.month, t.day);
  final diff = DateTime(now.year, now.month, now.day).difference(day).inDays;
  if (diff == 0) return '今天';
  if (diff == 1) return '昨天';
  return '${t.month} 月 ${t.day} 日';
}

String moFileSize(int bytes) {
  if (bytes >= 1 << 30) return '${(bytes / (1 << 30)).toStringAsFixed(1)} GB';
  if (bytes >= 1 << 20) return '${(bytes / (1 << 20)).round()} MB';
  if (bytes >= 1 << 10) return '${(bytes / (1 << 10)).round()} KB';
  return '$bytes B';
}

/// 名字开头一长段相同的几个文件夹的第二行：[names] 开头相同的部分超过 12 个字符时省去，
/// 前面写「…」；断在空格后面或左括号前面，不切开一个词。省去以后什么都不剩、相同的不到 12 个字符、或者断在
/// 词边界以后省去的不到 12 个字符时，写完整的名字。
String moFolderShortName(String name, List<String> names) {
  var common = name.length;
  for (final n in names) {
    var i = 0;
    while (i < common && i < n.length && n.codeUnitAt(i) == name.codeUnitAt(i)) {
      i++;
    }
    common = i;
  }
  if (common <= 12) return name;
  final start = common < name.length && name[common] == ' ' ? common + 1 : common;
  for (var p = start; p > 0; p--) {
    if (name[p - 1] == ' ' || (p < name.length && '[(（【「'.contains(name[p]))) {
      final rest = name.substring(p).trim();
      return rest.isEmpty || p <= 12 ? name : '…$rest';
    }
  }
  return name;
}

/// 大纲里同一层的几个文件夹，名字开头一长段相同、截断以后看不出区别的：键是文件夹的 key，
/// 值是第二行（[moFolderShortName]）。「一长段」按中栏一行大约放得下的字数算（[visible]）。
Map<String, String> moSiblingSubtitles(List<MoDirNode> siblings, {int visible = 22}) {
  final out = <String, String>{};
  // 先按「看得见的那一截」分组（一遍），再逐个看同组的。原来两两比、每次截两段字符串，三百个同级文件夹时
  // 九万次，媒体库页在来源目录下每次重建都算一遍，要二十毫秒（流畅度测试配置）。结果和顺序都不变。
  final byPrefix = <String, List<String>>{};
  for (final b in siblings) {
    if (b.name.length > visible) (byPrefix[b.name.substring(0, visible)] ??= []).add(b.name);
  }
  for (final a in siblings) {
    if (a.name.length <= visible) continue;
    final same = byPrefix[a.name.substring(0, visible)]!;
    if (same.length < 2) continue;
    final short = moFolderShortName(a.name, same);
    if (short != a.name) out[a.key] = short;
  }
  // 两个来源名字一样（`D:\番剧` 和 `E:\番剧`）：写完整的路径或地址。
  final sources = [for (final s in siblings) if (s.isSource) s];
  for (final a in sources) {
    final name = MoSourceName.outline(a.source);
    if (!sources.any((b) => b != a && MoSourceName.outline(b.source) == name)) continue;
    final where = a.source.kind == MoSourceKind.local ? moFolderFullPath(a.source, '') : a.source.address;
    if (where.isNotEmpty) out[a.key] = where;
  }
  return out;
}

/// 本机来源上的完整路径（打开位置、悬停提示）；远程来源是 `地址/相对路径`。
String moFolderFullPath(MoSourceRef source, String rel) {
  if (source.kind == MoSourceKind.local) {
    // 本机来源的 id 可能写的是正斜杠（D:/Anime/...）：统一成反斜杠，悬停提示和打开位置都是 Windows 的写法。
    final base = source.id.replaceAll('/', r'\').replaceAll(RegExp(r'\\+$'), '');
    return [base, if (rel.isNotEmpty) rel.replaceAll('/', r'\')].join(r'\');
  }
  final base = source.address.replaceAll(RegExp(r'/+$'), '');
  return '$base/$rel';
}

/// 文件的类别：视频（有播放键、识别为）、字幕、别的文件。
enum MoFileKind { video, subtitle, other }

MoFileKind moFileKindOf(String name) {
  if (moIsLibraryVideoName(name)) return MoFileKind.video;
  final dot = name.lastIndexOf('.');
  if (dot > 0 && moSubtitleExtensions.contains(name.substring(dot + 1).toLowerCase())) return MoFileKind.subtitle;
  return MoFileKind.other;
}

/// 「类型」一格（照资源管理器的写法）：格式在前、大类在后，扩展名大写，
/// 中间一个空格——「MKV 视频」「MKA 音频」「ASS 字幕」「XML 弹幕」；字幕不写语言。大类用摩多自己认文件的四张表
/// （moVideoExtensions、moExternalAudioExtensions、moSubtitleExtensions、moDanmakuExtensions），不读系统登记的类型名；
/// 表里没有的写「NFO 文件」，没有扩展名写「文件」。[rank] 是大类的次序（文件夹 0、视频、音频、字幕、弹幕、别的），
/// [format] 是大写的扩展名：按这一列排时先按 rank，同类按 format 的字母顺序，再按名称。
({int rank, String format, String label}) moFileTypeOf(String name) {
  final dot = name.lastIndexOf('.');
  final ext = dot > 0 ? name.substring(dot + 1).toLowerCase() : '';
  final (rank, kind) = moVideoExtensions.contains(ext)
      ? (1, MoFolderText.typeVideo)
      : moExternalAudioExtensions.contains(ext)
          ? (2, MoFolderText.typeAudio)
          : moSubtitleExtensions.contains(ext)
              ? (3, MoFolderText.typeSubtitle)
              : moDanmakuExtensions.contains(ext)
                  ? (4, MoFolderText.typeDanmaku)
                  : (5, MoFolderText.typeFile);
  final format = ext.toUpperCase();
  return (rank: rank, format: format, label: ext.isEmpty ? kind : '$format $kind');
}

const ({int rank, String format, String label}) moFolderType = (rank: 0, format: '', label: MoFolderText.typeFolder);

// ==================================================================== 地址栏

/// 地址栏的一段。[onTap] 是 null 时不能点（最后一段）。
class MoAddressSegment {
  const MoAddressSegment(this.label, {this.icon, this.onTap});
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
}

/// 地址栏：和输入框一样的框，里面一整条路径，每一段可以点；放不下时前面几段收成一个「…」
/// （点了列出收起来的那几层），只剩最后一段还放不下就在末尾省略、悬停写全。窗口小于 1100 时只留最后两段。
class MoAddressBar extends StatelessWidget {
  const MoAddressBar({super.key, required this.segments, this.compact = false});
  final List<MoAddressSegment> segments;
  final bool compact;

  static const double _sep = 16;
  static const double _pad = MoSpace.s3 * 2;

  double _width(BuildContext context, MoAddressSegment s) {
    final tp = TextPainter(
      text: TextSpan(text: s.label, style: DefaultTextStyle.of(context).style.merge(MoText.bodySm)),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    return tp.width + _pad + (s.icon != null ? MoSize.icon.sm + MoSpace.s3 : 0);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Container(
      key: const ValueKey('mo-folder-address'),
      height: MoSize.control.heightMd,
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s2),
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        border: Border.all(color: c.borderDefault),
        borderRadius: BorderRadius.circular(MoRadius.md),
      ),
      child: LayoutBuilder(builder: (context, box) {
        // 从前面开始收，直到放得下；至少留最后一段。窄窗口最多留最后两段。
        var start = compact && segments.length > 2 ? segments.length - 2 : 0;
        double total(int from) {
          var w = 0.0;
          for (var i = from; i < segments.length; i++) {
            w += _width(context, segments[i]) + (i > from ? _sep : 0);
          }
          return w + (from > 0 ? 28 + _sep : 0);
        }

        while (start < segments.length - 1 && total(start) > box.maxWidth) {
          start++;
        }
        final hidden = segments.sublist(0, start);
        final shown = segments.sublist(start);
        final children = <Widget>[];
        if (hidden.isNotEmpty) {
          children.add(_MoHiddenSegments(segments: hidden));
          children.add(Icon(Icons.chevron_right_rounded, size: MoSize.icon.xs, color: c.textTertiary));
        }
        for (var i = 0; i < shown.length; i++) {
          final s = shown[i];
          final last = i == shown.length - 1;
          if (i > 0) children.add(Icon(Icons.chevron_right_rounded, size: MoSize.icon.xs, color: c.textTertiary));
          final seg = _MoSegment(segment: s, current: last);
          children.add(last ? Flexible(child: seg) : seg);
        }
        return Row(children: children);
      }),
    );
  }
}

class _MoSegment extends StatelessWidget {
  const _MoSegment({required this.segment, required this.current});
  final MoAddressSegment segment;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    Widget body(bool hovered) => Container(
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: MoSpace.s3),
          decoration: BoxDecoration(color: hovered ? c.stateHover : null, borderRadius: BorderRadius.circular(MoRadius.sm)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (segment.icon != null) ...[
              Icon(segment.icon, size: MoSize.icon.sm, color: current ? c.textPrimary : c.textSecondary),
              const SizedBox(width: MoSpace.s3),
            ],
            Flexible(
              child: Text(segment.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MoText.bodySm.copyWith(color: current || hovered ? c.textPrimary : c.textSecondary)),
            ),
          ]),
        );
    if (current || segment.onTap == null) {
      return Tooltip(message: segment.label, waitDuration: const Duration(milliseconds: 600), child: body(false));
    }
    return MoPressable(
      key: ValueKey('mo-folder-crumb-${segment.label}'),
      onTap: segment.onTap,
      semanticLabel: segment.label,
      focusRadius: MoRadius.sm,
      builder: (context, state) => body(state.hovered),
    );
  }
}

/// 「…」：列出收起来的那几层。
class _MoHiddenSegments extends StatelessWidget {
  const _MoHiddenSegments({required this.segments});
  final List<MoAddressSegment> segments;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return MoMenuButton(
      key: const ValueKey('mo-folder-crumb-hidden'),
      tooltip: MoFolderText.hidden,
      items: [for (final s in segments) MoMenuButtonItem(s.label, s.onTap ?? () {}, key: 'mo-folder-crumb-hidden-${s.label}')],
      builder: (context, open, onTap) => MoPressable(
        onTap: onTap,
        semanticLabel: MoFolderText.hidden,
        focusRadius: MoRadius.sm,
        builder: (context, state) => Container(
          height: 24,
          width: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: state.hovered || open ? c.stateHover : null, borderRadius: BorderRadius.circular(MoRadius.sm)),
          child: Text('…', style: MoText.bodySm.copyWith(color: c.textSecondary)),
        ),
      ),
    );
  }
}

/// 一项菜单。
class MoMenuButtonItem {
  const MoMenuButtonItem(this.label, this.onTap, {required this.key, this.icon, this.hint});
  final String label;

  /// null：这一项现在点不了。
  final VoidCallback? onTap;
  final String key;

  /// 前面的小图标（全部来源那一块的「更多」）；null 时不放。
  final IconData? icon;

  /// 右边的灰字。
  final String? hint;
}

/// 点开是菜单的键（「更多」、地址栏的「…」）：菜单宽 200，出在键正下方、右边和键对齐。
class MoMenuButton extends StatefulWidget {
  const MoMenuButton({super.key, required this.items, required this.builder, this.tooltip, this.alignLeft = false});
  final List<MoMenuButtonItem> items;
  final String? tooltip;
  final bool alignLeft;
  final Widget Function(BuildContext context, bool open, VoidCallback onTap) builder;

  @override
  State<MoMenuButton> createState() => _MoMenuButtonState();
}

class _MoMenuButtonState extends State<MoMenuButton> {
  final MoMenuFocus _focus = MoMenuFocus();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    const width = 200.0;
    return MenuAnchor(
      onClose: () {
        _focus.onClose();
        if (mounted) setState(() {});
      },
      onOpen: () => setState(() {}),
      alignmentOffset: widget.alignLeft ? const Offset(0, MoSpace.s2) : Offset(MoSize.control.iconButtonSm - width, MoSpace.s2),
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(c.surfaceOverlay),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(0),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(MoSpace.s2)),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(MoRadius.lg), side: BorderSide(color: c.borderDefault))),
      ),
      menuChildren: [
        _focus.wrap([
          for (final it in widget.items)
            moMenuItemTheme(
              context,
              MenuItemButton(
                key: ValueKey(it.key),
                onPressed: it.onTap,
                style: moMenuItemStyle(context, minWidth: width - MoSpace.s2 * 2 - 2),
                leadingIcon: it.icon == null ? null : Icon(it.icon, size: MoSize.icon.sm, color: c.textSecondary),
                trailingIcon: it.hint == null
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(left: MoSpace.s6),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 200),
                          child: Text(it.hint!, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.caption.copyWith(color: c.textTertiary)),
                        ),
                      ),
                child: Text(it.label, style: MoText.bodySm.copyWith(color: it.onTap == null ? c.textDisabled : c.textPrimary)),
              ),
            ),
        ]),
      ],
      builder: (context, controller, _) => Focus(
        focusNode: _focus.button,
        skipTraversal: true,
        child: widget.builder(context, controller.isOpen, () => controller.isOpen ? controller.close() : controller.open()),
      ),
    );
  }
}

/// 「更多」键（三个点）。
Widget moMoreButton(List<MoMenuButtonItem> items, {Key? key}) => MoMenuButton(
      key: key,
      items: items,
      tooltip: MoFolderText.more,
      builder: (context, open, onTap) => MoIconButton(
        icon: Icons.more_horiz_rounded,
        small: true,
        tooltip: MoFolderText.more,
        selected: open,
        onTap: items.isEmpty ? null : onTap,
      ),
    );

/// 地址栏那一行：「上一级」、地址栏、右边的键。
class MoFolderBar extends StatelessWidget {
  const MoFolderBar({super.key, required this.segments, required this.onUp, required this.actions});
  final List<MoAddressSegment> segments;
  final VoidCallback? onUp;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < MoSize.layout.breakpointCompact;
    return Row(children: [
      Transform.translate(
        offset: const Offset(-6, 0),
        child: MoIconButton(key: const ValueKey('mo-folder-up'), icon: Icons.arrow_upward_rounded, small: true, tooltip: MoFolderText.up, onTap: onUp),
      ),
      const SizedBox(width: MoSpace.s1),
      Expanded(child: MoAddressBar(segments: segments, compact: compact)),
      if (actions.isNotEmpty) ...[
        const SizedBox(width: MoSpace.s6),
        for (var i = 0; i < actions.length; i++) ...[if (i > 0) const SizedBox(width: MoSpace.s4), actions[i]],
      ],
    ]);
  }
}

/// 一个目录在地址栏里的那几段：全部来源 › 来源 › … › 现在这个文件夹。
List<MoAddressSegment> moFolderSegments(MoDirNode? node, {required ValueChanged<String?> onOpen}) {
  final out = <MoAddressSegment>[
    MoAddressSegment(MoFolderText.allSources, icon: Icons.apps_rounded, onTap: node == null ? null : () => onOpen(null)),
  ];
  if (node == null) return out;
  final chain = node.chain;
  for (var i = 0; i < chain.length; i++) {
    final n = chain[i];
    final last = i == chain.length - 1;
    out.add(MoAddressSegment(n.name, onTap: last ? null : () => onOpen(n.key)));
  }
  return out;
}

// ==================================================================== 一个文件夹

/// 右栏 · 一个文件夹（像资源管理器）：地址栏那一行、灰字、文件列表（子文件夹在前、文件在后，
/// 三栏「名称、识别为、大小」，不放进卡片）。先用索引里有的（视频）立刻显示，同时在后台现列这个目录
/// （[MoFolderIndex.listDir]），把字幕等别的文件补进来；来源连不上时只显示索引里的，上面出横幅。
class MoFolderPage extends StatefulWidget {
  const MoFolderPage({
    super.key,
    required this.folderKey,
    required this.index,
    this.seriesIndex,
    required this.onOpenSeries,
    required this.onOpenFolder,
    this.onOpenUnrecognized,
    this.selectFile,
    this.correction,
    this.files,
    this.rescan,
    this.clock,
    this.onChanged,
  });

  final String folderKey;

  /// 进来时选中这个文件（相对来源的路径），滚到看得见；null 时什么都不选。
  final String? selectFile;
  final MoFolderIndex index;
  final MoSeriesIndex? seriesIndex;
  final ValueChanged<int> onOpenSeries;

  /// 进一个子文件夹、点地址栏、「上一级」（null 是「全部来源」）。
  final ValueChanged<String?> onOpenFolder;

  /// 点灰字里的「N 个未识别」：进「未识别的文件」。
  final VoidCallback? onOpenUnrecognized;
  final MoLibraryCorrection? correction;

  /// 测试注入：读一个目录里的视频、重新扫描。
  final Future<List<MoFolderFile>> Function(MoSourceRef source, String rel)? files;
  final Future<void> Function(MoSourceRef source, String rel)? rescan;
  final DateTime Function()? clock;

  /// 指定番剧、重新扫描以后（媒体库重读）。
  final VoidCallback? onChanged;

  @override
  State<MoFolderPage> createState() => _MoFolderPageState();
}

/// 文件列表按哪一列排（点表头切换）。
enum MoFolderSort { name, recognized, type, size, modified }

class _MoFolderPageState extends State<MoFolderPage> {
  List<MoFolderFile>? _videos;
  bool _scanning = false;
  MoFolderSort _sort = MoFolderSort.name;
  bool _ascending = true;

  /// 点表头：点已经在排的那一列，正序倒序换过来；点别的列，按它正序排（「修改日期」先从新到旧）。
  void _sortBy(MoFolderSort col) => setState(() {
        if (_sort == col) {
          _ascending = !_ascending;
        } else {
          _sort = col;
          _ascending = col != MoFolderSort.modified;
        }
      });

  /// 两个文件按 [_sort] 比（正序；倒序由调用的地方取反）。
  /// - 名称：自然排序。
  /// - 大小：小的在前，一样大按名称。
  /// - 识别为：认出来的视频按番名、再按集数；没认出来的视频排在它们后面、落在一起；字幕和别的文件（这一栏空着）最后。
  /// - 类型：按大类（视频、音频、字幕、弹幕、别的）、再按格式的字母顺序，一样的按名称。
  /// - 修改日期：旧的在前（没有时间的最旧）；一样的按名称。
  int _compareFiles((String, MoFolderFile?, MoListedEntry?) a, (String, MoFolderFile?, MoListedEntry?) b) {
    int byName() => moNaturalCompare(a.$1, b.$1);
    switch (_sort) {
      case MoFolderSort.name:
        return byName();
      case MoFolderSort.type:
        final ta = moFileTypeOf(a.$1), tb = moFileTypeOf(b.$1);
        if (ta.rank != tb.rank) return ta.rank.compareTo(tb.rank);
        final r = ta.format.compareTo(tb.format);
        return r != 0 ? r : byName();
      case MoFolderSort.modified:
        final r = _compareTime(a.$2?.modified ?? a.$3?.modified, b.$2?.modified ?? b.$3?.modified);
        return r != 0 ? r : byName();
      case MoFolderSort.size:
        final sa = a.$2?.size ?? a.$3?.size ?? 0;
        final sb = b.$2?.size ?? b.$3?.size ?? 0;
        final r = sa.compareTo(sb);
        return r != 0 ? r : byName();
      case MoFolderSort.recognized:
        int rank((String, MoFolderFile?, MoListedEntry?) x) => x.$2 == null ? 2 : (x.$2!.recognized ? 0 : 1);
        final ra = rank(a), rb = rank(b);
        if (ra != rb) return ra.compareTo(rb);
        if (ra == 0) {
          final va = a.$2!, vb = b.$2!;
          final t = moNaturalCompare(_seriesName(va.subjectId!, va.seriesTitle ?? ''), _seriesName(vb.subjectId!, vb.seriesTitle ?? ''));
          if (t != 0) return t;
          final ea = va.episodeNumber, eb = vb.episodeNumber;
          if (ea != null && eb != null && ea != eb) return ea.compareTo(eb);
          if ((ea == null) != (eb == null)) return ea == null ? 1 : -1;
        }
        return byName();
    }
  }

  static int _compareTime(DateTime? a, DateTime? b) {
    if (a == null || b == null) return a == null ? (b == null ? 0 : -1) : 1;
    return a.compareTo(b);
  }

  MoDirNode? get _node => widget.index.nodeOf(widget.folderKey);
  ({MoSourceKind kind, String id, String groupDir})? get _parsed => moParseFolderKey(widget.folderKey);
  MoSourceRef get _source {
    final p = _parsed!;
    return widget.index.sourceOf(MoSourceRef(p.kind, p.id));
  }

  String get _rel => _parsed!.groupDir;

  @override
  void initState() {
    super.initState();
    widget.index.addListener(_indexChanged);
    // 列宽：全局一份，读一次；拖的时候跟着重画。
    MoFolderColumns.instance.addListener(_columnsChanged);
    unawaited(MoFolderColumns.instance.load());
    // 看法：所有文件夹同一个，记在设置里。
    MoFolderViewPref.instance.addListener(_columnsChanged);
    unawaited(MoFolderViewPref.instance.load());
    _sel.addListener(_columnsChanged);
    _sel.addListener(_logSelection);
    _want = widget.selectFile;
    unawaited(_load());
    if (_parsed != null) unawaited(_list());
  }

  /// 要选中的文件：文件读到、画出来以后选上，选上了就清掉。
  String? _want;
  final GlobalKey _wanted = GlobalKey();

  void _selectWanted() {
    final rel = _want;
    if (rel == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _want != rel || _itemOf('f:$rel') == null) return;
      _sel.click('f:$rel');
      _keys.requestFocus();
      setState(() => _want = null);
      final ctx = _wanted.currentContext;
      if (ctx != null) unawaited(Scrollable.ensureVisible(ctx, alignment: 0.5));
    });
  }

  @override
  void didUpdateWidget(MoFolderPage old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      old.index.removeListener(_indexChanged);
      widget.index.addListener(_indexChanged);
    }
    if (old.folderKey != widget.folderKey) {
      // 换一个文件夹，选中清空。
      _sel.clear();
      _videos = null;
      _want = widget.selectFile;
      unawaited(_load());
      if (_parsed != null) unawaited(_list());
    } else if (widget.selectFile != null && old.selectFile != widget.selectFile) {
      _want = widget.selectFile;
    }
  }

  @override
  void dispose() {
    widget.index.removeListener(_indexChanged);
    MoFolderColumns.instance.removeListener(_columnsChanged);
    MoFolderViewPref.instance.removeListener(_columnsChanged);
    _sel.removeListener(_columnsChanged);
    _sel.removeListener(_logSelection);
    _keys.dispose();
    super.dispose();
  }

  int _loggedSelection = 0;
  void _logSelection() {
    if (_sel.length == _loggedSelection) return;
    _loggedSelection = _sel.length;
    debugPrint('[MoFolderPage] 已选 ${_sel.length}');
  }

  void _columnsChanged() {
    if (mounted) setState(() {});
  }

  /// 开始拖列宽时各列的宽度（[MoColumnHandle]）。
  ({double recognized, double type, double size, double modified}) _dragBase = (recognized: 0, type: 0, size: 0, modified: 0);

  /// 右键列标题：勾选显示哪几列（名称一直显示，勾灰着），分隔线下面「恢复默认」。菜单出在鼠标处，放不下往里挪。
  Future<void> _columnMenu(Offset at) async {
    final cols = MoFolderColumns.instance;
    final w = cols.value;
    // 摩多的菜单，和「更多」同一种（没有出现和消失的动画）；五项前面带勾，名称一直显示、勾灰着
    final picked = await moShowContextMenu(context, at, [
      const MoContextEntry(key: ValueKey('mo-folder-colmenu-name'), label: MoFolderText.colName, enabled: false, checked: true),
      for (final col in MoFolderCol.values)
        MoContextEntry(key: ValueKey('mo-folder-colmenu-${col.name}'), value: col.name, label: MoFolderText.colLabel(col), checked: w.isShown(col)),
      const MoContextEntry.divider(),
      const MoContextEntry(key: ValueKey('mo-folder-colmenu-reset'), value: 'reset', label: MoFolderText.restoreColumns, checked: false),
    ]);
    if (picked == null || !mounted) return;
    if (picked == 'reset') {
      cols.value = const MoFolderWidths();
    } else {
      final col = MoFolderCol.values.byName(picked);
      cols.value = cols.value.withShown(col, !cols.value.isShown(col));
    }
    debugPrint('[MoFolderPage] 列 $picked');
    cols.finish();
  }

  int _last = -1;
  void _indexChanged() {
    if (!mounted) return;
    final n = _node;
    final sig = n == null ? -1 : n.directVideos * 100000 + n.directRecognized;
    if (sig != _last) {
      _last = sig;
      unawaited(_load());
    }
    setState(() {});
  }

  Future<void> _list({bool force = false}) async {
    final changed = await widget.index.listDir(_source, _rel, force: force);
    if (changed) await _load();
  }

  Future<void> _load() async {
    final p = _parsed;
    if (p == null) return;
    List<MoFolderFile> list = const [];
    try {
      list = await (widget.files?.call(_source, p.groupDir) ?? MoLibraryStore.instance().then((s) => s.dirFiles(_source, p.groupDir)));
    } catch (e) {
      debugPrint('[MoFolderPage] 读文件失败: ${e.runtimeType}');
    }
    if (mounted) setState(() => _videos = list);
    // 播放进度：读现有的观看记录，读完再画，不挡文件列表
    try {
      final progress = await MoPlayProgress.load(list);
      if (mounted) setState(() => _progress = progress);
    } catch (_) {}
  }

  /// 各个视频的播放进度（没读完时都是「没看过」）。
  MoPlayProgress _progress = MoPlayProgress.empty;

  /// 地址栏右边的刷新键：把这个文件夹重新列一次，多了、少了文件原地更新，新文件照常识别；
  /// 已经认过的不重新识别（那是「更多」里的「重新识别该文件夹内容」）。
  ///
  /// 另一台摩多：只让它把这一层重新列一次，扫描、识别都是那台自己的事。
  Future<void> _refresh() async {
    setState(() => _scanning = true);
    try {
      final f = widget.rescan;
      if (f != null) {
        await f(_source, _rel);
      } else if (!_source.kind.ownedHere) {
        return await _list(force: true);
      } else {
        await MoLibraryScanner.instance.scanFolder(_source, _rel, priority: MoScanPriority.user);
      }
      await widget.index.refresh();
      await _load();
      await _list(force: true);
      widget.onChanged?.call();
    } catch (e) {
      debugPrint('[MoFolderPage] 刷新失败: ${e.runtimeType}');
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  /// 「更多」里的「重新识别该文件夹内容」：这个文件夹和下面的每个作品组强制重新识别一次。
  Future<void> _reidentify() async {
    setState(() => _scanning = true);
    try {
      await widget.index.reidentify(_source, _rel);
      await _load();
      widget.onChanged?.call();
    } catch (e) {
      debugPrint('[MoFolderPage] 重新识别失败: ${e.runtimeType}');
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  MoLibraryCorrection get _correction => widget.correction ?? MoLibraryCorrection();

  /// 指定番剧：整个文件夹（[groupDir]）或一个文件（[fileRelPath]）。
  Future<void> _assign(String groupDir, {String? fileRelPath}) async {
    final group = await _correction.target(_source, groupDir);
    if (group == null || !mounted) return;
    final target = fileRelPath == null ? group : group.forFile(fileRelPath);
    final changed = await moShowCorrectionDialog(
      context,
      target,
      correction: _correction,
      onOpenSettings: () => MoSettingsRouter.open(UnifiedSettingEntryIds.network),
    );
    if (!changed) return;
    await widget.index.refresh();
    await _load();
    widget.onChanged?.call();
  }

  bool get _canOpen => _source.kind == MoSourceKind.local;

  /// 另一台摩多上的文件夹：不能指定、重新识别、打开位置。
  bool get _remote => !_source.kind.ownedHere;
  MoPeer? get _peer => MoPeerSync.instance.peerOf(_source);

  Future<void> _locate(String rel, {bool select = false}) async {
    final source = _source;
    if (source.kind == MoSourceKind.local) {
      try {
        await Process.start('explorer.exe', select ? ['/select,', moFolderFullPath(source, rel)] : [moFolderFullPath(source, rel)]);
      } catch (_) {}
      return;
    }
    await Clipboard.setData(ClipboardData(text: moFolderFullPath(source, rel)));
    if (mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text(MoFolderText.copied), duration: Duration(seconds: 2)));
    }
  }

  String _seriesName(int sid, String fallback) {
    final name = widget.seriesIndex?.entryOf(sid)?.name;
    if (name != null && name.isNotEmpty) return name;
    return fallback;
  }

  /// 「指定番剧」「重新指定番剧」能不能给这个目录：它自己是一个作品组，里面有视频。
  /// 下面又分了几部的文件夹（「2026 秋季合集」那种上一层）不算。
  bool _assignable(MoDirNode n) =>
      n.videos > 0 &&
      !n.virtual &&
      moRecognitionGroupDir(n.rel) == n.rel &&
      widget.index.folders.any((f) => f.source.key == n.source.key && moGroupDirOf(f.groupDir) == n.rel);

  List<MoMenuButtonItem> _folderMenu(MoDirNode n, {required String keyPrefix, bool openSeries = false}) {
    final subjects = <int>{for (final f in widget.index.folders) if (f.key == n.key) ...f.subjects.keys};
    return [
      if (openSeries && subjects.length == 1)
        MoMenuButtonItem(MoFolderText.openSeries, () => widget.onOpenSeries(subjects.single), key: '$keyPrefix-series'),
      if (!_remote) ..._ownFolderMenu(n, keyPrefix: keyPrefix),
    ];
  }

  List<MoMenuButtonItem> _ownFolderMenu(MoDirNode n, {required String keyPrefix}) {
    return [
      if (_assignable(n))
        MoMenuButtonItem(n.videos - n.unrecognized > 0 ? MoFolderText.reassign : MoFolderText.assign, () => unawaited(_assign(n.rel)),
            key: '$keyPrefix-assign'),
      if (!n.virtual)
        MoMenuButtonItem(_canOpen ? MoFolderText.openLocation : MoFolderText.copyPath, () => unawaited(_locate(n.rel)), key: '$keyPrefix-locate'),
    ];
  }

  // ------------------------------------------------------------------ 选中

  /// 这一页的每一项，按现在显示的顺序：子文件夹在前，文件在后（按选的那一列排）。
  List<_MoItem> _items(MoDirNode node, List<MoFolderFile> videos, List<MoListedEntry> extras) {
    final dirs = [...node.children]..sort((a, b) {
        final r = switch (_sort) {
          MoFolderSort.size => a.bytes.compareTo(b.bytes),
          MoFolderSort.modified => _compareTime(a.modified, b.modified),
          _ => 0,
        };
        final cmp = r != 0 ? r : moNaturalCompare(a.name, b.name);
        return _ascending ? cmp : -cmp;
      });
    final all = <(String, MoFolderFile?, MoListedEntry?)>[
      for (final v in videos) (v.name, v, null),
      for (final e in extras) (e.name, null, e),
    ]..sort((a, b) {
        final cmp = _compareFiles(a, b);
        return _ascending ? cmp : -cmp;
      });
    return [
      for (final d in dirs) _MoItem.dir(d),
      for (final (_, v, e) in all)
        if (v != null) _MoItem.video(v) else _MoItem.extra(e!, node.rel.isEmpty ? e.name : '${node.rel}/${e.name}'),
    ];
  }

  List<_MoItem> _lastItems = const [];
  final MoSelection _sel = MoSelection();
  final FocusNode _keys = FocusNode(debugLabel: 'MoFolderPage.keys');
  int _columns = 1;
  bool _working = false;

  _MoItem? _itemOf(String key) => _lastItems.where((i) => i.key == key).firstOrNull;
  List<_MoItem> get _selectedItems => [for (final i in _lastItems) if (_sel.contains(i.key)) i];

  /// 双击、`Enter`：文件夹进去，视频播放，字幕和别的文件打开所在位置。
  void _open(_MoItem it) {
    final d = it.dir;
    debugPrint('[MoFolderPage] 打开 ${d != null ? '文件夹' : it.video != null ? '视频' : '位置'}');
    if (d != null) {
      widget.onOpenFolder(d.key);
    } else if (it.video != null) {
      if (!widget.index.unreachable(_source)) unawaited(moPlayVideoPath(it.video!.playablePath));
    } else if (!_remote) {
      unawaited(_locate(it.rel, select: true));
    }
  }

  /// 能「指定番剧」的：视频，和自己就是一个作品组的文件夹。字幕和别的文件不算。
  bool _canAssign(_MoItem it) => !_remote && (it.video != null || (it.dir != null && _assignable(it.dir!)));

  /// 能「重新识别」的：视频，和里面有视频的文件夹。
  bool _canReidentify(_MoItem it) => !_remote && _hasVideos(it);
  static bool _hasVideos(_MoItem it) => it.video != null || (it.dir != null && !it.dir!.virtual && it.dir!.videos > 0);

  /// 选中的视频和文件夹一起指定到同一部。只有一个时照单个的对话框（能选集数对法）。
  Future<void> _assignSelection(List<_MoItem> items) async {
    final picked = items.where(_canAssign).toList();
    if (picked.isEmpty) return;
    if (picked.length == 1) {
      final it = picked.single;
      final v = it.video;
      if (v != null) return _assign(moRecognitionGroupDir(v.dirPath), fileRelPath: v.relPath);
      return _assign(it.dir!.rel);
    }
    final targets = <MoCorrectionTarget>[];
    final hints = <String, MoCorrectionTarget>{};
    for (final it in picked) {
      final v = it.video;
      if (v != null) {
        final dir = moRecognitionGroupDir(v.dirPath);
        final g = hints[dir] ?? await _correction.target(_source, dir);
        if (g == null) continue;
        hints[dir] = g;
        targets.add(g.forFile(v.relPath, subjectId: v.subjectId, title: v.recognized ? _seriesName(v.subjectId!, v.seriesTitle ?? '') : null));
      } else {
        final g = await _correction.target(_source, it.dir!.rel);
        if (g != null) targets.add(g);
      }
    }
    if (targets.isEmpty || !mounted) return;
    debugPrint('[MoFolderPage] 一起指定：已选 ${items.length} 项，${targets.length} 个目标');
    final done = await moShowBatchCorrectionDialog(
      context,
      targets,
      // 对话框顶上的数只算真的会被指定的。
      selected: picked.length,
      hints: hints.values.toList(),
      correction: _correction,
      onOpenSettings: () => MoSettingsRouter.open(UnifiedSettingEntryIds.network),
    );
    if (done == null) return;
    await _afterChange();
    if (!mounted) return;
    _toast(MoCorrectionText.batchDone(done.files, done.title), action: MoCorrectionText.undo, onAction: () async {
      await done.undo();
      await _afterChange();
    });
  }

  Future<void> _afterChange() async {
    await widget.index.refresh();
    await _load();
    widget.onChanged?.call();
  }

  /// 提示条（指定、重新识别做完）。
  void _toast(String text, {String? action, Future<void> Function()? onAction}) {
    final m = ScaffoldMessenger.maybeOf(context);
    if (m == null) return;
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(
      key: const ValueKey('mo-folder-toast'),
      content: Text(text),
      duration: const Duration(seconds: 6),
      action: action == null ? null : SnackBarAction(label: action, onPressed: () => unawaited(onAction?.call())),
    ));
  }

  /// 选中的视频和文件夹重新识别一次（人工指定的照旧按指定）。视频是它所在的那一组整组重认。
  Future<void> _reidentifySelection(List<_MoItem> items) async {
    final picked = items.where(_canReidentify).toList();
    if (picked.isEmpty) return;
    setState(() => _working = true);
    try {
      final n = await widget.index.reidentifyMany(
        _source,
        folders: [for (final it in picked) if (it.dir != null) it.dir!.rel],
        groups: [for (final it in picked) if (it.video != null) moRecognitionGroupDir(it.video!.dirPath)],
      );
      debugPrint('[MoFolderPage] 重新识别 $n 个文件');
      await _load();
      widget.onChanged?.call();
      if (mounted) _toast(MoFolderText.reidentified(n));
    } catch (e) {
      debugPrint('[MoFolderPage] 重新识别失败: ${e.runtimeType}');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  /// 右键：先选中点的那一项（已经在选中里就不变），菜单是两个操作加「打开位置」。
  Future<void> _contextMenu(_MoItem it, Offset at) async {
    _sel.press(it.key);
    if (_remote) return;
    final items = _selectedItems;
    final down = widget.index.unreachable(_source);
    final busy = _scanning || _working;
    final locatable = it.dir == null || !it.dir!.virtual;
    final picked = await moShowSelectionMenu(context, at, [
      (value: 'assign', label: MoFolderViewText.assign, enabled: items.any(_canAssign)),
      (value: 'reidentify', label: MoFolderViewText.reidentify, enabled: !down && !busy && items.any(_canReidentify)),
      (value: 'locate', label: _canOpen ? MoFolderText.openLocation : MoFolderText.copyPath, enabled: locatable),
    ]);
    if (!mounted) return;
    switch (picked) {
      case 'assign':
        await _assignSelection(items);
      case 'reidentify':
        await _reidentifySelection(items);
      case 'locate':
        await _locate(it.rel, select: it.dir == null);
    }
  }

  /// 「已选」后面那段灰字：选中里有文件时写总大小（文件夹按里面的大小算），只有文件夹时写「N 个文件」。
  String _selectionMeta(List<_MoItem> items) {
    if (items.every((i) => i.dir != null)) return MoFolderText.nFiles(items.fold<int>(0, (s, i) => s + i.dir!.videos));
    return moFileSize(items.fold<int>(0, (s, i) => s + i.bytes));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final node = _node;
    final px = moContentPaddingX(context);
    if (node == null || _parsed == null) {
      return Center(child: Text(MoFolderText.emptyFolder, style: MoText.bodySm.copyWith(color: c.textTertiary)));
    }
    final source = _source;
    final down = widget.index.unreachable(source);
    if (_remote && (down || _peer?.state == MoPeerState.connecting && node.children.isEmpty)) return _peerDown(context, node);
    final videos = _videos ?? const <MoFolderFile>[];
    final extras = widget.index.extrasOf(node.key);
    final last = widget.index.sources[source.key]?.lastScanAt;
    final now = (widget.clock ?? DateTime.now)();
    final files = videos.length + extras.length;
    final extraBytes = extras.fold<int>(0, (s, e) => s + (e.size ?? 0));
    final dirBytes = node.children.fold<int>(0, (s, d) => s + d.bytes);
    final dirFiles = node.children.fold<int>(0, (s, d) => s + d.videos);
    final meta = MoFolderText.meta(
      dirs: node.children.length,
      files: files + dirFiles,
      // 视频读到了用它们的大小（索引里记的和它一样，测试里不一样时以读到的为准）。
      size: moFileSize((_videos == null ? node.directBytes : videos.fold<int>(0, (s, v) => s + v.size)) + extraBytes + dirBytes),
      unrecognized: 0,
    );
    // 文件夹里的视频一个都没认出来：灰字后面直接一个「指定番剧」。
    final noneRecognized = !_remote && _assignable(node) && node.videos > 0 && node.unrecognized == node.videos;
    final parent = node.parent;
    final items = _items(node, videos, extras);
    _lastItems = items;
    _sel.setOrder([for (final i in items) i.key]);
    if (_videos != null) _selectWanted();
    final view = MoFolderViewPref.instance.value;
    // 地址栏右边的「更多」：打开番剧页、指定番剧、打开位置 / 复制路径（不单独放键），重新识别该文件夹内容。
    final menu = [
      ..._folderMenu(node, keyPrefix: 'mo-folder-bar-more', openSeries: true),
      if (!_remote && !down && !_scanning) MoMenuButtonItem(MoFolderText.reidentify, () => unawaited(_reidentify()), key: 'mo-folder-bar-more-reidentify'),
    ];
    final empty = node.children.isEmpty && files == 0 && _videos != null;
    return MoSelectionKeys(
      focusNode: _keys,
      selection: _sel,
      columns: () => view == MoFolderView.detail ? 0 : _columns,
      onOpen: (k) {
        final it = _itemOf(k);
        if (it != null) _open(it);
      },
      child: MoSelectionBackground(
        selection: _sel,
        focusNode: _keys,
        child: ListView(
          key: ValueKey('mo-folder-page-${widget.folderKey}'),
          padding: EdgeInsets.fromLTRB(px, MoSize.layout.contentPaddingTop, px, MoSpace.s11),
          children: [
            MoSelectClaim(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (down) ...[
                  Container(
                    key: const ValueKey('mo-folder-unreachable'),
                    padding: const EdgeInsets.fromLTRB(MoSpace.s6, MoSpace.s4, MoSpace.s4, MoSpace.s4),
                    decoration: BoxDecoration(color: c.surfaceSunken, border: Border.all(color: c.borderSubtle), borderRadius: BorderRadius.circular(MoRadius.lg)),
                    child: Row(children: [
                      Icon(Icons.info_outlined, size: MoSize.icon.md, color: c.textSecondary),
                      const SizedBox(width: MoSpace.s5),
                      Expanded(
                        child: Text(MoFolderText.unreachableBanner(MoSourceName.of(source), last == null ? null : moScanWhen(last, now)),
                            style: MoText.bodySm.copyWith(color: c.textPrimary)),
                      ),
                      MoButton(key: const ValueKey('mo-folder-retry'), label: MoFolderText.retry, small: true, onTap: () => unawaited(_list(force: true))),
                    ]),
                  ),
                  const SizedBox(height: MoSpace.s6),
                ],
                MoFolderBar(
                  segments: moFolderSegments(node, onOpen: widget.onOpenFolder),
                  // 在来源的最上面一层，「上一级」到「全部来源」。
                  onUp: () => widget.onOpenFolder(parent?.key),
                  actions: [
                    if (_scanning)
                      const SizedBox(width: 32, height: 28, child: Center(child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))))
                    else
                      // 刷新图标。
                      MoIconButton(
                        key: const ValueKey('mo-folder-rescan'),
                        icon: Icons.refresh_rounded,
                        small: true,
                        tooltip: MoFolderText.refresh,
                        onTap: down || node.virtual ? null : () => unawaited(_refresh()),
                      ),
                    if (menu.isNotEmpty) moMoreButton(menu, key: const ValueKey('mo-folder-bar-more')),
                  ],
                ),
                const SizedBox(height: MoSpace.s3),
                _toolbar(context, meta: meta, noneRecognized: noneRecognized, node: node, down: down, view: view),
                const SizedBox(height: MoSpace.s4),
              ]),
            ),
            if (empty)
              Padding(
                key: const ValueKey('mo-folder-empty'),
                padding: const EdgeInsets.only(top: MoSpace.s11),
                child: Column(children: [
                  Icon(Icons.folder_open_outlined, size: MoSize.icon.empty, color: c.textTertiary),
                  const SizedBox(height: MoSpace.s5),
                  Text(MoFolderText.emptyFolder, style: MoText.bodySm.copyWith(color: c.textSecondary)),
                ]),
              )
            else if (view == MoFolderView.detail)
              LayoutBuilder(builder: (context, box) => _table(context, node, items, down: down, width: box.maxWidth))
            else
              _icons(context, items, view: view, down: down),
          ],
        ),
      ),
    );
  }

  bool _connecting = false;

  /// 「重试」：再连一次；连上了就把这一层现列出来。
  Future<void> _retryPeer() async {
    final id = _peer?.host.id;
    if (id == null || _connecting) return;
    setState(() => _connecting = true);
    await MoPeerSync.instance.sync(id, fresh: true);
    if (!mounted) return;
    setState(() => _connecting = false);
    if (!widget.index.unreachable(_source)) await _list(force: true);
  }

  /// 另一台摩多连不上：地址栏照旧，下面是空状态。上次列过的文件不显示，连不上时它们也放不了。第一次连接还没有结果时只转圈。
  Widget _peerDown(BuildContext context, MoDirNode node) {
    final c = context.mo;
    final px = moContentPaddingX(context);
    final peer = _peer;
    final name = MoSourceName.of(_source);
    final token = peer?.state == MoPeerState.badToken;
    final first = peer?.state == MoPeerState.connecting;
    return Padding(
      key: ValueKey('mo-folder-page-${widget.folderKey}'),
      padding: EdgeInsets.fromLTRB(px, MoSize.layout.contentPaddingTop, px, MoSpace.s11),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        MoFolderBar(
          segments: moFolderSegments(node, onOpen: widget.onOpenFolder),
          onUp: () => widget.onOpenFolder(node.parent?.key),
          actions: const [
            MoIconButton(key: ValueKey('mo-folder-rescan'), icon: Icons.refresh_rounded, small: true, tooltip: MoFolderText.refresh, onTap: null),
          ],
        ),
        Expanded(
          child: Center(
            child: first
                ? const SizedBox(
                    key: ValueKey('mo-folder-peer-connecting'), width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : Column(key: const ValueKey('mo-folder-peer-down'), mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.cloud_off_outlined, size: MoSize.icon.empty, color: c.textTertiary),
                    const SizedBox(height: MoSpace.s5),
                    Text(token ? MoFolderText.peerTokenTitle(name) : MoFolderText.peerDown(name),
                        textAlign: TextAlign.center, style: MoText.body.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
                    const SizedBox(height: MoSpace.s2),
                    Text(token ? MoFolderText.peerTokenBody : MoFolderText.peerDownBody,
                        textAlign: TextAlign.center, style: MoText.bodySm.copyWith(color: c.textSecondary)),
                    const SizedBox(height: MoSpace.s7),
                    if (token)
                      MoButton(
                          key: const ValueKey('mo-folder-peer-edit'),
                          label: MoFolderText.peerEdit,
                          onTap: () => unawaited(moEditPeer(context, peer!.host.id)))
                    else
                      MoButton(
                          key: const ValueKey('mo-folder-peer-retry'),
                          label: MoFolderText.retry,
                          onTap: _connecting ? null : () => unawaited(_retryPeer())),
                  ]),
          ),
        ),
      ]),
    );
  }

  /// 地址栏下面的工具条：左边平时是灰字，选中以后是「已选 N 项」、总大小、「指定番剧」「重新识别」「×」；右边是看法键。
  Widget _toolbar(BuildContext context,
      {required String meta, required bool noneRecognized, required MoDirNode node, required bool down, required MoFolderView view}) {
    final c = context.mo;
    final sel = _selectedItems;
    final busy = _scanning || _working;
    final left = <Widget>[];
    if (sel.isEmpty) {
      final busyText = _scanning ? MoFolderText.scanning : (_working ? MoFolderViewText.reidentifying : null);
      left.add(Flexible(
        child: moMetaLine(context,
            key: const ValueKey('mo-folder-meta'),
            text: busyText ?? meta,
            unrecognized: busyText == null && !_remote ? node.unrecognized : 0,
            linkKey: const ValueKey('mo-folder-meta-unrecognized'),
            onUnrecognized: widget.onOpenUnrecognized,
            style: MoText.num(MoText.bodySm).copyWith(color: c.textTertiary)),
      ));
      if (noneRecognized && !busy) {
        left.addAll([
          const SizedBox(width: MoSpace.s4),
          MoButton(
              key: const ValueKey('mo-folder-assign'),
              label: MoFolderText.assign,
              kind: MoButtonKind.ghost,
              small: true,
              onTap: () => unawaited(_assign(node.rel))),
        ]);
      }
    } else {
      final canAssign = sel.any(_canAssign);
      final canRe = sel.any(_canReidentify);
      left.addAll([
        Text(MoFolderViewText.selected(sel.length),
            key: const ValueKey('mo-folder-selected'), style: MoText.num(MoText.bodySm).copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
        const SizedBox(width: MoSpace.s4),
        // 重新识别跑的时候：转圈加「正在识别…」，两个键禁用，跑完照旧选着。
        if (_working) ...[
          const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(key: ValueKey('mo-folder-working'), strokeWidth: 1.5)),
          const SizedBox(width: MoSpace.s3),
        ],
        Flexible(
          child: Text(_working ? MoFolderViewText.reidentifying : _selectionMeta(sel),
              key: const ValueKey('mo-folder-selected-meta'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: MoText.num(MoText.bodySm).copyWith(color: c.textTertiary)),
        ),
        const SizedBox(width: MoSpace.s6),
        // 另一台摩多上的文件：指定、重新识别都在那台上做。
        if (!_remote) ...[
          MoButton(
            key: const ValueKey('mo-folder-sel-assign'),
            label: MoFolderViewText.assign,
            small: true,
            // 选中的只有不是作品文件夹的文件夹（下面又分了几部）：禁用，悬停说为什么。
            tooltip: !canAssign && sel.any((i) => i.dir != null && i.dir!.videos > 0) ? MoFolderText.notOneSeries : null,
            onTap: canAssign && !busy ? () => unawaited(_assignSelection(sel)) : null,
          ),
          const SizedBox(width: MoSpace.s4),
          MoButton(
            key: const ValueKey('mo-folder-sel-reidentify'),
            label: MoFolderViewText.reidentify,
            small: true,
            onTap: canRe && !busy && !down ? () => unawaited(_reidentifySelection(sel)) : null,
          ),
          const SizedBox(width: MoSpace.s4),
        ],
        MoIconButton(key: const ValueKey('mo-folder-sel-clear'), icon: Icons.close_rounded, small: true, tooltip: MoFolderViewText.clear, onTap: _sel.clear),
      ]);
    }
    return ConstrainedBox(
      key: const ValueKey('mo-folder-tool'),
      constraints: BoxConstraints(minHeight: MoSize.control.heightMd),
      child: Row(children: [
        Expanded(child: Row(children: left)),
        const SizedBox(width: MoSpace.s4),
        MoFolderViewButton(
          value: view,
          onChanged: (v) {
            debugPrint('[MoFolderPage] 看法 ${v.name}');
            unawaited(MoFolderViewPref.instance.choose(v));
          },
        ),
      ]),
    );
  }

  // ------------------------------------------------------------------ 详细信息

  /// 拖着的是哪一条分界（[MoColumnHandle]）：拖的时候那一条一直画到列表底。
  String? _dragging;
  bool _headHover = false;

  Widget _table(BuildContext context, MoDirNode node, List<_MoItem> items, {required bool down, required double width}) {
    final c = context.mo;
    final compact = MediaQuery.sizeOf(context).width < MoSize.layout.breakpointCompact;
    // 列宽：名称后面几列能拖，名称列吃剩下的（至少 120）。表格两边各有 space-3
    // 的内边距；图标、间隔、操作那几块是固定的。窗口小于 1100 只留「识别为」。
    final actionsWidth = MoSpace.s4 + MoSize.control.iconButtonSm * 2;
    final rest = width - MoSpace.s3 * 2 - (MoSize.icon.sm + MoSpace.s5) - MoSpace.s5 - actionsWidth;
    final columns = moFolderColumnWidths(MoFolderColumns.instance.value, compact: compact, rest: rest);
    final shown = [for (final col in MoFolderCol.values) if (moFolderColumnWidth(columns, col) > 0) col];
    final asWidth = columns.recognized;
    final typeWidth = columns.type;
    final sizeWidth = columns.size;
    final modWidth = columns.modified;
    final now = (widget.clock ?? DateTime.now)();
    final cell = MoText.num(MoText.caption).copyWith(color: c.textTertiary);
    final head = MoText.caption.copyWith(color: c.textTertiary);
    final subtitles = moSiblingSubtitles(node.children, visible: 48);
    // 旧版的摩多不说认成了什么，没打开过的文件夹里有几个文件也不知道：都空着。
    final old = _remote && (_peer?.legacy ?? false);
    Widget moreOf(List<MoMenuButtonItem> Function() items, String key) =>
        _remote ? SizedBox(width: MoSize.control.iconButtonSm) : moMoreButton(items(), key: ValueKey(key));
    Widget row(int i,
        {required _MoItem item,
        required IconData icon,
        required Widget name,
        Widget? as,
        String type = '',
        String size = '',
        DateTime? modified,
        Widget? play,
        required Widget more}) {
      final selected = _sel.contains(item.key);
      final prev = i > 0 && _sel.contains(items[i - 1].key);
      final next = i < items.length - 1 && _sel.contains(items[i + 1].key);
      const r = Radius.circular(MoRadius.md);
      return MoSelectable(
        key: ValueKey(item.rowKey),
        selected: selected,
        semanticLabel: item.name,
        onSelect: ({required ctrl, required shift}) => _sel.click(item.key, ctrl: ctrl, shift: shift),
        onOpen: () => _open(item),
        onContextMenu: (at) => unawaited(_contextMenu(item, at)),
        builder: (context, hovered) => Container(
          key: _want == item.rel ? _wanted : null,
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: MoSpace.s3),
          decoration: BoxDecoration(
            color: selected ? c.stateSelected : (hovered ? c.stateHover : null),
            // 连着选中的几行连成一块，只有头尾有圆角。
            borderRadius: selected
                ? BorderRadius.only(topLeft: prev ? Radius.zero : r, topRight: prev ? Radius.zero : r, bottomLeft: next ? Radius.zero : r, bottomRight: next ? Radius.zero : r)
                : BorderRadius.circular(MoRadius.md),
          ),
          child: Row(children: [
            Icon(icon, size: MoSize.icon.sm, color: c.textSecondary),
            const SizedBox(width: MoSpace.s5),
            Expanded(child: name),
            const SizedBox(width: MoSpace.s5),
            if (asWidth > 0) SizedBox(width: asWidth, child: as ?? const SizedBox()),
            if (typeWidth > 0)
              SizedBox(
                width: typeWidth,
                child: Padding(
                  padding: const EdgeInsets.only(left: MoSpace.s5),
                  child: Text(type, maxLines: 1, overflow: TextOverflow.ellipsis, style: cell),
                ),
              ),
            // 「大小」靠左，和别的列一样左边空 space-5。
            // 别照 Windows 改回靠右：Windows 的大小在最后一列所以靠右，这里最后一列是别的内容。
            if (sizeWidth > 0)
              SizedBox(
                width: sizeWidth,
                child: Padding(
                  padding: const EdgeInsets.only(left: MoSpace.s5),
                  child: Text(size, maxLines: 1, overflow: TextOverflow.ellipsis, style: cell),
                ),
              ),
            if (modWidth > 0)
              SizedBox(
                width: modWidth,
                child: Padding(
                  padding: const EdgeInsets.only(left: MoSpace.s5),
                  child: Text(modified == null ? '' : MoFolderText.modified(modified, now), maxLines: 1, overflow: TextOverflow.ellipsis, style: cell),
                ),
              ),
            const SizedBox(width: MoSpace.s4),
            SizedBox(width: MoSize.control.iconButtonSm, child: play == null ? null : MoSelectClaim(child: play)),
            MoSelectClaim(child: more),
          ]),
        ),
      );
    }

    // 表头的一格：点了按这一列排，再点正序倒序换过来；正在排的那一列后面一个小箭头。
    Widget headCell(MoFolderSort col, String label) {
      final on = _sort == col;
      return Align(
        alignment: Alignment.centerLeft,
        child: MoPressable(
          key: ValueKey('mo-folder-sort-${col.name}'),
          onTap: () => _sortBy(col),
          semanticLabel: label,
          focusRadius: MoRadius.sm,
          builder: (context, state) => Row(mainAxisSize: MainAxisSize.min, children: [
            Text(label, style: head.copyWith(color: on || state.hovered ? c.textSecondary : c.textTertiary)),
            if (on) ...[
              const SizedBox(width: MoSpace.s1),
              Icon(_ascending ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                  key: ValueKey('mo-folder-sort-arrow-${col.name}'), size: MoSize.icon.xs, color: c.textSecondary),
            ],
          ]),
        ),
      );
    }

    Widget nameText(String s, {String? sub}) => Tooltip(
          message: s,
          waitDuration: const Duration(milliseconds: 600),
          child: sub == null
              ? Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary))
              : Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.micro.copyWith(color: c.textTertiary)),
                ]),
        );

    // 视频的名字那一格加播放进度：看到一半，名字下面 2px 的条，从名字左边到这一格右边、离行底 6；
    // 看完了，名字后面一个 14 的对勾。行高 40。
    Widget playName(MoFolderFile v) {
      final mark = _progress.of(v);
      if (mark.state == MoPlayState.none) return nameText(v.name);
      return SizedBox(
        height: 40,
        child: Stack(children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Row(children: [
              Flexible(child: nameText(v.name)),
              if (mark.state == MoPlayState.done) ...[const SizedBox(width: MoSpace.s2), MoPlayDoneCheck(key: ValueKey('mo-play-done-${v.relPath}'))],
            ]),
          ),
          if (mark.state == MoPlayState.partial)
            Positioned(left: 0, right: 0, bottom: 6, height: 2, child: MoPlayBar(mark.progress, key: ValueKey('mo-play-bar-${v.relPath}'))),
        ]),
      );
    }

    final cols = MoFolderColumns.instance;
    // 列标题之间的分界：叠在表头上、不占宽度（行和表头的列照旧对齐），点列标题排序不受影响。每一条在它右边那一列的左边；
    // 名称和第一列之间的那条在间隔的正中。
    const half = MoColumnHandle.hitWidth / 2;
    final edges = <MoFolderCol, double>{};
    var x = MoSpace.s3 + width - MoSpace.s3 * 2 - actionsWidth;
    for (final col in shown.reversed) {
      x -= moFolderColumnWidth(columns, col);
      edges[col] = x;
    }
    if (shown.isNotEmpty) edges[shown.first] = edges[shown.first]! - MoSpace.s5 / 2;
    final fixedTotal = asWidth + typeWidth + sizeWidth + modWidth;
    double base(MoFolderCol col) => moFolderColumnWidth(_dragBase, col);
    Widget handle(int at) {
      final col = shown[at];
      return Positioned(
        left: edges[col]! - half,
        top: 0,
        bottom: 0,
        child: MoColumnHandle(
          key: ValueKey('mo-folder-col-handle-${col.name}'),
          semanticLabel: MoFolderText.colLabel(col),
          showLine: _headHover && _dragging == null,
          onDragStart: () {
            _dragBase = columns;
            setState(() => _dragging = col.name);
          },
          onDrag: (total) => at == 0
              ? cols.dragFirstEdge(col, total, start: base(col), maxWidth: rest - (fixedTotal - moFolderColumnWidth(columns, col)) - MoFolderWidths.minName)
              : cols.dragBetween(shown[at - 1], col, total, startLeft: base(shown[at - 1]), startRight: base(col)),
          onDragEnd: () {
            setState(() => _dragging = null);
            cols.finish();
          },
          onReset: () {
            cols.value = cols.value.withWidth(col, null);
            cols.finish();
          },
        ),
      );
    }

    Widget headOf(MoFolderCol col) => switch (col) {
          MoFolderCol.recognized => SizedBox(width: asWidth, child: headCell(MoFolderSort.recognized, MoFolderText.colAs)),
          MoFolderCol.type => SizedBox(
              width: typeWidth,
              child: Padding(padding: const EdgeInsets.only(left: MoSpace.s5), child: headCell(MoFolderSort.type, MoFolderText.colType))),
          MoFolderCol.size => SizedBox(
              width: sizeWidth,
              child: Padding(padding: const EdgeInsets.only(left: MoSpace.s5), child: headCell(MoFolderSort.size, MoFolderText.colSize))),
          MoFolderCol.modified => SizedBox(
              width: modWidth,
              child: Padding(padding: const EdgeInsets.only(left: MoSpace.s5), child: headCell(MoFolderSort.modified, MoFolderText.colModified))),
        };
    final rows = <Widget>[
      MouseRegion(
        onEnter: (_) => setState(() => _headHover = true),
        onExit: (_) => setState(() => _headHover = false),
        // 右键列标题：选显示哪几列；左键照旧排序。
        child: GestureDetector(
          key: const ValueKey('mo-folder-head'),
          behavior: HitTestBehavior.opaque,
          onSecondaryTapUp: (d) => unawaited(_columnMenu(d.globalPosition)),
          child: Stack(clipBehavior: Clip.none, children: [
            Container(
              height: 32,
              margin: const EdgeInsets.symmetric(horizontal: MoSpace.s3),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
              child: Row(children: [
                SizedBox(width: MoSize.icon.sm + MoSpace.s5),
                Expanded(child: headCell(MoFolderSort.name, MoFolderText.colName)),
                const SizedBox(width: MoSpace.s5),
                for (final col in shown) headOf(col),
                SizedBox(width: actionsWidth),
              ]),
            ),
            for (var i = 0; i < shown.length; i++) handle(i),
          ]),
        ),
      ),
      const SizedBox(height: MoSpace.s2),
    ];
    for (var i = 0; i < items.length; i++) {
      final it = items[i];
      final d = it.dir;
      final v = it.video;
      final e = it.extra;
      if (d != null) {
        // 子文件夹在前，「识别为」一栏写里面（连同子目录）有几个未识别（都认出来了空着），大小一栏写有几个文件。
        rows.add(row(
          i,
          item: it,
          icon: Icons.folder_outlined,
          name: nameText(d.name, sub: subtitles[d.key]),
          as: d.unrecognized > 0 && !_remote
              ? Text(MoFolderText.nUnrecognized(d.unrecognized),
                  key: ValueKey('mo-folder-dir-unrecognized-${d.key}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MoText.num(MoText.bodySm).copyWith(color: c.statusWarning))
              : null,
          type: moFolderType.label,
          size: old && d.videos == 0 ? '' : MoFolderText.nFiles(d.videos),
          modified: d.modified,
          more: moreOf(() => _folderMenu(d, keyPrefix: 'mo-folder-dir-more'), 'mo-folder-dir-more-${d.key}'),
        ));
      } else if (v != null) {
        Widget as;
        if (!v.recognized && _remote) {
          as = old ? const SizedBox() : Text(MoFolderText.unrecognized, style: MoText.bodySm.copyWith(color: c.textTertiary));
        } else if (!v.recognized) {
          as = Row(children: [
            Text(MoFolderText.unrecognized, style: MoText.bodySm.copyWith(color: c.textTertiary)),
            const SizedBox(width: MoSpace.s4),
            MoSelectClaim(
              child: MoButton(
                key: ValueKey('mo-folder-assign-file-${v.relPath}'),
                label: MoFolderText.assignOne,
                kind: MoButtonKind.ghost,
                small: true,
                onTap: () => unawaited(_assign(moRecognitionGroupDir(v.dirPath), fileRelPath: v.relPath)),
              ),
            ),
          ]);
        } else {
          final ep = moEpisodeLabel(MoReleaseName.parse(v.name), subjectEpisode: v.episodeNumber) ?? '';
          final title = _seriesName(v.subjectId!, v.seriesTitle ?? '');
          // 番名可以点（进番剧页），放不下时省略；「第 3 集」不省略。
          as = Row(children: [
            Flexible(
              child: MoSelectClaim(
                child: MoPressable(
                  key: ValueKey('mo-folder-series-${v.relPath}'),
                  onTap: () => widget.onOpenSeries(v.subjectId!),
                  semanticLabel: title,
                  builder: (context, state) => Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MoText.bodySm.copyWith(color: c.textPrimary, decoration: state.hovered ? TextDecoration.underline : null)),
                ),
              ),
            ),
            if (ep.isNotEmpty) Text(' $ep', style: MoText.bodySm.copyWith(color: c.textPrimary)),
          ]);
        }
        rows.add(row(
          i,
          item: it,
          icon: Icons.movie_outlined,
          name: playName(v),
          as: as,
          type: moFileTypeOf(v.name).label,
          size: moFileSize(v.size),
          modified: v.modified,
          play: MoIconButton(
            key: ValueKey('mo-folder-play-${v.relPath}'),
            icon: Icons.play_arrow_rounded,
            small: true,
            tooltip: MoFolderText.play,
            onTap: down ? null : () => unawaited(moPlayVideoPath(v.playablePath)),
          ),
          more: moreOf(() => [
            MoMenuButtonItem(MoFolderText.assign, () => unawaited(_assign(moRecognitionGroupDir(v.dirPath), fileRelPath: v.relPath)), key: 'mo-folder-more-assign'),
            MoMenuButtonItem(_canOpen ? MoFolderText.openLocation : MoFolderText.copyPath, () => unawaited(_locate(v.relPath, select: true)),
                key: 'mo-folder-more-locate'),
          ], 'mo-folder-more-${v.relPath}'),
        ));
      } else if (e != null) {
        rows.add(row(
          i,
          item: it,
          icon: moFileKindOf(e.name) == MoFileKind.subtitle ? Icons.subtitles_outlined : Icons.insert_drive_file_outlined,
          name: nameText(e.name),
          type: moFileTypeOf(e.name).label,
          size: e.size == null ? '' : moFileSize(e.size!),
          modified: e.modified,
          more: moreOf(() => [
            MoMenuButtonItem(_canOpen ? MoFolderText.openLocation : MoFolderText.copyPath, () => unawaited(_locate(it.rel, select: true)),
                key: 'mo-folder-more-locate'),
          ], 'mo-folder-more-${it.rel}'),
        ));
      }
    }
    final line = _dragging == null ? null : edges[MoFolderCol.values.byName(_dragging!)];
    // 列表左右各往外让出 space-3，文字和上面的地址栏、灰字对齐。
    return Transform.translate(
      offset: const Offset(-MoSpace.s3, 0),
      child: Stack(key: const ValueKey('mo-folder-table'), children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
        if (line != null)
          Positioned(
            key: const ValueKey('mo-folder-col-line'),
            left: line,
            top: 0,
            bottom: 0,
            child: IgnorePointer(child: Container(width: 1, color: c.borderStrong)),
          ),
      ]),
    );
  }

  // ------------------------------------------------------------------ 图标看法

  Widget _icons(BuildContext context, List<_MoItem> items, {required MoFolderView view, required bool down}) {
    MoTileData data(_MoItem it) {
      final d = it.dir;
      if (d != null) {
        return MoTileData(
            key: it.key,
            kind: MoTileKind.folder,
            name: d.name,
            detail: [MoFolderText.nFiles(d.videos), if (d.unrecognized > 0) MoFolderText.nUnrecognized(d.unrecognized)].join(' · '));
      }
      final v = it.video;
      if (v != null) {
        final play = down ? null : () => unawaited(moPlayVideoPath(v.playablePath));
        // 本机文件才截图（网络来源要隔着网络读，先不做）
        final still = v.source.kind == MoSourceKind.local
            ? MoStillSource(path: v.playablePath, size: v.size, modifiedMs: v.modified?.millisecondsSinceEpoch)
            : null;
        if (!v.recognized) {
          return MoTileData(
              key: it.key,
              kind: MoTileKind.video,
              name: v.name,
              still: still,
              detail: '${MoFolderText.unrecognized} · ${moFileSize(v.size)}',
              onPlay: play,
              mark: _progress.of(v));
        }
        final ep = moEpisodeLabel(MoReleaseName.parse(v.name), subjectEpisode: v.episodeNumber);
        final title = _seriesName(v.subjectId!, v.seriesTitle ?? '');
        return MoTileData(
          key: it.key,
          kind: MoTileKind.video,
          name: v.name,
          posterPath: widget.seriesIndex?.entryOf(v.subjectId!)?.posterPath,
          still: still,
          episode: ep,
          detail: '${[title, if (ep != null) ep].join(' ')} · ${moFileSize(v.size)}',
          onPlay: play,
          mark: _progress.of(v),
        );
      }
      final e = it.extra!;
      return MoTileData(
        key: it.key,
        kind: moFileKindOf(e.name) == MoFileKind.subtitle ? MoTileKind.subtitle : MoTileKind.other,
        name: e.name,
        detail: e.size == null ? '' : moFileSize(e.size!),
      );
    }

    return MoFolderIconGrid(
      view: view,
      count: items.length,
      onColumns: (n) => _columns = n,
      itemBuilder: (context, i, w) {
        final it = items[i];
        final selected = _sel.contains(it.key);
        return MoSelectable(
          key: ValueKey(it.rowKey),
          selected: selected,
          semanticLabel: it.name,
          onSelect: ({required ctrl, required shift}) => _sel.click(it.key, ctrl: ctrl, shift: shift),
          onOpen: () => _open(it),
          onContextMenu: (at) => unawaited(_contextMenu(it, at)),
          builder: (context, hovered) => KeyedSubtree(
              key: _want == it.rel ? _wanted : null, child: MoFolderTile(view: view, data: data(it), selected: selected, hovered: hovered)),
        );
      },
    );
  }
}

/// 文件夹页里的一项：子文件夹、视频、别的文件（字幕、压缩包……）。
class _MoItem {
  _MoItem.dir(MoDirNode d)
      : dir = d,
        video = null,
        extra = null,
        rel = d.rel,
        key = 'd:${d.key}';
  _MoItem.video(MoFolderFile v)
      : dir = null,
        video = v,
        extra = null,
        rel = v.relPath,
        key = 'f:${v.relPath}';
  _MoItem.extra(MoListedEntry e, String relPath)
      : dir = null,
        video = null,
        extra = e,
        rel = relPath,
        key = 'f:$relPath';

  final MoDirNode? dir;
  final MoFolderFile? video;
  final MoListedEntry? extra;
  final String rel;
  final String key;

  String get name => dir?.name ?? video?.name ?? extra!.name;
  int get bytes => dir?.bytes ?? video?.size ?? extra?.size ?? 0;

  /// 行、格的键（测试和截图集用；和原来的写法一样）。
  String get rowKey => dir != null ? 'mo-folder-dir-${dir!.key}' : 'mo-folder-file-$rel';
}

// ==================================================================== 全部来源

/// 右栏 · 全部来源：地址栏那一行（「上一级」禁用、右边「管理来源」）、灰字、一个来源一块（像「此电脑」
/// 里的磁盘），最窄 300、排成栅格。单击选中，双击进去，进去以后才列它的扫描目录。「重新扫描」只在每一块的「更多」里。
/// 灰字一行，后面跟一个能点的「N 个未识别」：点了进「未识别的文件」。没给 [onUnrecognized] 时照普通灰字写。
Widget moMetaLine(
  BuildContext context, {
  Key? key,
  required String text,
  required int unrecognized,
  String? unrecognizedText,
  Key? linkKey,
  VoidCallback? onUnrecognized,
  required TextStyle style,
}) {
  final link = unrecognizedText ?? MoFolderText.nUnrecognized(unrecognized);
  final hasText = text.isNotEmpty && text != MoFolderText.noFiles;
  if (unrecognized <= 0 || onUnrecognized == null) {
    return Text(unrecognized > 0 ? [if (hasText) text, link].join(' · ') : text,
        key: key, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
  }
  final c = context.mo;
  return Row(key: key, mainAxisSize: MainAxisSize.min, children: [
    if (hasText) Flexible(child: Text('$text · ', maxLines: 1, overflow: TextOverflow.ellipsis, style: style)),
    MoSelectClaim(
      child: MoPressable(
        key: linkKey,
        onTap: onUnrecognized,
        semanticLabel: link,
        builder: (context, state) => Text(link,
            maxLines: 1,
            style: style.copyWith(
                color: state.hovered ? c.accentText : c.statusWarning,
                decoration: state.hovered ? TextDecoration.underline : TextDecoration.none,
                decorationColor: c.accentText)),
      ),
    ),
  ]);
}

class MoAllSourcesPage extends StatefulWidget {
  const MoAllSourcesPage(
      {super.key, required this.index, required this.onOpenFolder, this.onOpenUnrecognized, this.onRescan, this.onRemove, this.downloadSavePath, this.clock});

  /// 「移除」一个本机文件夹（测试注入）；默认 [MoLibraryScope.removeLocalFolder] 再重读。
  final Future<void> Function(MoSourceRef source)? onRemove;

  /// 下载的保存位置（测试注入），移除时判断要不要用那一句确认。
  final Future<String> Function()? downloadSavePath;

  final MoFolderIndex index;
  final ValueChanged<String?> onOpenFolder;

  /// 点「N 个未识别」：进「未识别的文件」。
  final VoidCallback? onOpenUnrecognized;

  /// 「重新扫描」这个来源；默认 [MoLibraryScanner.scan]。
  final Future<void> Function(MoSourceRef source)? onRescan;
  final DateTime Function()? clock;

  @override
  State<MoAllSourcesPage> createState() => _MoAllSourcesPageState();
}

class _MoAllSourcesPageState extends State<MoAllSourcesPage> {
  final MoSelection _sel = MoSelection();
  final FocusNode _keys = FocusNode(debugLabel: 'MoAllSourcesPage.keys');
  int _columns = 1;

  @override
  void initState() {
    super.initState();
    _sel.addListener(_changed);
    widget.index.addListener(_changed);
    MoLibraryScanner.instance.addListener(_changed);
  }

  @override
  void didUpdateWidget(MoAllSourcesPage old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      old.index.removeListener(_changed);
      widget.index.addListener(_changed);
    }
  }

  @override
  void dispose() {
    _sel.removeListener(_changed);
    widget.index.removeListener(_changed);
    MoLibraryScanner.instance.removeListener(_changed);
    _keys.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// 进一个来源：来源那一层（下面是它的扫描目录）；没有这一层时进第一个扫描目录。
  String? _entryOf(MoFolderSource s) {
    final src = s.source;
    final top = widget.index.nodeOf(moFolderKey(src, ''));
    if (top != null) return top.key;
    for (final r in s.roots) {
      final n = widget.index.nodeOf(moFolderKey(src, r.relPath));
      if (n != null) return n.key;
    }
    return null;
  }

  Future<void> _rescan(MoSourceRef src) async {
    final f = widget.onRescan;
    if (f != null) return f(src);
    final peer = MoPeerSync.instance.peerOf(src);
    if (peer == null) return MoLibraryScanner.instance.scan(only: src).then((_) {});
    if (mounted) await moRescanPeer(context, peer);
  }

  /// 来源那一块的「移除」（本机文件夹）：先确认，只从媒体库去掉，文件不动。
  Future<void> _remove(MoSourceRef src) async {
    if (!await moConfirmRemoveFolder(context, src, savePath: widget.downloadSavePath) || !mounted) return;
    final remove = widget.onRemove ??
        (s) async {
          await MoLibraryScope().removeLocalFolder(s);
          await widget.index.refresh();
        };
    await remove(src);
  }

  void _open(MoFolderSource s) {
    final k = _entryOf(s);
    debugPrint('[MoAllSourcesPage] 进来源 ${k != null}');
    if (k != null) widget.onOpenFolder(k);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final px = moContentPaddingX(context);
    final now = (widget.clock ?? DateTime.now)();
    final index = widget.index;
    final sources = index.sources.values.toList()..sort((a, b) => moCompareSources(a.source, b.source));
    _sel.setOrder([for (final s in sources) s.source.key]);
    MoFolderSource? byKey(String k) => sources.where((s) => s.source.key == k).firstOrNull;
    return MoSelectionKeys(
      focusNode: _keys,
      selection: _sel,
      columns: () => _columns,
      onOpen: (k) {
        final s = byKey(k);
        if (s != null) _open(s);
      },
      child: MoSelectionBackground(
        selection: _sel,
        focusNode: _keys,
        child: ListView(
          key: const ValueKey('mo-folder-all-sources'),
          padding: EdgeInsets.fromLTRB(px, MoSize.layout.contentPaddingTop, px, MoSpace.s11),
          children: [
            MoSelectClaim(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                MoFolderBar(
                  segments: moFolderSegments(null, onOpen: widget.onOpenFolder),
                  onUp: null,
                  actions: [
                    MoButton(
                      key: const ValueKey('mo-folder-manage'),
                      label: MoFolderText.manageSources,
                      small: true,
                      onTap: () => MoSettingsRouter.open(UnifiedSettingEntryIds.remoteMediaLibrary),
                    ),
                  ],
                ),
                const SizedBox(height: MoSpace.s3),
                // 工具条：只有灰字，选中来源时也不出「已选」；这一层不放看法键。
                ConstrainedBox(
                  constraints: BoxConstraints(minHeight: MoSize.control.heightMd),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: moMetaLine(context,
                        key: const ValueKey('mo-folder-all-summary'),
                        text: MoFolderText.summary(sources.length, index.folders.length),
                        unrecognized: index.unrecognizedTotal,
                        unrecognizedText: MoFolderText.unrecognizedCount(index.unrecognizedTotal),
                        linkKey: const ValueKey('mo-folder-all-unrecognized'),
                        onUnrecognized: widget.onOpenUnrecognized,
                        style: MoText.num(MoText.bodySm).copyWith(color: c.textTertiary)),
                  ),
                ),
                const SizedBox(height: MoSpace.s4),
              ]),
            ),
            LayoutBuilder(builder: (context, box) {
              const gap = MoSpace.s5;
              final cols = ((box.maxWidth + gap) / (300 + gap)).floor().clamp(1, 1 << 20);
              _columns = cols;
              final w = ((box.maxWidth - gap * (cols - 1)) / cols).floorToDouble();
              return Wrap(spacing: gap, runSpacing: gap, children: [
                for (final s in sources) SizedBox(width: w, child: _block(context, s, now)),
              ]);
            }),
          ],
        ),
      ),
    );
  }

  Widget _block(BuildContext context, MoFolderSource s, DateTime now) {
    final c = context.mo;
    final index = widget.index;
    final src = s.source;
    final tree = index.nodeOf(moFolderKey(src, ''));
    final (icon, kind) = switch (src.kind) {
      MoSourceKind.local => (Icons.computer_outlined, '文件夹'),
      MoSourceKind.webdav => (Icons.dns_outlined, MoFolderText.webdav),
      MoSourceKind.smb => (Icons.lan_outlined, MoFolderText.smb),
      MoSourceKind.moduo => (Icons.devices_outlined, moPeerSourceLabel),
    };
    final address = src.kind == MoSourceKind.local ? moFolderFullPath(src, '') : (src.address.isNotEmpty ? src.address : '');
    final folders = tree?.children.length ?? s.roots.length;
    final files = tree?.videos ?? 0;
    final unrecognized = tree?.unrecognized ?? 0;
    final peer = MoPeerSync.instance.peerOf(src);
    final old = peer?.legacy ?? false;
    // 旧版的摩多不给视频数，只知道打开过的那几层有几个，不写。未识别只数本机能处理的。
    final counts = MoFolderText.sourceCounts(folders: folders, videos: old ? 0 : files, unrecognized: 0);
    final scanner = MoLibraryScanner.instance;
    final scanning = peer != null
        ? peer.scanning
        : scanner.isForegroundScanning &&
            (scanner.scanningOnly?.key == src.key || (scanner.scanningOnly == null && scanner.progress.sourceLabel == MoSourceName.of(src)));
    final canRescan = peer == null || (peer.state == MoPeerState.online && !peer.scanning);
    final down = index.unreachable(src);
    final last = s.lastScanAt;
    final label = MoText.num(MoText.caption);
    Widget status;
    if (scanning) {
      // 那台只说在不在扫，不说扫了几个文件夹。
      final n = peer != null ? 0 : scanner.progress.dirsRead;
      status = Row(key: ValueKey('mo-folder-source-scanning-${src.key}'), children: [
        const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.5)),
        const SizedBox(width: MoSpace.s3),
        Flexible(
          child: Text(MoFolderText.sourceScanning(n), maxLines: 1, overflow: TextOverflow.ellipsis, style: label.copyWith(color: c.textTertiary)),
        ),
      ]);
    } else if (down) {
      status = Text(
          peer?.state == MoPeerState.badToken
              ? MoFolderText.peerTokenWrong
              : MoFolderText.sourceUnreachable(last == null ? null : moScanDay(last, now)),
          key: ValueKey('mo-folder-source-down-${src.key}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: label.copyWith(color: c.statusWarning));
    } else if (old) {
      status = Text(MoFolderText.peerOld,
          key: ValueKey('mo-folder-source-old-${src.key}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: label.copyWith(color: c.textSecondary));
    } else {
      status = Text(last == null ? '' : MoFolderText.scannedAt(moScanWhen(last, now)),
          maxLines: 1, overflow: TextOverflow.ellipsis, style: label.copyWith(color: c.textTertiary));
    }
    final selected = _sel.contains(src.key);
    return MoSelectable(
      key: ValueKey('mo-folder-source-${src.key}'),
      selected: selected,
      semanticLabel: MoSourceName.of(src),
      onSelect: ({required ctrl, required shift}) => _sel.click(src.key),
      onOpen: () => _open(s),
      // 右键：先选中，菜单和右上角的「更多」一样。
      onContextMenu: (at) async {
        _sel.press(src.key);
        final picked = await moShowSelectionMenu(context, at, [
          if (!old) (value: 'rescan', label: MoFolderText.rescan, enabled: canRescan),
          if (src.kind == MoSourceKind.local) (value: 'remove', label: MoRemoveFolderText.remove, enabled: true),
          (value: 'manage', label: MoFolderText.manageSources, enabled: true),
        ]);
        if (picked == 'rescan') unawaited(_rescan(src));
        if (picked == 'remove') unawaited(_remove(src));
        if (picked == 'manage') MoSettingsRouter.open(UnifiedSettingEntryIds.remoteMediaLibrary);
      },
      builder: (context, hovered) => Container(
        padding: const EdgeInsets.all(MoSpace.s6),
        decoration: BoxDecoration(
          color: selected ? Color.alphaBlend(c.stateSelected, c.surfaceRaised) : c.surfaceRaised,
          border: Border.all(color: selected ? c.borderStrong : (hovered ? c.borderDefault : c.borderSubtle)),
          borderRadius: BorderRadius.circular(MoRadius.lg),
        ),
        child: Stack(clipBehavior: Clip.none, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: c.surfaceSunken, borderRadius: BorderRadius.circular(MoRadius.md)),
              child: Icon(icon, size: MoSize.icon.lg, color: c.textSecondary),
            ),
            const SizedBox(width: MoSpace.s6),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(
                  padding: const EdgeInsets.only(right: MoSpace.s8),
                  child: Row(children: [
                    Flexible(
                      child: Tooltip(
                        message: MoSourceName.of(src),
                        waitDuration: const Duration(milliseconds: 600),
                        child: Text(MoSourceName.of(src),
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.body.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
                      ),
                    ),
                    const SizedBox(width: MoSpace.s4),
                    MoTag(kind, outline: true),
                  ]),
                ),
                const SizedBox(height: MoSpace.s1),
                Tooltip(
                  message: address,
                  waitDuration: const Duration(milliseconds: 600),
                  child: Text(address, maxLines: 1, overflow: TextOverflow.ellipsis, style: label.copyWith(color: c.textTertiary)),
                ),
                const SizedBox(height: MoSpace.s4 + MoSpace.s1),
                moMetaLine(context,
                    key: ValueKey('mo-folder-source-counts-${src.key}'),
                    text: counts,
                    unrecognized: peer == null ? unrecognized : 0,
                    linkKey: ValueKey('mo-folder-source-unrecognized-${src.key}'),
                    onUnrecognized: widget.onOpenUnrecognized,
                    style: label.copyWith(color: c.textTertiary)),
                const SizedBox(height: MoSpace.s1),
                status,
              ]),
            ),
          ]),
          Positioned(
            top: -MoSpace.s4,
            right: -MoSpace.s4,
            child: MoSelectClaim(
              child: moMoreButton([
                if (!old)
                  MoMenuButtonItem(MoFolderText.rescan, canRescan ? () => unawaited(_rescan(src)) : null,
                      key: 'mo-folder-source-rescan-${src.key}', icon: Icons.refresh_rounded),
                if (src.kind == MoSourceKind.local)
                  MoMenuButtonItem(MoRemoveFolderText.remove, () => unawaited(_remove(src)),
                      key: 'mo-folder-source-remove-${src.key}', icon: Icons.remove_circle_outline_rounded),
                MoMenuButtonItem(MoFolderText.manageSources, () => MoSettingsRouter.open(UnifiedSettingEntryIds.remoteMediaLibrary),
                    key: 'mo-folder-source-manage-${src.key}', icon: Icons.settings_outlined),
              ], key: ValueKey('mo-folder-source-more-${src.key}')),
            ),
          ),
        ]),
      ),
    );
  }
}
