import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/models/watch_history_database.dart';
import 'package:nipaplay/moduo/account/mo_bangumi_dialogs.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_account.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_user.dart';
import 'package:nipaplay/moduo/settings/mo_settings_network.dart';
import 'package:nipaplay/models/watch_history_model.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/player/mo_media_title.dart';
import 'package:nipaplay/moduo/shell/mo_open_file.dart';
import 'package:nipaplay/settings/unified_settings_entries.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/tracking/mo_bangumi_sync.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';

/// 个人中心的文字。
abstract final class MoAccountText {
  static const title = '个人中心';
  static const _weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

  /// 观看记录的日期行：「11 月 14 日 周六　1 集 · 1 分钟」；今天、昨天不带星期。
  static String historyDay(DateTime day, DateTime today, int count, int watchedMs) {
    final diff = today.difference(day).inDays;
    final date = diff == 0 ? '今天' : (diff == 1 ? '昨天' : '${day.month} 月 ${day.day} 日');
    final minutes = watchedMs <= 0 ? 0 : (watchedMs / 60000).ceil();
    final time = minutes >= 60 ? '${minutes ~/ 60} 小时${minutes % 60 == 0 ? '' : ' ${minutes % 60} 分钟'}' : '$minutes 分钟';
    final week = diff <= 1 ? '' : ' ${_weekdays[day.weekday - 1]}';
    return '$date$week　$count 集 · $time';
  }
  static const localUser = '本机用户';
  static const localLine = '没有连接账号，观看记录和订阅只保存在这台电脑上';
  static String connectedLine(String user) => 'Bangumi 已连接 · @$user';
  static String expiredLine(String user) => 'Bangumi 令牌已到期 · @$user';
  static const syncNow = '立即同步';
  static const syncing = '正在同步…';
  static const whyTitle = '不登录也能用，连接之后多三件事';
  static const why = [
    ('看完自动标记', '在摩多里看完一集，Bangumi 上的进度跟着走。'),
    ('追番列表进媒体库', 'Bangumi 上的想看、在看、看过会出现在媒体库里，在摩多里改了也同步回去。'),
    ('换电脑记录不丢', '观看记录和续播位置跟着摩多账号走。这一项要等摩多账号开放。'),
  ];
  static const pickOne = '选一种方式';
  static const bangumiPitch = '粘贴一个访问令牌，不需要密码';
  static const moduoAccount = '摩多账号';
  static const moduoClosed = '还没有开放。开放后可以单独注册，也可以直接用 Bangumi 登录';
  static const moduoLogin = '登录或注册';
  static const statDoing = '在看';
  static const statDone = '已看完';
  static const statEpisodes = '累计看过';
  static const statHours = '观看时长';
  static const syncCard = '和 Bangumi 同步';
  static const optEpisodes = '看完一集后标记到 Bangumi';
  static const optPull = '把 Bangumi 上的改动同步回来';
  static const optStatus = '同步追番状态和评分';
  static const threshold = '看到多少算看完';
  static String readBack(int n) => '从 Bangumi 读回 $n 部';
  static String candidates(int n) => '$n 部番 Bangumi 上没有收藏';
  static const addEllipsis = '添加到 Bangumi…';
  static const notNow = '忽略';
  static String declined(int n) => '$n 部番不同步到 Bangumi';
  static const reopen = '重新选择…';
  static const services = '已连接的服务';
  static String connectedAs(String user) => '已连接 · @$user';
  static const tokenExpired = '令牌已到期';
  static const notConnected = '没有连接';
  static const connectBtn = '连接';
  static const disconnect = '断开';
  static const replaceToken = '更换令牌';
  static const closed = '还没有开放';
  static const login = '登录';
  static const localData = '本机数据';
  static const localDataBody = '观看记录、续播位置、每部番的播放偏好和订阅规则都存在这台电脑上，不连接账号也不会丢。';
  static const backup = '备份和恢复';
  static String expiresIn(int days, DateTime at) => 'Bangumi 的访问令牌 $days 天后到期（${at.month} 月 ${at.day} 日）';
  static String expiredBanner(int pending) => pending > 0 ? 'Bangumi 的访问令牌已到期，$pending 项改动还没同步' : 'Bangumi 的访问令牌已到期';
  static String ago(DateTime at, DateTime now) {
    final d = now.difference(at);
    if (d.inMinutes < 1) return '刚刚同步';
    if (d.inHours < 1) return '${d.inMinutes} 分钟前同步';
    if (d.inDays < 1) return '${d.inHours} 小时前同步';
    return '上次同步 ${at.month} 月 ${at.day} 日';
  }

