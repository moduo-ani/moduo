/// qBittorrent WebUI API v2 的数据。纯 Dart，不依赖界面。
library;

/// 任务在摩多里归成的几种状态（进度条颜色就是状态）。
enum MoQbitStatus {
  /// 下载中（含拿元数据、没有可连的人时的「等待中」）。
  downloading,

  /// 排队。
  queued,

  /// 下到一半停着。
  paused,

  /// 校验、移动文件。
  checking,

  /// 下完在做种。
  seeding,

  /// 下完停着。
  completed,

  /// 没下完，下载器报错（磁盘满了、写不进去、下到一半的文件不见了）。
  error,

  /// 以前下完过，现在文件不见了（看完删掉、挪走）：不算出错。
  filesGone,
}

/// qBittorrent 的原始状态名 → 摩多的状态。5.0 把 `pausedDL/UP` 改成了
/// `stoppedDL/UP`，两种都认。[completed]：以前下完过（[MoQbitTorrent.everCompleted]）。
MoQbitStatus moQbitStatusOf(String state, double progress, {bool completed = false}) {
  switch (state) {
    case 'downloading':
    case 'forcedDL':
    case 'metaDL':
    case 'forcedMetaDL':
    case 'stalledDL':
    case 'allocating':
      return MoQbitStatus.downloading;
    case 'queuedDL':
      return MoQbitStatus.queued;
    case 'pausedDL':
    case 'stoppedDL':
      return MoQbitStatus.paused;
    case 'checkingDL':
    case 'checkingUP':
    case 'checkingResumeData':
    case 'moving':
      return MoQbitStatus.checking;
    case 'uploading':
    case 'forcedUP':
    case 'stalledUP':
    case 'queuedUP':
      return MoQbitStatus.seeding;
    case 'pausedUP':
    case 'stoppedUP':
      return MoQbitStatus.completed;
    case 'error':
    case 'missingFiles':
      return completed ? MoQbitStatus.filesGone : MoQbitStatus.error;
    default:
      return progress >= 1 ? MoQbitStatus.completed : MoQbitStatus.downloading;
  }
}

/// 一个任务。字段名照 qBittorrent 的 `torrents/info` / `sync/maindata`。
class MoQbitTorrent {
  const MoQbitTorrent({
    required this.hash,
    required this.name,
    required this.state,
    this.progress = 0,
    this.size = 0,
    this.uploaded = 0,
    this.dlspeed = 0,
    this.upspeed = 0,
    this.eta = 0,
    this.savePath = '',
    this.contentPath = '',
    this.category = '',
    this.tags = const [],
    this.addedOn = 0,
    this.completionOn = 0,
    this.ratio = 0,
    this.numSeeds = 0,
    this.numLeechs = 0,
    this.numComplete = 0,
    this.numIncomplete = 0,
    this.tracker,
    this.privateFlag,
    this.privateFieldPresent = false,
  });

  final String hash;
  final String name;
  final String state;
  final double progress;
  final int size;

  /// 已上传的字节（做种的贡献，保证做种原则里要给用户看）。
  final int uploaded;
  final int dlspeed;
  final int upspeed;

  /// 剩余秒数；qBittorrent 用 8640000 表示「不知道」。
  final int eta;
  final String savePath;
  final String contentPath;
  final String category;
  final List<String> tags;

  /// Unix 秒。
  final int addedOn;
  final int completionOn;
  final double ratio;

  /// 已连接的做种 / 下载的人。
  final int numSeeds;
  final int numLeechs;

  /// 整个群里的做种 / 下载的人。
  final int numComplete;
  final int numIncomplete;

  /// 第一个正常工作的 Tracker；全部失败时是空串；没给这个字段时 null。
  final String? tracker;

  /// 5.0 起 `torrents/info` 的 `private`：没有元数据时为 null。
  final bool? privateFlag;

  /// 这一版 qBittorrent 给没给 `private` 这个字段（4.6 不给，要另查 `torrents/properties`）。
  final bool privateFieldPresent;

  /// 还在找元数据（磁链刚加上）。
  bool get waitingMetadata => state == 'metaDL' || state == 'forcedMetaDL';

  MoQbitStatus get status => moQbitStatusOf(state, progress, completed: everCompleted);
  bool get finished => progress >= 1;

  /// 已经有多少字节。下载器另外给的 `downloaded` 是从头到现在一共收了多少，重新下载过的会比文件还大。
  int get have => (progress * size).round();

  /// 下完过：看完成时间，不看现在的百分比。文件被删掉以后下载器把进度报成 0，完成时间还留着；没下完的是 -1。
  bool get everCompleted => completionOn > 0 || finished;
  bool get etaKnown => eta > 0 && eta < 8640000;

  /// 摩多加的任务都带这个标签。
  static const moduoTag = 'moduo';
  bool get addedByModuo => tags.contains(moduoTag);

