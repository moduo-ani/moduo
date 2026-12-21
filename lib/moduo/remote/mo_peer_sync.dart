import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/danmaku/mo_webdav_danmaku.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_scope.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/remote/mo_library_api.dart';
import 'package:nipaplay/moduo/remote/mo_peer_client.dart';
import 'package:nipaplay/moduo/remote/mo_peer_paths.dart';
import 'package:nipaplay/moduo/remote/mo_peer_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_source_name.dart';

/// 加过的一台摩多（设置里存着的那一行）。
typedef MoPeerHost = ({String id, String name, String baseUrl});

enum MoPeerState {
  /// 还没问过（刚启动、刚加）。
  connecting,
  online,
  offline,
  badToken,

  /// 加的就是这台电脑自己：不当来源。
  self,
}

/// 一台摩多现在的样子。
@immutable
class MoPeer {
  const MoPeer({
    required this.host,
    this.sourceId,
    this.state = MoPeerState.connecting,
    this.legacy = false,
    this.scanning = false,
    this.locked = false,
    this.folders = 0,
    this.videos = 0,
    this.lastScanAt,
  });

  final MoPeerHost host;

  /// 它的编号（旧版没有，用这边的主机编号代替）；还没连上过时 null。
  final String? sourceId;
  final MoPeerState state;

  /// 那台是旧版：没有清单，只能浏览、播放。
  final bool legacy;
  final bool scanning;

  /// 令牌错了太多次，那台暂时不让连。
  final bool locked;

  /// 扫描目录、视频各几个（上次问到的）。
  final int folders;
  final int videos;

  /// 那台上次扫描的时间。
  final DateTime? lastScanAt;

  /// 媒体库里的来源；就是这台电脑自己时 null。还没连上过的先用主机编号顶着，来源目录里照样有它。
  MoSourceRef? get source => state == MoPeerState.self
      ? null
      : MoSourceRef(MoSourceKind.moduo, sourceId ?? 'host-${host.id}', label: host.name, address: MoPeerSync.addressOf(host.baseUrl));

  /// 现在放不了那台上的东西。
  bool get unreachable => state == MoPeerState.offline || state == MoPeerState.badToken;

  MoPeer copyWith({
    MoPeerHost? host,
    String? sourceId,
    MoPeerState? state,
    bool? legacy,
    bool? scanning,
    bool? locked,
    int? folders,
    int? videos,
    DateTime? lastScanAt,
  }) =>
      MoPeer(
        host: host ?? this.host,
        sourceId: sourceId ?? this.sourceId,
        state: state ?? this.state,
        legacy: legacy ?? this.legacy,
        scanning: scanning ?? this.scanning,
        locked: locked ?? this.locked,
        folders: folders ?? this.folders,
        videos: videos ?? this.videos,
        lastScanAt: lastScanAt ?? this.lastScanAt,
      );

  Map<String, Object?> toJson() => {
        'sourceId': sourceId,
        'legacy': legacy,
        'folders': folders,
        'videos': videos,
        if (lastScanAt != null) 'lastScanAt': lastScanAt!.millisecondsSinceEpoch,
      };
}

/// 另外几台摩多：记着加过哪几台、连没连上，把它们的清单记进本机的媒体库。
///
/// - 什么时候取：启动、加了或改了一台、进媒体库（[refreshStale]）、让它重新扫描以后，连着时每 [onlineEvery]；
///   清单没变时对方回「没变」，什么都不写；
/// - 连不上：已经记下的留着（番名照样亮），隔一阵再试，越试越慢；
/// - 一台都没加时不发请求、不留定时器；
/// - 那台的文件由那台扫、那台认，本机不扫、不认、不往那边写任何东西。
class MoPeerSync extends ChangeNotifier {
  MoPeerSync({
    MoPeerClient? client,
    Future<MoLibraryStore> Function()? store,
    Future<String> Function()? ownId,
    Future<void> Function(MoLibraryStore store)? onLibraryChanged,
    Timer Function(Duration, void Function())? timer,
    DateTime Function()? clock,
    Future<void> Function(Duration)? delay,
  })  : client = client ?? MoPeerClient(),
        _storeOf = store ?? MoLibraryStore.instance,
        _ownId = ownId ?? MoDeviceId.get,
        _onLibraryChanged = onLibraryChanged ?? _reloadLibrary,
        _timer = timer ?? Timer.new,
        _clock = clock ?? DateTime.now,
        _delay = delay ?? Future<void>.delayed;

  static MoPeerSync? _instance;
  static MoPeerSync get instance => _instance ??= MoPeerSync();
  @visibleForTesting
  static set debugInstance(MoPeerSync? v) => _instance = v;

