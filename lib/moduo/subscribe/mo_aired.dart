import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nipaplay/settings/unified_settings_entries.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_page.dart';
import 'package:nipaplay/moduo/download/mo_torrent_fetch.dart';
import 'package:nipaplay/moduo/settings/mo_settings_network.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions_view.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';

// 订阅时（和打开自动下载时）一起下载已出的几集。

/// 文案。
abstract final class MoAiredText {
  static String title(int n) => '下载已出的 $n 集';
  static const autoTitle = '自动下载之后的新集';

  static String episode(double n) => n == n.roundToDouble() ? '${n.toInt()}' : '$n';

  /// 「第 1–4、6、8–10 集」；超过 4 段写「第 1–24 集里的 15 集」。[eps] 从小到大。
  static String episodes(List<double> eps) {
    final parts = <String>[];
    for (var i = 0; i < eps.length;) {
      var j = i;
      while (j + 1 < eps.length && eps[j + 1] - eps[j] == 1) {
        j++;
      }
      parts.add(i == j ? episode(eps[i]) : '${episode(eps[i])}–${episode(eps[j])}');
      i = j + 1;
    }
    if (parts.length > 4) return '第 ${episode(eps.first)}–${episode(eps.last)} 集里的 ${eps.length} 集';
    return '第 ${parts.join('、')} 集';
  }

  static String have(int n) => '已有 $n 集';
  static String size(int bytes, {required bool about}) => '${about ? '约 ' : ''}${MoDlText.bytes(bytes)}';
  static String noSpace(int need, int usable, {required bool about}) =>
      '要${about ? '约' : ''} ${MoDlText.bytes(need)}，能用的空间只有 ${MoDlText.bytes(usable < 0 ? 0 : usable)}';

  static String subscribe(int n) => '订阅并下载 $n 集';
  static String save(int n) => '保存并下载 $n 集';
  static String subscribedToast(String name, int n) => '已订阅 $name，添加了 $n 个任务';
  static String failed(int n) => '$n 个任务添加失败';
}

/// 一次规则检查里，已出、该下的几集：已经有的、看过的不算。
@immutable
class MoAired {
  const MoAired({this.entries = const [], this.have = 0});

  /// 不超过这么多集时默认勾上（一季的量）。
  static const int checkedUpTo = 13;

  factory MoAired.of(List<MoRuleCheck> checks) {
    final will = [for (final c in checks) if (c.willAdd && c.entry.episode != null) c.entry]
      ..sort((a, b) => a.episode!.compareTo(b.episode!));
    final adding = {for (final e in will) e.episode!};
    // 合规则、但是不用再下的：库里有、下载里有、别的订阅下过。只是看过的不算有。
    const not = {MoSkipReason.notMatching, MoSkipReason.noLink, MoSkipReason.watched};
    final have = {
      for (final c in checks)
        if (c.skip != null && !not.contains(c.skip) && c.entry.episode != null) c.entry.episode!,
    }..removeWhere(adding.contains);
    return MoAired(entries: will, have: have.length);
  }

  /// 几个组合起来：都发了的集只算一次，算在排前面的组上。[parts] 是各组还要下的。
  static ({MoAired all, List<MoAired> parts}) merge(List<MoAired> list) {
    final taken = <double>{};
    final parts = [
      for (final a in list) MoAired(entries: [for (final e in a.entries) if (taken.add(e.episode!)) e], have: a.have),
    ];
    return (
      all: MoAired(
        entries: [for (final a in parts) ...a.entries]..sort((a, b) => a.episode!.compareTo(b.episode!)),
        have: list.fold(0, (n, a) => a.have > n ? a.have : n),
      ),
      parts: parts,
    );
  }

  /// 要下的，集号从小到大，一集一条。
  final List<MoFeedEntry> entries;

  /// 已经有的集数：这台电脑和另一台摩多上的，还有正在下的。
  final int have;

  int get count => entries.length;

  bool get isEmpty => entries.isEmpty;

  int get bytes => entries.fold(0, (a, e) => a + (e.item.size ?? 0));
  bool get about => entries.any((e) => e.item.size == null);

  /// [usable]：能用的空间；查不到时 null，不拦。
  bool fits(int? usable) => usable == null || bytes <= usable;

  /// 「第 1–10 集 · 14.2 GB」
  String get brief => [
        MoAiredText.episodes([for (final e in entries) e.episode!]),
        if (bytes > 0) MoAiredText.size(bytes, about: about),
      ].join(' · ');

  /// 「第 1–10 集 · 14.2 GB · 已有 3 集」
  String get line => [brief, if (have > 0) MoAiredText.have(have)].join(' · ');
}

/// 能拿来下载的空间：剩余空间减去设置里的「剩余空间下限」。查不到（没连上，或者 [savePath] 不在
/// 下载器报剩余空间的那块盘上）时 null。
int? moUsableBytes(MoDownloads downloads, {required String savePath, required String defaultPath, required int minFreeBytes}) {
  final free = downloads.server.freeSpace;
  if (free == null || (savePath.isNotEmpty && moDifferentDisk(savePath, defaultPath))) return null;
  return free - minFreeBytes;
}

