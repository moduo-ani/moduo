import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/net/mo_net_probe.dart';

/// 底座「连接状态检测」里 Bangumi 那一半（收尾 · 启动联网检查）。
///
/// - 「联网识别」「找番」两个开关都关着：不发请求，返回 null（界面写「未检测」）。摩多默认就是这样，
///   所以全新安装启动时这里一个请求都不发。
/// - 至少一个开着：测**现在的番剧资料来源**（Bangumi 官方 / 自定义地址取条目 1，摩多服务按地址先后取
///   `/v1/meta`），走 `MoNet` 和集中出口（`MoNetProbe`），不写死 `api.bgm.tv`、不绕过白名单。
///   连上了返回 true，连不上或对方回错误返回 false。
Future<bool?> moCheckSourceConnectivity({
  bool Function()? recognitionEnabled,
  bool Function()? discoverEnabled,
  MoNet? net,
  MoNetProbe? probe,
}) async {
  final recognition = recognitionEnabled ?? await _recognitionOn();
  final discover = discoverEnabled ?? await _discoverOn();
  if (!recognition() && !discover()) return null;
  final n = net ?? MoNet.instance;
  final p = probe ?? MoNetProbe(net: n);
  final r = n.bangumiEndpoint.moduo ? await p.moduo() : await p.bangumiApi();
  return r.outcome == MoProbeOutcome.ok;
}

Future<bool Function()> _recognitionOn() async {
  final s = MoRecognitionSettings.instance;
  if (!s.loaded) await s.load();
  return () => s.enabled;
}

Future<bool Function()> _discoverOn() async {
  final s = MoDiscoverSettings.instance;
  if (!s.loaded) await s.load();
  return () => s.enabled;
}