  static String tokenUntil(DateTime at) => '令牌 ${at.year} 年 ${at.month} 月 ${at.day} 日到期';
  static String pendingExpired(int n) => '令牌已到期，$n 项改动待同步';
  static String pendingOffline(int n) => '$n 项改动待同步：连不上 Bangumi';
}

/// 个人中心：左边是自己的东西（连接之前的说明、统计、和 Bangumi 同步），右边是和外面的连接
/// （已连接的服务、本机数据）。窗口小于 1100 时右栏落到下面。摩多账号上线以前只能连 Bangumi。
class MoAccountPage extends StatefulWidget {
  const MoAccountPage({super.key, this.account, this.sync, this.tracking, this.clock});
  final MoBangumiAccount? account;
  final MoBangumiSync? sync;
  final MoTracking? tracking;
  final DateTime Function()? clock;

  @override
  State<MoAccountPage> createState() => _MoAccountPageState();
}

class _MoAccountPageState extends State<MoAccountPage> {
  MoBangumiAccount get _account => widget.account ?? MoBangumiAccount.instance;
  MoBangumiSync get _sync => widget.sync ?? MoBangumiSync.instance;
  MoTracking get _tracking => widget.tracking ?? MoTracking.instance;
  DateTime _now() => (widget.clock ?? DateTime.now)();

  Map<String, int> _counts = const {};
  double _hours = 0;
  List<WatchHistoryItem> _recent = const [];

  @override
  void initState() {
    super.initState();
    _account.addListener(_changed);
    _sync.addListener(_changed);
    _tracking.addListener(_reload);
    if (!_account.loaded) unawaited(_account.load());
    unawaited(_reload());
  }

