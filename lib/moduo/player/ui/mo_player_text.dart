import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:nipaplay/moduo/danmaku/mo_danmaku_source.dart';
import 'package:nipaplay/moduo/danmaku/mo_online_danmaku.dart';
import 'package:nipaplay/moduo/platform/mo_l10n.dart';
import 'package:nipaplay/moduo/media/mo_episode_order.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/player/mo_media_title.dart';
import 'package:nipaplay/utils/hotkey_service.dart';

/// 播放层的文案。
///
/// 文案在 `lib/l10n/*.arb`（键名 `moP…`，简体、繁体、英文），按当前语言取
/// （[MoL10n]）。
abstract final class MoPlayerText {
  static AppLocalizations get _l => MoL10n.current;

  static String get back => _l.moPBack;
  static String get pin => _l.moPPin;
  static String get unpin => _l.moPUnpin;
  static String get previous => _l.moPPrevious;
  static String get next => _l.moPNext;
  static String get play => _l.moPPlay;
  static String get pause => _l.moPPause;
  static String get mute => _l.moPMute;
  static String get unmute => _l.moPUnmute;
  static String get volume => _l.moPVolume;
  static String get subtitles => _l.moPSubtitles;
  static String get audio => _l.moPAudio;
  static String get speed => _l.moPSpeed;
  static String get episodes => _l.moPEpisodes;
  static String get screenshot => _l.moPScreenshot;
  static String get screenshotWithSubs => _l.moPScreenshotWithSubs;
  static String get screenshotNoSubs => _l.moPScreenshotNoSubs;
  static String get screenshotOptions => _l.moPScreenshotOptions;
  static String get kernelUnsupported => _l.moPKernelUnsupported;

  /// 截图键的 tooltip 写出现在是哪一种。
  static String screenshotTip(bool withSubs) =>
      _l.moPScreenshotTip(withSubs ? screenshotWithSubs : screenshotNoSubs);
  static String screenshotUsesLast(String key) => _l.moPScreenshotUsesLast(key);
  static String get settings => _l.moPSettings;
  static String get fullscreen => _l.moPFullscreen;
  static String get exitFullscreen => _l.moPExitFullscreen;
  static String get close => _l.moPClose;
  static String get closeVideo => _l.moPCloseVideo;
  static String get show => _l.moPShow;
  static String get embedded => _l.moPEmbedded;
  static String get external => _l.moPExternal;
  static String get sameFolder => _l.moPSameFolder;
  static String get subtitleDelay => _l.moPSubtitleDelay;
  static String get loadSubtitle => _l.moPLoadSubtitle;
  static String get subtitleStyle => _l.moPSubtitleStyle;
  static String get noSubtitles => _l.moPNoSubtitles;
  static String get delayEarlier => _l.moPDelayEarlier;
  static String get delayLater => _l.moPDelayLater;
  static String get subtitleFileUnsupported => _l.moPSubtitleFileUnsupported;
  static String get noAudioTracks => _l.moPNoAudioTracks;
  static String get defaultTrack => _l.moPDefaultTrack;
  static String get custom => _l.moPCustom;
  static String get watched => _l.moPWatched;
  static String get playingNow => _l.moPPlayingNow;
  static String get unwatched => _l.moPUnwatched;
  static String get watchedTo => _l.moPWatchedTo;
  static String get loadingEpisodes => _l.moPLoadingEpisodes;
  static String get noEpisodes => _l.moPNoEpisodes;
  static String get episodesLoadFailed => _l.moPEpisodesLoadFailed;
  static String get tabPicture => _l.moPTabPicture;
  static String get tabSubtitleStyle => _l.moPTabSubtitleStyle;
  static String get tabDanmaku => _l.moPTabDanmaku;
  static String get danmaku => _l.moPDanmaku;
  static String get showDanmaku => _l.moPShowDanmaku;
  static String get hideDanmaku => _l.moPHideDanmaku;
  static String get danmakuShownOsd => _l.moPDanmakuShownOsd;
  static String get danmakuHiddenOsd => _l.moPDanmakuHiddenOsd;
  static String get danmakuShownEmptyOsd => _l.moPDanmakuShownEmptyOsd;
  static String get danmakuTracks => _l.moPDanmakuTracks;
  static String get noDanmaku => _l.moPNoDanmaku;
  static String danmakuCount(int count) => _l.moPDanmakuCount(moFormatCount(count));
  static String get danmakuAutoLoaded => _l.moPDanmakuAutoLoaded;
  static String get danmakuDelay => _l.moPDanmakuDelay;
  static String get danmakuEarlier => _l.moPDanmakuEarlier;
  static String get danmakuLater => _l.moPDanmakuLater;
  static String get loadDanmakuFile => _l.moPLoadDanmakuFile;
  static String danmakuLoaded(int count) => _l.moPDanmakuLoaded(moFormatCount(count));
  static String get danmakuFileUnreadable => _l.moPDanmakuFileUnreadable;
  static String get danmakuFileEmpty => _l.moPDanmakuFileEmpty;

