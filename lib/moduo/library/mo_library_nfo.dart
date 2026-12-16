import 'dart:convert';

import 'package:xml/xml.dart';

/// 片库记录第一步「读」：番剧文件夹里 `tvshow.nfo`（Kodi 格式）和文件夹名里写的
/// 条目号。这里只管解析，接进扫描和识别在别处；可选的写入在 `mo_library_nfo_writer.dart`。
///
/// 认的写法：
/// - NFO：`<bangumiid>123</bangumiid>`（Jellyfin 的 NFO 保存器配 Bangumi 插件写的样子）、
///   `<uniqueid type="bangumi">123</uniqueid>`（dantalian 等）；TMDB 号 `<tmdbid>`、`<uniqueid type="tmdb">`；
///   标题 `<title>`、`<originaltitle>`。
/// - 文件夹名：`[bangumi-123]`、`[bangumi=123]`，括号也可以是 `{}`、`()`（jellyfin-plugin-bangumi 的写法），
///   不分大小写。
///
/// NFO 写坏了也尽量读：XML 解析不了时按标签逐个找（Kodi 允许 XML 后面再跟一行链接）。

/// 番剧文件夹里认的 NFO 文件名。
const String moTvShowNfoName = 'tvshow.nfo';

/// 太大的不读（正常的 tvshow.nfo 几 KB，带演员表的也就几十 KB）。
const int moNfoMaxBytes = 512 * 1024;

/// 摩多写的 `tvshow.nfo` 里的那一行。有它，摩多才会更新这个文件；删掉它，摩多就不再动。
const String moModuoNfoMark = 'Written by Moduo';

/// 这个 NFO 是不是摩多写的（看前 4 KB 里有没有 [moModuoNfoMark]）。
bool moIsModuoNfo(List<int> bytes) {
  final head = bytes.length > 4096 ? bytes.sublist(0, 4096) : bytes;
  return utf8.decode(head, allowMalformed: true).contains(moModuoNfoMark);
}

/// 一个 tvshow.nfo 里读到的东西。
class MoNfoInfo {
  const MoNfoInfo({this.bangumiId, this.tmdbId, this.title, this.originalTitle});

  /// Bangumi 条目号。
  final int? bangumiId;

  /// TMDB 的剧集号（没有 Bangumi 号时，摩多先用标题去识别；TMDB 到 Bangumi 的对应等摩多服务）。
  final int? tmdbId;
  final String? title;
  final String? originalTitle;

  bool get isEmpty => bangumiId == null && tmdbId == null && (title ?? '').isEmpty && (originalTitle ?? '').isEmpty;

  /// 拿去识别用的标题：先标题、再原标题，去重、去空。
  List<String> get searchTitles => <String>{
        for (final t in <String?>[title, originalTitle])
          if (t != null && t.trim().isNotEmpty) t.trim(),
      }.toList();

  @override
  String toString() => 'MoNfoInfo(bangumi: $bangumiId, tmdb: $tmdbId, title: $title, original: $originalTitle)';
}

/// 文件夹名里的 Bangumi 条目号：`[bangumi-123]`、`{bangumi=123}`、`(Bangumi-123)`……没有返回 null。
/// 只认最后一段（传整条路径也行）；括号要成对，号是正整数。
int? moBangumiIdInFolderName(String folder) {
  final name = folder.replaceAll('\\', '/').split('/').lastWhere((s) => s.isNotEmpty, orElse: () => '');
  for (final m in _folderIdPattern.allMatches(name)) {
    final open = m.group(1)!, close = m.group(3)!;
    if (_pairs[open] != close) continue;
    final id = int.tryParse(m.group(2)!);
    if (id != null && id > 0) return id;
  }
  return null;
}

final RegExp _folderIdPattern = RegExp(r'([\[\{\(])\s*bangumi\s*[-=]\s*(\d{1,9})\s*([\]\}\)])', caseSensitive: false);
const Map<String, String> _pairs = <String, String>{'[': ']', '{': '}', '(': ')'};

/// 读文件的字节：UTF-8（带不带 BOM 都行）、UTF-16（带 BOM）。太大或读不出返回 null。
MoNfoInfo? moParseTvShowNfoBytes(List<int> bytes) {
  if (bytes.isEmpty || bytes.length > moNfoMaxBytes) return null;
  String text;
  if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
    text = _utf16(bytes.sublist(2), little: true);
  } else if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
    text = _utf16(bytes.sublist(2), little: false);
  } else {
    final start = bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF ? 3 : 0;
    text = utf8.decode(bytes.sublist(start), allowMalformed: true);
  }
  return moParseTvShowNfo(text);
}

