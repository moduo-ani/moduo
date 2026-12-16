import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/platform/mo_l10n.dart';

/// 首页的文案（含第一次启动时的）。
///
/// 文案在 `lib/l10n/*.arb`（键名 `moH…`，简体、繁体、英文），按当前语言取
/// （[MoL10n]）。
abstract final class MoHomeText {
  static AppLocalizations get _l => MoL10n.current;

  static const remoteTags = <String>['WebDAV', 'SMB', 'Emby', 'Jellyfin'];

  /// 「还剩 23 分钟」。
  static String remaining(Duration left) {
    final minutes = (left.inSeconds / 60).ceil();
    if (minutes <= 1) return remainingUnderMinute;
    return remainingMinutes('$minutes');
  }

  static String unwatched(Duration? duration) {
    if (duration == null || duration.inSeconds <= 0) return unwatchedText;
    final minutes = (duration.inSeconds / 60).round().clamp(1, 1 << 30);
    return unwatchedMinutes('$minutes');
  }

  static String videoCount(int count) => videoCountText('$count');
  static String folderCount(int count) => folderCountText('$count');

  static String _weekday(int weekday) => switch (weekday) {
        1 => weekday1,
        2 => weekday2,
        3 => weekday3,
        4 => weekday4,
        5 => weekday5,
        6 => weekday6,
        _ => weekday7,
      };

  /// 页头的日期：「11 月 12 日 周四」。
  static String today(DateTime now) =>
      todayHeader('${now.month}', '${now.day}', _weekday(now.weekday));

  /// 卡片上的日期：今天、昨天、「11 月 8 日」，不是今年的带上年份。
  static String day(DateTime time, DateTime now) {
    final d = DateTime(time.year, time.month, time.day);
    final t = DateTime(now.year, now.month, now.day);
    final diff = t.difference(d).inDays;
    if (diff == 0) return dayToday;
    if (diff == 1) return dayYesterday;
    if (time.year == now.year) return dateThisYear('${time.month}', '${time.day}');
    return dateFull('${time.year}', '${time.month}', '${time.day}');
  }

  static String scanStarted(String name) => scanStartedText(name);
  static String addFolderFailed(Object error) => addFolderFailedText('$error');
  static String playLinkFailed(Object error) => playLinkFailedText('$error');

  static String get title => _l.moHTitle;
  static String get openLink => _l.moHOpenLink;
  static String get resume => _l.moHResume;
  static String get recent => _l.moHRecent;
  static String get unseen => _l.moHUnseen;
  static String get toHistory => _l.moHToHistory;
  static String get toLibrary => _l.moHToLibrary;
  static String get toUnseen => _l.moHToUnseen;
  static String get nextTag => _l.moHNextTag;
  static String get play => _l.moHPlay;
  static String get resumePlay => _l.moHResumePlay;
  static String get remainingUnderMinute => _l.moHRemainingUnderMinute;
  static String remainingMinutes(String minutes) => _l.moHRemainingMinutes(minutes);
  static String get unwatchedText => _l.moHUnwatchedText;
  static String unwatchedMinutes(String minutes) => _l.moHUnwatchedMinutes(minutes);
  static String videoCountText(String count) => _l.moHVideoCountText(count);
  static String get neverWatched => _l.moHNeverWatched;
  static String get scopeBanner => _l.moHScopeBanner;

  /// 识别出的番剧的海报卡说明：「未观看 · 共 12 集」「看到第 3 集
  /// · 共 12 集」「已看完 · 共 12 集」；不知道总集数时不写「共 N 集」。
  /// [seen] 是看完的集里文件集号最大的；[watchedCount] 是看完了几集；[byCount] 时
  /// （连续集数）写「看了 3 集」不写「看到第 N 集」。
  static String seriesMeta({
    required double seen,
    required int watchedCount,
    int? total,
    bool byCount = false,
    bool finished = false,
  }) {
    final ep = moFormatEpisodeNumber(seen);
    final hasTotal = total != null && total > 0;
    if (finished && hasTotal) return _l.moHSeriesWatched('$total');
    if (watchedCount <= 0) {
      return hasTotal ? _l.moHSeriesUnwatched('$total') : _l.moHSeriesUnwatchedNoTotal;
    }
    if (byCount) {
      return hasTotal
          ? _l.moHSeriesWatchedCount('$watchedCount', '$total')
          : _l.moHSeriesWatchedCountNoTotal('$watchedCount');
    }
    return hasTotal ? _l.moHSeriesProgress(ep, '$total') : _l.moHSeriesProgressNoTotal(ep);
  }

