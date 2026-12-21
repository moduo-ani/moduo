import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_anti_leech.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_anti_leech_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/download/mo_dl_diagnosis_view.dart';
import 'package:nipaplay/moduo/download/mo_dl_settings_common.dart' show MoDlSetText;
import 'package:nipaplay/moduo/download/mo_dl_settings_connection.dart' show MoDlDiagnosisRequest;
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_import.dart';
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';
import 'package:nipaplay/moduo/download/mo_qbit_client.dart';
import 'package:nipaplay/moduo/download/mo_qbit_managed_section.dart';
import 'package:nipaplay/moduo/download/mo_torrent_fetch.dart';
import 'package:nipaplay/moduo/settings/mo_settings_network.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds_view.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_sub_shows.dart';
import 'package:nipaplay/moduo/subscribe/mo_subs_page.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions_view.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscribe_dialog.dart';
import 'package:nipaplay/moduo/series/mo_episode_state.dart' show moEpSummary;
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_open_file.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/settings/unified_settings_entries.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';
import 'package:nipaplay/moduo/library/mo_source_name.dart';

/// 文案。以后会有摩多托管的
/// qBittorrent，空状态不写死成只适合外接的说法。
abstract final class MoDlText {
  static const title = '下载';

  /// 下载器不认摩多存的密码、摩多自己修好以后（[MoManagedQbit.repairedAt]）。
  static const repaired = '已重新连接下载器';
  static const add = '添加下载';

  // 中栏。
  static const groupTasks = '任务';
  static const allTasks = '全部任务';
  static const oneSeries = '这部番';
  static const allSubs = '全部订阅';
  static const connNotRunning = '下载器没有在运行';
  static const connLost = '下载器没有回应';
  // 只留圆点和两个速度。
  static String connLine(int dl, int up) => connSpeeds(dl, up);
  static String connSpeeds(int dl, int up) => '↓ ${speed(dl)} · ↑ ${speed(up)}';
  static String taskCount(int n, int active) => active == 0 ? '$n 个' : '$n 个 · $active 个在下载';
  static const noneHere = '这里没有任务';
  static const notDownloading = '未在下载';
  static const filesGone = '文件不见了';
  static const notSeeding = '没有在做种';
  static const addedBy = '添加方式';
  static const seriesPage = '番剧页';
  static const diagnosis = '连接诊断';
  static const more = '更多';
  static const speedLimitTip = '限速（下载和上传）';
  static const limited = '限速中';
  static const goSettings = '去设置';
  static const retry = '重试';

  /// 下完以后文件不见了的：点了才重新下，不自动下。
  static const again = '重新下载';
  static const startQbit = '启动下载器';
  /// 进程在运行却连不上（字里不写地址）。
  static const unreachable = '下载器没有回应';

  /// 没在运行时的中性横幅。
  static const notRunningBanner = '下载器没有在运行，任务未在下载';
  static const headerMissing = '下载器的文件不全';

  /// 任务分页的红横幅：随摩多带的下载器文件不全（被删、被安全软件隔离），没有按钮。
  static const missingBanner = '下载器的文件不全，重新安装摩多可以恢复';
  static const goSettingsShort = '去设置';
  static const blockedInTestSuffix = '测试配置下不自动启动。';
  static const authFailed = MoManagedText.authFailed;
  static const banned = MoManagedText.banned;
  // 随摩多带以后不会出现；连接状态里还有这一种，写成没有回应。
  static const tooOld = '下载器没有回应';
  static const emptyTitle = '没有下载任务';
  static const emptyBody = '粘贴磁力链接，或选择种子文件';
  static const all = '全部';
  static const downloading = '下载中';
  static const seeding = '做种中';
  static const error = '出错';
  static const sort = '排序';
  static const sortAdded = '添加时间';
  static const sortName = '名字';
  static const sortProgress = '进度';
  static const colTask = '任务';
  static const colStatus = '状态';
  static const colSpeed = '速度';
  static const colEta = '剩余';
  static const pause = '暂停';
  static const resume = '继续';
  static const play = '播放';
  static const openLocation = '打开位置';
  static const deleteTask = '删除任务';
  static const keepFiles = '保留文件';
  static const deletedToast = '已删除任务，文件保留';
  static const deleteWithFiles = '删除任务和文件…';
  static const deleteTitle = '连文件一起删除？';
  static const deleteTaskTitle = '删除这个任务？';
  static const deleteTaskBody = '删除后保留文件，停止做种。';
  static const deleteTaskConfirm = '删除任务';
  static const uploadedLabel = '已上传';
  static String seedLine(bool seeding, double ratio) =>
      '${seeding ? '做种中' : '已停止做种'} · 分享率 ${ratio.toStringAsFixed(2)}';
  static String deleteBody(String path, {required bool imported}) =>
      '将删除这台电脑上的 $path，不可恢复。${imported ? '媒体库里的这一集也会移除。' : ''}';
  static const deleteConfirm = '删除任务和文件';
  static const imported = '已入库';
  static const completedTag = '已完成';
  static const importing = '正在入库…';
  static const failedShort = '没能入库';
  static const notInScopeShort = '未入库：目录不在扫描范围内';
  static const unmappedShort = '未入库：保存路径未对应到来源';
  static String failedLine(String? why) => why == null || why.isEmpty ? failedShort : '$failedShort：$why';
  static const unknownEta = '—';
  static const transfer = '传输';
  static const dlSpeed = '下载速度';
  static const upSpeed = '上传速度';
  static const peers = '已连接 / 用户数';
  static const ratio = '分享率';
  static const files = '文件';
  static const saveImport = '保存和入库';
  static const saveTo = '保存到';
  static const importRow = '入库';
  static String willImport(String source) => '下完后加入媒体库（$source）';
  static const notInScope = '目录不在扫描范围内，不会入库';
  static const goPick = '去勾选';
  static const unmapped = '保存路径未对应到来源，不会入库';
  static const source = '来自';
  static const addedAt = '添加时间';
  static const tags = '标签';
  static const byManual = '手动添加';
  static const byAuto = '订阅自动添加';
  static const byOther = '其他方式添加';
  static const close = '关闭';
  static const magnet = '磁力链接或种子文件';

  /// 摩多自己取种子文件失败。[host] 只是主机名，地址里的密钥不出现。
  static String torrentFetchFailed(MoTorrentFetchException e, String host) => switch (e.kind) {
        MoTorrentFetchErrorKind.unreachable => '取不到种子文件：${MoNetText.unreachable(host)}',
        MoTorrentFetchErrorKind.proxy => '取不到种子文件：代理拒绝连接或认证失败',
        MoTorrentFetchErrorKind.http when e.status == 401 || e.status == 403 =>
          '取不到种子文件：$host 拒绝访问（${e.status}），密钥可能已过期',
        MoTorrentFetchErrorKind.http when e.status == null => '取不到种子文件：地址无效',
        MoTorrentFetchErrorKind.http => '取不到种子文件：$host 返回错误（${e.status}）',
        MoTorrentFetchErrorKind.notTorrent => '取不到种子文件：$host 返回的不是种子文件',
        MoTorrentFetchErrorKind.tooLarge => '取不到种子文件：返回内容过大',
      };

  /// 提示条用的短写法（订阅里手动下载失败）。
  static String torrentFetchToast(MoTorrentFetchException e, String host) => switch (e.kind) {
        MoTorrentFetchErrorKind.unreachable => '取不到种子文件：连不上 $host',
        MoTorrentFetchErrorKind.proxy => '取不到种子文件：代理错误',
        _ => torrentFetchFailed(e, host),
      };

  /// 取种子失败是不是要带「网络设置」。
  static bool torrentFetchNeedsSettings(MoTorrentFetchException e) =>
      e.kind == MoTorrentFetchErrorKind.unreachable || e.kind == MoTorrentFetchErrorKind.proxy;
  static const magnetHint = '粘贴磁力链接';
  static const pickTorrent = '选择种子';
  static const recognizing = '正在识别…';
  static String recognizedAs(String title) => '识别为 $title';
  static const notRecognized = '未识别，下完后再识别';
  static const wrong = '不对，手动选';
  static const pickManually = '手动选';
  static const addUnmapped = '保存路径未对应到来源，下完不入库';
  static const sequential = '边下边播（按顺序下载）';
  static const cancel = '取消';
  static const startDownload = '开始下载';
  static const actionFailed = '没能完成：';
  static const pickTitle = '指定番剧';
  static const pickHint = '搜番名';
  static const search = '搜索';
  static const episodeLabel = '第几集';
  static const confirm = '确定';
  static const searchOff = '识别未开启，无法搜索';
  static const searchNone = '没搜到，换个名字试试';
  static const playFailed = '媒体库里还没有这个文件，扫描后再试';

  static String episode(String n) => '第 $n 集';
  static String fromFeed(String host) => '来自订阅源 $host';
  static const presetLabel = '要下载的条目';

  static String bytes(int b) {
    if (b < 1024) return '$b B';
    const units = ['KB', 'MB', 'GB', 'TB'];
    var v = b / 1024;
    var i = 0;
    while (v >= 1024 && i < units.length - 1) {
      v /= 1024;
      i++;
    }
    return '${v >= 100 ? v.toStringAsFixed(0) : v.toStringAsFixed(1)} ${units[i]}';
  }

  static String speed(int b) => '${bytes(b)}/s';

  static String eta(int seconds) {
    if (seconds <= 0 || seconds >= 8640000) return unknownEta;
    if (seconds < 60) return '剩不到 1 分钟';
    final m = seconds ~/ 60;
    if (m < 60) return '剩 $m 分钟';
    final h = m ~/ 60;
    return m % 60 == 0 ? '剩 $h 小时' : '剩 $h 小时 ${m % 60} 分';
  }

  static String time(int unix) {
    if (unix <= 0) return '—';
    final t = DateTime.fromMillisecondsSinceEpoch(unix * 1000);
    final now = DateTime.now();
    final hm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final day = DateTime(t.year, t.month, t.day);
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return '今天 $hm';
    if (diff == 1) return '昨天 $hm';
    return '${t.month} 月 ${t.day} 日 $hm';
  }
}

/// 中栏任务四行的筛选。「下载中」和页头的「N 个在下载」一致：暂停的不算。
bool _matches(MoDlView v, MoQbitTorrent t) => switch (v) {
      MoDlView.downloading => t.status == MoQbitStatus.downloading || t.status == MoQbitStatus.checking,
      MoDlView.seeding => t.status == MoQbitStatus.seeding,
      MoDlView.error => t.status == MoQbitStatus.error,
      _ => true,
    };

enum _Sort { added, name, progress }

/// 下载页的几个尺寸。
abstract final class MoDlStyle {
  /// 窗口这么宽及以上时任务详情停在右边、列表让出位置；窄了盖在列表上。
  static const double detailDockWidth = 1280;
  static const double detailWidth = 360;
}

/// 任务行主文字：认出来的写「番名 第 N 集」，没认出来的用种子名。
String moDlTitle(MoDownloads d, MoQbitTorrent t) {
  final s = d.subjectOf(t);
  if (s == null) return t.name;
  final ep = t.episode;
  return ep == null ? s.displayName : '${s.displayName} ${MoDlText.episode(moFormatEpisodeNumber(ep))}';
}

/// 下完的任务现在能做的主操作：已入库的「播放」，对到本机来源的「打开位置」。
enum _Main { none, play, open }

_Main _mainOf(MoDownloads d, MoQbitTorrent t) {
  if (!t.finished || t.status == MoQbitStatus.filesGone) return _Main.none;
  if (d.importOf(t).state == MoImportState.imported) return _Main.play;
  if (d.localFolderOfSync(t) != null) return _Main.open;
  return _Main.none;
}

