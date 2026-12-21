import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart' show moPeerSourceLabel;
import 'package:nipaplay/moduo/remote/mo_peer_paths.dart';
import 'package:nipaplay/services/smb_service.dart';
import 'package:nipaplay/services/webdav_service.dart';

/// 来源在界面上的名字，只有这一套写法：
///
/// - 起过名的只写名字；
/// - 没起名的写「位置 · 文件夹」。位置：本机文件夹（含映射的盘符）是「本机」，`\\电脑名\…` 是电脑名，WebDAV 和 SMB
///   是主机（不写 `http://`、端口和用户名）。没有文件夹（地址就是根目录）时只写位置。
///
/// WebDAV 没起名时，以前存的名字是自动拼的「主机@登录用户名」，这种也算没起名。名字每次照连接现在的样子算，不用存着的。
abstract final class MoSourceName {
  static const String here = '本机';
  static const String _gap = ' · ';

  /// 名字。
  static String of(MoSourceRef s) => switch (s.kind) {
        MoSourceKind.local => local(s.id),
        MoSourceKind.webdav => _ofWebDav(s, webdav, 'WebDAV'),
        MoSourceKind.smb => _ofSmb(s, (c) => smb(c, smbFolders[c.id] ?? const []), 'SMB'),
        MoSourceKind.moduo => _ofPeer(s),
      };

  /// 大纲里来源那一行：本机文件夹只写文件夹的名字。
  static String outline(MoSourceRef s) => s.kind == MoSourceKind.local ? _join(_unc(s.id), _last(_parts(s.id))) : of(s);

  /// 地方小时写的：起过的名字，没起名时只写位置。
  static String short(MoSourceRef s) => switch (s.kind) {
        MoSourceKind.local => localPlace(s.id),
        MoSourceKind.webdav => _ofWebDav(s, webdavShort, 'WebDAV'),
        MoSourceKind.smb => _ofSmb(s, smbShort, 'SMB'),
        MoSourceKind.moduo => _ofPeer(s),
      };

