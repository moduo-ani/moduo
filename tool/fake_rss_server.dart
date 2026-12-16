import 'dart:io';

import 'fake_rss/fake_rss.dart';

/// 实机截图用的假订阅源：`dart tool/fake_rss_server.dart 18390`，只听 127.0.0.1。
/// 地址 `http://127.0.0.1:18390/rss?key=secret-passkey-123`（Atom 是 `/atom`）。
/// 带 `--versions` 时多出同一组同一集的两个版本（看「要你挑」）。
///
/// 看自动下载：`--auto-demo` 多出两部番的旧条目（订阅用）；再加 `--fresh` 时另有一批
/// 「刚发布」的条目（发布时间是这个程序启动的时刻）：药屋第 56 集（会自动加）、「Hikari no Machi」
/// 第 5 集只有简体（规则偏好繁体时在等）、「Gunjou Choritsushi」第 1–7 集（一轮超过 5 条，停下）。
/// 先不带 `--fresh` 打开各订阅的自动下载，退出摩多，换成带 `--fresh` 的再启动摩多，就是「启动时补上」。
Future<void> main(List<String> args) async {
  final nums = [for (final a in args) if (int.tryParse(a) != null) int.parse(a)];
  final port = nums.isEmpty ? 18390 : nums.first;
  final fake = FakeRss();
  if (args.contains('--versions')) fake.items = FakeRss.sampleItemsWithVersions();
  if (args.contains('--auto-demo')) {
    final now = DateTime.now().toUtc();
    final old = now.subtract(const Duration(days: 2));
    FakeRssItem it(String title, DateTime at) =>
        FakeRssItem(title: title, guid: 'demo-$title', hash: (FakeRss.sha(title) * 3).substring(0, 40), size: 1288490188, published: at);
    fake.items = [
      if (args.contains('--fresh')) ...[
        it('[Group] Kusuriya no Hitorigoto - 56 [1080p]', now),
        it('[Moon] Hikari no Machi - 05 [1080p][CHS]', now.subtract(const Duration(minutes: 20))),
        for (var i = 7; i >= 1; i--) it('[Lumen] Gunjou Choritsushi - 0$i [1080p]', now.subtract(Duration(minutes: 10 - i))),
      ],
      it('[Moon] Hikari no Machi - 04 [1080p][CHT]', old),
      it('[Lumen] Gunjou Choritsushi - 00 [1080p]', old),
      ...FakeRss.sampleItems(),
    ];
  }
  await fake.start(port: port);
  stdout.writeln('fake rss on 127.0.0.1:${fake.port}  /rss /atom /slow /error /html /big');
}
