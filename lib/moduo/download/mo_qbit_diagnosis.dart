import 'package:nipaplay/moduo/download/mo_conn_text.dart';
import 'package:nipaplay/moduo/download/mo_qbit_inbound.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';

/// 下载页的连接诊断。
/// **只读**：只看 qBittorrent 给的状态和设置，摩多不改系统、路由器或
/// qBittorrent 的任何设置。当前版本拿不到的项整项不出，不显示猜的。纯 Dart。

/// 别人连不连得上你（`server_state.connection_status`）。
enum MoReachability {
  /// 收到过入站连接。
  connected,

  /// 这次启动以来还没收到过入站连接。
  firewalled,

  /// 没在监听。
  disconnected,

  /// qBittorrent 没给。
  unknown,
}

MoReachability moReachabilityOf(String connection) => switch (connection) {
      'connected' => MoReachability.connected,
      'firewalled' => MoReachability.firewalled,
      'disconnected' => MoReachability.disconnected,
      _ => MoReachability.unknown,
    };

/// 从 `app/preferences` 里读出来的、和连通有关的几项。读不到的是 null。
class MoQbitNetPrefs {
  const MoQbitNetPrefs({this.portForwarding, this.proxyOn, this.btViaProxy, this.listenPort, this.ipv4Only, this.dhtEnabled});

  /// UPnP / NAT-PMP（共用一个开关）。
  final bool? portForwarding;

  /// qBittorrent 设了代理。
  final bool? proxyOn;

  /// 设了代理，而且对等连接也走代理（4.6 起 `proxy_bittorrent`，更早的是 `proxy_peer_connections`）。
  final bool? btViaProxy;
  final int? listenPort;

  /// 监听地址填成了 `0.0.0.0`：只监听 IPv4。
  final bool? ipv4Only;
  final bool? dhtEnabled;

  static MoQbitNetPrefs parse(Map<String, Object?> p) {
    bool? b(String k) => p[k] is bool ? p[k] as bool : null;
    // proxy_type：4.6 起是字符串（None / HTTP / SOCKS5 / SOCKS4），更早的是数字（-1 或 0 表示不用）。
    final type = p['proxy_type'];
    bool? proxyOn;
    if (type is String) {
      proxyOn = !(type.isEmpty || type.toLowerCase() == 'none');
    } else if (type is num) {
      proxyOn = type > 0;
    }
    bool? btViaProxy;
    if (proxyOn == false) {
      btViaProxy = false;
    } else if (proxyOn == true) {
      btViaProxy = b('proxy_bittorrent') ?? b('proxy_peer_connections');
    }
    final addr = p['current_interface_address'];
    return MoQbitNetPrefs(
      portForwarding: b('upnp'),
      proxyOn: proxyOn,
      btViaProxy: btViaProxy,
      listenPort: p['listen_port'] is num ? (p['listen_port'] as num).toInt() : null,
      ipv4Only: addr is String ? addr.trim() == '0.0.0.0' : null,
      dhtEnabled: b('dht'),
    );
  }
}

/// 一项的圆点：绿（正常）、黄（有问题）、灰（不算问题，比如关着、没有 IPv6）。
enum MoDiagDot { ok, warning, neutral }

/// 「检查了这几项」里的一项：圆点、名字、结果，有问题时下面写「可以这样办」。
class MoDiagItem {
  const MoDiagItem({required this.id, required this.dot, required this.name, required this.result, this.advice = const []});

  /// reach / dht / ipv6 / upnp / proxy（测试和界面的 key 用）。
  final String id;
  final MoDiagDot dot;
  final String name;
  final String result;

  /// 一条一句，最多四条；软件解决不了的放最后一条。
  final List<String> advice;
}

/// 整体诊断的结果。
class MoNetDiagnosis {
  const MoNetDiagnosis({
    required this.reachability,
    this.dhtNodes,
    this.ipv6,
    this.prefs,
    this.items = const [],
    this.headline,
  });

  final MoReachability reachability;
  final int? dhtNodes;

  /// 5.1 起才知道（有没有外部 IPv6 地址）；更早的版本是 null。
  final bool? ipv6;

  /// 读设置失败、还没读时是 null。
  final MoQbitNetPrefs? prefs;
  final List<MoDiagItem> items;

  /// 有需要用户知道的问题时的一句话结论（同时有几个只写最要紧的一个）；没问题时 null。
  /// 图标键上的黄点也看它。
  final String? headline;

  bool get hasProblem => headline != null;

  /// 图标键 tooltip 用的短结论（「连接诊断：无法被连入」）。
  String? get shortHeadline => switch (headline) {
        MoDiagText.headlinePortClosed => '端口没打开',
        MoDiagText.headlineOffline => '没有连上网络',
        MoDiagText.headlineProxy => 'BT 连接走代理',
        MoDiagText.headlineDht => 'DHT 未工作',
        MoDiagText.headlineBlocked => '外网连不进来',
        _ => null,
      };
}

