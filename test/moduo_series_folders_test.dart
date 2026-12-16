import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_import.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../tool/fake_qbittorrent/fake_qbittorrent.dart';

/// 下载-按番剧分文件夹。下载器是假的（本机 FakeQbittorrent），文件夹是临时目录。
void main() {
  sqfliteFfiInit();
  // 不初始化测试绑定：它会把所有 HTTP 请求都换成 400，连不上本机的假服务。

  const kusuriya = MoBgmSubject(id: 568244, name: '薬屋のひとりごと 第3期', nameCn: '药屋少女的呢喃 第三季', eps: 12);

  group('文件夹名', () {
    test('换掉 Windows 不允许的字符和控制字符；去掉开头的点、结尾的点和空格', () {
      expect(moSeriesFolderName(r'Re:Zero / 从零开始 *? "x" <y> |z\', 1), 'Re Zero 从零开始 x y z');
      expect(moSeriesFolderName('A\tB\u0001C', 1), 'A B C');
      expect(moSeriesFolderName('  ..隐藏的番名.. ', 1), '隐藏的番名');
      expect(moSeriesFolderName('Name.', 1), 'Name');
    });

    test('保留名前面加「_」（带不带扩展名都算）；处理完是空的用 bgm-条目号；最长 80 个字（按字算，不切开表情）', () {
      expect(moSeriesFolderName('CON', 1), '_CON');
      expect(moSeriesFolderName('con.txt', 1), '_con.txt');
      expect(moSeriesFolderName('COM1', 1), '_COM1');
      expect(moSeriesFolderName('CONAN', 1), 'CONAN');
      expect(moSeriesFolderName('***', 42), 'bgm-42');
      expect(moSeriesFolderName('', 42), 'bgm-42');
      final long = moSeriesFolderName('😀' * 100, 1);
      expect(long.runes.length, maxSeriesFolderLength);
      expect(long, '😀' * maxSeriesFolderLength);
    });

    test('接在保存位置后面：Windows 路径用反斜杠，下载器在 Linux 上的用斜杠；结尾多余的分隔符去掉', () {
      expect(moJoinSavePath(r'D:\Moduo\Anime', '药屋'), r'D:\Moduo\Anime\药屋');
      expect(moJoinSavePath(r'D:\Moduo\Anime\', '药屋'), r'D:\Moduo\Anime\药屋');
      expect(moJoinSavePath('D:/Moduo/Anime', '药屋'), 'D:/Moduo/Anime/药屋');
      expect(moJoinSavePath('D:', '药屋'), r'D:\药屋');
      expect(moJoinSavePath('/downloads/', '药屋'), '/downloads/药屋');
    });
  });

  group('条目 → 文件夹名', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('第一次用到时定下，以后番名变了也不换；只算不记的不存', () async {
      final s = MoDownloadsSettings(secrets: MoSecretStore.memory());
      expect(await s.seriesFolderFor(1, '旧名字', remember: false), '旧名字');
      expect((await SharedPreferences.getInstance()).getString(MoDownloadsSettings.seriesFolderNamesKey), isNull);
      expect(await s.seriesFolderFor(1, '旧名字'), '旧名字');
      expect(await s.seriesFolderFor(1, '新名字'), '旧名字');
      final raw = jsonDecode((await SharedPreferences.getInstance()).getString(MoDownloadsSettings.seriesFolderNamesKey)!);
      expect(raw, {'1': '旧名字'});
    });

    test('两个不同的条目处理完重名（不分大小写）：后来的加「 (条目号)」', () async {
      final s = MoDownloadsSettings(secrets: MoSecretStore.memory());
      expect(await s.seriesFolderFor(1, 'Show: A'), 'Show A');
      expect(await s.seriesFolderFor(2, 'show? a'), 'show a (2)');
      expect(await s.seriesFolderFor(1, 'Show: A'), 'Show A');
    });
  });

  group('加任务时的保存位置', () {
    late FakeQbittorrent fake;
    late MoDownloads downloads;
    late MoDownloadsSettings settings;
    late MoLibraryDb db;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      fake = FakeQbittorrent();
      await fake.start();
      settings = MoDownloadsSettings(secrets: MoSecretStore.memory());
      await settings.saveConnection(url: fake.uri.toString(), username: 'admin', password: 'secret-pass');
      await settings.setSavePath(r'D:\Moduo\Anime');
      db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
      final store = MoLibraryStore(db);
      downloads = MoDownloads(
        settings: settings,
        source: MoManualQbitSource(settings),
        store: () async => store,
        importer: MoDownloadsImport(settings: settings, store: () async => store),
      );
      await downloads.load();
    });

    tearDown(() async {
      downloads.dispose();
      await fake.close();
      await db.close();
    });

    String magnet(String hex) => 'magnet:?xt=urn:btih:${hex * 20}&dn=Show%20-%2004';

    test('知道是哪部番（番剧页的版本下载、订阅没填保存位置）：默认保存位置 + 这部番的文件夹，一个条目一个', () async {
      await downloads.add(magnet: magnet('a1'), guess: const MoDownloadGuess(subject: kusuriya, episode: 4));
      expect(fake.torrents['a1' * 20]!['save_path'], r'D:\Moduo\Anime\药屋少女的呢喃 第三季');
      // 同一部番的下一集进同一个文件夹；番名后来变了也不换。
      await downloads.add(
          magnet: magnet('a2'),
          guess: const MoDownloadGuess(subject: MoBgmSubject(id: 568244, name: 'x', nameCn: '药屋少女的呢喃 第3季'), episode: 5));
      expect(fake.torrents['a2' * 20]!['save_path'], r'D:\Moduo\Anime\药屋少女的呢喃 第三季');
    });

    test('给了保存位置（订阅自己填的、对话框里改过的）：照用，不再加一层', () async {
      await downloads.add(magnet: magnet('b1'), savePath: r'E:\自己的', guess: const MoDownloadGuess(subject: kusuriya, episode: 4));
      expect(fake.torrents['b1' * 20]!['save_path'], r'E:\自己的');
    });

    test('不知道是哪部番（粘贴的磁链没认出来）：照旧放在默认那一层', () async {
      await downloads.add(magnet: magnet('c1'));
      expect(fake.torrents['c1' * 20]!['save_path'], r'D:\Moduo\Anime');
    });

    test('开关关着：和以前一样', () async {
      await settings.setSeriesFolders(false);
      await downloads.add(magnet: magnet('d1'), guess: const MoDownloadGuess(subject: kusuriya, episode: 4));
      expect(fake.torrents['d1' * 20]!['save_path'], r'D:\Moduo\Anime');
      expect(await downloads.seriesSavePath(kusuriya), isNull);
    });

    test('摩多没记保存位置时用下载器的默认保存路径（Linux 上的用斜杠）', () async {
      await settings.setSavePath('');
      await downloads.add(magnet: magnet('e1'), guess: const MoDownloadGuess(subject: kusuriya, episode: 4));
      expect(fake.torrents['e1' * 20]!['save_path'], '/downloads/药屋少女的呢喃 第三季');
    });
  });

  group('下完入库（新摆法）', () {
    test('路径对应照常；只扫这部番的那个文件夹；带着标签上的条目去认，组就是这部番的文件夹', () async {
      SharedPreferences.setMockInitialValues({});
      final tmp = Directory.systemTemp.createTempSync('moduo-series-');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final anime = p.join(tmp.path, 'Anime');
      final folder = Directory(p.join(anime, '药屋少女的呢喃 第三季'))..createSync(recursive: true);
      File(p.join(folder.path, '[G] Kusuriya no Hitorigoto - 04 [1080p].mkv')).writeAsBytesSync(const [1]);
      Directory(p.join(anime, '别的番'))..createSync();
      File(p.join(anime, '别的番', 'x - 01.mkv')).writeAsBytesSync(const [1]);
      final db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
      addTearDown(db.close);
      final store = MoLibraryStore(db);
      final source = MoSourceRef(MoSourceKind.local, anime, label: 'Anime');
      final listed = <String>[];
      final scanner = MoLibraryScanner(
          store: () async => store,
          delay: (_) async {},
          listerFor: (s) async => _Recording(MoLocalLister(s), listed));
      addTearDown(scanner.dispose);
      await store.setRoots(source, {'': anime});
      final settings = MoDownloadsSettings(secrets: MoSecretStore.memory());
      await settings.setMappings([MoPathMapping(qbitPrefix: anime, source: source, relPath: '')]);
      final reprocessed = <String>[];
      final importer = MoDownloadsImport(
        settings: settings,
        scanner: scanner,
        store: () async => store,
        recognition: _Spy(store, reprocessed),
      );
      final t = MoQbitTorrent(
        hash: 'h',
        name: '[G] Kusuriya no Hitorigoto - 04 [1080p].mkv',
        state: 'stalledUP',
        progress: 1,
        savePath: folder.path,
        contentPath: p.join(folder.path, '[G] Kusuriya no Hitorigoto - 04 [1080p].mkv'),
        completionOn: 1,
        tags: const ['moduo', 'bgm:568244', 'ep:4'],
      );
      expect(MoDownloadsImport.locate(t, await settings.mappings())!.relPath, '药屋少女的呢喃 第三季');
      final r = await importer.importFinished(t);
      expect(r.state, MoImportState.imported);
      expect(r.relPath, '药屋少女的呢喃 第三季');
      expect(listed.any((l) => l.contains('别的番')), isFalse, reason: '只扫这部番的文件夹');
      expect(reprocessed, ['药屋少女的呢喃 第三季'], reason: '组就是这部番的文件夹');
      final groups = await store.recognitionGroups();
      expect(groups.single.group.groupDir, '药屋少女的呢喃 第三季');
    });
  });
}

class _Recording extends MoLibraryLister {
  _Recording(this.inner, this.listed);
  final MoLibraryLister inner;
  final List<String> listed;
  @override
  MoSourceRef get source => inner.source;
  @override
  String get rootLocator => inner.rootLocator;
  @override
  Duration get minInterval => inner.minInterval;
  @override
  Future<List<MoListedEntry>> list(String locator) {
    listed.add(locator);
    return inner.list(locator);
  }

  @override
  Future<DateTime?> statDirectory(String locator) => inner.statDirectory(locator);
}

/// 记下要认哪一组（不联网）。
class _Spy extends MoLibraryRecognition {
  _Spy(MoLibraryStore store, this.reprocessed)
      : super(
          store: () async => store,
          settings: MoRecognitionSettings()..debugSet(enabled: false, promptAnswered: true),
          names: MoLibraryNames(),
        );
  final List<String> reprocessed;
  @override
  Future<void> reprocessGroup(MoSourceRef source, String groupDir, {bool force = true}) async => reprocessed.add(groupDir);
}
