import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_page.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/settings/mo_settings_forms.dart';
import 'package:nipaplay/moduo/settings/mo_settings_network.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_client.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_parser.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download_view.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions_view.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';

/// 文案。界面上任何地方都只写主机名，不写地址。
abstract final class MoFeedText {
  static const tabFeeds = '订阅';
  static const addFeed = '添加订阅源';
  static const emptyTitle = '还没有订阅源';
  static const emptyBody = '粘贴资源站的 RSS 地址，查看并下载其中的条目';

  static const dialogTitle = '添加订阅源';
  static const urlLabel = 'RSS 地址';
  static String host(String h) => '主机：$h';
  static const note = '地址按密码保存，界面只显示主机名';
  static const httpNote = 'http 地址，密钥明文传输';
  static const cancel = '取消';
  static const add = '添加';
  static const retry = '重试';
  static String fetchingHost(String h) => '正在拉取 $h…';
  static const fetchingButton = '正在拉取…';
  static String added(String h, int n) => n == 0 ? '已添加 $h，暂无条目' : '已添加 $h，$n 条';
  static const duplicate = '已添加过这个订阅源';

  /// 对话框里的完整原因。
  static String error(MoFeedErrorKind kind, int? status, String h) => switch (kind) {
        MoFeedErrorKind.timeout => '连不上 $h：20 秒无响应$_maybeProxy',
        MoFeedErrorKind.hostNotFound => '连不上 $h：找不到主机$_maybeProxy',
        MoFeedErrorKind.unreachable => '连不上 $h：连接被拒绝$_maybeProxy',
        MoFeedErrorKind.http when status == 401 || status == 403 => '$h 拒绝访问（$status），密钥可能已失效',
        MoFeedErrorKind.http => '$h 返回错误（$status）',
        MoFeedErrorKind.notFeed => '不是 RSS 或 Atom 地址',
        MoFeedErrorKind.tooLarge => '返回内容过大，不是订阅源',
        MoFeedErrorKind.badUrl => '需要 http 或 https 地址',
        MoFeedErrorKind.proxy => '连不上 $h：代理拒绝连接或认证失败',
      };

  static const _maybeProxy = '，可能需要代理';

  /// 是不是「连不上」那一类（找不到主机、被拒、超时，或者代理出了问题）：后面带「网络设置」。
  /// 对方回了错误码、内容不对的不带。
  static bool needsNetworkSettings(MoFeedErrorKind kind) => switch (kind) {
        MoFeedErrorKind.timeout || MoFeedErrorKind.hostNotFound || MoFeedErrorKind.unreachable || MoFeedErrorKind.proxy => true,
        _ => false,
      };

  /// 同上，按数据库里存的错误码判断。
  static bool codeNeedsNetworkSettings(String code) =>
      const {'timeout', 'hostNotFound', 'unreachable', 'proxy'}.contains(code.split(':').first);

  /// 订阅源那一行里的短原因（存在数据库里的 `kind` 或 `kind:状态码`）。
  static String shortError(String code) {
    final parts = code.split(':');
    final status = parts.length > 1 ? int.tryParse(parts[1]) : null;
    return switch (parts.first) {
      'timeout' => '20 秒无响应',
      'hostNotFound' => '找不到主机',
      'unreachable' => '连不上',
      'http' when status == 401 || status == 403 => '拒绝访问（$status）',
      'http' when status == 429 => '请求过于频繁',
      'http' => '返回错误（$status）',
      'notFeed' => '不是 RSS 或 Atom',
      'tooLarge' => '内容过大',
      'proxy' => '代理错误',
      _ => '地址无效',
    };
  }

  static String refreshFailed(String code) => '刷新失败：${shortError(code)}';

  // 来自找番的站点订阅源
  static const siteCard = '来自番剧页';
  static String siteCount(int n) => '$n 个 · 随订阅添加和删除';
  static String siteName(String group) => '蜜柑计划 · $group';
  static String siteFailed(String code, String host) =>
      code.split(':').first == 'unreachable' ? '刷新失败：连不上 $host' : refreshFailed(code);
  static const viewSub = '查看订阅';
  static const refresh = '刷新';
  static const delete = '删除订阅源';
  static const fetching = '正在拉取…';
  static const neverFetched = '尚未拉取成功';
  static String lastGood(DateTime t, int n) => '显示 ${_date(t)} 的 $n 条';
  static String lastOkAt(DateTime t) => '上次成功 ${_date(t)}';
  static String fetchedAgo(DateTime t, DateTime now) {
    final d = now.difference(t);
    if (d.inMinutes < 1) return '刚刚拉取';
    if (d.inMinutes < 60) return '${d.inMinutes} 分钟前拉取';
    if (d.inHours < 24) return '${d.inHours} 小时前拉取';
    return '${_date(t)} 拉取';
  }

