import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/library/mo_folder_index.dart';
import 'package:nipaplay/moduo/library/mo_library_folder_pages.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_source_name.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/moduo/media/mo_source_names.dart';
import 'package:nipaplay/moduo/remote/mo_peer_paths.dart';
import 'package:nipaplay/moduo/remote/mo_peer_sync.dart';
import 'package:nipaplay/services/smb_service.dart';
import 'package:nipaplay/services/webdav_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

WebDAVConnection _dav(String url, {String name = '', String user = 'me', String id = 'a', String wan = ''}) =>
    WebDAVConnection(id: id, name: name, url: url, wanUrl: wan, username: user, password: '');
SMBConnection _smb(String host, {String name = '', String id = 's', int port = 445}) =>
    SMBConnection(id: id, name: name, host: host, port: port, username: '', password: '');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    MoPeerPaths.debugClear();
    MoSourceName.smbFolders.clear();
  });

  test('本机文件夹：「本机 · 文件夹」，映射的盘符一样；Windows 共享写电脑名；大纲里本机的只写文件夹', () {
    for (final (path, full, outline, short) in [
      (r'D:\番剧', '本机 · 番剧', '番剧', '本机'),
      ('D:/Anime/番剧/', '本机 · 番剧', '番剧', '本机'),
      (r'Z:\动画', '本机 · 动画', '动画', '本机'),
      (r'E:\', '本机 · E:', 'E:', '本机'),
      (r'\\MEDIA-PC\anime\番剧', 'MEDIA-PC · 番剧', 'MEDIA-PC · 番剧', 'MEDIA-PC'),
      (r'\\MEDIA-PC\anime', 'MEDIA-PC · anime', 'MEDIA-PC · anime', 'MEDIA-PC'),
      (r'\\?\D:\番剧', '本机 · 番剧', '番剧', '本机'),
    ]) {
      final s = MoSourceRef(MoSourceKind.local, path, label: '不用这个');
      expect((MoSourceName.of(s), MoSourceName.outline(s), MoSourceName.short(s)), (full, outline, short), reason: path);
    }
  });

  test('WebDAV 没起名：主机和文件夹，不写端口、用户名；根目录只写主机', () {
    for (final (url, want) in [
      ('http://192.168.1.50:5005/番剧', '192.168.1.50 · 番剧'),
      ('http://192.168.1.50:5005/%E7%95%AA%E5%89%A7/', '192.168.1.50 · 番剧'),
      ('https://nas.example.com:5006/a/番剧', 'nas.example.com · 番剧'),
      ('http://192.168.1.60:5005/', '192.168.1.60'),
      ('http://192.168.1.60:5005', '192.168.1.60'),
      ('http://192.168.1.60/100%', '192.168.1.60 · 100%'),
    ]) {
      expect(MoSourceName.webdav(_dav(url), among: const []), want, reason: url);
    }
    expect(MoSourceName.webdav(_dav('', wan: 'https://nas.example.com/番剧'), among: const []), 'nas.example.com · 番剧', reason: '只填了公网地址');
  });

  test('起没起过名：留空、主机、「主机@登录用户名」、现在自动存的都算没起名', () {
    const url = 'http://192.168.1.50:5005/番剧';
    for (final auto in ['', '192.168.1.50', '192.168.1.50@me', '192.168.1.50:5005 · 番剧', '192.168.1.50:5005 · 番剧 (2)']) {
      expect(MoSourceName.webdavNamed(_dav(url, name: auto)), isFalse, reason: auto);
      expect(MoSourceName.webdav(_dav(url, name: auto), among: const []), '192.168.1.50 · 番剧', reason: auto);
    }
    for (final named in ['客厅 NAS', '192.168.1.50@别人', '番剧', '客厅 NAS (2)']) {
      expect(MoSourceName.webdavNamed(_dav(url, name: named)), isTrue, reason: named);
      expect(MoSourceName.webdav(_dav(url, name: named), among: const []), named);
    }
  });

  test('同一台主机的两个地址只差端口、文件夹同名时才写端口', () {
    final a = _dav('http://192.168.1.50:5005/番剧');
    final port = _dav('http://192.168.1.50:5006/番剧', id: 'b');
    expect(MoSourceName.webdav(a, among: [a, port]), '192.168.1.50:5005 · 番剧');
    expect(MoSourceName.webdav(port, among: [a, port]), '192.168.1.50:5006 · 番剧');
    for (final other in [
      _dav('http://192.168.1.50:5006/动画', id: 'b'),
      _dav('http://192.168.1.51:5006/番剧', id: 'b'),
      _dav('http://192.168.1.50:5006/番剧', id: 'b', name: '客厅 NAS'),
    ]) {
      expect(MoSourceName.webdav(a, among: [a, other]), '192.168.1.50 · 番剧');
    }
  });

  test('名称留空时存的：不带用户名；同一台服务器两个文件夹不重名；编辑时地址没换的照旧', () {
    const url = 'http://192.168.1.50:5005/番剧';
    expect(MoSourceName.webdavAutoName(_dav(url), among: const []), '192.168.1.50:5005 · 番剧');
    expect(MoSourceName.webdavAutoName(_dav('https://nas.example.com/a/番剧'), among: const []), 'nas.example.com · a · 番剧');
    // 同一个地址两个账号：加编号，后一条不会顶掉前一条（连接按名字去重）。
    final first = _dav(url, name: '192.168.1.50:5005 · 番剧');
    expect(MoSourceName.webdavAutoName(_dav(url, id: 'b', user: 'you'), among: [first]), '192.168.1.50:5005 · 番剧 (2)');

    final old = _dav(url, name: '192.168.1.50@me');
    expect(MoSourceName.webdavNameToSave(_dav(url), was: old).name, '192.168.1.50@me', reason: '老的观看记录可能按它记着路径');
    expect(MoSourceName.webdavNameToSave(_dav('http://192.168.1.70/番剧'), was: old).name, '192.168.1.70 · 番剧');
    expect(MoSourceName.webdavNameToSave(_dav(url, name: '客厅 NAS'), was: old).name, '客厅 NAS');
    expect(MoSourceName.webdavNameToSave(_dav(url), was: _dav(url, name: '客厅 NAS')).name, '192.168.1.50:5005 · 番剧', reason: '把名字删了就是不起名');
  });

  test('SMB：主机和勾的那个文件夹，勾了几个只写主机', () {
    expect(MoSourceName.smb(_smb('NAS-ROOM'), ['video/番剧']), 'NAS-ROOM · 番剧');
    expect(MoSourceName.smb(_smb('NAS-ROOM', name: 'NAS-ROOM'), ['video']), 'NAS-ROOM · video');
    expect(MoSourceName.smb(_smb('NAS-ROOM', name: 'NAS-ROOM:4450', port: 4450), ['video', 'anime']), 'NAS-ROOM');
    expect(MoSourceName.smb(_smb('NAS-ROOM')), 'NAS-ROOM');
    expect(MoSourceName.smb(_smb('NAS-ROOM', name: '客厅'), ['video']), '客厅');
  });

  test('连接不在了：照来源带着的名字和地址写，登录用户名照样不写；另一台摩多用现在的名称', () {
    const dav = MoSourceRef(MoSourceKind.webdav, 'gone', label: '192.168.1.50@me', address: 'http://192.168.1.50:5005/番剧');
    expect(MoSourceName.of(dav), '192.168.1.50 · 番剧');
    expect(MoSourceName.of(const MoSourceRef(MoSourceKind.webdav, 'gone', label: '客厅 NAS')), '客厅 NAS');
    expect(MoSourceName.of(const MoSourceRef(MoSourceKind.webdav, 'gone')), 'WebDAV');
    expect(MoSourceName.of(const MoSourceRef(MoSourceKind.smb, 'gone')), 'SMB');
    const pc = MoSourceRef(MoSourceKind.moduo, 'pc', label: '旧名字');
    expect(MoSourceName.of(pc), '旧名字');
    MoPeerPaths.replaceAll({'pc': (baseUrl: 'http://127.0.0.1:1', name: '客厅电脑')});
    expect(MoSourceName.of(pc), '客厅电脑');
    MoPeerPaths.replaceAll(const {});
    expect(MoSourceName.of(const MoSourceRef(MoSourceKind.moduo, 'pc')), moPeerSourceLabel);
  });

  test('悬停里写的位置：本机写完整路径，别的写地址；登录用户名、密码、令牌都不写', () {
    for (final (path, want) in [
      (r'D:\番剧', r'D:\番剧'),
      ('D:/Anime/番剧/', r'D:\Anime\番剧'),
      (r'D:\', 'D:\\'),
      (r'Z:\动画', r'Z:\动画'),
      (r'\\MEDIA-PC\anime\番剧', r'\\MEDIA-PC\anime\番剧'),
    ]) {
      final s = MoSourceRef(MoSourceKind.local, path);
      expect(MoSourceName.where(s), want);
      expect(MoSourceName.line(s), want, reason: '几个来源时照样写路径');
    }
    for (final (url, want) in [
      ('http://192.168.1.50:5005/番剧', 'http://192.168.1.50:5005/番剧'),
      ('http://me:secret@192.168.1.50:5005/番剧', 'http://192.168.1.50:5005/番剧'),
      ('https://me:p@ss@nas.example.com/a@b?token=secret', 'https://nas.example.com/a@b'),
      ('me@nas/番剧', 'nas/番剧'),
    ]) {
      expect(MoSourceName.webdavWhere(_dav(url)), want);
      // 连接不在了，带着的是以前自动拼的「主机@登录用户名」。
      final host = want.replaceFirst(RegExp('^https?://'), '').split(RegExp('[:/]')).first;
      final gone = MoSourceRef(MoSourceKind.webdav, 'gone', label: '$host@me', address: url);
      expect(MoSourceName.where(gone), want);
      expect(MoSourceName.line(gone), startsWith('$host · '), reason: '不写用户名');
    }
    expect(MoSourceName.smbWhere(_smb('NAS-ROOM'), ['video/番剧']), 'smb://NAS-ROOM/video/番剧');
    expect(MoSourceName.smbWhere(_smb('NAS-ROOM', port: 4450), ['video', 'anime']), 'smb://NAS-ROOM:4450');
    expect(MoSourceName.where(const MoSourceRef(MoSourceKind.smb, 'gone', label: 'NAS-ROOM')), '');
    MoPeerPaths.replaceAll({'pc': (baseUrl: 'http://me:secret@192.168.1.20:1180', name: '客厅电脑')});
    expect(MoSourceName.where(const MoSourceRef(MoSourceKind.moduo, 'pc')), '192.168.1.20:1180');
    expect(MoSourceName.line(const MoSourceRef(MoSourceKind.moduo, 'pc')), '客厅电脑');
    MoPeerPaths.replaceAll(const {});
    expect(MoPeerSync.addressOf('http://me:secret@192.168.1.20:1180'), '192.168.1.20:1180');
  });

  test('同一集两个版本的区分词：用短名', () {
    moInstallConnectionNames();
    addTearDown(() => MoMediaDisplayName.connectionNameOf = null);
    expect(moMediaSourceName(r'D:\番剧\1.mkv'), '本机');
    expect(moMediaSourceName(r'\\MEDIA-PC\anime\1.mkv'), 'MEDIA-PC');
    expect(moMediaSourceName('webdav://不在了/1.mkv'), 'WebDAV');
  });

  test('来源的先后：本机、服务器、另一台摩多，同一种按名字', () {
    final list = [
      const MoSourceRef(MoSourceKind.moduo, 'pc', label: '书房电脑'),
      const MoSourceRef(MoSourceKind.webdav, 'b', label: '客厅 NAS'),
      const MoSourceRef(MoSourceKind.local, r'D:\番剧'),
      const MoSourceRef(MoSourceKind.smb, 'a', label: 'NAS-ROOM'),
      const MoSourceRef(MoSourceKind.local, r'E:\动画'),
    ]..sort(moCompareSources);
    expect(list.map(MoSourceName.of), ['本机 · 动画', '本机 · 番剧', 'NAS-ROOM', '客厅 NAS', '书房电脑']);
  });

  test('大纲里两个同名的：第二行写完整的路径或地址', () {
    MoDirNode node(MoSourceRef s) => MoDirNode(source: s, rel: '');
    final a = node(const MoSourceRef(MoSourceKind.local, r'D:\番剧'));
    final b = node(const MoSourceRef(MoSourceKind.local, r'Z:\番剧'));
    final c = node(const MoSourceRef(MoSourceKind.local, r'D:\动画'));
    final share = node(const MoSourceRef(MoSourceKind.local, r'\\MEDIA-PC\a\番剧'));
    expect(moSiblingSubtitles([a, b, c, share]), {a.key: r'D:\番剧', b.key: r'Z:\番剧'});
  });
}
