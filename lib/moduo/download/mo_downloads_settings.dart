import 'dart:convert';

import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 一条「路径对应」：qBittorrent 那台机器上的保存路径前缀 → 摩多的来源和目录。
class MoPathMapping {
  const MoPathMapping({required this.qbitPrefix, required this.source, required this.relPath});

  /// qBittorrent 报的路径前缀，比如 `/downloads/连载中.做种`、`D:\Downloads`。
  final String qbitPrefix;
  final MoSourceRef source;

  /// 摩多来源里对应的目录（相对路径，空串是来源根目录）。
  final String relPath;

  Map<String, Object?> toJson() => {
        'qbit': qbitPrefix,
        'kind': source.kind.name,
        'id': source.id,
        'label': source.label,
        'rel': relPath,
      };

  static MoPathMapping? fromJson(Object? j) {
    if (j is! Map) return null;
    final kind = MoSourceKind.tryParse((j['kind'] as String?) ?? '');
    final id = j['id'] as String?;
    final qbit = j['qbit'] as String?;
    if (kind == null || id == null || qbit == null) return null;
    return MoPathMapping(
      qbitPrefix: qbit,
      source: MoSourceRef(kind, id, label: (j['label'] as String?) ?? ''),
      relPath: (j['rel'] as String?) ?? '',
    );
  }

  /// 规范成比较用的写法：反斜杠换成 `/`，连着的 `/` 并成一个（网络路径开头的 `//` 留着），去掉末尾的 `/`；
  /// Windows 路径（`D:/`、网络路径 `//server/share`）照 Windows 的规矩不分大小写。
  static String norm(String path) {
    final p = _slashes(path);
    return _isWindows(p) ? p.toLowerCase() : p;
  }

  static String _slashes(String path) {
    var p = path.trim().replaceAll('\\', '/');
    final unc = p.startsWith('//');
    p = (unc ? '//' : '') + p.substring(unc ? 2 : 0).replaceAll(RegExp('/{2,}'), '/');
    while (p.length > 1 && p.endsWith('/') && p != '//') {
      p = p.substring(0, p.length - 1);
    }
    return p;
  }

  static bool _isWindows(String p) => RegExp(r'^[A-Za-z]:').hasMatch(p) || p.startsWith('//');

  /// [qbitPath] 在这条对应下面时，返回摩多里的相对路径；不在时 null。
  String? map(String qbitPath) {
    final prefix = norm(qbitPrefix);
    final full = norm(qbitPath);
    final windows = _isWindows(prefix);
    // 后半段用原来的大小写（斜杠照 norm 规范，长度和 full 一样）。
    final original = _slashes(qbitPath);
    String rest;
    if (full == prefix) {
      rest = '';
    } else if (full.startsWith(prefix == '/' ? '/' : '$prefix/')) {
      // 大小写不敏感比较时，后半段用原来的写法。
      final cut = prefix == '/' ? 1 : prefix.length + 1;
      rest = windows ? original.substring(cut) : full.substring(cut);
      while (rest.endsWith('/')) {
        rest = rest.substring(0, rest.length - 1);
      }
    } else {
      return null;
    }
    if (rest.isEmpty) return relPath;
    return relPath.isEmpty ? rest : '$relPath/$rest';
  }
}

/// 连 qBittorrent 用的地址和账号。
class MoQbitEndpoint {
  const MoQbitEndpoint({required this.url, required this.username, required this.password});
  final Uri url;
  final String username;

  /// 每次登录时取，不缓存。
  final Future<String> Function() password;

  /// 地址是不是这台电脑（localhost、127.0.0.1、::1）。
  bool get isLocal => moIsLocalHost(url.host);
}

bool moIsLocalHost(String host) {
  final h = host.toLowerCase();
  return h == 'localhost' || h == '127.0.0.1' || h == '::1' || h == '[::1]';
}

/// 连接从哪来。现在只有「用户在设置里填的」一种（[MoManualQbitSource]）；下一步的
/// 托管模式（摩多自己启动一个只听本机的 qBittorrent，密码随机生成）会再加一种。
abstract class MoQbitConnectionSource {
  /// `manual` / 以后的 `managed`。
  String get kind;

  /// 用户能不能在设置里改地址和账号。
  bool get editable;

  /// 现在的连接；没设置时 null。
  Future<MoQbitEndpoint?> endpoint();
}

/// 用户在设置 › 下载器里填的连接。
class MoManualQbitSource implements MoQbitConnectionSource {
  const MoManualQbitSource(this.settings);
  final MoDownloadsSettings settings;

  @override
  String get kind => 'manual';

  @override
  bool get editable => true;

  @override
  Future<MoQbitEndpoint?> endpoint() async {
    final url = await settings.url();
    final uri = Uri.tryParse(url);
    if (url.isEmpty || uri == null || !uri.hasScheme) return null;
    return MoQbitEndpoint(url: uri, username: await settings.username(), password: settings.password);
  }
}