/// 一直没收到入站连接多久才算问题（刚启动时都是 firewalled）。
const moFirewalledGrace = Duration(minutes: 10);

/// 任务连着多久没有速度才说原因（「一直」定为 10 分钟）。
const moStallGrace = Duration(minutes: 10);

class MoDiagText {
  MoDiagText._();

  static const headlinePortClosed = '端口没打开，可能被别的程序占用';
  static const headlineOffline = '没有连上网络，连上以后才能下载和做种';
  static const headlineProxy = 'BT 连接走代理，无法被连入';
  static const headlineDht = 'DHT 未工作，磁力链接可能找不到用户';
  static const headlineBlocked = MoConnText.inboundNote;
  static const allGood = '连接正常';

  static List<String> adviceInbound(int? port) => [
        '在光猫和路由器的 IPv6 防火墙放行端口${port == null ? '' : ' $port'}',
        '开启 UPnP，或手动做端口映射',
        'BT 流量不走代理或 TUN',
        // 第一次启动时 Windows 防火墙框里点了取消，别人就连不上。
        firewall,
        '无公网地址且无 IPv6 时无法解决',
      ];
  static const firewall = '在 Windows 防火墙里允许 qBittorrent（摩多的下载器）';
  static const adviceDht = [
    '刚启动几分钟内为 0 属正常',
    'BT 流量不走代理或 TUN（DHT 用 UDP）',
    turnOnDht,
  ];
  // 指到摩多自己的设置，这几条后面带「连接设置」，打开设置 → 连接并滚到对应的组。
  static const turnOnDht = '在设置 → 连接里打开 DHT';
  static const proxyOff = '在设置 → 连接里关闭「和其他下载者的连接也走代理」';
  static const changePort = '在设置 → 连接里更换监听端口';
  static const adviceProxy = [proxyOff];
  static const adviceListen = [changePort];

  /// 建议 → 设置 → 连接里要滚到的组（`MoDlSettingsAnchor`）。
  static const settingsAnchors = {changePort: 'port', proxyOff: 'proxy', turnOnDht: 'discovery'};
  static const footer = '仅诊断，不修改任何设置';
}

/// 整体诊断。[log]：从下载器的日志里读出来的端口情况（没读时 null）。[firewalledSince]：从什么时候起一直是
/// firewalled（摩多自己记的，null 表示不是）。
MoNetDiagnosis moDiagnoseNetwork({
  required MoQbitServerState server,
  required MoQbitVersion? version,
  MoQbitNetPrefs? prefs,
  MoPortLog? log,
  DateTime? firewalledSince,
  DateTime? now,
}) {
  final reach = moReachabilityOf(server.connection);
  final t = now ?? DateTime.now();
  final port = prefs?.listenPort;
  final items = <MoDiagItem>[];
  // 和设置 → 连接的「连入状态」同一个结论、同样的说法、同样颜色的圆点。
  final inbound = moInboundOf(
    running: true,
    reachability: reach,
    log: log,
    portForwarding: prefs?.portForwarding,
    btViaProxy: prefs?.btViaProxy,
    firewalledSince: firewalledSince,
    now: t,
  );
  if (inbound.state != MoInboundState.unknown) {
    items.add(MoDiagItem(
      id: 'reach',
      dot: inbound.dot,
      name: '入站连接',
      result: MoConnText.inboundTitle(inbound),
      advice: switch (inbound.state) {
        MoInboundState.waiting || MoInboundState.blocked => MoDiagText.adviceInbound(port),
        MoInboundState.portClosed => MoDiagText.adviceListen,
        _ => const [],
      },
    ));
  }
  final dht = server.dhtNodes;
  final dhtDown = dht == 0 && prefs?.dhtEnabled != false;
  if (prefs?.dhtEnabled == false) {
    items.add(const MoDiagItem(id: 'dht', dot: MoDiagDot.neutral, name: 'DHT', result: '已关闭'));
  } else if (dht != null) {
    items.add(dht == 0
        ? const MoDiagItem(id: 'dht', dot: MoDiagDot.warning, name: 'DHT', result: '0 个节点', advice: MoDiagText.adviceDht)
        : MoDiagItem(id: 'dht', dot: MoDiagDot.ok, name: 'DHT', result: '$dht 个节点'));
  }
  bool? ipv6;
  final v6 = server.externalV6;
  if (v6 != null && (version?.appAtLeast(5, 1) ?? true)) {
    ipv6 = v6.trim().isNotEmpty;
    items.add(ipv6
        ? const MoDiagItem(id: 'ipv6', dot: MoDiagDot.ok, name: 'IPv6', result: '已启用')
        : const MoDiagItem(id: 'ipv6', dot: MoDiagDot.neutral, name: 'IPv6', result: '无 IPv6 地址'));
  }
  final upnp = prefs?.portForwarding;
  if (upnp != null) {
    final mapping = log?.mapping;
    items.add(upnp
        ? MoDiagItem(
            id: 'upnp',
            dot: mapping == MoPortMapping.mapped ? MoDiagDot.ok : MoDiagDot.neutral,
            name: '端口映射',
            result: MoConnText.mappingResult(mapping))
        : const MoDiagItem(id: 'upnp', dot: MoDiagDot.neutral, name: '端口映射', result: MoConnText.mappingOff));
  }
  final viaProxy = prefs?.btViaProxy;
  if (prefs?.proxyOn == false) {
    items.add(const MoDiagItem(id: 'proxy', dot: MoDiagDot.ok, name: '下载器的代理', result: '未使用'));
  } else if (viaProxy == false) {
    items.add(const MoDiagItem(id: 'proxy', dot: MoDiagDot.ok, name: '下载器的代理', result: '已使用，BT 连接不走代理'));
  } else if (viaProxy == true) {
    items.add(const MoDiagItem(
        id: 'proxy', dot: MoDiagDot.warning, name: '下载器的代理', result: 'BT 连接走代理，无法被连入', advice: MoDiagText.adviceProxy));
  }
  // 一句话结论：按要紧程度取第一个。「外网连不进来」算不算问题看它的圆点颜色（[moInboundDots]，现在不算）。
  final headline = inbound.state == MoInboundState.portClosed
      ? MoDiagText.headlinePortClosed
      : inbound.state == MoInboundState.offline
          ? MoDiagText.headlineOffline
          : viaProxy == true
              ? MoDiagText.headlineProxy
              : dhtDown
                  ? MoDiagText.headlineDht
                  : inbound.state == MoInboundState.blocked && inbound.dot == MoDiagDot.warning
                      ? MoDiagText.headlineBlocked
                      : null;
  return MoNetDiagnosis(reachability: reach, dhtNodes: dht, ipv6: ipv6, prefs: prefs, items: items, headline: headline);
}