  /// 摩多抓种子时读到的私有种子标记。磁链加的任务没有这个标签。
  static const privateTag = 'private';
  bool get isPrivateTorrent => tags.contains(privateTag);

  /// 识别结果写在标签里：`bgm:<条目 id>`、`ep:<集>`。
  int? get subjectId {
    for (final t in tags) {
      if (t.startsWith('bgm:')) return int.tryParse(t.substring(4));
    }
    return null;
  }

  double? get episode {
    for (final t in tags) {
      if (t.startsWith('ep:')) return double.tryParse(t.substring(3));
    }
    return null;
  }

  static List<String> _tags(Object? v) => v is String
      ? [for (final t in v.split(',')) if (t.trim().isNotEmpty) t.trim()]
      : const [];

  static double _d(Object? v) => v is num ? v.toDouble() : 0;
  static int _i(Object? v) => v is num ? v.toInt() : 0;

  factory MoQbitTorrent.fromJson(String hash, Map<String, Object?> j) => MoQbitTorrent(
        hash: hash,
        name: (j['name'] as String?) ?? '',
        state: (j['state'] as String?) ?? 'unknown',
        progress: _d(j['progress']),
        size: _i(j['size']),
        uploaded: _i(j['uploaded']),
        dlspeed: _i(j['dlspeed']),
        upspeed: _i(j['upspeed']),
        eta: _i(j['eta']),
        savePath: (j['save_path'] as String?) ?? '',
        contentPath: (j['content_path'] as String?) ?? '',
        category: (j['category'] as String?) ?? '',
        tags: _tags(j['tags']),
        addedOn: _i(j['added_on']),
        completionOn: _i(j['completion_on']),
        ratio: _d(j['ratio']),
        numSeeds: _i(j['num_seeds']),
        numLeechs: _i(j['num_leechs']),
        numComplete: _i(j['num_complete']),
        numIncomplete: _i(j['num_incomplete']),
        tracker: j['tracker'] as String?,
        privateFlag: j['private'] is bool ? j['private'] as bool : null,
        privateFieldPresent: j.containsKey('private'),
      );
}

/// 全局传输状态（`sync/maindata` 的 `server_state`）。
class MoQbitServerState {
  const MoQbitServerState({
    this.dlSpeed = 0,
    this.upSpeed = 0,
    this.altSpeedLimits = false,
    this.connection = '',
    this.freeSpace,
    this.dhtNodes,
    this.externalV4,
    this.externalV6,
  });

  final int dlSpeed;
  final int upSpeed;

  /// 限速模式（qBittorrent 的备用速度）开着。
  final bool altSpeedLimits;

  /// `connected` / `firewalled` / `disconnected`。
  final String connection;

  /// qBittorrent 那台机器上默认保存位置所在盘的剩余空间（字节，`free_space_on_disk`）；
  /// 没给时 null。自动下载的磁盘防护用。
  final int? freeSpace;

  /// DHT 节点数；没给时 null（诊断用）。
  final int? dhtNodes;

  /// 5.1 起的外部地址；更早的版本不给，是 null（拿不到就不显示）。
  final String? externalV4;
  final String? externalV6;
}

/// 任务里的一个文件（`torrents/files`）。
class MoQbitFile {
  const MoQbitFile({required this.name, required this.size, this.progress = 0});
  final String name;
  final int size;
  final double progress;
}

/// 版本：`app/version`（v5.0.2）和 `app/webapiVersion`（2.11.2）。
class MoQbitVersion {
  const MoQbitVersion({required this.app, required this.api});

  final String app;
  final String api;

  List<int> get _apiParts => [for (final p in api.split('.')) int.tryParse(p) ?? 0];

  /// WebAPI 2.11 起（qBittorrent 5.0）：暂停 / 继续改名为停止 / 开始。
  bool get usesStopStart {
    final p = _apiParts;
    final major = p.isNotEmpty ? p[0] : 0;
    final minor = p.length > 1 ? p[1] : 0;
    return major > 2 || (major == 2 && minor >= 11);
  }

  /// 4.6 以前的（WebAPI 2.9 以前）提示升级。
  bool get tooOld {
    final p = _apiParts;
    final major = p.isNotEmpty ? p[0] : 0;
    final minor = p.length > 1 ? p[1] : 0;
    return major < 2 || (major == 2 && minor < 9);
  }

  /// 给人看的版本号：「5.0.2」。
  String get display => app.startsWith('v') ? app.substring(1) : app;

  /// qBittorrent 本身的版本至少是 [major].[minor]（EE 的版本号同上游）。
  bool appAtLeast(int major, int minor) {
    final m = RegExp(r'(\d+)\.(\d+)').firstMatch(app);
    if (m == null) return false;
    final a = int.parse(m[1]!), b = int.parse(m[2]!);
    return a > major || (a == major && b >= minor);
  }
}