  // 在线弹幕：面板里的那一行、取到以后的屏幕提示、第一次的询问。
  static String onlineLoadedOsd(int count) => _l.moPOnlineLoadedOsd(moFormatCount(count));

  /// 「1,284 条 · 第 8 集 没有地址的明信片」。带字母的集号（S1）照原样写。
  static String onlineTrack(int count, MoDandanEpisode? episode) {
    if (episode == null) return danmakuCount(count);
    final n = episode.numeric;
    final number = n == null ? episode.number : _l.moPOnlineEpisode('$n');
    // 弹弹play 的集名多半自带「第1话 」，集号已经写了，去掉。
    final title = (episode.title ?? '').trim().replaceFirst(RegExp(r'^第\s*\d+\s*[话話集回]\s*'), '');
    return '${danmakuCount(count)} · $number${title.isEmpty ? '' : ' $title'}';
  }

  static String get onlineLoading => _l.moPOnlineLoading;
  static String get onlineNotMatched => _l.moPOnlineNotMatched;
  static String get onlineNotRecognized => _l.moPOnlineNotRecognized;
  static String get onlineRecognitionOff => _l.moPOnlineRecognitionOff;
  static String get onlineNotConfigured => _l.moPOnlineNotConfigured;
  /// [builtInKey]：用的是随摩多带的密钥，用户改不了，不提密钥。
  static String onlineFailed(MoDanmakuFailure failure, String host, {bool builtInKey = false}) => switch (failure) {
        MoDanmakuFailure.unreachable => _l.moPOnlineUnreachable(host),
        MoDanmakuFailure.denied => builtInKey ? _l.moPOnlineDeniedClock : _l.moPOnlineDenied,
        MoDanmakuFailure.quota => _l.moPOnlineQuota,
        MoDanmakuFailure.busy => _l.moPOnlineBusy,
        MoDanmakuFailure.server => _l.moPOnlineServer,
        MoDanmakuFailure.internal => _l.moPOnlineInternal,
      };
  static String get onlineHidden => _l.moPOnlineHidden;
  static String get onlineOff => _l.moPOnlineOff;
  static String get onlineOpen => _l.moPOnlineOpen;
  static String get onlineOpenTip => _l.moPOnlineOpenTip;
  static String get goSettings => _l.moPGoSettings;
  static String get danmakuDisplayGroup => _l.moPDanmakuDisplayGroup;
  static String get opacity => _l.moPOpacity;
  static String get danmakuSpeed => _l.moPDanmakuSpeed;
  static String get displayArea => _l.moPDisplayArea;
  static String get resetDefaults => _l.moPResetDefaults;
  static String get danmakuTypes => _l.moPDanmakuTypes;
  static String get danmakuScroll => _l.moPDanmakuScroll;
  static String get danmakuTop => _l.moPDanmakuTop;
  static String get danmakuBottom => _l.moPDanmakuBottom;
  static String get moreDanmakuSettings => _l.moPMoreDanmakuSettings;

  /// 「类型」那一行的值：开着的几种，都关着写「都不显示」。
  static String danmakuTypesShown(List<String> shown) =>
      shown.isEmpty ? _l.moPDanmakuNoTypes : shown.join(_l.moPListSeparator);

