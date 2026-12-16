import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/player/mo_video_prefs.dart';
import 'package:nipaplay/utils/media_identity_resolver.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 同一部番记住用户手动选的音轨、字幕轨、字幕开关。
///
/// **什么算同一部番**：认出了番剧条目（`VideoPlayerState.animeId`）就按条目；没认出的按视频所在的文件夹。
/// 存的时候两个键都写（认出了番剧时写番剧键和文件夹键），读的时候先番剧键、再文件夹键：打开时还没认出番剧
/// （弹幕匹配晚到）也能用上同一个文件夹里上一集的选择。
///
/// **只记手动选的**：只在 `MoPlayerActions` 里用户选音轨、改字幕的地方写；自动选、恢复时不写。
///
/// **不按序号记**：每集的轨道序号可能不一样，记的是特征，下一集里按特征去对（[moMatchTrackFeature]、
/// [moMatchExternalSuffix]）；对不上就照原来的默认规则，不乱选。这一集自己记过的选择（[MoVideoPrefs]）优先。
///
/// **存在哪**：`shared_preferences.json` 的 `moduo_series_track_prefs`，值是
/// `{"v":1,"items":{"<键>":{...}}}`，最多 [maxEntries] 条，超出丢最久没用的。键是 `anime:<番剧 id>` 或
/// `dir:<文件夹标识>`（文件夹标识取自视频标识，见 [MediaIdentityResolver]，不含用户名密码）。条目：
/// - `a`：音轨 `{t: 标题, l: 语言}`；
/// - `s`：字幕 `{k: off}`、`{k: embedded, t, l}`、`{k: external, x: 外挂字幕的后缀}`；
/// - `u`：最后写入的时间（毫秒）。
class MoSeriesTrackPrefs {
  MoSeriesTrackPrefs({String Function(String path)? keyOf})
      : _keyOf = keyOf ?? MediaIdentityResolver.forPath;

  static final MoSeriesTrackPrefs instance = MoSeriesTrackPrefs();

  static const String storageKey = 'moduo_series_track_prefs';
  static const int maxEntries = 300;

  final String Function(String path) _keyOf;

  /// 这个视频对应的键：先番剧、再文件夹。Emby / Jellyfin 不记（它们有自己的偏好存储）。
  List<String> keysFor(String? videoPath, int? animeId) {
    if (videoPath == null || videoPath.trim().isEmpty) return const <String>[];
    if (MoVideoPrefs.isManagedElsewhere(videoPath)) return const <String>[];
    final keys = <String>[];
    if (animeId != null && animeId > 0) keys.add('anime:$animeId');
    try {
      final folder = moFolderOfIdentity(_keyOf(videoPath));
      if (folder != null) keys.add('dir:$folder');
    } catch (e) {
      debugPrint('[MoSeriesTrackPrefs] 计算文件夹标识失败: $e');
    }
    return keys;
  }

  /// 按 [keys] 的顺序找第一条有的记录；音轨、字幕各自找（番剧键只记了音轨时，字幕还可以用文件夹键的）。
  Future<MoSeriesTrackPref?> load(List<String> keys) async {
    if (keys.isEmpty) return null;
    final prefs = await SharedPreferences.getInstance();
    final items = _decode(prefs.getString(storageKey));
    MoTrackFeature? audio;
    MoSeriesSubtitle? subtitle;
    for (final key in keys) {
      final raw = items[key];
      if (raw is! Map) continue;
      final entry = MoSeriesTrackPref.fromJson(Map<String, dynamic>.from(raw));
      audio ??= entry.audio;
      subtitle ??= entry.subtitle;
    }
    if (audio == null && subtitle == null) return null;
    return MoSeriesTrackPref(audio: audio, subtitle: subtitle);
  }

  Future<void> saveAudio(List<String> keys, MoTrackFeature audio) =>
      _edit(keys, (e) => MoSeriesTrackPref(audio: audio, subtitle: e.subtitle));

  Future<void> saveSubtitle(List<String> keys, MoSeriesSubtitle subtitle) =>
      _edit(keys, (e) => MoSeriesTrackPref(audio: e.audio, subtitle: subtitle));

