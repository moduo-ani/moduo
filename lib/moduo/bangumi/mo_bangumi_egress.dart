import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/net/mo_net.dart';

/// 发给 Bangumi 的全部请求都在这里拼。纯 Dart。
///
/// 只有下面这几种请求，能带出去的只有：搜索词（作品名一类的文字）、年份和月份、分类和排序、
/// 条目 id、Bangumi 自己给的图片地址（加上找番的三种：每日放送、按年月浏览、搜索）。搜索词先过 [MoBangumiEgress.rejectReason]：像路径、
/// 像文件名的一律拒绝，所以本机路径、文件名、文件夹全路径不可能被发出去。
sealed class MoBgmCall {
  const MoBgmCall();
}

/// `POST /v0/search/subjects`，只搜动画（type 2）。
class MoBgmSearchCall extends MoBgmCall {
  const MoBgmSearchCall(this.keyword, {this.limit = 10, this.yearFrom, this.yearTo});
  final String keyword;
  final int limit;
  final int? yearFrom;
  final int? yearTo;
}

/// `GET /v0/subjects/{id}`。
class MoBgmSubjectCall extends MoBgmCall {
  const MoBgmSubjectCall(this.subjectId);
  final int subjectId;
}

/// `GET /v0/episodes?subject_id=&limit=&offset=`。
class MoBgmEpisodesCall extends MoBgmCall {
  const MoBgmEpisodesCall(this.subjectId, {this.offset = 0, this.limit = 200});
  final int subjectId;
  final int offset;
  final int limit;
}

/// `GET /v0/subjects/{id}/subjects`。
///
/// [page]：番剧页「关联」要的（只在来源不是摩多服务、打开番剧页时发），联网开关和番剧页的
/// 条目详情一样（识别或找番任一开着）；不带时是识别沿续集找集数用的，只看识别的开关。请求本身一样。
class MoBgmRelationsCall extends MoBgmCall {
  const MoBgmRelationsCall(this.subjectId, {this.page = false});
  final int subjectId;
  final bool page;
}

/// 找番：`GET /calendar`，本周每日放送。不带任何参数。
class MoBgmCalendarCall extends MoBgmCall {
  const MoBgmCalendarCall();
}

/// 找番：`GET /v0/subjects?type=2&cat=&year=&month=&sort=&limit=&offset=`，按年月浏览动画。
/// 带出去的只有这些浏览条件。
class MoBgmBrowseCall extends MoBgmCall {
  const MoBgmBrowseCall(
      {this.year,
      this.month,
      this.cat,
      this.sort = 'rank',
      this.limit = 50,
      this.offset = 0,
      this.season,
      this.studio,
      this.sourceType,
      this.tags = const []});

  /// 标签（最多 3 个，都要有）；只有摩多服务，和 [studio]、[sourceType] 一起用。
  final List<String> tags;

  /// 只有摩多服务认得的三个筛选：季度（`年-01/04/07/10`，和条目的 `season` 同一个分法，这时 [year]、[month] 要空）、
  /// 制作公司（人物 id 或名字）、原作类型（`moSourceTypeNames` 的键）。官方来源带了就拒绝。
  final String? season;
  final String? studio;
  final String? sourceType;

  /// null：不限年份（这时 [month] 也必须是 null）。
  final int? year;

  /// null：全年。
  final int? month;

  /// 动画的分类：1 TV、2 OVA、3 剧场版、5 WEB；null 不限。
  final int? cat;

  /// `rank` 或 `date`。
  final String sort;
  final int limit;
  final int offset;
}

/// 找番：`POST /v0/search/subjects`，用户在找番里输入的搜索词，只搜动画，按匹配度或排名排，可翻页。
class MoBgmFindCall extends MoBgmCall {
  const MoBgmFindCall(this.keyword,
      {this.sort = 'match', this.limit = 20, this.offset = 0, this.tags = const [], this.metaTags = const [], this.airFrom, this.airBefore});

  /// 搜索词。按标签浏览时可以是空的（这时 [tags] 不能空）。
  final String keyword;

  /// 分类页的标签筛选（最多 3 个，都要有）。
  final List<String> tags;

  /// 分类页的类型（`TV`、`剧场版`…），按标签浏览时用。
  final List<String> metaTags;