/// 第一次打开下载页停在哪：有订阅时是「全部订阅」，一条都没有时是「全部任务」。同一次运行里再来，停在上次那一项。
///
/// 刚启动时订阅可能还没读出来：先停在「全部订阅」（[MoDownloadsRoute.undecided]），由下载页读完再定。
MoDownloadsRoute moDownloadsStart(MoSubscriptions subs) => subs.subscriptions.isEmpty && subs.loaded
    ? const MoDownloadsRoute()
    : MoDownloadsRoute(view: MoDlView.subscriptions, undecided: !subs.loaded);

/// 去一部番的番剧页：媒体库里有这部番时带着中栏开，没有时开番剧详情页（不带中栏，进历史）。没认出是哪部番时 null。
MoRoute? moShowRoute(int? id, String title, {String name = '', String? back}) {
  if (id == null) return null;
  final inLibrary = MoSeriesIndex.instance.entries.any((e) => e.subjectId == id);
  return inLibrary ? MoRoute.library(subjectId: id) : MoRoute.subject(MoBgmCatalogItem(id: id, name: name, nameCn: title), back: back);
}

/// 下载页：中栏上面一组是订阅（全部订阅、订阅源、记录），下面一组是任务（全部、下载中、做种中、出错）；右栏跟着
/// [MoRoute.downloads] 换。外框外面（测试）用页面自己的路由。
class MoDownloadsPage extends StatefulWidget {
  const MoDownloadsPage({
    super.key,
    required this.active,
    this.downloads,
    this.feeds,
    this.subs,
    this.addAction,
  });

  /// 是不是当前显示的页面（开着时 2 秒同步一次）。
  final bool active;
  final MoDownloads? downloads;

  /// 「订阅源」的数据（测试注入）；默认 [MoFeeds.instance]。
  final MoFeeds? feeds;

  /// 「订阅」「记录」的数据（测试注入）；默认 [MoSubscriptions.instance]。
  final MoSubscriptions? subs;


  /// 外框的 `Ctrl N`：页面把「添加下载」登记在这里，连不上 qBittorrent 时清掉。
  final ValueNotifier<VoidCallback?>? addAction;

  @override
  State<MoDownloadsPage> createState() => _MoDownloadsPageState();
}

class _MoDownloadsPageState extends State<MoDownloadsPage> {
  _Sort _sort = _Sort.added;
  String? _selected;

  /// 任务详情那块面板里放的是连接诊断（两个同时只开一个）。
  bool _diagOpen = false;

  bool get _showDiag => _diagOpen && _d.connection == MoDownloadsConnection.connected;

  void _openDiagnosis() => setState(() {
        _diagOpen = true;
        _selected = null;
      });

  /// 外框外面（测试）的路由；外框里看 [MoNav]，离开下载页时记住最后一个。
  MoDownloadsRoute? _local;
  MoDownloadsRoute? _lastRoute;
  bool _addFeedPending = false;

  /// 「全部订阅」里每部番的集。一直留着，切走再回来马上就有。
  late final MoSubBoards _boards = MoSubBoards(subs: _subs, downloads: _d, library: MoSeriesIndex.instance);

  /// 「已重新连接下载器」点过 × 了。
  bool _repairNoticeClosed = false;

  MoDownloads get _d => widget.downloads ?? MoDownloads.instance;
  MoFeeds get _feeds => widget.feeds ?? MoFeeds.instance;
  MoSubscriptions get _subs => widget.subs ?? MoSubscriptions.instance;

  @override
  void initState() {
    super.initState();
    _d.addListener(_downloadsChanged);
    _feeds.addListener(_subsChanged);
    _subs.addListener(_subsChanged);
    MoAntiLeech.instance.addListener(_subsChanged);
    // 中栏的订阅要先有；打不开库时（比如测试里）就算了。
    unawaited(_readSubs());
    _d.setVisible(widget.active);
    _takeDiagnosisRequest();
  }

  /// 订阅读完了（读不出来也算，按没有订阅）。
  bool _subsRead = false;

  Future<void> _readSubs() async {
    try {
      if (!_subs.loaded) await _subs.load();
    } catch (_) {}
    _subsRead = true;
    _rebuildIfShown();
  }

  /// 打开时还没读出有没有订阅（[MoDownloadsRoute.undecided]）：读完有订阅就留在「全部订阅」，一条都没有才换到「全部任务」。
  /// 换不算一步历史。等的时候用户点了别的，路由已经不是这一条了，不会走到这里。
  bool _stay = false;

