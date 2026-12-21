import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 本地假订阅源（测试和实机截图用）。只听 127.0.0.1，不向外发任何请求。
///
/// 路径：
/// - `/rss?key=…`：RSS 2.0。`key` 不对回 403（模拟带私人密钥的订阅地址）。带 ETag，
///   `If-None-Match` 对上了回 304。
/// - `/atom?key=…`：同样的条目，Atom 格式。
/// - `/slow`：过 [slowDelay] 才回（测超时）。
/// - `/error`：回 503。
/// - `/html`：回一个网页（测「不是订阅源」）。
/// - `/big`：回超过 9 MB 的内容（测大小上限）。
/// - `/dl/<hash>.torrent?key=…`：条目的种子文件（摩多自己抓种子）。`key` 不对回 403。
///   [privateTorrents] 时种子带 `private=1`。
/// - `/dl-html`：回登录页一类的网页（测「不是种子」）；`/dl-big`：回 11 MB（测种子大小上限）。
class FakeRss {
  FakeRss({this.key = 'secret-passkey-123', this.slowDelay = const Duration(seconds: 3)});

  final String key;
  final Duration slowDelay;

  HttpServer? _server;
  int get port => _server!.port;

  /// 每次请求记下路径和请求头（测试检查条件请求、User-Agent）。
  final requests = <({String path, Map<String, String> headers})>[];

  /// 当前的条目；改了以后 ETag 跟着变。
  List<FakeRssItem> items = sampleItems();

  /// 测「出错时留着上次的条目」：设了以后 `/rss`、`/atom` 都回这个状态码。
  int? failWith;

  /// 出错时带的 `Retry-After`。
  String? retryAfter;

  /// 条目里种子地址的前缀（`<enclosure>`）。实机和测试里改成能连上的假地址。
  String torrentBase = 'https://rss.example.com';

  /// 种子文件带 `private=1`。
  bool privateTorrents = false;

  String get etag => '"${items.length}-${items.map((i) => i.title).join('|').hashCode}"';

  Uri url(String path, {bool withKey = true}) =>
      Uri.parse('http://127.0.0.1:$port$path${withKey ? '?key=$key' : ''}');

