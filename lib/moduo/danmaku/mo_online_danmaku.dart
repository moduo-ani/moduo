import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// 在线弹幕的纯逻辑：弹弹play 开放平台的签名、本机密钥文件、剧集表和弹幕的解析、「Bangumi 第几集 → 弹弹play
/// episodeId」的对集规则、缓存时长。不联网、不碰界面。
///
/// 规矩：发出去的只有 Bangumi 条目号、弹弹play 的集编号（episodeId）和两个参数；不发文件名、路径、文件指纹。密钥只由
/// 用户自己填进本机文件，代码只拿去签名，不打日志、不显示（[MoDandanCredentials.toString] 不带内容）。

// ---------------------------------------------------------------- 密钥文件

/// 直连弹弹play 用的 AppId 和 AppSecret。
class MoDandanCredentials {
  const MoDandanCredentials(this.appId, this.appSecret, {this.builtIn = false});

  /// 去掉两头的空白；缺一个、AppSecret 是 `v1.` 开头却解不开（[moDandanPlainSecret]），都返回 null（当没配置）。
  static MoDandanCredentials? checked(String appId, String appSecret, {bool builtIn = false}) {
    final id = appId.trim(), secret = appSecret.trim();
    if (id.isEmpty || moDandanPlainSecret(secret) == null) return null;
    return MoDandanCredentials(id, secret, builtIn: builtIn);
  }

  final String appId;

  /// 给的什么样就存什么样（可能是 `v1.` 的写法），只在签名时解出来。
  final String appSecret;

  /// 构建时放进程序的，不是本机文件里的。
  final bool builtIn;

  /// 不带内容：日志、报错里出现时只说有没有。
  @override
  String toString() => 'MoDandanCredentials(已配置)';

  /// 文件内容：`{"appId": "…", "appSecret": "…"}`。字段缺、空、不是字符串、不是 JSON 都返回 null（当没配置）。
  static MoDandanCredentials? parse(String text) {
    try {
      final data = jsonDecode(text.startsWith('﻿') ? text.substring(1) : text);
      if (data is! Map) return null;
      final id = data['appId'], secret = data['appSecret'];
      if (id is! String || secret is! String) return null;
      return checked(id, secret);
    } catch (_) {
      return null;
    }
  }
}

/// 签名用的 AppSecret 原文。发版构建给的是 `v1.<base64url(随机串)>.<base64url(密钥 XOR 随机串)>`（两段一样长，可以不带
/// `=`），免得密钥整串躺在程序里；不是 `v1.` 开头的就是原文，自己构建时可以直接给。空的、解不开的返回 null。
String? moDandanPlainSecret(String value) {
  if (!value.startsWith('v1.')) return value.isEmpty ? null : value;
  final parts = value.split('.');
  if (parts.length != 3) return null;
  try {
    final pad = base64Url.decode(base64Url.normalize(parts[1])), mixed = base64Url.decode(base64Url.normalize(parts[2]));
    if (pad.isEmpty || pad.length != mixed.length) return null;
    return utf8.decode([for (var i = 0; i < pad.length; i++) pad[i] ^ mixed[i]]);
  } catch (_) {
    return null;
  }
}

/// 是不是在测试：测试配置（`MODUO_PROFILE` 非空）或单元测试。这时不读用户的密钥文件，也不用程序自带的密钥。
bool moDandanTesting([Map<String, String>? env]) {
  final e = env ?? Platform.environment;
  return (e['MODUO_PROFILE'] ?? '').trim().isNotEmpty || e['FLUTTER_TEST'] == 'true';
}

/// 密钥文件的位置：`%APPDATA%\moduo\dandanplay-app.json`。不在仓库、不在程序目录（换版、重装不动它）。
/// 仓库里只有一份没有值的样例 `docs/dandanplay-app.sample.json`（字段名照它写）。
///
/// 测试时只认环境变量 `MODUO_TEST_DANDANPLAY_KEY_FILE` 指的文件（假服务用的假密钥），没给就当没配置；正式配置不看这个变量。
/// 拿不到 APPDATA 时返回 null。
String? moDandanCredentialsPath({Map<String, String>? env}) {
  final e = env ?? Platform.environment;
  if (moDandanTesting(e)) {
    final fake = (e['MODUO_TEST_DANDANPLAY_KEY_FILE'] ?? '').trim();
    return fake.isEmpty ? null : fake;
  }
  final appData = e['APPDATA'];
  if (appData == null || appData.trim().isEmpty) return null;
  return '${appData.trim()}${Platform.pathSeparator}moduo${Platform.pathSeparator}dandanplay-app.json';
}