  MoDownloadsRoute _decided(MoDownloadsRoute r) {
    if (!r.undecided || _stay || !(_subsRead || _subs.loaded)) return r;
    if (_stay = _subs.subscriptions.isNotEmpty) return r;
    const all = MoDownloadsRoute();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _lastRoute = all;
      final nav = MoNav.maybeOf(context);
      if (nav == null) {
        _local = all;
      } else if (identical(nav.current, r)) {
        nav.replace(all);
      }
    });
    return all;
  }

  /// 设置 → 连接页头的「连接诊断」：回到这一页并打开诊断侧栏。
  void _takeDiagnosisRequest() {
    if (widget.active && MoDlDiagnosisRequest.take()) {
      _diagOpen = true;
      _selected = null;
    }
  }

  @override
  void didUpdateWidget(MoDownloadsPage old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _d.setVisible(widget.active);
    if (!old.active && widget.active) _takeDiagnosisRequest();
    if (old.addAction != widget.addAction && old.addAction?.value == _addFromShortcut) old.addAction!.value = null;
  }

  @override
  void dispose() {
    if (widget.addAction?.value == _addFromShortcut) widget.addAction!.value = null;
    _d.removeListener(_downloadsChanged);
    _feeds.removeListener(_subsChanged);
    _subs.removeListener(_subsChanged);
    MoAntiLeech.instance.removeListener(_subsChanged);
    _d.setVisible(false);
    _boards.dispose();
    _tableScroll.dispose();
    super.dispose();
  }

  /// 页面没露出来（预建好放着、切到别的页、设置盖着）时数据变了不重建、不出帧；露出来时 [didUpdateWidget] 之后照常重建，
  /// 用的就是最新的数据（预建下载页以后，后台轮询时藏着的这一页每次都跟着重建一遍）。
  void _rebuildIfShown() {
    if (mounted && widget.active) setState(() {});
  }

  void _downloadsChanged() => _rebuildIfShown();

  void _subsChanged() => _rebuildIfShown();

  MoDownloadsRoute get _route {
    final nav = MoNav.maybeOf(context);
    if (nav == null) return _decided(_local ??= moDownloadsStart(_subs));
    final current = nav.current;
    if (current is MoDownloadsRoute) _lastRoute = current;
    return _decided(_lastRoute ?? moDownloadsStart(_subs));
  }

  void _go(MoDownloadsRoute r) {
    final nav = MoNav.maybeOf(context);
    if (nav != null) {
      nav.go(r);
    } else {
      setState(() => _local = r);
    }
  }

  /// 找番版本表的「粘贴 RSS」：换到「订阅源」并打开「添加订阅源」。对话框不算一步历史，后退不再把它打开。
  void _handleAddFeed(MoDownloadsRoute r) {
    if (!r.addFeed || _addFeedPending) return;
    _addFeedPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _addFeedPending = false;
      if (!mounted) return;
      const feeds = MoDownloadsRoute(view: MoDlView.feeds);
      _lastRoute = feeds;
      final nav = MoNav.maybeOf(context);
      if (nav != null) {
        nav.replace(feeds);
      } else {
        setState(() => _local = feeds);
      }
      unawaited(moShowAddFeedDialog(context, _feeds));
    });
  }

  void _openSettings([String id = UnifiedSettingEntryIds.downloader]) => MoSettingsRouter.open(id);

  Future<bool> _run(Future<void> Function() action) async {
    try {
      await action();
      return true;
    } on MoQbitException catch (e) {
      if (mounted) BlurSnackBar.show(context, '${MoDlText.actionFailed}${e.kind.name}');
      return false;
    }
  }

  bool _startingQbit = false;

  Future<void> _startQbit() async {
    setState(() => _startingQbit = true);
    await _d.startManaged();
    if (!mounted) return;
    // 结果都写在横幅里：启动失败红横幅，没找到程序黄横幅。
    setState(() => _startingQbit = false);
  }

  Future<void> _add() async {
    await showInViewDialog<void>(
      context: context,
      barrierColor: context.mo.scrimModal,
      builder: (_) => MoAddDownloadDialog(downloads: _d),
    );
  }

  void _addFromShortcut() => unawaited(_add());

  Future<void> _play(MoQbitTorrent t) async {
    final path = await _d.playablePathOf(t);
    if (!mounted) return;
    if (path == null) {
      BlurSnackBar.show(context, MoDlText.playFailed);
      return;
    }
    await moPlayVideoPath(path);
  }

  Future<void> _openLocation(MoQbitTorrent t) async {
    final folder = _d.localFolderOfSync(t);
    if (folder == null) return;
    try {
      await Process.start('explorer.exe', [folder.replaceAll('/', r'\')]);
    } catch (e) {
      if (mounted) BlurSnackBar.show(context, '$e');
    }
  }

  Future<void> _delete(MoQbitTorrent t, {required bool files}) async {
    if (files) {
      final ok = await showInViewDialog<bool>(
        context: context,
        barrierColor: context.mo.scrimModal,
        builder: (_) => _MoDeleteFilesDialog(
          title: MoDlText.deleteTitle,
          confirmLabel: MoDlText.deleteConfirm,
          torrent: t.finished ? t : null,
          body: MoDlText.deleteBody(
            t.contentPath.isNotEmpty ? t.contentPath : t.savePath,
            imported: _d.importOf(t).state == MoImportState.imported,
          ),
        ),
      );
      if (ok != true) return;
    } else if (t.finished) {
      // 删了就不再做种：先让用户看到分享率（保证做种）。没下完的照旧直接删。
      final ok = await showInViewDialog<bool>(
        context: context,
        barrierColor: context.mo.scrimModal,
        builder: (_) => _MoDeleteFilesDialog(
          title: MoDlText.deleteTaskTitle,
          confirmLabel: MoDlText.deleteTaskConfirm,
          torrent: t,
          body: MoDlText.deleteTaskBody,
        ),
      );
      if (ok != true) return;
    }
    if (_selected == t.hash) setState(() => _selected = null);
    final done = await _run(() => _d.delete(t, deleteFiles: files));
    if (done && !files && mounted) BlurSnackBar.show(context, MoDlText.deletedToast);
  }

  /// 任务详情里的「番剧页」：媒体库里有这部番时带着中栏开，没有时开番剧详情页（不带中栏，进历史）。
  void _openSeries(MoBgmSubject s) => _openShow(s.id, s.displayName, name: s.name);

  void _openShow(int? id, String title, {String name = ''}) {
    final to = moShowRoute(id, title, name: name, back: MoRouteText.backDownloads);
    if (to != null) MoNav.maybeOf(context)?.go(to);
  }

  List<MoQbitTorrent> _visible(List<MoQbitTorrent> all, MoDlView view) {
    final list = all.where((t) => _matches(view, t)).toList();
    switch (_sort) {
      case _Sort.added:
        list.sort((a, b) => b.addedOn.compareTo(a.addedOn));
      case _Sort.name:
        list.sort((a, b) => moDlTitle(_d, a).compareTo(moDlTitle(_d, b)));
      case _Sort.progress:
        list.sort((a, b) => a.progress.compareTo(b.progress));
    }
    return list;
  }

  bool get _dimmed {
    final conn = _d.connection;
    return conn != MoDownloadsConnection.connected && conn != MoDownloadsConnection.connecting;
  }

  /// 这一页没露出来时（预建好放着、切到别的页、设置或播放层盖着）最后一次造的样子。路由一变，读路由的页面都会被通知
  /// 重建；藏着的这一页原样给回上一次的部件，下面整棵不重建、不重排（预建下载页以后，首页→媒体库那一帧连带
  /// 重建了藏着的下载列表）。露出来时照常重建，用的是最新的数据。
  Widget? _hiddenBuild;

  @override
  Widget build(BuildContext context) {
    if (widget.active) {
      _hiddenBuild = null;
      return _buildPage(context);
    }
    return _hiddenBuild ??= _buildPage(context);
  }

  Widget _buildPage(BuildContext context) {
    final r = _route;
    _handleAddFeed(r);
    // `Ctrl N`：连着 qBittorrent、这一页在前面时才接（和「添加下载」键是不是灰的一致）。
    final add = widget.active && _d.connection == MoDownloadsConnection.connected ? _addFromShortcut : null;
    if (widget.addAction != null && widget.addAction!.value != add) widget.addAction!.value = add;
    final all = _d.torrents;
    return MoSplitView(
      middle: _middle(context, r, all),
      right: KeyedSubtree(key: ValueKey('mo-dl-right-${r.view.name}'), child: _right(context, r, all)),
    );
  }

  // ------------------------------------------------------------------ 中栏

  Widget _middle(BuildContext context, MoDownloadsRoute r, List<MoQbitTorrent> all) {
    final c = context.mo;
    int count(MoDlView v) => all.where((t) => _matches(v, t)).length;
    final errors = count(MoDlView.error);
    Widget taskRow(MoDlView v, String label, String key) {
      final n = count(v);
      return MoMiddleRow(
        key: ValueKey(key),
        label: label,
        selected: r.view == v,
        onTap: () => _go(MoDownloadsRoute(view: v)),
        // 「出错」的数字是红的。
        trailing: v == MoDlView.error
            ? Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text('$n', style: MoText.num(MoText.micro).copyWith(color: c.statusDanger)),
              )
            : null,
        trailingText: '$n',
      );
    }

    final feedsCount = _feeds.loaded ? _feeds.feeds.length : 0;
    final shows = moSubShows(_subs.subscriptions).length;
    return MoMiddleColumn(
      title: MoDlText.title,
      toolbar: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _connLine(context),
        const SizedBox(height: MoSpace.s4),
        MoButton(
          key: const ValueKey('mo-dl-add'),
          label: MoDlText.add,
          icon: Icons.add_rounded,
          expand: true,
          tooltip: '${MoDlText.add}  Ctrl N',
          onTap: _d.connection == MoDownloadsConnection.connected ? () => unawaited(_add()) : null,
        ),
      ]),
      // 有任务而反吸血没在运行：最下面固定一行提醒，没有关闭键。
      footer: [
        if (MoAntiLeech.instance.reminderFor(hasTasks: all.isNotEmpty)) MoAlReminderRow(antiLeech: MoAntiLeech.instance),
      ],
      children: [
        // 订阅只有一行，不一部番一行：订得多时「任务」会被挤到下面。每部番下到哪了在右栏的表里。
        MoMiddleGroup(label: MoSubText.tabSubs, count: shows == 0 ? null : shows, children: [
          for (final (v, label, key, text) in [
            (MoDlView.subscriptions, MoDlText.allSubs, 'mo-dl-tab-subs', null),
            (MoDlView.feeds, MoSubText.tabFeeds, 'mo-dl-tab-feeds', feedsCount > 0 ? '$feedsCount' : null),
            (MoDlView.records, MoSubText.tabRecords, 'mo-dl-tab-records', null),
          ])
            MoMiddleRow(key: ValueKey(key), label: label, selected: r.view == v, trailingText: text, onTap: () => _go(MoDownloadsRoute(view: v))),
        ]),
        MoMiddleGroup(label: MoDlText.groupTasks, children: [
          taskRow(MoDlView.all, MoDlText.all, 'mo-dl-tab-tasks'),
          taskRow(MoDlView.downloading, MoDlText.downloading, 'mo-dl-filter-downloading'),
          taskRow(MoDlView.seeding, MoDlText.seeding, 'mo-dl-filter-seeding'),
          // 「出错」是 0 时不显示这一行。
          if (errors > 0) taskRow(MoDlView.error, MoDlText.error, 'mo-dl-filter-error'),
        ]),
      ],
    );
  }

  /// 中栏头上的连接状态：圆点加一句，点了进设置 → 下载器。
  Widget _connLine(BuildContext context) {
    final c = context.mo;
    final conn = _d.connection;
    final server = _d.server;
    final connected = conn == MoDownloadsConnection.connected;
    final (Color dot, String label) = _d.managedMissing
        ? (c.statusDanger, MoDlText.headerMissing)
        : _d.managed.updating && !connected
            ? (c.textTertiary, MoDlSetText.bannerUpdating)
        : _d.managedNotRunning
            ? (c.textTertiary, MoDlText.connNotRunning)
            : connected
                ? (c.statusSuccess, [MoDlText.connLine(server.dlSpeed, server.upSpeed), if (server.altSpeedLimits) MoDlText.limited].join(' · '))
                : conn == MoDownloadsConnection.connecting
                    ? (c.textTertiary, '下载器')
                    : (c.statusWarning, MoDlText.connLost);
    // 中栏 224 宽时放不下：去掉「qBittorrent · 」，只留圆点和两个速度。没在运行那句不变。
    final short = connected
        ? [MoDlText.connSpeeds(server.dlSpeed, server.upSpeed), if (server.altSpeedLimits) MoDlText.limited].join(' · ')
        : label;
    return MoPressable(
      key: const ValueKey('mo-dl-conn'),
      onTap: () => _openSettings(),
      tooltip: MoDlText.goSettings,
      semanticLabel: label,
      focusInset: true,
      builder: (context, state) {
        final style = MoText.num(MoText.caption).copyWith(color: state.hovered ? c.textPrimary : c.textSecondary);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4),
          child: LayoutBuilder(builder: (context, box) {
            final room = box.maxWidth - 6 - MoSpace.s3;
            final painter = TextPainter(
              text: TextSpan(text: label, style: style),
              maxLines: 1,
              textDirection: TextDirection.ltr,
              textScaler: MediaQuery.textScalerOf(context),
            )..layout();
            final fits = painter.width <= room;
            painter.dispose();
            return Row(children: [
              Container(width: 6, height: 6, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
              const SizedBox(width: MoSpace.s3),
              Flexible(
                child: Text(
                  fits ? label : short,
                  key: const ValueKey('mo-dl-summary'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
              ),
            ]);
          }),
        );
      },
    );
  }

  // ------------------------------------------------------------------ 右栏

  Widget _right(BuildContext context, MoDownloadsRoute r, List<MoQbitTorrent> all) {
    final px = moContentPaddingX(context);
    Widget padded(Widget child) => Padding(
          padding: EdgeInsets.fromLTRB(px, MoSize.layout.contentPaddingTop, px, MoSpace.s6),
          child: child,
        );
    switch (r.view) {
      case MoDlView.subscriptions:
        return padded(MoSubsPage(
          subs: _subs,
          downloads: _d,
          boards: _boards,
          active: widget.active,
          onOpen: (show) => show.subjectId == null
              ? unawaited(_openSubscription(show.subs.first.id))
              : _openShow(show.subjectId, show.title),
          onGoFeeds: () => _go(const MoDownloadsRoute(view: MoDlView.feeds)),
          onGoTasks: () => _go(const MoDownloadsRoute()),
        ));
      case MoDlView.feeds:
        // 订阅源的空状态里已经有主按钮，页头就不再放一个。
        final feedsLoaded = _feeds.loaded && _feeds.feeds.isNotEmpty;
        return padded(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _pageHeader(context, MoSubText.tabFeeds, feedsLoaded ? '${_feeds.feeds.length}' : null, actions: [
            if (feedsLoaded)
              MoButton(
                key: const ValueKey('mo-feed-add-open'),
                label: MoFeedText.addFeed,
                icon: Icons.add_rounded,
                small: true,
                onTap: () => unawaited(moShowAddFeedDialog(context, _feeds)),
              ),
          ]),
          const SizedBox(height: MoSpace.s6),
          Expanded(
            child: MoFeedsPanel(
              feeds: _feeds,
              downloads: _d,
              subs: _subs,
              banner: _dimmed ? _banner(context, _d.connection) : null,
              onSubscribe: (g) => unawaited(moShowSubscribe(context,
                  subs: _subs,
                  downloads: _d,
                  work: g,
                  onGoSee: () => _go(const MoDownloadsRoute(view: MoDlView.subscriptions)),
                  onGoTasks: () => _go(const MoDownloadsRoute()))),
              onOpenSub: (id) => unawaited(_openSubscription(id)),
            ),
          ),
        ]));
      case MoDlView.records:
        return padded(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _pageHeader(context, MoSubText.tabRecords, null),
          const SizedBox(height: MoSpace.s6),
          Expanded(child: MoRecordsPanel(subs: _subs)),
        ]));
      default:
        return _tasks(context, r, all, padded);
    }
  }

  /// 打开一条订阅那部番的订阅框。
  Future<void> _openSubscription(String id) async {
    MoSubShow? show() => moSubShows(_subs.subscriptions).where((x) => x.subs.any((s) => s.id == id)).firstOrNull;
    String progress() => switch (show()) { final s? => moEpSummary(_boards.boardOf(s)?.aired ?? const []), _ => '' };
    final s = show();
    if (s == null) return;
    await moOpenSubscription(context, id,
        subs: _subs,
        downloads: _d,
        // 这一页还没读过下到哪了：读一遍。
        progress: s.subjectId == null || _boards.boardOf(s) != null ? progress() : _boards.reload().then((_) => progress()),
        onGoTasks: () => _go(const MoDownloadsRoute()));
  }

  /// 右栏的页头：标题、灰字，右边这一项自己的操作。
  Widget _pageHeader(BuildContext context, String title, String? meta, {List<Widget> actions = const []}) {
    final c = context.mo;
    return SizedBox(
      height: 36,
      child: Row(children: [
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Text(title, style: MoText.titleLg.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
            if (meta != null) ...[
              const SizedBox(width: MoSpace.s5),
              Flexible(
                child: Text(meta,
                    key: const ValueKey('mo-dl-page-meta'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MoText.num(MoText.bodySm).copyWith(color: c.textSecondary)),
              ),
            ],
          ]),
        ),
        for (final (i, a) in actions.indexed) ...[if (i > 0) const SizedBox(width: MoSpace.s3), a],
      ]),
    );
  }

  String _viewTitle(MoDlView v) => switch (v) {
        MoDlView.downloading => MoDlText.downloading,
        MoDlView.seeding => MoDlText.seeding,
        MoDlView.error => MoDlText.error,
        _ => MoDlText.allTasks,
      };

  /// 从番剧页来的：只列一部番的任务，筛选片点 × 回到全部。
  Widget _subjectChip(MoDownloadsRoute r) => Align(
        alignment: Alignment.centerLeft,
        child: MoFilterChip(
          key: const ValueKey('mo-dl-subject'),
          label: r.subjectName.isEmpty ? MoDlText.oneSeries : r.subjectName,
          trailingIcon: Icons.close_rounded,
          selected: true,
          onTap: () => _go(MoDownloadsRoute(view: r.view)),
        ),
      );

  final ScrollController _tableScroll = ScrollController();

  /// 已经照着打开过详情的那一次路由；同一次只开一次，关掉以后不会又弹回来。
  MoDownloadsRoute? _openedFor;

  /// 「查看」带着任务来的：打开它的详情，滚到看得见。任务还没读到时等读到。
  void _openRouteTask(MoDownloadsRoute r, List<MoQbitTorrent> list) {
    final hash = r.task;
    if (hash == null || identical(_openedFor, r)) return;
    final i = list.indexWhere((t) => t.hash == hash);
    if (i < 0) return;
    _openedFor = r;
    _selected = hash;
    _diagOpen = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_tableScroll.hasClients) return;
      final p = _tableScroll.position;
      final top = i * _MoTaskRow.height;
      if (top >= p.pixels && top + _MoTaskRow.height <= p.pixels + p.viewportDimension) return;
      p.jumpTo((top - (p.viewportDimension - _MoTaskRow.height) / 2).clamp(0.0, p.maxScrollExtent));
    });
  }

  Widget _tasks(BuildContext context, MoDownloadsRoute r, List<MoQbitTorrent> every, Widget Function(Widget) padded) {
    final c = context.mo;
    final view = r.view;
    final all = r.subjectId == null ? every : [for (final t in every) if (t.subjectId == r.subjectId) t];
    final conn = _d.connection;
    final connected = conn == MoDownloadsConnection.connected;
    final server = _d.server;
    final list = _visible(all, view);
    _openRouteTask(r, list);
    final active = list.where((t) => t.status == MoQbitStatus.downloading).length;
    final selected = list.where((t) => t.hash == _selected).firstOrNull;
    final panelOpen = selected != null || _showDiag;
    final docked = MediaQuery.sizeOf(context).width >= MoDlStyle.detailDockWidth;
    final page = padded(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _pageHeader(context, _viewTitle(view), all.isEmpty ? null : MoDlText.taskCount(list.length, connected ? active : 0), actions: [
        // 没有任务时不出排序。
        if (all.isNotEmpty)
          MoSelect<_Sort>(
            value: _sort,
            semanticLabel: MoDlText.sort,
            prefix: MoDlText.sort,
            options: const [
              MoSelectOption(_Sort.added, MoDlText.sortAdded),
              MoSelectOption(_Sort.name, MoDlText.sortName),
              MoSelectOption(_Sort.progress, MoDlText.sortProgress),
            ],
            onChanged: (v) => setState(() => _sort = v),
          ),
        // 限速：连不上和没有任务时不显示。开着时图标右边多「限速中」（上传也被限制，保证做种）。
        if (connected && all.isNotEmpty)
          if (server.altSpeedLimits)
            MoPressable(
              key: const ValueKey('mo-dl-speed-limit'),
              onTap: () => unawaited(_run(_d.toggleSpeedLimits)),
              tooltip: MoDlText.speedLimitTip,
              selected: true,
              semanticLabel: MoDlText.speedLimitTip,
              builder: (context, state) => Container(
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4),
                decoration: BoxDecoration(color: c.stateSelected, borderRadius: BorderRadius.circular(MoRadius.md)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.speed_rounded, size: MoSize.icon.sm, color: c.textPrimary),
                  const SizedBox(width: MoSpace.s3),
                  Text(MoDlText.limited, style: MoText.bodySm.copyWith(color: c.textPrimary)),
                ]),
              ),
            )
          else
            MoIconButton(
              key: const ValueKey('mo-dl-speed-limit'),
              icon: Icons.speed_rounded,
              tooltip: MoDlText.speedLimitTip,
              onTap: () => unawaited(_run(_d.toggleSpeedLimits)),
            ),
        // 连接诊断：连不上 qBittorrent 时不出。
        if (connected)
          MoDiagIconButton(
            downloads: _d,
            open: _showDiag,
            onTap: () => setState(() {
              _diagOpen = !_showDiag;
              if (_diagOpen) _selected = null;
            }),
          ),
      ]),
      const SizedBox(height: MoSpace.s6),
      if (_d.managed.repairedAt != null && !_repairNoticeClosed && !_dimmed) ...[
        _repairedNotice(context),
        const SizedBox(height: MoSpace.s5),
      ],
      if (_dimmed) ...[_banner(context, conn), const SizedBox(height: MoSpace.s5)],
      if (r.subjectId != null) ...[_subjectChip(r), const SizedBox(height: MoSpace.s5)],
      Expanded(child: _table(context, list, compact: panelOpen && docked)),
    ]));
    if (!panelOpen) return page;
    // 连接诊断和任务详情在同一栏里，样子一样：贴边、到头、只有左边一条线。
    final panel = _showDiag
        ? MoDiagPanel(downloads: _d, card: false, onClose: () => setState(() => _diagOpen = false))
        : _MoDownloadDetail(
            key: ValueKey('mo-dl-detail-${selected!.hash}'),
            downloads: _d,
            subs: _subs,
            torrent: selected,
            onClose: () => setState(() => _selected = null),
            onOpenSettings: _openSettings,
            onPlay: () => unawaited(_play(selected)),
            onOpenLocation: () => unawaited(_openLocation(selected)),
            onOpenDiagnosis: _openDiagnosis,
            onStop: () => unawaited(_run(() => _d.stop(selected))),
            onStart: () => unawaited(_run(() => _d.start(selected))),
            onDelete: (files) => unawaited(_delete(selected, files: files)),
            onOpenSeries: MoNav.maybeOf(context) == null ? null : _openSeries,
            onOpenSubscription: (id) => unawaited(_openSubscription(id)),
          );
    final box = Container(
      key: const ValueKey('mo-dl-panel'),
      width: MoDlStyle.detailWidth,
      decoration: BoxDecoration(
        color: c.surfaceCanvas,
        border: Border(left: BorderSide(color: c.borderSubtle)),
        boxShadow: docked ? null : context.moShadows.overlay,
      ),
      child: panel,
    );
    // `Esc` 关掉任务详情（或连接诊断）。
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () => setState(() {
              _selected = null;
              _diagOpen = false;
            }),
      },
      child: Focus(
        autofocus: true,
        child: docked
            ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: page), box])
            : Stack(children: [Positioned.fill(child: page), Positioned(top: 0, bottom: 0, right: 0, child: box)]),
      ),
    );
  }

  /// 下载器不认摩多存的密码、摩多自己修好了：中性的一行，可以关掉，不弹窗。
  Widget _repairedNotice(BuildContext context) {
    final c = context.mo;
    return Container(
      key: const ValueKey('mo-dl-repaired'),
      padding: const EdgeInsets.only(left: MoSpace.s6, right: MoSpace.s3, top: MoSpace.s2, bottom: MoSpace.s2),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        border: Border.all(color: c.borderSubtle),
        borderRadius: BorderRadius.circular(MoRadius.md),
      ),
      child: Row(children: [
        Icon(Icons.info_outline_rounded, size: MoSize.icon.sm, color: c.textTertiary),
        const SizedBox(width: MoSpace.s4),
        Expanded(child: Text(MoDlText.repaired, style: MoText.bodySm.copyWith(color: c.textPrimary))),
        MoIconButton(
          key: const ValueKey('mo-dl-repaired-close'),
          icon: Icons.close_rounded,
          tooltip: MoDlText.close,
          onTap: () => setState(() => _repairNoticeClosed = true),
        ),
      ]),
    );
  }

  Widget _banner(BuildContext context, MoDownloadsConnection conn) {
    final c = context.mo;
    // 随摩多带的下载组件不在：黄色横幅，设置里也修不好，不给按钮。
    if (_d.managedMissing) {
      return Container(
        key: const ValueKey('mo-dl-banner-missing'),
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
        decoration: BoxDecoration(color: c.statusDangerSubtle, borderRadius: BorderRadius.circular(MoRadius.md)),
        child: Row(children: [
          Icon(Icons.error_outline_rounded, size: MoSize.icon.sm, color: c.statusDanger),
          const SizedBox(width: MoSpace.s4),
          Expanded(child: Text(MoDlText.missingBanner, style: MoText.bodySm.copyWith(color: c.textPrimary))),
        ]),
      );
    }
    // 正在换版本（单独更新）：下载器停一小会儿，中性横幅、转圈，不给键。
    if (_d.managed.updating) {
      return Container(
        key: const ValueKey('mo-dl-banner-updating'),
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
        decoration: BoxDecoration(
          color: c.surfaceRaised,
          border: Border.all(color: c.borderSubtle),
          borderRadius: BorderRadius.circular(MoRadius.md),
        ),
        child: Row(children: [
          SizedBox(
            width: MoSize.icon.sm,
            height: MoSize.icon.sm,
            child: CircularProgressIndicator(strokeWidth: 2, color: c.textTertiary),
          ),
          const SizedBox(width: MoSpace.s4),
          Expanded(child: Text(MoDlSetText.bannerUpdating, style: MoText.bodySm.copyWith(color: c.textPrimary))),
        ]),
      );
    }
    // 托管模式下 qBittorrent 只是没在运行：不是出错，用中性横幅。
    // 测试配置下没显式打开的自带 nox 不启动：不带「启动 qBittorrent」，文字后面接一句。
    if (_d.managedNotRunning) {
      final blocked = _d.managed.startBlocked;
      return Container(
        key: const ValueKey('mo-dl-banner-idle'),
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
        decoration: BoxDecoration(
          color: c.surfaceRaised,
          border: Border.all(color: c.borderSubtle),
          borderRadius: BorderRadius.circular(MoRadius.md),
        ),
        child: Row(children: [
          Icon(Icons.info_outline_rounded, size: MoSize.icon.sm, color: c.textTertiary),
          const SizedBox(width: MoSpace.s4),
          Expanded(
            child: Text(blocked ? '${MoDlText.notRunningBanner}。${MoDlText.blockedInTestSuffix}' : MoDlText.notRunningBanner,
                style: MoText.bodySm.copyWith(color: c.textPrimary)),
          ),
          if (!blocked) ...[
            const SizedBox(width: MoSpace.s5),
            MoButton(
              key: const ValueKey('mo-dl-start-qbit'),
              label: MoDlText.startQbit,
              small: true,
              onTap: _startingQbit ? null : () => unawaited(_startQbit()),
            ),
          ],
        ]),
      );
    }
    final failed = _d.managedMode ? MoManagedText.startResult(_d.managed.lastStartResult ?? MoQbitStartResult.ready) : '';
    // 启动失败：「下载器启动失败：原因」加「重试」，不给「检查设置」。
    final startFailed = failed.isNotEmpty && conn == MoDownloadsConnection.unreachable;
    final text = startFailed
        ? '下载器$failed'
        : switch (conn) {
            MoDownloadsConnection.authFailed => MoDlText.authFailed,
            MoDownloadsConnection.banned => MoDlText.banned,
            MoDownloadsConnection.tooOld => MoDlText.tooOld,
            _ => MoDlText.unreachable,
          };
    return Container(
      key: const ValueKey('mo-dl-banner'),
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
      decoration: BoxDecoration(
        color: c.statusDangerSubtle,
        borderRadius: BorderRadius.circular(MoRadius.md),
      ),
      child: Row(children: [
        Icon(Icons.error_outline_rounded, size: MoSize.icon.sm, color: c.statusDanger),
        const SizedBox(width: MoSpace.s4),
        Expanded(child: Text(text, style: MoText.bodySm.copyWith(color: c.textPrimary))),
        const SizedBox(width: MoSpace.s5),
        // 只给「重试」：这一份是摩多管的，设置里没有用户能改的连接项。连不上时的「重试」
        // 是再启动一次；登录被拒之类是重新连。
        MoButton(
          key: const ValueKey('mo-dl-retry'),
          label: MoDlText.retry,
          small: true,
          onTap: _startingQbit
              ? null
              : () => unawaited(_d.managedMode && conn == MoDownloadsConnection.unreachable ? _startQbit() : _d.load()),
        ),
      ]),
    );
  }

  Widget _table(BuildContext context, List<MoQbitTorrent> list, {required bool compact}) {
    final c = context.mo;
    final head = MoText.caption.copyWith(color: c.textTertiary);
    if (_d.torrents.isEmpty && _d.connection == MoDownloadsConnection.connected) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(MoDlText.emptyTitle, style: MoText.title.copyWith(color: c.textPrimary)),
          const SizedBox(height: MoSpace.s3),
          Text(MoDlText.emptyBody, style: MoText.bodySm.copyWith(color: c.textSecondary)),
          const SizedBox(height: MoSpace.s6),
          MoButton(
              key: const ValueKey('mo-dl-empty-add'),
              label: MoDlText.add,
              icon: Icons.add_rounded,
              kind: MoButtonKind.primary,
              onTap: () => unawaited(_add())),
        ]),
      );
    }
    if (list.isEmpty) {
      if (_d.torrents.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: MoSpace.s4),
        child: Text(MoDlText.noneHere, key: const ValueKey('mo-dl-none-here'), style: MoText.bodySm.copyWith(color: c.textTertiary)),
      );
    }
    // 列宽：「任务」占 38%，「状态」吃掉剩下的宽度。表格不套框（列标题栏
    // 照来源目录的样子）：标题栏直接放在页面上、下面一条细线，行和行之间一条细线。
    return LayoutBuilder(builder: (context, box) {
      final taskWidth = _MoTaskRow.taskWidthFor(box.maxWidth);
      // 中栏占了位置以后，窄窗口里表格放不下速度、剩余两列：和详情停靠时一样去掉（状态那一列放不下标签会溢出）。
      final narrow = compact || box.maxWidth < 720;
      return Align(
        alignment: Alignment.topCenter,
        child: Container(
          key: const ValueKey('mo-dl-table'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
              child: Row(children: [
                SizedBox(width: taskWidth, child: Text(MoDlText.colTask, style: head)),
                const SizedBox(width: MoSpace.s5),
                Expanded(child: Text(MoDlText.colStatus, style: head)),
                if (!narrow) ...[
                  SizedBox(width: _MoTaskRow.speedWidth, child: Text(MoDlText.colSpeed, style: head)),
                  SizedBox(width: _MoTaskRow.etaWidth, child: Text(MoDlText.colEta, style: head)),
                ],
                const SizedBox(width: _MoTaskRow.actionsWidth),
              ]),
            ),
            // 只建看得见的行（原来 shrinkWrap 的 ListView 每次刷新都把几十行全建、全排一遍，下载器一秒同步一次，
            // 几十个任务时下载页一直在出 20～30 毫秒的帧；切「下载中 / 全部」时也是）。
            Expanded(
              child: ListView.builder(
                controller: _tableScroll,
                itemCount: list.length,
                itemBuilder: (context, i) {
                  final t = list[i];
                  return _MoTaskRow(
                      key: ValueKey('mo-dl-row-${t.hash}'),
                      downloads: _d,
                      torrent: t,
                      compact: narrow,
                      last: i == list.length - 1,
                      taskWidth: taskWidth,
                      selected: t.hash == _selected,
                      onTap: () => setState(() {
                        _selected = _selected == t.hash ? null : t.hash;
                        _diagOpen = false;
                      }),
                      onStop: () => unawaited(_run(() => _d.stop(t))),
                      onStart: () => unawaited(_run(() => _d.start(t))),
                      onPlay: () => unawaited(_play(t)),
                      onOpenLocation: () => unawaited(_openLocation(t)),
                      onDelete: (files) => unawaited(_delete(t, files: files)),
                    );
                },
              ),
            ),
          ]),
        ),
      );
    });
  }
}

