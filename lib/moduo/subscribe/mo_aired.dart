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

  static String local(int n) => '本机已有 $n 集';
  static String size(int bytes, {required bool about}) => '${about ? '约 ' : ''}${MoDlText.bytes(bytes)}';
  static String noSpace(int need, int usable, {required bool about}) =>
      '要${about ? '约' : ''} ${MoDlText.bytes(need)}，能用的空间只有 ${MoDlText.bytes(usable < 0 ? 0 : usable)}';
  static String pickLater(List<double> eps) => '${episodes(eps)}有多个版本，订阅后再选';
  static String pickAfterOpen(List<double> eps) => '${episodes(eps)}有多个版本，打开后再选';

  static String subscribe(int n) => '订阅并下载 $n 集';
  static String subscribedToast(String name, int n) => '已订阅 $name，添加了 $n 个任务';
  static String failed(int n) => '$n 个任务添加失败';
}

/// 一次规则检查里，已出、本机没有的几集。
@immutable
class MoAired {
  const MoAired({this.entries = const [], this.picks = const [], this.local = 0});

  /// 不超过这么多集时默认勾上（一季的量）。
  static const int checkedUpTo = 13;

  factory MoAired.of(List<MoRuleCheck> checks) {
    final will = [for (final c in checks) if (c.willAdd && c.entry.episode != null) c.entry]
      ..sort((a, b) => a.episode!.compareTo(b.episode!));
    final adding = {for (final e in will) e.episode!};
    final picks = {
      for (final c in checks)
        if (c.skip == MoSkipReason.needsPick && c.entry.episode != null && !adding.contains(c.entry.episode)) c.entry.episode!,
    };
    // 合规则、但是不用再下的：库里有、下载里有、别的订阅下过。
    final have = {
      for (final c in checks)
        if (c.skip != null && c.skip != MoSkipReason.notMatching && c.skip != MoSkipReason.noLink && c.entry.episode != null) c.entry.episode!,
    }..removeWhere((e) => adding.contains(e) || picks.contains(e));
    return MoAired(entries: will, picks: picks.toList()..sort(), local: have.length);
  }

  /// 要下的，集号从小到大，一集一条。
  final List<MoFeedEntry> entries;

  /// 同一集有几个版本、分不出要哪个的。
  final List<double> picks;

  /// 本机已经有的集数。
  final int local;

  int get count => entries.length;

  /// 没有可下的，也没有要选版本的。
  bool get isEmpty => entries.isEmpty && picks.isEmpty;

  int get bytes => entries.fold(0, (a, e) => a + (e.item.size ?? 0));
  bool get about => entries.any((e) => e.item.size == null);

  /// [usable]：能用的空间；查不到时 null，不拦。
  bool fits(int? usable) => usable == null || bytes <= usable;

  /// 「第 1–10 集 · 14.2 GB · 本机已有 3 集」
  String get line => [
        MoAiredText.episodes([for (final e in entries) e.episode!]),
        if (bytes > 0) MoAiredText.size(bytes, about: about),
        if (local > 0) MoAiredText.local(local),
      ].join(' · ');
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
}) async {
  if (entries.isEmpty) return;
  var n = 0;
  try {
    n = await subs.download(sub, entries);
  } catch (e) {
    // 写订阅库失败（比如外部进程占着库超过 busy_timeout）。
    debugPrint('[MoSubscriptions] 下载已出的几集没做完：${e.runtimeType}');
  }
  if (!context.mounted) return;
  if (n > 0) BlurSnackBar.show(context, done(n), actionText: onTasks == null ? null : MoSubText.goTasks, onAction: onTasks);
  if (n < entries.length && !moShowFetchFailure(context, subs)) {
    BlurSnackBar.show(context, MoAiredText.failed(entries.length - n),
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
              for (final e in extras) ...[const SizedBox(height: MoSpace.s3), e],
            ]),
          ),
        ]),
      ),
    );
  }
}

/// 「下载已出的 N 集」那一项；没有可下的、只有要选版本的时，只写要选版本那一句。
class MoAiredTile extends StatelessWidget {
  const MoAiredTile({super.key, required this.aired, required this.value, required this.usable, required this.pickNote, required this.onChanged});
  final MoAired aired;
  final bool value;
  final int? usable;

  /// 分不出版本的那几集怎么写（[MoAiredText.pickLater]）。
  final String Function(List<double> eps) pickNote;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final pick = aired.picks.isEmpty
        ? null
        : Text(pickNote(aired.picks), key: const ValueKey('mo-aired-picks'), style: MoText.num(MoText.caption).copyWith(color: c.textSecondary));
    if (aired.entries.isEmpty) return Padding(padding: MoPickTile.padding, child: pick ?? const SizedBox.shrink());
    final fits = aired.fits(usable);
    return MoPickTile(
      value: value && fits,
      title: MoAiredText.title(aired.count),
      note: fits ? aired.line : MoAiredText.noSpace(aired.bytes, usable!, about: aired.about),
      onChanged: fits ? onChanged : null,
      extras: [if (pick != null) pick],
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