  static String items(int n) => '$n 条';
  static String works(int n) => '$n 部作品';
  static const deleteTitle = '删除这个订阅源？';
  // 所有订阅源都用这一个：引号里是这一行的名字，有订阅在用时写几条、删后不再更新。
  static String deleteBody(String name, int subs) =>
      subs == 0 ? '将删除「$name」，无法恢复。已添加的任务保留。' : '将删除「$name」，无法恢复。有 $subs 条订阅在用它，删除后这些订阅不再更新。已添加的任务保留。';
  // 动漫花园、ACG.RIP 的站点订阅源：「番名 · 站名」，第二行写共用它的订阅条数。
  static String siteFeedName(String work, String site) => '$work · $site';
  static String subsUsing(int n) => '$n 条订阅';
  static const deleteConfirm = '删除';

  static String entriesTitle(int n, int w) => n == 0 ? '订阅源里的条目' : '订阅源里的条目 · $n 条 · $w 部作品';
  static const feedFilter = '订阅源';
  static const all = '全部';
  static const unknownGroup = '未识别作品名';
  static const noEntries = '暂无条目，点「刷新」拉取';
  static const notThisSession = '本次启动后未拉取';
  static String lastFetchAt(DateTime t) => '上次拉取 ${_date(t)}';
  static String refreshLater(int minutes) => '$minutes 分钟后可再刷新';
  static String slowDown(int minutes) => '请求过于频繁，$minutes 分钟后重试';
  static String groupNote(int n, String? latestEp, DateTime? latest, DateTime now) => [
        '$n 条',
        if (latestEp != null) '最新 $latestEp',
        if (latest != null) when(latest, now),
      ].join(' · ');
  static const download = '下载';
  static const alreadyAdded = '已添加';
  static const more = '再显示 30 条';
  static const expand = '展开';
  static const collapse = '收起';

  static String when(DateTime t, DateTime now) {
    final l = t.toLocal();
    final hm = '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
    final day = DateTime(l.year, l.month, l.day);
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return '今天 $hm';
    if (diff == 1) return '昨天 $hm';
    return '${l.month} 月 ${l.day} 日 $hm';
  }

  static String _date(DateTime t) {
    final l = t.toLocal();
    return '${l.month} 月 ${l.day} 日 ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  /// 「第 9 集」「第 1–8 集」；没有集号时 null。
  static String? episode(MoReleaseName r) {
    final e = r.episode;
    if (e == null) return null;
    final end = r.episodeEnd;
    if (end != null && end != e) return '第 ${moFormatEpisodeNumber(e)}–${moFormatEpisodeNumber(end)} 集';
    return MoDlText.episode(moFormatEpisodeNumber(e));
  }
}

/// 订阅源显示的名字：自己的标题，取不到用主机名；同名的后面加「（2）」。
Map<String, String> moFeedTitles(List<MoFeed> feeds) {
  final seen = <String, int>{};
  final out = <String, String>{};
  for (final f in feeds) {
    final base = f.label.trim().isEmpty ? f.host : f.label.trim();
    final n = (seen[base] ?? 0) + 1;
    seen[base] = n;
    out[f.id] = n == 1 ? base : '$base（$n）';
  }
  return out;
}

/// 下载页的「订阅」分页（订阅源和预览，只读）。
class MoFeedsPanel extends StatefulWidget {
  const MoFeedsPanel({
    super.key,
    required this.feeds,
    required this.downloads,
    this.banner,
    this.clock,
    this.subs,
    this.onSubscribe,
    this.onOpenSub,
  });
  final MoFeeds feeds;
  final MoDownloads downloads;

  /// 有订阅时组卡片头上出「订阅这部」/「已订阅」。
  final MoSubscriptions? subs;
  final ValueChanged<MoFeedGroup>? onSubscribe;
  final ValueChanged<String>? onOpenSub;

  /// 连不上 qBittorrent 时和任务分页同一条横幅。
  final Widget? banner;
  final DateTime Function()? clock;