/// 「连文件一起删除？」：按钮写全、危险色，打开时焦点在「取消」。
/// 删除确认框。[torrent] 不为空时（已下完的）最前面一句写分享率和已上传量，分享率不到 1
/// 用黄字（保证做种）。
class _MoDeleteFilesDialog extends StatelessWidget {
  const _MoDeleteFilesDialog({required this.body, required this.title, required this.confirmLabel, this.torrent});
  final String body;
  final String title;
  final String confirmLabel;
  final MoQbitTorrent? torrent;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final t = torrent;
    final style = MoText.body.copyWith(color: c.textSecondary);
    return MoDialogFrame(
      width: MoSize.layout.dialogWidthSm,
      title: title,
      autofocus: false,
      body: Text.rich(
        TextSpan(children: [
          if (t != null) ...[
            const TextSpan(text: '分享率 '),
            TextSpan(
              text: t.ratio.toStringAsFixed(2),
              style: TextStyle(color: t.ratio < 1 ? c.statusWarning : c.textPrimary),
            ),
            TextSpan(text: '，已上传 ${MoDlText.bytes(t.uploaded)}。'),
          ],
          TextSpan(text: body),
        ]),
        key: const ValueKey('mo-dl-delete-body'),
        style: style,
      ),
      actions: [
        MoButton(
          key: const ValueKey('mo-dl-delete-cancel'),
          label: MoDlText.cancel,
          kind: MoButtonKind.ghost,
          autofocus: true,
          onTap: () => Navigator.of(context).pop(false),
        ),
        MoButton(
          key: const ValueKey('mo-dl-delete-confirm'),
          label: confirmLabel,
          // 只删任务用普通主按钮，红色留给会删文件的那个。
          kind: confirmLabel == MoDlText.deleteTaskConfirm ? MoButtonKind.primary : MoButtonKind.danger,
          onTap: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}

class _MenuItem {
  const _MenuItem(this.key, this.label, this.onTap, {this.hint, this.danger = false, this.dividerBefore = false});
  final String key;
  final String label;
  final VoidCallback? onTap;
  final String? hint;
  final bool danger;
  final bool dividerBefore;
}

class _MoMoreMenu extends StatefulWidget {
  const _MoMoreMenu({super.key, required this.items});

  final List<_MenuItem> items;

  @override
  State<_MoMoreMenu> createState() => _MoMoreMenuState();
}

class _MoMoreMenuState extends State<_MoMoreMenu> {
  // 点开时焦点进菜单，Esc 关掉、焦点回到「更多」。
  final MoMenuFocus _focus = MoMenuFocus();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final items = widget.items;
    return MenuAnchor(
      onClose: _focus.onClose,
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(c.surfaceOverlay),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(0),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(MoSpace.s2)),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MoRadius.lg),
          side: BorderSide(color: c.borderDefault),
        )),
      ),
      menuChildren: [
        _focus.wrap([
        for (final i in items) ...[
          if (i.dividerBefore) Divider(height: MoSpace.s4, thickness: 1, color: c.borderSubtle),
          moMenuItemTheme(context, MenuItemButton(
            key: ValueKey(i.key),
            onPressed: i.onTap,
            style: moMenuItemStyle(context),
            trailingIcon: i.hint == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(left: MoSpace.s6),
                    child: Text(i.hint!, style: MoText.caption.copyWith(color: c.textTertiary)),
                  ),
            child: Text(i.label,
                style: MoText.bodySm.copyWith(
                    color: i.onTap == null ? c.textDisabled : (i.danger ? c.statusDanger : c.textPrimary))),
          )),
        ],
        ]),
      ],
      builder: (context, controller, _) => MoIconButton(
        icon: Icons.more_horiz_rounded,
        tooltip: MoDlText.more,
        focusNode: _focus.button,
        onTap: () => controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}

