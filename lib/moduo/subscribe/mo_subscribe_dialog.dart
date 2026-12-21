import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions_view.dart' show MoVersionText;
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_releases.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_versions.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_page.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_source_name.dart';
import 'package:nipaplay/moduo/meta/mo_meta_store.dart';
import 'package:nipaplay/moduo/net/mo_site_queue.dart';
import 'package:nipaplay/moduo/settings/mo_settings_forms.dart';
import 'package:nipaplay/moduo/settings/mo_settings_network.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/subscribe/mo_aired.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download_view.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds_view.dart';
import 'package:nipaplay/moduo/subscribe/mo_release_version.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscribe_groups.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions_view.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/settings/unified_settings_entries.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';

// 订阅框：一部番一个，新订阅和改已有的是同一个。

/// 在「片源」某一排点的「订阅」：勾那个组，规格照那一排。
typedef MoSubscribePick = ({int groupId, String? resolution, MoVersionSig sig});

/// 点了「订阅」「保存」以后要接着做的：[aired] 是各条订阅要下的已出的几集，关掉框以后再下，不让人等。
@immutable
class MoSubscribeDone {
  const MoSubscribeDone({required this.title, required this.created, this.aired = const []});
  final String title;

  /// 新订阅；false 是改了已有的。
  final bool created;
  final List<(MoSubscription, List<MoFeedEntry>)> aired;
}

/// 打开订阅框。[existing] 是这部番已有的几条订阅，空的是新订阅；[work] 是从订阅源里的一部作品订。
///
/// [versions] 用来查这部番有哪些字幕组；[found] 是「片源」里已经查到的，有它就不再查。
Future<void> moShowSubscribe(
  BuildContext context, {
  required MoSubscriptions subs,
  required MoDownloads downloads,
  MoBgmCatalogItem? subject,
  List<MoSubscription> existing = const [],
  MoFeedGroup? work,
  MoDiscoverVersions? versions,
  MoShowVersions? found,
  MoSubscribePick? pick,
  FutureOr<String> progress = '',
  VoidCallback? onGoSources,
  VoidCallback? onGoSee,
  VoidCallback? onGoTasks,
}) async {
  final done = await showInViewDialog<MoSubscribeDone>(
    context: context,
    barrierColor: context.mo.scrimModal,
    builder: (_) => MoSubscribeDialog(
      subs: subs,
      downloads: downloads,
      subject: subject,
      existing: existing,
      work: work,
      versions: versions,
      found: found,
      pick: pick,
      progress: progress,
      onGoSources: onGoSources,
    ),
  );
  if (done == null || !context.mounted) return;
  if (done.created) {
    BlurSnackBar.show(context, MoSubText.subscribedToast(done.title), actionText: onGoSee == null ? null : MoSubText.goSee, onAction: onGoSee);
  }
  await moDownloadAiredOf(context, subs, done.aired,
      done: (n) => done.created ? MoAiredText.subscribedToast(done.title, n) : MoSubText.addedToast(n), onTasks: onGoTasks);
}

/// 从一条已有的订阅打开它那部番的订阅框。[progress] 是标题下面那一句，还没算出来的晚一点再出，不等它。
Future<void> moOpenSubscription(BuildContext context, String id,
    {MoSubscriptions? subs, MoDownloads? downloads, MoDiscoverVersions? versions, FutureOr<String> progress = '', VoidCallback? onGoTasks}) async {
  final s = subs ?? MoSubscriptions.instance;
  final d = downloads ?? s.downloads;
  if (!s.loaded) await s.load();
  if (!s.feeds.loaded) await s.feeds.load();
  final sub = s.byId(id);
  if (sub == null) return;
  // 测试里没给时不去查：真的那个会连网、会读写用户的库。
  final v = versions ?? (Platform.environment['FLUTTER_TEST'] == 'true' ? null : MoDiscoverVersions.instance);
  final subjectId = sub.follow.subjectId;
  final subject = subjectId == null || v == null ? null : await _subjectOf(subjectId, sub.follow.title, d);
  if (!context.mounted) return;
  await moShowSubscribe(
    context,
    subs: s,
    downloads: d,
    subject: subject,
    existing: s.sameShow(sub),
    versions: v,
    progress: progress,
    onGoTasks: onGoTasks,
  );
}

/// 查字幕组要这部番的中日文名和集数，从本机存着的资料里拿；没有时只有订阅上写的名字。
Future<MoBgmCatalogItem> _subjectOf(int id, String title, MoDownloads downloads) async {
  final stored = (await MoMetaStore.current?.subject(id))?.catalog;
  if (stored != null) return stored;
  final s = await downloads.cachedSubject(id);
  return MoBgmCatalogItem(
    id: id,
    name: s?.name ?? '',
    nameCn: s == null ? title : s.nameCn,
    eps: s?.eps ?? 0,
    date: s?.date,
    platform: s?.platform ?? '',
  );
}

/// 取消订阅（要确认）：这部番订的几个组一起。返回取消了没有。
Future<bool> moConfirmUnsubscribe(BuildContext context, MoSubscriptions subs, MoSubscription s) async {
  final ok = await moConfirm(
    context,
    title: MoSubText.unsubTitle(s.follow.title),
    body: MoSubText.unsubBody,
    confirmLabel: MoSubText.unsubscribe,
    danger: true,
  );
  if (ok) {
    for (final x in subs.sameShow(s)) {
      await subs.remove(x.id);
    }
  }
  return ok;
}

class MoSubscribeDialog extends StatefulWidget {
  const MoSubscribeDialog({
    super.key,
    required this.subs,
    required this.downloads,
    this.subject,
    this.existing = const [],
    this.work,
    this.versions,
    this.found,
    this.pick,
    this.progress = '',
    this.onGoSources,
  }) : assert(subject != null || work != null || existing.length > 0);
  final MoSubscriptions subs;
  final MoDownloads downloads;

  /// 哪部番；没认出来的是 null。
  final MoBgmCatalogItem? subject;
  final List<MoSubscription> existing;
  final MoFeedGroup? work;
  final MoDiscoverVersions? versions;
  final MoShowVersions? found;
  final MoSubscribePick? pick;
  final FutureOr<String> progress;

  /// 查不到字幕组时的「去片源」。
  final VoidCallback? onGoSources;

  @override
  State<MoSubscribeDialog> createState() => _MoSubscribeDialogState();
}

