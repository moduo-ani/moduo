import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/utils/media_identity_resolver.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 每个视频各自记住的播放偏好：音轨、字幕选择、字幕偏移。
///
/// **存在哪**：`shared_preferences.json` 里的一个键 `moduo_video_prefs`，值是
/// JSON：`{"v":1,"items":{"<视频标识>":{...}}}`。最多记 [maxEntries] 个视频，
/// 超出时丢掉最久没用的。
///
/// **视频标识**：沿用底座的 `MediaIdentityResolver.forPath`——本地文件是规范化
/// 后的绝对路径（Windows 下转小写）；WebDAV 是「连接 id + 相对路径」；SMB 同理；
/// 其他 http(s) 地址是「协议、主机、端口 + 路径和排序后的查询串」。都不含用户名
/// 和密码。Emby / Jellyfin 有自己的偏好存储，这里不记（[isManagedElsewhere]）。
///
/// 每个视频的条目：
/// - `a`：音轨 `{i: 序号, t: 标题, l: 语言}`；
/// - `s`：字幕 `{k: off|embedded|external, i: 内封序号, t: 标题, l: 语言, p: 外挂路径}`；
/// - `d`：内核字幕偏移（秒，ASS 和内封字幕）；`sd`：叠层字幕偏移（秒，SRT/VTT）；
/// - `u`：最后一次写入的时间（毫秒），用来淘汰。
class MoVideoPrefs {
  MoVideoPrefs({String Function(String path)? keyOf})
      : _keyOf = keyOf ?? MediaIdentityResolver.forPath;

  static final MoVideoPrefs instance = MoVideoPrefs();

  static const String storageKey = 'moduo_video_prefs';
  static const int maxEntries = 500;

  final String Function(String path) _keyOf;

  /// Emby / Jellyfin 的音轨字幕偏好由底座的媒体服务器偏好存储管理。
  static bool isManagedElsewhere(String path) =>
      path.startsWith('emby://') || path.startsWith('jellyfin://');

  String? keyFor(String? path) {
    if (path == null || path.trim().isEmpty) return null;
    if (isManagedElsewhere(path)) return null;
    try {
      return _keyOf(path);
    } catch (e) {
      debugPrint('[MoVideoPrefs] 计算视频标识失败: $e');
      return null;
    }
  }

  Future<MoVideoPref?> load(String? path) async {
    final key = keyFor(path);
    if (key == null) return null;
    final items = await _readAll();
    final raw = items[key];
    if (raw is! Map) return null;
    return MoVideoPref.fromJson(Map<String, dynamic>.from(raw));
  }

  /// 读出当前条目，交给 [update] 改，再写回。
  Future<void> edit(
    String? path,
    MoVideoPref Function(MoVideoPref current) update,
  ) async {
    final key = keyFor(path);
    if (key == null) return;
    final prefs = await SharedPreferences.getInstance();
    final items = _decode(prefs.getString(storageKey));
    final raw = items[key];
    final current = raw is Map
        ? MoVideoPref.fromJson(Map<String, dynamic>.from(raw))
        : const MoVideoPref();
    final next = update(current);
    items.remove(key);
    if (!next.isEmpty) {
      items[key] = next
          .copyWith(updatedAt: DateTime.now().millisecondsSinceEpoch)
          .toJson();
    }
    _evict(items);
    await prefs.setString(storageKey, _encode(items));
  }

  Future<void> saveAudio(String? path, MoTrackPref audio) =>
      edit(path, (p) => p.copyWith(audio: audio));

  Future<void> saveSubtitle(String? path, MoSubtitlePref subtitle) =>
      edit(path, (p) => p.copyWith(subtitle: subtitle));

  Future<void> saveKernelDelay(String? path, double seconds) =>
      edit(path, (p) => p.copyWith(kernelDelay: seconds));

  Future<void> saveOverlayDelay(String? path, double seconds) =>
      edit(path, (p) => p.copyWith(overlayDelay: seconds));

  Future<Map<String, dynamic>> _readAll() async {
    final prefs = await SharedPreferences.getInstance();
    return _decode(prefs.getString(storageKey));
  }

  static Map<String, dynamic> _decode(String? raw) {
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['items'] is Map) {
        return Map<String, dynamic>.from(decoded['items'] as Map);
      }
    } catch (e) {
      debugPrint('[MoVideoPrefs] 读取失败，重新开始: $e');
    }
    return <String, dynamic>{};
  }

  static String _encode(Map<String, dynamic> items) =>
      jsonEncode(<String, dynamic>{'v': 1, 'items': items});

  static void _evict(Map<String, dynamic> items) {
    if (items.length <= maxEntries) return;
    int stamp(Object? value) =>
        value is Map && value['u'] is int ? value['u'] as int : 0;
    final keys = items.keys.toList()
      ..sort((a, b) => stamp(items[a]).compareTo(stamp(items[b])));
    for (final key in keys.take(items.length - maxEntries)) {
      items.remove(key);
    }
  }
}