/// 读密钥文件。没有、太大、读不出、格式不对都返回 null（当没配置），不报错、不打内容。
Future<MoDandanCredentials?> moReadDandanCredentials({String? path}) async {
  final p = path ?? moDandanCredentialsPath();
  if (p == null) return null;
  try {
    final f = File(p);
    if (!await f.exists() || await f.length() > 4096) return null;
    return MoDandanCredentials.parse(await f.readAsString());
  } catch (_) {
    return null;
  }
}

// ---------------------------------------------------------------- 签名

/// 签名模式：`X-Signature = base64(sha256(AppId + Timestamp + Path + AppSecret))`，Path 是接口路径（不带主机和查询串，
/// 比如 `/api/v2/comment/123450001`），Timestamp 是 Unix 秒。
String moDandanSignature({required String appId, required int timestamp, required String path, required String appSecret}) =>
    base64.encode(sha256.convert(utf8.encode('$appId$timestamp$path$appSecret')).bytes);

/// 一次请求的三个签名头。
Map<String, String> moDandanSignedHeaders(MoDandanCredentials c, String path, {DateTime? now}) {
  final ts = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch ~/ 1000;
  return <String, String>{
    'X-AppId': c.appId,
    'X-Timestamp': '$ts',
    'X-Signature': moDandanSignature(appId: c.appId, timestamp: ts, path: path, appSecret: moDandanPlainSecret(c.appSecret) ?? ''),
  };
}

// ---------------------------------------------------------------- 剧集表

/// 弹弹play 的一集（`GET /api/v2/bangumi/bgmtv/{条目号}` 返回的剧集表里的一行）。
class MoDandanEpisode {
  const MoDandanEpisode({required this.episodeId, required this.number, this.title, this.airDate});

  /// 只用接口给的值，不自己拼。
  final int episodeId;

  /// 集号：字符串，可能带字母（`S1`、`C1`、`SP1`）。
  final String number;
  final String? title;
  final DateTime? airDate;

  /// 纯数字的集号；带字母的为 null。
  int? get numeric => RegExp(r'^\d+$').hasMatch(number.trim()) ? int.parse(number.trim()) : null;
}

/// 一部番在弹弹play 的剧集表。
class MoDandanSeries {
  const MoDandanSeries({required this.animeId, required this.title, required this.episodes});

  final int animeId;
  final String title;
  final List<MoDandanEpisode> episodes;
}

/// 解析 `bangumi/bgmtv/{条目号}` 的返回。弹弹play 没收这部番（`bangumi` 是 null）、出错、格式不对都返回 null。
MoDandanSeries? moParseDandanBgmtv(String body) {
  try {
    final data = jsonDecode(body);
    if (data is! Map || data['success'] == false) return null;
    final b = data['bangumi'];
    if (b is! Map) return null;
    final eps = <MoDandanEpisode>[];
    for (final e in (b['episodes'] as List? ?? const [])) {
      if (e is! Map) continue;
      final id = e['episodeId'];
      final number = e['episodeNumber'];
      if (id is! int || id <= 0 || number == null) continue;
      eps.add(MoDandanEpisode(
        episodeId: id,
        number: '$number'.trim(),
        title: e['episodeTitle'] as String?,
        airDate: e['airDate'] is String ? DateTime.tryParse(e['airDate'] as String) : null,
      ));
    }
    final animeId = b['animeId'];
    return MoDandanSeries(
      animeId: animeId is int ? animeId : 0,
      title: (b['animeTitle'] as String?) ?? '',
      episodes: eps,
    );
  } catch (_) {
    return null;
  }
}

// ---------------------------------------------------------------- 对集

/// Bangumi 的章节类型：0 正片，1 特别篇（SP），其余（OP、ED、预告……）不对弹幕。
const int moBgmEpMain = 0;
const int moBgmEpSpecial = 1;

/// Bangumi 一集的两个编号：`sort` 是接着前几季往下数的（第二季第 1 集可能是 26），`ep` 是这个条目里的第几集。
typedef MoEpNumbers = ({double sort, double? ep});