  /// 显示区域六档的叫法：单行、1/8 屏……满屏。
  static String displayAreaLabel(double area) => switch (area) {
        0.0 => _l.moPAreaOneLine,
        0.125 => _l.moPAreaFraction('1/8'),
        0.25 => _l.moPAreaFraction('1/4'),
        0.5 => _l.moPAreaHalf,
        0.75 => _l.moPAreaFraction('3/4'),
        _ => _l.moPAreaFull,
      };
  static String get tabInfo => _l.moPTabInfo;
  static String get aspectRatio => _l.moPAspectRatio;
  static String get quality => _l.moPQuality;
  static String get hardwareDecoding => _l.moPHardwareDecoding;
  static String get playback => _l.moPPlayback;
  static String get skipOpening => _l.moPSkipOpening;
  static String get skipOpeningSub => _l.moPSkipOpeningSub;
  static String get autoNext => _l.moPAutoNext;
  static String get seekStep => _l.moPSeekStep;
  static String get sizeAndPosition => _l.moPSizeAndPosition;
  static String get fontSize => _l.moPFontSize;
  static String get fromBottom => _l.moPFromBottom;
  static String get outline => _l.moPOutline;
  static String get outlineWidth => _l.moPOutlineWidth;
  static String get shadow => _l.moPShadow;
  static String get font => _l.moPFont;
  static String get followSubtitleFile => _l.moPFollowSubtitleFile;
  static String get applyToAss => _l.moPApplyToAss;
  static String get applyToAssSub => _l.moPApplyToAssSub;
  static String get resetStyle => _l.moPResetStyle;
  static String get groupFile => _l.moPGroupFile;
  static String get groupVideo => _l.moPGroupVideo;
  static String get groupAudio => _l.moPGroupAudio;
  static String get groupNow => _l.moPGroupNow;
  static String get copyAll => _l.moPCopyAll;
  static String get copyAllHint => _l.moPCopyAllHint;
  static String get copied => _l.moPCopied;
  static String get more => _l.moPMore;
  static String get skipOpeningButton => _l.moPSkipOpeningButton;
  static String get skipEndingButton => _l.moPSkipEndingButton;
  static String get playNow => _l.moPPlayNow;
  static String get cancel => _l.moPCancel;
  static String get retry => _l.moPRetry;
  static String get opening => _l.moPOpening;
  static String get openFailed => _l.moPOpenFailed;
  static String get seconds => _l.moPSeconds;
  static String get sameNameSubtitle => _l.moPSameNameSubtitle;
  static String keyToSwitch(String key) => _l.moPKeyToSwitch(key);
  static String keyToToggle(String key) => _l.moPKeyToToggle(key);
  static String get screenshotFailed => _l.moPScreenshotFailed;
  static String screenshotSaved(String path) => _l.moPScreenshotSaved(path);
  static String get screenshotSavedShort => _l.moPScreenshotSavedShort;
  static String get originalScreenshotSavedShort => _l.moPOriginalScreenshotSavedShort;
  static String get originalScreenshotFailed => _l.moPOriginalScreenshotFailed;
  static String get openFolder => _l.moPOpenFolder;
  static String get segmentOpening => _l.moPSegmentOpening;
  static String get segmentEnding => _l.moPSegmentEnding;
  static String get segmentMain => _l.moPSegmentMain;
  static String nextIn(String seconds) => _l.moPNextIn(seconds);
  static String get channelsMono => _l.moPChannelsMono;
  static String get channelsStereo => _l.moPChannelsStereo;
  static String get channels51 => _l.moPChannels51;
  static String get channels71 => _l.moPChannels71;
  static String channelsCount(String count) => _l.moPChannelsCount(count);
  static String get aspectAuto => _l.moPAspectAuto;
  static String get aspectCover => _l.moPAspectCover;
  static String get aspectFill => _l.moPAspectFill;
  static String get decoderSoftwareNow => _l.moPDecoderSoftwareNow;
  static String decoderNow(String name) => _l.moPDecoderNow(name);
  static String secondsValue(String value) => _l.moPSecondsValue(value);
  static String get infoFileName => _l.moPInfoFileName;
  static String get infoLocation => _l.moPInfoLocation;
  static String get infoSize => _l.moPInfoSize;
  static String get infoResolution => _l.moPInfoResolution;
  static String get infoCodec => _l.moPInfoCodec;
  static String get infoBitrate => _l.moPInfoBitrate;
  static String get infoFrameRate => _l.moPInfoFrameRate;
  static String infoFps(String value) => _l.moPInfoFps(value);
  static String get infoColor => _l.moPInfoColor;
  static String get infoDecoder => _l.moPInfoDecoder;
  static String get infoSoftware => _l.moPInfoSoftware;
  static String infoHardware(String name) => _l.moPInfoHardware(name);
  static String get infoOutputFps => _l.moPInfoOutputFps;
  static String infoDisplay(String hz) => _l.moPInfoDisplay(hz);
  static String get infoDropped => _l.moPInfoDropped;
  static String infoDrops(String decoder, String render) => _l.moPInfoDrops(decoder, render);
  static String get infoBuffer => _l.moPInfoBuffer;
  static String get infoReadSpeed => _l.moPInfoReadSpeed;
}

