import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// 压缩包里的一项。
class MoZipEntry {
  const MoZipEntry({
    required this.name,
    required this.method,
    required this.compressedSize,
    required this.size,
    required this.localOffset,
  });

  /// 包里的路径，统一成「/」分隔。
  final String name;

  /// 0 不压缩，8 deflate。别的不认。
  final int method;
  final int compressedSize;
  final int size;
  final int localOffset;

  bool get isDir => name.endsWith('/');
}

class MoZipException implements Exception {
  const MoZipException(this.message);
  final String message;
  @override
  String toString() => 'MoZipException: $message';
}

/// 包里的路径能不能解到目标目录里：不许绝对路径、盘符、「..」、「\」、空的段。
bool moZipSafeName(String name) {
  if (name.isEmpty || name.contains('\\') || name.contains('\u0000')) return false;
  if (name.startsWith('/') || RegExp(r'^[A-Za-z]:').hasMatch(name)) return false;
  final body = name.endsWith('/') ? name.substring(0, name.length - 1) : name;
  for (final p in body.split('/')) {
    if (p.isEmpty || p == '.' || p == '..' || p.contains(':')) return false;
  }
  return true;
}

abstract class _Src {
  Future<int> length();
  Future<Uint8List> readAt(int pos, int n);
  Future<void> close();
}

class _FileSrc implements _Src {
  _FileSrc(this.f);
  final RandomAccessFile f;
  @override
  Future<int> length() => f.length();
  @override
  Future<Uint8List> readAt(int pos, int n) async {
    await f.setPosition(pos);
    return f.read(n);
  }

  @override
  Future<void> close() => f.close();
}

class _BytesSrc implements _Src {
  _BytesSrc(this.b);
  final Uint8List b;
  @override
  Future<int> length() async => b.length;
  @override
  Future<Uint8List> readAt(int pos, int n) async =>
      Uint8List.sublistView(b, pos.clamp(0, b.length), (pos + n).clamp(0, b.length));
  @override
  Future<void> close() async {}
}

/// 系统不让写这个文件：拒绝访问（5）、正被别的程序占着（32）、当成病毒拦下（225）。多半是安全软件。
bool moWriteDenied(FileSystemException e) => e is PathAccessException || const {5, 32, 225}.contains(e.osError?.errorCode);

/// 只读的 zip 读取（PeerBanHelper 和 Java 运行时的压缩包、jar 里的配置模板）。只认普通 zip（不认 zip64、
/// 加密），够这两种包用。解压前先用 [moZipSafeName] 查过所有路径。
class MoZipReader {
  MoZipReader._(this._src, this.entries);

  final _Src _src;
  final List<MoZipEntry> entries;

  static Future<MoZipReader> open(String path) async => _open(_FileSrc(await File(path).open()));

  /// 内存里的 zip（压缩包里的 jar）。
  static Future<MoZipReader> fromBytes(Uint8List bytes) => _open(_BytesSrc(bytes));

  static Future<MoZipReader> _open(_Src src) async {
    try {
      return MoZipReader._(src, await _readCentral(src));
    } catch (e) {
      await src.close();
      if (e is MoZipException) rethrow;
      throw MoZipException('$e');
    }
  }

  Future<void> close() => _src.close();

  MoZipEntry? find(String name) {
    for (final e in entries) {
      if (e.name == name) return e;
    }
    return null;
  }

  static Future<List<MoZipEntry>> _readCentral(_Src f) async {
    final len = await f.length();
    if (len < 22) throw const MoZipException('too small');
    final tail = len < 65557 ? len : 65557;
    final buf = await f.readAt(len - tail, tail);
    var eocd = -1;
    for (var i = buf.length - 22; i >= 0; i--) {
      if (buf[i] == 0x50 && buf[i + 1] == 0x4b && buf[i + 2] == 0x05 && buf[i + 3] == 0x06) {
        eocd = i;
        break;
      }
    }
    if (eocd < 0) throw const MoZipException('no end record');
    final d = ByteData.sublistView(buf);
    final count = d.getUint16(eocd + 10, Endian.little);
    final cdSize = d.getUint32(eocd + 12, Endian.little);
    final cdOffset = d.getUint32(eocd + 16, Endian.little);
    if (cdOffset == 0xFFFFFFFF || count == 0xFFFF) throw const MoZipException('zip64');
    if (cdOffset + cdSize > len) throw const MoZipException('bad central directory');
    final cd = await f.readAt(cdOffset, cdSize);
    final c = ByteData.sublistView(cd);
    final out = <MoZipEntry>[];
    var p = 0;
    for (var i = 0; i < count; i++) {
      if (p + 46 > cd.length || c.getUint32(p, Endian.little) != 0x02014b50) {
        throw const MoZipException('bad entry');
      }
      final flags = c.getUint16(p + 8, Endian.little);
      final method = c.getUint16(p + 10, Endian.little);
      final csize = c.getUint32(p + 20, Endian.little);
      final usize = c.getUint32(p + 24, Endian.little);
      final nlen = c.getUint16(p + 28, Endian.little);
      final xlen = c.getUint16(p + 30, Endian.little);
      final klen = c.getUint16(p + 32, Endian.little);
      final off = c.getUint32(p + 42, Endian.little);
      if (p + 46 + nlen > cd.length) throw const MoZipException('bad entry');
      final name = utf8.decode(cd.sublist(p + 46, p + 46 + nlen), allowMalformed: true);
      if ((flags & 0x1) != 0) throw const MoZipException('encrypted');
      out.add(MoZipEntry(name: name, method: method, compressedSize: csize, size: usize, localOffset: off));
      p += 46 + nlen + xlen + klen;
    }
    return out;
  }