/// 整数的集号；半集（12.5）、0 和负数返回 null。
int? _wholeEpisode(double? v) => v != null && v > 0 && v == v.roundToDouble() ? v.round() : null;

/// 弹弹play 的集号 [table] 像不像照 [numbers] 编的：越小越像，不像返回 null。数的是两种对不上：表里多出来的，和表里最大那集
/// 以前空着的（正在播的番后面还没有的不算）。
int? _numberingCost(Set<int> table, Set<int> numbers) {
  final common = table.intersection(numbers);
  if (common.isEmpty) return null;
  final last = common.reduce((a, b) => a > b ? a : b);
  final cost = table.difference(numbers).length + numbers.where((n) => n < last && !table.contains(n)).length;
  return cost <= 2 ? cost : null;
}

/// 正片在弹弹play 的表里该找几号；分不清时返回 null。
///
/// 弹弹play 的分季可能从 1 重新编，也可能接着上一季，两种都见得到。这一集的两个编号一样（多数单季的番）就直接用；不一样时
/// 拿整季的编号 [mains] 和整张表比，用更像的那一种，一样像就不猜。没有整季的编号时，只有其中一个在表里才用。
int? _dandanNumber({required int? sort, required int? ep, required Set<int> table, required List<MoEpNumbers> mains}) {
  if (sort == null || ep == null || sort == ep) return sort ?? ep;
  if (mains.isEmpty) {
    final hasSort = table.contains(sort), hasEp = table.contains(ep);
    return hasSort == hasEp ? null : (hasSort ? sort : ep);
  }
  final bySort = _numberingCost(table, mains.map((m) => _wholeEpisode(m.sort)).nonNulls.toSet());
  final byEp = _numberingCost(table, mains.map((m) => _wholeEpisode(m.ep)).nonNulls.toSet());
  if (bySort == byEp) return null;
  if (bySort == null) return ep;
  if (byEp == null) return sort;
  return bySort < byEp ? sort : ep;
}

/// 差几天；有一边没有日期返回 null。
double? _daysApart(DateTime? a, DateTime? b) => a == null || b == null ? null : a.difference(b).inHours.abs() / 24;

/// 集名对得上：弹弹play 的集名多半带「第1话 」，里面有 Bangumi 的集名就算。
bool _sameDandanTitle(MoDandanEpisode e, List<String> titles) {
  String plain(String? t) => (t ?? '').toLowerCase().replaceAll(RegExp(r'[\s\p{P}\p{S}]', unicode: true), '');
  final title = plain(e.title);
  // 「第3話」这种不算集名
  return titles.map(plain).any((t) => t.length >= 3 && !RegExp(r'^第?\d+[话話集回]?$').hasMatch(t) && title.contains(t));
}

/// Bangumi 的「第几集」→ 弹弹play 的一集。对不上返回 null（不猜，界面写没找到）。
///
/// - 正片：[sort]、[ep] 两种编号里和剧集表吻合的那一种（[_dandanNumber]）对纯数字的集号，要相等；12.5 这类半集对不上。
/// - 弹弹play 的纯数字集比 Bangumi 的正片 [mains] 多出一半以上时，表里可能合了几季，光看集号会对到别的季；同一个集号有几条、
///   两种编号一样像时也分不出来。这时要开播日期（差不超过 3 天）对得上才用；日期说不准时看集名；都对不上就不取。不知道
///   整季有哪些集（空）时看不出合没合。
/// - 特别篇：只和带 `S` / `SP` 前缀的集对，序号相等（`S1`、`SP01`）；`C`（OP、ED）这类不对。
MoDandanEpisode? moMatchDandanEpisode({
  required double sort,
  double? ep,
  required int type,
  required List<MoDandanEpisode> episodes,
  List<MoEpNumbers> mains = const [],
  DateTime? airDate,
  List<String> titles = const [],
}) {
  if (type == moBgmEpMain) {
    final numeric = episodes.where((e) => e.numeric != null).toList();
    final bySort = _wholeEpisode(sort), byEp = _wholeEpisode(ep);
    final joined = mains.isNotEmpty && numeric.length > mains.length + 2 && numeric.length * 2 >= mains.length * 3;
    if (!joined) {
      final n = _dandanNumber(sort: bySort, ep: byEp, table: {for (final e in numeric) e.numeric!}, mains: mains);
      final hits = n == null ? const <MoDandanEpisode>[] : numeric.where((e) => e.numeric == n).toList();
      if (hits.length == 1) return hits.first;
    }
    bool numbered(MoDandanEpisode e) => e.numeric == bySort || e.numeric == byEp;
    final dated = numeric.where((e) => numbered(e) && (_daysApart(e.airDate, airDate) ?? 99) <= 3).toList();
    if (dated.isNotEmpty) return dated.length == 1 ? dated.first : null;
    // 日期没对上才看集名：「Episode 3」「最終回」这种每季都有，整张表里只有一条的才算，日期差得远的也不算
    final titled = numeric.where((e) => _sameDandanTitle(e, titles)).toList();
    return titled.length == 1 && numbered(titled.first) && (_daysApart(titled.first.airDate, airDate) ?? 0) <= 60
        ? titled.first
        : null;
  }
  if (type == moBgmEpSpecial) {
    final n = _wholeEpisode(sort);
    if (n == null) return null;
    final re = RegExp(r'^s(?:p)?0*(\d+)$', caseSensitive: false);
    final hits = episodes.where((e) {
      final m = re.firstMatch(e.number.trim());
      return m != null && int.parse(m.group(1)!) == n;
    }).toList();
    return hits.length == 1 ? hits.first : null;
  }
  return null;
}