/// 「12:47」「1:02:03」。
String moFormatClock(Duration d) {
  final total = d.inSeconds < 0 ? 0 : d.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  final ss = s.toString().padLeft(2, '0');
  if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:$ss';
  return '$m:$ss';
}

/// 数字带千位分隔：「1,284」。
String moFormatCount(int n) {
  final digits = n.abs().toString();
  final out = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return out.toString();
}

/// 倍速的显示：「1.0×」「1.25×」「0.75×」。
String moFormatRate(double rate) {
  final fixed2 = rate.toStringAsFixed(2);
  final trimmed = fixed2.endsWith('0') ? rate.toStringAsFixed(1) : fixed2;
  return '$trimmed×';
}

/// 字幕延迟：「+0.2 秒」「0 秒」「-1.5 秒」。
String moFormatDelay(double seconds) {
  final v = (seconds * 10).round() / 10;
  if (v == 0) return '0 ${MoPlayerText.seconds}';
  final sign = v > 0 ? '+' : '';
  return '$sign${v.toStringAsFixed(1)} ${MoPlayerText.seconds}';
}

/// 快捷键在界面上的写法：底座存的是 `Shift+←`、`PageUp`、`Ctrl+S`，
/// 界面上写成 `Shift ←`、`Page Up`、`Ctrl S`。
String moKeyLabel(String stored) {
  return stored
      .split('+')
      .map((part) => switch (part.trim()) {
            'PageUp' => 'Page Up',
            'PageDown' => 'Page Down',
            final other => other,
          })
      .join(' ');
}

/// 当前绑在 [action] 上的键（照用户存的），没有绑就是 null。
String? moShortcutOf(String action) {
  final stored = HotkeyService().allShortcuts[action];
  if (stored == null || stored.trim().isEmpty) return null;
  return moKeyLabel(stored);
}

/// 「动作  键」的 tooltip；没有绑键时只写动作。
String moTooltip(String label, String? action) {
  final key = action == null ? null : moShortcutOf(action);
  return key == null ? label : '$label  $key';
}

/// 外挂字幕文件名里和视频文件名不同的那一段（`X.CHS.ass` 对 `X.mkv` 是
/// `CHS`）。和视频同名（`X.ass`）时是空串；对不上视频名时是去掉扩展名的文件名。
String moExternalSubtitleTag(String subtitlePath, String? videoPath) {
  final sub = _moBaseName(subtitlePath);
  final dot = sub.lastIndexOf('.');
  final stem = dot > 0 ? sub.substring(0, dot) : sub;
  if (videoPath == null || videoPath.isEmpty) return stem;
  final video = _moBaseName(videoPath);
  final vdot = video.lastIndexOf('.');
  final vstem = vdot > 0 ? video.substring(0, vdot) : video;
  if (stem.toLowerCase() == vstem.toLowerCase()) return '';
  if (stem.toLowerCase().startsWith(vstem.toLowerCase())) {
    return stem.substring(vstem.length).replaceFirst(RegExp(r'^[.\s_\-]+'), '');
  }
  return stem;
}

