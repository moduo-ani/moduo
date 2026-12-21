import 'package:nipaplay/moduo/download/mo_qbit_inbound.dart';

/// 设置 → 连接、连接诊断共用的文案。
abstract final class MoConnText {
  static const title = '连接';
  static const diagnosis = '连接诊断';
  static const gPort = '端口';
  static const listenPort = '监听端口';
  static const listenPortDesc = '别人通过这个端口连到你';
  static const random = '随机';
  static const upnp = '自动在路由器上打开端口';
  static const upnpDesc = 'UPnP 和 NAT-PMP，路由器支持时生效';
  static const inbound = '连入状态';
  static const inboundNote = '连不进来也能下载和做种，只是能连上的人少一些';

  /// 连入状态右边那几个字。
  static String inboundTitle(MoInbound i) => switch (i.state) {
        MoInboundState.notRunning => '下载器没有在运行',
        MoInboundState.unknown => '还没有结果',
        MoInboundState.reachable => '能连入',
        MoInboundState.waiting => '还没有人连入',
        MoInboundState.blocked => '外网连不进来',
        MoInboundState.portClosed => '端口没打开',
        MoInboundState.offline => '没有连上网络',
      };

  /// 标题下面那一行：说明，或者连不进来的原因。
  static String inboundDetail(MoInbound i) => switch (i.state) {
        MoInboundState.notRunning => '启动后才能看到',
        MoInboundState.unknown => '下载器刚启动',
        MoInboundState.reachable => '别人能主动连到你',
        MoInboundState.waiting => i.waited.inMinutes < 1 ? '刚启动时属正常' : '已等 ${i.waited.inMinutes} 分钟，刚启动时属正常',
        MoInboundState.blocked => inboundReason(i.reason),
        MoInboundState.portClosed => '可能被别的程序占用，点上面的「随机」换一个',
        MoInboundState.offline => '连上以后才能下载和做种',
      };

  static String inboundReason(MoInboundReason? r) => switch (r) {
        MoInboundReason.proxy => '下载器的连接走了代理',
        MoInboundReason.mappingOff => '上面的「自动在路由器上打开端口」关着',
        MoInboundReason.routerRefused => '路由器没有同意打开端口',
        MoInboundReason.mappedButBlocked => '路由器已打开端口，可能没有公网地址，或光猫那边还有一层路由',
        MoInboundReason.routerSilent || null => '路由器没有回应，可能没开 UPnP',
      };

  /// 连接诊断里「端口映射」那一项。
  static String mappingResult(MoPortMapping? m) => switch (m) {
        MoPortMapping.mapped => '已生效',
        MoPortMapping.silent => '路由器没有回应',
        MoPortMapping.refused => '路由器拒绝了',
        MoPortMapping.pending || null => '已开启',
      };
  static const mappingOff = '已关闭';
  static const gConn = '连接数';
  static const maxConn = '连接数上限';
  static const total = '全部任务合计';
  static const maxConnPer = '每个任务的连接数上限';
  static const maxUp = '同时上传的人数上限';
  static const maxUpPer = '每个任务同时上传的人数上限';
  static const unitConn = '个';
  static const unitPeople = '人';
  static const connNote = '留空为不限';
  static const gFind = '找到其他下载者';
  static const dht = 'DHT';
  static const dhtDesc = '没有 Tracker 也能找到人，私有种子不使用';
  static const pex = '用户交换（PeX）';
  static const pexDesc = '向已经连上的人打听更多人，私有种子不使用';
  static const lsd = '本地发现';
  static const lsdDesc = '在局域网里找同一个种子的人';
  static const gProto = '协议和隐私';
  static const protocol = '连接协议';
  static const protocolDesc = '其中一种被运营商限速时，可以只用另一种';
  static const protocolOptions = ['TCP 和 μTP', '只用 TCP', '只用 μTP'];
  static const encryption = '加密';
  static const encryptionDesc = '只连加密的会少连上一些人';
  static const encryptionOptions = ['优先加密', '只连加密的', '不加密'];
  static const anonymous = '匿名模式';
  static const anonymousDesc = '不报出客户端的名称和版本，有的 Tracker 会因此拒绝';
  static const gIface = '网卡';
  static const iface = '使用的网卡';
  static const ifaceDesc = '只走选中的网卡，比如只走 VPN';
  static const ifaceAll = '所有网卡';
  static const ifaceNotRunning = '下载器启动后才能选';
  static const ifaceGone = '这块网卡现在不在，下载和做种都连不上';
  static const address = '地址';
  static const addressAll = '所有地址';
  static const gProxy = '代理';
  static const proxyNone = '不用代理';
  static const proxyNoneDesc = '直接连接';
  static const proxyModuo = '和摩多用同一个';
  static String proxyModuoIs(String hp) => '设置 → 在线服务里的代理：$hp';
  static const proxyModuoNone = '摩多现在没有用代理';
  static const proxyModuoPac = '读不了系统的自动配置脚本，现在没有走代理';
  static const proxyCustom = '单独填写';
  static const proxyCustomDesc = 'HTTP、SOCKS5 或 SOCKS4';
  static const kind = '类型';
  static const host = '主机';
  static const port = '端口';
  static const user = '用户名（可选）';
  static const password = '密码（可选）';
  static const passwordKept = '已保存，不改就留空';
  static const incomplete = '还没填完，现在没有走代理';
  static const httpUdp = 'HTTP 代理带不了 UDP 的 Tracker，能用 SOCKS5 时选 SOCKS5';
  static const peers = '和其他下载者的连接也走代理';
  static const peersDesc = '关着时只有 Tracker 走代理。打开后通常更慢，别人也连不上你';
  static const proxyNote = '摩多不提供代理。走代理后，Tracker 记下的是代理的地址，别人可能连不上你';
}