// ---------------------------------------------------------------- 弹幕

/// 解析 `comment/{episodeId}` 的返回，换成底座弹幕轨道用的格式（和底座 `_parseDanmakuBody` 一样：
/// `{time, content, type, color: 'rgb(r,g,b)', isMe, senderId?, cid?, source}`）。同一个 cid 只留一条。
/// 格式不对返回 null；没有弹幕返回空列表。
List<Map<String, dynamic>>? moParseDandanComments(String body, {String source = 'dandanplay'}) {
  try {
    final data = jsonDecode(body);
    if (data is! Map || data['comments'] is! List) return null;
    final out = <Map<String, dynamic>>[];
    final seen = <Object>{};
    for (final c in data['comments'] as List) {
      if (c is! Map || c['p'] is! String || c['m'] is! String) continue;
      final cid = c['cid'];
      if (cid != null && !seen.add(cid)) continue;
      final p = (c['p'] as String).split(',');
      final time = double.tryParse(p.isNotEmpty ? p[0] : '') ?? 0.0;
      final mode = int.tryParse(p.length > 1 ? p[1] : '') ?? 1;
      final color = int.tryParse(p.length > 2 ? p[2] : '') ?? 0xFFFFFF;
      final sender = p.length > 3 && p[3].trim().isNotEmpty ? p[3].trim() : null;
      out.add(<String, dynamic>{
        'time': time,
        'content': c['m'] as String,
        'type': switch (mode) { 4 => 'bottom', 5 => 'top', _ => 'scroll' },
        'color': 'rgb(${(color >> 16) & 0xFF},${(color >> 8) & 0xFF},${color & 0xFF})',
        'isMe': false,
        if (sender != null) 'senderId': sender,
        if (cid != null) 'cid': cid,
        'source': source,
      });
    }
    return out;
  } catch (_) {
    return null;
  }
}

// ---------------------------------------------------------------- 缓存

// 照弹弹play 文档的建议：更新当天半小时到 1 小时，平时 12～24 小时，老番 2～7 天。

/// 剧集表里有要的那一集时，留几天（对应关系人工维护，变得慢）。
const Duration moDandanSeriesTtl = Duration(days: 7);

/// 剧集表里没有要的那一集、或者那边没有这部番时，隔多久才再问。
const Duration moDandanRecheck = Duration(hours: 12);

/// 一集的弹幕在本机缓存多久：开播两天内 1 小时；三个月内（当季）和不知道开播时间的 12 小时；更早的 7 天。
Duration moDanmakuCacheTtl({DateTime? airDate, DateTime? now}) {
  if (airDate == null) return const Duration(hours: 12);
  final age = (now ?? DateTime.now()).difference(airDate);
  if (age < const Duration(days: 2)) return const Duration(hours: 1);
  if (age < const Duration(days: 90)) return const Duration(hours: 12);
  return const Duration(days: 7);
}
