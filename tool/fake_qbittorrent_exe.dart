import 'dart:async';
// 假的 qbittorrent.exe（测进程管理用）。不碰任何真的 qBittorrent。
//
//   dart tool/fake_qbittorrent_exe.dart --profile=<目录>
//
// 读 <目录>/qBittorrent/config/qBittorrent.ini 里的 WebUI 端口、用户名、PBKDF2 密码哈希，
// 在 127.0.0.1 上起假的 WebUI（登录按哈希校验，和真的一样：没写密码哈希就不起 WebUI）；
// 起来以后在 <目录>/fake-qbittorrent.pid 写进程号；收到 app/shutdown 就退出。
// 不带 --profile 时（模拟用户自己那一份）只写一行日志就退出，不监听任何端口。
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:nipaplay/moduo/download/mo_qbit_ini.dart';
import 'fake_qbittorrent/fake_qbittorrent.dart';

Future<void> main(List<String> args) async {
  final profileArg = args.where((a) => a.startsWith('--profile=')).firstOrNull;
  if (profileArg == null) {
    stdout.writeln('fake qbittorrent: no profile');
    return;
  }
  final profile = profileArg.substring('--profile='.length);
  final iniFile = File('$profile/qBittorrent/config/qBittorrent.ini');
  if (!iniFile.existsSync()) {
    stderr.writeln('fake qbittorrent: no ini');
    exit(2);
  }
  final ini = MoQbitIni.parse(iniFile.readAsStringSync());
  final hash = ini.get('Preferences', r'WebUI\Password_PBKDF2');
  final port = int.tryParse(ini.get('Preferences', r'WebUI\Port') ?? '') ?? 8080;
  final user = ini.get('Preferences', r'WebUI\Username') ?? 'admin';
  if (ini.get('Preferences', r'WebUI\Enabled') != 'true' || hash == null) {
    // 真的界面版也一样：没密码哈希时 WebUI 不起。
    stderr.writeln('fake qbittorrent: Credentials are not set');
    exit(3);
  }
  late FakeQbittorrent fake;
  // 实跑看「下完入库」（订阅的番冒红点）：FAKE_QB_SAVE 是默认保存位置（摩多按它自动加路径对应，指到一个本机扫描目录），
  // FAKE_QB_DONE 是一开始就下完的任务「名字|infohash;名字|infohash」（文件是保存位置下的「名字.mkv」）。
  // 没给时和真的一样读 ini 里的 Session\DefaultSavePath（摩多写的；重启以后默认保存位置还在）。
  // WebAPI 在 Windows 上回的是反斜杠路径（ini 里存的是正斜杠）。
  final iniSave = ini.get('BitTorrent', r'Session\DefaultSavePath');
  final save = Platform.environment['FAKE_QB_SAVE'] ??
      (iniSave != null && Platform.isWindows ? iniSave.replaceAll('/', r'\') : iniSave);
  fake = FakeQbittorrent(
    defaultSavePath: save == null || save.isEmpty ? '/downloads/' : (save.endsWith('/') ? save : '$save/'),
    username: user,
    password: '',
    passwordCheck: (p) => MoQbitPassword.verify(p, hash),
    onShutdown: () async {
      await fake.close();
      File('$profile/fake-qbittorrent.pid').deleteSync();
      exit(0);
    },
  );
  await fake.start(port: port);
  // 实机截图要看「下完、做种」时：环境变量 FAKE_QB_PROGRESS_STEP（每秒进度，比如 0.05）。
  for (final one in (Platform.environment['FAKE_QB_DONE'] ?? '').split(';')) {
    final parts = one.split('|');
    if (parts.length == 2 && parts[0].isNotEmpty) fake.addTorrent(parts[0], hash: parts[1], progress: 1, tags: const ['moduo']);
  }
  // 流畅度测试配置：<profile>/fake-tasks.json 是一开始就有的任务列表
  // [{"name","hash","state","progress","size","tags","dlspeed","upspeed","addedOn","savePath"}]，几十个做种、下载中、已完成的混在一起。
  final tasksFile = File('$profile/fake-tasks.json');
  if (tasksFile.existsSync()) {
    for (final t in (jsonDecode(tasksFile.readAsStringSync()) as List).cast<Map<String, dynamic>>()) {
      fake.addTorrent(
        t['name'] as String,
        hash: t['hash'] as String?,
        state: (t['state'] as String?) ?? 'stalledUP',
        progress: ((t['progress'] as num?) ?? 1).toDouble(),
        size: (t['size'] as num?)?.toInt() ?? 1288490188,
        savePath: t['savePath'] as String?,
        tags: ((t['tags'] as List?) ?? const ['moduo']).cast<String>(),
        dlspeed: (t['dlspeed'] as num?)?.toInt() ?? 0,
        upspeed: (t['upspeed'] as num?)?.toInt() ?? 0,
        addedOn: (t['addedOn'] as num?)?.toInt(),
      );
    }
  }
  // 实跑看「下完入库」：FAKE_QB_SAMPLE 是一个能播的样片，任务下完时拷到它的 content_path（已经有就不动）。
  final sample = Platform.environment['FAKE_QB_SAMPLE'];
  if (sample != null && sample.isNotEmpty && File(sample).existsSync()) {
    fake.onFinished = (t) {
      final target = File(t['content_path'] as String);
      try {
        if (!target.existsSync()) {
          target.parent.createSync(recursive: true);
          File(sample).copySync(target.path);
        }
        File('$profile/fake-finished.log').writeAsStringSync(
            '${DateTime.now().toIso8601String()} save_path=${t['save_path']} content_path=${t['content_path']}\n',
            mode: FileMode.append);
      } catch (e) {
        stderr.writeln('fake qbittorrent: could not write ${target.path}: $e');
      }
    };
  }
  // 上传的种子：按里面的 info 字典算真的 infohash、用 info.name 当任务名（和真的一样，摩多按 infohash 对任务；
  // 测试用的假站发的种子是本机造的）。
  fake.hashOfUpload = (bytes) => _torrentInfo(bytes).infoHash ?? sha1.convert(bytes).toString();
  fake.nameOfUpload = (bytes) => _torrentInfo(bytes).name;
  final step = double.tryParse(Platform.environment['FAKE_QB_PROGRESS_STEP'] ?? '');
  if (step != null && step > 0) fake.autoProgress(step: step);
  // 看「剩余空间不够」：FAKE_QB_FREE_GB（默认保存位置那块盘还剩几 GB）。
  final freeGb = double.tryParse(Platform.environment['FAKE_QB_FREE_GB'] ?? '');
  if (freeGb != null) fake.freeSpace = (freeGb * 1024 * 1024 * 1024).round();
  // 实机看连接诊断：FAKE_QB_DIAG=1 时「还没有人连进来过」、DHT 0 个节点，另有一个
  // Tracker 全部失败、一直没有速度的任务。
  if (Platform.environment['FAKE_QB_DIAG'] == '1') {
    fake
      ..connectionStatus = 'firewalled'
      ..dhtNodes = 0;
    fake.preferences['listen_port'] = 51413;
    final h = fake.addTorrent(
      '[Group] Tidal Library - 04 [1080p]',
      state: 'stalledDL',
      progress: 0.62,
      tags: const ['moduo'],
      trackers: [
        {'url': 'udp://tracker.example.test:1337/announce', 'status': 4, 'tier': 0, 'num_peers': 0, 'msg': 'timed out'},
        {'url': 'http://open.example.test:6969/announce', 'status': 4, 'tier': 1, 'num_peers': 0, 'msg': 'host not found'},
        {'url': 'https://bt.example.test/announce', 'status': 5, 'tier': 2, 'num_peers': 0, 'msg': 'torrent not registered'},
      ],
    );
    fake.torrents[h]!
      ..['num_seeds'] = 0
      ..['num_leechs'] = 0
      ..['tracker'] = '';
  }
  // 流畅度测试数空转时的请求：每 5 秒把收到的请求数（按路径）写进 <profile>/fake-requests.log（覆盖）。
  final requestLog = File('$profile/fake-requests.log');
  Timer.periodic(const Duration(seconds: 5), (_) {
    final byPath = <String, int>{};
    for (final r in fake.requests) {
      byPath[r.path] = (byPath[r.path] ?? 0) + 1;
    }
    try {
      requestLog.writeAsStringSync(
          '${DateTime.now().toIso8601String()} total=${fake.requests.length}\n${byPath.entries.map((e) => '${e.key} ${e.value}').join('\n')}\n');
    } catch (_) {}
  });
  File('$profile/fake-qbittorrent.pid').writeAsStringSync('$pid');
  stdout.writeln('fake qbittorrent listening on ${fake.uri}');
  await ProcessSignal.sigint.watch().first;
  await fake.close();
  exit(0);
}

/// 种子文件（bencode）：info 字典原始字节的 SHA-1（infohash）和 info.name。认不出来时都是 null。
({String? infoHash, String? name}) _torrentInfo(List<int> b) {
  var i = 0;
  int readInt(int end) {
    final v = int.parse(String.fromCharCodes(b.sublist(i, end)));
    return v;
  }

  // 跳过从 i 开始的一个值，返回它后面的位置
  int skip() {
    final c = b[i];
    if (c == 0x69) { // i...e
      i = b.indexOf(0x65, i) + 1;
    } else if (c == 0x6c || c == 0x64) { // l / d
      i++;
      while (b[i] != 0x65) {
        skip();
      }
      i++;
    } else { // <len>:<bytes>
      final colon = b.indexOf(0x3a, i);
      final len = readInt(colon);
      i = colon + 1 + len;
    }
    return i;
  }

  String readStr() {
    final colon = b.indexOf(0x3a, i);
    final len = readInt(colon);
    final s = utf8.decode(b.sublist(colon + 1, colon + 1 + len), allowMalformed: true);
    i = colon + 1 + len;
    return s;
  }

  try {
    if (b.isEmpty || b[0] != 0x64) return (infoHash: null, name: null);
    i = 1;
    while (b[i] != 0x65) {
      final key = readStr();
      if (key == 'info') {
        final start = i;
        String? name;
        i++; // d
        while (b[i] != 0x65) {
          final k = readStr();
          if (k == 'name') {
            name = readStr();
          } else {
            skip();
          }
        }
        i++;
        return (infoHash: sha1.convert(b.sublist(start, i)).toString(), name: name);
      }
      skip();
    }
  } catch (_) {}
  return (infoHash: null, name: null);
}