class _MoSubscribeDialogState extends State<MoSubscribeDialog> {
  MoSubscriptions get _s => widget.subs;
  MoAutoSettings get _settings => MoAutoDownloader.instance.settings;
  late final List<MoSubscription> _had = [...widget.existing];
  bool get _editing => _had.isNotEmpty;
  bool get _fromFeed => widget.work != null;

  // ------------------------------------------------------------------ 字幕组

  /// 订了的在前，其余照「片源」里的顺序。开着的时候不换位置，晚查到的接在后面。
  List<MoSubGroupRow> _rows = const [];
  final Set<String> _on = {};

  /// 打开时就订着的。
  Set<String> _before = const {};

  /// 还在查。
  bool _looking = false;
  MoShowVersions _found = const MoShowVersions();

  /// 该勾哪个已经定了。
  bool _ticked = false;
  int _gen = 0;
  Timer? _grace;
  final _requests = MoPageRequests();

  /// 查了 10 秒还没回来的站（站名用「、」连着）。
  String? _slow;
  Timer? _slowTimer;

  /// 取过完整列表的组。
  final Set<int> _full = {};

  // ------------------------------------------------------------------ 哪部番

  MoBgmSubject? _subject;
  bool _lookingSubject = false;

  /// 查 Bangumi 时连不上（带「网络设置」）。
  bool _unreachable = false;
  bool _offline = false;
  String _workTitle = '';
  List<String> _aliases = const [];
  final Set<String> _feedIds = {};

  // ------------------------------------------------------------------ 规格

  String? _resolution;

  /// 编码（「HEVC 10bit」这种合成一项）、简繁、字幕封装。
  String? _codec;
  MoScript? _script;
  MoSubPack? _pack;

  /// 「只下载选中的版本」。
  bool _strict = false;

  /// 用户改过规格：查到字幕组以后不再替他填。
  bool _specTouched = false;

  final _cap = TextEditingController();
  final _capFocus = FocusNode();
  bool _capTouched = false;
  final _savePath = TextEditingController();
  final _mustContain = TextEditingController();
  final _mustNot = TextEditingController();
  bool _more = false;
  ({String state, MoSourceRef? source, String relPath})? _target;
  bool _otherDisk = false;
  String _defaultPath = '';
  Timer? _debounce;
  bool _saving = false;
  bool _scrolls = false;
  final _scroll = ScrollController();
  final _groupScroll = ScrollController();

  // ------------------------------------------------------------------ 下哪些

  late bool _auto = !_editing || _had.any((s) => s.rule.auto);

  /// 「下载已出的 N 集」勾没勾；null：还没点过，跟着集数走。点过以后不再替用户改。
  bool? _airedChoice;
  MoEvalContext? _ctx;

  /// 各组还要下的；几个组都发了的集只算一次。
  List<({String key, MoAired aired})> _units = const [];
  MoAired _aired = const MoAired();

  late final ({int added, int cap})? _limit = _editing ? _s.limitOf(_had.first) : null;
  late final List<String> _stopped = _editing ? moSubStopLines(_had, _s.feeds, cap: _limit!.cap) : const [];

  /// 到了累计上限停着的。
  late final bool _atCap = _had.any((s) => !s.rule.auto && s.rule.pausedReason == MoAutoPause.cap) ||
      (_editing && !_had.any((s) => s.rule.auto) && _limit!.added >= _limit.cap);

  /// 标题下面那一句。
  String _progress = '';

  int? get _subjectId => _subjectShown ? _subject?.id : widget.subject?.id ?? _had.firstOrNull?.follow.subjectId;

  /// 「番剧」那一块：没认出是哪部番的；只从粘贴的订阅源订的也出，认错了要能改。
  late final bool _subjectShown = _fromFeed || (_editing && _had.every((s) => !s.rule.siteRule));

  /// 粘贴的订阅源订的那一条，能换订阅源。有几条时不给换：分不清换的是哪条。
  late final MoSubscription? _pasted = () {
    final list = [for (final s in _had) if (!s.rule.siteRule) s];
    return list.length == 1 ? list.single : null;
  }();

  bool get _feedsShown => _fromFeed || _pasted != null;

