// 没识别出番剧的视频，界面上怎么写名字。
//
// 所有地方（播放层标题条、「正在播放」卡片、首页卡片、下一集提示卡、选集面板、
// 观看记录）都从 [MoMediaDisplayName] 取，以后改规则只改这里。
//
// 一个名字分两段：
// - 作品名：识别出的番名 → 文件名里解析出的作品名 → 所在文件夹的名字（规则见
//   [moFolderWorkTitle]）→ 去掉扩展名的文件名；
// - 集：正片「第 49 集」，特典照标记写「OVA 2」「NCOP」「剧场版」；解析不出就不写。
// 完整文件名（带扩展名）放 tooltip。

import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/player/mo_media_title.dart';

class MoMediaDisplayName {
  const MoMediaDisplayName({
    required this.work,
    required this.fileName,
    this.episode,
    this.release,
    this.recognized = false,
    this.sourceLabel = '',
    this.folderLabel = '',
    this.episodeTitle,
  });

  /// 摩多媒体库识别出的名字：传入播放路径，返回 Bangumi 的番名和集名，
  /// 没识别出时返回 null。由外框启动时装上（`MoLibraryNames.install`）；纯 Dart，
  /// 测试里可以换掉。
  ///
  /// [episodeNumber] 是条目里的集号（第三季的第 2 集是 2，不是文件名里的 50），对不上集时 null。
  static ({String work, String? episodeTitle, double? episodeNumber})? Function(String path)? recognizedLookup;

  /// 连接名查询：传入 `webdav://连接/…` 这类路径，返回连接的名字（没起名字时
  /// 返回 null）。由外框在启动时设上；测试里可以换掉。
  static String? Function(String path)? connectionNameOf;

  /// 主文字：作品名（已识别时是番名）。
  final String work;

  /// 集：「第 49 集」「OVA 2」；已识别的番剧是底座给的集名。没有就是 null。
  final String? episode;

  /// 完整文件名（带扩展名），tooltip 用。地址取不出文件名时是空串。
  final String fileName;

  /// 文件名解析结果；已识别或解析不了时可能为 null。
  final MoReleaseName? release;

  /// 已识别的番剧（或 Jellyfin / Emby / 共享媒体库这类自带剧集信息的来源）。
  final bool recognized;

  /// 来源：「本机」、连接名（「客厅 NAS」），没起名字的连接写「WebDAV」「SMB」
  /// （同一集两个版本时拿来区分）。
  final String sourceLabel;

  /// 所在文件夹清洗后的名字（区分两个版本的最后一项）。
  final String folderLabel;

  /// Bangumi 的集名（摩多媒体库识别出来的）；没有时 null。
  final String? episodeTitle;

  /// 副文字里的集：「第 49 集」，有集名时「第 49 集 · 集名」；没有集时
  /// 是集名或空串。
  String get episodeLine {
    final t = episodeTitle;
    if (t == null || t.isEmpty) return episode ?? '';
    return episode == null ? t : '$episode · $t';
  }

  /// 「作品名 第 49 集」。
  String get full => episode == null ? work : '$work $episode';

  /// 下一集提示卡的标题：有集写集（有集名时带上），没有集退回作品名。
  String get nextCardTitle => episode == null ? work : episodeLine;

  /// tooltip：完整文件名；取不到时用 [full]。
  String get tooltip => fileName.isNotEmpty ? fileName : full;

  /// 字幕组和规格（「Hanamoe Sub&KiraHouse · 1080p HEVC」）。
  String get groupAndSpec => release?.groupAndSpec ?? '';

