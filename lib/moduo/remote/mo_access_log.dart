import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/utils/storage_service.dart';
import 'package:shelf/shelf.dart';

import 'mo_remote_access_guard.dart';

/// 远程访问的请求日志：别的设备连进来的每个请求记一行。
///
/// 写在 `<数据目录>\logs\remote-access.log`，字段之间用制表符：
///
/// ```
/// 时间  对方 IP  方法  路径[?参数名]  状态码  耗时  发出的字节  [断开|出错]
/// ```
///
/// - **不记**令牌、`Authorization`、Cookie，也不记任何查询参数的值（只留参数名）；给手机输入文字的
///   地址里带着一次性密钥，写成 `api/remote/input/*`。
/// - 挂在访问令牌守卫的外面，401、429 也记得到。
/// - 有响应体的请求等传完才写：推流的耗时和字节数是真的，没传完就断开的行尾写「断开」。
/// - 不走 `debugPrint`：播放一部片会有很多次 Range 请求，别把调试日志刷满。
/// - 超过 [maxBytes] 改名成 `.old`（只留一份旧的）。
class MoAccessLog {
  MoAccessLog({
    Future<Directory> Function()? directory,
    DateTime Function()? clock,
    this.maxBytes = 2 * 1024 * 1024,
  })  : _directory = directory ?? _defaultDirectory,
        _clock = clock ?? DateTime.now;

  static const String fileName = 'remote-access.log';

  final Future<Directory> Function() _directory;
  final DateTime Function() _clock;
  final int maxBytes;

  final List<String> _pending = [];
  Future<void>? _flushing;

  static Future<Directory> _defaultDirectory() async {
    final base = await StorageService.getAppStorageDirectory();
    return Directory('${base.path}${Platform.pathSeparator}logs');
  }

  Middleware get middleware => (Handler inner) => (Request request) async {
        final watch = Stopwatch()..start();
        final at = _clock();
        void write(int status, int bytes, [String? end]) => _add([
              stamp(at),
              MoRemoteAccessGuard.clientAddress(request),
              request.method,
              describePath(request.url),
              '$status',
              '${watch.elapsedMilliseconds}ms',
              '$bytes',
              if (end != null) end,
            ].join('\t'));

        final Response response;
        try {
          response = await inner(request);
        } catch (_) {
          write(500, 0, '出错');
          rethrow;
        }
        // 没有响应体的当场写；别的等传完。
        if (request.method == 'HEAD' ||
            response.contentLength == 0 ||
            response.statusCode == 204 ||
            response.statusCode == 304) {
          write(response.statusCode, 0);
          return response;
        }
        return response.change(
          body: _counted(response.read(), (bytes, end) => write(response.statusCode, bytes, end)),
        );
      };

  /// 服务启动、停止时记一行，写清绑在哪。
  void note(String text) => _add('${stamp(_clock())}\t$text');

  /// 原样转发 [source]，结束、出错或被对方断开时回报一次发了多少字节。
  static Stream<List<int>> _counted(
    Stream<List<int>> source,
    void Function(int bytes, String? end) done,
  ) {
    var bytes = 0;
    var reported = false;
    void report(String? end) {
      if (reported) return;
      reported = true;
      done(bytes, end);
    }

    StreamSubscription<List<int>>? sub;
    late final StreamController<List<int>> out;
    out = StreamController<List<int>>(
      sync: true,
      onListen: () {
        sub = source.listen(
          (chunk) {
            bytes += chunk.length;
            out.add(chunk);
          },
          onError: (Object error, StackTrace stack) {
            report('出错');
            out.addError(error, stack);
          },
          onDone: () {
            report(null);
            out.close();
          },
        );
      },
      onPause: () => sub?.pause(),
      onResume: () => sub?.resume(),
      onCancel: () {
        report('断开');
        return sub?.cancel();
      },
    );
    return out.stream;
  }

  static final RegExp _safeName = RegExp(r'^[A-Za-z0-9_.\-]{1,40}$');

  /// 日志里的地址：路径加参数名，不带参数值；认不出的参数名写成 `*`。
  @visibleForTesting
  static String describePath(Uri url) {
    var path = url.path;
    const inputPrefix = 'api/remote/input/';
    if (path.startsWith(inputPrefix)) path = '$inputPrefix*';
    if (path.length > 200) path = '${path.substring(0, 200)}…';
    path = '/$path';
    if (!url.hasQuery || url.query.isEmpty) return path;
    final names = <String>{
      for (final part in url.query.split('&'))
        if (part.isNotEmpty) _nameOf(part),
    };
    return names.isEmpty ? path : '$path?${names.take(12).join('&')}';
  }

  static String _nameOf(String part) {
    final eq = part.indexOf('=');
    // 没有等号的整段都可能是值，不写出来。
    if (eq <= 0) return '*';
    final name = part.substring(0, eq);
    return _safeName.hasMatch(name) ? name : '*';
  }

  @visibleForTesting
  static String stamp(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}'
        '.${t.millisecond.toString().padLeft(3, '0')}';
  }

  void _add(String line) {
    _pending.add(line);
    _flushing ??= _flush().whenComplete(() => _flushing = null);
  }

  Future<void> _flush() async {
    while (_pending.isNotEmpty) {
      final text = '${_pending.join('\n')}\n';
      _pending.clear();
      try {
        final dir = await _directory();
        await dir.create(recursive: true);
        final file = File('${dir.path}${Platform.pathSeparator}$fileName');
        if (await file.exists() && await file.length() > maxBytes) {
          final old = File('${file.path}.old');
          if (await old.exists()) await old.delete();
          await file.rename(old.path);
        }
        await file.writeAsString(text, mode: FileMode.append);
      } catch (_) {
        // 日志写不进去不影响服务。
      }
    }
  }

  /// 等已经记下的都写进文件。
  Future<void> flush() async {
    while (_flushing != null) {
      await _flushing;
    }
  }
}