  @override
  State<MoFeedsPanel> createState() => _MoFeedsPanelState();
}

class _MoFeedsPanelState extends State<MoFeedsPanel> {
  String? _filter;

  /// 「来自找番」那张卡片展开着没有（默认收起）。
  bool _sitesOpen = false;
  final Set<String> _open = {};
  final Set<String> _closed = {};
  final Map<String, int> _shown = {};

  MoFeeds get _f => widget.feeds;
  DateTime get _now => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _f.addListener(_changed);
    widget.downloads.addListener(_changed);
    if (!_f.loaded) unawaited(_f.load());
  }

  @override
  void dispose() {
    _f.removeListener(_changed);
    widget.downloads.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _delete(MoFeed feed) async {
    final ok = await moConfirm(
      context,
      title: MoFeedText.deleteTitle,
      body: MoFeedText.deleteBody(feed.label.trim().isNotEmpty ? feed.label.trim() : feed.host,
          widget.subs?.subscriptions.where((s) => s.rule.feedIds.contains(feed.id)).length ?? 0),
      confirmLabel: MoFeedText.deleteConfirm,
      danger: true,
    );
    if (ok) await _f.remove(feed.id);
  }

  Future<void> _download(MoFeedItem item, MoFeed feed) async {
    final url = item.downloadUrl;
    if (url == null) return;
    await showInViewDialog<void>(
      context: context,
      barrierColor: context.mo.scrimModal,
      builder: (_) => MoAddDownloadDialog(
        downloads: widget.downloads,
        preset: MoDownloadPreset(url: url, title: item.title, host: feed.host),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 从找番建的站点订阅源单独一张卡片，下面的条目和「订阅源」下拉只管粘贴的。
    final sites = [for (final v in _f.feeds) if (v.feed.isSite) v];
    final views = [for (final v in _f.feeds) if (!v.feed.isSite) v];
    if (_f.loaded && views.isEmpty) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.banner != null) ...[widget.banner!, const SizedBox(height: MoSpace.s6)],
        if (sites.isNotEmpty) _siteCard(context, sites),
        Expanded(child: _empty(context)),
      ]);
    }
    final titles = moFeedTitles([for (final v in views) v.feed]);
    final shownViews = _filter == null ? views : views.where((v) => v.feed.id == _filter).toList();
    // 同一个种子在几个订阅源里都有时只算一条（按去重键合并）。
    final seenKeys = <String>{};
    final entries = <({MoFeedItem item, MoFeed feed})>[
      for (final v in shownViews)
        for (final it in v.items ?? const <MoFeedItem>[])
          if (seenKeys.add(it.keyHash)) (item: it, feed: v.feed),
    ];
    final feedOf = {for (final e in entries) e.item: e.feed};
    final groups = moGroupFeedItems([for (final e in entries) e.item]);
    final workCount = groups.where((g) => g.title != null).length;
    final have = {for (final t in widget.downloads.torrents) t.hash.toLowerCase()};
    final canDownload = widget.downloads.connection == MoDownloadsConnection.connected;
    return LayoutBuilder(builder: (context, box) {
      final compact = box.maxWidth < 760;
      return ListView(children: [
        if (widget.banner != null) ...[widget.banner!, const SizedBox(height: MoSpace.s6)],
        MoSetCard(children: [
          for (final v in views) _feedRow(context, v, titles[v.feed.id]!),
        ]),
        if (sites.isNotEmpty) ...[const SizedBox(height: MoSpace.s5), _siteCard(context, sites, inList: true)],
        Padding(
          padding: const EdgeInsets.only(top: MoSpace.s9, bottom: MoSpace.s2),
          child: Row(children: [
            Expanded(
              child: Text(MoFeedText.entriesTitle(entries.length, workCount),
                  key: const ValueKey('mo-feed-entries-title'),
                  style: MoText.bodySm.copyWith(color: context.mo.textSecondary)),
            ),
            if (views.length > 1)
              MoSelect<String?>(
                key: const ValueKey('mo-feed-filter'),
                value: _filter,
                semanticLabel: MoFeedText.feedFilter,
                // 和记录分页一样，字段名写在框里。
                prefix: MoFeedText.feedFilter,
                options: [
                  const MoSelectOption(null, MoFeedText.all),
                  for (final v in views) MoSelectOption(v.feed.id, titles[v.feed.id] ?? ''),
                ],
                onChanged: (v) => setState(() => _filter = v),
              ),
          ]),
        ),
        // 条目区全空时一行提示；没拉过的订阅源在它自己那一行写。
        if (entries.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: MoSpace.s5),
            child: Text(MoFeedText.noEntries,
                key: const ValueKey('mo-feed-no-entries'),
                style: MoText.bodySm.copyWith(color: context.mo.textTertiary)),
          ),
        for (var i = 0; i < groups.length; i++)
          _groupCard(context, groups[i], i, feedOf, have, canDownload, compact),
      ]);
    });
  }

  Widget _empty(BuildContext context) {
    final c = context.mo;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.rss_feed_rounded, size: 40, color: c.textTertiary),
          const SizedBox(height: MoSpace.s6),
          Text(MoFeedText.emptyTitle, style: MoText.title.copyWith(color: c.textPrimary)),
          const SizedBox(height: MoSpace.s3),
          Text(MoFeedText.emptyBody, textAlign: TextAlign.center, style: MoText.bodySm.copyWith(color: c.textSecondary)),
          const SizedBox(height: MoSpace.s7),
          MoButton(
            key: const ValueKey('mo-feed-add-empty'),
            label: MoFeedText.addFeed,
            icon: Icons.add_rounded,
            kind: MoButtonKind.primary,
            onTap: () => unawaited(moShowAddFeedDialog(context, _f)),
          ),
        ]),
      ),
    );
  }

  /// 「来自找番」：组头（点了展开或收起），展开后每个站点订阅源一行。没有删除键（随订阅一起删）。
  Widget _siteCard(BuildContext context, List<MoFeedView> sites, {bool inList = false}) {
    final c = context.mo;
    final head = MoPressable(
      key: const ValueKey('mo-feed-sites'),
      onTap: () => setState(() => _sitesOpen = !_sitesOpen),
      semanticLabel: MoFeedText.siteCard,
      builder: (context, state) => Container(
        constraints: const BoxConstraints(minHeight: 56),
        color: state.hovered ? c.stateHover : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(MoFeedText.siteCard, style: MoText.body.copyWith(color: c.textPrimary)),
              Text(MoFeedText.siteCount(sites.length), style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
            ]),
          ),
          Icon(_sitesOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: MoSize.icon.md, color: c.textTertiary),
        ]),
      ),
    );
    final card = MoSetCard(children: [head, if (_sitesOpen) for (final v in sites) _siteRow(context, v)]);
    return inList ? card : Padding(padding: const EdgeInsets.only(bottom: MoSpace.s6), child: card);
  }

  Widget _siteRow(BuildContext context, MoFeedView v) {
    final c = context.mo;
    final f = v.feed;
    final failed = f.lastError != null;
    final using = widget.subs?.subscriptions.where((s) => s.rule.feedIds.contains(f.id)).toList() ?? const [];
    final sub = using.firstOrNull;
    // 动漫花园、ACG.RIP 的：一部番在一个站只有一条，几条订阅共用。
    final site = MoReleaseSite.byOrigin(f.origin);
    final caption = MoText.num(MoText.caption).copyWith(color: c.textTertiary);
    final parts = <InlineSpan>[];
    void add(String s, {Color? color}) {
      if (parts.isNotEmpty) parts.add(const TextSpan(text: ' · '));
      parts.add(TextSpan(text: s, style: color == null ? null : TextStyle(color: color)));
    }

    // 主机名的位置写番名，不显示地址和主机名。
    if (failed && !v.fetching) add(MoFeedText.siteFailed(f.lastError!, f.host), color: c.statusDanger);
    if (sub != null && site == null) add(sub.follow.title);
    if (v.fetching) {
      add(MoFeedText.fetching);
    } else if (f.lastFetch != null) {
      add(MoFeedText.fetchedAgo(f.lastFetch!, _now));
    }
    if (v.items != null) add(MoFeedText.items(v.items!.length));
    if (site != null) add(MoFeedText.subsUsing(using.length));
    final later = v.items == null ? null : _f.refreshAvailableAt(f, now: _now);
    final minutesLeft = later == null ? 0 : (later.difference(_now).inSeconds / 60).ceil().clamp(1, 999);
    return ConstrainedBox(
      key: ValueKey('mo-feed-site-${f.id}'),
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(
                  site != null
                      ? MoFeedText.siteFeedName(sub?.follow.title ?? f.siteName.split(' · ').first, site.label)
                      : MoFeedText.siteName(f.siteName),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.body.copyWith(color: c.textPrimary)),
              Text.rich(TextSpan(children: parts), style: caption, maxLines: 2, overflow: TextOverflow.ellipsis),
            ]),
          ),
          const SizedBox(width: MoSpace.s6),
          MoSetControls(children: [
            MoButton(
              key: ValueKey('mo-feed-refresh-${f.id}'),
              label: failed && !v.fetching ? MoFeedText.retry : MoFeedText.refresh,
              icon: Icons.refresh_rounded,
              kind: failed && !v.fetching ? MoButtonKind.secondary : MoButtonKind.ghost,
              small: true,
              tooltip: later == null || failed ? null : MoFeedText.refreshLater(minutesLeft),
              onTap: v.fetching || later != null ? null : () => unawaited(_f.refresh(f.id)),
            ),
            if (sub != null)
              MoButton(
                key: ValueKey('mo-feed-site-sub-${f.id}'),
                label: MoFeedText.viewSub,
                kind: MoButtonKind.ghost,
                small: true,
                onTap: widget.onOpenSub == null ? null : () => widget.onOpenSub!(sub.id),
              ),
          ]),
        ]),
      ),
    );
  }

  Widget _feedRow(BuildContext context, MoFeedView v, String title) {
    final c = context.mo;
    final f = v.feed;
    final failed = f.lastError != null;
    final groups = v.groups;
    final parts = <InlineSpan>[];
    final caption = MoText.caption.copyWith(color: c.textTertiary);
    void add(String s, {Color? color}) {
      if (parts.isNotEmpty) parts.add(const TextSpan(text: ' · '));
      parts.add(TextSpan(text: s, style: color == null ? null : TextStyle(color: color)));
    }

    if (v.fetching) {
      add(MoFeedText.fetching);
      if (title != f.host) add(f.host);
    } else if (failed && f.lastError == 'http:429' && v.items != null && _f.refreshAvailableAt(f, now: _now) != null) {
      // 对方限流：写还要等几分钟。
      final at = _f.refreshAvailableAt(f, now: _now)!;
      add(MoFeedText.slowDown((at.difference(_now).inSeconds / 60).ceil().clamp(1, 999)), color: c.statusDanger);
      add(f.host);
      add(MoFeedText.lastGood(f.lastOk ?? f.lastFetch!, v.items!.length));
    } else if (failed) {
      add(MoFeedText.refreshFailed(f.lastError!), color: c.statusDanger);
      add(f.host);
      add(f.lastOk == null
          ? MoFeedText.neverFetched
          : v.items == null
              // 这次打开摩多以后还没拉成功过：下面没有条目，不能写「下面是…」。
              ? MoFeedText.lastOkAt(f.lastOk!)
              : MoFeedText.lastGood(f.lastOk!, v.items!.length));
      // 自动下载在用这个订阅源时写多久后再试（退避）。
      final retry = moFeedRetryText(MoAutoDownloader.instance, v, _now);
      if (retry != null) add(retry);
    } else if (v.items == null) {
      // 粘贴的订阅源，这次打开摩多以后还没拉过（条目不存，摩多不自己联网）。
      if (title != f.host) add(f.host);
      if (f.lastFetch != null) add(MoFeedText.lastFetchAt(f.lastFetch!));
      add(MoFeedText.notThisSession);
    } else {
      if (title != f.host) add(f.host);
      if (f.lastFetch != null) add(MoFeedText.fetchedAgo(f.lastFetch!, _now));
      add(MoFeedText.items(v.items!.length));
      add(MoFeedText.works(groups.where((g) => g.title != null).length));
    }
    final later = v.items == null ? null : _f.refreshAvailableAt(f, now: _now);
    final minutesLeft = later == null ? 0 : (later.difference(_now).inSeconds / 60).ceil().clamp(1, 999);
    return ConstrainedBox(
      key: ValueKey('mo-feed-row-${f.id}'),
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.body.copyWith(color: c.textPrimary)),
              Row(children: [
                if (v.fetching) ...[
                  SizedBox(width: 10, height: 10, child: CircularProgressIndicator(strokeWidth: 1.5, color: c.textTertiary)),
                  const SizedBox(width: MoSpace.s3),
                ],
                Flexible(child: Text.rich(TextSpan(children: parts), style: caption, maxLines: 2, overflow: TextOverflow.ellipsis)),
              ]),
            ]),
          ),
          const SizedBox(width: MoSpace.s6),
          MoSetControls(children: [
            if (failed && !v.fetching && MoFeedText.codeNeedsNetworkSettings(f.lastError!)) const MoNetSettingsButton(),
            MoButton(
              key: ValueKey('mo-feed-refresh-${f.id}'),
              label: failed && !v.fetching ? MoFeedText.retry : MoFeedText.refresh,
              icon: Icons.refresh_rounded,
              kind: failed && !v.fetching ? MoButtonKind.secondary : MoButtonKind.ghost,
              small: true,
              // 手动刷新有最短间隔；到点前禁用，tooltip 写几点以后可以。
              tooltip: later == null || failed ? null : MoFeedText.refreshLater(minutesLeft),
              onTap: v.fetching || later != null ? null : () => unawaited(_f.refresh(f.id)),
            ),
            MoIconButton(
              key: ValueKey('mo-feed-delete-${f.id}'),
              icon: Icons.delete_outline_rounded,
              tooltip: MoFeedText.delete,
              small: true,
              onTap: () => unawaited(_delete(f)),
            ),
          ]),
        ]),
      ),
    );
  }

  String _groupKey(MoFeedGroup g) => g.title ?? '\u0000unknown';

  /// 媒体库里认得的作品用媒体库里的名字；只查本地，查过的记住。
  final Map<String, String?> _libraryNames = {};
  final Set<String> _looking = {};

  String _groupName(MoFeedGroup g) {
    final t = g.title;
    if (t == null) return MoFeedText.unknownGroup;
    if (_libraryNames.containsKey(t)) return _libraryNames[t] ?? t;
    if (_looking.add(t)) {
      final season = g.entries.isEmpty ? null : g.entries.first.release.season;
      unawaited(widget.downloads.libraryNameFor(t, season: season).then((name) {
        if (!mounted) return;
        setState(() => _libraryNames[t] = name);
      }));
    }
    return t;
  }

  Widget _groupCard(BuildContext context, MoFeedGroup g, int index, Map<MoFeedItem, MoFeed> feedOf, Set<String> have,
      bool canDownload, bool compact) {
    final c = context.mo;
    final key = _groupKey(g);
    // 默认只展开第一组（认不出作品名的那组默认收着）。
    final open = _open.contains(key) || (!_closed.contains(key) && index == 0 && g.title != null);
    final latestEntry = g.entries.isEmpty ? null : g.entries.first;
    final latestEp = g.title == null || latestEntry == null ? null : MoFeedText.episode(latestEntry.release);
    final shown = _shown[key] ?? 30;
    void toggle() => setState(() {
          if (open) {
            _open.remove(key);
            _closed.add(key);
          } else {
            _closed.remove(key);
            _open.add(key);
          }
        });
    return Padding(
      padding: const EdgeInsets.only(top: MoSpace.s5),
      child: Container(
        key: ValueKey('mo-feed-group-$index'),
        decoration: BoxDecoration(
          color: c.surfaceRaised,
          border: Border.all(color: c.borderSubtle),
          borderRadius: BorderRadius.circular(MoRadius.lg),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          MoPressable(
            onTap: toggle,
            semanticLabel: g.title ?? MoFeedText.unknownGroup,
            builder: (context, state) => Container(
              color: state.hovered ? c.stateHover : Colors.transparent,
              padding: const EdgeInsets.fromLTRB(MoSpace.s6, MoSpace.s5, MoSpace.s5, MoSpace.s5),
              child: Row(children: [
                Expanded(
                  child: Row(children: [
                    Flexible(
                      child: Text(_groupName(g),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: MoText.titleSm.copyWith(
                              color: g.title == null ? c.textSecondary : c.textPrimary, fontWeight: MoFont.bold)),
                    ),
                    const SizedBox(width: MoSpace.s5),
                    Text(MoFeedText.groupNote(g.entries.length, latestEp, g.title == null ? null : g.latest, _now),
                        style: MoText.caption.copyWith(color: c.textTertiary)),
                  ]),
                ),
                // 卡片头右边、展开键左边：没订的「订阅这部」，订过的「已订阅」。
                if (g.title != null && widget.subs != null) ...[
                  Builder(builder: (context) {
                    final sub = widget.subs!.forWork(g.title!);
                    return sub == null
                        ? MoButton(
                            key: ValueKey('mo-feed-subscribe-$index'),
                            label: MoSubText.subscribe,
                            icon: Icons.notifications_none_rounded,
                            small: true,
                            onTap: widget.onSubscribe == null ? null : () => widget.onSubscribe!(g),
                          )
                        : MoButton(
                            key: ValueKey('mo-feed-subscribed-$index'),
                            label: MoSubText.subscribed,
                            icon: Icons.notifications_rounded,
                            kind: MoButtonKind.ghost,
                            small: true,
                            onTap: widget.onOpenSub == null ? null : () => widget.onOpenSub!(sub.id),
                          );
                  }),
                  const SizedBox(width: MoSpace.s3),
                ],
                MoIconButton(
                  key: ValueKey('mo-feed-toggle-$index'),
                  icon: open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  tooltip: open ? MoFeedText.collapse : MoFeedText.expand,
                  small: true,
                  onTap: toggle,
                ),
              ]),
            ),
          ),
          if (open) ...[
            for (final e in g.entries.take(shown))
              _entryRow(context, e, g.title == null, feedOf[e.item]!, have, canDownload, compact),
            if (g.entries.length > shown)
              Container(
                decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
                padding: const EdgeInsets.all(MoSpace.s3),
                alignment: Alignment.center,
                child: MoButton(
                  key: ValueKey('mo-feed-more-$index'),
                  label: MoFeedText.more,
                  kind: MoButtonKind.ghost,
                  small: true,
                  onTap: () => setState(() => _shown[key] = shown + 30),
                ),
              ),
          ],
        ]),
      ),
    );
  }

  Widget _entryRow(BuildContext context, MoFeedEntry e, bool raw, MoFeed feed, Set<String> have, bool canDownload,
      bool compact) {
    final c = context.mo;
    final it = e.item;
    final r = e.release;
    final dim = MoText.bodySm.copyWith(color: c.textTertiary, fontFeatures: const [FontFeature.tabularFigures()]);
    final tags = <String>[
      if (r.resolution != null) r.resolution!,
      if (r.videoCodec != null) r.videoCodec!,
      ...r.subtitleTags,
    ];
    final added = it.infoHash != null && have.contains(it.infoHash);
    final Widget action;
    if (added) {
      action = Text(MoFeedText.alreadyAdded, style: MoText.caption.copyWith(color: c.textTertiary));
    } else if (canDownload && it.downloadUrl != null) {
      action = MoButton(
        key: ValueKey('mo-feed-download-${it.keyHash}'),
        label: MoFeedText.download,
        small: true,
        onTap: () => unawaited(_download(it, feed)),
      );
    } else {
      action = const SizedBox.shrink();
    }
    return Tooltip(
      message: it.title,
      waitDuration: const Duration(milliseconds: 600),
      child: Container(
        key: ValueKey('mo-feed-item-${it.keyHash}'),
        height: 40,
        decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
        padding: const EdgeInsets.only(left: MoSpace.s6, right: MoSpace.s5),
        child: Row(children: [
          if (!raw)
            SizedBox(
              width: 96,
              child: Text(MoFeedText.episode(r) ?? '', style: MoText.bodySm.copyWith(color: c.textPrimary)),
            ),
          Expanded(
            child: raw || e.groupName == null
                ? Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary))
                : Row(children: [
                    Flexible(
                      child: Text(e.groupName!,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
                    ),
                    for (final t in tags) ...[const SizedBox(width: MoSpace.s2), MoTag(t)],
                  ]),
          ),
          SizedBox(width: 88, child: Text(it.size == null ? '—' : MoDlText.bytes(it.size!), style: dim)),
          if (!compact)
            SizedBox(width: 148, child: Text(it.published == null ? '' : MoFeedText.when(it.published!, _now), style: dim)),
          SizedBox(width: 92, child: Align(alignment: Alignment.centerRight, child: action)),
        ]),
      ),
    );
  }
}

