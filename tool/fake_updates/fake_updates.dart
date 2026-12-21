import 'dart:convert';
import 'dart:io';

/// 本地假的新集清单（测试用）。只听 127.0.0.1，数据在内存里，不向外发任何请求。
///
/// `/v1/updates/mikan`、`/v1/updates/mikan/all` 是清单；`/_fake/…` 切换情况：
/// - `new?m=…&g=…&e=…&p=…&t=…&maybe=1`：这个订阅源有新发布，序号加一。`p` 写空的就是没写发布时间。
/// - `stale?hours=…`：停了几小时，503 带上次检查的时间；`busy`：503 不带；`down`：直接断开；`off`：404；`ok`：恢复。
/// - `epoch`：重建过，序号从头编；`old`：现有的都只在全部那份里；`spread?min=…`：随机等几分钟。
/// - `status`：现在的情况，`gets` 是清单被取了几次。
class FakeUpdates {
  HttpServer? _server;
  Uri get base => Uri.parse('http://127.0.0.1:${_server!.port}');

  /// 取清单的请求：路径（带查询）和请求头。
  final requests = <({String uri, Map<String, String> headers})>[];

  String mode = 'ok';
  int epoch = 0xa1, latest = 100, since = 0, spread = 0, checked = 0;
  final rows = <String, Map<String, Object?>>{};

  static int _now() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen(_handle);
  }

  Future<void> close() async => _server?.close(force: true);

  void _control(String what, Map<String, String> q) {
    switch (what) {
      case 'new':
        final m = int.parse(q['m']!), g = int.parse(q['g']!);
        rows['$m:$g'] = {
          'm': m,
          'g': g,
          'n': ++latest,
          'e': num.tryParse(q['e'] ?? ''),
          't': int.tryParse(q['t'] ?? '') ?? _now(),
          'p': q['p'] == '' ? null : int.tryParse(q['p'] ?? '') ?? _now() - 600,
          if (q['maybe'] == '1') 'maybe': true,
        };
      case 'stale':
        mode = what;
        checked = _now() - (double.parse(q['hours'] ?? '3') * 3600).round();
      case 'busy' || 'down' || 'off' || 'ok':
        mode = what;
      case 'epoch':
        epoch++;
        latest = since = 0;
        for (final r in rows.values) {
          r['n'] = ++latest;
        }
      case 'old':
        since = latest;
      case 'spread':
        spread = int.parse(q['min']!);
    }
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response, path = req.uri.path;
    if (path.startsWith('/_fake/')) {
      _control(path.substring(7), req.uri.queryParameters);
      res.write(jsonEncode({'gets': requests.length, 'mode': mode}));
      return res.close();
    }
    final all = path == '/v1/updates/mikan/all';
    if (!all && path != '/v1/updates/mikan') {
      res.statusCode = 404;
      return res.close();
    }
    final headers = <String, String>{};
    req.headers.forEach((k, v) => headers[k] = v.join(','));
    requests.add((uri: '${req.uri}', headers: headers));
    switch (mode) {
      case 'down':
        (await res.detachSocket(writeHeaders: false)).destroy();
        return;
      case 'off':
        res.statusCode = 404;
        res.write(jsonEncode({'error': {'code': 'unsupported'}}));
      case 'busy':
        res.statusCode = 503;
        res.write(jsonEncode({'error': {'code': 'busy'}}));
      case 'stale':
        res.statusCode = 503;
        res.headers.set('X-Moduo-Checked', '$checked');
        res.write(jsonEncode({'error': {'code': 'stale'}, 'checked_at': checked}));
      default:
        res.headers.set('X-Moduo-Checked', '${_now()}');
        final body = jsonEncode({
          'epoch': epoch.toRadixString(16),
          'latest': latest,
          'since': all ? 0 : since,
          'spread': spread,
          'items': [for (final r in rows.values) if (all || (r['n']! as int) > since) r],
          'later': '以后加的字段',
        });
        final etag = '"${body.hashCode}"';
        res.headers.set('ETag', etag);
        if (req.headers.value('if-none-match') == etag) {
          res.statusCode = 304;
        } else {
          res.headers.contentType = ContentType('application', 'json', charset: 'utf-8');
          res.write(body);
        }
    }
    return res.close();
  }
}