  static const String prefsKey = 'moduo_peers';
  static const Duration onlineEvery = Duration(minutes: 10);
  static const List<Duration> offlineEvery = [
    Duration(seconds: 30), Duration(minutes: 1), Duration(minutes: 2), Duration(minutes: 5), onlineEvery, //
  ];

  /// 进媒体库时，多久以内问过的不再问。
  static const Duration staleAfter = Duration(seconds: 30);

  /// 等那台扫描、识别时多久看一次，最多看多久。
  static const Duration pollEvery = Duration(seconds: 2);
  static const Duration pollFor = Duration(minutes: 30);

  final MoPeerClient client;
  final Future<MoLibraryStore> Function() _storeOf;
  final Future<String> Function() _ownId;
  final Future<void> Function(MoLibraryStore store) _onLibraryChanged;
  final Timer Function(Duration, void Function()) _timer;
  final DateTime Function() _clock;
  final Future<void> Function(Duration) _delay;

  final Map<String, MoPeer> _peers = {};
  final Map<String, _Job> _jobs = {};
  final Completer<void> _hostsKnown = Completer<void>();
  bool _disposed = false;

  /// 加过的每一台，照设置里的顺序。
  List<MoPeer> get peers => _peers.values.toList();
  MoPeer? peerOfHost(String hostId) => _peers[hostId];

  /// 这个来源是哪一台。同一台加了两遍（两个地址）时给连得上的那个。
  MoPeer? peerOf(MoSourceRef source) {
    if (source.kind != MoSourceKind.moduo) return null;
    final mine = _peers.values.where((p) => p.source?.id == source.id);
    return mine.where((p) => !p.unreachable).firstOrNull ?? mine.firstOrNull;
  }

  /// 这个播放路径在一台现在连不上的摩多上。
  bool unreachablePath(String path) {
    final at = MoPeerPaths.parse(path);
    if (at == null) return false;
    return peerOf(MoSourceRef(MoSourceKind.moduo, at.sourceId))?.unreachable ?? true;
  }

  /// 这个文件在一台现在连不上的摩多上。
  bool unreachableFile(MoSubjectFile f) => !f.source.kind.ownedHere && unreachablePath(f.playablePath);

  /// 测试用：直接摆出几台的样子，不发请求。
  @visibleForTesting
  void debugSet(List<MoPeer> peers) {
    _peers
      ..clear()
      ..addAll({for (final p in peers) p.host.id: p});
    _changed();
  }

  static String addressOf(String baseUrl) => MoSourceName.cleanAddress(baseUrl).replaceFirst(RegExp(r'^https?://'), '');

  /// 外框启动时调：接到来源列表、播放路径、弹幕上。加过哪几台由 [setHosts] 给。
  void install() {
    MoLibrarySources.peerSources = () {
      final seen = <String>{};
      return [
        for (final p in _peers.values)
          if (p.source case final s? when seen.add(s.id)) peerOf(s)!.source!,
      ];
    };
    MoLibrarySources.peerListerFor = (source) {
      final p = peerOf(source);
      return p == null ? null : MoPeerLister(p.source!, baseUrl: p.host.baseUrl, legacy: p.legacy, client: client);
    };
    MoPeerPaths.ensureLoaded = () => _hostsKnown.future.timeout(const Duration(seconds: 3), onTimeout: () {});
    MoWebDavDanmaku.peerFetch = (videoPath, name) async {
      final at = MoPeerPaths.parse(videoPath);
      final p = at == null ? null : peerOf(MoSourceRef(MoSourceKind.moduo, at.sourceId));
      if (p == null || p.legacy) return null;
      final bytes = await client.sidecar(p.host.baseUrl, MoPeerPaths.absoluteOf(at!.locator), name);
      return bytes == null ? null : Uint8List.fromList(bytes);
    };
  }

  /// 设置里存着的几台（启动读出来时、加了、改了、删了都调）。新的、地址变了的马上去连；不在里面的连同它的清单一起去掉。
  Future<void> setHosts(List<MoPeerHost> hosts) async {
    final saved = await _readSaved();
    if (_disposed) return;
    final keep = {for (final h in hosts) h.id};
    var removed = false;
    for (final id in _peers.keys.where((k) => !keep.contains(k)).toList()) {
      _peers.remove(id);
      _jobs.remove(id)?.cancel();
      removed = true;
    }
    final order = <String, MoPeer>{};
    final ask = <String>[];
    for (final h in hosts) {
      final old = _peers[h.id];
      if (old == null) {
        final s = saved[h.id];
        order[h.id] = MoPeer(
          host: h,
          sourceId: s?['sourceId'] as String?,
          legacy: s?['legacy'] == true,
          folders: (s?['folders'] as num?)?.toInt() ?? 0,
          videos: (s?['videos'] as num?)?.toInt() ?? 0,
          lastScanAt: s?['lastScanAt'] is int ? DateTime.fromMillisecondsSinceEpoch(s!['lastScanAt'] as int) : null,
        );
        ask.add(h.id);
      } else {
        order[h.id] = old.copyWith(host: h);
        if (old.host.baseUrl != h.baseUrl) ask.add(h.id);
      }
    }
    _peers
      ..clear()
      ..addAll(order);
    _changed();
    if (!_hostsKnown.isCompleted) _hostsKnown.complete();
    await _save();
    await _forgetGone(force: removed);
    for (final id in ask) {
      unawaited(sync(id));
    }
  }

