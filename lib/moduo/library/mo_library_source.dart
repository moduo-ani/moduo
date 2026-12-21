import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/danmaku/mo_webdav_danmaku.dart';
import 'package:nipaplay/moduo/library/mo_library_nfo.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/remote/mo_peer_paths.dart';
import 'package:nipaplay/services/smb2_native_service.dart';
import 'package:nipaplay/services/smb_service.dart';
import 'package:nipaplay/services/webdav_service.dart';
import 'package:nipaplay/utils/media_source_utils.dart';
import 'package:path/path.dart' as p;
import 'package:smb_connect/smb_connect.dart';
import 'package:nipaplay/moduo/library/mo_source_name.dart';

/// 媒体库来源的种类（数据库里的 `source_kind`）。
enum MoSourceKind {
  local,
  webdav,
  smb,

  /// 另一台电脑上的摩多。它的文件由它自己扫、自己认，本机只照它给的清单记（见 [MoPeerSync]）。
  moduo;

  static MoSourceKind? tryParse(String value) {
    for (final k in values) {
      if (k.name == value) return k;
    }
    return null;
  }

  bool get isRemote => this != MoSourceKind.local;

  /// 归本机扫描、识别、指定的（另一台摩多的不归）。
  bool get ownedHere => this != MoSourceKind.moduo;

  /// 整个连接就是扫描范围，不选目录（WebDAV 的账号本身已经限定了能访问的目录）。
  /// SMB 和本机文件夹照旧选目录。
  bool get wholeConnection => this == MoSourceKind.webdav;
}

/// 一个来源：本机的一个媒体库文件夹，或一个 WebDAV / SMB 连接。
@immutable
class MoSourceRef {
  const MoSourceRef(this.kind, this.id, {this.label = '', this.address = ''});

  final MoSourceKind kind;

  /// 本机：媒体库文件夹的绝对路径；WebDAV / SMB：连接 id；另一台摩多：它的编号。
  final String id;

  /// 带着的名字，不参与比较。界面上写的是 [MoSourceName.of]，连接不在了才用它。
  final String label;

  /// WebDAV 连接、另一台摩多的地址（设置里那一行第二行写它），不参与比较。不含账号密码。
  final String address;

  String get key => '${kind.name}|$id';

  @override
  bool operator ==(Object other) =>
      other is MoSourceRef && other.kind == kind && other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);

  @override
  String toString() => 'MoSourceRef($key)';
}

/// 列目录得到的一项。
@immutable
class MoListedEntry {
  const MoListedEntry({
    required this.name,
    required this.isDirectory,
    required this.locator,
    this.size,
    this.modified,
  });

  final String name;
  final bool isDirectory;

  /// 列下一层 / 播放时用的原样路径。
  final String locator;
  final int? size;
  final DateTime? modified;
}

/// 列一个来源的目录。扫描器和选目录的对话框都只通过它读来源。
abstract class MoLibraryLister {
  MoSourceRef get source;

  /// 来源根目录的 locator。
  String get rootLocator;

  /// 列一层（文件夹和视频文件；不跟随符号链接）。
  Future<List<MoListedEntry>> list(String locator);

  /// 列一层的全部东西（文件管理的右栏用：字幕、压缩包等也列出来，隐藏的不列）。扫描不用它。
  /// 默认和 [list] 一样（测试里的假来源）。
  Future<List<MoListedEntry>> listAll(String locator) => list(locator);

  /// 只看目录自己的修改时间（本机可以，便宜）；远程来源返回 null。
  Future<DateTime?> statDirectory(String locator) async => null;

  /// 读一个小文件的全部内容（片库记录读 `tvshow.nfo` 用）。超过 [maxBytes]、读不出时返回 null，不抛。
  /// 默认不读（测试里的假来源可以覆盖）。
  Future<Uint8List?> readSmall(String locator, {int maxBytes = moNfoMaxBytes}) async => null;

  /// 两次列目录之间至少隔多久（远程来源节流）。
  Duration get minInterval;
}

