import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/danmaku/mo_danmaku_source.dart';
import 'package:nipaplay/moduo/danmaku/mo_online_danmaku.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/utils/storage_service.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// 弹弹play 的来源标注：条款只允许这几种写法，不简写、中间不加空格，也不翻译。
abstract final class MoDandanSource {
  static const String network = '弹弹play开放弹幕网络';
  static const String line = '数据来源：弹弹play开放弹幕网络';
  static const String site = 'www.dandanplay.com';
}

enum MoOnlineDanmakuState {
  /// 没有在放认得出来的东西，什么都不说。
  idle,
  off,

  /// 「显示弹幕」关着：显示的时候再取。
  hidden,
  notConfigured,

  /// 联网识别关着，认不出是哪一集。
  recognitionOff,
  notRecognized,
  loading,
  loaded,
  notMatched,
  failed,
}

/// 当前视频的在线弹幕状态（播放面板的弹幕页签显示）。
@immutable
class MoOnlineDanmakuStatus {
  const MoOnlineDanmakuStatus(this.state, {this.videoPath, this.count = 0, this.episode, this.failure});

  static const idle = MoOnlineDanmakuStatus(MoOnlineDanmakuState.idle);

  final MoOnlineDanmakuState state;
  final String? videoPath;
  final int count;

  /// 对上的弹弹play 那一集。
  final MoDandanEpisode? episode;
  final MoDanmakuFailure? failure;
}

/// 这一集是哪部番的第几集（摩多认番的结果，只读本机）。
@immutable
class MoOnlineEpisodeRef {
  const MoOnlineEpisodeRef(
      {required this.subjectId, required this.sort, this.ep, this.type = moBgmEpMain, this.mains = const [], this.airDate, this.titles = const []});

  final int subjectId;
  final double sort;
  final double? ep;
  final int type;
  final List<MoEpNumbers> mains;
  final DateTime? airDate;
  final List<String> titles;
}

/// 在线弹幕：设置、密钥、每次起播取一次、状态。
///
/// - 默认开；只在放一个已认出的集、而且显示着弹幕时取，一集一次；启动、扫描、浏览时不取，不批量、不预取。没有密钥时什么
///   都不发。
/// - 发出去的只有条目号、弹弹play 的集编号和两个参数（[MoDirectDanmakuSource]）。
class MoOnlineDanmaku extends ChangeNotifier {
  MoOnlineDanmaku({
    Future<SharedPreferences> Function()? prefs,
    Future<MoDandanCredentials?> Function()? credentials,
    Future<MoOnlineEpisodeRef?> Function(String videoPath)? lookup,
    Future<MoDanmakuSource> Function(MoDandanCredentials c)? sourceOf,
    bool Function()? recognitionOn,
  })  : _prefs = prefs ?? SharedPreferences.getInstance,
        _credentials = credentials ?? moResolveDandanCredentials,
        _lookup = lookup ?? _libraryLookup,
        _sourceOf = sourceOf ?? _directSource,
        _recognitionOn = recognitionOn ?? (() => MoRecognitionSettings.instance.enabled);

  static MoOnlineDanmaku instance = MoOnlineDanmaku();

  static const String enabledKey = 'moduo_online_danmaku';
  static const String chConvertKey = 'moduo_danmaku_ch_convert';

  final Future<SharedPreferences> Function() _prefs;
  final Future<MoDandanCredentials?> Function() _credentials;
  final Future<MoOnlineEpisodeRef?> Function(String videoPath) _lookup;
  final Future<MoDanmakuSource> Function(MoDandanCredentials c) _sourceOf;
  final bool Function() _recognitionOn;

  bool _enabled = true;
  bool _chConvert = true;
  bool _loaded = false;
  bool? _configured;
  bool _builtIn = false;
  MoDanmakuFailure? _lastFailure;

  bool get enabled => _enabled;
  bool get chConvert => _chConvert;

