import 'package:nipaplay/moduo/download/mo_qbit_diagnosis.dart';

/// 别人连不连得进来：把下载器自己的状态（`connection_status`）和它的日志（`log/main`）合成一个结论。
/// **只读**，不从外面试连，也不改路由器。纯 Dart。

/// 日志里的一条（`log/main`）。
class MoQbitLogEntry {
  const MoQbitLogEntry({required this.id, required this.time, required this.message});
  final int id;

  /// 写这一条的时间；没给时 null。
  final DateTime? time;
  final String message;

  /// 时间是从 1970 起的秒（接口文档写的是毫秒，5.3.0 实际给的是秒；两种都认）。
  static MoQbitLogEntry fromJson(Map<String, Object?> j) {
    final t = j['timestamp'];
    DateTime? at;
    if (t is num && t > 0) {
      at = DateTime.fromMillisecondsSinceEpoch(t < 100000000000 ? (t * 1000).round() : t.round());
    }
    return MoQbitLogEntry(id: (j['id'] as num?)?.toInt() ?? -1, time: at, message: (j['message'] as String?) ?? '');
  }
}

/// 路由器对「打开端口」的答复。
enum MoPortMapping {
  /// 日志里还没有结果。
  pending,

  /// 打开了。
  mapped,

  /// 找不到能打开端口的路由器（没开 UPnP 时就是这样）。
  silent,

  /// 找到了路由器，它回了错误。
  refused,
}

/// 从日志里攒出来的端口情况。[add] 按顺序喂，同一条喂两遍也没关系（按 id 去重）。
class MoPortLog {
  int _lastId = -1;

  /// 下一次从哪一条以后取。
  int get lastId => _lastId;

  bool _listenOk = false;
  bool _listenFailed = false;
  DateTime? _listeningSince;
  bool _mapped = false;
  int? _externalPort;
  bool _refused = false;
  String? _refusedMessage;
  bool _silent = false;

  /// 监听失败，而且没有一个地址监听成功（电脑上有几块网卡时，个别地址失败不算）。
  bool get listenFailed => _listenFailed && !_listenOk;

  /// 从什么时候起在监听（这次启动，或者上次换端口）。
  DateTime? get listeningSince => _listeningSince;

  /// 路由器给的外部端口。
  int? get externalPort => _externalPort;

  /// 路由器拒绝时的原话（英文，只放在悬停提示里）。
  String? get refusedMessage => _refusedMessage;

  MoPortMapping get mapping => _mapped
      ? MoPortMapping.mapped
      : _refused
          ? MoPortMapping.refused
          : _silent
              ? MoPortMapping.silent
              : MoPortMapping.pending;

  // 监听的几条有中文译文，端口映射的两条没译，两种语言都认（摩多带的下载器日志固定成英文，见
  // `moQbitNoxDefaults`；已经在运行的那一份可能还是中文）。
  static final _trying = RegExp(r'^(Trying to listen on the following list of IP|尝试[侦监]听下列 IP)');
  static final _ok = RegExp(r'^(Successfully listening on IP|成功[监侦]听 IP)');
  static final _fail = RegExp(r'^(Failed to listen on IP|[监侦]听 IP 失败)');
  static final _mapOk = RegExp(r'^Port forwarding succeeded\b');
  static final _mapFail = RegExp(r'^Port forwarding failed\b');
  static final _support = RegExp(r'^UPnP/NAT-PMP (support|支持)');
  static final _extPort = RegExp(r'External port: "?(\d+)');
  static final _message = RegExp(r'Message: "(.*)"$', dotAll: true);

  /// 找到了路由器、路由器不肯：NAT-PMP / PCP 和 UPnP 的错误码。别的（找不到路由器、网络不通）算没有回应。
  static const _refusals = [
    'not authorized',
    'unsupported version',
    'unsupported opcode',
    'unsupported option',
    'unsupported protocol',
    'malformed request',
    'malformed option',
    'network failure',
    'no resources',
    'user exceeded quota',
    'cannot provide external',
    'address mismatch',
    'excessive remote peers',
    'invalid arguments',
    'action failed',
    'the specified value does not exist in the array',
    'cannot be wild-carded',
    'conflicts with a mapping',
    'port values must be the same',
    'only supports permanent lease',
    'must be a wildcard',
    'unknown upnp error',
  ];

  /// 一条日志。返回有没有改变结论。
  bool add(MoQbitLogEntry e) {
    if (e.id >= 0) {
      if (e.id <= _lastId) return false;
      _lastId = e.id;
    }
    final m = e.message;
    if (_trying.hasMatch(m)) {
      // 重新监听（启动、换端口、换网卡）：以前的结果都不算了。
      _listenOk = false;
      _listenFailed = false;
      _listeningSince = null;
      _resetMapping();
      return true;
    }
    if (_ok.hasMatch(m)) {
      _listenOk = true;
      _listeningSince ??= e.time;
      return true;
    }
    if (_fail.hasMatch(m)) {
      _listenFailed = true;
      return true;
    }
    if (_support.hasMatch(m)) {
      _resetMapping();
      return true;
    }
    if (_mapOk.hasMatch(m)) {
      _mapped = true;
      _externalPort = int.tryParse(_extPort.firstMatch(m)?.group(1) ?? '') ?? _externalPort;
      return true;
    }
    if (_mapFail.hasMatch(m)) {
      final low = m.toLowerCase();
      if (_refusals.any(low.contains)) {
        _refused = true;
        final raw = _message.firstMatch(m)?.group(1) ?? m;
        // 「could not map port using UPnP[地址]: 原因」：只留原因。
        final cut = raw.indexOf(']: ');
        _refusedMessage = cut < 0 ? raw : raw.substring(cut + 3);
      } else {
        _silent = true;
      }
      return true;
    }
    return false;
  }

