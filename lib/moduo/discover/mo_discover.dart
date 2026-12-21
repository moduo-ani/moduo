import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_client.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/people/mo_people_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 找番的联网开关，默认开。和「联网识别」分开：只开找番不会让媒体库去识别，只开识别也不会
/// 在后台取目录。
class MoDiscoverSettings extends ChangeNotifier {
  MoDiscoverSettings();

  static const enabledKey = 'moduo_discover_network';

  /// 「默认开」已经生效过。
  static const defaultOnKey = 'moduo_discover_default_on';

  static MoDiscoverSettings? _instance;
  static MoDiscoverSettings get instance => _instance ??= MoDiscoverSettings();
  @visibleForTesting
  static set debugInstance(MoDiscoverSettings? v) => _instance = v;

  bool _loaded = false;
  bool? _value;

  bool get loaded => _loaded;

  /// 读到设置之前当关着，不发请求。
  bool get enabled => _loaded && (_value ?? true);

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    var value = p.getBool(enabledKey);
    if (!(p.getBool(defaultOnKey) ?? false)) {
      // 以前默认关：存着「关」的改成开，只改这一次；之后用户再关，就一直关着。
      if (value == false) await p.setBool(enabledKey, value = true);
      await p.setBool(defaultOnKey, true);
    }
    _value = value;
    _loaded = true;
    notifyListeners();
  }

  Future<void> setEnabled(bool value) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(enabledKey, value);
    await p.setBool(defaultOnKey, true);
    _value = value;
    _loaded = true;
    notifyListeners();
  }
}

/// 季度：冬 1–3 月、春 4–6、夏 7–9、秋 10–12（Bangumi 和国内资源站都这么分）。
class MoSeason {
  const MoSeason(this.year, this.index);

  /// 0 冬、1 春、2 夏、3 秋。
  final int year;
  final int index;

  static MoSeason of(DateTime t) => MoSeason(t.year, (t.month - 1) ~/ 3);

  List<int> get months => [index * 3 + 1, index * 3 + 2, index * 3 + 3];
  String get label => '$year 年${const ['冬', '春', '夏', '秋'][index]}';

  MoSeason get previous => index == 0 ? MoSeason(year - 1, 3) : MoSeason(year, index - 1);

  @override
  bool operator ==(Object other) => other is MoSeason && other.year == year && other.index == index;
  @override
  int get hashCode => Object.hash(year, index);
}

/// 一次目录查询的结果（界面直接画）。
class MoDiscoverResult {
  const MoDiscoverResult({this.items = const [], this.total = 0, this.error, this.fetchedAt});
  final List<MoBgmCatalogItem> items;
  final int total;

  /// 不为 null：没拿到新数据。[items] 不空时是过期的缓存，界面照常显示并出横幅。
  final Object? error;
  final DateTime? fetchedAt;

  bool get hasMore => items.length < total;

  /// 联网开关关着（不是网络问题）。
  bool get disabled => error is MoBangumiDisabled;

  /// 连不上（带「网络设置」）。
  bool get connectivity => error is MoBangumiUnavailable && (error as MoBangumiUnavailable).connectivity;
}

/// 动画的分类（`/v0/subjects` 的 cat）。
enum MoDiscoverCat {
  all(null, '全部'),
  tv(1, 'TV'),
  movie(3, '剧场版'),
  ova(2, 'OVA'),
  web(5, 'WEB');

  const MoDiscoverCat(this.code, this.label);
  final int? code;
  final String label;
}

