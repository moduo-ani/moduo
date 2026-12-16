import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/net/mo_test_net_guard.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_egress.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/net/mo_socks.dart';

/// 测试连接的结果分几类。
enum MoProbeOutcome {
  /// 连上了。
  ok,

  /// 连上了，但对方回了错误（地址可能不对）。
  httpError,

  /// 连不上（找不到主机、被拒、超时、TLS 没建起来）。
  unreachable,

  /// 代理出了问题（拒绝、用户名密码不对）。
  proxy,

  /// 连不上代理本身（代理软件多半没开）。
  proxyDown,
}

/// 测哪个服务。
enum MoProbeTarget { feed, bangumiApi, bangumiImage, moduo, mikan, dmhy, acgrip }

class MoProbeResult {
  const MoProbeResult({
    required this.outcome,
    required this.host,
    this.elapsed,
    this.status,
    this.reason,
    this.via,
    this.tried = 1,
  });

  /// 摩多服务：试了几个地址。
  final int tried;

  final MoProbeOutcome outcome;

  /// 测的主机名（不带路径和查询，订阅源的密钥不会出现在这里）。
  final String host;
  final Duration? elapsed;
  final int? status;

  /// 连不上时的原因（「等了 20 秒没有回应」「找不到这个主机」……）。
  final String? reason;

  /// 走的代理（`127.0.0.1:7890`）；直连时 null。
  final String? via;
}

/// 测试连接：**只在用户点「测试」时调用**，结果不存。走摩多的联网出口。
///
/// - 订阅源只连它的主机（`HEAD /`），不取内容、不带路径和密钥，所以不受刷新间隔限制。
///   收到任何 HTTP 回复都算连上，5xx 算「对方回了错误」。
/// - Bangumi 接口：经出口取一个条目（只带条目号），回 JSON（200 或 Bangumi 自己的 404）
///   算连上，回别的算「地址可能不对」。
/// - Bangumi 图片：`HEAD` 图片地址的根，收到回复就算连上，5xx 算错误。
class MoNetProbe {
  MoNetProbe({MoNet? net, this.timeout = const Duration(seconds: 20), Stopwatch Function()? stopwatch})
      : _net = net,
        _stopwatch = stopwatch ?? Stopwatch.new;

  final MoNet? _net;
  final Duration timeout;
  final Stopwatch Function() _stopwatch;

  MoNet get net => _net ?? MoNet.instance;

  /// 订阅源：[origin] 只要协议、主机和端口（`MoFeeds.originOf` 给的）。
  Future<MoProbeResult> feed(Uri origin) =>
      _probe(Uri(scheme: origin.scheme, host: origin.host, port: origin.hasPort ? origin.port : null, path: '/'),
          method: 'HEAD');

  Future<MoProbeResult> bangumiApi() {
    final ep = net.bangumiEndpoint;
    // 摩多服务：取 /v1/meta（只读元信息，不带任何内容）。
    final req = MoBangumiEgress.build(ep.moduo ? const MoBgmMetaCall() : const MoBgmSubjectCall(1),
        userAgent: moBangumiUserAgent('probe'), endpoint: ep);
    return _probe(req.url, method: 'GET', headers: req.headers, expectJson: true);
  }

  Future<MoProbeResult> bangumiImage() {
    final ep = net.bangumiEndpoint;
    final base = ep.image ?? Uri.parse('https://${MoBangumiEgress.imageHosts.first}');
    return _probe(Uri(scheme: ep.moduo ? base.scheme : 'https', host: base.host, port: base.hasPort ? base.port : null, path: base.path.isEmpty ? '/' : base.path),
        method: 'HEAD');
  }

  /// 摩多服务：按地址的先后取 `/v1/meta`，第一个连上的就是结果；
  /// 回了错误也算连上（写「返回错误」）；都连不上时 [MoProbeResult.tried] 是试过的地址数。
  Future<MoProbeResult> moduo() async {
    final ep = net.bangumiEndpoint;
    if (!ep.moduo) return const MoProbeResult(outcome: MoProbeOutcome.unreachable, host: '', tried: 0);
    MoProbeResult? last;
    var tried = 0;
    for (final base in ep.apiBases) {
      tried++;
      final req = MoBangumiEgress.build(const MoBgmMetaCall(), userAgent: moBangumiUserAgent('probe'), endpoint: ep.withApi(base));
      final r = await _probe(req.url, method: 'GET', headers: req.headers, expectJson: true);
      if (r.outcome == MoProbeOutcome.ok || r.outcome == MoProbeOutcome.httpError) return r;
      last = r;
      // 代理本身的问题换地址也没用。
      if (r.outcome == MoProbeOutcome.proxy || r.outcome == MoProbeOutcome.proxyDown) return r;
    }
    return MoProbeResult(outcome: MoProbeOutcome.unreachable, host: last?.host ?? '', reason: last?.reason, via: last?.via, tried: tried);
  }