  Future<void> _edit(List<String> keys, MoSeriesTrackPref Function(MoSeriesTrackPref) update) async {
    if (keys.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final items = _decode(prefs.getString(storageKey));
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final key in keys) {
      final raw = items.remove(key);
      final current =
          raw is Map ? MoSeriesTrackPref.fromJson(Map<String, dynamic>.from(raw)) : const MoSeriesTrackPref();
      items[key] = update(current).toJson()..['u'] = now;
    }
    if (items.length > maxEntries) {
      // 一样的时间按写入的先后（刚写的排在最后）
      final keys = items.keys.toList();
      final ordered = List<String>.of(keys)
        ..sort((a, b) {
          final c = _usedAt(items[a]).compareTo(_usedAt(items[b]));
          return c != 0 ? c : keys.indexOf(a).compareTo(keys.indexOf(b));
        });
      for (final key in ordered.take(items.length - maxEntries)) {
        items.remove(key);
      }
    }
    await prefs.setString(storageKey, jsonEncode(<String, dynamic>{'v': 1, 'items': items}));
  }

  static int _usedAt(Object? raw) => raw is Map && raw['u'] is int ? raw['u'] as int : 0;

  static Map<String, dynamic> _decode(String? raw) {
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['items'] is Map) {
        return Map<String, dynamic>.from(decoded['items'] as Map);
      }
    } catch (e) {
      debugPrint('[MoSeriesTrackPrefs] 记录损坏，忽略: $e');
    }
    return <String, dynamic>{};
  }
}

/// 一条轨道的特征：标题、语言。
@immutable
class MoTrackFeature {
  const MoTrackFeature({this.title, this.language});

  final String? title;
  final String? language;

  bool get isEmpty => _norm(title).isEmpty && _norm(language).isEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
        if (_norm(title).isNotEmpty) 't': title!.trim(),
        if (_norm(language).isNotEmpty) 'l': language!.trim(),
      };

  static MoTrackFeature? fromJson(Object? json) {
    if (json is! Map) return null;
    final f = MoTrackFeature(title: json['t'] as String?, language: json['l'] as String?);
    return f.isEmpty ? null : f;
  }

  @override
  bool operator ==(Object other) =>
      other is MoTrackFeature && _norm(other.title) == _norm(title) && _norm(other.language) == _norm(language);

  @override
  int get hashCode => Object.hash(_norm(title), _norm(language));
}

/// 字幕状态的特征：关、内封（标题和语言）、外挂（文件名在视频名后面的那一截，比如 `.sc.ass`）。
@immutable
class MoSeriesSubtitle {
  const MoSeriesSubtitle.off()
      : kind = MoSubtitleKind.off,
        track = null,
        suffix = null;

  const MoSeriesSubtitle.embedded(MoTrackFeature this.track)
      : kind = MoSubtitleKind.embedded,
        suffix = null;

  const MoSeriesSubtitle.external(String this.suffix)
      : kind = MoSubtitleKind.external,
        track = null;

  final MoSubtitleKind kind;
  final MoTrackFeature? track;
  final String? suffix;

  Map<String, dynamic> toJson() {
    switch (kind) {
      case MoSubtitleKind.off:
        return <String, dynamic>{'k': 'off'};
      case MoSubtitleKind.embedded:
        return <String, dynamic>{'k': 'embedded', ...track!.toJson()};
      case MoSubtitleKind.external:
        return <String, dynamic>{'k': 'external', 'x': suffix};
    }
  }

