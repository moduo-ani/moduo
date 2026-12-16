import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/library/mo_library_nfo.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// 片库记录第三步「写」（可选，每个片库一个开关，默认关）：给认出的番剧文件夹写一个 `tvshow.nfo`（Kodi 格式），
/// Jellyfin、Kodi、Plex、Infuse 这些能读。
///
/// 规矩：
/// - 只写本机文件夹。WebDAV、SMB 的连接现在只会列目录、读文件，没有写的接口。
/// - 只写 `tvshow.nfo` 这一个文件，不写每集的 NFO；文件夹里已有的文件不改、不挪、不改名。做种的文件夹也只多这一个文件。
/// - 文件夹里已经有别的程序写的 `tvshow.nfo`（没有 [moModuoNfoMark] 那一行）就不动它。摩多写的照现在的识别结果更新，
///   内容没变就不写。
/// - 先写到同一个文件夹里的临时文件，再改名盖上去。
/// - 写不成不报错、不弹窗：记下几个没写成，下次扫描（识别跑完）再试；设置里那一行写出来。
/// - 摩多写的 NFO 读的时候不当识别依据（扫描器 `_noteNfo`）：它就是摩多自己的识别结果，拿回来当依据会让「撤销改正」
///   退不回自动识别。
///
/// 什么时候写：打开开关时马上写一遍；之后每次识别跑完（扫描后、改正后）写一遍。关掉开关时已经写的留着。
class MoNfoWriter extends ChangeNotifier {
  MoNfoWriter({
    Future<MoLibraryStore> Function()? store,
    Future<SharedPreferences> Function()? prefs,
    DateTime Function()? clock,
  })  : _storeOf = store ?? MoLibraryStore.instance,
        _prefsOf = prefs ?? SharedPreferences.getInstance,
        _clock = clock ?? DateTime.now;

  static final MoNfoWriter instance = MoNfoWriter();

  /// 开着写入的片库（[MoSourceRef.key]）。
  static const String enabledKey = 'moduo_nfo_write_sources';

  /// 每个片库上一遍写的结果（JSON：key → [MoNfoWriteStatus]）。
  static const String statusKey = 'moduo_nfo_write_status';

  final Future<MoLibraryStore> Function() _storeOf;
  final Future<SharedPreferences> Function() _prefsOf;
  final DateTime Function() _clock;

  Set<String> _enabled = <String>{};
  Map<String, MoNfoWriteStatus> _status = <String, MoNfoWriteStatus>{};
  bool _loaded = false;
  Future<void>? _running;
  bool _again = false;
  final Set<String> _busy = <String>{};

  bool get loaded => _loaded;
  bool isEnabled(MoSourceRef source) => _enabled.contains(source.key);
  MoNfoWriteStatus? statusOf(MoSourceRef source) => _status[source.key];

  /// 这个片库正在写（打开开关后那一遍、识别跑完后那一遍）。
  bool isBusy(MoSourceRef source) => _busy.contains(source.key);

  /// 能不能写：只有本机文件夹。
  static bool supports(MoSourceRef source) => source.kind == MoSourceKind.local;

  Future<void> load() async {
    if (_loaded) return;
    try {
      final prefs = await _prefsOf();
      _enabled = (prefs.getStringList(enabledKey) ?? const <String>[]).toSet();
      final raw = prefs.getString(statusKey);
      if (raw != null) {
        final j = jsonDecode(raw);
        if (j is Map) {
          _status = {
            for (final e in j.entries)
              if (e.value is Map) '${e.key}': MoNfoWriteStatus.fromJson((e.value as Map).cast<String, Object?>()),
          };
        }
      }
    } catch (e) {
      debugPrint('[MoNfoWriter] 读设置失败: ${e.runtimeType}');
    }
    _loaded = true;
    notifyListeners();
  }

  MoLibraryRecognition? _recognition;
  bool _recognitionWasRunning = false;

  /// 外框启动时调一次：识别每跑完一遍，写一遍。
  Future<void> attach([MoLibraryRecognition? recognition]) async {
    await load();
    final r = recognition ?? MoLibraryRecognition.instance;
    if (identical(_recognition, r)) return;
    _recognition = r;
    _recognitionWasRunning = r.isRunning;
    r.addListener(() {
      final running = r.isRunning;
      if (_recognitionWasRunning && !running && _enabled.isNotEmpty) unawaited(run());
      _recognitionWasRunning = running;
    });
  }

