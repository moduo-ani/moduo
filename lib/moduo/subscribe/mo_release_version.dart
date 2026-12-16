import 'dart:convert';

import 'package:nipaplay/moduo/media/mo_release_name.dart';

/// 同一集的「版本」（作者旧项目的「版本签名 + 版本偏好 + 有歧义就停」）：
/// 编码和位深、简繁、字幕封装。不含分辨率（分辨率是规则里
/// 单独的一项）和修正版号（v2 是同一个版本重发）。纯 Dart。

/// 简繁。
enum MoScript {
  chs('简体'),
  cht('繁体'),
  both('简繁');

  const MoScript(this.label);
  final String label;
}

/// 字幕封装。
enum MoSubPack {
  soft('内封'),
  hard('内嵌'),
  external('外挂');

  const MoSubPack(this.label);
  final String label;
}

/// 从字幕标记里认简繁（`简繁内封`、`CHS&CHT`、`简日双语`、`BIG5`）。认不出时 null。
MoScript? moScriptOfTags(List<String> tagList) {
  final tags = tagList.join(' ');
  final upper = tags.toUpperCase();
  final hasChs = tags.contains('简') || RegExp(r'(?<![A-Z])(?:CHS|GB|SC)(?![A-Z])').hasMatch(upper);
  final hasCht = tags.contains('繁') || RegExp(r'(?<![A-Z])(?:CHT|BIG5|TC)(?![A-Z])').hasMatch(upper);
  if (hasChs && hasCht) return MoScript.both;
  if (hasChs) return MoScript.chs;
  if (hasCht) return MoScript.cht;
  return null;
}

/// 一个发布的版本签名：哪一项标题里没写就是 null。
class MoVersionSig {
  const MoVersionSig({this.codec, this.bitDepth, this.script, this.pack});

  /// `HEVC` / `AVC` / `AV1` …
  final String? codec;
  final int? bitDepth;
  final MoScript? script;
  final MoSubPack? pack;

  bool get isEmpty => codec == null && bitDepth == null && script == null && pack == null;

  /// 比较用的键（同一个键算同一个版本）。
  String get key => '${codec ?? ''}|${bitDepth ?? ''}|${script?.name ?? ''}|${pack?.name ?? ''}';

  /// 给人看的：「HEVC 10bit · 简繁内封」「AVC 8bit · 简体内嵌」；什么都没写时空串。
  String get label {
    final video = [if (codec != null) codec!, if (bitDepth != null) '${bitDepth}bit'].join(' ');
    final subs = '${script?.label ?? ''}${pack?.label ?? ''}';
    return [if (video.isNotEmpty) video, if (subs.isNotEmpty) subs].join(' · ');
  }

  /// 两个版本有没有一项都写了、而且不一样（比如一个 HEVC 一个 AVC）。没写的那一项不算不一样：
  /// 「什么都没写」和「简繁」可能是同一个版本。
  bool conflicts(MoVersionSig o) =>
      (codec != null && o.codec != null && codec!.toUpperCase() != o.codec!.toUpperCase()) ||
      (bitDepth != null && o.bitDepth != null && bitDepth != o.bitDepth) ||
      (script != null && o.script != null && script != o.script) ||
      (pack != null && o.pack != null && pack != o.pack);

  /// 编码那一项给人看的写法（「HEVC 10bit」「AVC」）；没写时 null。
  String? get codecLabel {
    final v = [if (codec != null) codec!, if (bitDepth != null) '${bitDepth}bit'].join(' ');
    return v.isEmpty ? null : v;
  }

  static MoVersionSig of(MoReleaseName r) {
    final tags = r.subtitleTags.join(' ');
    final script = moScriptOfTags(r.subtitleTags);
    final pack = tags.contains('内封') || tags.contains('內封')
        ? MoSubPack.soft
        : tags.contains('内嵌') || tags.contains('內嵌')
            ? MoSubPack.hard
            : tags.contains('外挂')
                ? MoSubPack.external
                : null;
    return MoVersionSig(codec: r.videoCodec, bitDepth: r.bitDepth, script: script, pack: pack);
  }
}

