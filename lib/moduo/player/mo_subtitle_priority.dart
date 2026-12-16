import 'package:path/path.dart' as p;

/// 同目录有多个外挂字幕时选哪一条。
///
/// 规则：先看和视频名的匹配程度（排除不是这一集的字幕），匹配程度相同的字幕之间
/// **语言权重高于格式权重**：简体 > 没有语言后缀 > 繁体 > 其他语言；同一种语言里
/// ASS > SSA > SRT > 其他。语言后缀大小写不敏感。
///
/// 匹配程度要先去掉语言后缀再算，否则 `xxx.ass`（和视频同名）会因为「完全同名」
/// 的加分压过 `xxx.CHS.ass`。

/// 字幕语言的档次，数字越小越优先。
enum MoSubtitleLanguage {
  simplified(0),
  unspecified(1),
  traditional(2),
  other(3);

  const MoSubtitleLanguage(this.rank);

  final int rank;
}

const Set<String> _simplifiedTags = <String>{
  'chs',
  'sc',
  'gb',
  'gbk',
  'gb2312',
  'hans',
  'zh-hans',
  'zh-cn',
  'zh-sg',
  'zho-hans',
  'chi-hans',
  'cn',
  'simplified',
  '简',
  '简体',
  '简中',
  '简日',
  '简英',
  'jpsc',
  'scjp',
  'chsjp',
  'jpchs',
  'chs_jp',
  'chs&jp',
  'chs&jpn',
  'sc_jp',
  'sc&jp',
};

const Set<String> _traditionalTags = <String>{
  'cht',
  'tc',
  'big5',
  'hant',
  'zh-hant',
  'zh-tw',
  'zh-hk',
  'zh-mo',
  'zho-hant',
  'chi-hant',
  'tw',
  'hk',
  'traditional',
  '繁',
  '繁体',
  '繁體',
  '繁中',
  '繁日',
  'jptc',
  'tcjp',
  'chtjp',
  'jpcht',
  'cht_jp',
  'cht&jp',
  'cht&jpn',
  'tc_jp',
  'tc&jp',
};

/// 只说明「是中文」、没说简繁的标签：当成没有语言后缀。
const Set<String> _chineseUnspecifiedTags = <String>{
  'zh',
  'zho',
  'chi',
  'chinese',
  'chn',
  '中文',
};

const Set<String> _otherLanguageTags = <String>{
  'en',
  'eng',
  'english',
  'ja',
  'jp',
  'jpn',
  'japanese',
  'ko',
  'kor',
  'korean',
  'fr',
  'fre',
  'de',
  'ger',
  'es',
  'spa',
  'ru',
  'rus',
};

MoSubtitleLanguage? _classifyTag(String rawTag) {
  final tag = rawTag.trim().toLowerCase();
  if (tag.isEmpty) return null;
  if (_simplifiedTags.contains(tag)) return MoSubtitleLanguage.simplified;
  if (_traditionalTags.contains(tag)) return MoSubtitleLanguage.traditional;
  if (_chineseUnspecifiedTags.contains(tag)) {
    return MoSubtitleLanguage.unspecified;
  }
  if (_otherLanguageTags.contains(tag)) return MoSubtitleLanguage.other;
  // 组合标签，比如 `zh-Hans`、`chs_jpn`：拆开再看，有简体就算简体。
  final parts = tag.split(RegExp(r'[-_&+ ]+')).where((e) => e.isNotEmpty);
  if (parts.length > 1) {
    MoSubtitleLanguage? found;
    for (final part in parts) {
      final kind = _classifyTag(part);
      if (kind == MoSubtitleLanguage.simplified) return kind;
      if (kind == MoSubtitleLanguage.traditional) {
        found = kind;
      } else if (kind != null && found == null) {
        found = kind;
      }
    }
    return found;
  }
  return null;
}

/// 文件名去掉扩展名后，最后一两段（用 `.` 分开）里的语言标签。
/// `[Sub] Show - 01 [1080p].CHS.ass` → 简体；`Show - 01.ass` → 没有后缀。
MoSubtitleLanguage moSubtitleLanguageOf(String fileName) {
  final base = p.basenameWithoutExtension(_basename(fileName));
  final segments = base.split('.');
  // 第一段是视频名本身，不看；最多看最后两段（`.chs.forced` 之类）。
  for (var i = segments.length - 1; i >= 1 && i >= segments.length - 2; i--) {
    final kind = _classifyTag(segments[i]);
    if (kind != null) return kind;
  }
  return MoSubtitleLanguage.unspecified;
}

/// 去掉文件名末尾的语言标签段（只去能认出来的），用来和视频名比匹配程度。
String moStripSubtitleLanguageSuffix(String baseNameWithoutExtension) {
  var segments = baseNameWithoutExtension.split('.');
  var removed = 0;
  while (segments.length > 1 &&
      removed < 2 &&
      _classifyTag(segments.last) != null) {
    segments = segments.sublist(0, segments.length - 1);
    removed++;
  }
  return segments.join('.');
}

/// 格式的档次，数字越小越优先。
int moSubtitleFormatRank(String extension) {
  switch (extension.toLowerCase()) {
    case '.ass':
      return 0;
    case '.ssa':
      return 1;
    case '.srt':
      return 2;
    case '.vtt':
      return 3;
    case '.sub':
      return 4;
    case '.idx':
      return 5;
    case '.sup':
      return 6;
    default:
      return 9;
  }
}

/// 一条候选字幕的排序依据。
class MoSubtitleCandidateRank {
  const MoSubtitleCandidateRank({
    required this.matchScore,
    required this.language,
    required this.formatRank,
    required this.name,
  });

  /// 去掉语言后缀、不含格式加分的匹配分，越大越像这一集的字幕。
  final int matchScore;
  final MoSubtitleLanguage language;
  final int formatRank;

  /// 最后按名字排，保证结果稳定。
  final String name;

  factory MoSubtitleCandidateRank.of({
    required String fileName,
    required int matchScore,
  }) {
    return MoSubtitleCandidateRank(
      matchScore: matchScore,
      language: moSubtitleLanguageOf(fileName),
      formatRank: moSubtitleFormatRank(p.extension(_basename(fileName))),
      name: _basename(fileName).toLowerCase(),
    );
  }
}

/// 排序用的比较函数：返回负数表示 [a] 更该被选中。
int moCompareSubtitleCandidates(
  MoSubtitleCandidateRank a,
  MoSubtitleCandidateRank b,
) {
  final match = b.matchScore.compareTo(a.matchScore);
  if (match != 0) return match;
  final language = a.language.rank.compareTo(b.language.rank);
  if (language != 0) return language;
  final format = a.formatRank.compareTo(b.formatRank);
  if (format != 0) return format;
  return a.name.compareTo(b.name);
}

String _basename(String path) {
  final normalized = path.replaceAll('\\', '/');
  final index = normalized.lastIndexOf('/');
  return index < 0 ? normalized : normalized.substring(index + 1);
}
