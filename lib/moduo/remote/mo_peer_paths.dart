import 'package:flutter/foundation.dart';

/// 另一台摩多上的文件在本机的写法：`moduo://<那台的编号>/<那台上的绝对路径>`，路径一律用 `/`
/// （`moduo://0123…/D:/番剧/01.mkv`）。观看记录、追番都按它记，那台换了 IP、删了再加都对得上；播放时才换成它现在的地址。
///
/// 这里只有路径的换算和「编号 → 现在的地址」这张表，表由 [MoPeerSync] 填。底座的播放、字幕代码直接用它，不带进别的依赖。
abstract final class MoPeerPaths {
  static const String scheme = 'moduo://';

  static final Map<String, String> _baseUrls = {};
  static final Map<String, String> _names = {};

  /// 还没读出加过哪几台时等它（外框启动时由 [MoPeerSync] 设上）。
  static Future<void> Function()? ensureLoaded;

  static bool isPeerPath(String? path) =>
      path != null && path.length > scheme.length && path.substring(0, scheme.length).toLowerCase() == scheme;

  /// [locator]：`/` 开头，后面是那台上的绝对路径（[locatorOf]）。
  static String build(String sourceId, String locator) =>
      '$scheme$sourceId${locator.startsWith('/') ? locator : '/$locator'}';

  static ({String sourceId, String locator})? parse(String path) {
    if (!isPeerPath(path)) return null;
    final rest = path.substring(scheme.length);
    final cut = rest.indexOf('/');
    if (cut <= 0 || cut == rest.length - 1) return null;
    return (sourceId: rest.substring(0, cut), locator: rest.substring(cut));
  }

  /// 那台上的绝对路径（[separator] 是它的分隔符）换成 locator。
  static String locatorOf(String absolute, {String separator = r'\'}) =>
      '/${separator == r'\' ? absolute.replaceAll(r'\', '/') : absolute}';

  /// locator 换回那台上的绝对路径。Windows 的（盘符、网络共享）要写回反斜杠：`//NAS/…` 这种写法
  /// 规范化时会被当成从根开始，少掉一个斜杠。
  static String absoluteOf(String locator) {
    final v = locator.startsWith('/') ? locator.substring(1) : locator;
    return _windowsStart.hasMatch(v) ? v.replaceAll('/', r'\') : v;
  }

  static final RegExp _windowsStart = RegExp(r'^([A-Za-z]:(/|$)|//)');

  static String? baseUrlOf(String sourceId) => _baseUrls[sourceId];
  static String? nameOf(String path) {
    final at = parse(path);
    return at == null ? null : _names[at.sourceId];
  }

  static String? nameOfSource(String sourceId) => _names[sourceId];

  static void replaceAll(Map<String, ({String baseUrl, String name})> peers) {
    _baseUrls
      ..clear()
      ..addAll({for (final e in peers.entries) e.key: e.value.baseUrl});
    _names
      ..clear()
      ..addAll({for (final e in peers.entries) if (e.value.name.trim().isNotEmpty) e.key: e.value.name.trim()});
  }

  /// 播放地址；不是这种路径、或者那台已经删掉时 null。
  static String? streamUrlOf(String path) {
    final at = parse(path);
    final base = at == null ? null : _baseUrls[at.sourceId];
    if (base == null) return null;
    return '$base/api/media/local/manage/stream?path=${Uri.encodeQueryComponent(absoluteOf(at!.locator))}';
  }

  static Future<String?> streamUrlOfLoaded(String path) async {
    if (!_baseUrls.containsKey(parse(path)?.sourceId)) await ensureLoaded?.call();
    return streamUrlOf(path);
  }

  /// 那台上这个文件的地址；不是这种路径时原样返回（字幕这类按地址去找的地方用）。
  static String resolve(String path) => streamUrlOf(path) ?? path;

  @visibleForTesting
  static void debugClear() {
    _baseUrls.clear();
    _names.clear();
    ensureLoaded = null;
  }
}