  /// 蜜柑计划：`HEAD https://<地址>/`，收到回复就算连上，5xx 算错误（和订阅源一样）。
  Future<MoProbeResult> mikan(String host) => site(host);

  /// 版本来源（蜜柑计划、动漫花园、ACG.RIP）：测设置里现在的地址。测试时不连真站（[MoTestNetGuard]）。
  Future<MoProbeResult> site(String host) async {
    if (MoTestNetGuard.blocks(host)) {
      return MoProbeResult(outcome: MoProbeOutcome.unreachable, host: host, reason: '测试环境不连真站');
    }
    return _probe(Uri(scheme: 'https', host: host, path: '/'), method: 'HEAD');
  }

  Future<MoProbeResult> _probe(Uri url,
      {required String method, Map<String, String>? headers, bool expectJson = false}) async {
    final route = net.routeFor(url);
    final via = route == null ? null : '${route.host}:${route.port}';
    final client = net.client();
    final sw = _stopwatch()..start();
    try {
      final req = http.Request(method, url)
        ..followRedirects = false
        ..headers.addAll(headers ?? const {});
      final res = await client.send(req).timeout(timeout);
      final body = method == 'HEAD' ? '' : await res.stream.bytesToString().timeout(timeout);
      if (method == 'HEAD') unawaited(res.stream.drain<void>().catchError((_) {}));
      sw.stop();
      if (res.statusCode == 407) {
        return MoProbeResult(outcome: MoProbeOutcome.proxy, host: url.host, reason: '代理要用户名和密码，或者填的不对', via: via);
      }
      final ok = expectJson
          ? (res.statusCode == 200 || res.statusCode == 404) &&
              (res.headers['content-type'] ?? '').contains('json') &&
              body.trimLeft().startsWith('{')
          : res.statusCode < 500;
      return MoProbeResult(
        outcome: ok ? MoProbeOutcome.ok : MoProbeOutcome.httpError,
        host: url.host,
        elapsed: sw.elapsed,
        status: res.statusCode,
        via: via,
      );
    } catch (e) {
      sw.stop();
      // 走代理时出了套接字错误：只可能是连代理那一步（对方不通会以 SOCKS 的回复或 CONNECT
      // 失败回来，不是套接字错误），所以是代理自己没开。异常里的端口是本机这头的，不能拿来比。
      final proxyDown = route != null && e is SocketException;
      return MoProbeResult(
        outcome: proxyDown
            ? MoProbeOutcome.proxyDown
            : _isProxyError(e)
                ? MoProbeOutcome.proxy
                : MoProbeOutcome.unreachable,
        host: url.host,
        reason: moConnectivityReason(e, timeout: timeout),
        via: via,
      );
    } finally {
      client.close();
    }
  }

  static bool _isProxyError(Object e) => (e is MoSocksException && !e.targetUnreachable) || _says407(e);
}

String _message(Object e) => e is HttpException
    ? e.message
    : e is http.ClientException
        ? e.message
        : '';

bool _says407(Object e) {
  final m = _message(e);
  return m.contains('407');
}

/// 连不上的原因，给人看的一句（不带地址）。
String moConnectivityReason(Object e, {Duration timeout = const Duration(seconds: 20)}) {
  if (e is TimeoutException) return '${timeout.inSeconds} 秒无响应';
  if (e is MoSocksException) {
    // 代理连不上目标：不另写原因，结果里已经有「（经代理 地址）」。
    if (e.targetUnreachable) return _generic;
    return _proxyRejected;
  }
  if (_says407(e)) return _proxyRejected;
  // HTTP 代理拒绝建隧道（CONNECT 回了 502 之类）：代理那边连不上目标。
  if (_message(e).contains('Proxy failed to establish tunnel')) return _generic;
  if (e is HandshakeException || e is TlsException) return '安全连接没建立起来';
  if (e is SocketException) {
    final msg = '${e.message} ${e.osError?.message ?? ''}'.toLowerCase();
    final code = e.osError?.errorCode;
    if (msg.contains('host lookup') || msg.contains('no such host') || code == 11001 || code == 11004) {
      return '找不到主机';
    }
    if (code == 10061 || code == 111 || msg.contains('refused')) return '连接被拒绝';
    if (code == 10060 || code == 110 || msg.contains('timed out')) return '无响应';
    return _generic;
  }
  return _generic;
}

/// 笼统的原因（界面上不写出来，见 `MoNetText.genericReason`）。
const _generic = '网络出了问题';
const _proxyRejected = '代理拒绝连接或认证失败';
