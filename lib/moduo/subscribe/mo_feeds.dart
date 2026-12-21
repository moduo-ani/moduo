import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/media/mo_chinese_variants.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/media/mo_work_info.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_client.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_parser.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:uuid/uuid.dart';

/// 预览里的一条：订阅源条目加解析结果。
class MoFeedEntry {
  const MoFeedEntry({required this.item, required this.release});
  final MoFeedItem item;

  /// 标题的解析结果（[moReleaseOfTitle]：按发布标题解析，`/` 不当路径）。
  final MoReleaseName release;

  /// 给人看的作品名：标题里 `/` 分开的第一个（`某番 / Romaji` 是「某番」）。
  String? get workTitle {
    final t = release.title?.trim();
    if (t == null || t.isEmpty) return null;
    return t.split(RegExp(r'\s*[/／]\s*')).firstWhere((p) => p.trim().isNotEmpty, orElse: () => t).trim();
  }

  /// 比对作品名用的几种写法（[moNormalizeWork] 过的）：整串作品名、`/` 分开的每一段，再加上以前按文件名
  /// 解析出来的那个（`/` 前面的被当成文件夹丢掉，只剩最后一段）。老订阅的别名是按旧结果存的，两种都认，才不会失配。
  Set<String> get titleKeys {
    final out = <String>{};
    final t = release.title?.trim();
    if (t != null && t.isNotEmpty) {
      out.add(moNormalizeWork(t));
      for (final p in t.split(RegExp(r'\s*[/／]\s*'))) {
        if (p.trim().isNotEmpty) out.add(moNormalizeWork(p));
      }
    }
    final legacy = MoWorkInfo.of(item.title, const []).release.title?.trim();
    if (legacy != null && legacy.isNotEmpty) out.add(moNormalizeWork(legacy));
    return out;
  }

  /// 是不是合集：标题里标了（「合集」「Batch」），或者写的是一段集号。
  bool get isBatch => release.batchMarked || (release.episodeEnd != null && release.episodeEnd != release.episode);

  /// 第几集；合集没有。标了「合集」又认不出集号时，作品名末尾的两位数会被认成集号（`Show 88 [01-12 合集]`）。
  double? get episode => isBatch ? null : release.episode;
  String? get group => release.groups.isEmpty ? null : release.groups.first;
  String? get resolution => release.resolution;
}

/// 发布标题的解析：按文件夹名的办法解析（`某番 / Romaji - 07` 里的 `/` 不当路径；以前按文件名
/// 解析，`/` 前面的字幕组和中文名会被切掉），末尾带视频扩展名的先去掉。
MoReleaseName moReleaseOfTitle(String title) {
  var t = title.trim();
  final m = RegExp(r'\.(mkv|mp4|avi|ts|m2ts|webm|flv)$', caseSensitive: false).firstMatch(t);
  if (m != null) t = t.substring(0, m.start);
  return MoReleaseName.parseFolderName(t);
}

/// 预览里的一组：同一部作品（按解析出的作品名归并）。[title] 为 null 的是认不出作品名的。
class MoFeedGroup {
  const MoFeedGroup({required this.title, required this.entries});
  final String? title;
  final List<MoFeedEntry> entries;

  DateTime? get latest {
    DateTime? t;
    for (final e in entries) {
      final p = e.item.published;
      if (p != null && (t == null || p.isAfter(t))) t = p;
    }
    return t;
  }
}