/// qBittorrent 在本机时的「原样对应」：路径在摩多已有的本机来源（媒体库文件夹）里面，就对到
/// 那个来源和里面的相对路径；不在就对到同名的本机文件夹（这时它多半不在扫描范围里，
/// 界面上会提示去勾选）。
MoPathMapping moLocalIdentityMapping(String qbitPath, Iterable<MoSourceRef> localSources) {
  var path = qbitPath.replaceAll(r'\', '/');
  while (path.length > 3 && path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  final lower = path.toLowerCase();
  for (final s in localSources) {
    var id = s.id.replaceAll(r'\', '/');
    while (id.length > 3 && id.endsWith('/')) {
      id = id.substring(0, id.length - 1);
    }
    final lid = id.toLowerCase();
    if (lower == lid) return MoPathMapping(qbitPrefix: qbitPath, source: s, relPath: '');
    if (lower.startsWith('$lid/')) {
      return MoPathMapping(qbitPrefix: qbitPath, source: s, relPath: path.substring(id.length + 1));
    }
  }
  final name = path.split('/').where((p) => p.isNotEmpty).lastOrNull ?? path;
  return MoPathMapping(qbitPrefix: qbitPath, source: MoSourceRef(MoSourceKind.local, path, label: name), relPath: '');
}

/// 下载器在这台电脑上时，每个本机扫描目录的「原样对应」：qBittorrent 报的路径就是本机路径。
/// 只在内存里用，不写进设置。
List<MoPathMapping> moLocalRootMappings(Iterable<MoScanRoot> roots) => [
      for (final r in roots)
        if (r.source.kind == MoSourceKind.local)
          MoPathMapping(
            qbitPrefix: r.relPath.isEmpty ? r.source.id : '${r.source.id}/${r.relPath}',
            source: MoSourceRef(r.source.kind, r.source.id,
                label: r.source.id.replaceAll(r'\', '/').split('/').where((p) => p.isNotEmpty).lastOrNull ?? r.source.id),
            relPath: r.relPath,
          ),
    ];

/// 番名 → 能当 Windows 文件夹名的名字（下载-按番剧分文件夹）：Windows 不允许的字符（\ / : * ? " < > | 和控制字符）
/// 换成空格、连续空白并成一个；去掉开头的点和空格（「.」开头的文件夹扫描时会跳过）、结尾的点和空格；保留名（CON、PRN、
/// AUX、NUL、COM1～9、LPT1～9，带不带扩展名都算）前面加「_」；最长 [maxSeriesFolderLength] 个字；处理完是空的用
/// 「bgm-条目号」。
const int maxSeriesFolderLength = 80;

String moSeriesFolderName(String name, int subjectId) {
  var s = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F\x7F]'), ' ');
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  final runes = s.runes.toList();
  if (runes.length > maxSeriesFolderLength) s = String.fromCharCodes(runes.take(maxSeriesFolderLength));
  s = s.replaceAll(RegExp(r'^[. ]+'), '').replaceAll(RegExp(r'[. ]+$'), '');
  if (s.isEmpty) return 'bgm-$subjectId';
  final stem = s.split('.').first.trim().toUpperCase();
  if (RegExp(r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$').hasMatch(stem)) s = '_$s';
  return s;
}

/// 保存位置后面接一层文件夹：看保存位置自己用的是哪种分隔符（下载器可能在 Linux 上，路径是「/downloads」）。
String moJoinSavePath(String base, String folder) {
  final b = base.replaceAll(RegExp(r'[\\/]+$'), '');
  final sep = b.contains('\\') ? '\\' : (b.contains('/') ? '/' : '\\');
  return b.isEmpty ? '$sep$folder' : '$b$sep$folder';
}

/// 下载器的设置：地址、用户名、分类、保存位置、路径对应在偏好文件里；
/// 密码只进 [MoSecretStore]（DPAPI）。会话 Cookie 不存。
class MoDownloadsSettings {
  MoDownloadsSettings({MoSecretStore? secrets}) : _secrets = secrets;

  final MoSecretStore? _secrets;
  MoSecretStore get secrets => _secrets ?? MoSecretStore.instance;

  static const urlKey = 'moduo_qbit_url';
  static const usernameKey = 'moduo_qbit_username';
  static const categoryKey = 'moduo_qbit_category';
  static const savePathKey = 'moduo_qbit_save_path';
  static const sequentialKey = 'moduo_qbit_sequential';
  static const mappingsKey = 'moduo_qbit_path_mappings';
  static const handledKey = 'moduo_qbit_imported';
  static const autoMappedKey = 'moduo_qbit_auto_mapped';

  /// 按番剧分文件夹（下载-按番剧分文件夹）：开关，默认开。
  static const seriesFoldersKey = 'moduo_qbit_series_folders';

  /// 条目 → 文件夹名（JSON，`{"568244": "药屋少女的呢喃 第三季"}`）。第一次用到时定下，以后番名变了也不换。
  static const seriesFolderNamesKey = 'moduo_qbit_series_folder_names';
  static const passwordSecret = 'qbittorrent.password';

  /// 摩多加的任务默认放进的分类。
  static const defaultCategory = 'moduo';

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<String> url() async => (await _prefs).getString(urlKey) ?? '';
  Future<String> username() async => (await _prefs).getString(usernameKey) ?? '';
  Future<String> category() async => (await _prefs).getString(categoryKey) ?? defaultCategory;
  Future<String> savePath() async => (await _prefs).getString(savePathKey) ?? '';
  Future<bool> sequential() async => (await _prefs).getBool(sequentialKey) ?? false;

  Future<String> password() async {
    if (!secrets.isAvailable) return '';
    return await secrets.read(passwordSecret) ?? '';
  }

  Future<bool> get configured async => (await url()).isNotEmpty;

  /// 保存连接。密码写不进凭据存储时抛出（不退回明文）。
  Future<void> saveConnection({required String url, required String username, required String password}) async {
    final prefs = await _prefs;
    if (password.isNotEmpty) {
      if (!secrets.isAvailable) throw StateError('凭据存储不可用，密码没有保存');
      await secrets.write(passwordSecret, password);
    } else {
      if (secrets.isAvailable) await secrets.delete(passwordSecret);
    }
    await prefs.setString(urlKey, url.trim());
    await prefs.setString(usernameKey, username.trim());
  }

  /// 断开：地址、用户名、密码都删掉（任务设置和路径对应留着）。
  Future<void> forgetConnection() async {
    final prefs = await _prefs;
    await prefs.remove(urlKey);
    await prefs.remove(usernameKey);
    if (secrets.isAvailable) await secrets.delete(passwordSecret);
  }

  Future<void> setCategory(String v) async => (await _prefs).setString(categoryKey, v.trim());
  Future<void> setSavePath(String v) async => (await _prefs).setString(savePathKey, v.trim());
  Future<void> setSequential(bool v) async => (await _prefs).setBool(sequentialKey, v);

  Future<List<MoPathMapping>> mappings() async {
    final raw = (await _prefs).getString(mappingsKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      return [
        for (final j in jsonDecode(raw) as List)
          if (MoPathMapping.fromJson(j) case final m?) m,
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> setMappings(List<MoPathMapping> list) async =>
      (await _prefs).setString(mappingsKey, jsonEncode([for (final m in list) m.toJson()]));

  /// 自动加过「原样对应」的本机路径（规范写法）。
  Future<Set<String>> autoMapped() async => ((await _prefs).getStringList(autoMappedKey) ?? const []).toSet();

  Future<void> markAutoMapped(String normalizedPath) async {
    final prefs = await _prefs;
    final list = prefs.getStringList(autoMappedKey) ?? <String>[];
    if (!list.contains(normalizedPath)) await prefs.setStringList(autoMappedKey, [...list, normalizedPath]);
  }

  Future<bool> seriesFolders() async => (await _prefs).getBool(seriesFoldersKey) ?? true;
  Future<void> setSeriesFolders(bool v) async => (await _prefs).setBool(seriesFoldersKey, v);

  Future<Map<String, String>> _seriesNames() async {
    final raw = (await _prefs).getString(seriesFolderNamesKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      return {for (final e in (jsonDecode(raw) as Map).entries) '${e.key}': '${e.value}'};
    } catch (_) {
      return {};
    }
  }

  /// 这个条目的文件夹名：记过就用记下的（番名后来变了也不换）；没记过时按 [name] 定一个（[moSeriesFolderName]），
  /// 和别的条目已经用的重名（不分大小写）时后面加「 (条目号)」分开。[remember] 为 false 时只算不记（对话框里预览用）。
  Future<String> seriesFolderFor(int subjectId, String name, {bool remember = true}) async {
    final names = await _seriesNames();
    final hit = names['$subjectId'];
    if (hit != null && hit.isNotEmpty) return hit;
    var folder = moSeriesFolderName(name, subjectId);
    final taken = {for (final e in names.entries) if (e.key != '$subjectId') e.value.toLowerCase()};
    if (taken.contains(folder.toLowerCase())) folder = '$folder ($subjectId)';
    if (remember) {
      names['$subjectId'] = folder;
      await (await _prefs).setString(seriesFolderNamesKey, jsonEncode(names));
    }
    return folder;
  }

  /// 处理过入库的任务（`hash|完成时间`），重启后不重复入库。只留最近 500 条。
  Future<Set<String>> handled() async => ((await _prefs).getStringList(handledKey) ?? const []).toSet();

  Future<void> markHandled(String key) async {
    final prefs = await _prefs;
    final list = prefs.getStringList(handledKey) ?? <String>[];
    if (list.contains(key)) return;
    list.add(key);
    await prefs.setStringList(handledKey, list.length > 500 ? list.sublist(list.length - 500) : list);
  }

  Future<void> unmarkHandled(String key) async {
    final prefs = await _prefs;
    final list = prefs.getStringList(handledKey) ?? const <String>[];
    if (list.contains(key)) await prefs.setStringList(handledKey, [for (final k in list) if (k != key) k]);
  }
}
