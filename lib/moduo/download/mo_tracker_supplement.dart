import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/download/mo_qbit_client.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 补充 Tracker。
///
/// - **默认关**，用户自己打开。打开后摩多加的任务在加完之后补；任何任务的详情栏里也能手动补。
/// - **只加不删**，不动种子原有的 Tracker；用 `torrents/addTrackers` 一个任务一个任务地加，
///   **不改 qBittorrent 全局的「自动添加 Tracker」设置**。
/// - **私有种子一律不补**：摩多取回的种子看取种子时记下的 `private` 标签；磁链要等元数据到了、
///   从 qBittorrent 读到确实不是私有（4.6 的 `torrents/properties.is_private`、5.0 起
///   `torrents/info.private`）才加，读不到就不加。
/// - 列表只在用户点「从地址更新」时联网取，走摩多的联网出口；没有定时更新。
/// - 不暂停、不删除、不重新校验任何任务（保证做种）。

/// 常用的公开列表（只给用户点选；**摩多没有验证过它们在大陆能不能连上**）。
class MoTrackerListPreset {
  const MoTrackerListPreset(this.name, this.url, this.note);
  final String name;
  final String url;
  final String note;

  static const all = [
    MoTrackerListPreset('ngosang · best', 'https://raw.githubusercontent.com/ngosang/trackerslist/master/trackers_best.txt',
        '每天测试更新，20 个左右'),
    MoTrackerListPreset('ngosang · best（IP 版）', 'https://raw.githubusercontent.com/ngosang/trackerslist/master/trackers_best_ip.txt',
        '同上，地址写成 IP，给域名解析有问题的网络'),
    MoTrackerListPreset('XIU2 · best', 'https://raw.githubusercontent.com/XIU2/TrackersListCollection/master/best.txt',
        '汇总多个来源，每天更新'),
  ];
}

/// 补充 Tracker 的设置（偏好文件里）。
class MoTrackerSettings {
  static const enabledKey = 'moduo_trackers_auto';
  static const listKey = 'moduo_trackers_list';
  static const sourceKey = 'moduo_trackers_source';
  static const updatedKey = 'moduo_trackers_updated';

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<bool> enabled() async => (await _prefs).getBool(enabledKey) ?? false;
  Future<void> setEnabled(bool v) async => (await _prefs).setBool(enabledKey, v);
  Future<String> listText() async => (await _prefs).getString(listKey) ?? '';
  Future<void> setListText(String v) async => (await _prefs).setString(listKey, v);
  Future<String> source() async => (await _prefs).getString(sourceKey) ?? '';
  Future<void> setSource(String v) async => (await _prefs).setString(sourceKey, v.trim());

  Future<List<String>> list() async => moParseTrackerList(await listText());

  /// 上次「从地址更新」成功的时间；没更新过是 null。
  Future<DateTime?> updatedAt() async {
    final ms = (await _prefs).getInt(updatedKey);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> setUpdatedAt(DateTime t) async => (await _prefs).setInt(updatedKey, t.millisecondsSinceEpoch);
}

/// 一行一个地址；空行、`#` 开头的注释跳过；只收 http / https / udp / wss；去重，顺序不变。
List<String> moParseTrackerList(String text) {
  final out = <String>[];
  final seen = <String>{};
  for (final raw in const LineSplitter().convert(text)) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final u = Uri.tryParse(line);
    if (u == null || u.host.isEmpty || !const {'http', 'https', 'udp', 'wss'}.contains(u.scheme)) continue;
    if (seen.add(line)) out.add(line);
  }
  return out;
}

/// 能不能给这个任务补。
enum MoTrackerEligibility {
  ok,

  /// 私有种子：不补。
  private,

  /// 读不到是不是私有的（磁链还没拿到元数据，或者这一版 qBittorrent 不给）：不补。
  unknown,
}

/// 判断能不能补（只读）。磁链元数据没到、字段读不到，都算 [MoTrackerEligibility.unknown]。
Future<MoTrackerEligibility> moTrackerEligibility(MoQbitClient client, MoQbitTorrent t) async {
  if (t.isPrivateTorrent) return MoTrackerEligibility.private;
  if (t.waitingMetadata) return MoTrackerEligibility.unknown;
  if (t.privateFieldPresent) {
    // 5.0 起：没有元数据时为 null。
    return switch (t.privateFlag) {
      true => MoTrackerEligibility.private,
      false => MoTrackerEligibility.ok,
      null => MoTrackerEligibility.unknown,
    };
  }
  // 4.6：查 torrents/properties.is_private。
  try {
    final p = await client.properties(t.hash);
    final v = p['is_private'];
    if (v is bool) return v ? MoTrackerEligibility.private : MoTrackerEligibility.ok;
    return MoTrackerEligibility.unknown;
  } catch (_) {
    return MoTrackerEligibility.unknown;
  }
}