  @override
  void dispose() {
    _account.removeListener(_changed);
    _sync.removeListener(_changed);
    _tracking.removeListener(_reload);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _reload() async {
    try {
      final c = await _tracking.counts();
      var ms = 0;
      var recent = <WatchHistoryItem>[];
      try {
        final all = await WatchHistoryDatabase.instance.getAllWatchHistory();
        for (final h in all) {
          ms += h.lastPosition;
        }
        recent = [for (final h in all) if (h.lastPosition > 0 || h.watchProgress > 0.01) h]
          ..sort((a, b) => b.lastWatchTime.compareTo(a.lastWatchTime));
        if (recent.length > 30) recent = recent.sublist(0, 30);
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _counts = c;
        _hours = ms / 3600000;
        _recent = recent;
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    const layout = MoSize.layout;
    return LayoutBuilder(builder: (context, box) {
      // 窗口小于 1100 时右边那一列落到左边下面。
      final wide = MediaQuery.sizeOf(context).width >= layout.breakpointCompact;
      final left = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _profile(context),
        const SizedBox(height: MoSpace.s8),
        if (!_account.connected) ...[_why(context), const SizedBox(height: MoSpace.s8)],
        _stats(context),
        if (_account.connected) ...[const SizedBox(height: MoSpace.s8), _syncCard(context)],
        const SizedBox(height: MoSpace.s9),
        _history(context),
      ]);
      final right = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _services(context),
        const SizedBox(height: MoSpace.s8),
        _localData(context),
      ]);
      return ListView(
        key: const ValueKey('mo-account-page'),
        padding: EdgeInsets.fromLTRB(moContentPaddingX(context), layout.contentPaddingTop, moContentPaddingX(context), MoSpace.s11),
        children: [
          // 页名和别的页面一样 22 号粗体。
          Text(MoAccountText.title, style: MoText.titleLg.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
          const SizedBox(height: MoSpace.s7),
          ..._banners(context),
          if (wide)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: left),
              const SizedBox(width: MoSpace.s9),
              SizedBox(width: 320, child: right),
            ])
          else ...[left, const SizedBox(height: MoSpace.s8), right],
        ],
      );
    });
  }

  List<Widget> _banners(BuildContext context) {
    final a = _account;
    if (!a.connected) return const [];
    final c = context.mo;
    Widget banner(String text, {required bool warn, required Key key}) => Padding(
          padding: const EdgeInsets.only(bottom: MoSpace.s7),
          child: Container(
            key: key,
            padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
            decoration: BoxDecoration(
              color: warn ? c.statusWarningSubtle : c.surfaceRaised,
              border: Border.all(color: warn ? Colors.transparent : c.borderSubtle),
              borderRadius: BorderRadius.circular(MoRadius.md),
            ),
            child: Row(children: [
              Icon(warn ? Icons.error_outline_rounded : Icons.schedule_rounded, size: MoSize.icon.sm, color: warn ? c.statusWarning : c.textSecondary),
              const SizedBox(width: MoSpace.s4),
              Expanded(child: Text(text, style: MoText.bodySm.copyWith(color: c.textPrimary))),
              MoButton(
                key: const ValueKey('mo-account-replace-token'),
                label: MoAccountText.replaceToken,
                small: true,
                onTap: () => unawaited(moShowBangumiConnectDialog(context, account: a, sync: _sync)),
              ),
            ]),
          ),
        );
    if (a.expired) return [banner(MoAccountText.expiredBanner(_sync.pending), warn: true, key: const ValueKey('mo-account-expired'))];
    if (a.expiringSoon) {
      return [banner(MoAccountText.expiresIn(a.daysLeft!, a.expiresAt!), warn: false, key: const ValueKey('mo-account-expiring'))];
    }
    return const [];
  }

  Widget _card(BuildContext context, {required List<Widget> children, Key? key}) {
    final c = context.mo;
    return Container(
      key: key,
      padding: const EdgeInsets.all(MoSpace.s7),
      decoration: BoxDecoration(color: c.surfaceRaised, border: Border.all(color: c.borderSubtle), borderRadius: BorderRadius.circular(MoRadius.lg)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }

  Widget _avatar(BuildContext context, String name, {double size = 56}) {
    final c = context.mo;
    // 头像用名字的第一个字（不放默认的卡通头像）。
    final ch = name.trim().isEmpty ? null : name.trim().characters.first;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: c.surfaceSunken, shape: BoxShape.circle, border: Border.all(color: c.borderSubtle)),
      child: ch == null
          ? Icon(Icons.person_outline_rounded, size: size * 0.45, color: c.textSecondary)
          : Text(ch, style: MoText.title.copyWith(color: c.textPrimary, fontSize: size * 0.38)),
    );
  }

  Widget _profile(BuildContext context) {
    final c = context.mo;
    final a = _account;
    final u = a.user;
    final name = u == null || u.displayName.isEmpty ? MoAccountText.localUser : u.displayName;
    String line;
    if (u == null) {
      line = MoAccountText.localLine;
    } else {
      final at = _sync.lastSyncAt;
      line = a.expired ? MoAccountText.expiredLine(u.username) : MoAccountText.connectedLine(u.username);
      if (_sync.syncing) {
        line = '$line · ${MoAccountText.syncing}';
      } else if (at != null) {
        line = '$line · ${MoAccountText.ago(at, _now())}';
      }
    }
    return Row(children: [
      _avatar(context, u == null ? '' : name),
      const SizedBox(width: MoSpace.s6),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, key: const ValueKey('mo-account-name'), style: MoText.titleLg.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
          const SizedBox(height: MoSpace.s2),
          Text(line, key: const ValueKey('mo-account-line'), style: MoText.bodySm.copyWith(color: a.expired ? c.statusWarning : c.textSecondary)),
        ]),
      ),
      if (u != null && !a.expired)
        MoButton(
          key: const ValueKey('mo-account-sync-now'),
          label: MoAccountText.syncNow,
          kind: MoButtonKind.ghost,
          small: true,
          icon: Icons.sync_rounded,
          onTap: _sync.syncing ? null : () => unawaited(_sync.syncNow()),
        ),
    ]);
  }

  Widget _why(BuildContext context) {
    final c = context.mo;
    Widget option({required String letter, required String title, required String body, required Widget action, bool muted = false}) => Container(
          padding: const EdgeInsets.all(MoSpace.s6),
          decoration: BoxDecoration(color: c.surfaceCanvas, border: Border.all(color: c.borderSubtle), borderRadius: BorderRadius.circular(MoRadius.md)),
          child: Row(children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: c.surfaceSunken, borderRadius: BorderRadius.circular(MoRadius.md)),
              // 摩多账号用品牌标（和标题栏同一个图形），别的写首字母。
              child: letter == '摩'
                  ? Opacity(opacity: muted ? 0.6 : 1, child: const MoBrandMark(size: 20))
                  : Text(letter, style: MoText.body.copyWith(color: muted ? c.textTertiary : c.textPrimary, fontWeight: MoFont.bold)),
            ),
            const SizedBox(width: MoSpace.s5),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: MoText.body.copyWith(color: muted ? c.textTertiary : c.textPrimary, fontWeight: MoFont.bold)),
                const SizedBox(height: MoSpace.s1),
                Text(body, style: MoText.caption.copyWith(color: c.textTertiary)),
              ]),
            ),
            const SizedBox(width: MoSpace.s4),
            action,
          ]),
        );
    return _card(context, key: const ValueKey('mo-account-why'), children: [
      Text(MoAccountText.whyTitle, style: MoText.title.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
      const SizedBox(height: MoSpace.s6),
      for (final (t, b) in MoAccountText.why) ...[
        Text(t, style: MoText.body.copyWith(color: c.textPrimary)),
        const SizedBox(height: MoSpace.s1),
        Text(b, style: MoText.bodySm.copyWith(color: c.textTertiary)),
        const SizedBox(height: MoSpace.s5),
      ],
      const SizedBox(height: MoSpace.s3),
      Text(MoAccountText.pickOne, style: MoText.bodySm.copyWith(color: c.textSecondary)),
      const SizedBox(height: MoSpace.s4),
      option(
        letter: 'B',
        title: 'Bangumi',
        body: MoAccountText.bangumiPitch,
        action: MoButton(
          key: const ValueKey('mo-account-connect'),
          label: MoBgmText.connect,
          kind: MoButtonKind.primary,
          small: true,
          onTap: () => unawaited(moShowBangumiConnectDialog(context, account: _account, sync: _sync)),
        ),
      ),
      const SizedBox(height: MoSpace.s4),
      option(
        letter: '摩',
        title: MoAccountText.moduoAccount,
        body: MoAccountText.moduoClosed,
        muted: true,
        action: const MoButton(label: MoAccountText.moduoLogin, small: true, onTap: null),
      ),
    ]);
  }

  Widget _stats(BuildContext context) {
    final c = context.mo;
    Widget stat(String value, String unit, String label, Key key) => Expanded(
          child: Container(
            key: key,
            padding: const EdgeInsets.all(MoSpace.s6),
            decoration: BoxDecoration(color: c.surfaceRaised, border: Border.all(color: c.borderSubtle), borderRadius: BorderRadius.circular(MoRadius.lg)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                Text(value, style: MoText.num(MoText.display).copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
                const SizedBox(width: MoSpace.s2),
                Text(unit, style: MoText.bodySm.copyWith(color: c.textSecondary)),
              ]),
              const SizedBox(height: MoSpace.s2),
              Text(label, style: MoText.caption.copyWith(color: c.textTertiary)),
            ]),
          ),
        );
    const gap = SizedBox(width: MoSpace.s5);
    return Row(children: [
      stat('${_counts['collection_${MoCollection.doing}'] ?? 0}', '部', MoAccountText.statDoing, const ValueKey('mo-account-stat-doing')),
      gap,
      stat('${_counts['collection_${MoCollection.done}'] ?? 0}', '部', MoAccountText.statDone, const ValueKey('mo-account-stat-done')),
      gap,
      stat('${_counts['episode_marks_watched'] ?? 0}', '集', MoAccountText.statEpisodes, const ValueKey('mo-account-stat-eps')),
      gap,
      stat(_hours == 0 ? '0' : (_hours < 10 ? _hours.toStringAsFixed(1) : '${_hours.round()}'), '小时', MoAccountText.statHours, const ValueKey('mo-account-stat-hours')),
    ]);
  }

  /// 观看记录：按天分组，每行「哪部番第几集、几点、看到哪」，点了从那个位置接着看。
  Widget _history(BuildContext context) {
    final c = context.mo;
    final rows = <Widget>[];
    DateTime? day;
    final now = _now();
    final today = DateTime(now.year, now.month, now.day);
    DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);
    // 每天的小计：几集、看了多久。
    final perDay = <DateTime, (int, int)>{};
    for (final h in _recent) {
      final d = dayOf(h.lastWatchTime);
      final watched = h.duration > 0 ? h.lastPosition.clamp(0, h.duration) : h.lastPosition;
      final (n, ms) = perDay[d] ?? (0, 0);
      perDay[d] = (n + 1, ms + watched);
    }
    for (final h in _recent) {
      final t = h.lastWatchTime;
      final d = dayOf(t);
      if (d != day) {
        day = d;
        rows.add(Padding(
          padding: const EdgeInsets.only(top: MoSpace.s5, bottom: MoSpace.s3),
          child: Text(MoAccountText.historyDay(d, today, perDay[d]!.$1, perDay[d]!.$2),
              style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
        ));
      }
      final rec = MoLibraryNames.instance.of(h.filePath);
      final series = rec?.seriesTitle.isNotEmpty == true ? rec!.seriesTitle : (h.animeName.trim().isNotEmpty ? h.animeName.trim() : moMediaFileName(h.filePath));
      final ep = rec?.episodeNumber;
      final epText = ep == null ? '' : '第 ${ep == ep.roundToDouble() ? ep.toInt() : ep} 集';
      final title = ep == null ? series : '$series $epText';
      String clock(int ms) {
        final s = ms ~/ 1000;
        final hh = s ~/ 3600, mm = (s % 3600) ~/ 60, ss = s % 60;
        String two(int v) => v.toString().padLeft(2, '0');
        return hh > 0 ? '$hh:${two(mm)}:${two(ss)}' : '$mm:${two(ss)}';
      }

      final done = h.duration > 0 && (h.watchProgress >= 0.9 || h.lastPosition >= h.duration - 15000);
      final at = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')} · ';
      final total = h.duration > 0 ? '，共 ${clock(h.duration)}' : '';
      rows.add(MoPressable(
        key: ValueKey('mo-account-history-${h.filePath}'),
        onTap: () => unawaited(moPlayVideoPath(h.filePath)),
        semanticLabel: title,
        builder: (context, state) => Container(
          padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4, vertical: MoSpace.s3),
          decoration: BoxDecoration(color: state.hovered ? c.stateHover : Colors.transparent, borderRadius: BorderRadius.circular(MoRadius.md)),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                // 集数用 secondary 色。
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: series, style: TextStyle(color: c.textPrimary)),
                    if (epText.isNotEmpty) TextSpan(text: ' $epText', style: TextStyle(color: c.textSecondary)),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MoText.body,
                ),
                const SizedBox(height: MoSpace.s1),
                // 没看完的「看到…」用青色字。
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: at),
                    if (done)
                      const TextSpan(text: '看完了')
                    else
                      TextSpan(text: '看到 ${clock(h.lastPosition)}', style: TextStyle(color: c.accentText)),
                    TextSpan(text: total),
                  ]),
                  style: MoText.num(MoText.caption).copyWith(color: c.textTertiary),
                ),
              ]),
            ),
            if (state.hovered) Icon(Icons.play_arrow_rounded, size: MoSize.icon.md, color: c.textSecondary),
          ]),
        ),
      ));
    }
    return Column(key: const ValueKey('mo-account-history'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('观看记录', style: MoText.title.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
      if (rows.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: MoSpace.s5),
          child: Text('还没有观看记录', style: MoText.bodySm.copyWith(color: c.textTertiary)),
        )
      else
        ...rows,
    ]);
  }

  Widget _syncCard(BuildContext context) {
    final c = context.mo;
    final s = _sync;
    final a = _account;
    final rb = s.readBack;
    final parts = [
      for (final t in const [MoCollection.doing, MoCollection.wish, MoCollection.done, MoCollection.onHold, MoCollection.dropped])
        if ((rb[t] ?? 0) > 0) '${MoBgmText.collection(t)} ${rb[t]}',
    ];
    Widget toggle(String label, bool value, ValueChanged<bool> on, Key key) => SizedBox(
          height: 40,
          child: Row(children: [
            Expanded(child: Text(label, style: MoText.body.copyWith(color: c.textPrimary))),
            MoSwitch(key: key, value: value, semanticLabel: label, onChanged: on),
          ]),
        );
    // 平时灰字；快到期时只有「令牌…到期」那一段变黄；到期、没同步上时整句黄。
    final gray = MoText.caption.copyWith(color: c.textTertiary);
    final yellow = MoText.caption.copyWith(color: c.statusWarning);
    final spans = <TextSpan>[];
    if (a.expired) {
      spans.add(TextSpan(text: MoAccountText.pendingExpired(s.pending), style: yellow));
    } else if (s.failure != null && s.pending > 0) {
      spans.add(TextSpan(text: MoAccountText.pendingOffline(s.pending), style: yellow));
    } else {
      final at = s.lastSyncAt;
      final first = s.syncing ? MoAccountText.syncing : (at == null ? null : MoAccountText.ago(at, _now()));
      if (first != null) spans.add(TextSpan(text: first, style: gray));
      if (a.expiresAt != null) {
        if (spans.isNotEmpty) spans.add(TextSpan(text: ' · ', style: gray));
        spans.add(TextSpan(text: MoAccountText.tokenUntil(a.expiresAt!), style: a.expiringSoon ? yellow : gray));
      }
    }
    return _card(context, key: const ValueKey('mo-account-sync-card'), children: [
      Text(MoAccountText.syncCard, style: MoText.bodySm.copyWith(color: c.textSecondary)),
      const SizedBox(height: MoSpace.s3),
      if (s.firstSyncDone)
        Text(
          '${MoAccountText.readBack(s.readBackTotal)}${parts.isEmpty ? '' : '：${parts.join(' · ')}'}',
          key: const ValueKey('mo-account-read-back'),
          style: MoText.bodySm.copyWith(color: c.textSecondary),
        ),
      if (s.candidates.isNotEmpty) ...[
        const SizedBox(height: MoSpace.s4),
        Container(
          key: const ValueKey('mo-account-candidates'),
          padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5, vertical: MoSpace.s3),
          decoration: BoxDecoration(color: c.surfaceCanvas, borderRadius: BorderRadius.circular(MoRadius.md)),
          child: Row(children: [
            Expanded(child: Text(MoAccountText.candidates(s.candidates.length), style: MoText.bodySm.copyWith(color: c.textPrimary))),
            MoButton(label: MoAccountText.notNow, kind: MoButtonKind.ghost, small: true, onTap: () => unawaited(s.dismissCandidates())),
            const SizedBox(width: MoSpace.s3),
            MoButton(
              key: const ValueKey('mo-account-add'),
              label: MoAccountText.addEllipsis,
              small: true,
              onTap: () => unawaited(moShowBangumiAddDialog(context, sync: s)),
            ),
          ]),
        ),
      ] else if (s.declinedCandidates.isNotEmpty) ...[
        const SizedBox(height: MoSpace.s4),
        Row(key: const ValueKey('mo-account-declined'), children: [
          Expanded(child: Text(MoAccountText.declined(s.declinedCandidates.length), style: MoText.bodySm.copyWith(color: c.textSecondary))),
          MoButton(
            key: const ValueKey('mo-account-reopen'),
            label: MoAccountText.reopen,
            kind: MoButtonKind.ghost,
            small: true,
            onTap: () => unawaited(moShowBangumiAddDialog(context, sync: s)),
          ),
        ]),
      ],
      const SizedBox(height: MoSpace.s5),
      toggle(MoAccountText.optEpisodes, s.pushEpisodes, (v) => unawaited(s.setOption(episodes: v)), const ValueKey('mo-account-opt-episodes')),
      toggle(MoAccountText.optPull, s.pullEnabled, (v) => unawaited(s.setOption(pull: v)), const ValueKey('mo-account-opt-pull')),
      toggle(MoAccountText.optStatus, s.syncStatus, (v) => unawaited(s.setOption(status: v)), const ValueKey('mo-account-opt-status')),
      const SizedBox(height: MoSpace.s3),
      Row(children: [
        Flexible(child: Text.rich(TextSpan(children: spans), key: const ValueKey('mo-account-sync-foot'))),
        if (s.failure != null && s.failureConnectivity) ...[const SizedBox(width: MoSpace.s3), const MoNetSettingsButton()],
      ]),
    ]);
  }

  Widget _services(BuildContext context) {
    final c = context.mo;
    final a = _account;
    Widget row({required String letter, required String name, required String status, required Widget action, Key? key, bool warn = false, bool muted = false}) => Padding(
          key: key,
          padding: const EdgeInsets.symmetric(vertical: MoSpace.s3),
          child: Row(children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: c.surfaceSunken, borderRadius: BorderRadius.circular(MoRadius.md)),
              // 摩多账号用品牌标（和标题栏同一个图形），别的写首字母。
              child: letter == '摩'
                  ? Opacity(opacity: muted ? 0.6 : 1, child: const MoBrandMark(size: 20))
                  : Text(letter, style: MoText.body.copyWith(color: muted ? c.textTertiary : c.textPrimary, fontWeight: MoFont.bold)),
            ),
            const SizedBox(width: MoSpace.s5),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: MoText.body.copyWith(color: muted ? c.textTertiary : c.textPrimary)),
                Text(status, style: MoText.caption.copyWith(color: warn ? c.statusWarning : c.textTertiary)),
              ]),
            ),
            action,
          ]),
        );
    final u = a.user;
    final bangumi = u == null
        ? row(
            key: const ValueKey('mo-account-svc-bangumi'),
            letter: 'B',
            name: 'Bangumi',
            status: MoAccountText.notConnected,
            action: MoButton(
              key: const ValueKey('mo-account-svc-connect'),
              label: MoAccountText.connectBtn,
              small: true,
              onTap: () => unawaited(moShowBangumiConnectDialog(context, account: a, sync: _sync)),
            ),
          )
        : a.expired
            ? row(
                key: const ValueKey('mo-account-svc-bangumi'),
                letter: 'B',
                name: 'Bangumi',
                status: MoAccountText.tokenExpired,
                warn: true,
                action: MoButton(
                  label: MoAccountText.replaceToken,
                  small: true,
                  onTap: () => unawaited(moShowBangumiConnectDialog(context, account: a, sync: _sync)),
                ),
              )
            : row(
                key: const ValueKey('mo-account-svc-bangumi'),
                letter: 'B',
                name: 'Bangumi',
                status: MoAccountText.connectedAs(u.username),
                action: MoButton(
                  key: const ValueKey('mo-account-disconnect'),
                  label: MoAccountText.disconnect,
                  kind: MoButtonKind.ghost,
                  small: true,
                  onTap: () => unawaited(moConfirmBangumiDisconnect(context, sync: _sync)),
                ),
              );
    return _card(context, key: const ValueKey('mo-account-services'), children: [
      Text(MoAccountText.services, style: MoText.bodySm.copyWith(color: c.textSecondary)),
      const SizedBox(height: MoSpace.s3),
      bangumi,
      row(
        letter: '摩',
        name: MoAccountText.moduoAccount,
        status: MoAccountText.closed,
        muted: true,
        action: const MoButton(label: MoAccountText.login, kind: MoButtonKind.ghost, small: true, onTap: null),
      ),
    ]);
  }

  Widget _localData(BuildContext context) {
    final c = context.mo;
    return _card(context, key: const ValueKey('mo-account-local'), children: [
      Text(MoAccountText.localData, style: MoText.bodySm.copyWith(color: c.textSecondary)),
      const SizedBox(height: MoSpace.s3),
      Text(MoAccountText.localDataBody, style: MoText.bodySm.copyWith(color: c.textTertiary)),
      const SizedBox(height: MoSpace.s5),
      Align(
        alignment: Alignment.centerLeft,
        child: MoButton(
          key: const ValueKey('mo-account-backup'),
          label: MoAccountText.backup,
          small: true,
          onTap: () => MoSettingsRouter.open(UnifiedSettingEntryIds.backupRestore),
        ),
      ),
    ]);
  }
}

/// 同步失败原因的一句话（详情页、个人中心共用）。
String moBgmFailureText(MoBgmUserFailure? f) => switch (f) {
      MoBgmUserFailure.unauthorized => '令牌已到期',
      MoBgmUserFailure.rateLimited => 'Bangumi 让稍后再试',
      MoBgmUserFailure.unavailable => '连不上 Bangumi',
      null => '',
      _ => 'Bangumi 没接受',
    };
