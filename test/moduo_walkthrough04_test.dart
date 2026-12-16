import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/models/watch_history_model.dart';
import 'package:nipaplay/moduo/home/mo_home_library_index.dart';
import 'package:nipaplay/moduo/home/mo_home_model.dart';
import 'package:nipaplay/moduo/home/mo_home_view.dart';
import 'package:nipaplay/moduo/player/mo_subtitle_lift.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_overlay.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_text.dart';
import 'package:nipaplay/utils/app_theme.dart';

const _min = 60 * 1000;
const _dir = r'D:\anime\药屋少女的呢喃 第三季';
const _k49 = '$_dir\\[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - 49 [WebRip 1080p].mkv';
const _k50 = '$_dir\\[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - 50 [WebRip 1080p].mkv';
const _k51 = '$_dir\\[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - 51 [WebRip 1080p].mkv';
const _k53 = '$_dir\\[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - 53 [WebRip 1080p].mkv';
const _k53mp4 = '$_dir\\[Hanamoe Sub][Kusuriya no Hitorigoto][53][1080p][JPSC].mp4';
// 自然排序（底座给的顺序）：mp4 排在 mkv 前面也没关系，函数自己按集数排。
const _folder = [_k53mp4, _k49, _k50, _k51, _k53];

WatchHistoryItem _h(
  String path, {
  double progress = 0,
  int position = 0,
  int duration = 24 * _min,
  DateTime? time,
}) =>
    WatchHistoryItem(
      filePath: path,
      animeName: 'x',
      watchProgress: progress,
      lastPosition: position,
      duration: duration,
      lastWatchTime: time ?? DateTime(2026, 11, 13, 20),
    );

WatchHistoryItem _done(String path, {DateTime? time}) =>
    _h(path, progress: 1, position: 24 * _min, time: time);