String _moBaseName(String path) {
  final normalized = path.replaceAll('\\', '/');
  final i = normalized.lastIndexOf('/');
  return i >= 0 ? normalized.substring(i + 1) : normalized;
}

/// 外挂字幕在菜单里的主文字：
/// 从后缀认得出语言的写语言名，认不出的写和视频文件名不同的那一段；
/// 和视频同名时写「同名字幕」。完整文件名放 tooltip。
String moExternalSubtitleTitle(String subtitlePath, String? videoPath) {
  final tag = moExternalSubtitleTag(subtitlePath, videoPath);
  if (tag.isEmpty) return MoPlayerText.sameNameSubtitle;
  final language = moSubtitleLanguageFromTag(tag);
  return language ?? tag;
}

/// 底座给的语言名（「繁体中文」「日语」「英文」）换成用它自己的文字写的名字
/// （简体中文、繁體中文、日本語、English）。认不出的原样返回。
String moLanguageInOwnScript(String name) => switch (name.trim()) {
      '繁体中文' => '繁體中文',
      '日语' => '日本語',
      '英文' => 'English',
      '韩语' => '한국어',
      '法语' => 'Français',
      '德语' => 'Deutsch',
      '西班牙语' => 'Español',
      '意大利语' => 'Italiano',
      '俄语' => 'Русский',
      '印尼语' => 'Bahasa Indonesia',
      final other => other,
    };

/// 文件名后缀里的语言标记 → 语言名（用它自己的文字写）。认不出返回 null。
String? moSubtitleLanguageFromTag(String tag) {
  final tokens = tag
      .toLowerCase()
      .split(RegExp(r'[.\s_\[\]()]+'))
      .where((t) => t.isNotEmpty)
      .toList();
  for (final token in tokens.reversed) {
    switch (token) {
      case 'chs':
      case 'sc':
      case 'gb':
      case 'zh-hans':
      case 'zh-cn':
      case 'zh-sg':
      case 'hans':
      case 'chi_sim':
        return '简体中文';
      case 'cht':
      case 'tc':
      case 'big5':
      case 'zh-hant':
      case 'zh-tw':
      case 'zh-hk':
      case 'hant':
      case 'chi_tra':
        return '繁體中文';
      case 'jp':
      case 'ja':
      case 'jpn':
        return '日本語';
      case 'en':
      case 'eng':
        return 'English';
      case 'chs&jp':
      case 'chs_jp':
      case 'sc_jp':
      case 'chs-jp':
        return '简体中文 · 日本語';
      case 'cht&jp':
      case 'cht_jp':
      case 'tc_jp':
      case 'cht-jp':
        return '繁體中文 · 日本語';
    }
  }
  return null;
}

/// 选集面板的标题：作品名。识别出番剧时写番名；
/// 没识别时按 [MoMediaDisplayName] 的规则（文件名里的作品名，没有就用文件夹名）；
/// 都没有时写「选集」。
String moEpisodesPanelTitle({
  int? animeId,
  String? animeTitle,
  String? videoPath,
}) {
  final title = animeTitle?.trim() ?? '';
  if (animeId != null && title.isNotEmpty) return title;
  final path = videoPath?.trim() ?? '';
  if (path.isNotEmpty) {
    final work = MoMediaDisplayName.of(
      videoPath: path,
      animeId: animeId,
      animeTitle: animeTitle,
    ).work;
    if (work.isNotEmpty) return work;
  }
  return title.isNotEmpty ? title : MoPlayerText.episodes;
}

/// 选集面板一行的文字。
class MoEpisodeRowText {
  const MoEpisodeRowText({
    required this.path,
    required this.number,
    required this.name,
    required this.tooltip,
  });

  final String path;

  /// 左边的序号：解析出来的集数（「49」）；解析不出（或是特典）时空着。
  final String number;

  /// 主文字：「第 49 集」「OVA 2」，同一集有两个版本时后面加区分的词；
  /// 连集也没有时是去掉扩展名的文件名。
  final String name;

