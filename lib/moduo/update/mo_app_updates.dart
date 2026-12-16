// 设置 → 关于摩多「版本」那一行背后的状态。
//
// 检查（第 1 步）：
// - 没有发布地址（[MoUpdateCheck.configured] 是 false，现在的正式版）：什么都不做、不发请求；界面只写版本。
// - 有地址：「自动更新」默认开，摩多启动以后、距上次检查满一天就查一次（不抢启动的时间），之后每天一次。
//   自动检查的失败不显示（留着上一次的结果）；用户点「检查更新」失败了才写红字。
// 自动下载、提示安装（第 2 步）：
// - 「自动更新」开着：查到新版本就在后台只下变了的文件（[MoUpdateDownloader]），走网络设置的代理、镜像按顺序试、断了接着下；
//   下载、校验期间照常放片、照常做种。连不上时隔 1、5、30 分钟接着下，别的失败等下次自动检查。
//   关着：什么都不自动做，点「检查更新」才查，查到了点「下载」才下。
// - 都下好、都核对过：「已准备好」，出一次提示条；只有用户点了「重启并更新」或「退出时更新」才换（[MoUpdateApply]），
//   任何时候都不自动重启、不自动停下载器。
// - 用户取消过下载的、换回过的那个版本不再自动下，等用户自己点「下载」「重试」；出了构建号更大的版本再照常自动下。
// - 换完重启：读 .update\result.txt，告诉用户换好了，或者没换成、已换回旧版。
// - 只有程序目录里有 moduo-update.exe（Windows 正式构建）才在摩多里下；没有就和第 1 步一样只提示、「下载」打开下载页。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/update/mo_update_apply.dart';
import 'package:nipaplay/moduo/update/mo_update_check.dart';
import 'package:nipaplay/moduo/update/mo_update_download.dart';
import 'package:nipaplay/moduo/update/mo_update_manifest.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

abstract final class MoUpdateText {
  static String title(String version, String platform) => '摩多 $version · $platform';
  static const neverChecked = '没有检查过';
  static String upToDate(String when) => '已是最新 · $when检查';
  static const checking = '正在检查…';
  static String available(String v) => '有新版本 $v';
  static String failUnreachable(String host) => '检查失败：连不上 $host';
  static const failInvalid = '检查失败：更新信息没有通过校验';
  static const failOther = '检查失败';
  static const checkUpdate = '检查更新';
  static const releaseNotes = '更新说明';
  static const download = '下载';
  static const close = '关闭';
  static const netSettings = '网络设置';
  static const autoCheck = '自动更新';
  static const autoCheckDesc = '每天检查一次，有新版本就在后台下载，好了再提示，不会自动重启';
  static String notesTitle(String v) => '摩多 $v';
  static String published(DateTime d) => '${d.month} 月 ${d.day} 日发布';
  static String toast(String v) => '摩多有新版本 $v';
  static const toastView = '查看';
  static const navUpdate = '有更新';

  // 自动更新
  static String downloading(String v) => '正在下载 $v';
  static String verifying(String v) => '正在校验 $v…';
  static String ready(String v) => '$v 已准备好，重启后换上，下载器会停几秒';
  static String readyOnExit(String v) => '退出摩多时换上 $v';
  static const restartUpdate = '重启并更新';
  static const updateOnExit = '退出时更新';
  static const cancel = '取消';
  static String downloadFailUnreachable(String v, String host) => '下载 $v 失败：连不上 $host';
  static String downloadFailInvalid(String v) => '下载 $v 失败：文件校验没有通过';
  static String downloadFailDisk(String v) => '下载 $v 失败：磁盘空间不够';
  static String downloadFailOther(String v) => '下载 $v 失败';
  static const downloadPage = '下载页';
  static const retry = '重试';
  static String applyRolledBack(String to, String from) => '更新到 $to 没有成功，已换回 $from';
  static String applyFailed(String to) => '更新到 $to 没有成功';
  static String toastReady(String v) => '摩多 $v 已准备好';
  static String toastUpdated(String v) => '已更新到 $v';
  static const confirmTitle = '重启并更新？';
  static const confirmBody = '正在播放的视频会停下，下载器会停几秒。';
}