  @override
  void initState() {
    super.initState();
    switch (widget.progress) {
      case final String s:
        _progress = s;
      case final Future<String> f:
        unawaited(f.then((s) => mounted ? setState(() => _progress = s) : null, onError: (Object _) {}));
    }
    final first = _had.firstOrNull;
    _workTitle = first?.follow.title ?? widget.subject?.displayName ?? widget.work!.title ?? '';
    if (first != null) {
      _useRule(first.rule);
      _aliases = _pasted?.rule.aliases ?? const [];
      _feedIds.addAll(_pasted?.rule.feedIds ?? const []);
      final id = first.follow.subjectId;
      if (_subjectShown && id != null) {
        _subject = MoBgmSubject(id: id, name: first.follow.title);
        // 详情（年份、类型、集数）从 Bangumi 缓存里拿，不联网。
        unawaited(widget.downloads.cachedSubject(id).then((s) {
          if (s != null && mounted) setState(() => _subject = s);
        }));
      }
      final mine = [for (final s in _had) moSubRowsOf(s, _s)];
      _rows = [for (final m in mine) ...m.on, for (final m in mine) ...m.off];
      _on.addAll([for (final m in mine) for (final r in m.on) r.key]);
      _before = {..._on};
    } else if (widget.work case final w?) {
      _aliases = [if (w.title != null) w.title!];
      final want = {for (final a in _aliases) moNormalizeWork(a)};
      _feedIds.addAll([
        // 同一条在几个订阅源里都有时，几个都算。
        for (final v in _s.feeds.feeds)
          if (v.groups.any((g) => g.title != null && want.contains(moNormalizeWork(g.title!)))) v.feed.id,
      ]);
      _rows = moPastedRows(_s, _aliases, _feedIds);
      final top = _rows.first;
      _on.add(top.key);
      _ticked = true;
      final res = <String, int>{};
      for (final e in top.entries) {
        if (e.resolution case final r?) res[r] = (res[r] ?? 0) + 1;
      }
      if (res.isNotEmpty) _resolution = (res.entries.toList()..sort((a, b) => b.value - a.value)).first.key;
      unawaited(_findSubject(top.entries.isEmpty ? _workTitle : top.entries.first.item.title));
    }
    _cap.text = '${_limit?.cap ?? _settings.defaultTotalCap}';
    if (_atCap) {
      _more = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _focusCap());
    }
    if (widget.versions != null && widget.subject != null && !_fromFeed) {
      _looking = true;
      final found = widget.found;
      unawaited(found != null ? _apply(found, last: true) : _lookUp());
    }
    unawaited(_initPath());
  }

  void _focusCap() {
    if (!mounted) return;
    _capFocus.requestFocus();
    final c = _capFocus.context;
    if (c != null) unawaited(Scrollable.ensureVisible(c, alignment: 1));
  }

  @override
  void dispose() {
    _requests.cancel();
    _slowTimer?.cancel();
    _grace?.cancel();
    _debounce?.cancel();
    _scroll.dispose();
    _groupScroll.dispose();
    _cap.dispose();
    _capFocus.dispose();
    _savePath.dispose();
    _mustContain.dispose();
    _mustNot.dispose();
    super.dispose();
  }

  void _useRule(MoRule r) {
    _resolution = r.resolutions.firstOrNull;
    _codec = r.versionPrefs.codecLabel;
    // 旧规则里的「字幕语言」搬到「简繁」上。
    _script = r.versionPrefs.script ?? moScriptOfTags(r.subtitleLangs);
    _pack = r.versionPrefs.pack;
    _strict = r.strictVersions;
    _savePath.text = r.savePath;
    _mustContain.text = r.mustContain.join(' ');
    _mustNot.text = r.mustNot.join(' ');
  }

  void _useSig(String? resolution, MoVersionSig sig) {
    if (_specTouched) return;
    _resolution = resolution;
    _codec = sig.codecLabel;
    _script = sig.script;
    _pack = sig.pack;
  }

  /// 会影响下哪几集的改动都走这里。
  void _change(VoidCallback f) => setState(() {
        f();
        _recount();
      });

  void _changeSpec(VoidCallback f) {
    _specTouched = true;
    _change(f);
  }

  // ------------------------------------------------------------------ 查字幕组

  /// 蜜柑的先到，等别的站最多再等这么久；蜜柑上没有的，等几个站都有结果。
  static const _graceTime = Duration(milliseconds: 400);

  Future<void> _lookUp() async {
    final v = widget.versions!, s = widget.subject!;
    final sites = <MoReleaseSite, MoSiteVersionsResult>{};
    MoVersionsResult? mikan;
    var shown = false;
    MoShowVersions now() => MoShowVersions.of(mikan, {...sites}, single: moSubjectSingle(s));
    _slowTimer = Timer(const Duration(seconds: 10), () {
      final names = [if (mikan == null) 'mikan', for (final site in MoReleaseSite.values) if (!sites.containsKey(site)) site.id];
      if (mounted && _looking && names.isNotEmpty) setState(() => _slow = names.map(MoVersionText.siteLabel).join('、'));
    });
    Future<void> show() {
      shown = true;
      _grace?.cancel();
      final found = now();
      return _apply(found, last: found.done);
    }

    Future<void> arrived() async {
      if (!mounted) return;
      final found = now();
      if (shown || found.done) return show();
      if (mikan != null && found.groups.isNotEmpty) _grace ??= Timer(_graceTime, () => unawaited(show()));
    }

    Future<void> ofMikan() async {
      try {
        mikan = await _requests.run(() => v.versions(s));
      } catch (e) {
        debugPrint('[MoSubscribe] 蜜柑计划没取到：$e');
        mikan = MoVersionsResult(MoVersionsState.unavailable, error: e);
      }
      await arrived();
    }

    Future<void> ofSite(MoReleaseSite site) async {
      try {
        sites[site] = await _requests.run(() => v.siteVersions(s, site));
      } catch (e) {
        debugPrint('[MoSubscribe] ${site.id} 没取到：$e');
        sites[site] = MoSiteVersionsResult(site, MoSiteVersionsState.unavailable, error: e);
      }
      await arrived();
    }

    await Future.wait([ofMikan(), for (final site in MoReleaseSite.values) ofSite(site)]);
  }

  Future<void> _apply(MoShowVersions found, {required bool last}) async {
    final gen = ++_gen;
    final v = widget.versions!, s = widget.subject!;
    final groups = <(MoVersionGroup, List<MoFeedEntry>)>[];
    try {
      for (final g in found.groups) {
        groups.add((g, await v.feedEntriesOf(g)));
      }
    } catch (e) {
      debugPrint('[MoSubscribe] 字幕组没列出来：$e');
    }
    if (!mounted || gen != _gen) return;
    _change(() {
      _found = found;
      _looking = !last;
      final rows = [..._rows];
      for (final (g, entries) in groups) {
        final sub = v.subscriptionOf(s.id, g, found.mikanId, all: found.groups);
        final at = rows.indexWhere((r) =>
            r.group?.id == g.id ||
            (sub != null && r.sub?.id == sub.id && (sub.rule.feedScoped || moSiteNorm(r.name) == moSiteNorm(g.name))));
        if (at >= 0) {
          rows[at] = rows[at].found(g, entries);
          continue;
        }
        if (!MoDiscoverVersions.canSubscribe(g, found)) continue;
        final site = MoDiscoverVersions.siteToSubscribe(g, found.sites);
        rows.add(MoSubGroupRow(
          key: site != null
              ? '${site.id}:${moSiteNorm(g.name)}'
              : g.joint
                  ? moJointRowKey(MoDiscoverVersions.siteKeyOf(found.mikanId!, g.mikanSource!), g.name)
                  : MoDiscoverVersions.siteKeyOf(found.mikanId!, g.id),
          name: g.name,
          source: site?.label ?? MoSubGroupText.mikan,
          site: site?.id ?? 'mikan',
          group: g,
          entries: entries,
        ));
      }
      _rows = rows;
      _tickFirst();
    });
    _fetchFull();
  }

  /// 查到字幕组以后勾哪个：「片源」里点的那个；没有点的，新订阅勾发得最全的一个。
  void _tickFirst() {
    if (_ticked) return;
    if (widget.pick case final p?) {
      final row = _rows.where((r) => r.group?.id == p.groupId).firstOrNull;
      if (row == null) return;
      _ticked = true;
      _on.add(row.key);
      if (!_editing) _useSig(p.resolution, p.sig);
      return;
    }
    final groups = [for (final r in _rows) if (r.group case final g?) g];
    if (_editing || groups.isEmpty) return;
    _ticked = true;
    final best = moFullestGroup(groups)!;
    _on.add(_rows.firstWhere((r) => r.group?.id == best.id).key);
    // 编码和字幕封装留着「不限」：全照这个组的填，再勾别的组、或者哪天标题的写法变了，每集都要白等。
    if (moFullestRow(best) case final row?) _useSig(row.resolution, MoVersionSig(script: row.sig.script));
  }

  /// 蜜柑的番剧页上一个组只列最近的几条：勾上的组把完整的取回来，不然早的几集算不进「已出」。
  void _fetchFull() {
    for (final r in _rows) {
      final g = r.group;
      if (g == null || !g.hasMore || g.siteOnly || !_on.contains(r.key) || !_full.add(g.id)) continue;
      unawaited(() async {
        try {
          final full = await _requests.run(() => widget.versions!.fullGroup(_found, g));
          if (full == null) return;
          final entries = await widget.versions!.feedEntriesOf(full);
          if (mounted) _change(() => _rows = [for (final x in _rows) x.key == r.key ? x.found(full, entries) : x]);
        } catch (e) {
          debugPrint('[MoSubscribe] 完整列表没取到：$e');
        }
      }());
    }
  }

  void _toggle(MoSubGroupRow r) {
    _change(() => _on.contains(r.key) ? _on.remove(r.key) : _on.add(r.key));
    _fetchFull();
  }

  void _toggleFeed(String id) => _change(() {
        _feedIds.contains(id) ? _feedIds.remove(id) : _feedIds.add(id);
        final now = {
          for (final r in moPastedRows(_s, _aliases, _feedIds, sub: _pasted, groups: _pasted?.rule.groups ?? const [])) r.key: r,
        };
        _rows = [for (final r in _rows) now[r.key] ?? r];
      });

  // ------------------------------------------------------------------ 认是哪部番

  Future<void> _findSubject(String title) async {
    setState(() => _lookingSubject = true);
    // 媒体库里认得就不联网；不认得、联网识别开着才查（只发作品名，照媒体库识别的规矩）。
    final g = await widget.downloads.guess(title);
    final online = g == null ? await widget.downloads.onlineRecognitionEnabled() : true;
    if (!mounted) return;
    setState(() {
      _lookingSubject = false;
      _subject = g?.subject;
      _offline = g == null && !online;
      _unreachable = g == null && online && widget.downloads.lastGuessUnreachable;
      if (g != null) _workTitle = g.subject.displayName;
    });
    await _loadContext();
  }

  Future<void> _pickSubject() async {
    final g = await showInViewDialog<MoDownloadGuess>(
      context: context,
      barrierColor: context.mo.scrimModal,
      builder: (_) => MoPickSubjectDialog(
        downloads: widget.downloads,
        initial: _subject == null ? null : MoDownloadGuess(subject: _subject!),
      ),
    );
    if (g != null && mounted) {
      setState(() {
        _subject = g.subject;
        _workTitle = g.subject.displayName;
        _offline = false;
      });
      await _loadContext();
    }
  }

  // ------------------------------------------------------------------ 下哪几集

  /// 这部番本机有哪几集、下载里有什么。换了番剧要重读。
  Future<void> _loadContext() async {
    final id = _subjectId;
    // 认出是哪部番的，几个组加过的都算；没认出的只看这一条自己的。
    final ctx = await _s.contextFor(subjectId: id, ruleId: id == null ? _had.firstOrNull?.id : null);
    if (mounted && _subjectId == id) _change(() => _ctx = ctx);
  }

  static List<String> _words(String s) => [for (final w in s.split(RegExp(r'\s+'))) if (w.trim().isNotEmpty) w.trim()];

  /// 框里填的这一份规格，写到每一条上。
  MoRule _spec(MoRule rule) {
    final codec = MoVersionPrefs.parseCodecLabel(_codec);
    return rule.copyWith(
      resolutions: [if (_resolution != null) _resolution!],
      // 「字幕语言」并进了「简繁」：存规则时清掉旧的一项。
      subtitleLangs: const [],
      versionPrefs: MoVersionPrefs(codec: codec.codec, bitDepth: codec.bitDepth, script: _script, pack: _pack),
      strictVersions: _strict && _hasPrefs,
      mustContain: _words(_mustContain.text),
      mustNot: _words(_mustNot.text),
      savePath: _savePath.text.trim() == _defaultPath ? '' : _savePath.text.trim(),
    );
  }

  MoRule _draft({bool feedScoped = false}) {
    final now = DateTime.now();
    return _spec(MoRule(
        id: 'draft',
        followId: 'draft',
        feedScoped: feedScoped,
        totalCap: _capValue ?? _settings.defaultTotalCap,
        createdAt: now,
        updatedAt: now));
  }

  /// 粘贴的那一条勾了哪几个组；一个组名都没有的、原来就没选组又都勾着的，照旧是空的（不限）。
  List<String> _groupsOf(MoSubscription? sub) {
    final rows = [for (final r in _rows) if (r.pasted && r.sub?.id == sub?.id) r];
    final on = [for (final r in rows) if (_on.contains(r.key)) r.name];
    final any = rows.length == 1 && rows.single.any;
    return any || (sub != null && sub.rule.groups.isEmpty && on.length == rows.length) ? const [] : on;
  }

  void _recount() {
    final ctx = _ctx;
    if (ctx == null) return;
    // 这一份的条目已经是这部番、这个组的，不再比作品名和组名。
    final draft = _draft(feedScoped: true);
    final units = <({String key, MoAired aired})>[];
    for (final r in _rows) {
      if (!_on.contains(r.key)) continue;
      if (!r.pasted) {
        units.add((key: r.key, aired: MoAired.of(_s.checkEntries(draft, r.entries, ctx))));
        continue;
      }
      // 粘贴的一条管几个组，一起算。
      final key = 'feed:${r.sub?.id ?? ''}';
      if (units.any((u) => u.key == key)) continue;
      final mine = r.sub == null || r.sub?.id == _pasted?.id;
      final rule = _draft().copyWith(
          feedIds: mine ? _feedIds.toList() : r.sub!.rule.feedIds, aliases: r.sub?.rule.aliases ?? _aliases, groups: _groupsOf(r.sub));
      units.add((key: key, aired: MoAired.of(_s.check(rule, ctx))));
    }
    final m = MoAired.merge([for (final u in units) u.aired]);
    _aired = m.all;
    _units = [for (final (i, u) in units.indexed) (key: u.key, aired: m.parts[i])];
  }

  int? get _usable => moUsableBytes(widget.downloads,
      savePath: _savePath.text.trim(), defaultPath: _defaultPath, minFreeBytes: _settings.minFreeBytes);

  /// 新订阅默认勾着；已订阅的多勾了一个组才自动勾上，免得只改保存位置也下一批。超过一季的量、放不下的都不勾。
  bool get _airedOn {
    final a = _aired;
    if (a.isEmpty || !a.fits(_usable)) return false;
    return _airedChoice ?? (a.count <= MoAired.checkedUpTo && (!_editing || _on.any((k) => !_before.contains(k))));
  }

  // ------------------------------------------------------------------ 保存到

  Future<void> _initPath() async {
    _defaultPath = await widget.downloads.defaultSavePath();
    final saved = _editing ? '' : await widget.downloads.settings.savePath();
    if (!mounted) return;
    // 规则没写保存位置时用的是下载器的默认保存位置，框里照样写出来。
    if (_savePath.text.trim().isEmpty) _savePath.text = saved.isNotEmpty ? saved : _defaultPath;
    await _loadContext();
    await _checkPath();
  }

  void _onPathChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => unawaited(_checkPath()));
    setState(() {});
  }

  Future<void> _checkPath() async {
    final path = _savePath.text.trim().isEmpty ? _defaultPath : _savePath.text.trim();
    final t = await widget.downloads.saveTargetOf(path);
    if (!mounted) return;
    setState(() {
      _target = t;
      _otherDisk = moDifferentDisk(path, _defaultPath);
    });
  }

  // ------------------------------------------------------------------ 累计上限

  bool get _hasPrefs => _codec != null || _script != null || _pack != null;
  int? get _capValue {
    final v = int.tryParse(_cap.text.trim());
    return v == null || v < 1 ? null : v;
  }

  void _capChanged() => setState(() {
        _capTouched = true;
        // 到了上限停下的，把数改大就是要接着下。
        if (_atCap && (_capValue ?? 0) > _limit!.added) _auto = true;
      });

  // ------------------------------------------------------------------ 保存

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await _saveNow();
    } catch (e) {
      // 写订阅库失败（比如外部进程占着库超过 busy_timeout）：记日志，不弹东西；「保存」放回来，对话框留着，可以再点
      debugPrint('[MoSubscriptions] 订阅没保存成：${e.runtimeType}');
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveNow() async {
    final units = _airedOn ? _units : const <({String key, MoAired aired})>[];
    final auto = _auto;

    /// 各组最后在哪条订阅上。
    final ids = <String, String>{};

    // 先建后删：累计上限、已添加几条跟着这部番走，一条都不剩才清零。
    final draft = _draft();
    for (final r in _rows) {
      if (r.sub != null || r.pasted || !_on.contains(r.key)) continue;
      ids[r.key] = (await widget.versions!.subscribeGroup(widget.subject!, _found, r.group!, draft)).id;
    }
    if (_fromFeed) {
      final made = await _s.create(
        title: _workTitle,
        subjectId: _subject?.id,
        feedIds: _feedIds.toList(),
        aliases: _aliases,
        groups: _groupsOf(null),
        resolutions: draft.resolutions,
        versionPrefs: draft.versionPrefs,
        strictVersions: draft.strictVersions,
        mustContain: draft.mustContain,
        mustNot: draft.mustNot,
        savePath: draft.savePath,
        totalCap: draft.totalCap,
      );
      ids['feed:'] = made.id;
    }

    final gone = <String>[];
    for (final s in _had) {
      final rows = [for (final r in _rows) if (r.sub?.id == s.id && _on.contains(r.key)) r];
      if (rows.isEmpty) {
        gone.add(s.id);
        continue;
      }
      for (final r in rows) {
        ids[r.pasted ? 'feed:${s.id}' : r.key] = s.id;
      }
      List<String>? feedIds, groups;
      if (s.id == _pasted?.id) {
        feedIds = _feedIds.toList();
      } else if (auto && s.rule.siteRule && widget.versions != null) {
        // 订阅源删掉了的，要接着自动下载就照原来的建回来。
        feedIds = await widget.versions!.reviveFeeds(s.rule);
      }
      if (!s.rule.siteRule) {
        groups = _groupsOf(s);
      } else if (s.rule.subjectScoped && s.rule.groups.isNotEmpty) {
        groups = [for (final r in rows) r.name];
      }
      final now = _s.byId(s.id);
      if (now != null) await _s.updateRule(_spec(now.rule).copyWith(feedIds: feedIds, groups: groups));
    }
    if (_subjectShown && _editing) {
      final f = (_s.byId(_had.first.id) ?? _had.first).follow;
      if (_subject?.id != f.subjectId || _workTitle != f.title) {
        await _s.updateFollow(f.copyWith(subjectId: _subject?.id, clearSubject: _subject == null, title: _workTitle));
      }
    }

    final kept = {...ids.values};
    if (_capTouched && _capValue != null) {
      if (_s.byId(kept.first) case final s?) await _s.setCap(s, _capValue!);
    }
    for (final id in kept) {
      final s = _s.byId(id);
      if (s == null) continue;
      final limit = _s.limitOf(s);
      // 上限改大了、又没勾自动下载：不再算停在上限，是自己关的。
      final raised = !auto && s.rule.pausedReason == MoAutoPause.cap && limit.cap > limit.added;
      // 粘贴的地址没了，打开也不会更新。
      if ((s.rule.auto == auto && !raised) || (auto && moRuleStale(s.rule, _s.feeds))) continue;
      await _s.setAuto(s, auto);
    }
    for (final id in gone) {
      await _s.remove(id);
    }
    if (!mounted) return;
    Navigator.of(context).pop(MoSubscribeDone(title: _workTitle, created: !_editing, aired: [
      for (final u in units)
        if (!u.aired.isEmpty)
          if (_s.byId(ids[u.key] ?? '') case final s?) (s, u.aired.entries),
    ]));
  }

  Future<void> _unsubscribe() async {
    if (await moConfirmUnsubscribe(context, _s, _had.first) && mounted) Navigator.of(context).pop();
  }

  // ------------------------------------------------------------------ 界面

  Widget _label(BuildContext context, String title, {double top = MoSpace.s6}) => Padding(
        padding: EdgeInsets.only(top: top, bottom: MoSpace.s3),
        child: Text(title, style: MoText.bodySm.copyWith(color: context.mo.textSecondary)),
      );

  /// 最上面那一条黄底：哪几个组停了、为什么。
  Widget _stopBar(BuildContext context) {
    final c = context.mo;
    return Container(
      key: const ValueKey('mo-sub-stopped'),
      margin: const EdgeInsets.only(bottom: MoSpace.s5),
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5, vertical: MoSpace.s4),
      decoration: BoxDecoration(color: c.statusWarningSubtle, borderRadius: BorderRadius.circular(MoRadius.md)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(height: 20, child: Icon(Icons.info_outline_rounded, size: MoSize.icon.sm, color: c.statusWarning)),
        const SizedBox(width: MoSpace.s4),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final line in _stopped) Text(line, style: MoText.num(MoText.bodySm).copyWith(color: c.textPrimary)),
          ]),
        ),
      ]),
    );
  }

  Widget _subjectBlock(BuildContext context) {
    final c = context.mo;
    final s = _subject;
    Widget body;
    Widget? action;
    MoButton pick(String label) => MoButton(label: label, kind: MoButtonKind.ghost, small: true, onTap: () => unawaited(_pickSubject()));
    if (_lookingSubject) {
      body = Row(children: [
        SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.5, color: c.textTertiary)),
        const SizedBox(width: MoSpace.s4),
        Text(MoSubText.looking, style: MoText.bodySm.copyWith(color: c.textSecondary)),
      ]);
    } else if (s != null) {
      body = Row(children: [
        MoDlPoster(path: widget.downloads.posterOfSubject(s.id), recognized: true),
        const SizedBox(width: MoSpace.s5),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
            Text(MoSubText.subjectMeta(s), style: MoText.caption.copyWith(color: c.textTertiary)),
          ]),
        ),
      ]);
      action = pick(MoSubText.change);
    } else {
      body = Text(
          _offline
              ? MoSubText.offlineUnknown
              : _unreachable
                  ? MoSubText.unreachable
                  : MoSubText.notFound,
          key: const ValueKey('mo-sub-subject-text'),
          style: MoText.bodySm.copyWith(color: c.textSecondary));
      action = _unreachable
          ? MoSetControls(children: [const MoNetSettingsButton(), pick(MoSubText.pick)])
          : _offline
              ? MoButton(
                  label: MoSubText.goSettings,
                  kind: MoButtonKind.ghost,
                  small: true,
                  onTap: () => MoSettingsRouter.open(UnifiedSettingEntryIds.remoteMediaLibrary),
                )
              : pick(MoSubText.pick);
    }
    return Container(
      key: const ValueKey('mo-sub-subject'),
      padding: const EdgeInsets.all(MoSpace.s5),
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        border: Border.all(color: c.borderDefault),
        borderRadius: BorderRadius.circular(MoRadius.md),
      ),
      child: Row(children: [Expanded(child: body), if (action != null) action]),
    );
  }

  static const double _groupHeight = 36;

  /// 四行以内全露；再多就露四行半，看得出下面还有。
  Widget _groupList(BuildContext context) {
    final c = context.mo;
    Widget line(String text, String key) => Container(
          key: ValueKey(key),
          height: _rows.isEmpty ? 32 : _groupHeight,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5),
          child: Text(text, style: MoText.bodySm.copyWith(color: c.textTertiary)),
        );
    final n = _rows.length + (_looking ? 1 : 0);
    final list = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final r in _rows) _groupRow(context, r),
      if (_looking) line(_slow == null ? MoSubText.lookingGroups : MoVersionText.siteSlow(_slow!), 'mo-sub-groups-looking'),
      if (n == 0) line(MoSubText.noGroups, 'mo-sub-groups-none'),
    ]);
    return Container(
      key: const ValueKey('mo-sub-groups'),
      height: n > 4 ? _groupHeight * 4.5 : null,
      decoration: BoxDecoration(border: Border.all(color: c.borderSubtle), borderRadius: BorderRadius.circular(MoRadius.md)),
      clipBehavior: Clip.antiAlias,
      child: n > 4
          ? RawScrollbar(
              controller: _groupScroll,
              thumbVisibility: true,
              thickness: 4,
              radius: const Radius.circular(2),
              thumbColor: c.borderStrong,
              mainAxisMargin: 3,
              crossAxisMargin: 3,
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
                child: SingleChildScrollView(controller: _groupScroll, primary: false, child: list),
              ),
            )
          : list,
    );
  }

  Widget _groupRow(BuildContext context, MoSubGroupRow r) {
    final c = context.mo;
    final on = _on.contains(r.key);
    final note = r.note(_resolution);
    return MoPressable(
      key: ValueKey('mo-sub-group-${r.key}'),
      onTap: () => _toggle(r),
      selected: on,
      semanticLabel: '${r.name}，$note',
      focusInset: true,
      builder: (context, state) => Container(
        height: _groupHeight,
        color: state.hovered ? c.stateHover : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5),
        child: Row(children: [
          MoCheckBox(value: on),
          const SizedBox(width: MoSpace.s5),
          Expanded(child: MoOneLine(r.name, style: MoText.bodySm.copyWith(color: c.textPrimary))),
          const SizedBox(width: MoSpace.s5),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 240),
            child: Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
          ),
        ]),
      ),
    );
  }

  Widget _select<T extends Object>(String key, String label, T? value, List<T> options, ValueChanged<T?> onChanged, {String Function(T v)? text}) =>
      Expanded(
        child: MoField(
          label: label,
          child: MoSelect<T?>(
            key: ValueKey(key),
            value: value,
            semanticLabel: label,
            options: [MoSelectOption<T?>(null, MoSubText.any), for (final v in options) MoSelectOption<T?>(v, text == null ? '$v' : text(v))],
            onChanged: (v) => _changeSpec(() => onChanged(v)),
          ),
        ),
      );

  /// 几个组共用的一份规格。选项是「不限」加这几个组里实际出现过的写法，出现得多的在前；规则里存着的照样列。
  List<Widget> _specs(BuildContext context) {
    final c = context.mo;
    final releases = [for (final r in _rows) for (final e in r.entries) e.release];
    final resolutions = <String>{for (final r in releases) if (r.resolution != null) r.resolution!, if (_resolution != null) _resolution!}.toList()
      ..sort();
    List<T> byCount<T extends Object>(Iterable<T?> values, T? keep) {
      final count = <T, int>{};
      for (final v in values) {
        if (v != null) count[v] = (count[v] ?? 0) + 1;
      }
      if (keep != null) count.putIfAbsent(keep, () => 0);
      return count.keys.toList()..sort((a, b) => count[b]!.compareTo(count[a]!));
    }

    final sigs = [for (final r in releases) MoVersionSig.of(r)];
    return [
      const SizedBox(height: MoSpace.s5),
      Row(children: [
        _select<String>('mo-sub-resolution', MoSubText.resolution, _resolution, resolutions, (v) => _resolution = v),
        const SizedBox(width: MoSpace.s5),
        _select<String>('mo-sub-codec', MoSubText.codec, _codec, byCount(sigs.map((v) => v.codecLabel), _codec), (v) => _codec = v),
      ]),
      const SizedBox(height: MoSpace.s5),
      Row(children: [
        _select<MoScript>('mo-sub-script', MoSubText.script, _script, byCount(sigs.map((v) => v.script), _script), (v) => _script = v,
            text: (v) => v == MoScript.both ? MoSubText.scriptBoth : v.label),
        const SizedBox(width: MoSpace.s5),
        _select<MoSubPack>('mo-sub-pack', MoSubText.pack, _pack, byCount(sigs.map((v) => v.pack), _pack), (v) => _pack = v,
            text: (v) => v.label),
      ]),
      const SizedBox(height: MoSpace.s3),
      Text(MoAutoText.versionNote(picked: _hasPrefs, strict: _strict && _hasPrefs, waitMinutes: _settings.preferWaitMinutes),
          key: const ValueKey('mo-sub-version-note'), style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
      const SizedBox(height: MoSpace.s3),
      Tooltip(
        message: _hasPrefs ? '' : MoAutoText.strictDisabled,
        child: MoPressable(
          key: const ValueKey('mo-sub-strict'),
          onTap: _hasPrefs ? () => _changeSpec(() => _strict = !_strict) : null,
          semanticLabel: MoAutoText.strict,
          builder: (context, state) => Opacity(
            opacity: _hasPrefs ? 1 : 0.45,
            child: Row(children: [
              MoCheckBox(value: _strict && _hasPrefs),
              const SizedBox(width: MoSpace.s4),
              Text(MoAutoText.strict, style: MoText.bodySm.copyWith(color: c.textPrimary)),
            ]),
          ),
        ),
      ),
    ];
  }

  List<Widget> _path(BuildContext context) {
    final c = context.mo;
    final t = _target;
    return [
      _label(context, MoSubText.saveTo),
      MoTextInput(key: const ValueKey('mo-sub-path'), controller: _savePath, onChanged: (_) => _onPathChanged()),
      if (t != null) ...[
        const SizedBox(height: MoSpace.s3),
        Row(children: [
          Expanded(
            child: Text(
              t.state == 'inScope'
                  ? MoSubText.willImport('${MoSourceName.of(t.source!)}${t.relPath.isEmpty ? '' : ' · ${t.relPath}'}')
                  : t.state == 'notInScope'
                      ? MoSubText.notInScope
                      : MoSubText.unmapped,
              key: const ValueKey('mo-sub-target'),
              style: MoText.caption.copyWith(color: t.state == 'inScope' ? c.textTertiary : c.statusWarning),
            ),
          ),
          if (t.state != 'inScope')
            MoButton(
              label: t.state == 'notInScope' ? MoSubText.goPick : MoSubText.goSettings,
              kind: MoButtonKind.ghost,
              small: true,
              onTap: () => MoSettingsRouter.open(
                  t.state == 'notInScope' ? UnifiedSettingEntryIds.remoteMediaLibrary : UnifiedSettingEntryIds.downloader),
            ),
        ]),
      ],
      if (_otherDisk) ...[
        const SizedBox(height: MoSpace.s2),
        Text(MoSubText.otherDisk, key: const ValueKey('mo-sub-other-disk'), style: MoText.caption.copyWith(color: c.textTertiary)),
      ],
    ];
  }

  /// 勾着的组里，有新集要由本机定时检查、那个开关又关着的。没有时 null。
  String? get _needsLocal {
    if (!_auto || _settings.checkHere) return null;
    final on = [for (final r in _rows) if (_on.contains(r.key) && r.site != 'mikan') r];
    if (on.isEmpty) return null;
    final sites = {for (final r in on) if (!r.pasted) r.source};
    return MoSubGroupText.local(
        sites.isEmpty ? MoSubGroupText.thisFeed : [...sites, if (on.any((r) => r.pasted)) MoSubGroupText.pastedFeed].join('、'));
  }

  Widget _picks(BuildContext context) {
    final c = context.mo;
    final local = _needsLocal;
    return Padding(
      key: const ValueKey('mo-sub-picks'),
      padding: const EdgeInsets.only(top: MoSpace.s6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        MoPickCard(children: [
          if (!_aired.isEmpty)
            MoAiredTile(
              key: const ValueKey('mo-sub-aired'),
              aired: _aired,
              value: _airedOn,
              usable: _usable,
              brief: true,
              onChanged: (v) => setState(() => _airedChoice = v),
            ),
          MoPickTile(
            key: const ValueKey('mo-sub-auto'),
            value: _auto,
            title: MoAiredText.autoTitle,
            note: MoSubText.autoNote(_settings.perRule, _capValue ?? _limit?.cap ?? _settings.defaultTotalCap, added: _limit?.added),
            onChanged: (v) => setState(() {
              _auto = v;
              // 上限没改大就打开，下一轮又会停：把那一格露出来。
              if (v && _atCap) _more = true;
            }),
            extras: [
              if (local != null)
                SizedBox(
                  key: const ValueKey('mo-sub-needs-local'),
                  height: 24,
                  child: Row(children: [
                    Flexible(
                        child: Text(local, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.caption.copyWith(color: c.textSecondary))),
                    const SizedBox(width: MoSpace.s4),
                    MoButton(
                      key: const ValueKey('mo-sub-go-local'),
                      label: MoSubText.goSettings,
                      kind: MoButtonKind.ghost,
                      small: true,
                      onTap: () => MoSettingsRouter.open(moSubscriptionSettingsId),
                    ),
                  ]),
                ),
            ],
          ),
        ]),
        if (_auto && !_settings.enabled) ...[
          const SizedBox(height: MoSpace.s5),
          Text(MoSubText.autoGlobalOff, key: const ValueKey('mo-sub-auto-global-off'), style: MoText.caption.copyWith(color: c.textTertiary)),
        ],
      ]),
    );
  }

  List<Widget> _moreFields(BuildContext context) {
    final c = context.mo;
    return [
      const SizedBox(height: MoSpace.s4),
      if (_feedsShown) ...[
        _label(context, MoSubText.fromFeeds, top: 0),
        for (final id in {for (final e in moWorkEntries(_s, _aliases)) e.feedId, ..._feedIds, ...?_pasted?.rule.feedIds})
          MoPressable(
            key: ValueKey('mo-sub-feed-$id'),
            onTap: () => _toggleFeed(id),
            semanticLabel: _feedTitles[id] ?? MoSubText.removedFeed,
            builder: (context, state) => Padding(
              padding: const EdgeInsets.symmetric(vertical: MoSpace.s2),
              child: Row(children: [
                MoCheckBox(value: _feedIds.contains(id)),
                const SizedBox(width: MoSpace.s4),
                Expanded(
                  child: Text(_feedTitles[id] ?? MoSubText.removedFeed,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
                ),
              ]),
            ),
          ),
        const SizedBox(height: MoSpace.s5),
      ],
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: MoField(
            label: MoSubText.mustContain,
            hint: MoSubText.mustContainHint,
            child: MoTextInput(key: const ValueKey('mo-sub-must'), controller: _mustContain, onChanged: (_) => _change(() {})),
          ),
        ),
        const SizedBox(width: MoSpace.s5),
        Expanded(
          child: MoField(
            label: MoSubText.mustNot,
            hint: MoSubText.mustNotHint,
            child: MoTextInput(key: const ValueKey('mo-sub-mustnot'), controller: _mustNot, onChanged: (_) => _change(() {})),
          ),
        ),
      ]),
      const SizedBox(height: MoSpace.s5),
      MoField(
        label: MoAutoText.capField,
        error: _capValue == null ? MoAutoText.badNumber : null,
        child: Align(
          alignment: Alignment.centerLeft,
          child: MoTextInput(
            key: const ValueKey('mo-sub-cap'),
            controller: _cap,
            focusNode: _capFocus,
            width: moNumberFieldWidth,
            unit: MoAutoText.unitItems,
            error: _capValue == null,
            onChanged: (_) => _capChanged(),
          ),
        ),
      ),
    ];
  }

  late final Map<String, String> _feedTitles = moFeedTitles([for (final v in _s.feeds.feeds) v.feed]);

  /// 放不下、要滚的时候底部按钮上面出分隔线。每帧之后看一次。
  void _checkScrolls() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final scrolls = _scroll.position.maxScrollExtent > 0;
      if (scrolls != _scrolls) setState(() => _scrolls = scrolls);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final none = _rows.isEmpty && !_looking;
    final airedOn = _airedOn;
    final progress = _progress;
    // 左下角的键：字和上面的内容左边对齐。
    Widget atLeft(double pad, Widget child) => Transform.translate(offset: Offset(-pad, 0), child: child);
    _checkScrolls();
    return MoDialogFrame(
      width: MoSize.layout.dialogWidthMd,
      title: MoSubText.dialogTitle(_workTitle),
      subtitle: progress.isEmpty ? null : progress,
      showClose: true,
      autofocus: false,
      // 中间那段滚，标题和下面一排键不动。
      bodyScrolls: true,
      body: NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) {
            _checkScrolls();
            return false;
          },
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Flexible(
              child: SingleChildScrollView(
                controller: _scroll,
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (_stopped.isNotEmpty) _stopBar(context),
                  if (_subjectShown) ...[
                    _label(context, MoSubText.whichAnime, top: 0),
                    _subjectBlock(context),
                    const SizedBox(height: MoSpace.s5),
                  ],
                  _label(context, MoSubText.groups, top: 0),
                  _groupList(context),
                  if (!none) ...[
                    ..._specs(context),
                    ..._path(context),
                    _picks(context),
                    if (_editing)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.only(top: MoSpace.s5),
                          child: MoPressable(
                            key: const ValueKey('mo-sub-more-toggle'),
                            onTap: () => setState(() => _more = !_more),
                            semanticLabel: MoSubText.more,
                            builder: (context, state) => Row(mainAxisSize: MainAxisSize.min, children: [
                              Text(MoSubText.more, style: MoText.bodySm.copyWith(color: state.hovered ? c.textPrimary : c.textSecondary)),
                              const SizedBox(width: MoSpace.s2),
                              Icon(_more ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: MoSize.icon.sm, color: c.textSecondary),
                            ]),
                          ),
                        ),
                      ),
                    if (_more) ..._moreFields(context),
                  ],
                ]),
              ),
            ),
            if (_scrolls) Divider(key: const ValueKey('mo-sub-scroll-divider'), height: 1, thickness: 1, color: c.borderSubtle),
          ]),
      ),
      actions: [
        if (_editing) ...[
          atLeft(
            MoSpace.s4,
            MoPressable(
              key: const ValueKey('mo-sub-unsubscribe'),
              onTap: () => unawaited(_unsubscribe()),
              semanticLabel: MoSubText.unsubscribe,
              builder: (context, state) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4, vertical: MoSpace.s3),
                child: Text(MoSubText.unsubscribe,
                    style: MoText.bodySm.copyWith(color: c.statusDanger, decoration: state.hovered ? TextDecoration.underline : null)),
              ),
            ),
          ),
          const Spacer(),
        ] else if (!none) ...[
          atLeft(
            MoSpace.s5,
            MoButton(
              key: const ValueKey('mo-sub-more-toggle'),
              label: MoSubText.more,
              kind: MoButtonKind.ghost,
              trailingIcon: _more ? Icons.expand_less_rounded : Icons.expand_more_rounded,
              onTap: () => setState(() => _more = !_more),
            ),
          ),
          const Spacer(),
        ],
        MoButton(label: MoSubText.cancel, kind: MoButtonKind.ghost, onTap: () => Navigator.of(context).pop()),
        if (none && widget.onGoSources != null)
          MoButton(
            key: const ValueKey('mo-sub-go-sources'),
            label: MoSubText.goSources,
            kind: MoButtonKind.primary,
            onTap: () {
              Navigator.of(context).pop();
              widget.onGoSources!();
            },
          )
        else
          MoButton(
            key: const ValueKey('mo-sub-save'),
            label: airedOn
                ? (_editing ? MoAiredText.save(_aired.count) : MoAiredText.subscribe(_aired.count))
                : (_editing ? MoSubText.save : MoSubText.ok),
            kind: MoButtonKind.primary,
            onTap: _saving || _on.isEmpty || _capValue == null || (_feedsShown && _feedIds.isEmpty) ? null : () => unawaited(_save()),
          ),
      ],
    );
  }
}