  /// 现在就问一台（「重试」、改了令牌）。已经在问的等那一次。[fresh]：正在问的那一次可能用的是旧令牌，问完再问一次。
  Future<void> sync(String hostId, {bool fresh = false}) {
    final job = _jobs[hostId] ??= _Job();
    final running = job.running;
    if (running != null) return fresh ? running.then((_) => sync(hostId)) : running;
    job.timer?.cancel();
    return job.running = _sync(hostId, job).whenComplete(() {
      job.running = null;
      job.askedAt = _clock();
      if (_jobs[hostId] == job) _scheduleNext(hostId, job);
    });
  }

  /// 进媒体库时：隔了一阵没问的都问一次。
  void refreshStale() {
    final now = _clock();
    for (final p in peers) {
      // 令牌不对的不自己再试，见 [_scheduleNext]。
      if (p.state == MoPeerState.badToken || p.state == MoPeerState.self) continue;
      final at = _jobs[p.host.id]?.askedAt;
      if (at == null || now.difference(at) >= staleAfter) unawaited(sync(p.host.id));
    }
  }

  /// 让那台重新扫描，等它扫完、认完，再取清单。发出去了返回 true。
  Future<bool> rescan(String hostId) async {
    final p = _peers[hostId];
    if (p == null || p.legacy || p.scanning) return false;
    try {
      await client.rescan(p.host.baseUrl);
    } on MoPeerException catch (e) {
      _fault(hostId, e);
      final job = _jobs[hostId];
      if (job != null && job.running == null) _scheduleNext(hostId, job);
      return false;
    }
    _put(hostId, (x) => x.copyWith(scanning: true, state: MoPeerState.online));
    unawaited(_watch(hostId));
    return true;
  }

  Future<void> _watch(String hostId) async {
    final job = _jobs[hostId] ??= _Job();
    if (job.watching) return;
    job.watching = true;
    var lost = false;
    try {
      final until = _clock().add(pollFor);
      var scanned = false;
      while (!_disposed && _jobs[hostId] == job && _clock().isBefore(until)) {
        await _delay(pollEvery);
        final p = _peers[hostId];
        if (p == null) return;
        final s = await client.status(p.host.baseUrl);
        _put(hostId, (x) => x.copyWith(scanning: s.scanning));
        if (!s.scanning && !scanned) {
          // 扫完了先取一次：新文件先出来，番名等那台认完。
          scanned = true;
          await sync(hostId);
        }
        if (!s.scanning && !s.recognizing) {
          await sync(hostId);
          return;
        }
      }
    } on MoPeerException catch (e) {
      debugPrint('[MoPeerSync] 等它扫描时没问成：$e');
      lost = true;
    } finally {
      job.watching = false;
      _put(hostId, (x) => x.copyWith(scanning: false));
    }
    // 断了一下：重新问一遍。还在扫就接着看，真连不上照平常的隔一阵再试。
    if (lost && !_disposed && _jobs[hostId] == job) await sync(hostId);
  }

  Future<void> _sync(String hostId, _Job job) async {
    final p = _peers[hostId];
    if (p == null) return;
    final url = p.host.baseUrl;
    try {
      final info = await client.info(url);
      if (info.libraryApi < 1) {
        final folders = await client.legacyFolders(url);
        final store = await _storeOf();
        if (!_still(hostId, url)) return;
        final source = MoSourceRef(MoSourceKind.moduo, 'host-$hostId', label: p.host.name);
        await store.applyPeerFolders(source, folders);
        _put(hostId, (x) => MoPeer(host: x.host, sourceId: source.id, state: MoPeerState.online, legacy: true, folders: folders.length));
        await _save();
        await _forgetGone();
        MoLibraryScope.revision.value++;
        return;
      }
      final status = await client.status(url);
      if (status.deviceId == await _ownId()) {
        _put(hostId, (x) => MoPeer(host: x.host, state: MoPeerState.self));
        await _save();
        await _forgetGone();
        return;
      }
      final same = p.sourceId == status.deviceId;
      final index = await client.index(url, etag: same ? job.etag : null);
      if (!_still(hostId, url)) return;
      _put(hostId, (x) => x.copyWith(sourceId: status.deviceId, legacy: false, scanning: status.scanning || job.watching && x.scanning, state: MoPeerState.online));
      if (index != null) {
        final store = await _storeOf();
        final changed = await store.applyPeerIndex(_peers[hostId]!.source!, index);
        job.etag = index.etag;
        DateTime? last;
        for (final r in index.roots) {
          if (r.lastScanAt case final t? when last == null || t.isAfter(last)) last = t;
        }
        _put(hostId, (x) => x.copyWith(folders: index.roots.length, videos: index.files.length, lastScanAt: last));
        await _save();
        await _forgetGone();
        if (changed) await _onLibraryChanged(store);
        MoLibraryScope.revision.value++;
      }
      // 那台自己在扫（不是这边让它扫的）：跟着看到扫完。
      if (status.scanning && !job.watching) unawaited(_watch(hostId));
    } on MoPeerException catch (e) {
      if (_still(hostId, url)) _fault(hostId, e);
    } catch (e) {
      debugPrint('[MoPeerSync] 记清单出错：${e.runtimeType}');
      if (_still(hostId, url)) _put(hostId, (x) => x.copyWith(state: MoPeerState.offline));
    }
  }