  /// 密钥配没配（null = 还没看过）。只说有没有，不带内容。
  bool? get configured => _configured;

  /// 密钥是程序自带的，不是本机文件里的。
  bool get builtInKey => _builtIn;

  /// 最近一次没取到的原因（设置里写在「连接方式」下面），取到了就清掉。
  MoDanmakuFailure? get lastFailure => _lastFailure;

  final ValueNotifier<MoOnlineDanmakuStatus> status = ValueNotifier(MoOnlineDanmakuStatus.idle);

  Future<void> load() async {
    try {
      final prefs = await _prefs();
      _enabled = prefs.getBool(enabledKey) ?? true;
      _chConvert = prefs.getBool(chConvertKey) ?? true;
    } catch (_) {}
    _loaded = true;
    await refreshConfigured();
  }

  Future<void> _ensureLoaded() async {
    if (!_loaded) await load();
  }

  Future<MoDandanCredentials?> _readKey() async {
    final c = await _credentials();
    _configured = c != null;
    _builtIn = c?.builtIn ?? false;
    return c;
  }

  /// 重新看一下密钥文件在不在（设置页打开时调）。
  Future<bool> refreshConfigured() async {
    final c = await _readKey();
    notifyListeners();
    return c != null;
  }

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    notifyListeners();
    await (await _prefs()).setBool(enabledKey, value);
  }

  Future<void> setChConvert(bool value) async {
    _chConvert = value;
    notifyListeners();
    await (await _prefs()).setBool(chConvertKey, value);
  }

  // ------------------------------------------------------------------ 取这一集的

  int _serial = 0;

  /// 最近一次 [loadFor] 的号：装轨道要解析一会儿，装之前拿它看还要不要（[wants]）。
  int get ticket => _serial;

  /// 这一次取的还要不要：之后又取过、关了开关就不要了。
  bool wants(int ticket) => ticket == _serial && _enabled;

  /// 起播后取这一集的在线弹幕。[install] 把取到的装成轨道（播放状态那边做）；[stillCurrent] 换了视频就不装；[visible] 是弹幕
  /// 现在显不显示，关着时不取，状态记成 [MoOnlineDanmakuState.hidden]，显示的时候再调一次。
  Future<MoDanmakuFetch?> loadFor(
    String videoPath, {
    required Future<void> Function(MoDanmakuFetch fetch) install,
    required bool Function() stillCurrent,
    bool Function()? visible,
  }) async {
    final serial = ++_serial;
    void set(MoOnlineDanmakuState state, {int count = 0, MoDandanEpisode? episode, MoDanmakuFailure? failure}) {
      if (serial != _serial) return;
      status.value = MoOnlineDanmakuStatus(state, videoPath: videoPath, count: count, episode: episode, failure: failure);
    }

    void remember(MoDanmakuFailure? failure) {
      if (serial != _serial || failure == _lastFailure) return;
      _lastFailure = failure;
      notifyListeners();
    }

    bool shown() => visible == null || visible();
    bool wanted() => wants(serial) && stillCurrent() && shown();
    // 不要了：换了视频、又取过一次的不管；关了开关、不显示弹幕的写清楚
    MoDanmakuFetch? leave() {
      if (stillCurrent()) set(_enabled ? MoOnlineDanmakuState.hidden : MoOnlineDanmakuState.off);
      return null;
    }

    try {
      await _ensureLoaded();
      if (!_enabled || !shown()) return leave();
      final creds = await _readKey();
      if (creds == null) {
        set(MoOnlineDanmakuState.notConfigured);
        return null;
      }
      final ref = await _lookup(videoPath);
      if (ref == null) {
        set(_recognitionOn() ? MoOnlineDanmakuState.notRecognized : MoOnlineDanmakuState.recognitionOff);
        return null;
      }
      if (!wanted()) return leave();
      set(MoOnlineDanmakuState.loading);
      final source = await _sourceOf(creds);
      final fetch = await source.fetch(
          MoDanmakuQuery(
            subjectId: ref.subjectId,
            sort: ref.sort,
            ep: ref.ep,
            type: ref.type,
            mains: ref.mains,
            airDate: ref.airDate,
            titles: ref.titles,
            chConvert: _chConvert,
          ),
          wanted: wanted);
      if (fetch.kind == MoDanmakuFetchKind.dropped) return leave();
      debugPrint('[MoOnlineDanmaku] ${fetch.kind.name}${fetch.failure == null ? '' : ' ${fetch.failure!.name}'}'
          '${fetch.fromCache ? '（缓存）' : ''} ${fetch.comments.length} 条');
      if (!wants(serial) || !stillCurrent()) return fetch;
      remember(fetch.failure);
      switch (fetch.kind) {
        case MoDanmakuFetchKind.loaded:
          await install(fetch);
          set(MoOnlineDanmakuState.loaded, count: fetch.comments.length, episode: fetch.episode);
        case MoDanmakuFetchKind.notMatched:
          set(MoOnlineDanmakuState.notMatched);
        case MoDanmakuFetchKind.failed || MoDanmakuFetchKind.dropped:
          set(MoOnlineDanmakuState.failed, failure: fetch.failure);
      }
      return fetch;
    } catch (e) {
      debugPrint('[MoOnlineDanmaku] 取这一集出错: ${e.runtimeType}');
      remember(MoDanmakuFailure.internal);
      set(MoOnlineDanmakuState.failed, failure: MoDanmakuFailure.internal);
      return const MoDanmakuFetch.failed(MoDanmakuFailure.internal);
    }
  }

  /// 摩多认番的结果：条目号和这一集的两个编号；章节类型、整季的编号、开播时间、集名从本机存着的剧集资料里取（不发请求）。
  static Future<MoOnlineEpisodeRef?> _libraryLookup(String videoPath) async {
    final row = MoLibraryNames.instance.of(videoPath);
    if (row == null) return null;
    List<MoBgmEpisode>? eps;
    try {
      final repo = await MoLibraryRecognition.instance.repositoryFor(await MoLibraryStore.instance());
      eps = await repo.localEpisodes(row.subjectId);
    } catch (e) {
      debugPrint('[MoOnlineDanmaku] 读本机剧集资料失败: ${e.runtimeType}');
    }
    return refOf(row, eps);
  }

  /// 资料里没有这一集时不知道它是正片还是特别篇，不取，免得特别篇第 1 集放成正片第 1 集的。
  @visibleForTesting
  static MoOnlineEpisodeRef? refOf(MoRecognizedFileRow row, List<MoBgmEpisode>? eps) {
    final sort = row.episodeSort;
    final hit = eps?.where((e) => e.id == row.episodeId).firstOrNull;
    if (sort == null || hit == null) return null;
    return MoOnlineEpisodeRef(
      subjectId: row.subjectId,
      sort: sort,
      ep: hit.ep ?? row.episodeNumber,
      type: hit.type,
      mains: [for (final e in eps ?? const <MoBgmEpisode>[]) if (e.isMain) (sort: e.sort, ep: e.ep)],
      airDate: DateTime.tryParse(hit.airdate),
      titles: [hit.name, hit.nameCn],
    );
  }

  static Future<MoDanmakuCache> _cache() async =>
      MoDanmakuCache(Directory(p.join((await StorageService.getAppStorageDirectory()).path, 'moduo_danmaku_cache')));

  /// 「清除弹幕缓存」时一起清（[MoDanmakuCache.clear]）。
  static Future<void> clearCache() async => (await _cache()).clear();

  static Future<MoDanmakuSource> _directSource(MoDandanCredentials c) async =>
      MoDirectDanmakuSource(credentials: c, cache: await _cache(), client: () => MoNet.instance.client());
}