class MoDlPoster extends StatelessWidget {
  const MoDlPoster({super.key, required this.path, required this.recognized, this.width = 32, this.radius = 2});
  final String? path;
  final bool recognized;

  /// 宽度；高按 2:3。
  final double width;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    // 没有海报时的占位：`surface.sunken` 底加 `border.subtle`，放在卡片上也看得出；
    // 认不出是哪部番的放文件图标。
    Widget placeholder({bool file = false}) => Container(
          key: file ? const ValueKey('mo-dl-poster-file') : const ValueKey('mo-dl-poster-empty'),
          width: width,
          height: width * 1.5,
          decoration: BoxDecoration(
            color: c.surfaceSunken,
            border: Border.all(color: c.borderSubtle),
            borderRadius: BorderRadius.circular(radius),
          ),
          child: file ? Icon(Icons.insert_drive_file_outlined, size: 16, color: c.textTertiary) : null,
        );
    if (!recognized) return placeholder(file: true);
    if (path == null) return placeholder();
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: width,
        height: width * 1.5,
        child: Image.file(File(path!), fit: BoxFit.cover, errorBuilder: (_, __, ___) => placeholder()),
      ),
    );
  }
}

class _MoTaskRow extends StatelessWidget {
  const _MoTaskRow({
    super.key,
    required this.downloads,
    required this.torrent,
    required this.compact,
    required this.taskWidth,
    required this.selected,
    this.last = false,
    required this.onTap,
    required this.onStop,
    required this.onStart,
    required this.onPlay,
    required this.onOpenLocation,
    required this.onDelete,
  });

  static const double height = 60;
  static const double speedWidth = 96;

  /// 「任务」那一列占表格宽的 38%（含左边距）。
  static double taskWidthFor(double tableWidth) => (tableWidth * 0.38 - MoSpace.s5).clamp(160, double.infinity);
  static const double etaWidth = 104;
  static const double actionsWidth = 120;

  final MoDownloads downloads;
  final MoQbitTorrent torrent;
  final bool compact;
  final double taskWidth;
  final bool selected;

  /// 框里的最后一行（不画底线，框自己有边）。
  final bool last;
  final VoidCallback onTap;
  final VoidCallback onStop;
  final VoidCallback onStart;
  final VoidCallback onPlay;
  final VoidCallback onOpenLocation;
  final ValueChanged<bool> onDelete;