  /// 在哪儿：悬停里写的完整路径或地址，没有时是空的。登录用户名、密码、令牌一律不写。
  static String where(MoSourceRef s) {
    switch (s.kind) {
      case MoSourceKind.local:
        final path = s.id.trim().replaceAll('/', r'\').replaceAll(RegExp(r'\\+$'), '');
        return path.endsWith(':') ? '$path\\' : path;
      case MoSourceKind.webdav:
        for (final c in _webdavs()) {
          if (c.id == s.id) return webdavWhere(c);
        }
        return cleanAddress(s.address);
      case MoSourceKind.smb:
        for (final c in _smbs()) {
          if (c.id == s.id) return smbWhere(c, smbFolders[c.id] ?? const []);
        }
        return cleanAddress(s.address);
      case MoSourceKind.moduo:
        return cleanAddress(MoPeerPaths.baseUrlOf(s.id) ?? s.address).replaceFirst(RegExp(r'^https?://'), '');
    }
  }

  static String webdavWhere(WebDAVConnection c) => cleanAddress(c.url.trim().isNotEmpty ? c.url : c.wanUrl);

  static String smbWhere(SMBConnection c, [List<String> folders = const []]) {
    final port = c.host.trim().isNotEmpty ? c.port : c.wanPort;
    return ['smb://${_smbHost(c)}${port == 445 ? '' : ':$port'}', if (folders.length == 1) ..._parts('/${folders.single}')].join('/');
  }

  /// 几个来源一起列在悬停里时一行写的：本机文件夹写完整路径，别的写名字。
  static String line(MoSourceRef s) => s.kind == MoSourceKind.local ? where(s) : of(s);

  /// 能写到界面上的地址：去掉 `用户名:密码@` 和问号后面的。
  static String cleanAddress(String url) =>
      url.trim().replaceFirst(RegExp(r'[?#].*$'), '').replaceFirstMapped(RegExp(r'^([A-Za-z][A-Za-z0-9+.\-]*://)?[^/]*@'), (m) => m[1] ?? '');

  // ---------------------------------------------------------------- 本机

  static String local(String path) => _join(localPlace(path), _last(_parts(path)));

  /// 「本机」或者 `\\电脑名\…` 的电脑名。
  static String localPlace(String path) => _unc(path) ?? here;

  static final RegExp _uncStart = RegExp(r'^[\\/]{2}([^\\/?.][^\\/]*)');
  static String? _unc(String path) => _uncStart.firstMatch(path.trim())?.group(1);

  static List<String> _parts(String path) {
    final parts = path.trim().split(RegExp(r'[\\/]+')).where((p) => p.isNotEmpty).toList();
    return _unc(path) == null ? parts : parts.sublist(1);
  }

  // ---------------------------------------------------------------- WebDAV

  /// [among]：别的连接（默认现在存着的）。同一台主机的两个地址只有端口不同、文件夹也同名时才写端口。
  static String webdav(WebDAVConnection c, {Iterable<WebDAVConnection>? among}) {
    if (webdavNamed(c)) return c.name.trim();
    final a = _webdavAddress(c);
    final folder = _last(a.folders);
    final clash = (among ?? WebDAVService.instance.connections).any((o) {
      if (o.id == c.id || webdavNamed(o)) return false;
      final b = _webdavAddress(o);
      return b.host == a.host && b.port != a.port && _last(b.folders) == folder;
    });
    return _join(clash ? '${a.host}:${a.port}' : a.host, folder);
  }

  static String webdavShort(WebDAVConnection c) => webdavNamed(c) ? c.name.trim() : _webdavAddress(c).host;

  /// 用户起过名字的。留空存下的、自动拼的都不算。
  static bool webdavNamed(WebDAVConnection c) {
    final name = c.name.trim();
    if (name.isEmpty) return false;
    final user = c.username.trim();
    for (final url in [c.url, c.wanUrl]) {
      if (url.trim().isEmpty) continue;
      final a = _address(url);
      if (name == a.host || name == '${a.host}@$user') return false;
      if (name.replaceFirst(_again, '') == _auto(a)) return false;
    }
    return true;
  }

  /// 没填名字时存的：地址的主机、端口和文件夹。连接是按名字去重的，两条名字一样后一条会顶掉前一条，
  /// 所以 [among] 里有一样的就在后面加编号。界面上不写它（见 [webdav]）。
  static String webdavAutoName(WebDAVConnection c, {Iterable<WebDAVConnection>? among}) {
    final base = _auto(_webdavAddress(c));
    final taken = {for (final o in among ?? WebDAVService.instance.connections) if (o.id != c.id) o.name.trim()};
    var name = base;
    for (var i = 2; taken.contains(name); i++) {
      name = '$base ($i)';
    }
    return name;
  }

  /// 对话框存之前：名称留空时补上存的名字。原来就是自动拼的、地址没换的照旧，老的观看记录里可能按它记着路径。
  static WebDAVConnection webdavNameToSave(WebDAVConnection c, {WebDAVConnection? was}) {
    if (c.name.trim().isNotEmpty) return c;
    if (was != null && was.name.trim().isNotEmpty) {
      final kept = c.copyWith(name: was.name);
      if (!webdavNamed(was) && !webdavNamed(kept)) return kept;
    }
    return c.copyWith(name: webdavAutoName(c));
  }

  static final RegExp _again = RegExp(r' \(\d+\)$');

  static String _auto(({String host, int port, List<String> folders}) a) =>
      [a.port == 80 || a.port == 443 ? a.host : '${a.host}:${a.port}', ...a.folders].join(_gap);

  static ({String host, int port, List<String> folders}) _webdavAddress(WebDAVConnection c) =>
      _address(c.url.trim().isNotEmpty ? c.url : c.wanUrl);

  static ({String host, int port, List<String> folders}) _address(String url) {
    var v = cleanAddress(url);   // 密码里有 @ 时，不先去掉会把主机认错
    if (!v.contains('://')) v = 'http://$v';
    final uri = Uri.tryParse(v);
    if (uri == null || uri.host.isEmpty) return (host: cleanAddress(url), port: 0, folders: const []);
    List<String> folders;
    try {
      folders = [for (final s in uri.pathSegments) if (s.isNotEmpty) s];
    } catch (_) {
      folders = [for (final s in uri.path.split('/')) if (s.isNotEmpty) s];   // 百分号写坏了，照原样
    }
    return (host: uri.host, port: uri.port, folders: folders);
  }

  static String _ofWebDav(MoSourceRef s, String Function(WebDAVConnection c) name, String type) {
    for (final c in _webdavs()) {
      if (c.id == s.id) return name(c);
    }
    // 连接不在了（或还没读出来）：照它带着的名字和地址写。
    final label = s.label.trim();
    if (s.address.trim().isEmpty) return label.isEmpty ? type : label;
    final at = label.indexOf('@');
    return name(WebDAVConnection(id: s.id, name: label, url: s.address, username: at < 0 ? '' : label.substring(at + 1), password: ''));
  }

  static List<WebDAVConnection> _webdavs() {
    try {
      return WebDAVService.instance.connections;
    } catch (_) {
      return const [];
    }
  }

  // ---------------------------------------------------------------- SMB

  /// 每个 SMB 连接勾了哪几个目录（连接 id → 相对路径），由 [MoLibraryStore] 读扫描目录时记下。
  static final Map<String, List<String>> smbFolders = {};

  /// 连接本身没有文件夹，看勾的是哪一个；勾了几个时只写主机。
  static String smb(SMBConnection c, [List<String> folders = const []]) =>
      smbNamed(c) ? c.name.trim() : _join(_smbHost(c), folders.length == 1 ? _last(_parts('/${folders.single}')) : null);

  static String smbShort(SMBConnection c) => smbNamed(c) ? c.name.trim() : _smbHost(c);

  static bool smbNamed(SMBConnection c) {
    final name = c.name.trim();
    if (name.isEmpty) return false;
    for (final (host, port) in [(c.host.trim(), c.port), (c.wanHost.trim(), c.wanPort)]) {
      if (host.isNotEmpty && (name == host || name == '$host:$port')) return false;
    }
    return true;
  }

  static String _smbHost(SMBConnection c) => c.host.trim().isNotEmpty ? c.host.trim() : c.wanHost.trim();

  static String _ofSmb(MoSourceRef s, String Function(SMBConnection c) name, String type) {
    for (final c in _smbs()) {
      if (c.id == s.id) return name(c);
    }
    return s.label.trim().isEmpty ? type : s.label.trim();
  }

  static List<SMBConnection> _smbs() {
    try {
      return SMBService.instance.connections;
    } catch (_) {
      return const [];
    }
  }

  // ---------------------------------------------------------------- 另一台摩多

  /// 添加时必须填名称，所以总有名字；已经删掉的照它带着的写。
  static String _ofPeer(MoSourceRef s) {
    final name = MoPeerPaths.nameOfSource(s.id) ?? s.label.trim();
    return name.isEmpty ? moPeerSourceLabel : name;
  }

  static String? _last(List<String> parts) => parts.isEmpty ? null : parts.last;

  static String _join(String? place, String? folder) => [if (place != null) place, if (folder != null) folder].join(_gap);
}

/// 来源的先后：本机文件夹、WebDAV 和 SMB、另一台摩多；同一种按名字。
int moCompareSources(MoSourceRef a, MoSourceRef b) {
  int rank(MoSourceRef s) => switch (s.kind) { MoSourceKind.local => 0, MoSourceKind.webdav || MoSourceKind.smb => 1, MoSourceKind.moduo => 2 };
  final r = rank(a).compareTo(rank(b));
  if (r != 0) return r;
  final n = MoSourceName.of(a).compareTo(MoSourceName.of(b));
  return n != 0 ? n : a.key.compareTo(b.key);
}