/// 按作品分组（预览用）。组按最近发布排在前面，组内按集号从大到小；认不出作品名的
/// 那一组放最后。
List<MoFeedGroup> moGroupFeedItems(List<MoFeedItem> items) {
  final byKey = <String, List<MoFeedEntry>>{};
  final titles = <String, String>{};
  final unknown = <MoFeedEntry>[];
  for (final it in items) {
    if (it.title.isEmpty) continue;
    final release = moReleaseOfTitle(it.title);
    final entry = MoFeedEntry(item: it, release: release);
    // 按标题里的第一个作品名归组（`某番 / Romaji` 归到「某番」；简繁写法归一起）。
    final title = entry.workTitle;
    if (title == null || title.isEmpty) {
      unknown.add(entry);
      continue;
    }
    final key = moToSimplifiedChinese(title).toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    titles.putIfAbsent(key, () => title);
    (byKey[key] ??= []).add(entry);
  }
  int byEpisode(MoFeedEntry a, MoFeedEntry b) {
    final ea = a.episode, eb = b.episode;
    if (ea != null && eb != null && ea != eb) return eb.compareTo(ea);
    if (ea != null && eb == null) return -1;
    if (ea == null && eb != null) return 1;
    final pa = a.item.published, pb = b.item.published;
    if (pa != null && pb != null) return pb.compareTo(pa);
    return 0;
  }

  final groups = [
    for (final e in byKey.entries) MoFeedGroup(title: titles[e.key], entries: e.value..sort(byEpisode)),
  ];
  groups.sort((a, b) {
    final la = a.latest, lb = b.latest;
    if (la != null && lb != null) return lb.compareTo(la);
    if (la != null) return -1;
    if (lb != null) return 1;
    return (a.title ?? '').compareTo(b.title ?? '');
  });
  if (unknown.isNotEmpty) groups.add(MoFeedGroup(title: null, entries: unknown..sort(byEpisode)));
  return groups;
}

/// 站点订阅源（从找番建的）的拉取闸门：走那个站点自己的频率和冷却（蜜柑是 `MoMikanFeedGate`）。
abstract class MoFeedSiteGate {
  /// 这个订阅源归不归它管。
  bool handles(MoFeed feed);

  /// 实际去拉的地址（比如换成设置里的域名）。
  Future<Uri> resolve(MoFeed feed, Uri stored);

  /// 站点在冷却：到这个时间之前不拉；不冷却时 null。
  DateTime? blockedUntil(MoFeed feed);

  /// 排队、隔开、按结果记冷却，再拉。
  Future<T> run<T>(MoFeed feed, Future<T> Function() fetch);
}

/// 一个订阅源在界面上的样子：数据库里那一行，加上这次运行里拉到的条目（只在内存）。
class MoFeedView {
  const MoFeedView({required this.feed, this.items, this.fetching = false});
  final MoFeed feed;

  /// 这次运行里最近一次成功拉到的条目；还没拉过时 null。拉取出错时留着上次的。
  final List<MoFeedItem>? items;
  final bool fetching;

  List<MoFeedGroup> get groups => items == null ? const [] : moGroupFeedItems(items!);
}

/// 订阅源：添加、列出、删除、手动刷新、预览。**只在用户点「添加」「刷新」时
/// 联网**，没有定时拉取；地址整串在凭据存储里，数据库和日志里只有 id 和主机名。
class MoFeeds extends ChangeNotifier {
  MoFeeds({
    MoSecretStore? secrets,
    Future<MoFeedStore> Function()? store,
    MoFeedClient? client,
    this.parser = const MoFeedParser(),
    DateTime Function()? clock,
    MoFeedSiteGate? siteGate,
  })  : _secrets = secrets,
        siteGates = [if (siteGate != null) siteGate],
        _store = store ?? MoFeedStore.instance,
        client = client ?? MoFeedClient(),
        _clock = clock ?? DateTime.now;

  static MoFeeds? _instance;
  static MoFeeds get instance => _instance ??= MoFeeds();
  @visibleForTesting
  static set debugInstance(MoFeeds? v) => _instance = v;

  final MoSecretStore? _secrets;
  final Future<MoFeedStore> Function() _store;
  final MoFeedClient client;
  final MoFeedParser parser;
  final DateTime Function() _clock;

  /// 站点订阅源的闸门（外框启动时接上蜜柑、动漫花园、ACG.RIP 的，各管各的）；粘贴的订阅源不经过它们。
  final List<MoFeedSiteGate> siteGates;

  /// 只接一个闸门的老写法（测试）：换掉全部闸门。
  MoFeedSiteGate? get siteGate => siteGates.firstOrNull;
  set siteGate(MoFeedSiteGate? g) => siteGates
    ..clear()
    ..addAll([if (g != null) g]);

  /// 接上一个闸门（同一类的已经有了就不再加）。
  void addSiteGate(MoFeedSiteGate g) {
    if (!siteGates.any((x) => x.runtimeType == g.runtimeType && x.toString() == g.toString())) siteGates.add(g);
  }

  MoFeedSiteGate? _gateFor(MoFeed feed) {
    for (final g in siteGates) {
      if (g.handles(feed)) return g;
    }
    return null;
  }