/// SQL：归本机扫描、识别的文件和组（[MoSourceKind.ownedHere]）。
const String moOwnedHereSql = "source_kind != 'moduo'";

/// SQL：另一台摩多上的文件。
const String moOnPeerSql = "source_kind = 'moduo'";

/// 列目录时跳过的系统文件夹。
bool moIsIgnoredFolderName(String name) {
  final n = name.trim();
  if (n.isEmpty || n.startsWith('.')) return true;
  const ignored = <String>{
    r'$recycle.bin', 'system volume information', '@eadir', '#recycle',
    'lost+found', r'$windows.~bt', r'$windows.~ws',
  };
  return ignored.contains(n.toLowerCase());
}

/// 文件管理里不列的文件：「.」开头的，和 Windows 默认隐藏的两个系统文件。
bool moIsHiddenFileName(String name) {
  final n = name.trim().toLowerCase();
  return n.isEmpty || n.startsWith('.') || n == 'desktop.ini' || n == 'thumbs.db';
}

/// 列目录时收哪些文件：扫描只收视频，文件管理（[all]）收全部；两种都不收隐藏的（以前扫描收了 `._x.mkv` 这类，
/// 打开文件夹时又删掉，来回反复）。
bool moIsListedFileName(String name, {required bool all}) =>
    !moIsHiddenFileName(name) && (all || moIsLibraryVideoName(name));

/// 番剧文件夹里的 `tvshow.nfo`（片库记录第一步「读」）：扫描时也列出来，只记在不在、大小、修改时间，
/// 内容在它新出现或变了时读一次（[MoLibraryLister.readSmall]）。不进文件表。
bool moIsTvShowNfoName(String name) => name.trim().toLowerCase() == moTvShowNfoName;

/// 扫描列目录（[all] 为假）时收的文件：视频，加上 `tvshow.nfo`。
bool moIsScanListedFileName(String name, {required bool all}) =>
    moIsListedFileName(name, all: all) || (!all && moIsTvShowNfoName(name));

/// 外挂音轨（字幕组常随视频带的单独音轨、评论音轨）。
const moExternalAudioExtensions = {'mka', 'aac', 'ac3', 'eac3', 'dts', 'flac', 'm4a', 'mp3', 'opus', 'ogg', 'wav'};

/// 弹幕文件（B 站、弹弹play 导出的是 xml）。
const moDanmakuExtensions = {'xml'};

/// 来源目录里除了视频还列哪些文件：只列和播放有关的——字幕（[moSubtitleExtensions]）、外挂音轨、弹幕。`.py`、`.csv`、
/// `.md`、图片、字体、NFO 这些不列，文件夹的「N 个文件」也不算它们。只是不显示：扫描照旧读 `tvshow.nfo`
/// （[moIsScanListedFileName]）。
bool moIsPlaybackSideFileName(String name) {
  if (moIsHiddenFileName(name)) return false;
  final dot = name.lastIndexOf('.');
  if (dot <= 0) return false;
  final ext = name.substring(dot + 1).toLowerCase();
  return moSubtitleExtensions.contains(ext) || moExternalAudioExtensions.contains(ext) || moDanmakuExtensions.contains(ext);
}

bool moIsLibraryVideoName(String name) {
  final dot = name.lastIndexOf('.');
  if (dot <= 0) return false;
  return moVideoExtensions.contains(name.substring(dot + 1).toLowerCase());
}

/// 本机文件夹。
class MoLocalLister extends MoLibraryLister {
  MoLocalLister(this.source);

  @override
  final MoSourceRef source;

  @override
  String get rootLocator => source.id;

  @override
  Duration get minInterval => Duration.zero;

  @override
  Future<List<MoListedEntry>> list(String locator) => _list(locator, all: false);

  @override
  Future<List<MoListedEntry>> listAll(String locator) => _list(locator, all: true);