  /// 取一个视频的名字。
  ///
  /// [animeId] 大于 0 且有番名时算已识别，照旧用番名和集名（[episodeTitle]）。
  /// Jellyfin / Emby / 共享媒体库自带剧集信息，有番名时也照旧。其余从路径解析。
  static MoMediaDisplayName of({
    required String? videoPath,
    int? animeId,
    String? animeTitle,
    String? episodeTitle,
  }) {
    final path = (videoPath ?? '').trim();
    final fileName = path.isEmpty ? '' : moMediaFileName(path);
    final source = moMediaSourceName(path);
    final title = _clean(animeTitle);
    final recognizedById = animeId != null && animeId > 0 && title != null;
    final ownMetadata = moHasOwnEpisodeMetadata(path) && title != null;
    if (recognizedById || ownMetadata) {
      final work = moLooksLikePath(title) ? moTitleFromMediaPath(title) : title;
      var episode = _clean(episodeTitle);
      if (episode != null && moLooksLikePath(episode)) {
        episode = moTitleFromMediaPath(episode);
      }
      if (episode != null && episode.toLowerCase() == work.toLowerCase()) {
        episode = null;
      }
      return MoMediaDisplayName(
        work: work,
        episode: episode,
        fileName: fileName,
        recognized: true,
        sourceLabel: source,
      );
    }
    if (path.isEmpty) {
      return MoMediaDisplayName(
        work: title ?? '',
        episode: _clean(episodeTitle),
        fileName: '',
        sourceLabel: source,
      );
    }
    final release = MoReleaseName.parse(path);
    // 摩多媒体库识别出来的番名优先；集号写条目里的，集名跟在后面。
    final library = recognizedLookup?.call(path);
    if (library != null && library.work.trim().isNotEmpty) {
      return MoMediaDisplayName(
        work: library.work.trim(),
        episode: moEpisodeLabel(release, subjectEpisode: library.episodeNumber),
        episodeTitle: library.episodeTitle,
        fileName: fileName,
        release: release,
        recognized: true,
        sourceLabel: source,
        folderLabel: dirsLabel(path),
      );
    }
    final stem = moTitleFromMediaPath(path);
    final dirs = moMediaDirectorySegments(path);
    final folderWork = moFolderWorkTitle(dirs);
    final folderLabel =
        dirs.isEmpty ? '' : moCleanFolderName(dirs.last);
    var work = release.titleWithSeason;
    // 文件夹名里有中文或日文、文件名里的作品名全是拉丁字母时，
    // 用文件夹名（字幕组常用罗马音命名）。发布组文件夹（带方括号的）不算；
    // 分类和通用名文件夹 moFolderWorkTitle 本来就不返回。
    if (work != null &&
        folderWork != null &&
        moIsLatinOnly(release.title ?? '') &&
        moHasCjk(folderWork) &&
        !_nearestFolderIsRelease(dirs)) {
      work = folderWork;
    }
    work ??= folderWork;
    if (work == null || work.isEmpty) {
      // 都取不到：去掉扩展名的文件名，集已经在里面了，不再单写。
      return MoMediaDisplayName(
        work: stem.isNotEmpty ? stem : (title ?? fileName),
        fileName: fileName,
        release: release,
        sourceLabel: source,
        folderLabel: folderLabel,
      );
    }
    return MoMediaDisplayName(
      work: work,
      episode: release.episodeLabel,
      fileName: fileName,
      release: release,
      sourceLabel: source,
      folderLabel: folderLabel,
    );
  }

  static String dirsLabel(String path) {
    final dirs = moMediaDirectorySegments(path);
    return dirs.isEmpty ? '' : moCleanFolderName(dirs.last);
  }

  /// 最近一级（跳过 Subs、SPs 这类之后）的文件夹是发布组的文件夹。
  static bool _nearestFolderIsRelease(List<String> dirs) {
    for (var i = dirs.length - 1; i >= 0; i--) {
      final name = dirs[i].trim();
      if (name.isEmpty || moIsContainerFolder(name) || moIsSeasonOnlyFolder(name)) {
        continue;
      }
      return name.contains('[') || name.contains('【');
    }
    return false;
  }

  static String? _clean(String? text) {
    final value = text?.trim() ?? '';
    if (value.isEmpty || value == 'null') return null;
    return moEpisodeWordFix(value);
  }
}

final _episodeWord = RegExp(r'第\s*(\d+(?:\.\d+)?)\s*[话話回]');

/// 集一律写「第 N 集」（数字两边有空格）：集名、观看记录里带的「第5话」「第 12 話」改过来。
String moEpisodeWordFix(String text) => text.replaceAllMapped(_episodeWord, (m) => '第 ${m[1]} 集');