/// 任务一直没有速度的原因（按顺序取第一个成立的）。
enum MoStallReason {
  /// 还在找种子信息（磁链）。
  metadata,

  /// DHT 没起来，Tracker 也全部失败。
  dhtAndTrackers,

  /// Tracker 全部失败。
  trackersFailed,

  /// Tracker 能连上，但不收录这个种子。
  trackerRejects,

  /// 这个种子现在没有人做种。
  noSeeds,

  /// 有人做种，但连不上他们。
  seedsUnreachable,
}

class MoStallDiagnosis {
  const MoStallDiagnosis(this.reason, this.detail);
  final MoStallReason reason;

  /// 第二行：怎么回事、能做什么。里面的「连接诊断」界面上做成可以点的。
  final String detail;

  String get title => switch (reason) {
        MoStallReason.metadata => '正在获取种子信息',
        MoStallReason.dhtAndTrackers => 'DHT 未工作，Tracker 全部失败',
        MoStallReason.trackersFailed => 'Tracker 全部失败',
        MoStallReason.trackerRejects => 'Tracker 未收录此种子',
        MoStallReason.noSeeds => '没有人做种',
        MoStallReason.seedsUnreachable => '有人做种，但连不上',
      };

  /// 「一直没有速度：原因」。
  String get headline => '长时间无速度：$title';
}

const _privateHint = '私有种子，只能用自带的 Tracker';

/// 任务是不是「没有速度」：在下载（不是暂停、排队、做种）、没下完、下载速度是 0。
bool moTorrentStalled(MoQbitTorrent t) {
  if (t.finished || t.status != MoQbitStatus.downloading) return false;
  return t.dlspeed == 0;
}

/// 看起来是不是私有种子（摩多记的标签、5.0 起的 private、DHT 那一行的「This torrent is private」）。
bool moLooksPrivate(MoQbitTorrent t, List<MoQbitTracker>? trackers) =>
    t.isPrivateTorrent ||
    t.privateFlag == true ||
    (trackers ?? const []).any((r) => r.special && r.message.toLowerCase().contains('private'));