  DateTime? _blocked(MoFeed feed, DateTime now) {
    final until = _gateFor(feed)?.blockedUntil(feed);
    return until != null && now.isBefore(until) ? until : null;
  }

  MoSecretStore get secrets => _secrets ?? MoSecretStore.instance;

  static String secretKeyOf(String id) => 'subscription.feed.$id';

  /// 订阅源的协议、主机和端口（设置 → 网络「测试连接」只连主机用）；不带路径和查询，
  /// 地址里的密钥不会出来。读不到时 null。
  Future<Uri?> originOf(String id) async {
    final feed = _feeds.where((f) => f.id == id).firstOrNull;
    if (feed == null) return null;
    final url = await secrets.read(feed.secretKey);
    final uri = url == null ? null : MoFeedClient.parseUrl(url);
    if (uri == null) return null;
    return Uri(scheme: uri.scheme, host: uri.host, port: uri.hasPort ? uri.port : null);
  }

  final Map<String, List<MoFeedItem>> _items = {};
  final Set<String> _fetching = {};
  List<MoFeed> _feeds = const [];
  bool _loaded = false;

  bool get loaded => _loaded;
  List<MoFeedView> get feeds => [
        for (final f in _feeds) MoFeedView(feed: f, items: _items[f.id], fetching: _fetching.contains(f.id)),
      ];

  MoFeedView? view(String id) {
    for (final v in feeds) {
      if (v.feed.id == id) return v;
    }
    return null;
  }

  /// 删掉的订阅源（订阅详情写「动漫花园 · 订阅源已删除，不再更新」时要知道它原来是哪个站的）。
  final Map<String, MoFeed> _removed = {};

  /// 一个订阅源，删掉的也算；没有时 null。
  MoFeed? anyFeed(String id) => view(id)?.feed ?? _removed[id];

  /// 这个订阅源删掉了。
  bool isRemoved(String id) => view(id) == null && _removed.containsKey(id);

  Future<void> load() async {
    final store = await _store();
    _removed
      ..clear()
      ..addEntries([for (final f in await store.feeds(includeDeleted: true)) if (f.deleted) MapEntry(f.id, f)]);
    _feeds = await store.feeds();
    _loaded = true;
    notifyListeners();
  }

  /// 添加：先拉一次、确认是 RSS / Atom，成功了才保存（和下载器的「测试通过才保存」一样）。
  /// 地址已经有了时抛 [MoFeedDuplicate]；拉不到抛 [MoFeedException]；不是订阅源抛
  /// [MoFeedException]（[MoFeedErrorKind.notFeed]）。
  /// [cancelled] 在拉完以后问一次：用户在拉取中点了「取消」就不保存，抛 [MoFeedCancelled]。
  Future<MoFeed> add(String url, {bool Function()? cancelled}) async {
    final uri = MoFeedClient.parseUrl(url);
    if (uri == null) throw const MoFeedException(MoFeedErrorKind.badUrl);
    final text = uri.toString();
    if (!_loaded) await load();
    for (final f in _feeds) {
      if (await secrets.read(f.secretKey) == text) throw MoFeedDuplicate(f);
    }
    final fetch = await client.fetch(uri);
    if (cancelled?.call() == true) throw const MoFeedCancelled();
    final parsed = await _parse(fetch.body);
    if (cancelled?.call() == true) throw const MoFeedCancelled();
    final now = _clock();
    final id = const Uuid().v4();
    final feed = MoFeed(
      id: id,
      host: uri.host,
      secretKey: secretKeyOf(id),
      label: parsed.title ?? '',
      etag: fetch.etag,
      lastModified: fetch.lastModified,
      lastFetch: now,
      lastOk: now,
      itemCount: parsed.items.length,
      createdAt: now,
      updatedAt: now,
    );
    await secrets.write(feed.secretKey, text);
    await (await _store()).put(feed);
    _items[id] = parsed.items;
    _feeds = [..._feeds, feed];
    notifyListeners();
    return feed;
  }