/// 补的结果。
enum MoSupplementOutcome { added, nothingNew, private, unknown, emptyList, failed }

class MoSupplementResult {
  const MoSupplementResult(this.outcome, {this.count = 0});
  final MoSupplementOutcome outcome;
  final int count;
}

/// 给一个任务补 Tracker：先判断能不能补，再只加它还没有的地址。
Future<MoSupplementResult> moSupplementTrackers(MoQbitClient client, MoQbitTorrent t, List<String> list) async {
  if (list.isEmpty) return const MoSupplementResult(MoSupplementOutcome.emptyList);
  switch (await moTrackerEligibility(client, t)) {
    case MoTrackerEligibility.private:
      return const MoSupplementResult(MoSupplementOutcome.private);
    case MoTrackerEligibility.unknown:
      return const MoSupplementResult(MoSupplementOutcome.unknown);
    case MoTrackerEligibility.ok:
      break;
  }
  try {
    final have = {for (final r in await client.trackers(t.hash)) r.url};
    final fresh = [for (final u in list) if (!have.contains(u)) u];
    if (fresh.isEmpty) return const MoSupplementResult(MoSupplementOutcome.nothingNew);
    await client.addTrackers(t.hash, fresh);
    return MoSupplementResult(MoSupplementOutcome.added, count: fresh.length);
  } catch (_) {
    return const MoSupplementResult(MoSupplementOutcome.failed);
  }
}

/// 从地址取列表（只在用户点「从地址更新」时调用）。走摩多的联网出口，1 MB 上限。
class MoTrackerListFetchException implements Exception {
  const MoTrackerListFetchException(this.message, {this.connectivity = false});
  final String message;
  final bool connectivity;
  @override
  String toString() => 'MoTrackerListFetchException($message)';
}

Future<List<String>> moFetchTrackerList(Uri url, {http.Client Function()? client, Duration timeout = const Duration(seconds: 20)}) async {
  if (url.scheme != 'https' && url.scheme != 'http') throw const MoTrackerListFetchException('要 http 或 https 开头的地址');
  final c = client?.call() ?? MoNet.instance.client();
  try {
    final http.StreamedResponse res;
    try {
      res = await c.send(http.Request('GET', url)).timeout(timeout);
    } catch (e) {
      throw MoTrackerListFetchException('连不上 ${url.host}', connectivity: moIsConnectivityError(e) || e is TimeoutException);
    }
    if (res.statusCode >= 400) {
      unawaited(res.stream.drain<void>().catchError((_) {}));
      throw MoTrackerListFetchException('${url.host} 回了错误（${res.statusCode}）');
    }
    final bytes = <int>[];
    await for (final chunk in res.stream.timeout(timeout)) {
      bytes.addAll(chunk);
      if (bytes.length > 1024 * 1024) throw const MoTrackerListFetchException('内容太大，不像 Tracker 列表');
    }
    final list = moParseTrackerList(utf8.decode(bytes, allowMalformed: true));
    if (list.isEmpty) throw const MoTrackerListFetchException('这个地址给的不是 Tracker 列表');
    return list;
  } finally {
    c.close();
  }
}

/// 磁链里的 infohash（v1 的 btih，十六进制小写；base32 的也换成十六进制）。认不出时 null。
String? moMagnetInfoHash(String magnet) {
  final m = RegExp(r'xt=urn:btih:([0-9A-Za-z]+)').firstMatch(magnet);
  if (m == null) return null;
  final v = m[1]!;
  if (v.length == 40 && RegExp(r'^[0-9a-fA-F]+$').hasMatch(v)) return v.toLowerCase();
  if (v.length == 32) {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
    var bits = 0, value = 0;
    final out = StringBuffer();
    for (final ch in v.toUpperCase().split('')) {
      final i = alphabet.indexOf(ch);
      if (i < 0) return null;
      value = (value << 5) | i;
      bits += 5;
      if (bits >= 8) {
        bits -= 8;
        out.write(((value >> bits) & 0xFF).toRadixString(16).padLeft(2, '0'));
      }
    }
    return out.toString();
  }
  return null;
}