String _utf16(List<int> b, {required bool little}) {
  final units = <int>[
    for (var i = 0; i + 1 < b.length; i += 2) little ? b[i] | (b[i + 1] << 8) : (b[i] << 8) | b[i + 1],
  ];
  return String.fromCharCodes(units);
}

/// 解析 tvshow.nfo 的文本。什么都没读到返回 null。
MoNfoInfo? moParseTvShowNfo(String text) {
  final body = text.startsWith('\uFEFF') ? text.substring(1) : text;
  final info = _parseXml(body) ?? _parseLoose(body);
  return info == null || info.isEmpty ? null : info;
}

MoNfoInfo? _parseXml(String text) {
  // 只取 <tvshow>…</tvshow> 这一段：后面跟的链接、前面的杂物不影响
  final start = text.indexOf(RegExp(r'<tvshow[\s>]', caseSensitive: false));
  final end = text.toLowerCase().lastIndexOf('</tvshow>');
  if (start < 0 || end < start) return null;
  final XmlElement root;
  try {
    root = XmlDocument.parse(text.substring(start, end + '</tvshow>'.length)).rootElement;
  } catch (_) {
    return null;
  }
  String? child(String name) {
    for (final e in root.childElements) {
      if (e.name.local.toLowerCase() == name) {
        final v = e.innerText.trim();
        if (v.isNotEmpty) return v;
      }
    }
    return null;
  }

  String? unique(String type) {
    for (final e in root.childElements) {
      if (e.name.local.toLowerCase() != 'uniqueid') continue;
      if ((e.getAttribute('type') ?? '').trim().toLowerCase() != type) continue;
      final v = e.innerText.trim();
      if (v.isNotEmpty) return v;
    }
    return null;
  }

  return MoNfoInfo(
    bangumiId: _id(child('bangumiid')) ?? _id(unique('bangumi')),
    tmdbId: _id(child('tmdbid')) ?? _id(unique('tmdb')),
    title: child('title'),
    originalTitle: child('originaltitle'),
  );
}

/// XML 解析不了时：按标签逐个找（只认 <tvshow> 里第一层常见的几个）。
MoNfoInfo? _parseLoose(String text) {
  if (!text.toLowerCase().contains('<tvshow')) return null;
  String? tag(String name) {
    final m = RegExp('<$name(?:\\s[^>]*)?>\\s*(?:<!\\[CDATA\\[)?(.*?)(?:\\]\\]>)?\\s*</$name>',
            caseSensitive: false, dotAll: true)
        .firstMatch(text);
    final v = m == null ? null : _unescape(m.group(1)!.trim());
    return v == null || v.isEmpty ? null : v;
  }

  String? unique(String type) {
    for (final m in RegExp(r'<uniqueid\b([^>]*)>\s*(.*?)\s*</uniqueid>', caseSensitive: false, dotAll: true)
        .allMatches(text)) {
      final t = RegExp('type\\s*=\\s*["\']\\s*([^"\']*?)\\s*["\']', caseSensitive: false).firstMatch(m.group(1)!);
      if (t != null && t.group(1)!.toLowerCase() == type && m.group(2)!.isNotEmpty) return m.group(2);
    }
    return null;
  }

  return MoNfoInfo(
    bangumiId: _id(tag('bangumiid')) ?? _id(unique('bangumi')),
    tmdbId: _id(tag('tmdbid')) ?? _id(unique('tmdb')),
    title: tag('title'),
    originalTitle: tag('originaltitle'),
  );
}

int? _id(String? s) {
  if (s == null) return null;
  final v = int.tryParse(s.trim());
  return v != null && v > 0 ? v : null;
}

String _unescape(String s) => s
    .replaceAllMapped(RegExp(r'&#(x[0-9a-fA-F]+|\d+);'), (m) {
      final g = m.group(1)!;
      final code = g.startsWith('x') || g.startsWith('X') ? int.tryParse(g.substring(1), radix: 16) : int.tryParse(g);
      return code == null ? m.group(0)! : String.fromCharCode(code);
    })
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');
