import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/services/single_instance_service.dart';

/// 命令行停下、带起摩多托管的那一份下载器（换版、更新时用）：
/// - `Moduo.exe --stop-downloader`：让托管的 qBittorrent 正常退出（WebAPI 的 `app/shutdown`，凭据摩多自己读），
///   等它退完（上限 [MoManagedQbit.exitTimeout]）；到时还没退才结束这一个进程。
/// - `Moduo.exe --start-downloader`：把托管的 qBittorrent 带起来、等它能连上，然后退出。
///
/// 都不开窗口（不调 runApp，第一帧不出，runner 不会显示窗口）。只动用摩多专用 profile 的那一个进程，用户自己的
/// qBittorrent 不碰。这份配置下摩多正开着时不做（退出码 3），换版本来就要先关摩多。
/// 退出码：0 做完（或本来就是要的状态），1 没做成，3 摩多正在运行，64 参数不对。
/// 结果写一行到 Moduo.exe 旁边的 `logs\downloader-cli.log`（不写凭据、不写任务名）。
abstract final class MoDownloaderCli {
  static const String stopFlag = '--stop-downloader';
  static const String startFlag = '--start-downloader';

  /// 参数里有没有这两个开关。
  static bool handles(List<String> args) => args.contains(stopFlag) || args.contains(startFlag);

  /// 做完返回退出码。
  static Future<int> run(List<String> args, {MoManagedQbit? qbit, Future<bool> Function()? appRunning, void Function(String)? log}) async {
    final stop = args.contains(stopFlag);
    final start = args.contains(startFlag);
    final write = log ?? _log;
    if (stop == start) {
      write('参数不对：$stopFlag 和 $startFlag 只能给一个');
      return 64;
    }
    if (await (appRunning ?? SingleInstanceService.anotherInstanceRunning)()) {
      write('摩多正在运行，不动下载器');
      return 3;
    }
    final q = qbit ?? MoManagedQbit.instance;
    final sw = Stopwatch()..start();
    if (stop) {
      if (!await q.processRunning()) {
        write('停下载器：本来就没在运行');
        return 0;
      }
      await q.shutdownForExit();
      if (!await q.processRunning()) {
        write('停下载器：正常退出，用了 ${sw.elapsedMilliseconds} 毫秒');
        return 0;
      }
      final killed = await q.killDedicated();
      write(killed
          ? '停下载器：${sw.elapsedMilliseconds} 毫秒内没有正常退出，结束了进程'
          : '停下载器：没能停下（${sw.elapsedMilliseconds} 毫秒）');
      return killed ? 0 : 1;
    }
    try {
      await MoNet.instance.load();
    } catch (_) {}
    final r = await q.ensureRunning();
    final ok = r == MoQbitStartResult.ready;
    write('起下载器：${r.name}，用了 ${sw.elapsedMilliseconds} 毫秒');
    return ok ? 0 : 1;
  }

  static void _log(String line) {
    debugPrint('[MoDownloaderCli] $line');
    try {
      final dir = Directory('${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}logs');
      dir.createSync(recursive: true);
      final t = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      File('${dir.path}${Platform.pathSeparator}downloader-cli.log').writeAsStringSync(
          '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)} $line\n',
          mode: FileMode.append);
    } catch (_) {}
  }
}
