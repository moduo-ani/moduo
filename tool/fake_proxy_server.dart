import 'dart:io';

import 'fake_proxy/fake_proxy.dart';
import 'fake_rss/fake_rss.dart';

/// 实机测试网络通路用（只听 127.0.0.1，不向外发任何请求）：
///
/// ```
/// dart tool/fake_proxy_server.dart [订阅源端口=18390] [HTTP 代理端口=18391] [SOCKS5 端口=18392] [--private] [--auth]
/// ```
///
/// - 假订阅源：`http://rss.example.test:18390/rss?key=secret-passkey-123`。`.test` 直连解析不了，
///   只有经过下面的假代理才能通，用来看「直连连不上、走代理能通」。条目里的种子地址也指到
///   `rss.example.test`（`--private` 时种子带 private 标记）。
/// - 假代理：HTTP（`127.0.0.1:18391`，绝对地址和 CONNECT）和 SOCKS5（`127.0.0.1:18392`）。只放行
///   `rss.example.test`，别的目标一律拒绝（所以 Bangumi 之类的真实站点经它连不上，也不会被连）。
///   `--auth` 时两种代理都要用户名 `moduo`、密码 `proxy-pass`。
Future<void> main(List<String> args) async {
  final nums = [for (final a in args) if (int.tryParse(a) != null) int.parse(a)];
  final rssPort = nums.isNotEmpty ? nums[0] : 18390;
  final httpPort = nums.length > 1 ? nums[1] : 18391;
  final socksPort = nums.length > 2 ? nums[2] : 18392;
  final auth = args.contains('--auth');

  final rss = FakeRss()
    ..privateTorrents = args.contains('--private');
  await rss.start(port: rssPort);
  rss.torrentBase = 'http://rss.example.test:${rss.port}';
  final proxy = FakeProxy(
    hostMap: {'rss.example.test': rss.port},
    username: auth ? 'moduo' : null,
    password: auth ? 'proxy-pass' : null,
  );
  await proxy.start(httpPort: httpPort, socksPort: socksPort);
  stdout.writeln('fake rss   http://rss.example.test:${rss.port}/rss?key=${rss.key}  (只能经代理访问)');
  stdout.writeln('fake proxy http 127.0.0.1:${proxy.httpPort}  socks5 127.0.0.1:${proxy.socksPort}'
      '${auth ? '  用户名 moduo 密码 proxy-pass' : ''}');
  var ok = 0, denied = 0;
  while (true) {
    await Future<void>.delayed(const Duration(seconds: 1));
    for (final l in proxy.log.skip(ok)) {
      stdout.writeln('ok   $l');
    }
    for (final l in proxy.rejected.skip(denied)) {
      stdout.writeln('deny $l');
    }
    ok = proxy.log.length;
    denied = proxy.rejected.length;
  }
}
