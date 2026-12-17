import 'dart:convert';

import 'package:http/http.dart' as transport;
import 'package:nipaplay/moduo/moduo_services.dart';
import 'package:nipaplay/services/dandanplay_service.dart';
import 'package:nipaplay/utils/http_header_utils.dart';

export 'package:http/http.dart'
    hide get, post, put, patch, delete, head, read, readBytes;

class DandanplayLoginRequired extends StateError {
  DandanplayLoginRequired([super.message = '请先登录弹弹play账号后再使用弹弹play服务']);
}

/// 摩多：底座的弹弹play 客户端没有可用的服务器时抛出，请求不会发出。
///
/// 继承 [DandanplayLoginRequired]，让已有的「无法访问弹弹play」分支
/// 按正常的空状态处理，而不是当作网络错误。
class DandanplayServiceDisabled extends DandanplayLoginRequired {
  DandanplayServiceDisabled() : super('未配置弹幕服务');
}

/// One request boundary for all Dandanplay consumers, including the Web relay.
/// Other providers keep their own authentication and never receive our token.
class DandanplayHttpClient extends transport.BaseClient {
  DandanplayHttpClient({
    transport.Client? inner,
    Map<String, String> Function()? authorization,
  })  : _inner = inner ?? transport.Client(),
        _authorization =
            authorization ?? (() => DandanplayService.authorizationHeaders);

  final transport.Client _inner;
  final Map<String, String> Function() _authorization;

  static Uri targetUri(Uri uri) {
    for (var depth = 0; depth < 4; depth++) {
      if (!uri.path.endsWith('/api/web_proxy') &&
          !uri.path.endsWith('/api/image_proxy')) {
        break;
      }
      var targetUrl = uri.queryParameters['url'] ?? '';
      if (uri.path.endsWith('/api/image_proxy')) {
        try {
          targetUrl = utf8.decode(base64Url.decode(targetUrl));
        } on FormatException {
          // The image relay also accepts a plain URL.
        }
      }
      final target = Uri.tryParse(targetUrl);
      if (target == null || !target.hasScheme) break;
      uri = target;
    }
    return uri;
  }

  @override
  Future<transport.StreamedResponse> send(transport.BaseRequest request) async {
    final target = targetUri(request.url);
    if (!ModuoServices.allowsRequestTo(target) ||
        !ModuoServices.allowsRequestTo(request.url)) {
      throw DandanplayServiceDisabled();
    }
    // 弹弹play 账号的令牌不交给别的服务（这个客户端也给 Bangumi、图片等其他服务用）。
    final token = _authorization()['Authorization'];
    if (token != null) {
      removeHeaderIfValueMatches(request.headers, 'authorization', token);
    }
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}

Future<transport.Response> _request(String method, Uri url,
    {Map<String, String>? headers, Object? body, Encoding? encoding}) async {
  final client = DandanplayHttpClient();
  try {
    final request = transport.Request(method, url);
    if (headers != null) request.headers.addAll(headers);
    if (encoding != null) request.encoding = encoding;
    if (body is String) {
      request.body = body;
    } else if (body is List<int>) {
      request.bodyBytes = body;
    } else if (body is Map) {
      request.bodyFields = body.cast<String, String>();
    } else if (body != null) {
      throw ArgumentError.value(body, 'body', 'Unsupported request body');
    }
    return await transport.Response.fromStream(await client.send(request));
  } finally {
    client.close();
  }
}

Future<transport.Response> get(Uri url, {Map<String, String>? headers}) =>
    _request('GET', url, headers: headers);
Future<transport.Response> head(Uri url, {Map<String, String>? headers}) =>
    _request('HEAD', url, headers: headers);
Future<transport.Response> post(Uri url,
        {Map<String, String>? headers, Object? body, Encoding? encoding}) =>
    _request('POST', url, headers: headers, body: body, encoding: encoding);
Future<transport.Response> put(Uri url,
        {Map<String, String>? headers, Object? body, Encoding? encoding}) =>
    _request('PUT', url, headers: headers, body: body, encoding: encoding);
Future<transport.Response> patch(Uri url,
        {Map<String, String>? headers, Object? body, Encoding? encoding}) =>
    _request('PATCH', url, headers: headers, body: body, encoding: encoding);
Future<transport.Response> delete(Uri url,
        {Map<String, String>? headers, Object? body, Encoding? encoding}) =>
    _request('DELETE', url, headers: headers, body: body, encoding: encoding);