void main() {
  group('文件夹卡播哪一集', () {
    test('都没看过：第一集', () {
      expect(moFolderNextVideo(_folder, const [])!.$1, _k49);
    });

    test('有没看完的：接着看（几集都没看完取最近看的）', () {
      final next = moFolderNextVideo(_folder, [
        _done(_k49),
        _h(_k50, progress: 0.3, position: 7 * _min, time: DateTime(2026, 11, 10)),
        _h(_k51, progress: 0.2, position: 5 * _min, time: DateTime(2026, 11, 12)),
      ])!;
      expect(next.$1, _k51);
      expect(next.$2?.lastPosition, 5 * _min);
    });

    test('否则第一个没看过的集', () {
      expect(moFolderNextVideo(_folder, [_done(_k49), _done(_k50)])!.$1, _k51);
    });

    test('同一集看完了一个版本就算看过', () {
      final next = moFolderNextVideo(
          _folder, [_done(_k49), _done(_k50), _done(_k51), _done(_k53)]);
      // 53 的 mp4 版本没看过，但 53 已经看过了：都看完了，回到第一集。
      expect(next!.$1, _k49);
    });

    test('空文件夹', () {
      expect(moFolderNextVideo(const [], const []), isNull);
    });

    test('文件夹卡的标题清洗、带上视频', () {
      final result = moBuildFolderEntries([
        MoLibraryFolder(
          path: r'D:\a\1995年TV\10月-新世纪星舰战士',
          name: '10月-新世纪星舰战士',
          videos: const [r'D:\a\1995年TV\10月-新世纪星舰战士\01.mkv'],
          latestModified: DateTime(2026, 11, 13),
        ),
      ], const [], now: DateTime(2026, 11, 13, 21));
      expect(result.recent.single.title, '新世纪星舰战士');
      expect(result.recent.single.videos, hasLength(1));
      expect(result.unseen.single.title, '新世纪星舰战士');
    });
  });

  group('继续观看按作品名合并', () {
    test('同一集本机和 WebDAV 各看过：只留最近看的那一张', () {
      const local = '$_dir\\[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - 50 [WebRip 1080p].mkv';
      const remote =
          'webdav://c1/2026年10月TV/药屋少女的呢喃 第三季/[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - 50 [WebRip 1080p].mkv';
      final entries = moBuildResumeEntries(
        [
          _h(local, progress: 0.3, position: 7 * _min, time: DateTime(2026, 11, 12)),
          _h(remote, progress: 0.4, position: 9 * _min, time: DateTime(2026, 11, 13)),
        ],
        siblings: (_) => const [],
      );
      expect(entries, hasLength(1));
      expect(entries.single.filePath, remote);
      // 合并后不再需要区分词。
      expect(entries.single.meta, '第 50 集 · 还剩 15 分钟');
    });

    test('不同作品照常各一张', () {
      final entries = moBuildResumeEntries(
        [
          _h(_k50, progress: 0.3, position: 7 * _min, time: DateTime(2026, 11, 12)),
          _h(r'D:\anime\EVA\01.mkv', progress: 0.3, position: 7 * _min, time: DateTime(2026, 11, 13)),
        ],
        siblings: (_) => const [],
      );
      expect(entries, hasLength(2));
    });
  });

  group('SMB 的下一集', () {
    const s1 = 'smb://n1/share/番剧/A/[G] A - 01 [1080p].mkv';
    const s2 = 'smb://n1/share/番剧/A/[G] A - 02 [1080p].mkv';

    tearDown(() {
      MoHomeLibraryIndex.smbListerForTest = null;
      MoHomeLibraryIndex.clearRemoteCache();
    });

    test('SMB 也列文件夹，有缓存', () async {
      var calls = 0;
      MoHomeLibraryIndex.smbListerForTest = (_) async {
        calls++;
        return const [s1, s2];
      };
      expect(await MoHomeLibraryIndex.siblingsOf(s1), [s1, s2]);
      expect(await MoHomeLibraryIndex.siblingsOf(s2), [s1, s2]);
      expect(calls, 1);
    });

    test('看完 01 时出 02 的「下一集」卡', () {
      final entries = moBuildResumeEntries([_done(s1)], siblings: (_) => const [s1, s2]);
      expect(entries.single.filePath, s2);
      expect(entries.single.isNext, isTrue);
    });
  });

  group('WebDAV 的下一集', () {
    const w49 = 'webdav://c1/2026年10月TV/药屋/[G] Kusuriya - 49 [1080p].mkv';
    const w50 = 'webdav://c1/2026年10月TV/药屋/[G] Kusuriya - 50 [1080p].mkv';

    tearDown(() {
      MoHomeLibraryIndex.webDavListerForTest = null;
      MoHomeLibraryIndex.clearRemoteCache();
    });

    test('列目录结果有缓存，第二次不再去列', () async {
      var calls = 0;
      MoHomeLibraryIndex.webDavListerForTest = (_) async {
        calls++;
        return const [w49, w50];
      };
      expect(await MoHomeLibraryIndex.siblingsOf(w49), [w49, w50]);
      expect(await MoHomeLibraryIndex.siblingsOf(w50), [w49, w50]);
      expect(calls, 1);
    });

    test('同时要两次只列一次', () async {
      var calls = 0;
      MoHomeLibraryIndex.webDavListerForTest = (_) async {
        calls++;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return const [w49, w50];
      };
      await Future.wait([
        MoHomeLibraryIndex.siblingsOf(w49),
        MoHomeLibraryIndex.siblingsOf(w50),
      ]);
      expect(calls, 1);
    });

    test('列失败：空列表，不报错，也不马上重试', () async {
      var calls = 0;
      MoHomeLibraryIndex.webDavListerForTest = (_) async {
        calls++;
        throw Exception('401');
      };
      expect(await MoHomeLibraryIndex.siblingsOf(w49), isEmpty);
      expect(await MoHomeLibraryIndex.siblingsOf(w49), isEmpty);
      expect(calls, 1);
    });

    test('看完 49 时出 50 的「下一集」卡；编码不同的路径也对得上', () {
      final entries = moBuildResumeEntries(
        [_done(w49)],
        siblings: (_) => [
          'webdav://c1/2026%E5%B9%B410%E6%9C%88TV/%E8%8D%AF%E5%B1%8B/%5BG%5D%20Kusuriya%20-%2049%20%5B1080p%5D.mkv',
          w50,
        ],
      );
      expect(entries.single.filePath, w50);
      expect(entries.single.isNext, isTrue);
      expect(entries.single.meta, startsWith('第 50 集'));
    });
  });

  group('首页卡片的界面', () {
    Widget view(MoHomeData data) {
      return MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: MoHomeView(
            data: data,
            loading: false,
            onPlay: (_) {},
            onAddSource: () {},
          ),
        ),
      );
    }

    final data = MoHomeData(
      resume: [
        MoResumeEntry(
          filePath: _k50,
          title: '药屋少女的呢喃 第三季',
          meta: '第 50 集 · 还剩 10 分钟',
          isNext: false,
          progress: 0.5,
          lastWatchTime: DateTime(2026, 11, 13),
        ),
      ],
      recent: const [
        MoPosterEntry(
          folderPath: _dir,
          title: '药屋少女的呢喃 第三季',
          meta: '5 个视频 · 今天',
          videos: _folder,
        ),
      ],
    );

    testWidgets('继续观看卡没有缩略图时是 movie_outlined（首页不再有文件夹卡）', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(view(data));
      expect(find.byIcon(Icons.movie_outlined), findsOneWidget);
      expect(find.byIcon(Icons.folder_outlined), findsNothing);
    });
  });

  group('字幕菜单语言名', () {
    test('用它自己的文字写', () {
      expect(moLanguageInOwnScript('繁体中文'), '繁體中文');
      expect(moLanguageInOwnScript('简体中文'), '简体中文');
      expect(moLanguageInOwnScript('日语'), '日本語');
      expect(moLanguageInOwnScript('英文'), 'English');
      expect(moLanguageInOwnScript('[Pre-T] 繁體中文 & 日語'), '[Pre-T] 繁體中文 & 日語');
    });
  });

  group('控制层出现时字幕上移', () {
    tearDown(MoSubtitleLift.reset);

    test('控制层出现：叠层上移 72，内核 sub-pos 按视频高度换算', () {
      MoSubtitleLift.update(controlsVisible: true, videoHeight: 720);
      expect(MoSubtitleLift.overlayLift.value, 72);
      expect(MoSubtitleLift.kernelLiftPercent, closeTo(10, 0.01));
      expect(MoSubtitleLift.kernelSubPos(100), '90');
      MoSubtitleLift.update(controlsVisible: false, videoHeight: 720);
      expect(MoSubtitleLift.overlayLift.value, 0);
      expect(MoSubtitleLift.kernelSubPos(100), '100');
    });

    test('不是贴底的字幕不挪', () {
      MoSubtitleLift.update(controlsVisible: true, videoHeight: 720);
      expect(MoSubtitleLift.kernelSubPos(20), '20');
      expect(MoSubtitleLift.overlayOffsetFor(30), 0);
      expect(MoSubtitleLift.overlayOffsetFor(90), 72);
      // 用户把位置调到 95：上移叠在它上面。
      expect(MoSubtitleLift.kernelSubPos(95), '85');
    });

    test('内核渲染 ASS 而底座是 override=no：上移期间临时 yes、字号设 1，隐藏后切回', () {
      expect(MoSubtitleLift.kernelOverride('no'), 'no');
      expect(MoSubtitleLift.kernelScale('1.30'), '1.30');
      MoSubtitleLift.update(controlsVisible: true, videoHeight: 720, kernelAss: true);
      expect(MoSubtitleLift.assOverrideForced, isTrue);
      expect(MoSubtitleLift.kernelOverride('no'), 'yes');
      expect(MoSubtitleLift.kernelScale('1.30'), '1.00');
      MoSubtitleLift.update(controlsVisible: false, videoHeight: 720, kernelAss: true);
      expect(MoSubtitleLift.assOverrideForced, isFalse);
      expect(MoSubtitleLift.kernelOverride('no'), 'no');
      expect(MoSubtitleLift.kernelScale('1.30'), '1.30');
      // 用户自己开了「特效字幕也套用样式」（force）：不动它。
      MoSubtitleLift.kernelOverride('force');
      MoSubtitleLift.update(controlsVisible: true, videoHeight: 720, kernelAss: true);
      expect(MoSubtitleLift.assOverrideForced, isFalse);
      expect(MoSubtitleLift.kernelOverride('force'), 'force');
      // 文字字幕（不是 ASS）：sub-pos 本来就生效，不打开覆盖。
      MoSubtitleLift.update(controlsVisible: true, videoHeight: 720, kernelAss: false);
      expect(MoSubtitleLift.kernelOverride('no'), 'no');
    });

    test('视频画面高度按宽高比算', () {
      expect(moVideoHeightIn(const Size(1600, 900), 16 / 9), 900);
      expect(moVideoHeightIn(const Size(1440, 900), 16 / 9), 810);
      expect(moVideoHeightIn(const Size(1440, 900), 0), 900);
    });

    testWidgets('叠层组件按位置平移', (tester) async {
      await tester.pumpWidget(const Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(children: [
          MoSubtitleLiftShift(position: 90, child: SizedBox(key: Key('low'), width: 10, height: 10)),
          MoSubtitleLiftShift(position: 10, child: SizedBox(key: Key('top'), width: 10, height: 10)),
        ]),
      ));
      final low0 = tester.getTopLeft(find.byKey(const Key('low')));
      final top0 = tester.getTopLeft(find.byKey(const Key('top')));
      MoSubtitleLift.update(controlsVisible: true, videoHeight: 720);
      await tester.pump();
      expect(tester.getTopLeft(find.byKey(const Key('low'))).dy, low0.dy - 72);
      expect(tester.getTopLeft(find.byKey(const Key('top'))), top0);
    });
  });
}