/// 一条音轨（或内封字幕轨）的选择：序号，加上标题和语言用来核对。
@immutable
class MoTrackPref {
  const MoTrackPref({required this.index, this.title, this.language});

  final int index;
  final String? title;
  final String? language;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'i': index,
        if (title != null && title!.isNotEmpty) 't': title,
        if (language != null && language!.isNotEmpty) 'l': language,
      };

  static MoTrackPref? fromJson(Object? json) {
    if (json is! Map || json['i'] is! int) return null;
    return MoTrackPref(
      index: json['i'] as int,
      title: json['t'] as String?,
      language: json['l'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MoTrackPref &&
      other.index == index &&
      other.title == title &&
      other.language == language;

  @override
  int get hashCode => Object.hash(index, title, language);
}

enum MoSubtitleKind { off, embedded, external }

@immutable
class MoSubtitlePref {
  const MoSubtitlePref.off()
      : kind = MoSubtitleKind.off,
        track = null,
        path = null;

  const MoSubtitlePref.embedded(MoTrackPref this.track)
      : kind = MoSubtitleKind.embedded,
        path = null;

  const MoSubtitlePref.external(String this.path)
      : kind = MoSubtitleKind.external,
        track = null;

  final MoSubtitleKind kind;
  final MoTrackPref? track;
  final String? path;

  Map<String, dynamic> toJson() {
    switch (kind) {
      case MoSubtitleKind.off:
        return <String, dynamic>{'k': 'off'};
      case MoSubtitleKind.embedded:
        return <String, dynamic>{'k': 'embedded', ...track!.toJson()};
      case MoSubtitleKind.external:
        return <String, dynamic>{'k': 'external', 'p': path};
    }
  }

  static MoSubtitlePref? fromJson(Object? json) {
    if (json is! Map) return null;
    switch (json['k']) {
      case 'off':
        return const MoSubtitlePref.off();
      case 'embedded':
        final track = MoTrackPref.fromJson(json);
        return track == null ? null : MoSubtitlePref.embedded(track);
      case 'external':
        final path = json['p'];
        return path is String && path.isNotEmpty
            ? MoSubtitlePref.external(path)
            : null;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is MoSubtitlePref &&
      other.kind == kind &&
      other.track == track &&
      other.path == path;

  @override
  int get hashCode => Object.hash(kind, track, path);
}

@immutable
class MoVideoPref {
  const MoVideoPref({
    this.audio,
    this.subtitle,
    this.kernelDelay,
    this.overlayDelay,
    this.updatedAt,
  });

  final MoTrackPref? audio;
  final MoSubtitlePref? subtitle;
  final double? kernelDelay;
  final double? overlayDelay;
  final int? updatedAt;

  bool get isEmpty =>
      audio == null &&
      subtitle == null &&
      (kernelDelay ?? 0) == 0 &&
      (overlayDelay ?? 0) == 0;

  MoVideoPref copyWith({
    MoTrackPref? audio,
    MoSubtitlePref? subtitle,
    double? kernelDelay,
    double? overlayDelay,
    int? updatedAt,
  }) {
    return MoVideoPref(
      audio: audio ?? this.audio,
      subtitle: subtitle ?? this.subtitle,
      kernelDelay: kernelDelay ?? this.kernelDelay,
      overlayDelay: overlayDelay ?? this.overlayDelay,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        if (audio != null) 'a': audio!.toJson(),
        if (subtitle != null) 's': subtitle!.toJson(),
        if ((kernelDelay ?? 0) != 0) 'd': kernelDelay,
        if ((overlayDelay ?? 0) != 0) 'sd': overlayDelay,
        if (updatedAt != null) 'u': updatedAt,
      };

  factory MoVideoPref.fromJson(Map<String, dynamic> json) {
    double? asDouble(Object? value) => value is num ? value.toDouble() : null;
    return MoVideoPref(
      audio: MoTrackPref.fromJson(json['a']),
      subtitle: MoSubtitlePref.fromJson(json['s']),
      kernelDelay: asDouble(json['d']),
      overlayDelay: asDouble(json['sd']),
      updatedAt: json['u'] is int ? json['u'] as int : null,
    );
  }
}

/// 在轨道列表里找回记住的那一条：序号对得上且标题、语言没变就用它；否则按
/// 标题加语言找；都找不到返回 null（不乱选）。
int? moResolveTrackIndex(
  MoTrackPref pref,
  List<({String? title, String? language})> tracks,
) {
  bool sameText(String? a, String? b) =>
      (a ?? '').trim().toLowerCase() == (b ?? '').trim().toLowerCase();
  bool matches(int i) =>
      sameText(tracks[i].title, pref.title) &&
      sameText(tracks[i].language, pref.language);
  if (pref.index >= 0 && pref.index < tracks.length) {
    final hasIdentity = (pref.title ?? '').isNotEmpty ||
        (pref.language ?? '').isNotEmpty;
    if (!hasIdentity || matches(pref.index)) return pref.index;
  }
  for (var i = 0; i < tracks.length; i++) {
    if (matches(i)) return i;
  }
  return null;
}