/// 一个文件写成「第几集」。首页「继续观看」、媒体库、番剧页、播放器标题都从这里取：
/// 知道它是条目里的第几集（[subjectEpisode]）时写条目里的集号（第 2 集），不写文件名里的绝对集号
/// （第 50 集）；不知道时照文件名写。SP、OVA 这类特别篇，和文件名里没有集号的（剧场版）照文件名写。
String? moEpisodeLabel(MoReleaseName release, {double? subjectEpisode}) {
  final start = release.episode;
  if (subjectEpisode == null || release.kind != MoReleaseKind.episode || start == null) return release.episodeLabel;
  final end = release.episodeEnd;
  final range = end == null
      ? moFormatEpisodeNumber(subjectEpisode)
      : '${moFormatEpisodeNumber(subjectEpisode)}-${moFormatEpisodeNumber(subjectEpisode + end - start)}';
  return '第 $range 集';
}

/// 同一个列表里「作品名加集」完全一样的条目，各自加一个能区分它们的词：
/// 依次比字幕组、规格（分辨率，然后编码）、容器、来源、文件夹名，
/// 取第一个不同的；都一样就不加。不重复的条目对应空串。返回的列表和 [names] 一一对应。
List<String> moDisambiguators(List<MoMediaDisplayName> names) {
  final result = List<String>.filled(names.length, '');
  final byFull = <String, List<int>>{};
  for (var i = 0; i < names.length; i++) {
    byFull.putIfAbsent(names[i].full, () => <int>[]).add(i);
  }
  for (final indices in byFull.values) {
    if (indices.length < 2) continue;
    final criteria = <String Function(MoMediaDisplayName)>[
      (n) => n.release?.groups.join('&') ?? '',
      (n) => n.release?.resolution ?? '',
      (n) => n.release?.videoCodec ?? '',
      (n) => (n.release?.extension ?? '').toUpperCase(),
      (n) => n.sourceLabel,
      (n) => n.folderLabel,
    ];
    String Function(MoMediaDisplayName)? pick;
    // 先找每条都有值、而且两两不同的那一项；没有就找不全一样的那一项。
    for (final c in criteria) {
      final values = indices.map((i) => c(names[i])).toList();
      if (values.every((v) => v.isNotEmpty) && values.toSet().length == values.length) {
        pick = c;
        break;
      }
    }
    if (pick == null) {
      for (final c in criteria) {
        final values = indices.map((i) => c(names[i])).toSet();
        if (values.length > 1) {
          pick = c;
          break;
        }
      }
    }
    if (pick == null) continue;
    for (final i in indices) {
      result[i] = pick(names[i]);
    }
  }
  return result;
}

/// Jellyfin / Emby / 共享媒体库：服务端自带剧集信息，名字不从文件名解析。
bool moHasOwnEpisodeMetadata(String path) {
  final lower = path.trim().toLowerCase();
  if (lower.startsWith('jellyfin://') || lower.startsWith('emby://')) return true;
  if (!lower.startsWith('http://') && !lower.startsWith('https://')) return false;
  return lower.contains('/api/media/local/share/episodes/') ||
      lower.contains('/api/media/local/share/animes/') ||
      lower.contains('/api/media/local/share/stream');
}

/// 区分两个版本时写的来源：本机写「本机」；Windows 共享、WebDAV、SMB 写起过的名字或主机，
/// 查不到才写类型。
String moMediaSourceName(String path) {
  final type = moMediaSourceLabel(path);
  if (type == 'WebDAV' || type == 'SMB' || type == moPeerSourceLabel || type == '本机') {
    final name = MoMediaDisplayName.connectionNameOf?.call(path)?.trim() ?? '';
    if (name.isNotEmpty) return name;
  }
  return type;
}

/// 文字里有没有中文、日文假名（或韩文）。
bool moHasCjk(String text) =>
    RegExp(r'[\u3040-\u30ff\u3400-\u9fff\uf900-\ufaff\uac00-\ud7af]').hasMatch(text);

/// 作品名全是拉丁字母（有字母，没有中日韩文字）。
bool moIsLatinOnly(String text) =>
    RegExp(r'[A-Za-z]').hasMatch(text) && !moHasCjk(text);

/// 另一台电脑上的摩多，没有名字时这么写。
const String moPeerSourceLabel = '另一台摩多';