  /// 打开 / 关掉一个片库的写入。打开时马上写一遍。
  Future<void> setEnabled(MoSourceRef source, bool on) async {
    if (!supports(source)) return;
    await load();
    on ? _enabled.add(source.key) : _enabled.remove(source.key);
    notifyListeners();
    try {
      await (await _prefsOf()).setStringList(enabledKey, _enabled.toList()..sort());
    } catch (_) {}
    if (on) await run(only: source);
  }

  /// 给开着的片库（[only]：只这一个）写一遍。正在写时排到它后面再来一遍。
  Future<void> run({MoSourceRef? only}) async {
    await load();
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    final future = _runAll(only);
    _running = future;
    try {
      await future;
    } finally {
      _running = null;
    }
    if (_again) {
      _again = false;
      await run();
    }
  }

  Future<void> _runAll(MoSourceRef? only) async {
    final MoLibraryStore store;
    final Map<String, MoStoredGroup> stored;
    try {
      store = await _storeOf();
      stored = await store.storedGroups();
    } catch (e) {
      debugPrint('[MoNfoWriter] 读识别结果失败: ${e.runtimeType}');
      return;
    }
    final bySource = <String, List<MoStoredGroup>>{};
    final sources = <String, MoSourceRef>{};
    for (final g in stored.values) {
      bySource.putIfAbsent(g.source.key, () => []).add(g);
      sources[g.source.key] = g.source;
    }
    for (final key in _enabled.toList()) {
      if (only != null && only.key != key) continue;
      final source = sources[key] ?? _sourceOfKey(key);
      if (source == null || !supports(source)) continue;
      _busy.add(key);
      notifyListeners();
      try {
        _status[key] = await _writeSource(store, source, bySource[key] ?? const <MoStoredGroup>[]);
      } finally {
        _busy.remove(key);
      }
      notifyListeners();
    }
    try {
      await (await _prefsOf()).setString(statusKey, jsonEncode({for (final e in _status.entries) e.key: e.value.toJson()}));
    } catch (_) {}
  }

  static MoSourceRef? _sourceOfKey(String key) {
    final i = key.indexOf('|');
    if (i <= 0) return null;
    final kind = MoSourceKind.tryParse(key.substring(0, i));
    return kind == null ? null : MoSourceRef(kind, key.substring(i + 1));
  }

  Future<MoNfoWriteStatus> _writeSource(MoLibraryStore store, MoSourceRef source, List<MoStoredGroup> groups) async {
    var written = 0, kept = 0, foreign = 0, failed = 0;
    String? lastError;
    for (final g in groups) {
      final id = g.subjectId;
      if (id == null || (g.state != MoRecState.auto && g.state != MoRecState.manual)) continue;
      // 片库最上面那一层（文件直接放在片库文件夹里）不写；一个文件夹混放几部番拆开的组（键里有 `//`）不写：
      // 那个文件夹说的是哪一部不知道。
      if (g.groupDir.isEmpty || g.groupDir.contains('//')) continue;
      final dir = p.joinAll([source.id, ...g.groupDir.split('/').where((s) => s.isNotEmpty)]);
      if (!p.isWithin(source.id, dir)) continue;
      MoBgmSubject? subject;
      try {
        subject = await store.cachedSubject(id);
      } catch (_) {}
      final content = moTvShowNfoContent(
        bangumiId: id,
        title: subject?.displayName ?? g.title,
        originalTitle: subject?.name,
        date: subject?.date,
      );
      final r = await moWriteTvShowNfo(dir, content);
      switch (r.outcome) {
        case MoNfoWriteOutcome.written:
          written++;
        case MoNfoWriteOutcome.unchanged:
          kept++;
        case MoNfoWriteOutcome.foreign:
          foreign++;
        case MoNfoWriteOutcome.noFolder:
          break;
        case MoNfoWriteOutcome.failed:
          failed++;
          lastError = r.error;
      }
    }
    debugPrint('[MoNfoWriter] ${source.kind.name}: 写了 $written，没变 $kept，别的程序的 $foreign，没写成 $failed');
    return MoNfoWriteStatus(
        written: written + kept, foreign: foreign, failed: failed, error: lastError, at: _clock());
  }

  @visibleForTesting
  void debugReset() {
    _enabled = <String>{};
    _status = <String, MoNfoWriteStatus>{};
    _loaded = false;
    _running = null;
    _again = false;
    _busy.clear();
  }
}

/// 一个片库上一遍写的结果（设置里那一行）。
@immutable
class MoNfoWriteStatus {
  const MoNfoWriteStatus({required this.written, required this.foreign, required this.failed, this.error, required this.at});

  /// 有摩多写的、内容是最新的 `tvshow.nfo` 的文件夹（这一遍写的加上本来就是最新的）。
  final int written;