  /// 完整文件名。
  final String tooltip;
}

/// 选集面板的行：本机、WebDAV、SMB 的文件夹按解析出的集数
/// 排（正片在前，特典在后，解析不出的保持原来的自然顺序），序号写真实集数。
/// Jellyfin / Emby / 共享媒体库自带剧集信息，顺序和文字都照底座给的（序号是
/// 第几项）。
List<MoEpisodeRowText> moEpisodeRows(
  List<String> paths,
  String Function(String path) displayNameOf,
) {
  if (paths.any(moHasOwnEpisodeMetadata)) {
    return <MoEpisodeRowText>[
      for (var i = 0; i < paths.length; i++)
        MoEpisodeRowText(
          path: paths[i],
          number: (i + 1).toString().padLeft(2, '0'),
          name: displayNameOf(paths[i]),
          tooltip: displayNameOf(paths[i]),
        ),
    ];
  }
  final sorted = moSortEpisodes(paths, moMediaFileName);
  final names = <MoMediaDisplayName>[
    for (final path in sorted) MoMediaDisplayName.of(videoPath: path),
  ];
  final extra = moDisambiguators(names);
  final rows = <MoEpisodeRowText>[];
  for (var i = 0; i < sorted.length; i++) {
    final name = names[i];
    final release = name.release;
    final episode = release?.episode;
    // 行里只写集，不依赖作品名取不取得到（`ep08.mkv` 也写「第 8 集」）。
    final label = release?.episodeLabel;
    final main = release != null && release.isMainEpisode && episode != null;
    final number = !main
        ? ''
        : episode == episode.roundToDouble()
            ? moFormatEpisodeNumber(episode).padLeft(2, '0')
            : moFormatEpisodeNumber(episode);
    // 识别出集名的写集名，没有集名写「第 49 集」。
    final title = name.episodeTitle;
    var text = (title != null && title.isNotEmpty)
        ? title
        : (label ?? moTitleFromMediaPath(sorted[i]));
    if (text.isEmpty) text = displayNameOf(sorted[i]);
    if (extra[i].isNotEmpty) text = '$text · ${extra[i]}';
    rows.add(MoEpisodeRowText(
      path: sorted[i],
      number: number,
      name: text,
      tooltip: name.fileName.isNotEmpty ? name.fileName : text,
    ));
  }
  return rows;
}


/// 播放信息里视频编码的短名：「H.264」「HEVC Main 10 · 10 bit」。
/// [codec] 是 libmpv 的 `video-codec`（「H.264 / AVC / MPEG-4 AVC / …」只取
/// 第一段），[profile] 是 `codec-profile`，[pixelFormat] 是 `video-params/pixelformat`
/// （`yuv420p10` 这类，用来看位深，8 bit 不写）。
String moVideoCodecLabel(String codec, {String? profile, String? pixelFormat}) {
  var name = codec.split(' / ').first.trim();
  if (name.isEmpty) name = codec.trim();
  final p = (profile ?? '').trim();
  final head = p.isEmpty || p.toLowerCase() == 'unknown' ? name : '$name $p';
  final match = RegExp(r'p(\d{2})').firstMatch(pixelFormat ?? '');
  final bits = match == null ? null : int.tryParse(match.group(1)!);
  return bits != null && bits > 8 ? '$head · $bits bit' : head;
}

/// 播放信息里的「色彩」：「BT.709 · SDR」「BT.2020 · HDR（PQ）」。
String moColorLabel({String? matrix, String? gamma}) {
  final parts = <String>[];
  final m = (matrix ?? '').trim();
  if (m.isNotEmpty) {
    final upper = m.toUpperCase();
    parts.add(upper.startsWith('BT.2020') ? 'BT.2020' : upper);
  }
  final g = (gamma ?? '').trim().toLowerCase();
  if (g == 'pq') {
    parts.add('HDR（PQ）');
  } else if (g == 'hlg') {
    parts.add('HDR（HLG）');
  } else if (g.isNotEmpty) {
    parts.add('SDR');
  }
  return parts.join(' · ');
}
