// 自动更新第 2 步：换版。真正换文件的是 moduo-update.exe（windows/updater/moduo_update.cpp）。
//
// - 只在用户点了以后换，任何时候都不自动重启、不自动停下载器：
//   「重启并更新」：记下要换，走托盘「退出」同一条流程（下载器先 app/shutdown、存好续传数据），下载器停好以后起
//   moduo-update.exe（--launch normal），摩多退出；它等摩多和下载器退完、换文件、起新的摩多，新的摩多照常带起下载器。
//   「下次退出时更新」：用户哪次退出摩多，同一个地方起 moduo-update.exe（--launch verify）：换完起一次新版自检
//   （--moduo-update-verify：不显示窗口、不带下载器，画出一帧、写标记就退出），起不来就换回旧文件。
// - moduo-update.exe 从 .update\run\ 的拷贝里跑（不锁程序目录里的那一份，它也可能被换掉）。
// - 新的摩多画好外壳以后写 .update\started-<构建号>.txt（moduo-update.exe 等的就是它）；跑满 [stableDelay] 后删换下来的
//   <名字>.old、暂存目录和记录（added.txt 留着，卸载时照它删更新新加的文件）。
// - 上次换版的结果在 .update\result.txt，启动时读一次、告诉界面，然后删掉。
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;

/// 上次换版的结果（.update\result.txt）。
class MoUpdateApplyResult {
  const MoUpdateApplyResult({
    required this.ok,
    required this.toVersion,
    required this.toBuild,
    required this.fromVersion,
    required this.fromBuild,
    this.stage = '',
    this.detail = '',
  });

  final bool ok;
  final String toVersion;
  final int toBuild;
  final String fromVersion;
  final int fromBuild;

  /// 没成功时卡在哪一步：busy（摩多或下载器没退出）、verify（暂存文件没通过核对）、swap（换文件出错）、start（新版起不来）。
  final String stage;
  final String detail;

  /// 换过、又换回了旧版（新版起不来，或者换到一半出错）：提示条写「已换回 0.1.0」。
  bool get rolledBack => !ok && (stage == 'start' || stage == 'swap');

  /// 新版起不来、换回了旧版。
  bool get badBuild => !ok && stage == 'start';

  String toLine() =>
      [ok ? 'ok' : 'fail', toVersion, '$toBuild', fromVersion, '$fromBuild', if (!ok) ...[stage, detail]].join('\t');

  static MoUpdateApplyResult? parse(String text) {
    final line = text.split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '').trimRight();
    final f = line.split('\t');
    if (f.length < 5 || (f[0] != 'ok' && f[0] != 'fail')) return null;
    return MoUpdateApplyResult(
      ok: f[0] == 'ok',
      toVersion: f[1],
      toBuild: int.tryParse(f[2]) ?? 0,
      fromVersion: f[3],
      fromBuild: int.tryParse(f[4]) ?? 0,
      stage: f.length > 5 ? f[5] : '',
      detail: f.length > 6 ? f[6] : '',
    );
  }
}

class MoUpdateApply {
  MoUpdateApply({String? appDir, Map<String, String>? env})
      : appDir = appDir ?? File(Platform.resolvedExecutable).parent.path,
        _env = env ?? Platform.environment;

  static MoUpdateApply instance = MoUpdateApply();

  final String appDir;
  final Map<String, String> _env;

  String get updateDir => p.join(appDir, '.update');
  String get helperExe => p.join(appDir, 'moduo-update.exe');

  /// 起 moduo-update.exe 的命令行开关：自检时不显示窗口、不带下载器。
  static const verifyFlag = '--moduo-update-verify';

  static bool isVerifyRun(List<String> args) => args.contains(verifyFlag);

  /// 新版跑满多久才删 .old（测试配置下 MODUO_TEST_UPDATE_STABLE_SECONDS 可以改短）。
  Duration get stableDelay {
    final test = (_env['MODUO_PROFILE'] ?? '').isNotEmpty ? int.tryParse(_env['MODUO_TEST_UPDATE_STABLE_SECONDS'] ?? '') : null;
    return Duration(seconds: test ?? 120);
  }

  String? _pendingStage;
  String _pendingMode = 'normal';

  /// 下载好、等着换的暂存目录，和换法（normal：重启并更新；verify：下次退出时更新）。
  String? get pendingStage => _pendingStage;
  bool get pendingOnExit => _pendingStage != null && _pendingMode == 'verify';

  /// 「下次退出时更新」开 / 关。
  void setOnExit(String? stage) {
    _pendingStage = stage;
    _pendingMode = 'verify';
  }

  /// 「重启并更新」：记下要换（随后由调用方走退出流程）。
  void setRestart(String stage) {
    _pendingStage = stage;
    _pendingMode = 'normal';
  }

  bool get canApply => Platform.isWindows && File(helperExe).existsSync();