enum MoAppUpdatePhase { idle, checking, available, downloading, verifying, ready, failed, downloadFailed, applyFailed }

class MoAppUpdates extends ChangeNotifier {
  MoAppUpdates({
    MoUpdateCheck? check,
    DateTime Function()? clock,
    MoUpdateDownloader? downloader,
    MoUpdateApply? apply,
    bool Function()? canDownload,
    List<Duration>? retryDelays,
  })  : _check = check,
        _clock = clock ?? DateTime.now,
        _downloader = downloader,
        _apply = apply,
        _canDownload = canDownload,
        _retryDelays = retryDelays;

  static MoAppUpdates instance = MoAppUpdates();

  /// 「自动更新」（以前叫「自动检查更新」，同一个开关）。
  static const autoCheckKey = 'moduo_app_update_auto_check';
  static const lastCheckKey = 'moduo_app_update_last_check';
  static const notifiedKey = 'moduo_app_update_notified_version';
  static const availableKey = 'moduo_app_update_available';
  static const manifestUrlKey = 'moduo_app_update_manifest_url';
  static const readyNotifiedKey = 'moduo_app_update_ready_notified';
  static const applyOnExitKey = 'moduo_app_update_apply_on_exit';

  /// 不再自动下的构建号：用户取消过下载的、换回过的那个版本。
  static const noAutoKey = 'moduo_app_update_no_auto_build';

  /// 上次没换成的结果（result.txt 那一行）：版本那一行一直写着，直到用户点「重试」或者出了更新的版本。
  static const applyFailedKey = 'moduo_app_update_apply_failed';

  final MoUpdateCheck? _check;
  final DateTime Function() _clock;
  final MoUpdateDownloader? _downloader;
  final MoUpdateApply? _apply;
  final bool Function()? _canDownload;
  final List<Duration>? _retryDelays;
  MoUpdateCheck get check => _check ?? MoUpdateCheck.instance;
  MoUpdateDownloader get downloader => _downloader ?? (_defaultDownloader ??= MoUpdateDownloader());
  MoUpdateDownloader? _defaultDownloader;
  MoUpdateApply get apply => _apply ?? MoUpdateApply.instance;

  /// 能在摩多里下、能换：程序目录里有 moduo-update.exe（Windows 的正式构建）。
  bool get canDownload => _canDownload?.call() ?? apply.canApply;

  bool get configured => check.configured;

  MoAppUpdatePhase phase = MoAppUpdatePhase.idle;

  /// 「自动更新」开着。
  bool autoCheck = true;
  DateTime? lastCheck;

  /// 知道的新版本（验过签名、构建号比现在高）。
  MoUpdateManifest? available;
  MoUpdateFailKind? failKind;
  String failHost = '';

  /// 下载进度（字节，只算变了的文件）和最近几秒的速度（字节 / 秒）。
  int downloadDone = 0;
  int downloadTotal = 0;
  double downloadSpeed = 0;
  MoUpdateDownloadFail? downloadFail;
  String downloadFailHost = '';

  /// 用户选了「退出时更新」。
  bool applyOnExit = false;

  /// 上次换版的结果：这次启动读到的（提示一次），或者记着的没换成的那次（版本那一行写着）。
  MoUpdateApplyResult? lastApply;

  /// 刚换上的这个版本的清单（「已更新到 0.2.0」提示条上的「更新说明」用）。
  MoUpdateManifest? justInstalled;

  /// 不能在摩多里下时，自动检查查到新版本、这个版本还没提醒过：外壳出提示条。
  void Function(MoUpdateManifest manifest)? onAutoFound;