  Widget? _main() {
    final t = torrent;
    switch (_mainOf(downloads, t)) {
      case _Main.play:
        return MoButton(key: ValueKey('mo-dl-play-${t.hash}'), label: MoDlText.play, kind: MoButtonKind.ghost, small: true, onTap: onPlay);
      case _Main.open:
        return MoButton(
            key: ValueKey('mo-dl-open-${t.hash}'), label: MoDlText.openLocation, kind: MoButtonKind.ghost, small: true, onTap: onOpenLocation);
      case _Main.none:
        break;
    }
    // 连不上时不出点了只会报错的「暂停」「继续」「重试」。
    if (downloads.connection != MoDownloadsConnection.connected) return null;
    if (t.status == MoQbitStatus.error || t.status == MoQbitStatus.filesGone) {
      return MoButton(
          label: t.status == MoQbitStatus.filesGone ? MoDlText.again : MoDlText.retry, kind: MoButtonKind.ghost, small: true, onTap: onStart);
    }
    if (t.finished) return null;
    if (t.status == MoQbitStatus.paused || t.status == MoQbitStatus.queued) {
      return MoButton(key: ValueKey('mo-dl-resume-${t.hash}'), label: MoDlText.resume, kind: MoButtonKind.ghost, small: true, onTap: onStart);
    }
    return MoButton(key: ValueKey('mo-dl-pause-${t.hash}'), label: MoDlText.pause, kind: MoButtonKind.ghost, small: true, onTap: onStop);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final t = torrent;
    final recognized = downloads.subjectOf(t) != null;
    final title = moDlTitle(downloads, t);
    final main = _main();
    final live = downloads.connection == MoDownloadsConnection.connected;
    final speed = !live
        ? '—'
        : t.status == MoQbitStatus.downloading
            ? MoDlText.speed(t.dlspeed)
            : (t.upspeed > 0 ? '↑ ${MoDlText.speed(t.upspeed)}' : '—');
    final eta = !live || t.finished ? '—' : MoDlText.eta(t.eta);
    // 读屏：一行只有行本身和右边的按钮两个节点，海报、两行字、状态、速度、剩余时间都写进行的说明（语义树：
    // 切到下载页那一帧给每个节点算位置，一行原来七八个节点）。
    final status = t.finished && t.status != MoQbitStatus.filesGone ? () {
      final (tag, seed) = moDlFinishedTexts(downloads, t);
      return '$tag · $seed';
    }() : moDlProgressLine(downloads, t);
    final a11y = [
      title,
      if ((recognized || t.subjectId != null) && t.name != title) t.name,
      status,
      if (!compact && speed != '—') '速度 $speed',
      if (!compact && eta != '—') '剩余 $eta',
    ].join('，');
    return MoPressable(
      onTap: onTap,
      selected: selected,
      semanticLabel: a11y,
      builder: (context, state) => Container(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5),
        decoration: BoxDecoration(
          color: selected ? c.stateSelected : (state.hovered ? c.stateHover : Colors.transparent),
          border: last ? null : Border(bottom: BorderSide(color: c.borderSubtle)),
        ),
        child: Row(children: [
          ExcludeSemantics(child: SizedBox(
            width: taskWidth,
            child: Row(children: [
              MoDlPoster(path: downloads.posterOf(t), recognized: t.subjectId != null, radius: 4),
              const SizedBox(width: MoSpace.s5),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
                    if (recognized || t.subjectId != null)
                      Text(t.name,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.caption.copyWith(color: c.textTertiary)),
                  ],
                ),
              ),
            ]),
          )),
          const SizedBox(width: MoSpace.s5),
          Expanded(child: ExcludeSemantics(child: _MoStatusCell(downloads: downloads, torrent: t))),
          if (!compact) ...[
            SizedBox(
              width: speedWidth,
              // 连不上时不显示上一次的速度和剩余时间。
              child: ExcludeSemantics(child: Text(speed, style: MoText.bodySm.copyWith(color: c.textSecondary))),
            ),
            SizedBox(
              width: etaWidth,
              child: ExcludeSemantics(child: Text(eta, style: MoText.bodySm.copyWith(color: c.textSecondary))),
            ),
          ],
          SizedBox(
            width: actionsWidth,
            child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              if (main != null) main,
              // 更多菜单里只有两项删除，连不上时都不出，菜单空了「更多」键也不出。
              if (live)
                _MoMoreMenu(
                key: ValueKey('mo-dl-row-more-${t.hash}'),
                items: [
                  _MenuItem('mo-dl-delete-${t.hash}', MoDlText.deleteTask, () => onDelete(false),
                      hint: MoDlText.keepFiles, dividerBefore: false),
                  _MenuItem('mo-dl-delete-files-${t.hash}', MoDlText.deleteWithFiles, () => onDelete(true), danger: true),
                ],
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// 完成的任务：标签（入没入库）和做种那一行字（保证做种：标签只说入没入库，后面一行字说做种和
/// 分享率；做种不是警告，不用「做种中」标签）。任务行的读屏说明也用它。
(String, String) moDlFinishedTexts(MoDownloads downloads, MoQbitTorrent t) {
  final live = downloads.connection == MoDownloadsConnection.connected;
  final imp = downloads.importOf(t);
  final tag = imp.state == MoImportState.imported ? MoDlText.imported : MoDlText.completedTag;
  final seed = !live
      ? '${t.status == MoQbitStatus.seeding ? MoDlText.notSeeding : '已停止做种'} · 分享率 ${t.ratio.toStringAsFixed(2)}'
      : t.status == MoQbitStatus.checking
          ? '校验中 · 分享率 ${t.ratio.toStringAsFixed(2)}'
          : MoDlText.seedLine(t.status == MoQbitStatus.seeding, t.ratio);
  return (tag, seed);
}

/// 没完成的任务进度条下面那一行字。任务行的读屏说明也用它。
String moDlProgressLine(MoDownloads downloads, MoQbitTorrent t) {
  final live = downloads.connection == MoDownloadsConnection.connected;
  final pct = '${(t.progress * 100).floor()}%';
  return switch (t.status) {
    MoQbitStatus.error => '出错：${t.state == 'missingFiles' ? MoDlText.filesGone : '下载器报告错误'}',
    MoQbitStatus.filesGone => MoDlText.filesGone,
    MoQbitStatus.paused => '$pct · 暂停',
    MoQbitStatus.queued => '$pct · 排队',
    MoQbitStatus.checking => '$pct · 校验中',
    _ when !live => '${MoDlText.notDownloading} · $pct · ${MoDlText.bytes(t.have)} / ${MoDlText.bytes(t.size)}',
    _ => '$pct · ${MoDlText.bytes(t.have)} / ${MoDlText.bytes(t.size)}',
  };
}

class _MoStatusCell extends StatelessWidget {
  const _MoStatusCell({required this.downloads, required this.torrent, this.eta});
  final MoDownloads downloads;
  final MoQbitTorrent torrent;

  /// 任务详情里那一行字右边的「剩 3 分钟」。
  final String? eta;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final t = torrent;
    // qBittorrent 没在运行：进度条变灰，「下载中」写成「未在下载」、「做种中」写成「没有在做种」。
    final live = downloads.connection == MoDownloadsConnection.connected;
    if (t.finished && t.status != MoQbitStatus.filesGone) {
      final imp = downloads.importOf(t);
      final (tag, seed) = moDlFinishedTexts(downloads, t);
      // 第二行只在入库有问题时出：黄字「没有入库：…」、红字「没能入库：…」。
      final (String reason, Color reasonColor) = switch (imp.state) {
        MoImportState.notInScope => (MoDlText.notInScopeShort, c.statusWarning),
        MoImportState.unmapped => (MoDlText.unmappedShort, c.statusWarning),
        MoImportState.failed => (MoDlText.failedLine(imp.message), c.statusDanger),
        _ => ('', c.textTertiary),
      };
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            MoTag(tag),
            const SizedBox(width: MoSpace.s4),
            Flexible(
              child: Text(seed,
                  key: ValueKey('mo-dl-seed-${t.hash}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MoText.caption.copyWith(color: c.textTertiary)),
            ),
          ]),
          if (reason.isNotEmpty) ...[
            const SizedBox(height: MoSpace.s1),
            Text(reason,
                key: ValueKey('mo-dl-import-issue-${t.hash}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MoText.caption.copyWith(color: reasonColor)),
          ],
        ],
      );
    }
    final color = !live
        ? c.textDisabled
        : switch (t.status) {
            MoQbitStatus.downloading => c.accentDefault,
            MoQbitStatus.error => c.statusDanger,
            _ => c.textTertiary,
          };
    final line = moDlProgressLine(downloads, t);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
            value: t.progress.clamp(0, 1),
            minHeight: 4,
            color: color,
            backgroundColor: c.surfaceSunken,
          ),
        ),
        const SizedBox(height: MoSpace.s3),
        Row(children: [
          Expanded(
            child: Text(line,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MoText.num(MoText.caption).copyWith(color: t.status == MoQbitStatus.error && live ? c.statusDanger : c.textTertiary)),
          ),
          if (eta != null && eta != MoDlText.unknownEta) ...[
            const SizedBox(width: MoSpace.s4),
            Text(eta!, key: const ValueKey('mo-dl-detail-eta'), style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
          ],
        ]),
      ],
    );
  }
}

Widget _warnDot(BuildContext context) => Padding(
      padding: const EdgeInsets.only(top: 6, right: MoSpace.s3),
      child: Container(width: 6, height: 6, decoration: BoxDecoration(color: context.mo.statusWarning, shape: BoxShape.circle)),
    );

/// 任务详情：宽 360，点一行打开，× 或 `Esc` 关掉。从上到下：番名和集数、文件名、进度、
/// 「暂停」「打开位置」「更多」、传输、文件、保存和入库、来自哪条订阅、「番剧页」「连接诊断」。
class _MoDownloadDetail extends StatefulWidget {
  const _MoDownloadDetail({
    super.key,
    required this.downloads,
    required this.subs,
    required this.torrent,
    required this.onClose,
    required this.onOpenSettings,
    required this.onPlay,
    required this.onOpenLocation,
    required this.onOpenDiagnosis,
    required this.onStop,
    required this.onStart,
    required this.onDelete,
    required this.onOpenSubscription,
    this.onOpenSeries,
  });

  final MoDownloads downloads;
  final MoSubscriptions subs;
  final MoQbitTorrent torrent;
  final VoidCallback onClose;
  final void Function([String id]) onOpenSettings;
  final VoidCallback onPlay;
  final VoidCallback onOpenLocation;
  final VoidCallback onOpenDiagnosis;

  /// 和任务行上同一个键做同一件事（同样的方法、同样的确认框）。
  final VoidCallback onStop;
  final VoidCallback onStart;
  final ValueChanged<bool> onDelete;
  final ValueChanged<String> onOpenSubscription;

  /// 「番剧页」；外框外面（测试）是 null，不出这个键。
  final ValueChanged<MoBgmSubject>? onOpenSeries;

  @override
  State<_MoDownloadDetail> createState() => _MoDownloadDetailState();
}

class _MoDownloadDetailState extends State<_MoDownloadDetail> {
  late Future<List<MoQbitFile>> _files = widget.downloads.files(widget.torrent);

  /// 这个任务的 Tracker：打开时取一次，开着时每 10 秒再取。
  List<MoQbitTracker>? _trackers;
  Timer? _trackerTimer;

  /// 摩多从哪条订阅加的这个任务（按 infohash 在「记录」里找；不是订阅加的是 null）。
  MoSubscription? _fromSub;

