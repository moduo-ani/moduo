import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

/// 摩多用的 qBittorrent 程序：随摩多带的 `qbittorrent-nox\qbittorrent-nox.exe`（只用这一份），
/// 或者测试配置里指定的程序（[fromUser]，比如假的 qbittorrent.exe）。
class MoQbitInstall {
  const MoQbitInstall({required this.exe, this.fromUser = false});

  /// 程序的完整路径。
  final String exe;

  /// 测试配置里指定的位置（`moduo_qbit_exe`），不是随摩多带的那一份。
  final bool fromUser;

  String get folder => File(exe).parent.path;

  /// 是 qbittorrent-nox（5.x，认 `--confirm-legal-notice`）。图形版 4.6 不认这个参数，传了会退出。
  bool get isNox => exe.replaceAll('/', r'\').split(r'\').last.toLowerCase() == MoLocalApps.noxExe;
}

/// 一个正在运行的进程。
class MoProcessInfo {
  const MoProcessInfo({required this.pid, required this.name, this.path = '', this.commandLine = ''});
  final int pid;
  final String name;
  final String path;
  final String commandLine;
}

/// 本机程序的检测和启动：找随摩多带的 nox、看文件在不在、列进程、启动进程。
/// 不再找用户装的 PeerBanHelper（旧的反吸血卡片去掉了）。测试里这些都换成假的。
class MoLocalApps {
  MoLocalApps({
    Future<String> Function(List<String> args)? reg,
    bool Function(String path)? exists,
    Map<String, String>? environment,
    Future<List<MoProcessInfo>> Function(String imageName)? processes,
    Future<int> Function(String exe, List<String> args)? start,
    Future<bool> Function(int pid)? alive,
    Future<bool> Function(int pid)? requestQuit,
    void Function(int pid)? kill,
    String? bundledDir,
  })  : _alive = alive ?? _realAlive,
        _requestQuit = requestQuit ?? _realRequestQuit,
        _kill = kill ?? ((pid) => Process.killPid(pid)),
        _bundledDir = bundledDir,
        _exists = exists ?? ((p) => File(p).existsSync()),
        _processes = processes ?? _realProcesses,
        _start = start ?? _realStart;

  static MoLocalApps instance = MoLocalApps();

  final bool Function(String path) _exists;
  final Future<List<MoProcessInfo>> Function(String imageName) _processes;
  final Future<int> Function(String exe, List<String> args) _start;
  final Future<bool> Function(int pid) _alive;
  final Future<bool> Function(int pid) _requestQuit;
  final void Function(int pid) _kill;
  final String? _bundledDir;

  static const noxExe = 'qbittorrent-nox.exe';
  static const guiExe = 'qbittorrent.exe';

  static Future<List<MoProcessInfo>> _realProcesses(String imageName) async {
    if (!Platform.isWindows) return const [];
    // 先用 tasklist 按名字看一眼（一次约 0.1 秒）：一个都没有就不起 PowerShell（一次约 1 秒）。
    // 退出时没起过下载器也要找一遍上次留下的专用 qBittorrent，以前每次退出都白等这 1 秒。
    if (!await _anyImageRunning(imageName.split(';'))) return const [];
    try {
      // 「a;b」查几个名字（列进程要起一次 PowerShell，合在一次里）。
      final filter = imageName.split(';').map((n) => "Name='$n'").join(' OR ');
      final script = "Get-CimInstance Win32_Process -Filter \"$filter\" | "
          'ForEach-Object { "{0}`t{1}`t{2}`t{3}" -f \$_.ProcessId, \$_.Name, \$_.ExecutablePath, \$_.CommandLine }';
      final r = await Process.run('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', script],
          stdoutEncoding: utf8, stderrEncoding: utf8);
      return [
        for (final line in const LineSplitter().convert(r.stdout as String))
          if (line.split('\t') case [final pid, final name, final path, ...final rest] when int.tryParse(pid.trim()) != null)
            MoProcessInfo(pid: int.parse(pid.trim()), name: name.trim(), path: path.trim(), commandLine: rest.join('\t').trim()),
      ];
    } catch (e) {
      debugPrint('[MoLocalApps] 列进程失败: $e');
      return const [];
    }
  }

  /// 这几个程序名里有没有正在运行的。tasklist 出错时当作「有」，回到原来的 PowerShell 那条路。
  static Future<bool> _anyImageRunning(List<String> names) async {
    for (final n in names) {
      try {
        final r = await Process.run('tasklist', ['/FI', 'IMAGENAME eq $n', '/NH', '/FO', 'CSV'],
            stdoutEncoding: systemEncoding, stderrEncoding: systemEncoding);
        if (r.exitCode != 0 || '${r.stdout}'.toLowerCase().contains('"${n.toLowerCase()}"')) return true;
      } catch (_) {
        return true;
      }
    }
    return false;
  }

  /// 这个进程号还在不在（等 qBittorrent 退出时轮询用；tasklist 比起 PowerShell 快）。
  static Future<bool> _realAlive(int pid) async {
    if (!Platform.isWindows) return false;
    try {
      final r = await Process.run('tasklist', ['/FI', 'PID eq $pid', '/NH', '/FO', 'CSV'],
          stdoutEncoding: systemEncoding, stderrEncoding: systemEncoding);
      return '${r.stdout}'.contains('"$pid"');
    } catch (_) {
      return false;
    }
  }

  static Future<int> _realStart(String exe, List<String> args) async {
    final p = await Process.start(exe, args, mode: ProcessStartMode.detached, workingDirectory: File(exe).parent.path);
    return p.pid;
  }