/// 「本机」「WebDAV」「SMB」「另一台摩多」「网络」。
String moMediaSourceLabel(String path) {
  final lower = path.trim().toLowerCase();
  if (lower.isEmpty) return '';
  if (lower.startsWith('webdav://') || lower.startsWith('dav://')) return 'WebDAV';
  if (lower.startsWith('smb://')) return 'SMB';
  if (lower.startsWith('moduo://')) return moPeerSourceLabel;
  if (lower.contains('/webdav/stream')) return 'WebDAV';
  if (lower.contains('/smb/stream')) return 'SMB';
  if (lower.startsWith('jellyfin://')) return 'Jellyfin';
  if (lower.startsWith('emby://')) return 'Emby';
  if (RegExp(r'^[a-z][a-z0-9+.-]*://').hasMatch(lower) && !lower.startsWith('file://')) {
    return '网络';
  }
  return '本机';
}

/// 路径或地址里文件所在的各级文件夹名（从上到下，解开百分号编码，不含盘符、
/// 主机名和文件名）。代理地址（`…/stream?path=…`）取 `path` 参数。
List<String> moMediaDirectorySegments(String pathOrUrl) {
  var value = pathOrUrl.trim();
  if (value.isEmpty) return const <String>[];
  final uri = Uri.tryParse(value);
  final hasScheme = uri != null && uri.hasScheme && uri.scheme.length > 1;
  List<String> segments;
  if (hasScheme && uri.scheme.toLowerCase() != 'file') {
    final queryPath = uri.queryParameters['path'];
    if (queryPath != null && queryPath.trim().isNotEmpty) {
      segments = queryPath.replaceAll('\\', '/').split('/');
    } else {
      segments = uri.pathSegments.toList();
    }
  } else {
    if (hasScheme) {
      try {
        value = uri.toFilePath(windows: true);
      } catch (_) {}
    }
    segments = value.replaceAll('\\', '/').split('/');
  }
  segments = segments
      .map((s) {
        if (!s.contains('%')) return s;
        try {
          return Uri.decodeComponent(s);
        } catch (_) {
          return s;
        }
      })
      .where((s) => s.trim().isNotEmpty)
      .toList();
  if (segments.isEmpty) return const <String>[];
  segments.removeLast(); // 文件名
  if (segments.isNotEmpty && RegExp(r'^[A-Za-z]:$').hasMatch(segments.first)) {
    segments.removeAt(0);
  }
  return segments;
}

// ======================================================================
// 文件夹取作品名
// ======================================================================

/// 文件名里没有作品名时（`01.mkv`），从所在文件夹取。[dirs] 是从上到下的各级
/// 文件夹名，从最近的一级往上看：
/// - 「年份季度」这类分类文件夹（`2026年10月TV`、`1995年TV`、`2013年剧场版`、
///   `BD`、`连载中.做种`）：到了这一级说明已经在番剧文件夹之上，停下，取不到；
/// - 放特典、字体、字幕的子文件夹（`SPs`、`Fonts`、`Subs`）：跳过，往上一级；
/// - 只是季的标记（`Season 2`、`S02`、`第二季`）：记下来往上一级，写成
///   「上一级文件夹名 Season 2」；
/// - 去掉 `10月-`、`2013年11月9日-` 这样的日期前缀；
/// - 发布组的文件夹（`[ACG-Studio] … [Ma10p_1080p]`）按文件名同样的办法解析。
/// 其余原样用，不清洗。
String? moFolderWorkTitle(List<String> dirs) {
  String? seasonSuffix;
  var looked = 0;
  for (var i = dirs.length - 1; i >= 0 && looked < 4; i--, looked++) {
    final raw = dirs[i].trim();
    if (raw.isEmpty) continue;
    if (moIsCategoryFolder(raw)) return null;
    if (moIsContainerFolder(raw)) continue;
    if (moIsSeasonOnlyFolder(raw)) {
      seasonSuffix ??= moSeasonOnlyFolderLabel(raw);
      continue;
    }
    var name = moStripFolderDatePrefix(raw);
    if (name.contains('[') || name.contains('【')) {
      final parsed = MoReleaseName.parseFolderName(name);
      final parsedTitle = parsed.titleWithSeason;
      if (parsedTitle != null && parsedTitle.isNotEmpty) name = parsedTitle;
    }
    if (name.isEmpty) continue;
    return seasonSuffix == null ? name : '$name $seasonSuffix';
  }
  return null;
}

