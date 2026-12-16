import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shelf/shelf.dart';

/// 远程请求里能扩大访问面的写操作：加媒体库根目录、加 WebDAV /
/// SMB 连接、让这台电脑登录媒体服务器。拿到访问令牌的一方原来能直接做这些事
/// （比如把 `C:\` 加成库根，等于能读整个磁盘）。现在只登记成「待确认」，要在
/// 这台电脑的界面上点「允许」才生效。
///
/// 所有 HTTP 请求都算远程（本机浏览器里的网页也能向 127.0.0.1 发请求，所以回环
/// 不豁免）；摩多自己的界面不走 HTTP，不受影响。

enum MoRemoteActionKind { folder, webdav, smb, mediaServer }

/// 一条等确认的远程操作。
class MoPendingRemoteAction {
  MoPendingRemoteAction({
    required this.id,
    required this.kind,
    required this.subject,
    required this.from,
    required this.createdAt,
    required Future<Response> Function() apply,
    this.service,
    this.account,
  }) : _apply = apply;

  final String id;
  final MoRemoteActionKind kind;

  /// 要加的东西：文件夹路径、服务器地址。
  final String subject;

  /// 媒体服务器的种类（Jellyfin / Emby / 弹弹play）。
  final String? service;

  /// 媒体服务器的用户名（不含密码）。
  final String? account;

  /// 请求方地址（TCP 对端）。
  final String from;
  final DateTime createdAt;
  final Future<Response> Function() _apply;

  String get dedupeKey => '${kind.name}|$service|$subject|$account';
}