  /// 站点订阅源：从找番的番剧页建。同一个 [siteKey] 已经有了就直接用那个（不重复建）；
  /// 没有就先拉一次（经过 [siteGate]）再保存。第一次拉不到也照样保存（失败写在订阅源那一行，不挡订阅），
  /// 以后照常重试。[origin] 是 `site:<站点>`，[siteName] 是给人看的名字（字幕组）。地址照旧只放在
  /// 凭据存储里。
  Future<MoFeed> addSite(String url, {required String origin, required String siteKey, required String siteName}) async {
    final uri = MoFeedClient.parseUrl(url);
    if (uri == null) throw const MoFeedException(MoFeedErrorKind.badUrl);
    if (!_loaded) await load();
    final existing = _feeds.where((f) => f.siteKey == siteKey).firstOrNull;
    if (existing != null) return existing;
    final now = _clock();
    final id = const Uuid().v4();
    final draft = MoFeed(
      id: id,
      host: uri.host,
      secretKey: secretKeyOf(id),
      origin: origin,
      siteKey: siteKey,
      siteName: siteName,
      createdAt: now,
      updatedAt: now,
    );
    final gate = _gateFor(draft);
    final target = gate == null ? uri : await gate.resolve(draft, uri);
    MoFeed feed;
    List<MoFeedItem>? items;
    try {
      final fetch = gate == null ? await client.fetch(target) : await gate.run(draft, () => client.fetch(target));
      final parsed = await _parse(fetch.body);
      items = parsed.items;
      feed = MoFeed(
        id: id,
        host: target.host,
        secretKey: draft.secretKey,
        label: parsed.title ?? '',
        origin: origin,
        siteKey: siteKey,
        siteName: siteName,
        etag: fetch.etag,
        lastModified: fetch.lastModified,
        lastFetch: now,
        lastOk: now,
        itemCount: parsed.items.length,
        createdAt: now,
        updatedAt: now,
      );
    } on MoFeedException catch (e) {
      debugPrint('[MoFeeds] 站点订阅源第一次拉取失败：${e.kind.name}${e.status == null ? '' : ' ${e.status}'}');
      feed = MoFeed(
        id: id,
        host: target.host,
        secretKey: draft.secretKey,
        origin: origin,
        siteKey: siteKey,
        siteName: siteName,
        lastFetch: now,
        lastError: moFeedErrorCode(e),
        failures: 1,
        createdAt: now,
        updatedAt: now,
      );
    }
    await secrets.write(feed.secretKey, uri.toString());
    await (await _store()).put(feed);
    if (items != null) _items[id] = items;
    _feeds = [..._feeds, feed];
    notifyListeners();
    return feed;
  }

  /// 站点订阅源（[siteKey] 对得上的那个）；没有时 null。
  MoFeed? bySiteKey(String siteKey) => _feeds.where((f) => f.siteKey == siteKey).firstOrNull;

  /// 手动刷新的最短间隔（上次拉成功之后）。各站的 RSS 都有缓存，拉得太勤拿到的也是旧数据，
  /// 有的站会限流，先用 5 分钟。
  /// 失败之后的「重试」不受这个间隔限制；对方回了 429 时也按这个间隔等。
  static const manualMinInterval = Duration(minutes: 5);

  /// 什么时候可以再手动刷新；现在就可以时 null。
  DateTime? refreshAvailableAt(MoFeed feed, {DateTime? now}) {
    final t = now ?? _clock();
    final blocked = _blocked(feed, t);
    final last = feed.lastFetch;
    if (last == null) return blocked;
    final limited = feed.lastError == null || feed.lastError == 'http:429';
    if (!limited) return blocked;
    final at = last.add(manualMinInterval);
    final own = t.isBefore(at) ? at : null;
    if (own == null) return blocked;
    return blocked != null && blocked.isAfter(own) ? blocked : own;
  }

  /// 手动刷新。出错时留着上次拉到的条目，记下失败原因和次数（自动下载的退避用）。没到最短间隔时
  /// 什么都不做（这次运行里还没有条目时不受限制，不然重开以后要等）。已经在拉的等那一次。
  Future<void> refresh(String id) => _refreshing[id] ??= _refresh(id).whenComplete(() {
        _refreshing.remove(id);
      });

  final Map<String, Future<void>> _refreshing = {};