  /// 开播日期范围 `YYYY-MM-DD`：大于等于 [airFrom]，小于 [airBefore]。
  final String? airFrom;
  final String? airBefore;

  /// `match`、`heat`、`rank`、`score`。
  final String sort;
  final int limit;
  final int offset;
}

/// 番剧页的「角色」页签：摩多服务 `GET /v1/subjects/{id}/characters`，官方 `GET /v0/subjects/{id}/characters`。
/// 只带条目 id；联网开关和番剧页的条目详情一样。
class MoBgmCharactersCall extends MoBgmCall {
  const MoBgmCharactersCall(this.subjectId);
  final int subjectId;
}

/// 官方来源的番剧页：导演、制作公司要人物 id，取 `GET /v0/subjects/{id}/persons`。摩多服务的条目里带着，不发这个。
class MoBgmSubjectPersonsCall extends MoBgmCall {
  const MoBgmSubjectPersonsCall(this.subjectId);
  final int subjectId;
}

/// 人物页、角色页的官方接口分几段取（摩多服务一次给全，只用 [detail]）。
enum MoBgmPeoplePart { detail, subjects, characters, persons }

/// 人物页：摩多服务 `GET /v1/persons/{id}`；官方 `GET /v0/persons/{id}`、`/subjects`、`/characters`。只带人物 id。
class MoBgmPersonCall extends MoBgmCall {
  const MoBgmPersonCall(this.personId, {this.part = MoBgmPeoplePart.detail});
  final int personId;
  final MoBgmPeoplePart part;
}

/// 角色页：摩多服务 `GET /v1/characters/{id}`；官方 `GET /v0/characters/{id}`、`/subjects`、`/persons`。只带角色 id。
class MoBgmCharacterCall extends MoBgmCall {
  const MoBgmCharacterCall(this.characterId, {this.part = MoBgmPeoplePart.detail});
  final int characterId;
  final MoBgmPeoplePart part;
}

/// 分类浏览「制作公司」的常见那一组：只有摩多服务有，`GET /v1/studios`，不带参数。
class MoBgmStudiosCall extends MoBgmCall {
  const MoBgmStudiosCall();
}

/// 摩多服务的元信息 `GET /v1/meta`（数据版本、署名、签名地址表）。只对摩多服务。
class MoBgmMetaCall extends MoBgmCall {
  const MoBgmMetaCall();
}

/// 海报图片：只能是 Bangumi 图床上的地址（条目详情里给的），或摩多服务的海报地址。
/// 摩多服务：这批条目里从 [since] 之后哪些变了（`POST /v1/changes`）。只带条目 id
/// 和一个版本号。Bangumi 没有这个接口。
class MoBgmChangesCall extends MoBgmCall {
  const MoBgmChangesCall(this.subjectIds, {required this.since});
  final List<int> subjectIds;
  final int since;
}

/// 摩多服务认番（`POST /v1/match/batch`，服务端刮削）：每组只有解析出来的作品名、季、年份、类型、正片集号
/// （`MoMatchQuery.toJson`），没有文件名和路径。作品名照样先过 [MoBangumiEgress.rejectReason]。Bangumi 没有这个接口。
class MoBgmMatchCall extends MoBgmCall {
  const MoBgmMatchCall(this.groups);
  final List<Map<String, Object?>> groups;
}

class MoBgmImageCall extends MoBgmCall {
  const MoBgmImageCall(this.url);
  final Uri url;
}

/// 出口拒绝了这次请求（内容不像作品名，或地址不在 Bangumi）。
class MoBangumiEgressRejected implements Exception {
  const MoBangumiEgressRejected(this.reason);
  final String reason;
  @override
  String toString() => 'MoBangumiEgressRejected: $reason';
}

abstract final class MoBangumiEgress {
  static const String apiHost = 'api.bgm.tv';
  static const Set<String> imageHosts = {'lain.bgm.tv'};

  /// 搜索词最长多少个字（最长的番名也不到这么长）。
  static const int maxKeywordLength = 100;

  static final RegExp _fileExtension = RegExp(
      r'\.(mkv|mp4|avi|mov|wmv|flv|webm|m4v|ts|m2ts|rmvb|iso|ass|ssa|srt|sub|idx|vtt|mka|flac|nfo|txt|torrent)\s*$',
      caseSensitive: false);