/// 找番：每日放送、本季新番、分类浏览、搜索、番剧资料，以及「库里已有」「已订阅」标记。
///
/// - Bangumi 的请求都走识别用的同一个客户端（同一条串行队列和冷却），经过出口白名单；
/// - 找番的联网开关关着时不发请求，有缓存时照常显示缓存；
/// - 标记只查本地：媒体库 `files.subject_id`、订阅 `follows.subject_id`。
class MoDiscover extends ChangeNotifier {
  MoDiscover({
    Future<MoBangumiRepository> Function()? repository,
    Future<Map<int, int>> Function()? libraryCounts,
    MoSubscriptions? subs,
    MoDiscoverSettings? settings,
    DateTime Function()? clock,
    Future<Set<int>> Function()? mikanKnown,
  })  : _repositoryOf = repository,
        _libraryCountsOf = libraryCounts,
        _mikanKnownOf = mikanKnown,
        _subs = subs,
        _settings = settings,
        _clock = clock ?? DateTime.now;

  static MoDiscover? _instance;
  static MoDiscover get instance => _instance ??= MoDiscover();
  @visibleForTesting
  static set debugInstance(MoDiscover? v) => _instance = v;

  final Future<MoBangumiRepository> Function()? _repositoryOf;
  final Future<Map<int, int>> Function()? _libraryCountsOf;
  final Future<Set<int>> Function()? _mikanKnownOf;

  /// 「蜜柑计划收录」（只在搜索结果里标）：只用本机的数据，不为它发请求，拿不准的不标——
  /// 随应用带的 bangumi-data 对照表，加上这次运行里对上过的（[noteOnMikan]）。
  Set<int> _mikanKnown = const {};
  final Set<int> _mikanSeen = {};

  /// 对照表里有、但按它的 id 去蜜柑取过、确认取不到的番（本机记下）：不再标「蜜柑计划收录」。
  final Set<int> _mikanMissing = {};
  static const mikanMissingKey = 'moduo_mikan_missing';

  bool onMikan(int subjectId) =>
      _mikanSeen.contains(subjectId) || (_mikanKnown.contains(subjectId) && !_mikanMissing.contains(subjectId));

  /// 番剧页对上了蜜柑的番（手动指定、搜索核对出来的也算）。
  void noteOnMikan(int subjectId) {
    final wasMissing = _mikanMissing.remove(subjectId);
    if (wasMissing) unawaited(_saveMissing());
    if ((_mikanSeen.add(subjectId) && !_mikanKnown.contains(subjectId)) || wasMissing) notifyListeners();
  }

  /// 番剧页按对照表的 id 去蜜柑取，确认取不到（蜜柑的「找不到」，不是连不上）。
  void noteNotOnMikan(int subjectId) {
    if (_mikanSeen.contains(subjectId) || !_mikanMissing.add(subjectId)) return;
    unawaited(_saveMissing());
    notifyListeners();
  }