  Future<void> _refresh(String id) async {
    final feed = _feeds.where((f) => f.id == id).firstOrNull;
    if (feed == null) return;
    if (_items.containsKey(id) && refreshAvailableAt(feed) != null) return;
    // 站点在冷却：这次不拉，也不算失败。
    if (_blocked(feed, _clock()) != null) return;
    final gate = _gateFor(feed);
    final url = await secrets.read(feed.secretKey);
    final stored = url == null ? null : MoFeedClient.parseUrl(url);
    final uri = stored == null || gate == null ? stored : await gate.resolve(feed, stored);
    _fetching.add(id);
    notifyListeners();
    final now = _clock();
    MoFeed next;
    try {
      if (uri == null) throw const MoFeedException(MoFeedErrorKind.badUrl);
      // 这次运行里还没有条目时不带条件请求，不然 304 了什么都看不到。
      final have = _items.containsKey(id);
      Future<MoFeedFetch> go() => client.fetch(uri, etag: have ? feed.etag : null, lastModified: have ? feed.lastModified : null);
      final fetch = gate == null ? await go() : await gate.run(feed, go);
      var count = feed.itemCount;
      var label = feed.label;
      if (!fetch.notModified) {
        final parsed = await _parse(fetch.body);
        _items[id] = parsed.items;
        count = parsed.items.length;
        if ((parsed.title ?? '').isNotEmpty) label = parsed.title!;
      }
      next = feed.copyWith(
        label: label,
        etag: fetch.etag,
        lastModified: fetch.lastModified,
        lastFetch: now,
        lastOk: now,
        clearError: true,
        failures: 0,
        itemCount: count,
        updatedAt: now,
      );
    } on MoFeedException catch (e) {
      debugPrint('[MoFeeds] 刷新订阅源 $id 失败：${e.kind.name}${e.status == null ? '' : ' ${e.status}'}');
      next = feed.copyWith(
        lastFetch: now,
        lastError: moFeedErrorCode(e),
        failures: feed.failures + 1,
        updatedAt: now,
      );
    } finally {
      _fetching.remove(id);
    }
    try {
      await (await _store()).put(next);
    } catch (e) {
      // 写订阅库失败（比如外部进程占着库超过 busy_timeout）：记日志；界面照样收起「拉取中」，下次刷新照常
      debugPrint('[MoFeeds] 订阅源 $id 的刷新结果没记成：${e.runtimeType}');
    }
    _feeds = [for (final f in _feeds) f.id == id ? next : f];
    notifyListeners();
  }

  /// 删除：数据库里打删除标记（同步用），凭据存储里的地址删掉，内存里的条目丢掉。
  Future<void> remove(String id) async {
    final feed = _feeds.where((f) => f.id == id).firstOrNull;
    if (feed == null) return;
    await secrets.delete(feed.secretKey);
    final gone = feed.copyWith(deleted: true, updatedAt: _clock());
    await (await _store()).put(gone);
    _removed[id] = gone;
    _items.remove(id);
    _feeds = [for (final f in _feeds) if (f.id != id) f];
    notifyListeners();
  }

  /// 自动下载的定时拉取能不能拉这个订阅源（间隔和退避）。手动刷新不用。
  bool canAutoFetch(MoFeed feed, {DateTime? now}) {
    final t = now ?? _clock();
    if (_blocked(feed, t) != null) return false;
    final last = feed.lastFetch;
    if (last == null) return true;
    final wait = feed.failures > 0 ? MoFeedClient.backoff(feed.failures) : Duration(minutes: feed.intervalMinutes);
    return !t.isBefore(last.add(wait));
  }

  /// 在后台 isolate 里解析（有的站一次给 500 条、两兆多）。
  Future<MoParsedFeed> _parse(String body) async {
    final p = parser;
    final parsed = await Isolate.run(() {
      try {
        return p.parse(body);
      } on MoFeedFormatException {
        return null;
      }
    });
    if (parsed == null) throw const MoFeedException(MoFeedErrorKind.notFeed);
    return parsed;
  }
}

/// 用户在拉取中取消了添加。
class MoFeedCancelled implements Exception {
  const MoFeedCancelled();
}

/// 这个地址已经添加过了。
class MoFeedDuplicate implements Exception {
  const MoFeedDuplicate(this.feed);
  final MoFeed feed;
}

/// 存进数据库的失败原因（不含地址）。
String moFeedErrorCode(MoFeedException e) => e.status == null ? e.kind.name : '${e.kind.name}:${e.status}';