  /// 退出流程里、下载器停好以后调：有要换的就起 moduo-update.exe（不等它），返回起没起。
  Future<bool> launchPendingOnExit() async {
    final stage = _pendingStage;
    if (stage == null || !Platform.isWindows) return false;
    if (!File(p.join(stage, 'plan.txt')).existsSync()) {
      debugPrint('[MoUpdate] 暂存目录里没有 plan.txt，不换');
      return false;
    }
    try {
      final runDir = Directory(p.join(updateDir, 'run'))..createSync(recursive: true);
      final runExe = p.join(runDir.path, 'moduo-update.exe');
      File(helperExe).copySync(runExe);
      final args = ['apply', '--dir', appDir, '--stage', stage, '--wait-pid', '$pid', '--launch', _pendingMode];
      final t = (_env['MODUO_PROFILE'] ?? '').isNotEmpty ? _env['MODUO_TEST_UPDATE_START_TIMEOUT'] : null;
      if (t != null && int.tryParse(t) != null) args.addAll(['--start-timeout', t]);
      await Process.start(runExe, args, mode: ProcessStartMode.detached, workingDirectory: runDir.path);
      debugPrint('[MoUpdate] 起了 moduo-update.exe（$_pendingMode），摩多退出后换文件');
      _pendingStage = null;
      return true;
    } catch (e) {
      debugPrint('[MoUpdate] 起不了 moduo-update.exe：$e');
      return false;
    }
  }

  /// 外壳画好以后调（每次启动）：读上次换版的结果；换好的新版写启动标记，跑满 [stableDelay] 后清理。
  Future<MoUpdateApplyResult?> onShellReady({int? ownBuild}) async {
    if (!Platform.isWindows) return null;
    final dir = Directory(updateDir);
    if (!dir.existsSync()) return null;
    final build = ownBuild ?? await _ownBuild();
    MoUpdateApplyResult? result;
    final rf = File(p.join(updateDir, 'result.txt'));
    try {
      if (rf.existsSync()) {
        result = MoUpdateApplyResult.parse(rf.readAsStringSync());
        rf.deleteSync();
        if (result != null) {
          debugPrint('[MoUpdate] 上次换版：${result.ok ? '换好了' : '没成功（${result.stage}：${result.detail}）'}'
              '，${result.fromVersion} → ${result.toVersion}');
        }
      }
    } catch (_) {}
    final applied = _applied();
    if (applied != null && applied.toBuild == build && applied.done) {
      writeStartedMarker(build);
      Timer(stableDelay, () => cleanupAfterStable(build));
    }
    return result;
  }

  /// 新版起来了：写 .update\started-<构建号>.txt（moduo-update.exe 等的就是它）。
  void writeStartedMarker(int build) {
    try {
      final f = File(p.join(updateDir, 'started-$build.txt'));
      if (!f.existsSync()) f.writeAsStringSync('${DateTime.now().toIso8601String()}\n', flush: true);
    } catch (e) {
      debugPrint('[MoUpdate] 写不了启动标记：$e');
    }
  }

  /// 新版跑稳了：删换下来的 <名字>.old、暂存目录、moduo-update.exe 的拷贝、记录和标记；added.txt 和日志留着。
  void cleanupAfterStable(int build) {
    final applied = _applied();
    if (applied == null || applied.toBuild != build || !applied.done) return;
    var n = 0;
    for (final rel in applied.swappedWithOld) {
      try {
        final f = File('${p.joinAll([appDir, ...rel.split('/')])}.old');
        if (f.existsSync()) {
          f.deleteSync();
          n++;
        }
      } catch (_) {}
    }
    try {
      for (final e in Directory(updateDir).listSync()) {
        final name = p.basename(e.path);
        if (e is Directory && (name.contains('+') || name == 'run')) {
          e.deleteSync(recursive: true);
        } else if (e is File && (name == 'applied.txt' || name.startsWith('started-'))) {
          e.deleteSync();
        }
      }
    } catch (e) {
      debugPrint('[MoUpdate] 清理 .update 没清完：$e');
    }
    debugPrint('[MoUpdate] 新版跑稳了，删了 $n 个 .old 和暂存');
  }

  _Applied? _applied() {
    final f = File(p.join(updateDir, 'applied.txt'));
    if (!f.existsSync()) return null;
    try {
      final lines = f.readAsLinesSync().where((l) => l.isNotEmpty).toList();
      var to = 0;
      final swapped = <String>[];
      for (final l in lines) {
        final x = l.split('\t');
        if (x[0] == 'to' && x.length == 3) to = int.tryParse(x[2]) ?? 0;
        if (x[0] == 'swap' && x.length == 3 && x[1] == '1') swapped.add(x[2]);
      }
      return _Applied(to, lines.isNotEmpty && lines.last == 'done', swapped);
    } catch (_) {
      return null;
    }
  }

  static Future<int> _ownBuild() async {
    final info = await PackageInfo.fromPlatform();
    return int.tryParse(info.buildNumber) ?? 0;
  }

  /// 「下次退出时更新」换完以后的自检（命令行带 [verifyFlag]）：不显示窗口（runner 也认这个开关）、不带下载器、
  /// 不建单实例；画出一帧、写启动标记就退出。返回退出码。
  static Future<int> verifyRun() async {
    runApp(const SizedBox.shrink());
    try {
      await WidgetsBinding.instance.endOfFrame.timeout(const Duration(seconds: 10));
    } catch (_) {}
    final build = await _ownBuild();
    instance.writeStartedMarker(build);
    debugPrint('[MoUpdate] 自检：构建 $build 起来了');
    return 0;
  }
}

class _Applied {
  _Applied(this.toBuild, this.done, this.swappedWithOld);
  final int toBuild;
  final bool done;
  final List<String> swappedWithOld;
}