  Future<void> _saveMissing() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList(mikanMissingKey, [for (final i in _mikanMissing) '$i']);
    } catch (_) {}
  }
  final MoSubscriptions? _subs;
  final MoDiscoverSettings? _settings;
  final DateTime Function() _clock;

  MoDiscoverSettings get settings => _settings ?? MoDiscoverSettings.instance;
  MoSubscriptions get subs => _subs ?? MoSubscriptions.instance;
  DateTime get now => _clock();
  MoSeason get currentSeason => MoSeason.of(_clock());

  MoBangumiRepository? _lastRepo;

  Future<MoBangumiRepository> _repo() async {
    final f = _repositoryOf;
    final r = f != null ? await f() : await MoLibraryRecognition.instance.repositoryFor(await MoLibraryStore.instance());
    return _lastRepo = r;
  }

  /// 限流或出错以后还要等几分钟（「请求过于频繁，N 分钟后重试」）；至少 1。
  int retryMinutes() {
    final until = _lastRepo?.client.coolingUntil;
    if (until == null) return 1;
    final m = (until.difference(_clock()).inSeconds / 60).ceil();
    return m < 1 ? 1 : m;
  }

  Map<int, int> _library = const {};
  bool _libraryLoaded = false;

  /// 媒体库里这个条目有几集（0 表示没有）。
  int libraryEpisodes(int subjectId) => _library[subjectId] ?? 0;
  bool inLibrary(int subjectId) => (_library[subjectId] ?? 0) > 0;
  bool subscribed(int subjectId) => subs.subscriptions.any((s) => s.follow.subjectId == subjectId);

  /// 重新读媒体库的标记（进找番时、媒体库扫描完以后）。
  Future<void> loadMarks() async {
    try {
      final f = _libraryCountsOf;
      _library = f != null ? await f() : await (await MoLibraryStore.instance()).episodeCountsBySubject();
    } catch (e) {
      debugPrint('[MoDiscover] 读媒体库标记失败: ${e.runtimeType}');
    }
    if (!subs.loaded) {
      try {
        await subs.load();
      } catch (_) {}
    }
    try {
      final f = _mikanKnownOf;
      _mikanKnown = f != null ? await f() : (await MoBangumiData.load()).subjects;
      final p = await SharedPreferences.getInstance();
      _mikanMissing
        ..clear()
        ..addAll([for (final s in p.getStringList(mikanMissingKey) ?? const <String>[]) if (int.tryParse(s) case final i?) i]);
    } catch (e) {
      debugPrint('[MoDiscover] 读 bangumi-data 失败: ${e.runtimeType}');
    }
    _libraryLoaded = true;
    notifyListeners();
  }

  bool get marksLoaded => _libraryLoaded;

  Future<MoDiscoverResult> _wrap<T>(Future<MoBgmCatalogResult<T>> Function(MoBangumiRepository r) run,
      MoDiscoverResult Function(MoBgmCatalogResult<T> r) map) async {
    try {
      final r = await run(await _repo());
      return map(r);
    } on MoBangumiDisabled catch (e) {
      return MoDiscoverResult(error: e);
    } on MoBangumiUnavailable catch (e) {
      return MoDiscoverResult(error: e);
    } on MoBangumiHttpError catch (e) {
      return MoDiscoverResult(error: e);
    } catch (e) {
      debugPrint('[MoDiscover] 取目录失败: ${e.runtimeType}');
      return MoDiscoverResult(error: e);
    }
  }

  /// 本周每日放送（全部，按星期分开由界面做）。
  Future<MoDiscoverResult> calendar({bool refresh = false}) => _wrap<List<MoBgmCatalogItem>>(
        (r) => r.calendar(refresh: refresh),
        (r) => MoDiscoverResult(items: r.value, total: r.value.length, error: r.error, fetchedAt: r.fetchedAt),
      );

  /// 本季新番的类型：TV 和 WEB（页面写「TV / WEB」）。
  static const seasonCats = [MoDiscoverCat.tv, MoDiscoverCat.web];
  static const seasonCatsLabel = 'TV / WEB';

  /// 一季的番：季里三个月、[cats] 里每个类型各取一页（[page] 从 0 开始，每页 50），合在一起去重，
  /// 按 [sort] 排。
  Future<MoDiscoverResult> season(MoSeason s,
      {List<MoDiscoverCat> cats = seasonCats, String sort = 'rank', int page = 0, bool refresh = false}) async {
    final items = <MoBgmCatalogItem>[];
    var total = 0;
    Object? error;
    DateTime? at;
    // 摩多服务按季度取（`season`，和番剧页写的季度同一个分法：季度最后一个月 15 号以后开播的算下一季），每个类型一次；
    // 官方接口没有季度，季里三个月各取一次。
    var moduo = false;
    try {
      moduo = (await _repo()).client.isModuo;
    } catch (_) {}
    final code = '${s.year}-${(s.index * 3 + 1).toString().padLeft(2, '0')}';
    for (final m in moduo ? const <int?>[null] : s.months) {
      for (final cat in cats) {
        final r = await _wrap<MoBgmCatalogPage>(
          (repo) => moduo
              ? repo.browse(cat: cat.code, sort: sort, offset: page * 50, refresh: refresh, season: code)
              : repo.browse(year: s.year, month: m, cat: cat.code, sort: sort, offset: page * 50, refresh: refresh),
          (r) => MoDiscoverResult(items: r.value.items, total: r.value.total, error: r.error, fetchedAt: r.fetchedAt),
        );
        items.addAll(r.items);
        total += r.total;
        error ??= r.error;
        if (r.fetchedAt != null && (at == null || r.fetchedAt!.isBefore(at))) at = r.fetchedAt;
      }
    }
    final seen = <int>{};
    final unique = [for (final i in items) if (seen.add(i.id)) i];
    unique.sort(sort == 'date' ? _byDate : _byRank);
    return MoDiscoverResult(items: unique, total: total, error: error, fetchedAt: at);
  }

  static int _byRank(MoBgmCatalogItem a, MoBgmCatalogItem b) {
    final ra = a.rank, rb = b.rank;
    if (ra != null && rb != null) return ra.compareTo(rb);
    if (ra != null) return -1;
    if (rb != null) return 1;
    return b.ratingTotal.compareTo(a.ratingTotal);
  }

  static int _byDate(MoBgmCatalogItem a, MoBgmCatalogItem b) => (a.date ?? '9999').compareTo(b.date ?? '9999');

  /// 分类浏览：类型（可以多选；空或含「全部」就是全部）、
  /// 年份（null 全部）、季度（0–3，null 全年；年份是全部时不用）、排序、标签（最多 3 个）。每页 50。
  ///
  /// - 选了几个类型：每个类型照下面各取一次，合在一起去重再排（「本季新番」= 今年这个季度的 TV 和 WEB，
  ///   请求数和原来的本季新番一样）；
  /// - 有标签：`/v0/subjects` 不能按标签筛，改用搜索接口的 filter（tag、meta_tags、air_date），
  ///   只能按排名排；
  /// - 年份和季度都有：季里三个月各取一页合在一起；
  /// - 别的：一次请求。
  Future<MoDiscoverResult> browse({
    List<MoDiscoverCat> cats = const [MoDiscoverCat.all],
    int? year,
    int? quarter,
    String sort = 'rank',
    List<String> tags = const [],
    int page = 0,
    bool refresh = false,
    MoCredit? studio,
    String? sourceType,
  }) async {
    final picked = cats.isEmpty || cats.contains(MoDiscoverCat.all) ? const [MoDiscoverCat.all] : cats.toSet().toList();
    if (studio != null || sourceType != null) {
      return _browseBy(cats: picked, year: year, quarter: quarter, sort: sort, tags: tags, page: page, refresh: refresh, studio: studio, sourceType: sourceType);
    }
    if (picked.length == 1) {
      return _browseOne(cat: picked.single, year: year, quarter: quarter, sort: sort, tags: tags, page: page, refresh: refresh);
    }
    if (tags.isEmpty && year != null && quarter != null) {
      return season(MoSeason(year, quarter), cats: picked, sort: sort, page: page, refresh: refresh);
    }
    final items = <MoBgmCatalogItem>[];
    var total = 0;
    Object? error;
    DateTime? at;
    for (final cat in picked) {
      final r = await _browseOne(cat: cat, year: year, quarter: quarter, sort: sort, tags: tags, page: page, refresh: refresh);
      items.addAll(r.items);
      total += r.total;
      error ??= r.error;
      if (r.fetchedAt != null && (at == null || r.fetchedAt!.isBefore(at))) at = r.fetchedAt;
    }
    final seen = <int>{};
    final unique = [for (final i in items) if (seen.add(i.id)) i];
    unique.sort(tags.isEmpty && sort == 'date' ? _byDate : _byRank);
    return MoDiscoverResult(items: unique, total: total, error: error, fetchedAt: at);
  }

  Future<MoDiscoverResult> _browseOne({
    required MoDiscoverCat cat,
    int? year,
    int? quarter,
    String sort = 'rank',
    List<String> tags = const [],
    int page = 0,
    bool refresh = false,
  }) async {
    if (tags.isNotEmpty) {
      String? from;
      String? before;
      if (year != null) {
        final startMonth = quarter == null ? 1 : quarter * 3 + 1;
        from = '$year-${startMonth.toString().padLeft(2, '0')}-01';
        final endYear = quarter == null || quarter == 3 ? year + 1 : year;
        final endMonth = quarter == null || quarter == 3 ? 1 : startMonth + 3;
        before = '$endYear-${endMonth.toString().padLeft(2, '0')}-01';
      }
      return _wrap<MoBgmCatalogPage>(
        (r) => r.find('',
            sort: 'rank',
            offset: page * 50,
            limit: 50,
            tags: tags,
            metaTags: cat.code == null ? const [] : [cat.label],
            airFrom: from,
            airBefore: before,
            refresh: refresh),
        (r) => MoDiscoverResult(items: r.value.items, total: r.value.total, error: r.error, fetchedAt: r.fetchedAt),
      );
    }
    if (year != null && quarter != null) {
      return season(MoSeason(year, quarter), cats: [cat], sort: sort, page: page, refresh: refresh);
    }
    return _wrap<MoBgmCatalogPage>(
      (r) => r.browse(year: year, cat: cat.code, sort: sort, offset: page * 50, refresh: refresh),
      (r) => MoDiscoverResult(items: r.value.items, total: r.value.total, error: r.error, fetchedAt: r.fetchedAt),
    );
  }

  /// 按制作公司、原作类型浏览。
  ///
  /// - 摩多服务：一次 `/v1/browse` 带上 `studio`（人物 id，只有名字时是名字）、`source_type`、季度（`season`，和条目的季度
  ///   同一个分法）或年份；有标签时不能同时用（只按标签那一条路）。选了几个类型时每个类型一次，合在一起去重；
  /// - 官方来源：制作公司用这个人物参与的动画（`/v0/persons/{id}/subjects`，只有名字的公司给不了，返回空）；作品类型、
  ///   年份、季度用本机已有的资料筛，没有日期的在选了年份时不列；不分页。原作类型用搜索接口的官方标签（轻小说改用用户
  ///   标签，「其他」给不了），和标签、年份、季度一起，只能按排名。
  Future<MoDiscoverResult> _browseBy({
    required List<MoDiscoverCat> cats,
    int? year,
    int? quarter,
    String sort = 'rank',
    List<String> tags = const [],
    int page = 0,
    bool refresh = false,
    MoCredit? studio,
    String? sourceType,
  }) async {
    final MoBangumiRepository repo;
    try {
      repo = await _repo();
    } catch (e) {
      return MoDiscoverResult(error: e);
    }
    if (repo.client.isModuo) {
      final season = year != null && quarter != null ? '$year-${(quarter * 3 + 1).toString().padLeft(2, '0')}' : null;
      final items = <MoBgmCatalogItem>[];
      var total = 0;
      Object? error;
      DateTime? at;
      for (final cat in cats) {
        final r = await _wrap<MoBgmCatalogPage>(
          (r) => r.browse(
              year: season == null ? year : null,
              cat: cat.code,
              sort: tags.isEmpty ? sort : 'rank',
              offset: page * 50,
              refresh: refresh,
              season: season,
              studio: studio == null ? null : (studio.id != null ? '${studio.id}' : studio.name),
              sourceType: sourceType,
              tags: tags.take(3).toList()),
          (r) => MoDiscoverResult(items: r.value.items, total: r.value.total, error: r.error, fetchedAt: r.fetchedAt),
        );
        items.addAll(r.items);
        total += r.total;
        error ??= r.error;
        if (r.fetchedAt != null && (at == null || r.fetchedAt!.isBefore(at))) at = r.fetchedAt;
      }
      final seen = <int>{};
      final unique = [for (final i in items) if (seen.add(i.id)) i];
      if (cats.length > 1) unique.sort(sort == 'date' ? _byDate : _byRank);
      return MoDiscoverResult(items: unique, total: total, error: error, fetchedAt: at);
    }
    if (studio != null) {
      if (page > 0) return const MoDiscoverResult();
      final id = studio.id;
      if (id == null) return const MoDiscoverResult(items: [], total: 0);
      final p = await repo.person(id);
      if (p == null) return MoDiscoverResult(error: MoBangumiUnavailable('人物资料没取到', connectivity: repo.client.coolingUntil != null));
      bool inCats(MoSubjectRef s) =>
          cats.contains(MoDiscoverCat.all) || cats.any((c) => c.label == s.platform || (c == MoDiscoverCat.movie && s.platform == '剧场版'));
      bool inTime(MoSubjectRef s) {
        if (year == null) return true;
        if (quarter == null) return s.year == year;
        return moSeasonOf(s.date) == '$year-${(quarter * 3 + 1).toString().padLeft(2, '0')}';
      }

      final items = [
        for (final w in p.works)
          if (inCats(w.subject) && inTime(w.subject) && !w.subject.nsfw)
            MoBgmCatalogItem(
              id: w.subject.id,
              name: w.subject.name,
              nameCn: w.subject.nameCn,
              imageUrl: w.subject.imageUrl,
              date: w.subject.date,
              platform: w.subject.platform,
              eps: w.subject.eps ?? 0,
            ),
      ];
      if (sort == 'date') items.sort(_byDate);
      return MoDiscoverResult(items: items, total: items.length, fetchedAt: _clock());
    }
    final meta = moSourceMetaTags[sourceType];
    final light = sourceType == 'light_novel';
    if (meta == null && !light) return const MoDiscoverResult(items: [], total: 0);
    final allTags = [...tags.take(light ? 2 : 3), if (light) '轻小说改'];
    String? from, before;
    if (year != null) {
      final startMonth = quarter == null ? 1 : quarter * 3 + 1;
      from = '$year-${startMonth.toString().padLeft(2, '0')}-01';
      final endYear = quarter == null || quarter == 3 ? year + 1 : year;
      final endMonth = quarter == null || quarter == 3 ? 1 : startMonth + 3;
      before = '$endYear-${endMonth.toString().padLeft(2, '0')}-01';
    }
    final items = <MoBgmCatalogItem>[];
    var total = 0;
    Object? error;
    DateTime? at;
    for (final cat in cats) {
      final r = await _wrap<MoBgmCatalogPage>(
        (r) => r.find('',
            sort: 'rank',
            offset: page * 50,
            limit: 50,
            tags: allTags,
            metaTags: [if (meta != null) meta, if (cat.code != null) cat.label],
            airFrom: from,
            airBefore: before,
            refresh: refresh),
        (r) => MoDiscoverResult(items: r.value.items, total: r.value.total, error: r.error, fetchedAt: r.fetchedAt),
      );
      items.addAll(r.items);
      total += r.total;
      error ??= r.error;
      if (r.fetchedAt != null && (at == null || r.fetchedAt!.isBefore(at))) at = r.fetchedAt;
    }
    final seen = <int>{};
    final unique = [for (final i in items) if (seen.add(i.id)) i];
    if (cats.length > 1) unique.sort(_byRank);
    return MoDiscoverResult(items: unique, total: total, error: error, fetchedAt: at);
  }

  // ------------------------------------------------------------------ 角色、人物、常见制作公司

  /// 番剧页「角色」页签；取不到、开关关着时 null（不出页签）。
  Future<List<MoCharacterEntry>?> characters(int subjectId) async {
    try {
      return await (await _repo()).characters(subjectId);
    } catch (e) {
      debugPrint('[MoDiscover] 角色没取到: ${e.runtimeType}');
      return null;
    }
  }

  /// 官方来源番剧页的导演、制作公司（带人物 id）；摩多服务、取不到时 null。
  Future<List<({int id, String name, int? type, String relation})>?> subjectPersons(int subjectId) async {
    try {
      return await (await _repo()).subjectPersons(subjectId);
    } catch (e) {
      debugPrint('[MoDiscover] 制作人员没取到: ${e.runtimeType}');
      return null;
    }
  }

  Future<MoPersonDetail?> person(int id) async {
    try {
      return await (await _repo()).person(id);
    } catch (e) {
      debugPrint('[MoDiscover] 人物没取到: ${e.runtimeType}');
      return null;
    }
  }

  Future<MoCharacterDetail?> character(int id) async {
    try {
      return await (await _repo()).character(id);
    } catch (e) {
      debugPrint('[MoDiscover] 角色没取到: ${e.runtimeType}');
      return null;
    }
  }

  /// 首页「分类浏览」和分类浏览页「制作公司」的常见那一组：摩多服务的 `/v1/studios`（每次导入时按近五年作品数挑十家，
  /// 不写死在应用里），取到就存在本机；取不到、来源是 Bangumi 官方时用本机存的上一份；一次都没取到过时是空的（首页不出
  /// 这一行）。
  List<MoCredit> get commonStudios => _studios ?? const [];
  List<MoCredit>? _studios;
  static const studiosKey = 'moduo_common_studios';
  bool _studiosLoaded = false;

  /// 读本机存的那一份；[fetch] 而且找番联网开着、来源是摩多服务时再去取一次（1 天缓存）。首页只读本机的（进首页只为
  /// 每日放送发请求），分类浏览页才去取。
  ///
  /// 可以在 build 里调：本机的只读一次，有变化时才通知（通知总在第一个 await 之后）。
  Future<void> loadStudios({bool fetch = true}) async {
    if (!_studiosLoaded) {
      _studiosLoaded = true;
      try {
        final p = await SharedPreferences.getInstance();
        final s = p.getString(studiosKey);
        if (s != null) {
          final list = [for (final i in (jsonDecode(s) as List)) if (MoCredit.fromJson(i) case final c?) c];
          if (list.isNotEmpty && _studios == null) {
            _studios = list;
            notifyListeners();
          }
        }
      } catch (_) {}
    }
    if (!fetch || !settings.enabled || _studiosFetching) return;
    _studiosFetching = true;
    try {
      final got = await (await _repo()).studios();
      if (got != null && got.isNotEmpty && !listEquals(got, _studios)) {
        _studios = got;
        notifyListeners();
        final p = await SharedPreferences.getInstance();
        await p.setString(studiosKey, jsonEncode([for (final c in got) c.toJson()]));
      }
    } catch (e) {
      debugPrint('[MoDiscover] 常见制作公司没取到: ${e.runtimeType}');
    } finally {
      _studiosFetching = false;
    }
  }

  bool _studiosFetching = false;

  /// 搜索（每页 20）。
  Future<MoDiscoverResult> find(String keyword, {int page = 0, String sort = 'match', bool refresh = false}) =>
      _wrap<MoBgmCatalogPage>(
        (r) => r.find(keyword, sort: sort, offset: page * 20, refresh: refresh),
        (r) => MoDiscoverResult(items: r.value.items, total: r.value.total, error: r.error, fetchedAt: r.fetchedAt),
      );

  /// 番剧页的资料：条目详情（含简介、标签和评分）。先用缓存，没有时请求。
  Future<({MoBgmCatalogItem? item, Object? error})> subject(int id) async {
    try {
      final repo = await _repo();
      final r = await repo.catalogSubject(id);
      return (item: r.value, error: r.error);
    } on MoBangumiDisabled catch (e) {
      return (item: null, error: e);
    } on MoBangumiUnavailable catch (e) {
      return (item: null, error: e);
    } catch (e) {
      return (item: null, error: e);
    }
  }

  /// 番剧页右栏的「关联」：排好的一串，每项带显示分组。摩多服务来源读本机存着的条目（不发请求），官方来源多一个
  /// 请求（30 天缓存，开关和番剧页的条目详情一样）。取不到、开关关着、很旧的服务端都是 null，界面不出这张卡片。
  Future<List<MoRelatedItem>?> related(int id, {bool includeNsfw = false}) async {
    try {
      return await (await _repo()).related(id, includeNsfw: includeNsfw);
    } catch (e) {
      debugPrint('[MoDiscover] 关联没取到: ${e.runtimeType}');
      return null;
    }
  }
}