  /// 问的时候这台被删了、改了地址：结果不要。
  bool _still(String hostId, String url) => !_disposed && _peers[hostId]?.host.baseUrl == url;

  void _fault(String hostId, MoPeerException e) {
    debugPrint('[MoPeerSync] 没问成：$e');
    _put(hostId, (x) => x.copyWith(
        scanning: false, locked: e.detail == '429', state: e.fault == MoPeerFault.badToken ? MoPeerState.badToken : MoPeerState.offline));
  }

  void _put(String hostId, MoPeer Function(MoPeer) change) {
    final p = _peers[hostId];
    if (p == null || _disposed) return;
    _peers[hostId] = change(p);
    _changed();
  }

  void _changed() {
    MoPeerPaths.replaceAll({
      for (final p in _peers.values)
        if (p.source case final s?) s.id: (baseUrl: peerOf(s)!.host.baseUrl, name: peerOf(s)!.host.name),
      // 旧版时用的编号：升级以后观看记录里还是它，照样找得到。
      for (final p in _peers.values) 'host-${p.host.id}': (baseUrl: p.host.baseUrl, name: p.host.name),
    });
    if (!_disposed) notifyListeners();
  }

  void _scheduleNext(String hostId, _Job job) {
    final p = _peers[hostId];
    if (p == null || _disposed) return;
    job.failures = p.unreachable ? job.failures + 1 : 0;
    // 令牌不对时不自己再试：一直错下去会被那台锁住，等用户改令牌或点「重试」。
    if (p.state == MoPeerState.badToken || p.state == MoPeerState.self) return;
    final wait = job.failures == 0 ? onlineEvery : offlineEvery[(job.failures - 1).clamp(0, offlineEvery.length - 1)];
    job.timer?.cancel();
    job.timer = _timer(wait, () => unawaited(sync(hostId)));
  }

  /// 库里记着、但已经不是任何一台的：整份去掉（删了那台，或者它从旧版升级、换了编号）。
  Future<void> _forgetGone({bool force = false}) async {
    try {
      final store = await _storeOf();
      final live = {for (final p in _peers.values) if (p.sourceId != null) p.sourceId!};
      // 有一台还没连上过、不知道编号时，不认识的先留着。
      final unknown = _peers.values.any((p) => p.sourceId == null && p.state != MoPeerState.self);
      if (unknown && !force) return;
      final gone = (await store.peerSourceIds()).difference(live);
      for (final id in gone) {
        await store.forgetSource(MoSourceRef(MoSourceKind.moduo, id));
      }
      if (gone.isNotEmpty) {
        await _onLibraryChanged(store);
        MoLibraryScope.revision.value++;
      }
    } catch (e) {
      debugPrint('[MoPeerSync] 去掉不在了的来源出错：${e.runtimeType}');
    }
  }

  static Future<void> _reloadLibrary(MoLibraryStore store) => MoLibraryNames.instance.reload(store);

  Future<Map<String, Map<String, dynamic>>> _readSaved() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(prefsKey);
      if (raw == null) return const {};
      return {
        for (final e in (json.decode(raw) as Map<String, dynamic>).entries)
          if (e.value is Map<String, dynamic>) e.key: e.value as Map<String, dynamic>,
      };
    } catch (_) {
      return const {};
    }
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_peers.isEmpty) {
        await prefs.remove(prefsKey);
      } else {
        await prefs.setString(prefsKey, json.encode({for (final e in _peers.entries) e.key: e.value.toJson()}));
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    for (final j in _jobs.values) {
      j.cancel();
    }
    super.dispose();
  }
}

class _Job {
  Future<void>? running;
  Timer? timer;
  DateTime? askedAt;
  String? etag;
  int failures = 0;
  bool watching = false;
  void cancel() => timer?.cancel();
}
