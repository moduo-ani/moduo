// 实机截图用：在 127.0.0.1 起一个带示例任务的假 qBittorrent WebUI。
//
//   dart tool/fake_qbittorrent_server.dart [端口，默认 18080] [4.6]
//
// 用户名 admin，密码 moduo-test（只是测试值）。下载中的任务每秒往前走一点。
// 不连任何真的 qBittorrent。Ctrl+C 结束。
import 'dart:io';

import 'fake_qbittorrent/fake_qbittorrent.dart';

Future<void> main(List<String> args) async {
  final port = args.isNotEmpty ? int.tryParse(args.first) ?? 18080 : 18080;
  final old = args.contains('4.6');
  final fake = old
      ? FakeQbittorrent.v46(password: 'moduo-test')
      : FakeQbittorrent(password: 'moduo-test', defaultSavePath: '/downloads/');
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  fake.categories['moduo'] = '';
  fake.addTorrent('[Group] Kusuriya no Hitorigoto - 53 [1080p]',
      progress: 0.62, dlspeed: 2202009, upspeed: 184320, savePath: '/downloads/real/2026年10月TV/药屋少女的呢喃 第三季/',
      tags: ['moduo', 'bgm:568244', 'ep:5'], category: 'moduo', addedOn: now - 300);
  fake.addTorrent('[Group] Shinseiki Evangelion - 03 [BD 1080p]',
      progress: 0.18, dlspeed: 1048576, savePath: '/downloads/real/1995年TV/10月-新世纪星舰战士/',
      tags: ['moduo', 'bgm:265', 'ep:3'], category: 'moduo', addedOn: now - 1200);
  fake.addTorrent('[Group] Fate kaleid liner Prisma Illya - 04 [Ma10p_1080p]',
      progress: 0.4, state: 'stoppedDL', savePath: '/downloads/real/BD/', tags: ['moduo', 'bgm:43951', 'ep:4'],
      category: 'moduo', addedOn: now - 4000);
  fake.addTorrent('Some.Linux.Distro.2026.iso', progress: 0.05, state: 'queuedDL', savePath: '/downloads/', addedOn: now - 5000);
  fake.addTorrent('[Group] Old Show - 12 [1080p]',
      progress: 1, state: 'stalledUP', upspeed: 61440, savePath: '/downloads/番剧/', addedOn: now - 86400);
  final done = fake.addTorrent('[Group] Kusuriya no Hitorigoto - 52 [1080p]',
      progress: 1, state: 'stoppedUP', savePath: '/downloads/real/2026年10月TV/药屋少女的呢喃 第三季/',
      tags: ['moduo', 'bgm:568244', 'ep:4'], category: 'moduo', addedOn: now - 90000);
  fake.torrents[done]!['content_path'] = '/downloads/real/2026年10月TV/药屋少女的呢喃 第三季/[Group] Kusuriya no Hitorigoto - 52 [1080p].mkv';
  final broken = fake.addTorrent('[Group] Missing Files - 01', progress: 0.33, state: 'missingFiles', addedOn: now - 100000);
  fake.torrents[broken]!['dlspeed'] = 0;
  fake.autoProgress(step: 0.0005);
  final uri = await fake.start(port: port);
  stdout.writeln('fake qBittorrent ${fake.appVersion} listening on $uri');
  await ProcessSignal.sigint.watch().first;
  await fake.close();
  exit(0);
}
