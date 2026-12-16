// 外挂字幕和视频不同名时，什么情况下还算这个视频的候选（底座的「同名 / 集数
// 对得上」之外的补充规则）。本地和 WebDAV 两条通道共用。
//
// 1. 文件夹里只有一个视频：同目录、以及常见字幕子文件夹（[moIsSubtitleSubfolder]）
//    里的字幕都算它的，不管叫什么名字（字幕组的字幕包常常用作品名命名）；只有
//    两边都解析出集数、而且明显不是同一集时不算。
// 2. 文件夹里有好几个视频：字幕解析出的集数正好对上唯一一个视频，而且作品名
//    不矛盾（两边都解析出作品名时至少有一个词相同），才算候选；拿不准就不算。
//
// 原有的语言优先级（简体 > 无标记 > 繁体，语言先于格式）、只显示一遍、按视频
// 记住选择都在底座和 mo_subtitle_priority.dart 里，这里不碰。

import 'package:nipaplay/moduo/media/mo_release_name.dart';

/// 放外挂字幕的子文件夹名（大小写不敏感）。和视频同名（去掉扩展名）的子文件夹也算。
const Set<String> moSubtitleSubfolderNames = <String>{
  'subs',
  'sub',
  'subtitle',
  'subtitles',
  'subtitles & fonts',
  'subs & fonts',
  'sc',
  'tc',
  'chs',
  'cht',
  'ass',
  'srt',
  '字幕',
  '外挂字幕',
  '简体',
  '繁体',
  '繁體',
  '简中',
  '繁中',
  '简日',
  '繁日',
  '中文字幕',
};

/// 子文件夹 [folderName] 是不是放 [videoFileName] 的字幕的。
bool moIsSubtitleSubfolder(String folderName, String videoFileName) {
  final name = folderName.trim().toLowerCase();
  if (name.isEmpty) return false;
  if (moSubtitleSubfolderNames.contains(name)) return true;
  final dot = videoFileName.lastIndexOf('.');
  final stem = (dot > 0 ? videoFileName.substring(0, dot) : videoFileName)
      .trim()
      .toLowerCase();
  return stem.isNotEmpty && name == stem;
}

/// 补充规则：不同名的字幕 [subtitleFileName] 算不算视频 [videoFileName] 的候选。
/// [folderVideoNames] 是视频所在文件夹里所有视频的文件名（包括它自己）。
bool moExtraSubtitleMatch({
  required String videoFileName,
  required String subtitleFileName,
  required List<String> folderVideoNames,
}) {
  final videos = folderVideoNames.isEmpty ? <String>[videoFileName] : folderVideoNames;
  final subtitle = MoReleaseName.parse(subtitleFileName);
  if (videos.length == 1) {
    // 只有一个视频：不管叫什么都算，除非两边都解析出集数而且明显不是同一集
    // （`Show.02.srt` 不算 `Show.01.mkv` 的）。
    final video = MoReleaseName.parse(videoFileName);
    if (video.episode != null && subtitle.episode != null) {
      return _sameEpisode(video, subtitle);
    }
    return true;
  }
  if (subtitle.episode == null) return false;
  String norm(String s) => s.trim().toLowerCase();
  final matching = <String>[
    for (final v in videos)
      if (_sameEpisode(MoReleaseName.parse(v), subtitle)) v,
  ];
  if (matching.length != 1) return false;
  if (norm(matching.single) != norm(videoFileName)) return false;
  final video = MoReleaseName.parse(videoFileName);
  return !_titlesContradict(video.title, subtitle.title);
}

/// 视频文件名里能用来匹配字幕的集数（`49`）；解析不出（或不是正片）时 null。
/// 底座原来从文件名里挑一个两位数，会把 `10Bit` 当成第 10 集。
String? moEpisodeNumberForSubtitleMatch(String videoFileName) {
  final r = MoReleaseName.parse(videoFileName);
  final e = r.episode;
  if (e == null || r.kind != MoReleaseKind.episode) return null;
  return moFormatEpisodeNumber(e);
}

bool _sameEpisode(MoReleaseName video, MoReleaseName subtitle) {
  if (video.episode == null || video.episode != subtitle.episode) return false;
  final vk = video.kind ?? MoReleaseKind.episode;
  final sk = subtitle.kind ?? MoReleaseKind.episode;
  if (vk != sk) return false;
  if (video.season != null && subtitle.season != null && video.season != subtitle.season) {
    return false;
  }
  if (video.episodeEnd != subtitle.episodeEnd) return false;
  return true;
}

bool _titlesContradict(String? a, String? b) {
  if (a == null || b == null) return false;
  final ta = _titleTokens(a);
  final tb = _titleTokens(b);
  if (ta.isEmpty || tb.isEmpty) return false;
  return ta.intersection(tb).isEmpty;
}

Set<String> _titleTokens(String title) {
  final lower = title.toLowerCase();
  final tokens = <String>{};
  for (final m in RegExp(r'[a-z0-9]+').allMatches(lower)) {
    final t = m[0]!;
    if (t.length >= 2 && !const {'no', 'the', 'of', 'to', 'wa', 'ga', 'ni'}.contains(t)) {
      tokens.add(t);
    }
  }
  // 中日文按两个字一组比，常见的作品名简繁写法也能有交集。
  final cjk = RegExp(r'[぀-ヿ一-鿿]+').allMatches(lower);
  for (final m in cjk) {
    final s = m[0]!;
    if (s.length == 1) {
      tokens.add(s);
      continue;
    }
    for (var i = 0; i + 1 < s.length; i++) {
      tokens.add(s.substring(i, i + 2));
    }
  }
  return tokens;
}