  Future<List<MoListedEntry>> _list(String locator, {required bool all}) async {
    final dir = Directory(locator);
    final result = <MoListedEntry>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is Link) continue;
      final name = p.basename(entity.path);
      if (entity is Directory) {
        if (moIsIgnoredFolderName(name)) continue;
        DateTime? modified;
        try {
          modified = (await entity.stat()).modified;
        } catch (_) {}
        result.add(MoListedEntry(
          name: name,
          isDirectory: true,
          locator: entity.path,
          modified: modified,
        ));
      } else if (entity is File && moIsScanListedFileName(name, all: all)) {
        FileStat? stat;
        try {
          stat = await entity.stat();
        } catch (_) {}
        result.add(MoListedEntry(
          name: name,
          isDirectory: false,
          locator: entity.path,
          size: stat?.size,
          modified: stat?.modified,
        ));
      }
    }
    return result;
  }

  @override
  Future<Uint8List?> readSmall(String locator, {int maxBytes = moNfoMaxBytes}) async {
    try {
      final f = File(locator);
      if (await f.length() > maxBytes) return null;
      return await f.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<DateTime?> statDirectory(String locator) async {
    final stat = await FileStat.stat(locator);
    if (stat.type != FileSystemEntityType.directory) return null;
    return stat.modified;
  }
}

/// WebDAV 连接。
class MoWebDavLister extends MoLibraryLister {
  MoWebDavLister(this.source, this.connection);

  @override
  final MoSourceRef source;
  final WebDAVConnection connection;

  @override
  String get rootLocator => '/';

  @override
  Duration get minInterval => const Duration(milliseconds: 300);

  @override
  Future<List<MoListedEntry>> list(String locator) => _list(locator, all: false);

  @override
  Future<List<MoListedEntry>> listAll(String locator) => _list(locator, all: true);

  @override
  Future<Uint8List?> readSmall(String locator, {int maxBytes = moNfoMaxBytes}) async {
    try {
      final bytes = await MoWebDavDanmaku.downloadFrom(connection, locator);
      return bytes == null || bytes.length > maxBytes ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  Future<List<MoListedEntry>> _list(String locator, {required bool all}) async {
    final entries = await WebDAVService.instance
        .listDirectoryAll(connection, locator, forceRefresh: true);
    return [
      for (final e in entries)
        if (e.isDirectory ? !moIsIgnoredFolderName(e.name) : moIsScanListedFileName(e.name, all: all))
          MoListedEntry(
            name: e.name,
            isDirectory: e.isDirectory,
            locator: e.path,
            size: e.size,
            modified: e.lastModified,
          ),
    ];
  }
}

/// SMB 连接（列目录不给修改时间）。
class MoSmbLister extends MoLibraryLister {
  MoSmbLister(this.source, this.connection);

  @override
  final MoSourceRef source;
  final SMBConnection connection;

  @override
  String get rootLocator => '/';

  @override
  Duration get minInterval => const Duration(milliseconds: 300);

  @override
  Future<List<MoListedEntry>> list(String locator) => _list(locator, all: false);

  @override
  Future<List<MoListedEntry>> listAll(String locator) => _list(locator, all: true);

  @override
  Future<Uint8List?> readSmall(String locator, {int maxBytes = moNfoMaxBytes}) async {
    try {
      if (Smb2NativeService.instance.isSupported) {
        final stat = await Smb2NativeService.instance.stat(connection, locator);
        if (stat.isDirectory || stat.size > maxBytes) return null;
        final out = BytesBuilder(copy: false);
        await for (final chunk in Smb2NativeService.instance.openReadStream(connection, locator, start: 0, endExclusive: stat.size)) {
          out.add(chunk);
        }
        return out.takeBytes();
      }
      SmbConnect? client;
      try {
        client = await SmbConnect.connectAuth(
          host: connection.host,
          username: connection.username,
          password: connection.password,
          domain: connection.domain,
          debugPrint: false,
        );
        final f = await client.file(locator);
        if (!f.isExists || f.isDirectory() || f.size > maxBytes) return null;
        final out = BytesBuilder(copy: false);
        await for (final chunk in await client.openRead(f, 0, f.size)) {
          out.add(chunk);
        }
        return out.takeBytes();
      } finally {
        await client?.close();
      }
    } catch (_) {
      return null;
    }
  }

  Future<List<MoListedEntry>> _list(String locator, {required bool all}) async {
    final entries = await SMBService.instance
        .listDirectoryAll(connection, locator, forceRefresh: true);
    return [
      for (final e in entries)
        if (e.isDirectory ? !moIsIgnoredFolderName(e.name) : moIsScanListedFileName(e.name, all: all))
          MoListedEntry(
            name: e.name,
            isDirectory: e.isDirectory,
            locator: e.path,
            size: e.size,
          ),
    ];
  }
}

/// 来源的目录：现在有哪些来源、怎么列、文件怎么播。
abstract final class MoLibrarySources {
  /// 测试用：换掉找来源和列目录的办法。
  @visibleForTesting
  static MoLibraryLister? Function(MoSourceRef source)? listerOverride;

  /// 加过的另外几台摩多，和列它们文件夹的办法（由 [MoPeerSync] 设上）。
  static List<MoSourceRef> Function()? peerSources;
  static MoLibraryLister? Function(MoSourceRef source)? peerListerFor;

  /// 本机：底座媒体库里已经加过的文件夹；WebDAV / SMB：已保存的连接；另一台摩多：加过的每一台。
  static Future<List<MoSourceRef>> available({List<String> localFolders = const []}) async {
    final result = <MoSourceRef>[
      for (final folder in localFolders)
        if (folder.trim().isNotEmpty && !folder.contains('://'))
          MoSourceRef(MoSourceKind.local, folder, label: p.basename(folder)),
    ];
    try {
      await WebDAVService.instance.initialize();
      for (final c in WebDAVService.instance.connections) {
        result.add(MoSourceRef(MoSourceKind.webdav, c.id, label: MoSourceName.webdav(c), address: MoSourceName.cleanAddress(c.url)));
      }
    } catch (e) {
      debugPrint('[MoLibrary] 读 WebDAV 连接失败: $e');
    }
    try {
      await SMBService.instance.initialize();
      for (final c in SMBService.instance.connections) {
        result.add(MoSourceRef(MoSourceKind.smb, c.id, label: MoSourceName.smb(c)));
      }
    } catch (e) {
      debugPrint('[MoLibrary] 读 SMB 连接失败: $e');
    }
    result.addAll(peerSources?.call() ?? const []);
    return result;
  }

  /// 找不到来源（连接删了）时返回 null。
  static Future<MoLibraryLister?> listerFor(MoSourceRef source) async {
    final override = listerOverride;
    if (override != null) return override(source);
    switch (source.kind) {
      case MoSourceKind.local:
        return MoLocalLister(MoSourceRef(source.kind, source.id,
            label: source.label.isNotEmpty ? source.label : p.basename(source.id)));
      case MoSourceKind.webdav:
        await WebDAVService.instance.initialize();
        for (final c in WebDAVService.instance.connections) {
          if (c.id == source.id) {
            return MoWebDavLister(MoSourceRef(source.kind, c.id, label: MoSourceName.webdav(c)), c);
          }
        }
        return null;
      case MoSourceKind.smb:
        await SMBService.instance.initialize();
        for (final c in SMBService.instance.connections) {
          if (c.id == source.id) {
            return MoSmbLister(MoSourceRef(source.kind, c.id, label: MoSourceName.smb(c)), c);
          }
        }
        return null;
      case MoSourceKind.moduo:
        return peerListerFor?.call(source);
    }
  }

  /// 文件的 locator 换成播放用的路径（和观看记录里的写法一样）。
  static String playablePath(MoSourceKind kind, String sourceId, String locator) {
    switch (kind) {
      case MoSourceKind.local:
        return locator;
      case MoSourceKind.webdav:
        return MediaSourceUtils.buildWebDavPath(sourceId, locator);
      case MoSourceKind.smb:
        return MediaSourceUtils.buildSmbPath(sourceId, locator);
      case MoSourceKind.moduo:
        return MoPeerPaths.build(sourceId, locator);
    }
  }
}