  Future<void> start({int port = 0}) async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    _server!.listen(_handle);
  }

  Future<void> close() async => _server?.close(force: true);

  Future<void> _handle(HttpRequest req) async {
    final headers = <String, String>{};
    req.headers.forEach((name, values) => headers[name] = values.join(','));
    requests.add((path: req.uri.path, headers: headers));
    final res = req.response;
    switch (req.uri.path) {
      case '/rss':
      case '/atom':
        if (req.uri.queryParameters['key'] != key) {
          res.statusCode = 403;
          break;
        }
        if (failWith != null) {
          res.statusCode = failWith!;
          if (retryAfter != null) res.headers.set('retry-after', retryAfter!);
          break;
        }
        if (req.headers.value('if-none-match') == etag) {
          res.statusCode = 304;
          break;
        }
        res.headers.set('ETag', etag);
        res.headers.contentType = ContentType('application', req.uri.path == '/rss' ? 'rss+xml' : 'atom+xml', charset: 'utf-8');
        res.write(req.uri.path == '/rss' ? rss(items) : atom(items));
      case '/slow':
        await Future<void>.delayed(slowDelay);
        res.write(rss(items));
      case '/error':
        res.statusCode = 503;
      case '/html':
        res.headers.contentType = ContentType.html;
        res.write('<!DOCTYPE html><html><body>not a feed</body></html>');
      case '/big':
        res.headers.contentType = ContentType('application', 'rss+xml');
        res.write('<rss><channel>${'x' * (9 * 1024 * 1024)}</channel></rss>');
      case '/dl-html':
        res.headers.contentType = ContentType.html;
        res.write('<!DOCTYPE html><html><body>请先登录</body></html>');
      case '/dl-big':
        res.headers.contentType = ContentType('application', 'x-bittorrent');
        res.add(List<int>.filled(11 * 1024 * 1024, 0x30));
      default:
        final m = RegExp(r'^/dl/([0-9a-f]{40})\.torrent$').firstMatch(req.uri.path);
        final item = m == null ? null : items.where((i) => i.hash == m[1]).firstOrNull;
        if (item == null) {
          res.statusCode = 404;
        } else if (req.uri.queryParameters['key'] != key) {
          res.statusCode = 403;
        } else {
          res.headers.contentType = ContentType('application', 'x-bittorrent');
          res.add(buildTorrent(item.title, isPrivate: privateTorrents));
        }
    }
    await res.close();
  }

  /// RSS 2.0：磁链在 `<link>`，种子地址在 `<enclosure>`，另带一个 `<torrent:infoHash>`
  /// 命名空间元素（各站真实写法待核实，这里只是常见的样子）。
  String rss(List<FakeRssItem> items) {
    final b = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<rss version="2.0" xmlns:torrent="https://example.com/ns/torrent">')
      ..writeln('<channel><title>示例订阅源</title><link>https://rss.example.com/</link>');
    for (final i in items) {
      b
        ..writeln('<item>')
        ..writeln('<title>${_esc(i.title)}</title>')
        ..writeln('<guid isPermaLink="false">${_esc(i.guid)}</guid>')
        ..writeln(i.dated ? '<pubDate>${_rfc822(i.published)}</pubDate>' : '');
      if (i.magnet) b.writeln('<link>${_esc(_magnet(i))}</link>');
      if (i.torrent) {
        b.writeln('<enclosure url="${_esc('$torrentBase/dl/${i.hash}.torrent?key=$key')}" '
            'type="application/x-bittorrent" length="${i.size}"/>');
      }
      if (i.infoHashElement) b.writeln('<torrent:infoHash>${i.hash}</torrent:infoHash>');
      b.writeln('</item>');
    }
    b.writeln('</channel></rss>');
    return b.toString();
  }

  String atom(List<FakeRssItem> items) {
    final b = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<feed xmlns="http://www.w3.org/2005/Atom"><title>示例订阅源（Atom）</title>');
    for (final i in items) {
      b
        ..writeln('<entry><title>${_esc(i.title)}</title><id>${_esc(i.guid)}</id>')
        ..writeln('<updated>${i.published.toUtc().toIso8601String()}</updated>')
        ..writeln('<link rel="enclosure" type="application/x-bittorrent" length="${i.size}" '
            'href="${_esc('$torrentBase/dl/${i.hash}.torrent?key=$key')}"/>')
        ..writeln('</entry>');
    }
    b.writeln('</feed>');
    return b.toString();
  }

  String _magnet(FakeRssItem i) => 'magnet:?xt=urn:btih:${i.hash}&dn=${Uri.encodeComponent(i.title)}';

  static String _esc(String s) =>
      s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

  static String _rfc822(DateTime t) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final u = t.toUtc().add(const Duration(hours: 8));
    String two(int n) => n.toString().padLeft(2, '0');
    return '${days[u.weekday - 1]}, ${two(u.day)} ${months[u.month - 1]} ${u.year} ${two(u.hour)}:${two(u.minute)}:${two(u.second)} +0800';
  }

  /// 示例条目：两部作品、不同字幕组和分辨率、一条 v2、一条认不出作品名的。
  /// 示例条目，再加同一个字幕组同一集的两个版本（看「有多个版本，要你挑」）。
  static List<FakeRssItem> sampleItemsWithVersions() {
    final base = DateTime.utc(2026, 11, 14, 12);
    FakeRssItem v(String title, int hoursAgo) => FakeRssItem(
          title: title,
          guid: 'v-$title',
          hash: (sha(title) * 3).substring(0, 40),
          size: 1288490188,
          published: base.subtract(Duration(minutes: hoursAgo)),
        );
    return [
      v('[Group] Kusuriya no Hitorigoto - 55 [1080p][HEVC 10bit][简繁内封]', 20),
      v('[Group] Kusuriya no Hitorigoto - 55 [1080p][AVC 8bit][简体内嵌]', 10),
      ...sampleItems(),
    ];
  }

  static List<FakeRssItem> sampleItems() {
    final base = DateTime.utc(2026, 11, 14, 12);
    var n = 0;
    FakeRssItem it(String title, {int hoursAgo = 0, int size = 1288490188, bool magnet = true, bool torrent = true}) {
      n++;
      final hash = (sha(title) * 3).substring(0, 40);
      return FakeRssItem(
        title: title,
        guid: 'item-$n',
        hash: hash,
        size: size,
        published: base.subtract(Duration(hours: hoursAgo)),
        magnet: magnet,
        torrent: torrent,
      );
    }

    return [
      it('[Group] Kusuriya no Hitorigoto - 54 [1080p][简繁内封]', hoursAgo: 1),
      it('[Group] Kusuriya no Hitorigoto - 53 [1080p][简繁内封]', hoursAgo: 169),
      it('[Other] Kusuriya no Hitorigoto - 54 [720p]', hoursAgo: 2, size: 536870912),
      it('[Group] Kusuriya no Hitorigoto - 52v2 [1080p][简繁内封]', hoursAgo: 300, magnet: false),
      it('[Sub] Frieren - 30 [1080p][CHS]', hoursAgo: 5, size: 1395864371),
      it('[Sub] Frieren - 29 [1080p][CHS]', hoursAgo: 173, size: 1395864371, torrent: false),
      it('合集 2026 秋 打包', hoursAgo: 30, size: 32212254720),
    ];
  }

  /// 一个最小的单文件种子（bencode）：名字、分块长度、一个假的分块哈希；[isPrivate] 时
  /// info 里带 `private=1`。
  static List<int> buildTorrent(String name, {bool isPrivate = false, String? announce = 'http://tracker.example.test/announce'}) {
    final info = <String, Object>{
      'length': 1288490188,
      'name': name,
      'piece length': 1048576,
      'pieces': List<int>.filled(20, 7),
      if (isPrivate) 'private': 1,
    };
    return bencode({if (announce != null) 'announce': announce, 'info': info});
  }

  /// bencode 编码（字典按键排序）。
  static List<int> bencode(Object v) {
    final out = <int>[];
    void enc(Object v) {
      if (v is int) {
        out.addAll(ascii.encode('i${v}e'));
      } else if (v is String) {
        final b = utf8.encode(v);
        out
          ..addAll(ascii.encode('${b.length}:'))
          ..addAll(b);
      } else if (v is List<int>) {
        out
          ..addAll(ascii.encode('${v.length}:'))
          ..addAll(v);
      } else if (v is List) {
        out.add(0x6C);
        for (final e in v) {
          enc(e as Object);
        }
        out.add(0x65);
      } else if (v is Map<String, Object>) {
        out.add(0x64);
        final keys = v.keys.toList()..sort();
        for (final k in keys) {
          enc(k);
          enc(v[k]!);
        }
        out.add(0x65);
      } else {
        throw ArgumentError(v);
      }
    }

    enc(v);
    return out;
  }

  /// 假的「哈希」：只要稳定、是十六进制就行。
  static String sha(String s) {
    final bytes = utf8.encode(s);
    var h = 0x811c9dc5;
    final out = StringBuffer();
    for (var round = 0; round < 5; round++) {
      for (final b in bytes) {
        h = ((h ^ b) * 0x01000193) & 0xffffffff;
      }
      out.write(h.toRadixString(16).padLeft(8, '0'));
    }
    return out.toString();
  }
}

class FakeRssItem {
  const FakeRssItem({
    required this.title,
    required this.guid,
    required this.hash,
    required this.size,
    required this.published,
    this.magnet = true,
    this.torrent = true,
    this.infoHashElement = true,
    this.dated = true,
  });

  /// RSS 里写不写发布时间。
  final bool dated;
  final String title;
  final String guid;
  final String hash;
  final int size;
  final DateTime published;
  final bool magnet;
  final bool torrent;
  final bool infoHashElement;
}