  bool addAll(Iterable<MoQbitLogEntry> list) {
    var changed = false;
    for (final e in list) {
      if (add(e)) changed = true;
    }
    return changed;
  }

  void _resetMapping() {
    _mapped = false;
    _externalPort = null;
    _refused = false;
    _refusedMessage = null;
    _silent = false;
  }

  /// 换了一个下载器进程：日志的编号从头来过。
  void reset() {
    _lastId = -1;
    _listenOk = false;
    _listenFailed = false;
    _listeningSince = null;
    _resetMapping();
  }
}

/// 连入状态（设置 → 连接的那一行、连接诊断的「入站连接」）。
enum MoInboundState {
  /// 下载器没有在运行。
  notRunning,

  /// 刚连上，还没有状态。
  unknown,

  /// 有人连进来过。
  reachable,

  /// 还没有人连进来，没到 [moFirewalledGrace]。
  waiting,

  /// 外网连不进来（满 [moFirewalledGrace]）。
  blocked,

  /// 端口没打开（监听失败）。
  portClosed,

  /// 没有连上网络。
  offline,
}

/// 「外网连不进来」的原因，从上往下取第一个对得上的。
enum MoInboundReason { proxy, mappingOff, routerSilent, routerRefused, mappedButBlocked }

/// 每种状态用什么颜色的圆点。「外网连不进来」很常见，也能下载和做种，不算问题，所以是灰点。
const moInboundDots = <MoInboundState, MoDiagDot>{
  MoInboundState.notRunning: MoDiagDot.neutral,
  MoInboundState.unknown: MoDiagDot.neutral,
  MoInboundState.reachable: MoDiagDot.ok,
  MoInboundState.waiting: MoDiagDot.neutral,
  MoInboundState.blocked: MoDiagDot.neutral,
  MoInboundState.portClosed: MoDiagDot.warning,
  MoInboundState.offline: MoDiagDot.warning,
};

class MoInbound {
  const MoInbound(this.state, {this.reason, this.waited = Duration.zero, this.routerMessage});
  final MoInboundState state;

  /// 只有 [MoInboundState.blocked] 有。
  final MoInboundReason? reason;

  /// 等了多久（[MoInboundState.waiting]）。
  final Duration waited;

  /// 路由器拒绝时的原话（悬停提示用）。
  final String? routerMessage;

  MoDiagDot get dot => moInboundDots[state]!;
}

/// 合成结论。[log] 没读到时 null。[firewalledSince]：摩多自己看到它一直没有入站连接是从什么时候起的；
/// 日志里有监听开始的时间时取更早的那个（摩多比下载器晚打开时，不用从头再等 10 分钟）。
MoInbound moInboundOf({
  required bool running,
  required MoReachability reachability,
  MoPortLog? log,
  bool? portForwarding,
  bool? btViaProxy,
  DateTime? firewalledSince,
  required DateTime now,
}) {
  if (!running) return const MoInbound(MoInboundState.notRunning);
  switch (reachability) {
    case MoReachability.connected:
      return const MoInbound(MoInboundState.reachable);
    case MoReachability.unknown:
      return const MoInbound(MoInboundState.unknown);
    case MoReachability.disconnected:
      return MoInbound((log?.listenFailed ?? false) ? MoInboundState.portClosed : MoInboundState.offline);
    case MoReachability.firewalled:
      if (log?.listenFailed ?? false) return const MoInbound(MoInboundState.portClosed);
      final waited = moFirewalledFor(log: log, firewalledSince: firewalledSince, now: now);
      if (waited < moFirewalledGrace) return MoInbound(MoInboundState.waiting, waited: waited);
      final mapping = log?.mapping ?? MoPortMapping.pending;
      final reason = btViaProxy == true
          ? MoInboundReason.proxy
          : portForwarding == false
              ? MoInboundReason.mappingOff
              : switch (mapping) {
                  MoPortMapping.mapped => MoInboundReason.mappedButBlocked,
                  MoPortMapping.refused => MoInboundReason.routerRefused,
                  MoPortMapping.silent || MoPortMapping.pending => MoInboundReason.routerSilent,
                };
      return MoInbound(MoInboundState.blocked,
          reason: reason,
          waited: waited,
          routerMessage: reason == MoInboundReason.routerRefused ? log?.refusedMessage : null);
  }
}

/// 一直没有人连进来有多久了。
Duration moFirewalledFor({MoPortLog? log, DateTime? firewalledSince, required DateTime now}) {
  final a = firewalledSince, b = log?.listeningSince;
  final since = a == null ? b : (b == null || a.isBefore(b) ? a : b);
  if (since == null || since.isAfter(now)) return Duration.zero;
  return now.difference(since);
}