  Future<int> _dataStart(MoZipEntry e) async {
    final h = await _src.readAt(e.localOffset, 30);
    if (h.length < 30) throw const MoZipException('truncated');
    final d = ByteData.sublistView(h);
    if (d.getUint32(0, Endian.little) != 0x04034b50) throw const MoZipException('bad local header');
    return e.localOffset + 30 + d.getUint16(26, Endian.little) + d.getUint16(28, Endian.little);
  }

  /// 一项的原始数据，按块给出（还没解压）。
  Stream<List<int>> _raw(MoZipEntry e) async* {
    var pos = await _dataStart(e);
    var left = e.compressedSize;
    while (left > 0) {
      final n = left < 1 << 16 ? left : 1 << 16;
      final chunk = await _src.readAt(pos, n);
      if (chunk.isEmpty) throw const MoZipException('truncated');
      pos += chunk.length;
      left -= chunk.length;
      yield chunk;
    }
  }

  Stream<List<int>> _content(MoZipEntry e) => switch (e.method) {
        0 => _raw(e),
        8 => _raw(e).transform(ZLibDecoder(raw: true)),
        _ => throw MoZipException('method ${e.method}'),
      };

  /// 读出一项的全部内容（小文件用：jar、配置模板、release）。
  Future<Uint8List> read(MoZipEntry e) async {
    final b = BytesBuilder(copy: false);
    await for (final c in _content(e)) {
      b.add(c);
    }
    final out = b.takeBytes();
    if (out.length != e.size) throw const MoZipException('size mismatch');
    return out;
  }

  /// 按名字读；没有这一项时 null。
  Future<Uint8List?> readName(String name) async {
    final e = find(name);
    return e == null ? null : read(e);
  }

  /// 测试用：写每个文件以前叫一下，抛出来就当写不进去。
  static void Function(String name)? debugBeforeWrite;

  Future<void> _write(MoZipEntry e, String target) async {
    final sink = File(target).openWrite();
    var written = 0;
    try {
      await for (final c in _content(e)) {
        written += c.length;
        sink.add(c);
      }
    } finally {
      await sink.close();
    }
    if (written != e.size) throw MoZipException('size mismatch ${e.name}');
  }

  /// 把 [prefix] 下面的内容解到 [dest]（去掉 prefix）。先查过全部路径，有一个不安全就整个不解。[only]：只解这几项。
  /// 给了 [denied]：系统不让写的（[moWriteDenied]）记在里面，接着解别的；不给就抛出来。
  Future<void> extractTo(String dest,
      {String prefix = '', bool Function()? cancelled, List<MoZipEntry>? only, Map<MoZipEntry, FileSystemException>? denied}) async {
    for (final e in entries) {
      if (!moZipSafeName(e.name)) throw MoZipException('unsafe path ${e.name}');
    }
    for (final e in only ?? entries) {
      if (!e.name.startsWith(prefix) || e.name == prefix) continue;
      if (cancelled?.call() ?? false) throw const MoZipException('cancelled');
      final rel = e.name.substring(prefix.length);
      final target = '$dest${Platform.pathSeparator}${rel.replaceAll('/', Platform.pathSeparator)}';
      if (e.isDir) {
        await Directory(target).create(recursive: true);
        continue;
      }
      try {
        await File(target).parent.create(recursive: true);
        debugBeforeWrite?.call(e.name);
        await _write(e, target);
      } on FileSystemException catch (x) {
        if (denied == null || !moWriteDenied(x)) rethrow;
        denied[e] = x;
      }
    }
  }
}