/// 一个任务为什么一直没有速度。[stalledSince] 是摩多自己记的开始没有速度的时间；没到
/// [moStallGrace]、或者没有可说的原因时 null。[trackers] 是 `torrents/trackers` 的结果（没取到时 null）。
MoStallDiagnosis? moDiagnoseTorrent({
  required MoQbitTorrent torrent,
  List<MoQbitTracker>? trackers,
  required MoNetDiagnosis network,
  DateTime? stalledSince,
  DateTime? now,
}) {
  if (!moTorrentStalled(torrent) || stalledSince == null) return null;
  if ((now ?? DateTime.now()).difference(stalledSince) < moStallGrace) return null;
  final priv = moLooksPrivate(torrent, trackers);
  if (torrent.waitingMetadata) {
    return const MoStallDiagnosis(MoStallReason.metadata,
        '尚未连上任何用户');
  }
  final normal = [for (final r in trackers ?? const <MoQbitTracker>[]) if (!r.special && r.state != MoTrackerState.disabled) r];
  final anyWorking = normal.any((r) => r.state == MoTrackerState.working);
  // 全都回了错误才算「不收录」；没有一个正常的（有的连不上、有的回错误）算「全部失败」。
  final rejected = normal.isNotEmpty && normal.every((r) => r.state == MoTrackerState.trackerError);
  final allFailed = normal.isNotEmpty &&
      !rejected &&
      normal.every((r) => const {MoTrackerState.notWorking, MoTrackerState.unreachable, MoTrackerState.notContacted, MoTrackerState.trackerError}
          .contains(r.state));
  if (allFailed && network.dhtNodes == 0 && !priv) {
    return const MoStallDiagnosis(MoStallReason.dhtAndTrackers, '查看「连接诊断」');
  }
  if (allFailed) {
    return MoStallDiagnosis(MoStallReason.trackersFailed, priv ? _privateHint : '可以「补充 Tracker」');
  }
  if (rejected) {
    return MoStallDiagnosis(MoStallReason.trackerRejects,
        priv ? _privateHint : '可以「补充 Tracker」，或换一个资源');
  }
  if (anyWorking && torrent.numComplete == 0) {
    return const MoStallDiagnosis(MoStallReason.noSeeds, 'Tracker 报告做种 0 人');
  }
  if (torrent.numComplete > 0 && torrent.numSeeds == 0) {
    return MoStallDiagnosis(MoStallReason.seedsUnreachable,
        '全网做种 ${torrent.numComplete} 人。查看「连接诊断」');
  }
  return null;
}

/// Tracker 一行右边的结果和圆点。[stale]：任务已经一直没有速度了，这时
/// 「还没联系」算黄点「没联系上」。
({MoDiagDot dot, String text}) moTrackerResult(MoQbitTracker r, {bool stale = false}) => switch (r.state) {
      MoTrackerState.notContacted when stale => (dot: MoDiagDot.warning, text: '没联系上'),
      MoTrackerState.working => (dot: MoDiagDot.ok, text: '做种 ${r.seeds < 0 ? 0 : r.seeds} · 下载 ${r.leeches < 0 ? 0 : r.leeches}'),
      MoTrackerState.notWorking => (dot: MoDiagDot.warning, text: '不工作'),
      MoTrackerState.unreachable => (dot: MoDiagDot.warning, text: '不可达'),
      MoTrackerState.trackerError => (dot: MoDiagDot.warning, text: '返回错误'),
      MoTrackerState.updating => (dot: MoDiagDot.neutral, text: '正在更新'),
      MoTrackerState.disabled => (dot: MoDiagDot.neutral, text: '停用'),
      MoTrackerState.notContacted => (dot: MoDiagDot.neutral, text: '还没联系'),
    };

/// Tracker 只给人看主机名（地址里可能有密钥）。
String moTrackerHost(String url) {
  final u = Uri.tryParse(url);
  return u == null || u.host.isEmpty ? '' : u.host;
}

/// tooltip：主机和端口，不带路径和参数。没写端口的 http / https 按默认端口写。
String moTrackerHostPort(String url) {
  final u = Uri.tryParse(url);
  if (u == null || u.host.isEmpty) return '';
  return u.port > 0 ? '${u.host}:${u.port}' : u.host;
}

/// 正常的排前面；DHT / PeX / LSD 不列。
List<MoQbitTracker> moSortedTrackers(List<MoQbitTracker> rows) {
  int rank(MoQbitTracker r) => switch (r.state) {
        MoTrackerState.working => 0,
        MoTrackerState.updating => 1,
        MoTrackerState.notContacted => 2,
        MoTrackerState.trackerError => 3,
        MoTrackerState.notWorking => 4,
        MoTrackerState.unreachable => 5,
        MoTrackerState.disabled => 6,
      };
  final list = [for (final r in rows) if (!r.special) r];
  final indexed = list.asMap().entries.toList()
    ..sort((a, b) {
      final c = rank(a.value).compareTo(rank(b.value));
      return c != 0 ? c : a.key.compareTo(b.key);
    });
  return [for (final e in indexed) e.value];
}