  /// 搜索词能不能发出去；能发返回 null，不能发返回原因。
  ///
  /// 拒绝：空的、太长的、有换行或控制字符的、有反斜杠的、盘符开头的、带 `://` 的、
  /// 以 `/` 开头或有两个以上 `/` 的（一个 `/` 是番名里常见的，`Fate/Zero`）、
  /// 以视频或字幕扩展名结尾的。
  static String? rejectReason(String keyword) {
    final text = keyword.trim();
    if (text.isEmpty) return '搜索词是空的';
    if (text.runes.length > maxKeywordLength) return '搜索词太长';
    if (RegExp(r'[\x00-\x1F\x7F]').hasMatch(text)) return '搜索词里有控制字符';
    if (text.contains(r'\')) return '搜索词像路径（有反斜杠）';
    if (RegExp(r'^[A-Za-z]:').hasMatch(text)) return '搜索词像路径（盘符）';
    if (text.contains('://')) return '搜索词像地址';
    if (text.startsWith('/') || '/'.allMatches(text).length >= 2) return '搜索词像路径（斜杠）';
    if (_fileExtension.hasMatch(text)) return '搜索词像文件名';
    return null;
  }

  /// 一次最多几组（服务端的上限）。
  static const int maxMatchGroups = 20;

  /// 认番的一组只能有这几个字段。
  static const Set<String> matchKeys = {'titles', 'season', 'year', 'kind', 'episodes'};

  static void _checkMatchGroup(Map<String, Object?> g) {
    for (final k in g.keys) {
      if (!matchKeys.contains(k)) throw MoBangumiEgressRejected('认番请求里不该有 $k');
    }
    final titles = g['titles'];
    if (titles is! List || titles.isEmpty || titles.length > 8) throw const MoBangumiEgressRejected('作品名要有 1–8 个');
    for (final t in titles) {
      final reason = t is String ? rejectReason(t) : '作品名不是文字';
      if (reason != null) throw MoBangumiEgressRejected(reason);
    }
    for (final k in const ['season', 'year']) {
      final v = g[k];
      if (v != null && v is! int) throw MoBangumiEgressRejected('$k 不对');
    }
    _checkYear(g['year'] as int?);
    final kind = g['kind'];
    if (kind != null && kind != 'tv' && kind != 'movie') throw const MoBangumiEgressRejected('类型不对');
    final eps = g['episodes'];
    if (eps != null && (eps is! List || eps.length > 500 || eps.any((e) => e is! num))) throw const MoBangumiEgressRejected('集号不对');
  }

  static void _checkId(int id) {
    if (id <= 0) throw const MoBangumiEgressRejected('条目 id 不对');
  }

  static const Set<int> catalogCats = {1, 2, 3, 5};
  static const Set<String> browseSorts = {'rank', 'date'};
  static const Set<String> findSorts = {'match', 'heat', 'rank', 'score'};

  static final RegExp _seasonPattern = RegExp(r'^\d{4}-(01|04|07|10)$');
  static const Set<String> sourceTypes = {'original', 'manga', 'novel', 'light_novel', 'game', 'other'};

  /// 制作公司的筛选值：人物 id，或者公司名（照搜索词的规矩查，最长 64 个字）。
  static void _checkStudio(String? studio) {
    if (studio == null) return;
    final t = studio.trim();
    final reason = rejectReason(t);
    if (reason != null || t.runes.length > 64) throw MoBangumiEgressRejected(reason ?? '公司名太长');
  }

  static void _checkYear(int? year) {
    if (year != null && (year < 1900 || year > 2100)) {
      throw const MoBangumiEgressRejected('年份不对');
    }
  }

  /// 接口地址：[endpoint] 的根地址加上路径（自定义地址可以带路径前缀）。
  static Uri _api(MoBgmEndpoint endpoint, String path, [Map<String, dynamic>? query]) {
    final base = endpoint.api;
    return Uri(
      // 摩多服务的地址在 MoModuoService 里检查过（调试版、测试配置可以是本机的 http）。
      scheme: endpoint.moduo ? base.scheme : 'https',
      host: base.host,
      port: base.hasPort ? base.port : null,
      path: '${base.path}$path',
      queryParameters: query,
    );
  }

  /// 拼请求。不合规时抛 [MoBangumiEgressRejected]，一个字节都不发。[endpoint] 只换地址，
  /// 带出去的内容和检查不变。
  static http.Request build(MoBgmCall call, {required String userAgent, MoBgmEndpoint? endpoint}) {
    final ep = endpoint ?? MoBgmEndpoint.official;
    final headers = <String, String>{
      'User-Agent': userAgent,
      'Accept': 'application/json',
    };
    if (ep.moduo) return _moduo(call, ep, headers);
    switch (call) {
      case MoBgmMetaCall():
        throw const MoBangumiEgressRejected('只有摩多服务有元信息');
      case MoBgmChangesCall():
        throw const MoBangumiEgressRejected('只有摩多服务能查变更');
      case MoBgmMatchCall():
        throw const MoBangumiEgressRejected('只有摩多服务能认番');
      case MoBgmSearchCall(:final keyword, :final limit, :final yearFrom, :final yearTo):
        final reason = rejectReason(keyword);
        if (reason != null) throw MoBangumiEgressRejected(reason);
        _checkYear(yearFrom);
        _checkYear(yearTo);
        final request = http.Request(
          'POST',
          _api(ep, '/v0/search/subjects', {'limit': '${limit.clamp(1, 20)}'}),
        );
        request.headers.addAll({...headers, 'Content-Type': 'application/json'});
        request.body = jsonEncode({
          'keyword': keyword.trim(),
          'sort': 'match',
          'filter': {
            'type': [2],
            if (yearFrom != null || yearTo != null)
              'air_date': [
                if (yearFrom != null) '>=$yearFrom-01-01',
                if (yearTo != null) '<${yearTo + 1}-01-01',
              ],
          },
        });
        return request;
      case MoBgmCalendarCall():
        return http.Request('GET', _api(ep, '/calendar'))..headers.addAll(headers);
      case MoBgmBrowseCall(:final year, :final month, :final cat, :final sort, :final limit, :final offset):
        if (call.season != null || call.studio != null || call.sourceType != null || call.tags.isNotEmpty) {
          throw const MoBangumiEgressRejected('官方接口不能按季度、制作公司、原作类型浏览');
        }
        _checkYear(year);
        if (month != null && (year == null || month < 1 || month > 12)) throw const MoBangumiEgressRejected('月份不对');
        if (cat != null && !catalogCats.contains(cat)) throw const MoBangumiEgressRejected('分类不对');
        if (!browseSorts.contains(sort)) throw const MoBangumiEgressRejected('排序不对');
        return http.Request(
          'GET',
          _api(ep, '/v0/subjects', {
            'type': '2',
            if (cat != null) 'cat': '$cat',
            if (year != null) 'year': '$year',
            if (month != null) 'month': '$month',
            'sort': sort,
            'limit': '${limit.clamp(1, 50)}',
            'offset': '${offset < 0 ? 0 : offset}',
          }),
        )..headers.addAll(headers);
      case MoBgmFindCall(:final keyword, :final sort, :final limit, :final offset, :final tags, :final metaTags, :final airFrom, :final airBefore):
        if (keyword.trim().isEmpty && tags.isEmpty) throw const MoBangumiEgressRejected('搜索词是空的');
        if (keyword.trim().isNotEmpty) {
          final reason = rejectReason(keyword);
          if (reason != null) throw MoBangumiEgressRejected(reason);
        }
        if (tags.length > 3) throw const MoBangumiEgressRejected('标签太多');
        for (final t in [...tags, ...metaTags]) {
          final reason = rejectReason(t);
          if (reason != null || t.trim().runes.length > 30) throw MoBangumiEgressRejected(reason ?? '标签太长');
        }
        for (final d in [airFrom, airBefore]) {
          if (d != null && !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(d)) throw const MoBangumiEgressRejected('日期不对');
        }
        if (!findSorts.contains(sort)) throw const MoBangumiEgressRejected('排序不对');
        final request = http.Request(
          'POST',
          _api(ep, '/v0/search/subjects', {'limit': '${limit.clamp(1, 50)}', 'offset': '${offset < 0 ? 0 : offset}'}),
        );
        request.headers.addAll({...headers, 'Content-Type': 'application/json'});
        request.body = jsonEncode({
          'keyword': keyword.trim(),
          'sort': sort,
          'filter': {
            'type': [2],
            if (tags.isNotEmpty) 'tag': [for (final t in tags) t.trim()],
            if (metaTags.isNotEmpty) 'meta_tags': [for (final t in metaTags) t.trim()],
            if (airFrom != null || airBefore != null)
              'air_date': [if (airFrom != null) '>=$airFrom', if (airBefore != null) '<$airBefore'],
          },
        });
        return request;
      case MoBgmSubjectCall(:final subjectId):
        _checkId(subjectId);
        return http.Request('GET', _api(ep, '/v0/subjects/$subjectId'))
          ..headers.addAll(headers);
      case MoBgmEpisodesCall(:final subjectId, :final offset, :final limit):
        _checkId(subjectId);
        return http.Request(
          'GET',
          _api(ep, '/v0/episodes', {
            'subject_id': '$subjectId',
            'limit': '${limit.clamp(1, 200)}',
            'offset': '${offset < 0 ? 0 : offset}',
          }),
        )..headers.addAll(headers);
      case MoBgmRelationsCall(:final subjectId):
        _checkId(subjectId);
        return http.Request('GET', _api(ep, '/v0/subjects/$subjectId/subjects'))
          ..headers.addAll(headers);
      case MoBgmCharactersCall(:final subjectId):
        _checkId(subjectId);
        return http.Request('GET', _api(ep, '/v0/subjects/$subjectId/characters'))..headers.addAll(headers);
      case MoBgmSubjectPersonsCall(:final subjectId):
        _checkId(subjectId);
        return http.Request('GET', _api(ep, '/v0/subjects/$subjectId/persons'))..headers.addAll(headers);
      case MoBgmPersonCall(:final personId, :final part):
        _checkId(personId);
        final tail = switch (part) {
          MoBgmPeoplePart.detail => '',
          MoBgmPeoplePart.subjects => '/subjects',
          MoBgmPeoplePart.characters => '/characters',
          MoBgmPeoplePart.persons => throw const MoBangumiEgressRejected('人物没有这一段'),
        };
        return http.Request('GET', _api(ep, '/v0/persons/$personId$tail'))..headers.addAll(headers);
      case MoBgmCharacterCall(:final characterId, :final part):
        _checkId(characterId);
        final tail = switch (part) {
          MoBgmPeoplePart.detail => '',
          MoBgmPeoplePart.subjects => '/subjects',
          MoBgmPeoplePart.persons => '/persons',
          MoBgmPeoplePart.characters => throw const MoBangumiEgressRejected('角色没有这一段'),
        };
        return http.Request('GET', _api(ep, '/v0/characters/$characterId$tail'))..headers.addAll(headers);
      case MoBgmStudiosCall():
        throw const MoBangumiEgressRejected('只有摩多服务有常见制作公司');
      case MoBgmImageCall(:final url):
        if (url.scheme != 'https' || !imageHosts.contains(url.host) || url.hasQuery) {
          throw const MoBangumiEgressRejected('图片地址不在 Bangumi 图床');
        }
        // 自定义了图片地址：把 Bangumi 图床的主机换成它，路径照旧。
        final img = ep.image;
        final target = img == null
            ? url
            : Uri(scheme: 'https', host: img.host, port: img.hasPort ? img.port : null, path: '${img.path}${url.path}');
        return http.Request('GET', target)..headers.addAll({'User-Agent': userAgent});
    }
  }

  /// 海报地址：`/p/<id>/<12 位哈希>/<s|m|l>.jpg` 或占位图。
  static final RegExp _posterPath = RegExp(r'^/p/(\d+/[0-9a-f]{12}|placeholder)/[sml]\.jpg$');

  static http.Request _json(String method, Uri url, Map<String, String> headers, [Object? body]) {
    final r = http.Request(method, url)..headers.addAll(headers);
    if (body != null) {
      r.headers['Content-Type'] = 'application/json';
      r.body = jsonEncode(body);
    }
    return r;
  }

  /// 摩多服务的 `/v1`。带出去的东西和 Bangumi 那边一样：作品名、浏览条件、条目 id、
  /// 海报地址；搜索词照样先过 [rejectReason]，搜索用 POST。列表请求按设置带 `nsfw`。
  static http.Request _moduo(MoBgmCall call, MoBgmEndpoint ep, Map<String, String> headers) {
    final nsfw = ep.adult ? 1 : 0;
    switch (call) {
      case MoBgmSearchCall(:final keyword, :final limit, :final yearFrom, :final yearTo):
        final reason = rejectReason(keyword);
        if (reason != null) throw MoBangumiEgressRejected(reason);
        _checkYear(yearFrom);
        _checkYear(yearTo);
        return _json('POST', _api(ep, '/v1/search'), headers, {
          'q': keyword.trim(),
          'limit': limit.clamp(1, 20),
          if (yearFrom != null) 'year_from': yearFrom,
          if (yearTo != null) 'year_to': yearTo,
          'nsfw': nsfw,
        });
      case MoBgmSubjectCall(:final subjectId) || MoBgmRelationsCall(:final subjectId):
        _checkId(subjectId);
        return _json('GET', _api(ep, '/v1/subjects/$subjectId'), headers);
      case MoBgmEpisodesCall(:final subjectId):
        _checkId(subjectId);
        // 摩多服务一次给全部章节（不分页）。
        return _json('GET', _api(ep, '/v1/subjects/$subjectId/episodes', {'type': 'all'}), headers);
      case MoBgmCalendarCall():
        return _json('GET', _api(ep, '/v1/calendar', {'nsfw': '$nsfw'}), headers);
      case MoBgmBrowseCall(
          :final year,
          :final month,
          :final cat,
          :final sort,
          :final limit,
          :final offset,
          :final season,
          :final studio,
          :final sourceType,
          :final tags
        ):
        _checkYear(year);
        if (tags.length > 3) throw const MoBangumiEgressRejected('标签太多');
        for (final t in tags) {
          final reason = rejectReason(t);
          if (reason != null || t.trim().isEmpty || t.trim().runes.length > 30) throw MoBangumiEgressRejected(reason ?? '标签不对');
        }
        if (month != null && (year == null || month < 1 || month > 12)) throw const MoBangumiEgressRejected('月份不对');
        if (cat != null && !catalogCats.contains(cat)) throw const MoBangumiEgressRejected('分类不对');
        if (!browseSorts.contains(sort)) throw const MoBangumiEgressRejected('排序不对');
        if (season != null && (!_seasonPattern.hasMatch(season) || year != null)) throw const MoBangumiEgressRejected('季度不对');
        _checkStudio(studio);
        if (sourceType != null && !sourceTypes.contains(sourceType)) throw const MoBangumiEgressRejected('原作类型不对');
        String? from, before;
        if (year != null) {
          final m = month ?? 1;
          from = '$year-${m.toString().padLeft(2, '0')}-01';
          final endYear = month == null || month == 12 ? year + 1 : year;
          final endMonth = month == null || month == 12 ? 1 : month + 1;
          before = '$endYear-${endMonth.toString().padLeft(2, '0')}-01';
        }
        return _json(
            'GET',
            _api(ep, '/v1/browse', {
              if (from != null) 'from': from,
              if (before != null) 'before': before,
              if (season != null) 'season': season,
              if (studio != null) 'studio': studio.trim(),
              if (sourceType != null) 'source_type': sourceType,
              if (tags.isNotEmpty) 'tag': [for (final t in tags) t.trim()],
              if (cat != null) 'platform': moModuoPlatformOfCat[cat]!,
              'sort': sort,
              'limit': '${limit.clamp(1, 50)}',
              'offset': '${offset < 0 ? 0 : offset}',
              'nsfw': '$nsfw',
            }),
            headers);
      case MoBgmFindCall(:final keyword, :final limit, :final offset, :final tags, :final metaTags, :final airFrom, :final airBefore, :final sort):
        if (keyword.trim().isEmpty && tags.isEmpty) throw const MoBangumiEgressRejected('搜索词是空的');
        if (tags.length > 3) throw const MoBangumiEgressRejected('标签太多');
        for (final t in [...tags, ...metaTags]) {
          final reason = rejectReason(t);
          if (reason != null || t.trim().runes.length > 30) throw MoBangumiEgressRejected(reason ?? '标签太长');
        }
        for (final d in [airFrom, airBefore]) {
          if (d != null && !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(d)) throw const MoBangumiEgressRejected('日期不对');
        }
        if (!findSorts.contains(sort)) throw const MoBangumiEgressRejected('排序不对');
        if (keyword.trim().isNotEmpty) {
          final reason = rejectReason(keyword);
          if (reason != null) throw MoBangumiEgressRejected(reason);
          return _json('POST', _api(ep, '/v1/search'), headers,
              {'q': keyword.trim(), 'limit': limit.clamp(1, 20), 'offset': offset < 0 ? 0 : offset, 'nsfw': nsfw});
        }
        // 按标签浏览：类型标签（TV、剧场版…）换成 platform。
        final platform = metaTags.map((t) => t.trim()).where(moModuoPlatformOfCat.containsValue).firstOrNull;
        return _json(
            'GET',
            _api(ep, '/v1/browse', {
              'tag': [for (final t in tags) t.trim()],
              if (platform != null) 'platform': platform,
              if (airFrom != null) 'from': airFrom,
              if (airBefore != null) 'before': airBefore,
              'sort': 'rank',
              'limit': '${limit.clamp(1, 50)}',
              'offset': '${offset < 0 ? 0 : offset}',
              'nsfw': '$nsfw',
            }),
            headers);
      case MoBgmMetaCall():
        return _json('GET', _api(ep, '/v1/meta'), headers);
      case MoBgmCharactersCall(:final subjectId):
        _checkId(subjectId);
        return _json('GET', _api(ep, '/v1/subjects/$subjectId/characters'), headers);
      case MoBgmSubjectPersonsCall():
        throw const MoBangumiEgressRejected('摩多服务的条目里带着导演和制作公司');
      case MoBgmPersonCall(:final personId, :final part):
        _checkId(personId);
        if (part != MoBgmPeoplePart.detail) throw const MoBangumiEgressRejected('摩多服务一次给全');
        return _json('GET', _api(ep, '/v1/persons/$personId', {'nsfw': '$nsfw'}), headers);
      case MoBgmCharacterCall(:final characterId, :final part):
        _checkId(characterId);
        if (part != MoBgmPeoplePart.detail) throw const MoBangumiEgressRejected('摩多服务一次给全');
        return _json('GET', _api(ep, '/v1/characters/$characterId', {'nsfw': '$nsfw'}), headers);
      case MoBgmStudiosCall():
        return _json('GET', _api(ep, '/v1/studios'), headers);
      case MoBgmMatchCall(:final groups):
        if (groups.isEmpty || groups.length > maxMatchGroups) throw const MoBangumiEgressRejected('一次 1–20 组');
        for (final g in groups) {
          _checkMatchGroup(g);
        }
        return _json('POST', _api(ep, '/v1/match/batch'), headers, {'groups': groups, 'nsfw': nsfw});
      case MoBgmChangesCall(:final subjectIds, :final since):
        if (since < 0) throw const MoBangumiEgressRejected('版本号不对');
        if (subjectIds.length > 500) throw const MoBangumiEgressRejected('一次最多 500 个条目');
        for (final id in subjectIds) {
          _checkId(id);
        }
        return _json('POST', _api(ep, '/v1/changes'), headers, {'since': since, 'subjects': subjectIds});
      case MoBgmImageCall(:final url):
        // 以前缓存下来的 Bangumi 图床地址照旧取；摩多服务的海报认得主机就换成现在的图片地址。
        if (imageHosts.contains(url.host) && url.scheme == 'https' && !url.hasQuery) {
          return http.Request('GET', url)..headers.addAll({'User-Agent': headers['User-Agent']!});
        }
        final known = ep.knownHosts.contains(url.host) || url.host == ep.api.host || url.host == ep.image?.host;
        final img = ep.image ?? ep.api;
        final rel = img.path.isNotEmpty && url.path.startsWith(img.path) ? url.path.substring(img.path.length) : url.path;
        if (!known || url.hasQuery || !_posterPath.hasMatch(rel)) throw const MoBangumiEgressRejected('图片地址不是摩多服务的海报');
        return http.Request('GET', Uri(scheme: img.scheme, host: img.host, port: img.hasPort ? img.port : null, path: '${img.path}$rel'))
          ..headers.addAll({'User-Agent': headers['User-Agent']!});
    }
  }
}

/// 找番的分类代码 → 摩多服务的 platform（和 Bangumi 的写法一样）。
const moModuoPlatformOfCat = {1: 'TV', 2: 'OVA', 3: '剧场版', 5: 'WEB'};