  /// 是不是自动下载加的（记录的 `reason == 'auto'`）。
  bool _fromAuto = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadTrackers());
    unawaited(_loadFromSub());
    _trackerTimer = Timer.periodic(const Duration(seconds: 10), (_) => unawaited(_loadTrackers()));
  }

  @override
  void dispose() {
    _trackerTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadTrackers() async {
    final hash = widget.torrent.hash;
    final rows = await widget.downloads.trackersOf(widget.torrent);
    if (!mounted || widget.torrent.hash != hash) return;
    setState(() => _trackers = rows);
  }

  Future<void> _loadFromSub() async {
    final subs = widget.subs;
    if (!subs.loaded || subs.subscriptions.isEmpty || !widget.torrent.addedByModuo) return;
    final hash = widget.torrent.hash.toLowerCase();
    try {
      final records = await subs.records(state: 'added');
      final rec = records.where((r) => r.infoHash?.toLowerCase() == hash).firstOrNull;
      final sub = rec?.ruleId == null ? null : subs.byId(rec!.ruleId!);
      if (mounted && widget.torrent.hash.toLowerCase() == hash) {
        setState(() {
          _fromSub = sub;
          _fromAuto = sub != null && rec?.reason == 'auto';
        });
      }
    } catch (_) {}
  }

  @override
  void didUpdateWidget(_MoDownloadDetail old) {
    super.didUpdateWidget(old);
    if (old.torrent.hash != widget.torrent.hash) {
      _files = widget.downloads.files(widget.torrent);
      _trackers = null;
      _fromSub = null;
      _fromAuto = false;
      unawaited(_loadTrackers());
      unawaited(_loadFromSub());
    }
  }

  Widget _section(BuildContext context, String title) => Padding(
        padding: const EdgeInsets.only(top: MoSpace.s7, bottom: MoSpace.s3),
        child: Text(title, style: MoText.caption.copyWith(color: context.mo.textTertiary)),
      );

  /// 左边灰字名字，右边值（值靠右）。
  Widget _kv(BuildContext context, String k, Widget v, {Key? key}) {
    final c = context.mo;
    return Padding(
      key: key,
      padding: const EdgeInsets.symmetric(vertical: MoSpace.s2),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(k, style: MoText.bodySm.copyWith(color: c.textSecondary)),
        const SizedBox(width: MoSpace.s5),
        Expanded(child: Align(alignment: Alignment.topRight, child: v)),
      ]),
    );
  }

  Text _value(BuildContext context, String s) =>
      Text(s, textAlign: TextAlign.right, style: MoText.num(MoText.bodySm).copyWith(color: context.mo.textPrimary));

  @override
  Widget build(BuildContext context) {
    final live = widget.downloads.connection == MoDownloadsConnection.connected;
    final c = context.mo;
    final d = widget.downloads;
    final t = widget.torrent;
    final imp = d.importOf(t);
    final at = d.mapPath(MoDownloadsImport.folderOf(t));
    final subject = d.subjectOf(t);
    Widget warnLine(String text) => Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          _warnDot(context),
          Flexible(child: _value(context, text)),
        ]);
    // 「入库」这一行。
    final Widget importValue = switch (imp.state) {
      MoImportState.notInScope => Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          warnLine(MoDlText.notInScope),
          const SizedBox(height: MoSpace.s3),
          MoButton(
            key: const ValueKey('mo-dl-go-pick'),
            label: MoDlText.goPick,
            kind: MoButtonKind.ghost,
            small: true,
            onTap: () => widget.onOpenSettings(UnifiedSettingEntryIds.remoteMediaLibrary),
          ),
        ]),
      MoImportState.unmapped => Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          warnLine(MoDlText.unmapped),
          const SizedBox(height: MoSpace.s3),
          MoButton(
            key: const ValueKey('mo-dl-go-mapping'),
            label: MoDlText.goSettings,
            kind: MoButtonKind.ghost,
            small: true,
            onTap: () => widget.onOpenSettings(),
          ),
        ]),
      MoImportState.imported => _value(context, '${MoDlText.imported}${imp.relPath == null ? '' : ' · ${imp.relPath}'}'),
      MoImportState.working => _value(context, MoDlText.importing),
      MoImportState.failed => _value(context, '${MoDlText.failedShort}：${imp.message}'),
      MoImportState.notFinished => at == null ? warnLine(MoDlText.unmapped) : _value(context, MoDlText.willImport(MoSourceName.of(at.source))),
    };
    final main = _mainOf(d, t);
    final stall = live ? d.stallOf(t, trackers: _trackers) : null;
    // 操作：下完的「播放」或「打开位置」；没下完的「暂停」「继续」「重试」（连不上时不出），对到本机的再加
    // 「打开位置」；「更多」里是两项删除（连不上时不出）。
    final actions = <Widget>[
      if (main == _Main.play)
        MoButton(key: const ValueKey('mo-dl-detail-play'), label: MoDlText.play, icon: Icons.play_arrow_rounded, small: true, onTap: widget.onPlay),
      if ((!t.finished || t.status == MoQbitStatus.filesGone) && live)
        if (t.status == MoQbitStatus.error || t.status == MoQbitStatus.filesGone)
          MoButton(
              key: const ValueKey('mo-dl-detail-retry'),
              label: t.status == MoQbitStatus.filesGone ? MoDlText.again : MoDlText.retry,
              icon: t.status == MoQbitStatus.filesGone ? Icons.download_rounded : Icons.refresh_rounded,
              small: true,
              onTap: widget.onStart)
        else if (t.status == MoQbitStatus.paused || t.status == MoQbitStatus.queued)
          MoButton(key: const ValueKey('mo-dl-detail-resume'), label: MoDlText.resume, icon: Icons.play_arrow_rounded, small: true, onTap: widget.onStart)
        else
          MoButton(key: const ValueKey('mo-dl-detail-pause'), label: MoDlText.pause, icon: Icons.pause_rounded, small: true, onTap: widget.onStop),
      if (main == _Main.open || (main == _Main.none && d.localFolderOfSync(t) != null))
        MoButton(
          key: const ValueKey('mo-dl-detail-open'),
          label: MoDlText.openLocation,
          icon: Icons.folder_open_outlined,
          small: true,
          onTap: widget.onOpenLocation,
        ),
      if (live)
        _MoMoreMenu(
          key: const ValueKey('mo-dl-detail-more'),
          items: [
            _MenuItem('mo-dl-detail-delete', MoDlText.deleteTask, () => widget.onDelete(false), hint: MoDlText.keepFiles),
            _MenuItem('mo-dl-detail-delete-files', MoDlText.deleteWithFiles, () => widget.onDelete(true), danger: true),
          ],
        ),
    ];
    final sub = _fromSub;
    return ListView(
      padding: const EdgeInsets.all(MoSpace.s6),
      children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Text(moDlTitle(d, t), style: MoText.title.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
          ),
          MoIconButton(
            key: const ValueKey('mo-dl-detail-close'),
            icon: Icons.close_rounded,
            tooltip: '${MoDlText.close}  Esc',
            small: true,
            onTap: widget.onClose,
          ),
        ]),
        if (subject != null) ...[
          const SizedBox(height: MoSpace.s2),
          Text(t.name, style: MoText.caption.copyWith(color: c.textTertiary)),
        ],
        const SizedBox(height: MoSpace.s5),
        _MoStatusCell(downloads: d, torrent: t, eta: live && !t.finished ? MoDlText.eta(t.eta) : null),
        // 一直没有速度：进度下面、按钮上面一条黄色说明。
        if (stall != null) ...[
          const SizedBox(height: MoSpace.s5),
          MoDiagBanner(
            key: const ValueKey('mo-dl-stall'),
            title: stall.headline,
            text: stall.detail,
            onDiagnosis: widget.onOpenDiagnosis,
          ),
        ],
        if (actions.isNotEmpty) ...[
          const SizedBox(height: MoSpace.s5),
          Wrap(spacing: MoSpace.s3, runSpacing: MoSpace.s3, crossAxisAlignment: WrapCrossAlignment.center, children: actions),
        ],
        _section(context, MoDlText.transfer),
        // 顺序：下载速度、上传速度、已上传、分享率、已连接 / 用户数（保证做种）。
        _kv(context, MoDlText.dlSpeed, _value(context, live ? MoDlText.speed(t.dlspeed) : '—')),
        _kv(context, MoDlText.upSpeed, _value(context, live ? MoDlText.speed(t.upspeed) : '—')),
        _kv(context, MoDlText.uploadedLabel, _value(context, MoDlText.bytes(t.uploaded))),
        _kv(context, MoDlText.ratio, _value(context, t.ratio.toStringAsFixed(2))),
        _kv(context, MoDlText.peers, _value(context, '${t.numSeeds + t.numLeechs} / ${t.numComplete + t.numIncomplete}')),
        if (live)
          MoTrackerSection(
            downloads: d,
            torrent: t,
            trackers: _trackers,
            onSupplemented: () => unawaited(_loadTrackers()),
            onOpenSettings: () => widget.onOpenSettings(),
          ),
        _section(context, MoDlText.files),
        FutureBuilder<List<MoQbitFile>>(
          future: _files,
          builder: (context, snap) {
            final files = snap.data ?? const <MoQbitFile>[];
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final f in files)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: MoSpace.s2),
                  child: Row(children: [
                    Expanded(
                      child: Text(f.name.split('/').last,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
                    ),
                    const SizedBox(width: MoSpace.s4),
                    Text(MoDlText.bytes(f.size), style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
                  ]),
                ),
            ]);
          },
        ),
        _section(context, MoDlText.saveImport),
        _kv(context, MoDlText.saveTo, _value(context, t.savePath)),
        _kv(context, MoDlText.importRow, importValue),
        _section(context, MoDlText.source),
        if (sub != null)
          _kv(
            context,
            MoSubText.tabSubs,
            MoPressable(
              key: const ValueKey('mo-dl-detail-sub'),
              onTap: () => widget.onOpenSubscription(sub.id),
              semanticLabel: sub.follow.title,
              builder: (context, state) => Text(
                [sub.follow.title, if (sub.rule.groups.isNotEmpty) sub.rule.groups.first].join(' · '),
                textAlign: TextAlign.right,
                style: MoText.bodySm.copyWith(
                  color: c.textPrimary,
                  decoration: state.hovered ? TextDecoration.underline : null,
                ),
              ),
            ),
          ),
        // 「手动添加」「订阅自动添加」「在 qBittorrent 里添加」。
        _kv(context, MoDlText.addedBy,
            _value(context, !t.addedByModuo ? MoDlText.byOther : (_fromAuto ? MoDlText.byAuto : MoDlText.byManual))),
        _kv(context, MoDlText.addedAt, _value(context, MoDlText.time(t.addedOn))),
        // 摩多给任务打的标签（moduo、bgm:…、ep:…）用户用不上，不显示。
        if ((subject != null && widget.onOpenSeries != null) || live) ...[
          const SizedBox(height: MoSpace.s7),
          Wrap(spacing: MoSpace.s3, runSpacing: MoSpace.s3, children: [
            if (subject != null && widget.onOpenSeries != null)
              MoButton(
                key: const ValueKey('mo-dl-detail-series'),
                label: MoDlText.seriesPage,
                trailingIcon: Icons.chevron_right_rounded,
                small: true,
                onTap: () => widget.onOpenSeries!(subject),
              ),
            if (live)
              MoButton(
                key: const ValueKey('mo-dl-detail-diag'),
                label: MoDlText.diagnosis,
                kind: MoButtonKind.ghost,
                small: true,
                onTap: widget.onOpenDiagnosis,
              ),
          ]),
        ],
      ],
    );
  }
}

/// 16 × 16 的勾选框（和选扫描范围那棵树一个样子）。
class _MoCheck extends StatelessWidget {
  const _MoCheck({super.key, required this.value, required this.label, required this.onChanged});
  final bool value;
  final String label;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return MoPressable(
      onTap: () => onChanged(!value),
      semanticLabel: label,
      builder: (context, state) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            color: value ? c.accentDefault : Colors.transparent,
            border: Border.all(color: value ? c.accentDefault : (state.hovered ? c.borderStrong : c.borderDefault)),
            borderRadius: BorderRadius.circular(MoRadius.sm),
          ),
          child: value ? Icon(Icons.check_rounded, size: 12, color: c.textOnAccent) : null,
        ),
        const SizedBox(width: MoSpace.s4),
        Text(label, style: MoText.bodySm.copyWith(color: c.textPrimary)),
      ]),
    );
  }
}

/// 「添加下载」（560 宽）：粘贴磁链或选种子文件 → 先显示认出来的番和集 →
/// 保存位置（下面写对应到摩多哪里）、边下边播 → 开始下载。摩多不自动加任务，这里是
/// 唯一的入口。
/// 从订阅源的条目打开「添加下载」时带进来的东西。地址可能带私人密钥（种子地址的
/// query、私有 Tracker 磁链里的 announce），对话框里不显示它，只显示条目标题和订阅源主机名。
class MoDownloadPreset {
  const MoDownloadPreset({required this.url, required this.title, required this.host});
  final String url;
  final String title;
  final String host;
}

class MoAddDownloadDialog extends StatefulWidget {
  const MoAddDownloadDialog({super.key, required this.downloads, this.preset});
  final MoDownloads downloads;
  final MoDownloadPreset? preset;

  @override
  State<MoAddDownloadDialog> createState() => _MoAddDownloadDialogState();
}

class _MoAddDownloadDialogState extends State<MoAddDownloadDialog> {
  final _magnet = TextEditingController();
  final _savePath = TextEditingController();
  ({String name, List<int> bytes})? _file;
  bool _sequential = false;
  String? _name;
  bool _guessing = false;
  MoDownloadGuess? _guess;
  bool _manual = false;
  bool _busy = false;
  String? _error;

  /// 默认保存位置（不知道是哪部番时显示它）。
  String _defaultPath = '';

  /// 用户自己改过保存位置：之后照用，不再跟着认出的番换（下载-按番剧分文件夹）。
  bool _pathEdited = false;

  /// 出错的是「连不上」那一类（后面带「网络设置」）。
  bool _errorNeedsSettings = false;
  Timer? _debounce;

  MoDownloads get _d => widget.downloads;

  @override
  void initState() {
    super.initState();
    final preset = widget.preset;
    if (preset != null) {
      _magnet.text = preset.url;
      unawaited(_recognize(preset.title));
    }
    unawaited(_init());
  }

  Future<void> _init() async {
    final saved = await _d.settings.savePath();
    final seq = await _d.settings.sequential();
    final path = saved.isNotEmpty ? saved : await _d.defaultSavePath();
    if (!mounted) return;
    setState(() {
      _defaultPath = path;
      if (!_pathEdited) _savePath.text = path;
      _sequential = seq;
    });
    await _followGuess();
  }

  /// 保存位置跟着认出的番走：知道是哪部番时显示最终的那个（默认保存位置 + 这部番的文件夹），不知道时显示默认的；
  /// 用户自己改过就不动。只算不记，点「开始下载」时才记下文件夹名。
  Future<void> _followGuess() async {
    if (_pathEdited) return;
    final g = _guess;
    final path = g == null ? null : await _d.seriesSavePath(g.subject, remember: false);
    if (!mounted || _pathEdited || !identical(g, _guess)) return;
    setState(() => _savePath.text = path ?? _defaultPath);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _magnet.dispose();
    _savePath.dispose();
    super.dispose();
  }

