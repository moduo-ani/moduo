import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

/// 摩多给 java 的参数。内存上限 512 MB。
const moPbhJvmOpts = [
  '-XX:+UseCompactObjectHeaders',
  '--enable-native-access=ALL-UNNAMED',
  '-Djdk.attach.allowAttachSelf=true',
  '-XX:+UseG1GC',
  '-XX:G1PeriodicGCInterval=60000',
  '-XX:MaxHeapFreeRatio=15',
  '-XX:MinHeapFreeRatio=5',
  '-Xss512k',
  '-XX:+UseStringDeduplication',
  '-XX:SoftMaxHeapSize=386M',
  '-Xmx512m',
  '-Dfile.encoding=UTF-8',
  '-Dstdout.encoding=UTF-8',
  '-Dstderr.encoding=UTF-8',
  '-Djava.awt.headless=true',
  '-Dpbh.nogui=true',
];

/// 启动 PeerBanHelper 的参数：只绑 127.0.0.1、随机端口和令牌、数据和临时目录都在摩多数据目录下；
/// 不开归属地时关掉 IP 库。
List<String> moPbhArgs({
  required String jar,
  required String dataDir,
  required String tmpDir,
  required int port,
  required String token,
  required bool ipdb,
}) =>
    [
      ...moPbhJvmOpts,
      '-Djava.io.tmpdir=$tmpDir',
      '-Dorg.sqlite.tmpdir=$tmpDir',
      '-XX:-UsePerfData',
      '-Dpbh.datadir=$dataDir',
      '-Dpbh.serverAddress=127.0.0.1',
      '-Dpbh.port=$port',
      '-Dpbh.apiToken=$token',
      '-Dpbh.release=moduo',
      if (!ipdb) '-Dpbh.forceDisableIPDB=true',
      '-jar',
      jar,
      'nogui',
    ];

/// 启动完成的那一行日志（`Lang.BOOT_TIME`）：封禁表从库里读回在这之前（实测报告 §8）。
bool moPbhBootLine(String line) => line.contains('启动完成') || RegExp(r'PeerBanHelper.*(started|took)', caseSensitive: false).hasMatch(line);

/// 摩多起的 PeerBanHelper 进程。
abstract class MoPbhProc {
  int get pid;

  /// stdout 和 stderr 的每一行（必须读掉，不然它会卡住）。
  Stream<String> get lines;
  Future<int> get exitCode;
  void kill();
}

/// 进程相关的系统调用。测试里换成假的。
abstract class MoPbhHost {
  /// 用 java.exe 普通模式启动（Dart 默认带 CREATE_NO_WINDOW：有看不见的控制台，能收 Ctrl+C）。
  Future<MoPbhProc> start(String exe, List<String> args, {required String workingDirectory});

  /// 让它正常退出：另起一个摩多进程连到它的控制台上发 Ctrl+C（`--moduo-ctrl-c=<pid>`）。发出去了返回 true。
  Future<bool> sendCtrlC(int pid);

  /// 放进「摩多关了就结束」的 Job 对象：摩多崩了它跟着退。
  void killWithModuo(int pid);

  /// 工作集（字节）；读不到时 null。「占用内存」由摩多自己读，不问它的接口。
  int? workingSet(int pid);

  /// 用这个数据目录在运行的 java 进程（上次摩多异常退出留下的）。
  Future<List<int>> leftovers(String dataDir);

  /// 结束一个进程（只给 [leftovers] 找到的、命令行里带摩多数据目录的用）。
  Future<void> killPid(int pid);
}

class _RealProc implements MoPbhProc {
  _RealProc(this.p) {
    final ctl = StreamController<String>.broadcast();
    void pipe(Stream<List<int>> s) =>
        s.transform(const Utf8Decoder(allowMalformed: true)).transform(const LineSplitter()).listen(ctl.add, onError: (_) {});
    pipe(p.stdout);
    pipe(p.stderr);
    _lines = ctl.stream;
  }
  final Process p;
  late final Stream<String> _lines;
  @override
  int get pid => p.pid;
  @override
  Stream<String> get lines => _lines;
  @override
  Future<int> get exitCode => p.exitCode;
  @override
  void kill() => p.kill(ProcessSignal.sigkill);
}

/// Windows 上真的那一套。
class MoWinPbhHost implements MoPbhHost {
  MoWinPbhHost({String? ctrlCExe}) : _ctrlCExe = ctrlCExe ?? Platform.resolvedExecutable;
  final String _ctrlCExe;

  static final _k = Platform.isWindows ? DynamicLibrary.open('kernel32.dll') : null;
  static int _job = 0;

  @override
  Future<MoPbhProc> start(String exe, List<String> args, {required String workingDirectory}) async {
    // 「忽略 Ctrl+C」会被子进程继承（摩多被别的启动器以新进程组启动时就带着），先清掉，java 才收得到（实测报告 §6.1）。
    _setCtrlHandlerIgnore(false);
    final p = await Process.start(exe, args, workingDirectory: workingDirectory, runInShell: false);
    return _RealProc(p);
  }