/// 一个 Tracker 的状态，各版本归一。
enum MoTrackerState {
  /// 0：停用（私有种子的 DHT / PeX / LSD 也是这个）。
  disabled,

  /// 1：还没联系上。
  notContacted,

  /// 2：正常。
  working,

  /// 4.6–5.1 的 3；5.2 起是 `updating` 字段。
  updating,

  /// 4：不工作（超时、域名解析失败……）。
  notWorking,

  /// 5（5.0 起）：Tracker 回了错误（多半是不收录这个种子）。
  trackerError,

  /// 6（5.0 起）：不可达（libtorrent 跳过了汇报）。
  unreachable,
}

/// `torrents/trackers` 的一行。前三行固定是 DHT / PeX / LSD（[special]）。
class MoQbitTracker {
  const MoQbitTracker({
    required this.url,
    required this.state,
    this.message = '',
    this.tier = 0,
    this.peers = -1,
    this.seeds = -1,
    this.leeches = -1,
  });

  final String url;
  final MoTrackerState state;

  /// qBittorrent 给的原文消息（错误原因）。
  final String message;
  final int tier;

  /// Tracker 报告的人数；-1 表示不知道。
  final int peers;
  final int seeds;
  final int leeches;

  /// DHT / PeX / LSD 那三行。
  bool get special => url.startsWith('** [');
  String? get specialName => special ? url.replaceAll('*', '').replaceAll('[', '').replaceAll(']', '').trim() : null;

  static MoTrackerState stateOf(int status, {bool updating = false}) {
    if (updating) return MoTrackerState.updating;
    return switch (status) {
      0 => MoTrackerState.disabled,
      1 => MoTrackerState.notContacted,
      2 => MoTrackerState.working,
      3 => MoTrackerState.updating,
      4 => MoTrackerState.notWorking,
      5 => MoTrackerState.trackerError,
      6 => MoTrackerState.unreachable,
      _ => MoTrackerState.notContacted,
    };
  }

  factory MoQbitTracker.fromJson(Map<String, Object?> j) => MoQbitTracker(
        url: (j['url'] as String?) ?? '',
        state: stateOf(MoQbitTorrent._i(j['status']), updating: j['updating'] == true),
        message: (j['msg'] as String?) ?? '',
        tier: MoQbitTorrent._i(j['tier']),
        peers: j['num_peers'] is num ? (j['num_peers'] as num).toInt() : -1,
        seeds: j['num_seeds'] is num ? (j['num_seeds'] as num).toInt() : -1,
        leeches: j['num_leeches'] is num ? (j['num_leeches'] as num).toInt() : -1,
      );
}

/// 增量同步的累积结果：`sync/maindata` 每次只给变了的字段，这里合并成完整的列表。
class MoQbitSyncState {
  int rid = 0;
  final Map<String, Map<String, Object?>> _raw = {};
  MoQbitServerState server = const MoQbitServerState();
  final Map<String, Object?> _serverRaw = {};

  /// 合并一次返回；返回这次有没有变化。
  bool apply(Map<String, Object?> data) {
    final full = data['full_update'] == true;
    if (full) _raw.clear();
    var changed = full;
    final torrents = data['torrents'];
    if (torrents is Map) {
      torrents.forEach((hash, value) {
        if (value is Map) {
          (_raw[hash as String] ??= {}).addAll(value.cast<String, Object?>());
          changed = true;
        }
      });
    }
    final removed = data['torrents_removed'];
    if (removed is List) {
      for (final h in removed) {
        if (_raw.remove(h) != null) changed = true;
      }
    }
    final ss = data['server_state'];
    if (ss is Map) {
      if (full) _serverRaw.clear();
      _serverRaw.addAll(ss.cast<String, Object?>());
      server = MoQbitServerState(
        dlSpeed: MoQbitTorrent._i(_serverRaw['dl_info_speed']),
        upSpeed: MoQbitTorrent._i(_serverRaw['up_info_speed']),
        altSpeedLimits: _serverRaw['use_alt_speed_limits'] == true,
        connection: (_serverRaw['connection_status'] as String?) ?? '',
        freeSpace: _serverRaw['free_space_on_disk'] is num ? (_serverRaw['free_space_on_disk'] as num).toInt() : null,
        dhtNodes: _serverRaw['dht_nodes'] is num ? (_serverRaw['dht_nodes'] as num).toInt() : null,
        externalV4: _serverRaw['last_external_address_v4'] as String?,
        externalV6: _serverRaw['last_external_address_v6'] as String?,
      );
      changed = true;
    }
    final r = data['rid'];
    if (r is num) rid = r.toInt();
    return changed;
  }

  List<MoQbitTorrent> get torrents => [for (final e in _raw.entries) MoQbitTorrent.fromJson(e.key, e.value)];

  void reset() {
    rid = 0;
    _raw.clear();
    _serverRaw.clear();
    server = const MoQbitServerState();
  }
}