final List<RegExp> _categoryFolderPatterns = <RegExp>[
  RegExp(r'^\d{4}\s*年(\s*\d{1,2}\s*月)?(\s*\d{1,2}\s*日)?\s*(TV|TV动画|剧场版|劇場版|电影|OVA|OAD|新番|番剧|番組|动画|动漫|BD|WEB|SP)?$',
      caseSensitive: false),
  RegExp(r'^(19|20)\d{2}(\s*[-._]\s*\d{1,2})?$'),
  RegExp(r'^((19|20)\d{2}\s*年?\s*)?(春|夏|秋|冬|1月|4月|7月|10月)季?(番|新番|番剧)?$'),
  RegExp(r'^\d{1,2}\s*月(新番|番)?$'),
  RegExp(
      r'^(TV|BD|BDRip|DVD|WEB|剧场版|劇場版|电影|Movies?|Films?|动画|动漫|番剧|新番|旧番|老番|连载|连载中|完结|已完结|完结番|Anime|Animes|Animation|Downloads?|下载|Videos?|视频|媒体|Media|Bangumi|番组|追番|做种|Seeding|Torrents?|Library|媒体库)$',
      caseSensitive: false),
  RegExp(r'做种|^连载中'),
];

/// 「年份季度」这类分类文件夹。
bool moIsCategoryFolder(String name) {
  final value = name.trim();
  if (RegExp(r'^[A-Za-z]:$').hasMatch(value)) return true;
  return _categoryFolderPatterns.any((p) => p.hasMatch(value));
}

/// 放特典、字体、字幕的子文件夹。
bool moIsContainerFolder(String name) => RegExp(
        r'^(SPs?|Specials?|Extras?|Bonus|特典|映像特典|CDs?|Scans?|Fonts?|字体|Subs?|Subtitles?|字幕|NC|NCOP|NCED|Menus?|PVs?|CMs?|OVAs?|OADs?|Samples?)$',
        caseSensitive: false)
    .hasMatch(name.trim());

final RegExp _seasonOnlyFolder = RegExp(
    r'^(Season\s*\d{1,2}|S\d{1,2}|\d{1,2}(st|nd|rd|th)\s*Season|第\s*[0-9一二三四五六七八九十]+\s*[季期部])$',
    caseSensitive: false);

/// 文件夹名只是季的标记。去掉季以后只剩数字和符号的也算（`2 第三季`：作品名
/// 里的 `/` 把「乱马1/2 第三季」拆成了两层文件夹）。
bool moIsSeasonOnlyFolder(String name) {
  final value = name.trim();
  if (_seasonOnlyFolder.hasMatch(value)) return true;
  if (value.isEmpty || value.contains('[') || value.contains('【')) return false;
  final parsed = MoReleaseName.parseFolderName(value);
  return parsed.season != null && parsed.title == null;
}

/// 只是季的文件夹名接在作品名后面时的写法：原样，去掉季以后还剩别的字时只取
/// 季的原样写法（`2 第三季` → `第三季`）。
String moSeasonOnlyFolderLabel(String name) {
  final value = name.trim();
  if (_seasonOnlyFolder.hasMatch(value)) return value;
  return MoReleaseName.parseFolderName(value).seasonLabel ?? value;
}

/// 首页文件夹卡的标题（清洗后的名字）：去掉日期前缀；发布组的
/// 文件夹取解析出的作品名；分类文件夹和其余照原样。
String moCleanFolderName(String name) {
  final raw = name.trim();
  if (raw.isEmpty || moIsCategoryFolder(raw)) return raw;
  var value = moStripFolderDatePrefix(raw);
  if (value.contains('[') || value.contains('【')) {
    final parsed = MoReleaseName.parseFolderName(value).titleWithSeason;
    if (parsed != null && parsed.isNotEmpty) value = parsed;
  }
  return value.isEmpty ? raw : value;
}

/// 去掉 `10月-`、`2013年11月9日-`、`2026-10-04 ` 这样的日期前缀。后面得跟分隔符，
/// 免得把作品名开头的数字切掉。
String moStripFolderDatePrefix(String name) {
  final value = name.trim();
  final m = RegExp(
          r'^(?:\d{4}\s*年\s*\d{1,2}\s*月\s*\d{1,2}\s*[日月]|\d{4}\s*年\s*\d{1,2}\s*月|\d{1,2}\s*月|(?:19|20)\d{2}[-.]\d{1,2}[-.]\d{1,2}|\d{4}\s*年)\s*[-_—–·・\s]+\s*(?=\S)')
      .firstMatch(value);
  if (m == null) return value;
  final rest = value.substring(m.end).trim();
  return rest.isEmpty ? value : rest;
}