/// 订阅规则里的版本偏好：每一项空着就是「不限」。
class MoVersionPrefs {
  const MoVersionPrefs({this.codec, this.bitDepth, this.script, this.pack});

  final String? codec;
  final int? bitDepth;
  final MoScript? script;
  final MoSubPack? pack;

  static const none = MoVersionPrefs();

  bool get isEmpty => codec == null && bitDepth == null && script == null && pack == null;

  /// 和这个版本冲突的那一项（`codec` / `bitDepth` / `script` / `pack`）；不冲突时 null。标题里没写
  /// 的那一项不算冲突（不知道就不排除）。
  String? conflict(MoVersionSig s) {
    if (codec != null && s.codec != null && s.codec!.toUpperCase() != codec!.toUpperCase()) return 'codec';
    if (bitDepth != null && s.bitDepth != null && s.bitDepth != bitDepth) return 'bitDepth';
    if (script != null && s.script != null && s.script != script) return 'script';
    if (pack != null && s.pack != null && s.pack != pack) return 'pack';
    return null;
  }

  /// 编码那一项给人看的写法；不限时 null。
  String? get codecLabel {
    final v = [if (codec != null) codec!, if (bitDepth != null) '${bitDepth}bit'].join(' ');
    return v.isEmpty ? null : v;
  }

  /// 从「HEVC 10bit」这种写法拆成编码和位深。
  static ({String? codec, int? bitDepth}) parseCodecLabel(String? label) {
    if (label == null || label.trim().isEmpty) return (codec: null, bitDepth: null);
    final m = RegExp(r'^(\S+)(?:\s+(\d+)bit)?$').firstMatch(label.trim());
    if (m == null) return (codec: label.trim(), bitDepth: null);
    return (codec: m[1], bitDepth: m[2] == null ? null : int.parse(m[2]!));
  }

  /// 照着一个版本写偏好（用户在「需要你挑」里挑了一个，顺手写进规则）。
  static MoVersionPrefs fromSig(MoVersionSig s) =>
      MoVersionPrefs(codec: s.codec, bitDepth: s.bitDepth, script: s.script, pack: s.pack);

  MoVersionPrefs copyWith({String? codec, int? bitDepth, MoScript? script, MoSubPack? pack, bool clearCodec = false,
          bool clearBitDepth = false, bool clearScript = false, bool clearPack = false}) =>
      MoVersionPrefs(
        codec: clearCodec ? null : codec ?? this.codec,
        bitDepth: clearBitDepth ? null : bitDepth ?? this.bitDepth,
        script: clearScript ? null : script ?? this.script,
        pack: clearPack ? null : pack ?? this.pack,
      );

  String toJson() => isEmpty
      ? ''
      : jsonEncode({
          if (codec != null) 'codec': codec,
          if (bitDepth != null) 'bit': bitDepth,
          if (script != null) 'script': script!.name,
          if (pack != null) 'pack': pack!.name,
        });

  static MoVersionPrefs fromJson(Object? v) {
    if (v is! String || v.isEmpty) return none;
    try {
      final j = jsonDecode(v) as Map;
      return MoVersionPrefs(
        codec: j['codec'] as String?,
        bitDepth: (j['bit'] as num?)?.toInt(),
        script: MoScript.values.where((x) => x.name == j['script']).firstOrNull,
        pack: MoSubPack.values.where((x) => x.name == j['pack']).firstOrNull,
      );
    } catch (_) {
      return none;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is MoVersionPrefs && other.codec == codec && other.bitDepth == bitDepth && other.script == script && other.pack == pack;

  @override
  int get hashCode => Object.hash(codec, bitDepth, script, pack);
}