/// 下载 [entries]，加完出提示条。对话框已经关了，订阅也已经建好；加失败的留在订阅详情里，可以再下。
Future<void> moDownloadAired(
  BuildContext context,
  MoSubscriptions subs,
  MoSubscription sub,
  List<MoFeedEntry> entries, {
  required String Function(int n) done,
  VoidCallback? onTasks,
}) =>
    moDownloadAiredOf(context, subs, [(sub, entries)], done: done, onTasks: onTasks);

/// 一部番的几条订阅各下各的，提示条只出一次。
Future<void> moDownloadAiredOf(
  BuildContext context,
  MoSubscriptions subs,
  List<(MoSubscription, List<MoFeedEntry>)> parts, {
  required String Function(int n) done,
  VoidCallback? onTasks,
}) async {
  final total = parts.fold(0, (a, p) => a + p.$2.length);
  if (total == 0) return;
  var n = 0;
  for (final (sub, entries) in parts) {
    if (entries.isEmpty) continue;
    try {
      n += await subs.download(sub, entries);
    } catch (e) {
      // 写订阅库失败（比如外部进程占着库超过 busy_timeout）。
      debugPrint('[MoSubscriptions] 下载已出的几集没做完：${e.runtimeType}');
    }
  }
  if (!context.mounted) return;
  if (n > 0) BlurSnackBar.show(context, done(n), actionText: onTasks == null ? null : MoSubText.goTasks, onAction: onTasks);
  if (n < total && !moShowFetchFailure(context, subs)) {
    BlurSnackBar.show(context, MoAiredText.failed(total - n),
        actionText: onTasks == null ? null : MoSubText.goTasks, onAction: onTasks);
  }
}

/// 上一次下载里有取种子文件失败的：提示条写原因，连不上的带「网络设置」。
bool moShowFetchFailure(BuildContext context, MoSubscriptions subs) {
  final err = subs.lastDownloadError;
  if (err == null || err.error is! MoTorrentFetchException) return false;
  final e = err.error as MoTorrentFetchException;
  final settings = MoDlText.torrentFetchNeedsSettings(e);
  BlurSnackBar.show(
    context,
    MoDlText.torrentFetchToast(e, err.host),
    actionText: settings ? MoNetText.networkSettings : null,
    onAction: settings ? () => MoSettingsRouter.open(UnifiedSettingEntryIds.network) : null,
  );
  return true;
}

// ==================================================================== 卡片

/// 几个勾选项放在一张描边的卡片里，中间一条线。
class MoPickCard extends StatelessWidget {
  const MoPickCard({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Container(
      decoration: BoxDecoration(border: Border.all(color: c.borderSubtle), borderRadius: BorderRadius.circular(MoRadius.md)),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, child) in children.indexed) ...[
          if (i > 0) Divider(height: 1, thickness: 1, color: c.borderSubtle),
          child,
        ],
      ]),
    );
  }
}

/// 卡片里的一项：勾选框、标题、第二行，下面可以再接几句。点整行都能勾；[onChanged] 为 null 时不能勾。
class MoPickTile extends StatelessWidget {
  const MoPickTile({super.key, required this.value, required this.title, required this.note, this.onChanged, this.extras = const []});
  final bool value;
  final String title;
  final String note;
  final ValueChanged<bool>? onChanged;
  final List<Widget> extras;

  static const EdgeInsets padding = EdgeInsets.symmetric(horizontal: MoSpace.s5, vertical: 10);

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final on = onChanged != null;
    return MoPressable(
      onTap: on ? () => onChanged!(!value) : null,
      semanticLabel: title,
      focusInset: true,
      builder: (context, state) => Container(
        color: on && state.hovered ? c.stateHover : Colors.transparent,
        padding: padding,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(height: 20, child: Center(child: Opacity(opacity: on ? 1 : 0.45, child: MoCheckBox(value: value)))),
          const SizedBox(width: MoSpace.s5),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: MoText.num(MoText.bodySm).copyWith(color: on ? c.textPrimary : c.textTertiary)),
              const SizedBox(height: MoSpace.s1),
              Text(note, style: MoText.num(MoText.caption).copyWith(color: on ? c.textTertiary : c.statusWarning)),
              for (final e in extras) ...[const SizedBox(height: MoSpace.s2), e],
            ]),
          ),
        ]),
      ),
    );
  }
}

/// 「下载已出的 N 集」那一项。
class MoAiredTile extends StatelessWidget {
  const MoAiredTile({super.key, required this.aired, required this.value, required this.usable, required this.onChanged, this.brief = false});
  final MoAired aired;
  final bool value;
  final int? usable;
  final ValueChanged<bool> onChanged;

  /// 不写已有几集。
  final bool brief;

  @override
  Widget build(BuildContext context) {
    final fits = aired.fits(usable);
    return MoPickTile(
      value: value && fits,
      title: MoAiredText.title(aired.count),
      note: fits ? (brief ? aired.brief : aired.line) : MoAiredText.noSpace(aired.bytes, usable!, about: aired.about),
      onChanged: fits ? onChanged : null,
    );
  }
}

/// 「自动下载已全部暂停…」：前面一个黄点。
class MoAutoPausedNote extends StatelessWidget {
  const MoAutoPausedNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Row(children: [
      Container(width: 6, height: 6, decoration: BoxDecoration(color: c.statusWarning, shape: BoxShape.circle)),
      const SizedBox(width: MoSpace.s3),
      Flexible(child: Text(text, style: MoText.caption.copyWith(color: c.textSecondary))),
    ]);
  }
}
