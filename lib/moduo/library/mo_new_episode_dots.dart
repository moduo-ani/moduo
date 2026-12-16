import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 媒体库中栏的红点（代替原来的「新 N」）：这部番有订阅、订阅拿到了新的一集、这一集已经下载完成
/// 并入了库，才冒红点。别的途径进库的新集（WebDAV、SMB、本机文件夹里别处放进来的、手动加的下载任务、扫描发现的）都不冒。
///
/// 在媒体库里点开这部番（右栏显示它的番剧页）时消失；之后再有订阅的新一集下完入库再出现。不按看没看过算。存在设置里，
/// 重开摩多还在。
class MoNewEpisodeDots extends ChangeNotifier {
  MoNewEpisodeDots({Future<SharedPreferences> Function()? prefs}) : _prefs = prefs ?? SharedPreferences.getInstance;

  static MoNewEpisodeDots? _instance;
  static MoNewEpisodeDots get instance => _instance ??= MoNewEpisodeDots();
  @visibleForTesting
  static set debugInstance(MoNewEpisodeDots? v) => _instance = v;

  static const String prefsKey = 'moduo_library_new_dots';

  final Future<SharedPreferences> Function() _prefs;
  Set<int> _subjects = {};
  Future<void>? _loading;

  /// 有红点的番（条目 id）。
  Set<int> get subjects => Set.unmodifiable(_subjects);
  bool has(int subjectId) => _subjects.contains(subjectId);

  /// 读一次（外框启动时、第一次用到时）。
  Future<void> load() => _loading ??= () async {
        try {
          final list = (await _prefs()).getStringList(prefsKey) ?? const <String>[];
          final read = {for (final s in list) if (int.tryParse(s) case final id?) id};
          if (read.isNotEmpty || _subjects.isNotEmpty) {
            _subjects = {..._subjects, ...read};
            notifyListeners();
          }
        } catch (_) {}
      }();

  /// 订阅的新一集下完入了库：这部番冒红点。
  Future<void> mark(int subjectId) async {
    await load();
    if (!_subjects.add(subjectId)) return;
    debugPrint('[MoNewEpisodeDots] 冒红点 $subjectId');
    notifyListeners();
    await _save();
  }

  /// 在媒体库里点开了这部番：红点消失。
  Future<void> clear(int subjectId) async {
    await load();
    if (!_subjects.remove(subjectId)) return;
    debugPrint('[MoNewEpisodeDots] 红点消失 $subjectId');
    notifyListeners();
    await _save();
  }

  Future<void> _save() async {
    try {
      await (await _prefs()).setStringList(prefsKey, [for (final id in _subjects) '$id']);
    } catch (_) {}
  }
}