  // ------------------------------------------------------------------
  // qBittorrent
  // ------------------------------------------------------------------

  /// 随摩多带的 nox 所在的文件夹：exe 旁边的 `qbittorrent-nox`（构建时由 windows/CMakeLists.txt 拷进去）。
  String get bundledDir =>
      _bundledDir ?? '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}qbittorrent-nox';

  /// 随摩多带的 qbittorrent-nox；文件不在（构建时没拷进来、或者被删了）时 null。
  MoQbitInstall? bundledQbittorrent() {
    final exe = '$bundledDir${Platform.pathSeparator}$noxExe';
    return _exists(exe) ? MoQbitInstall(exe: exe) : null;
  }

  /// 测试配置里指定的程序（`moduo_qbit_exe`）；文件不在时 null（不换成别的）。
  MoQbitInstall? userQbittorrent(String exe) => _exists(exe) ? MoQbitInstall(exe: exe, fromUser: true) : null;

  /// 空白网页界面的目录（`blank-ui\public\index.html` 在才算），见 `moQbitBlankWebUi`。默认是随摩多带的那一份
  /// 旁边的；[folder] 给了就找那个目录（装在组件目录里的新版本，见 `MoQbitComponent`）。
  String? blankUiDir({String? folder}) {
    final dir = '${folder ?? bundledDir}${Platform.pathSeparator}blank-ui';
    return _exists('$dir${Platform.pathSeparator}public${Platform.pathSeparator}index.html') ? dir : null;
  }

  /// 正在运行的 qBittorrent 进程（nox 和图形版都算）。
  Future<List<MoProcessInfo>> qbittorrentProcesses() => _processes('$noxExe;$guiExe');

  /// 用摩多专用那份 profile 的进程（不管是 nox 还是以前的图形版）；没有时 null。
  Future<MoProcessInfo?> dedicatedQbitProcess(String profile) async {
    for (final p in await qbittorrentProcesses()) {
      if (_hasProfile(p.commandLine, profile)) return p;
    }
    return null;
  }

  /// 摩多专用那一份在不在运行；在时返回进程号。
  Future<int?> dedicatedQbitPid(String profile) async => (await dedicatedQbitProcess(profile))?.pid;

  static bool _hasProfile(String commandLine, String profile) {
    String n(String s) => s.replaceAll('/', r'\').toLowerCase();
    return n(commandLine).contains('--profile=') && n(commandLine).contains(n(profile));
  }

  /// 文件在不在。
  bool exists(String path) => _exists(path);

  /// 进程号 [pid] 还在不在。
  Future<bool> alive(int pid) => _alive(pid);

  Future<int> start(String exe, List<String> args) => _start(exe, args);

  /// 不经 WebAPI 让进程正常退出（下载器不认摩多存的密码、登录不进去时用）：给它的主线程发 WM_QUIT。
  /// qbittorrent-nox（Qt 的事件循环）收到后照常收尾：存续传数据、关会话再退，和 WebAPI 的 `app/shutdown` 一样
  /// （测试实例实测：日志「发起了 qBittorrent 终止操作 → 已完成恢复数据保存 → 准备好退出」）。nox 是摩多用
  /// detached 方式起的，没有控制台，发不了 Ctrl+C。发出去了返回 true；退没退由调用方轮询 [alive]。
  Future<bool> requestQuit(int pid) => _requestQuit(pid);

  /// 结束进程（正常退出等不到时；测试里换成假的）。
  void kill(int pid) => _kill(pid);

  static Future<bool> _realRequestQuit(int pid) async {
    if (!Platform.isWindows) return false;
    try {
      final k32 = DynamicLibrary.open('kernel32.dll');
      final u32 = DynamicLibrary.open('user32.dll');
      final snapshot = k32.lookupFunction<IntPtr Function(Uint32, Uint32), int Function(int, int)>('CreateToolhelp32Snapshot');
      final first = k32.lookupFunction<Int32 Function(IntPtr, Pointer<Uint8>), int Function(int, Pointer<Uint8>)>('Thread32First');
      final next = k32.lookupFunction<Int32 Function(IntPtr, Pointer<Uint8>), int Function(int, Pointer<Uint8>)>('Thread32Next');
      final close = k32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');
      final post = u32.lookupFunction<Int32 Function(Uint32, Uint32, IntPtr, IntPtr), int Function(int, int, int, int)>(
          'PostThreadMessageW');
      // THREADENTRY32：dwSize, cntUsage, th32ThreadID, th32OwnerProcessID, tpBasePri, tpDeltaPri, dwFlags（7 个 4 字节）
      const size = 28;
      final h = snapshot(0x4 /* TH32CS_SNAPTHREAD */, 0);
      if (h == -1 || h == 0) return false;
      final te = calloc<Uint8>(size);
      try {
        te.cast<Uint32>().value = size;
        var ok = first(h, te);
        while (ok != 0) {
          final words = te.cast<Uint32>();
          // 快照里同一个进程最先出现的线程是主线程（Qt 的事件循环在主线程上）
          if (words[3] == pid) return post(words[2], 0x0012 /* WM_QUIT */, 0, 0) != 0;
          te.cast<Uint32>().value = size;
          ok = next(h, te);
        }
        return false;
      } finally {
        calloc.free(te);
        close(h);
      }
    } catch (e) {
      debugPrint('[MoLocalApps] 发 WM_QUIT 失败: $e');
      return false;
    }
  }
}