  static String seriesCount(int count) => _l.moHSeriesCount('$count');
  static String get identify => _l.moHIdentify;

  /// 海报卡右键「打开番剧页」（只有中文）。
  static const String openSeries = '打开番剧页';

  // 一部番都没有时的空状态。
  static const String emptyTitle = '还没有番剧';
  static const String emptyBody = '添加本机文件夹、WebDAV 或 SMB';
  static const String addSource = '添加来源';
  static const String goDiscover = '浏览番剧';

  /// 页头去浏览番剧（每日放送、本季新番、分类）的键。
  static const String browse = '浏览番剧';
  static const String searchHint = '搜索番剧';

  /// 页头最右的头像：没连账号时圆里写「登录」，点了去个人中心。
  static const String login = '登录';
  static const String account = '个人中心';
  static String get identifyNotInLibrary => _l.moHIdentifyNotInLibrary;

  /// 只有 1 集的条目：「未观看」「已看完」，不写集数。
  static String singleEpisodeMeta({required bool finished}) =>
      finished ? _l.moHSeriesFinishedNoTotal : _l.moHSeriesUnwatchedNoTotal;
  static String get scopeBannerAction => _l.moHScopeBannerAction;
  static String get scanBanner => _l.moHScanBanner;
  static String scanningSource(String name) => _l.moHScanningSource(name);
  static String scanningDirs(int dirs) => _l.moHScanningDirs(dirs);
  static String scanningDirsFound(int dirs, int added) => _l.moHScanningDirsFound(dirs, added);
  static String get scanCancel => _l.moHScanCancel;
  static String get scanBannerAction => _l.moHScanBannerAction;
  static String folderCountText(String count) => _l.moHFolderCountText(count);
  static String get weekday1 => _l.moHWeekday1;
  static String get weekday2 => _l.moHWeekday2;
  static String get weekday3 => _l.moHWeekday3;
  static String get weekday4 => _l.moHWeekday4;
  static String get weekday5 => _l.moHWeekday5;
  static String get weekday6 => _l.moHWeekday6;
  static String get weekday7 => _l.moHWeekday7;
  static String todayHeader(String month, String day, String weekday) => _l.moHTodayHeader(month, day, weekday);
  static String get dayToday => _l.moHDayToday;
  static String get dayYesterday => _l.moHDayYesterday;
  static String dateThisYear(String month, String day) => _l.moHDateThisYear(month, day);
  static String dateFull(String year, String month, String day) => _l.moHDateFull(year, month, day);
  static String get welcomeTitle => _l.moHWelcomeTitle;
  static String get welcomeLead => _l.moHWelcomeLead;
  static String get addFolderTitle => _l.moHAddFolderTitle;
  static String get addFolderBody => _l.moHAddFolderBody;
  static String get addFolderAction => _l.moHAddFolderAction;
  static String get remoteTitle => _l.moHRemoteTitle;
  static String get remoteBody => _l.moHRemoteBody;
  static String get quickTitle => _l.moHQuickTitle;
  static String get quickBody => _l.moHQuickBody;
  static String get dropHint => _l.moHDropHint;
  static String get scanBusy => _l.moHScanBusy;
  static String scanStartedText(String name) => _l.moHScanStartedText(name);
  static String addFolderFailedText(String error) => _l.moHAddFolderFailedText(error);
  static String get linkHint => _l.moHLinkHint;
  static String get linkInvalid => _l.moHLinkInvalid;
  static String get cancel => _l.moHCancel;
  static String get close => _l.moHClose;
  static String playLinkFailedText(String error) => _l.moHPlayLinkFailedText(error);
  static String get dropTitle => _l.moHDropTitle;
  static String get dropBody => _l.moHDropBody;
  static String get dropNotVideo => _l.moHDropNotVideo;
}