  void _onMagnet(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      final name = MoDownloads.magnetName(v.trim());
      if (name != _name) unawaited(_recognize(name));
    });
  }

  Future<void> _recognize(String? name) async {
    setState(() {
      _name = name;
      _guess = null;
      _manual = false;
      _guessing = name != null;
    });
    if (name == null) {
      await _followGuess();
      return;
    }
    final g = await _d.guess(name);
    if (!mounted || _name != name) return;
    setState(() {
      _guess = g;
      _guessing = false;
    });
    await _followGuess();
  }

  Future<void> _pickFile() async {
    final f = await openFile(acceptedTypeGroups: const [XTypeGroup(label: '种子文件', extensions: ['torrent'])]);
    if (f == null) return;
    final bytes = await f.readAsBytes();
    if (!mounted) return;
    setState(() {
      _file = (name: f.name, bytes: bytes);
      _magnet.text = f.name;
    });
    await _recognize(f.name.replaceAll(RegExp(r'\.torrent$', caseSensitive: false), ''));
  }

  Future<void> _pickManually() async {
    final g = await showInViewDialog<MoDownloadGuess>(
      context: context,
      barrierColor: context.mo.scrimModal,
      builder: (_) => MoPickSubjectDialog(downloads: _d, initial: _guess),
    );
    if (g != null && mounted) {
      setState(() {
        _guess = g;
        _manual = true;
      });
      await _followGuess();
    }
  }

  bool get _ready =>
      _file != null || _magnet.text.trim().startsWith('magnet:') || _magnet.text.trim().startsWith('http');

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _error = null;
      _errorNeedsSettings = false;
    });
    try {
      final text = _magnet.text.trim();
      // 没改过保存位置、知道是哪部番：这时才把这部番的文件夹名记下来（和显示的一样）。
      final g = _guess;
      final series = !_pathEdited && g != null ? await _d.seriesSavePath(g.subject) : null;
      await _d.add(
        magnet: _file == null ? text : null,
        torrentFile: _file,
        savePath: series ?? _savePath.text.trim(),
        sequential: _sequential,
        guess: _guess,
      );
      if (mounted) Navigator.of(context).pop();
    } on MoQbitException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.kind == MoQbitErrorKind.rejected ? '下载器没接受这个磁链或种子' : '下载器没有回应，无法添加';
        });
      }
    } on MoTorrentFetchException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = MoDlText.torrentFetchFailed(e, Uri.tryParse(_magnet.text.trim())?.host ?? '');
          _errorNeedsSettings = MoDlText.torrentFetchNeedsSettings(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final heading = MoText.bodySm.copyWith(color: c.textSecondary);
    final g = _guess;
    final at = _d.mapPath(_savePath.text.trim());
    return MoDialogFrame(
      width: MoSize.layout.dialogWidthMd,
      title: MoDlText.add,
      showClose: true,
      // 焦点给磁链输入框，不给对话框自己。
      autofocus: false,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.preset != null ? MoDlText.presetLabel : MoDlText.magnet, style: heading),
          const SizedBox(height: MoSpace.s3),
          if (widget.preset != null)
            // 从订阅源来的：不显示地址（可能带密钥），只写条目标题和订阅源。
            Container(
              key: const ValueKey('mo-dl-add-preset'),
              padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5, vertical: MoSpace.s4),
              decoration: BoxDecoration(
                color: c.surfaceSunken,
                border: Border.all(color: c.borderDefault),
                borderRadius: BorderRadius.circular(MoRadius.md),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(widget.preset!.title,
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
                Text(MoDlText.fromFeed(widget.preset!.host), style: MoText.caption.copyWith(color: c.textTertiary)),
              ]),
            )
          else
          Row(children: [
            Expanded(
              child: MoTextInput(
                key: const ValueKey('mo-dl-add-magnet'),
                controller: _magnet,
                hint: MoDlText.magnetHint,
                autofocus: true,
                readOnly: _file != null,
                onChanged: (v) {
                  setState(() {});
                  _onMagnet(v);
                },
              ),
            ),
            const SizedBox(width: MoSpace.s4),
            MoButton(label: MoDlText.pickTorrent, small: true, onTap: () => unawaited(_pickFile())),
          ]),
          if (_name != null) ...[
            const SizedBox(height: MoSpace.s5),
            Container(
              key: const ValueKey('mo-dl-add-guess'),
              padding: const EdgeInsets.all(MoSpace.s5),
              decoration: BoxDecoration(
                color: c.surfaceSunken,
                border: Border.all(color: c.borderDefault),
                borderRadius: BorderRadius.circular(MoRadius.md),
              ),
              child: Row(children: [
                MoDlPoster(path: g == null ? null : _d.posterOfSubject(g.subject.id), recognized: g != null),
                const SizedBox(width: MoSpace.s5),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      _guessing
                          ? MoDlText.recognizing
                          : g == null
                              ? MoDlText.notRecognized
                              : MoDlText.recognizedAs(
                                  '${g.subject.displayName}${g.episode == null ? '' : ' ${MoDlText.episode(moFormatEpisodeNumber(g.episode!))}'}'),
                      style: MoText.bodySm.copyWith(color: g == null ? c.textSecondary : c.textPrimary),
                    ),
                    Text(_name!, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.caption.copyWith(color: c.textTertiary)),
                  ]),
                ),
                if (!_guessing)
                  MoButton(
                    key: const ValueKey('mo-dl-add-manual'),
                    label: g == null || _manual ? MoDlText.pickManually : MoDlText.wrong,
                    kind: MoButtonKind.ghost,
                    small: true,
                    onTap: () => unawaited(_pickManually()),
                  ),
              ]),
            ),
          ],
          const SizedBox(height: MoSpace.s6),
          Text(MoDlText.saveTo, style: heading),
          const SizedBox(height: MoSpace.s3),
          MoTextInput(
            key: const ValueKey('mo-dl-add-path'),
            controller: _savePath,
            onChanged: (_) => setState(() => _pathEdited = true),
          ),
          const SizedBox(height: MoSpace.s3),
          Text(
            at == null
                ? MoDlText.addUnmapped
                : MoDlText.willImport(
                    '${MoSourceName.of(at.source)}${at.relPath.isEmpty ? '' : ' · ${at.relPath}'}'),
            key: const ValueKey('mo-dl-add-maps-to'),
            style: MoText.caption.copyWith(color: c.textTertiary),
          ),
          const SizedBox(height: MoSpace.s5),
          _MoCheck(
            key: const ValueKey('mo-dl-add-sequential'),
            value: _sequential,
            label: MoDlText.sequential,
            onChanged: (v) => setState(() => _sequential = v),
          ),
          if (_error != null) ...[
            const SizedBox(height: MoSpace.s4),
            Text(_error!, key: const ValueKey('mo-dl-add-error'), style: MoText.caption.copyWith(color: c.statusDanger)),
            if (_errorNeedsSettings) ...[
              const SizedBox(height: MoSpace.s3),
              Align(
                alignment: Alignment.centerLeft,
                child: MoNetSettingsButton(before: () => Navigator.of(context).pop()),
              ),
            ],
          ],
        ],
      ),
      actions: [
        MoButton(label: MoDlText.cancel, kind: MoButtonKind.ghost, onTap: () => Navigator.of(context).pop()),
        MoButton(
          key: const ValueKey('mo-dl-add-start'),
          label: MoDlText.startDownload,
          kind: MoButtonKind.primary,
          onTap: _busy || !_ready ? null : () => unawaited(_start()),
        ),
      ],
    );
  }
}

/// 「不对，手动选」：搜番名，选一个，填第几集。
class MoPickSubjectDialog extends StatefulWidget {
  const MoPickSubjectDialog({super.key, required this.downloads, this.initial});
  final MoDownloads downloads;
  final MoDownloadGuess? initial;

  @override
  State<MoPickSubjectDialog> createState() => MoPickSubjectDialogState();
}

class MoPickSubjectDialogState extends State<MoPickSubjectDialog> {
  final _q = TextEditingController();
  late final _ep = TextEditingController(
      text: widget.initial?.episode == null ? '' : moFormatEpisodeNumber(widget.initial!.episode!));
  List<MoBgmSubject> _results = const [];
  MoBgmSubject? _picked;
  String? _note;

  @override
  void initState() {
    super.initState();
    _picked = widget.initial?.subject;
    if (_picked != null) _results = [_picked!];
  }

  @override
  void dispose() {
    _q.dispose();
    _ep.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final k = _q.text.trim();
    if (k.isEmpty) return;
    try {
      final r = await widget.downloads.searchSubjects(k);
      if (!mounted) return;
      setState(() {
        _results = r;
        _picked = r.firstOrNull;
        _note = r.isEmpty ? MoDlText.searchNone : null;
      });
    } on MoBangumiDisabled {
      if (mounted) setState(() => _note = MoDlText.searchOff);
    } catch (_) {
      if (mounted) setState(() => _note = MoDlText.searchNone);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return MoDialogFrame(
      width: MoSize.layout.dialogWidthMd,
      title: MoDlText.pickTitle,
      showClose: true,
      autofocus: false,
      body: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: MoTextInput(
              key: const ValueKey('mo-dl-pick-search'),
              controller: _q,
              hint: MoDlText.pickHint,
              icon: Icons.search_rounded,
              autofocus: true,
              onSubmitted: (_) => unawaited(_search()),
            ),
          ),
          const SizedBox(width: MoSpace.s4),
          MoButton(label: MoDlText.search, small: true, onTap: () => unawaited(_search())),
        ]),
        if (_note != null) ...[
          const SizedBox(height: MoSpace.s3),
          Text(_note!, style: MoText.caption.copyWith(color: c.textTertiary)),
        ],
        const SizedBox(height: MoSpace.s4),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 240),
          child: ListView(shrinkWrap: true, children: [
            for (final s in _results)
              MoPressable(
                onTap: () => setState(() => _picked = s),
                semanticLabel: s.displayName,
                builder: (context, state) => Container(
                  color: state.hovered ? c.stateHover : Colors.transparent,
                  padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4, vertical: MoSpace.s3),
                  child: Row(children: [
                    Icon(
                      s.id == _picked?.id ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                      size: 16,
                      color: s.id == _picked?.id ? c.accentDefault : c.textTertiary,
                    ),
                    const SizedBox(width: MoSpace.s4),
                    Expanded(
                      child: Text(
                        [s.displayName, if (s.year != null) '${s.year}', if (s.eps > 0) '${s.eps} 集'].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: MoText.bodySm.copyWith(color: c.textPrimary),
                      ),
                    ),
                  ]),
                ),
              ),
          ]),
        ),
        const SizedBox(height: MoSpace.s5),
        Row(children: [
          Text(MoDlText.episodeLabel, style: MoText.bodySm.copyWith(color: c.textSecondary)),
          const SizedBox(width: MoSpace.s4),
          MoTextInput(key: const ValueKey('mo-dl-pick-ep'), controller: _ep, width: 72),
        ]),
      ]),
      actions: [
        MoButton(label: MoDlText.cancel, kind: MoButtonKind.ghost, onTap: () => Navigator.of(context).pop()),
        MoButton(
          label: MoDlText.confirm,
          kind: MoButtonKind.primary,
          onTap: _picked == null
              ? null
              : () => Navigator.of(context)
                  .pop(MoDownloadGuess(subject: _picked!, episode: double.tryParse(_ep.text.trim()))),
        ),
      ],
    );
  }
}

/// 标题栏的下载速度：有正在下载的任务时才出现，下载器没接好、连不上时不出现、
/// 不留位置；点了进下载页。
class MoDownloadSpeedChip extends StatelessWidget {
  const MoDownloadSpeedChip({super.key, required this.onTap, this.downloads});
  final VoidCallback onTap;
  final MoDownloads? downloads;

  @override
  Widget build(BuildContext context) {
    final d = downloads ?? MoDownloads.instance;
    return ListenableBuilder(
      listenable: d,
      builder: (context, _) {
        if (d.activeCount == 0) return const SizedBox.shrink();
        return MoButton(
          key: const ValueKey('mo-titlebar-speed'),
          label: '↓ ${MoDlText.speed(d.server.dlSpeed)}',
          kind: MoButtonKind.ghost,
          small: true,
          tooltip: MoDlText.title,
          onTap: onTap,
        );
      },
    );
  }
}