  /// 已经有别的程序写的 `tvshow.nfo`、没动的文件夹。
  final int foreign;

  /// 没写成的（下次再试）。
  final int failed;

  /// 最后一个没写成的原因（诊断用，不上界面）。
  final String? error;
  final DateTime at;

  factory MoNfoWriteStatus.fromJson(Map<String, Object?> j) => MoNfoWriteStatus(
        written: (j['written'] as num?)?.toInt() ?? 0,
        foreign: (j['foreign'] as num?)?.toInt() ?? 0,
        failed: (j['failed'] as num?)?.toInt() ?? 0,
        error: j['error'] as String?,
        at: DateTime.fromMillisecondsSinceEpoch((j['at'] as num?)?.toInt() ?? 0),
      );

  Map<String, Object?> toJson() => {
        'written': written,
        'foreign': foreign,
        'failed': failed,
        if (error != null) 'error': error,
        'at': at.millisecondsSinceEpoch,
      };
}

/// 写进 `tvshow.nfo` 的内容（Kodi 格式）。Bangumi 号两种写法都写（`<bangumiid>` 和 `<uniqueid type="bangumi">`，
/// Jellyfin、Emby、Plex、Infuse 认的不一样）；知道 TMDB 号时再带上（现在摩多不知道，摩多服务有了对应以后传进来）。
String moTvShowNfoContent({
  required int bangumiId,
  String? title,
  String? originalTitle,
  String? date,
  int? tmdbId,
}) {
  final b = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n')
    ..write('<!-- $moModuoNfoMark. Delete this line and Moduo will leave this file alone. -->\n')
    ..write('<tvshow>\n');
  void tag(String name, String? value) {
    final v = value?.trim() ?? '';
    if (v.isNotEmpty) b.write('  <$name>${_escape(v)}</$name>\n');
  }

  tag('title', title);
  if ((originalTitle ?? '').trim() != (title ?? '').trim()) tag('originaltitle', originalTitle);
  final d = date?.trim() ?? '';
  final ymd = RegExp(r'^(\d{4})-\d{2}-\d{2}$').firstMatch(d);
  if (ymd != null) {
    tag('year', ymd.group(1));
    tag('premiered', d);
  }
  b
    ..write('  <bangumiid>$bangumiId</bangumiid>\n')
    ..write('  <uniqueid type="bangumi" default="true">$bangumiId</uniqueid>\n');
  if (tmdbId != null && tmdbId > 0) {
    b
      ..write('  <tmdbid>$tmdbId</tmdbid>\n')
      ..write('  <uniqueid type="tmdb">$tmdbId</uniqueid>\n');
  }
  b.write('</tvshow>\n');
  return b.toString();
}

String _escape(String s) =>
    s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

/// [moWriteTvShowNfo] 的结果。
enum MoNfoWriteOutcome {
  written,
  unchanged,

  /// 已经有别的程序写的，没动。
  foreign,

  /// 文件夹不在了（搬走、删了，记录还没跟上）。
  noFolder,

  /// 没写成（下次再试）。
  failed,
}

/// 往文件夹 [dir] 写 `tvshow.nfo`：先写同一个文件夹里的临时文件，再改名盖上去。已经有别的程序写的不动；摩多写的
/// 内容一样时不写。只碰 `tvshow.nfo` 和自己的临时文件。
Future<({MoNfoWriteOutcome outcome, String? error})> moWriteTvShowNfo(String dir, String content) async {
  final folder = Directory(dir);
  final File target = File(p.join(dir, moTvShowNfoName));
  final File temp = File(p.join(dir, '.$moTvShowNfoName.moduo-tmp'));
  try {
    if (!await folder.exists()) return (outcome: MoNfoWriteOutcome.noFolder, error: null);
    final bytes = utf8.encode(content);
    if (await target.exists()) {
      final length = await target.length();
      if (length > moNfoMaxBytes) return (outcome: MoNfoWriteOutcome.foreign, error: null);
      final old = await target.readAsBytes();
      if (!moIsModuoNfo(old)) return (outcome: MoNfoWriteOutcome.foreign, error: null);
      if (listEquals(old, bytes)) return (outcome: MoNfoWriteOutcome.unchanged, error: null);
    }
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(target.path);
    return (outcome: MoNfoWriteOutcome.written, error: null);
  } catch (e) {
    try {
      if (await temp.exists()) await temp.delete();
    } catch (_) {}
    return (
        outcome: MoNfoWriteOutcome.failed,
        error: e is FileSystemException ? (e.osError?.message ?? e.message) : '${e.runtimeType}');
  }
}