/// 「添加订阅源」对话框（560 宽）。成功后关掉并出提示条，返回新的订阅源。
Future<MoFeed?> moShowAddFeedDialog(BuildContext context, MoFeeds feeds) async {
  final f = await showInViewDialog<MoFeed>(
    context: context,
    barrierColor: context.mo.scrimModal,
    builder: (_) => MoAddFeedDialog(feeds: feeds),
  );
  if (f != null && context.mounted) {
    BlurSnackBar.show(context, MoFeedText.added(f.host, feeds.view(f.id)?.items?.length ?? f.itemCount));
  }
  return f;
}

class MoAddFeedDialog extends StatefulWidget {
  const MoAddFeedDialog({super.key, required this.feeds});
  final MoFeeds feeds;

  @override
  State<MoAddFeedDialog> createState() => _MoAddFeedDialogState();
}

class _MoAddFeedDialogState extends State<MoAddFeedDialog> {
  final _url = TextEditingController();
  bool _busy = false;
  bool _cancelled = false;
  String? _error;

  /// 上次出错是不是「连不上」那一类（带别的域名的提示和「去网络设置」）。
  bool _connectivity = false;

  @override
  void dispose() {
    _cancelled = true;
    _url.dispose();
    super.dispose();
  }

  Uri? get _uri => MoFeedClient.parseUrl(_url.text);