/// 待确认的远程操作和中间件。
class MoRemoteConfirmGate extends ChangeNotifier {
  MoRemoteConfirmGate({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  static final MoRemoteConfirmGate instance = MoRemoteConfirmGate();

  /// 没人处理时多久作废。
  static const Duration expiry = Duration(minutes: 10);

  /// 最多同时等这么多条；再多返回 429。
  static const int maxPending = 10;

  final DateTime Function() _clock;
  final List<MoPendingRemoteAction> _pending = <MoPendingRemoteAction>[];
  int _seq = 0;

  /// 摩多界面登记的确认框；返回 true 是「允许」。没有登记时请求一直等到作废。
  Future<bool> Function(MoPendingRemoteAction action)? presenter;
  bool _presenting = false;

  List<MoPendingRemoteAction> get pending => List.unmodifiable(_pending);

  /// 这次请求要不要先确认；要的话是哪一类。路径是挂在 `/api` 下以后的。
  static MoRemoteActionKind? gatedKind(String method, String path) {
    if (method.toUpperCase() != 'POST') return null;
    var normalized = path;
    while (normalized.startsWith('/')) {
      normalized = normalized.substring(1);
    }
    if (normalized.startsWith('api/')) normalized = normalized.substring(4);
    while (normalized.endsWith('/')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    switch (normalized) {
      case 'media/local/manage/folders':
        return MoRemoteActionKind.folder;
      case 'media/local/manage/webdav':
        return MoRemoteActionKind.webdav;
      case 'media/local/manage/smb':
        return MoRemoteActionKind.smb;
    }
    if (normalized.startsWith('settings/network/')) {
      return MoRemoteActionKind.mediaServer;
    }
    return null;
  }

  /// 包一层：要确认的写操作先登记、回 202；其余照常。
  Handler wrap(Handler inner) {
    return (Request request) async {
      final kind = gatedKind(request.method, request.url.path);
      if (kind == null) return inner(request);
      final body = await request.read().expand((chunk) => chunk).toList();
      final replay = request.change(body: body);
      return submit(
        kind: kind,
        body: body,
        path: request.url.path,
        from: requesterOf(request),
        apply: () => Future<Response>.sync(() => inner(replay)),
      );
    };
  }

  /// 登记一条（测试也直接调这个）。
  Response submit({
    required MoRemoteActionKind kind,
    required List<int> body,
    required String path,
    required String from,
    required Future<Response> Function() apply,
  }) {
    _expire();
    final details = _describe(kind, body, path);
    if (details == null) {
      return _json(HttpStatus.badRequest, {
        'success': false,
        'message': '请求内容不完整',
      });
    }
    final action = MoPendingRemoteAction(
      id: 'p${++_seq}',
      kind: kind,
      subject: details.subject,
      service: details.service,
      account: details.account,
      from: from,
      createdAt: _clock(),
      apply: apply,
    );
    final duplicate = _pending.any((a) => a.dedupeKey == action.dedupeKey);
    if (!duplicate) {
      if (_pending.length >= maxPending) {
        return _json(HttpStatus.tooManyRequests, {
          'success': false,
          'message': '那台电脑上待确认的请求过多，处理后再试',
        });
      }
      _pending.add(action);
      notifyListeners();
      unawaited(_presentNext());
    }
    return _json(HttpStatus.accepted, {
      'success': false,
      'pending': true,
      'message': '需在那台电脑上点「允许」后生效',
    });
  }

  /// 「允许」：执行，返回执行结果的状态码。
  Future<int> approve(String id) async {
    final action = _take(id);
    if (action == null) return HttpStatus.gone;
    try {
      final response = await action._apply();
      return response.statusCode;
    } catch (e) {
      debugPrint('[MoRemoteConfirm] 执行已允许的操作失败: $e');
      return HttpStatus.internalServerError;
    }
  }

  /// 「拒绝」。
  void reject(String id) {
    _take(id);
  }

  MoPendingRemoteAction? _take(String id) {
    final index = _pending.indexWhere((a) => a.id == id);
    if (index < 0) return null;
    final action = _pending.removeAt(index);
    notifyListeners();
    return action;
  }

  void _expire() {
    final now = _clock();
    final before = _pending.length;
    _pending.removeWhere((a) => now.difference(a.createdAt) > expiry);
    if (_pending.length != before) notifyListeners();
  }

  Future<void> _presentNext() async {
    final show = presenter;
    if (show == null || _presenting) return;
    _expire();
    if (_pending.isEmpty) return;
    final action = _pending.first;
    _presenting = true;
    try {
      final allowed = await show(action);
      if (allowed) {
        final status = await approve(action.id);
        debugPrint('[MoRemoteConfirm] 已允许 ${action.kind.name}，结果 $status');
      } else {
        reject(action.id);
      }
    } catch (e) {
      debugPrint('[MoRemoteConfirm] 确认框出错: $e');
      reject(action.id);
    } finally {
      _presenting = false;
    }
    if (_pending.isNotEmpty) unawaited(_presentNext());
  }

  /// 界面登记确认框以后，把已经在等的请求拿出来问。
  void attachPresenter(Future<bool> Function(MoPendingRemoteAction) show) {
    presenter = show;
    unawaited(_presentNext());
  }

  void detachPresenter(Future<bool> Function(MoPendingRemoteAction) show) {
    if (presenter == show) presenter = null;
  }

  /// 确认框里「谁发来的」：带了设备名（遥控端的
  /// `X-NipaPlay-Remote-Client-Name`）时写「设备名（地址）」，否则只写地址。
  static String requesterOf(Request request) {
    final address = remoteAddressOf(request);
    String? name;
    request.headers.forEach((key, value) {
      if (key.toLowerCase() == 'x-nipaplay-remote-client-name') name = value.trim();
    });
    final n = name;
    if (n == null || n.isEmpty || n.length > 64) return address;
    return '$n（$address）';
  }

  static String remoteAddressOf(Request request) {
    final info = request.context['shelf.io.connection_info'];
    if (info is HttpConnectionInfo) return info.remoteAddress.address;
    return '未知地址';
  }

  static ({String subject, String? service, String? account})? _describe(
    MoRemoteActionKind kind,
    List<int> body,
    String path,
  ) {
    Map<String, dynamic> payload;
    try {
      final decoded = json.decode(utf8.decode(body));
      if (decoded is! Map) return null;
      payload = Map<String, dynamic>.from(decoded);
    } catch (_) {
      return null;
    }
    String? text(String key) {
      final value = payload[key];
      if (value == null) return null;
      final s = value.toString().trim();
      return s.isEmpty ? null : s;
    }

    switch (kind) {
      case MoRemoteActionKind.folder:
        final folder = text('path') ?? text('folderPath') ?? text('folder');
        return folder == null ? null : (subject: folder, service: null, account: null);
      case MoRemoteActionKind.webdav:
        final url = text('url') ?? text('wanUrl');
        if (url == null) return null;
        return (subject: url, service: text('name'), account: text('username'));
      case MoRemoteActionKind.smb:
        final host = text('host') ?? text('wanHost');
        if (host == null) return null;
        return (subject: host, service: text('name'), account: text('username'));
      case MoRemoteActionKind.mediaServer:
        final segments = path.split('/').where((s) => s.isNotEmpty).toList();
        final service = segments.isEmpty ? null : segments.last;
        final server = text('serverUrl') ?? text('url') ?? '';
        return (subject: server, service: service, account: text('username'));
    }
  }

  static Response _json(int status, Map<String, dynamic> body) => Response(
        status,
        body: json.encode(body),
        headers: const {'Content-Type': 'application/json; charset=utf-8'},
      );
}