  static MoSeriesSubtitle? fromJson(Object? json) {
    if (json is! Map) return null;
    switch (json['k']) {
      case 'off':
        return const MoSeriesSubtitle.off();
      case 'embedded':
        final t = MoTrackFeature.fromJson(json);
        return t == null ? null : MoSeriesSubtitle.embedded(t);
      case 'external':
        final x = json['x'];
        return x is String && x.isNotEmpty ? MoSeriesSubtitle.external(x) : null;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is MoSeriesSubtitle && other.kind == kind && other.track == track && other.suffix == suffix;

  @override
  int get hashCode => Object.hash(kind, track, suffix);
}

@immutable
class MoSeriesTrackPref {
  const MoSeriesTrackPref({this.audio, this.subtitle});

  final MoTrackFeature? audio;
  final MoSeriesSubtitle? subtitle;

  Map<String, dynamic> toJson() => <String, dynamic>{
        if (audio != null) 'a': audio!.toJson(),
        if (subtitle != null) 's': subtitle!.toJson(),
      };

  factory MoSeriesTrackPref.fromJson(Map<String, dynamic> json) => MoSeriesTrackPref(
        audio: MoTrackFeature.fromJson(json['a']),
        subtitle: MoSeriesSubtitle.fromJson(json['s']),
      );
}

String _norm(String? s) => (s ?? '').trim().toLowerCase();

/// 视频标识（[MediaIdentityResolver.forPath]，`来源:来源 id:路径`）→ 它所在文件夹的标识：路径去掉最后一段。
/// 本地文件和网络地址的路径是转义过的（`/` 是 `%2F`、`\` 是 `%5C`），WebDAV、SMB 的是原样的 `/`。
/// 没有上一级时返回 null。
String? moFolderOfIdentity(String identity) {
  final first = identity.indexOf(':');
  final second = first < 0 ? -1 : identity.indexOf(':', first + 1);
  if (second < 0) return null;
  final head = identity.substring(0, second + 1);
  final path = identity.substring(second + 1);
  final upper = path.toUpperCase();
  var cut = path.lastIndexOf('/');
  for (final sep in const <String>['%2F', '%5C']) {
    final i = upper.lastIndexOf(sep);
    if (i > cut) cut = i;
  }
  if (cut < 0) return null;
  // 直接放在根目录下（比如 WebDAV 的根就是番剧文件夹）：根目录也是一个文件夹
  if (cut == 0) return '$head/';
  return '$head${path.substring(0, cut)}';
}

/// 下一集里按特征找轨道（不看序号）：
/// 1. 标题和语言都一样；
/// 2. 记的标题不空：标题一样的；
/// 3. 记的语言不空：语言一样的只有一条时用它；
/// 都没有返回 null（照默认规则）。比较时去掉首尾空白、不分大小写。
int? moMatchTrackFeature(MoTrackFeature want, List<({String? title, String? language})> tracks) {
  final wt = _norm(want.title), wl = _norm(want.language);
  for (var i = 0; i < tracks.length; i++) {
    if (_norm(tracks[i].title) == wt && _norm(tracks[i].language) == wl) return i;
  }
  if (wt.isNotEmpty) {
    for (var i = 0; i < tracks.length; i++) {
      if (_norm(tracks[i].title) == wt) return i;
    }
  }
  if (wl.isNotEmpty) {
    final same = <int>[
      for (var i = 0; i < tracks.length; i++)
        if (_norm(tracks[i].language) == wl) i,
    ];
    if (same.length == 1) return same.first;
  }
  return null;
}

/// 路径的最后一段（本地路径、WebDAV / SMB 地址都行），网址里的转义解开。
String moPathName(String path) {
  final s = path.replaceAll('\\', '/');
  var name = s.substring(s.lastIndexOf('/') + 1);
  final q = name.indexOf('?');
  if (q >= 0) name = name.substring(0, q);
  try {
    name = Uri.decodeComponent(name);
  } catch (_) {}
  return name;
}

String _stem(String name) {
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

/// 外挂字幕的后缀：字幕文件名以视频文件名（去掉扩展名）开头时，是后面那一截（`X - 01.sc.ass` → `.sc.ass`）；
/// 不是时取字幕名最后两段（`简体.ass` → `.ass`，`chs.sc.ass` → `.sc.ass`）。不分大小写。
String moSubtitleSuffix(String videoPath, String subtitlePath) {
  final video = _stem(moPathName(videoPath)).toLowerCase();
  final sub = moPathName(subtitlePath).toLowerCase();
  if (video.isNotEmpty && sub.startsWith(video) && sub.length > video.length) {
    return sub.substring(video.length);
  }
  final parts = sub.split('.');
  if (parts.length >= 3) return '.${parts[parts.length - 2]}.${parts.last}';
  return parts.length == 2 ? '.${parts.last}' : sub;
}

/// 下一集的外挂字幕候选里找后缀一样的那一个；没有返回 null。
String? moMatchExternalSuffix(String videoPath, String suffix, Iterable<String> candidates) {
  final want = suffix.toLowerCase();
  for (final c in candidates) {
    if (moSubtitleSuffix(videoPath, c) == want) return c;
  }
  return null;
}