  bool get _plainHttp {
    final u = _uri;
    if (u == null || u.scheme != 'http') return false;
    return !(u.host == 'localhost' || u.host == '127.0.0.1' || u.host == '::1');
  }

  Future<void> _add() async {
    final u = _uri;
    if (u == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _connectivity = false;
    });
    try {
      final f = await widget.feeds.add(_url.text, cancelled: () => _cancelled);
      if (mounted) Navigator.of(context).pop(f);
    } on MoFeedCancelled {
      return;
    } on MoFeedDuplicate {
      if (mounted) setState(() => _error = MoFeedText.duplicate);
    } on MoFeedException catch (e) {
      if (mounted) {
        setState(() {
          _error = MoFeedText.error(e.kind, e.status, u.host);
          _connectivity = MoFeedText.needsNetworkSettings(e.kind);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _cancel() {
    _cancelled = true;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final u = _uri;
    return MoDialogFrame(
      width: MoSize.layout.dialogWidthMd,
      title: MoFeedText.dialogTitle,
      showClose: true,
      autofocus: false,
      onSubmit: u == null || _busy ? null : () => unawaited(_add()),
      body: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        MoField(
          label: MoFeedText.urlLabel,
          error: _error,
          child: IgnorePointer(
            ignoring: _busy,
            child: Opacity(
              opacity: _busy ? MoOpacity.disabled : 1,
              child: MoSecretInput(
                inputKey: const ValueKey('mo-feed-url'),
                controller: _url,
                error: _error != null,
                autofocus: true,
                onChanged: (_) => setState(() {
                  _error = null;
                  _connectivity = false;
                }),
                onSubmitted: (_) => unawaited(_add()),
              ),
            ),
          ),
        ),
        if (_error != null && _connectivity) ...[
          const SizedBox(height: MoSpace.s3),
          Text(MoNetText.otherDomain,
              key: const ValueKey('mo-feed-other-domain'), style: MoText.caption.copyWith(color: c.textTertiary)),
          const SizedBox(height: MoSpace.s3),
          Align(
            alignment: Alignment.centerLeft,
            child: MoNetSettingsButton(label: MoNetText.goNetworkSettings, before: _cancel),
          ),
        ],
        if (u != null) ...[
          const SizedBox(height: MoSpace.s3),
          Text(MoFeedText.host(u.host),
              key: const ValueKey('mo-feed-host'), style: MoText.caption.copyWith(color: c.textTertiary)),
        ],
        if (_busy && u != null) ...[
          const SizedBox(height: MoSpace.s4),
          Row(children: [
            SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.5, color: c.textTertiary)),
            const SizedBox(width: MoSpace.s4),
            Text(MoFeedText.fetchingHost(u.host), style: MoText.caption.copyWith(color: c.textSecondary)),
          ]),
        ],
        const SizedBox(height: MoSpace.s5),
        Text(MoFeedText.note, style: MoText.caption.copyWith(color: c.textTertiary)),
        if (_plainHttp) ...[
          const SizedBox(height: MoSpace.s3),
          Text(MoFeedText.httpNote, key: const ValueKey('mo-feed-http-note'), style: MoText.caption.copyWith(color: c.textTertiary)),
        ],
      ]),
      actions: [
        MoButton(label: MoFeedText.cancel, kind: MoButtonKind.ghost, onTap: _cancel),
        MoButton(
          key: const ValueKey('mo-feed-add'),
          label: _busy ? MoFeedText.fetchingButton : (_error != null ? MoFeedText.retry : MoFeedText.add),
          kind: MoButtonKind.primary,
          onTap: u == null || _busy ? null : () => unawaited(_add()),
        ),
      ],
    );
  }
}