  /// 新版本下好、核对过了（同一个版本只出一次）：外壳出提示条。
  void Function(MoUpdateManifest manifest)? onReady;

  /// 换版以后第一次启动：外壳出提示条（换好了 / 没换成）。
  void Function(MoUpdateApplyResult result)? onApplied;

  /// 「重启并更新」时走的退出流程（外壳设成托盘「退出」那一条：下载器先 app/shutdown）。
  Future<void> Function()? exitApp;

  Timer? _timer;
  Timer? _retryTimer;
  int _retries = 0;
  Future<void>? _loading;
  bool _downloading = false;
  bool _cancel = false;
  Uri? _manifestUri;

  /// 设置中栏「关于摩多」行尾的灰字：从查到新版本一直写到换上为止。
  String? get navTrailing => switch (phase) {
        MoAppUpdatePhase.available ||
        MoAppUpdatePhase.downloading ||
        MoAppUpdatePhase.verifying ||
        MoAppUpdatePhase.ready ||
        MoAppUpdatePhase.downloadFailed ||
        MoAppUpdatePhase.applyFailed =>
          MoUpdateText.navUpdate,
        _ => null,
      };

  /// 准备好的这个版本的暂存目录。
  String? get readyStage => phase == MoAppUpdatePhase.ready && available != null ? downloader.stageDir(available!) : null;

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    autoCheck = p.getBool(autoCheckKey) ?? true;
    final lc = p.getInt(lastCheckKey);
    lastCheck = lc == null ? null : DateTime.fromMillisecondsSinceEpoch(lc);
    // 上次知道的新版本：记着的是验过签名的那份；现在已经装到了（或更新）就不算了
    final saved = p.getString(availableKey);
    if (saved != null && configured) {
      try {
        final m = MoUpdateManifest.parse(saved);
        final (_, build) = await check.currentBuild();
        if (m.build > build) {
          available = m;
          phase = MoAppUpdatePhase.available;
          _manifestUri = Uri.tryParse(p.getString(manifestUrlKey) ?? '');
          final failed = MoUpdateApplyResult.parse(p.getString(applyFailedKey) ?? '');
          if (failed != null && failed.toBuild == m.build) {
            lastApply = failed;
            phase = MoAppUpdatePhase.applyFailed;
          } else if (canDownload && p.getInt(noAutoKey) != m.build && downloader.isReady(m)) {
            // 换回过的那个构建：暂存文件又挪回去了，但不算「已准备好」（上面那条或这里的 noAutoKey 挡住）
            phase = MoAppUpdatePhase.ready;
            applyOnExit = p.getInt(applyOnExitKey) == m.build;
            if (applyOnExit) apply.setOnExit(downloader.stageDir(m));
          }
        } else {
          if (m.build == build) justInstalled = m;
          await p.remove(availableKey);
          await p.remove(applyOnExitKey);
          await p.remove(applyFailedKey);
        }
      } catch (_) {
        await p.remove(availableKey);
      }
    }
    notifyListeners();
  }

  /// 摩多启动以后调：有地址时等 [delay]；「自动更新」开着就接着下上次没下完的，再按「满一天查一次」排上。
  void start({Duration? delay}) {
    if (!configured) return;
    unawaited(load().then((_) {
      _timer?.cancel();
      _timer = Timer(delay ?? _startDelay(), () {
        if (autoCheck && phase == MoAppUpdatePhase.available) unawaited(_maybeDownload());
        _schedule();
      });
    }));
  }

  static Duration _startDelay() {
    final env = Platform.environment;
    final test = (env['MODUO_PROFILE'] ?? '').isNotEmpty ? int.tryParse(env['MODUO_TEST_UPDATE_DELAY_SECONDS'] ?? '') : null;
    return Duration(seconds: test ?? 30);
  }

  void _schedule() {
    _timer?.cancel();
    if (!autoCheck || !configured) return;
    final last = lastCheck;
    final due = last == null ? Duration.zero : last.add(const Duration(days: 1)).difference(_clock());
    _timer = Timer(due.isNegative ? Duration.zero : due, () async {
      await checkNow(manual: false);
      _schedule();
    });
  }

  Future<void> setAutoCheck(bool v) async {
    autoCheck = v;
    await (await SharedPreferences.getInstance()).setBool(autoCheckKey, v);
    if (v) {
      _schedule();
    } else {
      _timer?.cancel();
      _retryTimer?.cancel();
    }
    notifyListeners();
  }

  /// 查一次。[manual]：用户点「检查更新」（转圈、失败写红字）；自动检查不转圈、失败不显示。
  Future<MoUpdateResult?> checkNow({bool manual = true}) async {
    if (!configured || phase == MoAppUpdatePhase.checking) return null;
    // 正在下、正在校验、已经准备好的：不打断（下好的版本就是查到的那个）
    if (phase == MoAppUpdatePhase.downloading || phase == MoAppUpdatePhase.verifying) return null;
    if (!manual && phase == MoAppUpdatePhase.ready) return null;
    final before = phase;
    if (manual) {
      phase = MoAppUpdatePhase.checking;
      notifyListeners();
    }
    final r = await check.check();
    final p = await SharedPreferences.getInstance();
    var download = false;
    switch (r.status) {
      case MoUpdateStatus.available:
        final m = r.manifest!;
        final same = available?.build == m.build;
        available = m;
        _manifestUri = Uri.tryParse(r.manifestUrl);
        await p.setString(availableKey, m.toJsonText());
        await p.setString(manifestUrlKey, r.manifestUrl);
        final failedSame = lastApply != null && !lastApply!.ok && lastApply!.toBuild == m.build;
        if (lastApply != null && !lastApply!.ok && !failedSame) {
          lastApply = null; // 出了更新的版本：上次没换成的那条不再写
          await p.remove(applyFailedKey);
        }
        if (failedSame) {
          phase = MoAppUpdatePhase.applyFailed; // 还是换回过的那个版本：照旧写着，等用户点「重试」
        } else if (same && before == MoAppUpdatePhase.ready) {
          phase = before;
        } else {
          phase = MoAppUpdatePhase.available;
          if (canDownload) {
            download = autoCheck && p.getInt(noAutoKey) != m.build;
          } else if (!manual && p.getString(notifiedKey) != m.version) {
            await p.setString(notifiedKey, m.version);
            onAutoFound?.call(m);
          }
        }
      case MoUpdateStatus.upToDate:
        available = null;
        phase = MoAppUpdatePhase.idle;
        await p.remove(availableKey);
      case MoUpdateStatus.failed:
        if (manual) {
          phase = MoAppUpdatePhase.failed;
          failKind = r.failKind;
          failHost = r.failHost;
        } else {
          phase = before; // 自动检查的失败不显示
        }
      case MoUpdateStatus.notConfigured:
        phase = before;
    }
    if (r.status == MoUpdateStatus.available || r.status == MoUpdateStatus.upToDate) {
      lastCheck = _clock();
      await p.setInt(lastCheckKey, lastCheck!.millisecondsSinceEpoch);
    }
    notifyListeners();
    if (download) {
      _retries = 0;
      unawaited(_maybeDownload());
    }
    return r;
  }

  /// 在后台下 [available]（只下变了的文件）。[user]：用户点了「下载」「重试」（不管是不是不再自动下的那个版本）。
  Future<void> _maybeDownload({bool user = false}) async {
    final m = available;
    if (m == null || _downloading || !canDownload) return;
    final p = await SharedPreferences.getInstance();
    if (!user && p.getInt(noAutoKey) == m.build) return;
    if (downloader.isReady(m)) return _setReady(m);
    final uri = _manifestUri ?? (check.urls.isEmpty ? null : Uri.tryParse(check.urls.first));
    if (uri == null) return;
    _downloading = true;
    _cancel = false;
    _retryTimer?.cancel();
    phase = MoAppUpdatePhase.downloading;
    downloadDone = 0;
    downloadTotal = 0;
    downloadSpeed = 0;
    downloadFail = null;
    notifyListeners();
    var lastNotify = DateTime.fromMillisecondsSinceEpoch(0);
    final samples = <(DateTime, int)>[];
    try {
      final (cv, cb) = await check.currentBuild();
      final r = await downloader.run(m, uri, currentVersion: cv, currentBuild: cb, cancelled: () => _cancel, onVerifying: () {
        phase = MoAppUpdatePhase.verifying;
        notifyListeners();
      }, onProgress: (done, total) {
        downloadDone = done;
        downloadTotal = total;
        final now = DateTime.now();
        samples.add((now, done));
        samples.removeWhere((s) => now.difference(s.$1) > const Duration(seconds: 3));
        final secs = now.difference(samples.first.$1).inMilliseconds / 1000;
        if (secs > 0.5) downloadSpeed = (done - samples.first.$2) / secs;
        if (now.difference(lastNotify) > const Duration(milliseconds: 250)) {
          lastNotify = now;
          notifyListeners();
        }
      });
      if (available?.build != m.build) return; // 下的时候又查到了更新的
      if (r.ok) {
        _retries = 0;
        await _setReady(m);
      } else if (r.failKind == MoUpdateDownloadFail.cancelled) {
        phase = MoAppUpdatePhase.available;
        await p.setInt(noAutoKey, m.build); // 取消过的版本不再自动下
        notifyListeners();
      } else {
        phase = MoAppUpdatePhase.downloadFailed;
        downloadFail = r.failKind;
        downloadFailHost = r.failHost;
        notifyListeners();
        // 连不上（含断了）：过一会儿接着下；别的失败等下次自动检查
        if (r.failKind == MoUpdateDownloadFail.unreachable && autoCheck) _scheduleRetry();
      }
    } finally {
      _downloading = false;
    }
  }

  void _scheduleRetry() {
    final delays = _retryDelays ?? _defaultRetryDelays();
    if (_retries >= delays.length) return; // 之后等下次检查
    final d = delays[_retries++];
    debugPrint('[MoUpdate] ${d.inSeconds} 秒后接着下');
    _retryTimer?.cancel();
    _retryTimer = Timer(d, () => unawaited(_maybeDownload()));
  }

  static List<Duration> _defaultRetryDelays() {
    final env = Platform.environment;
    final test = (env['MODUO_PROFILE'] ?? '').isNotEmpty ? int.tryParse(env['MODUO_TEST_UPDATE_RETRY_SECONDS'] ?? '') : null;
    if (test != null) return [Duration(seconds: test), Duration(seconds: test), Duration(seconds: test)];
    return const [Duration(minutes: 1), Duration(minutes: 5), Duration(minutes: 30)];
  }

  Future<void> _setReady(MoUpdateManifest m) async {
    phase = MoAppUpdatePhase.ready;
    final p = await SharedPreferences.getInstance();
    applyOnExit = p.getInt(applyOnExitKey) == m.build;
    if (applyOnExit) apply.setOnExit(downloader.stageDir(m));
    notifyListeners();
    if (p.getInt(readyNotifiedKey) != m.build) {
      await p.setInt(readyNotifiedKey, m.build);
      onReady?.call(m);
    }
    // 只给测试用：测试配置下 MODUO_TEST_UPDATE_AUTO_APPLY=restart / exit 时，准备好就当用户点了「重启并更新」/「退出时更新」
    final env = Platform.environment;
    if ((env['MODUO_PROFILE'] ?? '').isNotEmpty && _canDownload == null) {
      switch (env['MODUO_TEST_UPDATE_AUTO_APPLY']) {
        case 'restart':
          debugPrint('[MoUpdate] 测试：准备好了，当作点了「重启并更新」');
          unawaited(restartAndUpdate());
        case 'exit':
          debugPrint('[MoUpdate] 测试：准备好了，当作选了「下次退出时更新」');
          unawaited(setApplyOnExit(true));
      }
    }
  }

  /// 「下载」「重试」：用户自己点的，取消过、换回过的版本也下（换回过的暂存文件还在，直接回到「已准备好」）。
  Future<void> download() async {
    final m = available;
    if (m == null) return;
    final p = await SharedPreferences.getInstance();
    if (p.getInt(noAutoKey) == m.build) await p.remove(noAutoKey);
    if (lastApply != null && lastApply!.toBuild == m.build) {
      lastApply = null;
      await p.remove(applyFailedKey);
    }
    _retries = 0;
    await _maybeDownload(user: true);
  }

  /// 「重试」：同 [download]。
  Future<void> retryDownload() => download();

  /// 「取消」：停下正在下的（.part 留着，再点「下载」接着下）；这个版本不再自动下。
  void cancelDownload() {
    if (phase == MoAppUpdatePhase.downloading) _cancel = true;
  }

  /// 「重启并更新」：记下要换，走退出流程（下载器先 app/shutdown），退出时起 moduo-update.exe。正在放片时的确认由界面做。
  Future<void> restartAndUpdate() async {
    final stage = readyStage;
    if (stage == null) return;
    apply.setRestart(stage);
    await (exitApp?.call() ?? Future<void>.value());
  }

  /// 「退出时更新」开 / 关（摩多记着，重启以后照样）。
  Future<void> setApplyOnExit(bool v) async {
    final m = available;
    final stage = readyStage;
    if (m == null || stage == null) return;
    applyOnExit = v;
    final p = await SharedPreferences.getInstance();
    if (v) {
      await p.setInt(applyOnExitKey, m.build);
    } else {
      await p.remove(applyOnExitKey);
    }
    apply.setOnExit(v ? stage : null);
    notifyListeners();
  }

  /// 外壳画好以后，把上次换版的结果交过来（[MoUpdateApply.onShellReady]）。
  Future<void> applied(MoUpdateApplyResult? r) async {
    if (r == null) return;
    await load();
    lastApply = r;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(applyOnExitKey);
    applyOnExit = false;
    if (!r.ok) {
      // 换回过（或者没换成）的版本不再自动下，版本那一行一直写着，等用户点「重试」
      await prefs.setInt(noAutoKey, r.toBuild);
      await prefs.setString(applyFailedKey, r.toLine());
      if (r.stage == 'verify') {
        // 暂存的文件坏了：删掉，「重试」时重新下
        try {
          final d = Directory(p.join(downloader.updateDir, moUpdateStageNameOf(r.toVersion, r.toBuild)));
          if (d.existsSync()) d.deleteSync(recursive: true);
        } catch (_) {}
      }
      if (available?.build == r.toBuild) phase = MoAppUpdatePhase.applyFailed;
    }
    notifyListeners();
    onApplied?.call(r);
  }

  @visibleForTesting
  void debugReset() {
    _timer?.cancel();
    _retryTimer?.cancel();
    _loading = null;
    _downloading = false;
    _cancel = false;
    _retries = 0;
    phase = MoAppUpdatePhase.idle;
    autoCheck = true;
    lastCheck = null;
    available = null;
    failKind = null;
    failHost = '';
    downloadDone = 0;
    downloadTotal = 0;
    downloadSpeed = 0;
    downloadFail = null;
    downloadFailHost = '';
    applyOnExit = false;
    lastApply = null;
    justInstalled = null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _retryTimer?.cancel();
    super.dispose();
  }
}

/// 清单里的更新说明按原文分段（不渲染格式）。
List<String> moUpdateNoteParagraphs(String notes) =>
    [for (final p in const LineSplitter().convert(notes.trim())) if (p.trim().isNotEmpty) p.trim()];