  @override
  Future<bool> sendCtrlC(int pid) async {
    try {
      final r = await Process.run(_ctrlCExe, ['--moduo-ctrl-c=$pid']).timeout(const Duration(seconds: 5));
      return r.exitCode == 0;
    } catch (e) {
      debugPrint('[MoPbh] 发 Ctrl+C 失败: $e');
      return false;
    }
  }

  static void _setCtrlHandlerIgnore(bool ignore) {
    final k = _k;
    if (k == null) return;
    try {
      final f = k.lookupFunction<Int32 Function(Pointer<Void>, Int32), int Function(Pointer<Void>, int)>('SetConsoleCtrlHandler');
      f(nullptr, ignore ? 1 : 0);
    } catch (_) {}
  }

  @override
  void killWithModuo(int pid) {
    final k = _k;
    if (k == null) return;
    try {
      final createJob = k.lookupFunction<IntPtr Function(Pointer<Void>, Pointer<Utf16>), int Function(Pointer<Void>, Pointer<Utf16>)>(
          'CreateJobObjectW');
      final setInfo = k.lookupFunction<Int32 Function(IntPtr, Int32, Pointer<Uint8>, Uint32), int Function(int, int, Pointer<Uint8>, int)>(
          'SetInformationJobObject');
      final openProcess = k.lookupFunction<IntPtr Function(Uint32, Int32, Uint32), int Function(int, int, int)>('OpenProcess');
      final assign = k.lookupFunction<Int32 Function(IntPtr, IntPtr), int Function(int, int)>('AssignProcessToJobObject');
      final close = k.lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');
      if (_job == 0) {
        final job = createJob(nullptr, nullptr);
        if (job == 0) return;
        // JOBOBJECT_EXTENDED_LIMIT_INFORMATION（x64 共 144 字节），LimitFlags 在第 16 字节：KILL_ON_JOB_CLOSE。
        final info = calloc<Uint8>(144);
        try {
          (info.cast<Uint32>() + 4).value = 0x2000;
          if (setInfo(job, 9, info, 144) == 0) {
            close(job);
            return;
          }
        } finally {
          calloc.free(info);
        }
        _job = job; // 一直开着；摩多进程没了，句柄关掉，里面的进程跟着结束。
      }
      // PROCESS_SET_QUOTA | PROCESS_TERMINATE
      final h = openProcess(0x0100 | 0x0001, 0, pid);
      if (h == 0) return;
      try {
        if (assign(_job, h) == 0) debugPrint('[MoPbh] 放进 Job 对象失败');
      } finally {
        close(h);
      }
    } catch (e) {
      debugPrint('[MoPbh] Job 对象: $e');
    }
  }

  @override
  int? workingSet(int pid) {
    final k = _k;
    if (k == null) return null;
    try {
      final openProcess = k.lookupFunction<IntPtr Function(Uint32, Int32, Uint32), int Function(int, int, int)>('OpenProcess');
      final getMem = k.lookupFunction<Int32 Function(IntPtr, Pointer<Uint8>, Uint32), int Function(int, Pointer<Uint8>, int)>(
          'K32GetProcessMemoryInfo');
      final close = k.lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');
      // PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_VM_READ
      final h = openProcess(0x1000 | 0x0010, 0, pid);
      if (h == 0) return null;
      final buf = calloc<Uint8>(72);
      try {
        buf.cast<Uint32>().value = 72;
        if (getMem(h, buf, 72) == 0) return null;
        // PROCESS_MEMORY_COUNTERS：WorkingSetSize 在第 16 字节。
        return (buf + 16).cast<Uint64>().value;
      } finally {
        calloc.free(buf);
        close(h);
      }
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<int>> leftovers(String dataDir) async {
    if (!Platform.isWindows) return const [];
    try {
      const script = "Get-CimInstance Win32_Process -Filter \"Name='java.exe'\" | "
          'ForEach-Object { "{0}`t{1}" -f \$_.ProcessId, \$_.CommandLine }';
      final r = await Process.run('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', script],
          stdoutEncoding: utf8, stderrEncoding: utf8);
      final want = '-Dpbh.datadir=$dataDir'.toLowerCase();
      return [
        for (final line in const LineSplitter().convert(r.stdout as String))
          if (line.split('\t') case [final pid, ...final rest]
              when int.tryParse(pid.trim()) != null && rest.join('\t').toLowerCase().contains(want))
            int.parse(pid.trim()),
      ];
    } catch (e) {
      debugPrint('[MoPbh] 列进程失败: $e');
      return const [];
    }
  }

  @override
  Future<void> killPid(int pid) async {
    try {
      await Process.run('taskkill', ['/PID', '$pid', '/T', '/F']);
    } catch (_) {}
  }
}
