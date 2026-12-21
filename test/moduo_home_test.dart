import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/app/app_page_ids.dart';
import 'package:nipaplay/app/unified_app_pages.dart';
import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:nipaplay/models/watch_history_model.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/home/mo_home_model.dart';
import 'package:nipaplay/moduo/home/mo_home_text.dart';
import 'package:nipaplay/moduo/home/mo_home_view.dart';
import 'package:nipaplay/moduo/home/mo_open_link_dialog.dart';
import 'package:nipaplay/moduo/player/mo_media_title.dart';
import 'package:nipaplay/moduo/shell/mo_file_drop.dart';
import 'package:nipaplay/moduo/shell/mo_open_file.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/home/mo_home_catalog.dart';
import 'package:nipaplay/moduo/library/mo_library_banners.dart';
import 'package:nipaplay/moduo/shell/mo_rail.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/shell/mo_shell.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';

WatchHistoryItem _item(
  String path, {
  double progress = 0,
  int position = 0,
  int duration = 0,
  DateTime? time,
  int? animeId,
  String? animeName,
  String? episodeTitle,
}) {
  return WatchHistoryItem(
    filePath: path,
    animeName: animeName ?? moTitleFromMediaPath(path),
    animeId: animeId,
    episodeTitle: episodeTitle,
    watchProgress: progress,
    lastPosition: position,
    duration: duration,
    lastWatchTime: time ?? DateTime(2026, 11, 13, 20),
  );
}

const _min = 60 * 1000;

final _now = DateTime(2026, 11, 13, 21);

const _dir = r'D:\anime\药屋少女的呢喃 第三季';
const _ep49 = '$_dir\\[字幕组] 药屋少女的呢喃 - 49 [1080p].mkv';
const _ep50 = '$_dir\\[字幕组] 药屋少女的呢喃 - 50 [1080p].mkv';
const _ep51 = '$_dir\\[字幕组] 药屋少女的呢喃 - 51 [1080p].mkv';

MoHomeData _sampleData() {
  return MoHomeData(
    resume: [
      MoResumeEntry(
        filePath: _ep51,
        title: moMediaFileName(_ep51),
        meta: '还剩 10 分钟',
        isNext: false,
        progress: 0.5,
        lastWatchTime: _now,
      ),
      MoResumeEntry(
        filePath: r'D:\anime\EVA\02.mkv',
        title: '02.mkv',
        meta: '未观看',
        isNext: true,
        progress: 0,
        lastWatchTime: _now,
      ),
    ],
    recent: const [
      MoPosterEntry(folderPath: r'D:\a\A', title: '药屋少女的呢喃 第三季', meta: '5 个视频 · 今天'),
      MoPosterEntry(folderPath: r'D:\a\B', title: '10月-新世纪星舰战士', meta: '2 个视频 · 昨天'),
    ],
    unseen: const [
      MoPosterEntry(folderPath: r'D:\a\B', title: '10月-新世纪星舰战士', meta: '2 个视频 · 未观看'),
    ],
    unseenFolderCount: 1,
  );
}

class _Calls {
  int openLink = 0;
  int history = 0;
  int library = 0;
  int addFolder = 0;
  int addRemote = 0;
  int pickScope = 0;
  int dismissScope = 0;
  int cancelScan = 0;
  int discover = 0;
  final played = <MoResumeEntry>[];
  final folders = <MoPosterEntry>[];
}

Widget _view(
  MoHomeData data, {
  bool loading = false,
  bool light = false,
  bool organizing = false,
  _Calls? calls,
  Widget? search,
  Widget? results,
  Widget? daily,
  Widget? browse,
  Widget? offCard,
  String? scanningSource,
  Widget? account,
}) {
  final c = calls ?? _Calls();
  return MaterialApp(
    theme: light ? AppTheme.lightTheme() : AppTheme.darkTheme(),
    home: Scaffold(
      body: MoHomeView(
        data: data,
        loading: loading,
        organizing: organizing,
        onPlay: c.played.add,
        onAddSource: () => c.addRemote++,
        onGoLibrary: () => c.library++,
        search: search,
        results: results,
        daily: daily,
        browse: browse,
        offCard: offCard,
        scanningSource: scanningSource,
        account: account,
      ),
    ),
  );
}

Future<void> _size(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  setUp(() {
    // 这些用例按 Bangumi 官方来源写；没选过来源时默认是摩多服务，另有用例（moduo_net_test）。
    MoNet.instance.bgmSource = MoBgmSource.official;
  });

  group('首页数据', () {
    test('没看完的集：继续播放，写还剩多久', () {
      final entries = moBuildResumeEntries(
        [
          _item(_ep49, progress: 1, position: 24 * _min, duration: 24 * _min,
              time: DateTime(2026, 11, 12)),
          _item(_ep50, progress: 0.5, position: 12 * _min, duration: 24 * _min,
              time: DateTime(2026, 11, 13)),
        ],
        siblings: (_) => const [_ep49, _ep50, _ep51],
      );
      expect(entries, hasLength(1));
      final e = entries.single;
      expect(e.filePath, _ep50);
      expect(e.isNext, isFalse);
      expect(e.progress, closeTo(0.5, 0.001));
      // 没识别的视频：标题是解析出的作品名，集数写在第二行。
      expect(e.meta, '第 50 集 · 还剩 12 分钟');
      expect(e.title, '药屋少女的呢喃');
      expect(e.tooltip, startsWith('继续播放 '));
      expect(e.tooltip, endsWith('[字幕组] 药屋少女的呢喃 - 50 [1080p].mkv'));
    });

    test('上一集看完了、下一集在文件夹里：「下一集」卡片，没有进度', () {
      final entries = moBuildResumeEntries(
        [
          _item(_ep49, progress: 1, position: 24 * _min, duration: 24 * _min),
        ],
        siblings: (_) => const [_ep49, _ep50, _ep51],
      );
      expect(entries, hasLength(1));
      expect(entries.single.filePath, _ep50);
      expect(entries.single.isNext, isTrue);
      expect(entries.single.progress, 0);
      expect(entries.single.meta, '第 50 集 · 未观看');
      expect(entries.single.title, '药屋少女的呢喃');
      expect(entries.single.tooltip, startsWith('播放 '));
    });

    test('最近看的那一集看完了、下一集早就看完了：往后找第一集没看完的', () {
      final entries = moBuildResumeEntries(
        [
          _item(_ep50, progress: 1, position: 24 * _min, duration: 24 * _min, time: DateTime(2026, 11, 10)),
          _item(_ep49, progress: 1, position: 24 * _min, duration: 24 * _min, time: DateTime(2026, 11, 13)),
        ],
        siblings: (_) => const [_ep49, _ep50, _ep51],
      );
      expect(entries.single.filePath, _ep51);
      expect(entries.single.isNext, isTrue);
    });

    test('最近看的那一集看完了、下一集以前看了一半：接着看下一集（按播放时间，不按集号）', () {
      final entries = moBuildResumeEntries(
        [
          _item(_ep50, progress: 0.3, position: 7 * _min, duration: 24 * _min, time: DateTime(2026, 11, 10)),
          _item(_ep49, progress: 1, position: 24 * _min, duration: 24 * _min, time: DateTime(2026, 11, 13)),
        ],
        siblings: (_) => const [_ep49, _ep50, _ep51],
      );
      expect(entries.single.filePath, _ep50);
      expect(entries.single.isNext, isFalse);
      expect(entries.single.progress, closeTo(7 / 24, 0.001));
    });

    test('「接下来播哪一集」只有一个函数——没播过时没有', () {
      WatchHistoryItem? none(int _) => null;
      expect(moNextToPlay<int>(const [1, 2, 3], historyOf: none, next: (e) => e < 3 ? e + 1 : null), isNull);
    });

    test('最后一集看完了、没有下一集：不出卡片', () {
      final entries = moBuildResumeEntries(
        [_item(_ep51, progress: 1, position: 24 * _min, duration: 24 * _min)],
        siblings: (_) => const [_ep49, _ep50, _ep51],
      );
      expect(entries, isEmpty);
    });

    test('同一文件夹只出一张卡；不同番剧按最后观看时间排', () {
      final entries = moBuildResumeEntries(
        [
          _item(_ep49, progress: 0.3, position: 5 * _min, duration: 24 * _min,
              time: DateTime(2026, 11, 10)),
          _item(_ep50, progress: 0.3, position: 5 * _min, duration: 24 * _min,
              time: DateTime(2026, 11, 11)),
          _item(r'D:\anime\EVA\01.mkv', progress: 0.2, position: 4 * _min,
              duration: 24 * _min, time: DateTime(2026, 11, 12)),
          // 扫描入库、没看过的记录不算。
          _item(r'D:\anime\Other\01.mkv', time: DateTime(2026, 11, 13)),
        ],
        siblings: (_) => const [],
      );
      expect(entries.map((e) => e.filePath),
          [r'D:\anime\EVA\01.mkv', _ep50]);
    });

    test('识别出番剧的：标题是番名；第二行只写「第 N 集」，集名放进悬停提示', () {
      final entries = moBuildResumeEntries(
        [
          _item(_ep50, progress: 0.5, position: 14 * _min, duration: 24 * _min,
              animeId: 123, animeName: '药屋少女的呢喃', episodeTitle: '第50话 测试'),
        ],
        siblings: (_) => const [],
      );
      expect(entries.single.title, '药屋少女的呢喃');
      expect(entries.single.meta, '第 50 集 · 还剩 10 分钟');
      expect(entries.single.tooltip, contains('第50话 测试'));
    });

    test('继续观看第二行的集：文件名里没有集号时认集名开头的「第 5 话」；纯集名不写', () {
      final d = MoMediaDisplayName.of(videoPath: r'D:/anime/Haikyuu S3 [2160p].mkv', animeId: 1, animeTitle: 'x', episodeTitle: '第5话 继续');
      expect(moResumeEpisode(d, r'D:/anime/Haikyuu S3 [2160p].mkv'), '第 5 集');
      final plain = MoMediaDisplayName.of(videoPath: r'D:/anime/Movie.mkv', animeId: 1, animeTitle: 'x', episodeTitle: '冒险结束');
      expect(moResumeEpisode(plain, r'D:/anime/Movie.mkv'), '');
    });

    test('继续观看第二行的集：媒体库认出的番写条目里的集号，不写文件名里的连续集号', () {
      const path = 'webdav://conn/2026年10月TV/药屋少女的呢喃 第三季/[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - 50 [WebRip 1080p HEVC-10bit AAC ASSx2].mkv';
      final old = MoMediaDisplayName.recognizedLookup;
      addTearDown(() => MoMediaDisplayName.recognizedLookup = old);
      MoMediaDisplayName.recognizedLookup =
          (p) => p == path ? (work: '药屋少女的呢喃 第三季', episodeTitle: '火鼠的皮衣', episodeNumber: 2.0) : null;
      expect(moResumeEpisode(MoMediaDisplayName.of(videoPath: path), path), '第 2 集');
      // 没认出来（媒体库里没有这个文件）：照旧写文件名里的集号
      MoMediaDisplayName.recognizedLookup = (_) => null;
      expect(moResumeEpisode(MoMediaDisplayName.of(videoPath: path), path), '第 50 集');
    });

    test('文件夹：最近添加按修改时间，还没开始看排除看过的', () {
      final folders = [
        MoLibraryFolder(
          path: _dir,
          name: '药屋少女的呢喃 第三季',
          videos: const [_ep49, _ep50],
          latestModified: DateTime(2026, 11, 12, 9),
        ),
        MoLibraryFolder(
          path: r'D:\anime\EVA',
          name: 'EVA',
          videos: const [r'D:\anime\EVA\01.mkv', r'D:\anime\EVA\02.mkv'],
          latestModified: DateTime(2026, 11, 13, 9),
        ),
        MoLibraryFolder(
          path: r'D:\anime\Empty',
          name: 'Empty',
          videos: const [],
          latestModified: DateTime(2026, 11, 13, 10),
        ),
      ];
      final result = moBuildFolderEntries(
        folders,
        [_item(_ep49.toUpperCase(), progress: 0.2, position: 3 * _min, duration: 24 * _min)],
        now: _now,
      );
      expect(result.recent.map((e) => e.title), ['EVA', '药屋少女的呢喃 第三季']);
      expect(result.recent.first.meta, '2 个视频 · 今天');
      expect(result.recent.last.meta, '2 个视频 · 昨天');
      expect(result.unseen.map((e) => e.title), ['EVA']);
      expect(result.unseen.single.meta, '2 个视频 · 未观看');
      expect(result.unseenCount, 1);
    });

    test('文案：日期、剩余时间、自然排序', () {
      expect(MoHomeText.today(DateTime(2026, 11, 12)), '11 月 12 日 周四');
      expect(MoHomeText.day(DateTime(2026, 11, 8), _now), '11 月 8 日');
      expect(MoHomeText.day(DateTime(2025, 1, 2), _now), '2025 年 1 月 2 日');
      expect(MoHomeText.remaining(const Duration(seconds: 30)), '还剩不到 1 分钟');
      expect(MoHomeText.unwatched(const Duration(minutes: 23)), '未观看 · 23 分钟');
      final names = ['10.mkv', '2.mkv', 'OVA.mkv', '01.mkv'];
      names.sort(moNaturalCompare);
      expect(names, ['01.mkv', '2.mkv', '10.mkv', 'OVA.mkv']);
    });

    test('拖放：只认视频文件，取第一个', () {
      expect(MoFileDrop.firstVideo([r'C:\a.txt', r'C:\b.MKV', r'C:\c.mp4']),
          r'C:\b.MKV');
      expect(MoFileDrop.firstVideo([r'C:\a.ass']), isNull);
      expect(moParseVideoLink('https://example.com/a.mkv'), isNotNull);
      expect(moParseVideoLink('magnet:?xt=urn:btih:abc'), isNull);
      expect(moParseVideoLink('example.com/a.mkv'), isNull);
    });

    test('拖放：视频哪里都播；有视频开着时字幕、弹幕文件照加载的规矩挂上；别的不处理', () {
      // 视频文件优先，不管有没有视频开着（正在放别的视频时换成它）。
      for (final has in [false, true]) {
        expect(MoFileDrop.classify([r'C:\a.ass', r'C:\b.mkv'], hasVideo: has), const MoDrop(MoDropKind.video, r'C:\b.mkv'));
      }
      expect(MoFileDrop.classify([r'C:\x\Show 01.SC.ASS'], hasVideo: true), const MoDrop(MoDropKind.subtitle, r'C:\x\Show 01.SC.ASS'));
      expect(MoFileDrop.classify([r'C:\a.srt'], hasVideo: true).kind, MoDropKind.subtitle);
      expect(MoFileDrop.classify([r'D:\dm\08.xml'], hasVideo: true), const MoDrop(MoDropKind.danmaku, r'D:\dm\08.xml'));
      expect(MoFileDrop.classify([r'D:\dm\08.json', r'D:\a.ass'], hasVideo: true).kind, MoDropKind.subtitle, reason: '字幕和弹幕一起拖进来时先挂字幕');
      // 没有视频开着：字幕、弹幕没地方挂，不处理；别的文件不处理。
      expect(MoFileDrop.classify([r'C:\a.ass'], hasVideo: false).kind, MoDropKind.none);
      expect(MoFileDrop.classify([r'D:\dm\08.xml'], hasVideo: false).kind, MoDropKind.none);
      expect(MoFileDrop.classify([r'C:\a.txt', r'C:\b.png'], hasVideo: true).kind, MoDropKind.none);
      expect(MoFileDrop.classify([r'C:\noext'], hasVideo: true).kind, MoDropKind.none);
      expect(MoFileDrop.classify(const [], hasVideo: true).kind, MoDropKind.none);
    });
  });

  group('首页界面', () {
    testWidgets('页头只有标题；继续观看一排；最近添加、未观看、日期、打开文件、打开链接都没有了', (tester) async {
      await _size(tester, const Size(1220, 800));
      final calls = _Calls();
      await tester.pumpWidget(_view(_sampleData(), calls: calls, daily: const Text('daily-slot'), browse: const Text('browse-slot')));
      await tester.pump();
      expect(find.text('首页'), findsOneWidget);
      expect(find.text('继续观看'), findsOneWidget);
      expect(find.text('下一集'), findsOneWidget);
      expect(find.text('还剩 10 分钟'), findsOneWidget);
      for (final gone in ['最近添加', '11 月 13 日 周五', '打开链接', '打开文件', '观看记录']) {
        expect(find.text(gone), findsNothing, reason: gone);
      }
      // 从上到下：继续观看、每日放送、分类浏览。
      final y = [find.text('继续观看'), find.text('daily-slot'), find.text('browse-slot')].map((f) => tester.getTopLeft(f).dy).toList();
      expect([...y]..sort(), y);
      await tester.tap(find.byKey(const ValueKey('mo-home-resume-card-$_ep51')));
      expect(calls.played.single.filePath, _ep51);
      expect(tester.takeException(), isNull);
    });

    testWidgets('联网开关没开：继续观看下面一张「浏览番剧需要连接 Bangumi」加「开启」，页头没有搜索框，不弹对话框', (tester) async {
      await _size(tester, const Size(1220, 800));
      SharedPreferences.setMockInitialValues({MoDiscoverSettings.enabledKey: false, MoDiscoverSettings.defaultOnKey: true});
      final settings = MoDiscoverSettings();
      await settings.load();
      await tester.pumpWidget(_view(_sampleData(), offCard: MoHomeOffCard(settings: settings)));
      await tester.pump();
      expect(find.text('找番需要连接 Bangumi'), findsOneWidget);
      expect(find.text('只发送筛选条件和搜索词'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-home-search')), findsNothing);
      expect(tester.widget<MoButton>(find.byKey(const ValueKey('mo-home-enable'))).kind, MoButtonKind.primary);
      expect(tester.getTopLeft(find.byKey(const ValueKey('mo-home-off'))).dy, greaterThan(tester.getTopLeft(find.text('继续观看')).dy));
      await tester.tap(find.byKey(const ValueKey('mo-home-enable')));
      await tester.pump();
      expect(settings.enabled, isTrue);
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('全新安装：「还没有番剧」（只有「添加来源」，不写打开文件）在上，联网开关那张卡片在下、键是次级的', (tester) async {
      await _size(tester, const Size(1440, 900));
      SharedPreferences.setMockInitialValues({MoDiscoverSettings.enabledKey: false, MoDiscoverSettings.defaultOnKey: true});
      final settings = MoDiscoverSettings();
      await settings.load();
      final calls = _Calls();
      await tester.pumpWidget(_view(const MoHomeData(libraryEmpty: true), calls: calls, offCard: MoHomeOffCard(settings: settings, primary: false)));
      await tester.pump();
      expect(find.text('首页'), findsOneWidget);
      expect(find.text('还没有番剧'), findsOneWidget);
      expect(find.text('添加本机文件夹、WebDAV 或 SMB'), findsOneWidget);
      expect(find.textContaining('拖'), findsNothing, reason: '不写拖放的提示');
      expect(find.text('Ctrl O'), findsNothing);
      expect(find.text('打开文件'), findsNothing);
      expect(find.byKey(const ValueKey('mo-home-open-file')), findsNothing);
      expect(tester.widget<MoButton>(find.byKey(const ValueKey('mo-home-enable'))).kind, MoButtonKind.secondary);
      expect(tester.getTopLeft(find.byKey(const ValueKey('mo-home-off'))).dy, greaterThan(tester.getTopLeft(find.byKey(const ValueKey('mo-home-empty'))).dy));
      await tester.tap(find.byKey(const ValueKey('mo-home-add-source')));
      expect(calls.addRemote, 1);
      // 卡片：raised 底、subtle 描边、圆角 8、内边距 16 × 20。
      final box = tester.widget<Container>(find.descendant(of: find.byKey(const ValueKey('mo-home-empty')), matching: find.byType(Container)).first);
      expect(box.padding, const EdgeInsets.symmetric(horizontal: 20, vertical: 16));
      expect(tester.takeException(), isNull);
    });

    testWidgets('没有番剧、正在扫描：卡片第二句换成「正在扫描 来源名…」，键换成次级的「去媒体库」', (tester) async {
      await _size(tester, const Size(1220, 800));
      final calls = _Calls();
      await tester.pumpWidget(_view(const MoHomeData(libraryEmpty: true), calls: calls, scanningSource: '客厅 NAS'));
      await tester.pump();
      expect(find.text('正在扫描 客厅 NAS…'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-home-add-source')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('mo-home-go-library')));
      expect(calls.library, 1);
    });

    testWidgets('页头：标题和中栏标题同一个位置、字号（左 20、行高 32 居中），搜索框靠右，头像在最右', (tester) async {
      await _size(tester, const Size(1440, 900));
      var taps = 0;
      await tester.pumpWidget(_view(_sampleData(),
          search: const SizedBox(key: ValueKey('search-slot'), height: 32, width: double.infinity),
          account: MoHomeAccountButton(name: null, onTap: () => taps++)));
      await tester.pump();
      final title = tester.widget<Text>(find.byKey(const ValueKey('mo-home-title')));
      expect(title.style!.fontSize, MoText.title.fontSize);
      expect(title.style!.fontWeight, MoFont.bold);
      // 中栏标题：左边距 MoMiddleStyle.inset + 8，上边距 20，32 高的一行里居中。
      final titleRect = tester.getRect(find.byKey(const ValueKey('mo-home-title')));
      expect(titleRect.left, MoMiddleStyle.inset + MoSpace.s4);
      expect(titleRect.center.dy, MoSpace.s7 + 16);
      // 继续观看也从左 20 起，和标题对齐。
      expect(tester.getTopLeft(find.text('继续观看')).dx, titleRect.left);
      final search = tester.getRect(find.byKey(const ValueKey('search-slot')));
      final avatar = tester.getRect(find.byKey(const ValueKey('mo-home-account')));
      expect(search.width, 440);
      expect(avatar.size, const Size(32, 32));
      expect(avatar.right, 1440 - MoHomeView.paddingX);
      expect(search.right, avatar.left - MoSpace.s5);
      expect(avatar.center.dy, titleRect.center.dy);
      // 没连账号：圆里写「登录」，点了去个人中心。
      expect(find.descendant(of: find.byKey(const ValueKey('mo-home-account')), matching: find.text('登录')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-home-account')));
      expect(taps, 1);
    });

    testWidgets('页头头像：连上账号时是名字的第一个字；联网开关关着（没有搜索框）时头像照样在最右', (tester) async {
      await _size(tester, const Size(1440, 900));
      await tester.pumpWidget(_view(_sampleData(), account: MoHomeAccountButton(name: '  星野 ', onTap: () {})));
      await tester.pump();
      expect(find.descendant(of: find.byKey(const ValueKey('mo-home-account')), matching: find.text('星')), findsOneWidget);
      expect(find.text('登录'), findsNothing);
      expect(tester.getRect(find.byKey(const ValueKey('mo-home-account'))).right, 1440 - MoHomeView.paddingX);
    });

    testWidgets('搜索时三块收起，换成搜索结果', (tester) async {
      await _size(tester, const Size(1220, 800));
      await tester.pumpWidget(_view(_sampleData(),
          search: const Text('search-slot'), results: const Text('results-slot'), daily: const Text('daily-slot'), browse: const Text('browse-slot')));
      await tester.pump();
      expect(find.text('search-slot'), findsOneWidget);
      expect(find.text('results-slot'), findsOneWidget);
      expect(find.text('继续观看'), findsNothing);
      expect(find.text('daily-slot'), findsNothing);
      expect(find.text('browse-slot'), findsNothing);
    });

    testWidgets('首次加载：继续观看的位置出骨架，不整页转圈；第一次启动整理旧数据时是一行「正在整理番剧资料…」', (tester) async {
      await _size(tester, const Size(1280, 800));
      await tester.pumpWidget(_view(const MoHomeData(), loading: true));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('mo-home-skeleton')), findsOneWidget);
      expect(find.byType(MoSkeleton), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('首页'), findsOneWidget);
      await tester.pumpWidget(_view(_sampleData(), organizing: true));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(MoOrganizingNotice), findsOneWidget);
      expect(find.text('继续观看'), findsNothing);
    });

    testWidgets('窄窗口：卡片的键折到下面，不溢出；浅色主题也能正常构建', (tester) async {
      await _size(tester, const Size(600, 600));
      await tester.pumpWidget(_view(const MoHomeData(libraryEmpty: true)));
      await tester.pump();
      expect(tester.getTopLeft(find.byKey(const ValueKey('mo-home-add-source'))).dy,
          greaterThan(tester.getBottomLeft(find.text('还没有番剧')).dy));
      expect(tester.takeException(), isNull);
      await _size(tester, const Size(1440, 900));
      await tester.pumpWidget(_view(_sampleData(), light: true));
      await tester.pump();
      expect(find.text('继续观看'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('媒体库的扫描横幅（从首页挪过来）', () {
    Widget banners({required bool roots, bool webdav = false}) => MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(body: MoLibraryBanners(hasRoots: () async => roots, onlyWebDav: () async => webdav)),
        );

    testWidgets('一个扫描目录都没选：「选择扫描范围」横幅；关掉以后记下来不再出', (tester) async {
      SharedPreferences.setMockInitialValues({MoRecognitionSettings.enabledKey: false});
      await tester.pumpWidget(banners(roots: false));
      await tester.pumpAndSettle();
      expect(find.textContaining('尚未选择扫描范围'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-home-scope-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-home-scope-banner')), findsNothing);
      expect((await SharedPreferences.getInstance()).getBool(MoLibraryBanners.scopeBannerDoneKey), isTrue);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(banners(roots: false));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-home-scope-banner')), findsNothing);
    });

    testWidgets('只有 WebDAV、还没扫过：「来源还没有扫描」加「去扫描」；选过目录的不出', (tester) async {
      SharedPreferences.setMockInitialValues({MoRecognitionSettings.enabledKey: false});
      await tester.pumpWidget(banners(roots: false, webdav: true));
      await tester.pumpAndSettle();
      expect(find.text('来源还没有扫描'), findsOneWidget);
      expect(find.text('去扫描'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      SharedPreferences.setMockInitialValues({MoRecognitionSettings.enabledKey: false});
      await tester.pumpWidget(banners(roots: true));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-home-scope-banner')), findsNothing);
    });

    testWidgets('扫描中的横幅：「正在扫描 来源名」、读了几个文件夹，和「取消」', (tester) async {
      var cancelled = 0;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
            body: MoHomeScanBanner(progress: const MoScanProgress(sourceLabel: '客厅 NAS', dirsRead: 23, added: 5), onCancel: () => cancelled++)),
      ));
      expect(find.text('正在扫描 客厅 NAS'), findsOneWidget);
      expect(find.text('已读 23 个文件夹，找到 5 个新视频'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-home-scan-cancel')));
      expect(cancelled, 1);
    });
  });

  group('打开链接', () {
    testWidgets('不是 http 链接时原地提示，合法时播放', (tester) async {
      await _size(tester, const Size(1280, 800));
      String? played;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => moShowOpenLinkDialog(
                context,
                onPlay: (url) async {
                  played = url;
                  return true;
                },
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('打开链接'), findsOneWidget);
      expect(find.text(MoHomeText.linkHint), findsOneWidget);
      await tester.enterText(
          find.byKey(const ValueKey('mo-open-link-input')), 'magnet:?xt=1');
      await tester.tap(find.byKey(const ValueKey('mo-open-link-play')));
      await tester.pumpAndSettle();
      expect(find.text(MoHomeText.linkInvalid), findsOneWidget);
      expect(played, isNull);
      await tester.enterText(find.byKey(const ValueKey('mo-open-link-input')),
          'http://127.0.0.1:8080/a.mkv');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('打开链接'), findsNothing);
      expect(played, 'http://127.0.0.1:8080/a.mkv');
    });

    testWidgets('Esc 取消', (tester) async {
      await _size(tester, const Size(1280, 800));
      var played = 0;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => moShowOpenLinkDialog(
                context,
                onPlay: (url) async {
                  played++;
                  return true;
                },
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('打开链接'), findsNothing);
      expect(played, 0);
    });
  });

  group('外框里的首页和拖放', () {
    final pages = buildUnifiedAppPages(
      availability: const AppPageAvailability(
        showWebDAV: false,
        showDownloader: true,
      ),
    );

    Widget frame(
      TabController controller, {
      void Function(List<String>)? onDrop,
      bool hasVideo = false,
      WidgetBuilder? home,
    }) {
      return MaterialApp(
        theme: AppTheme.darkTheme(),
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MoShellFrame(
          pageDefinitions: pages,
          pages: [for (final page in pages) Text('base:${page.id}')],
          tabController: controller,
          hasVideo: hasVideo,
          isMaximized: false,
          onMinimize: () {},
          onMaximizeRestore: () {},
          onClose: () {},
          onOpenSettings: () {},
          onStartWindowDrag: () {},
          onOpenFile: () {},
          onDropFiles: onDrop,
          homePageBuilder: (context, active, select) => home != null ? home(context) : Column(
            children: [
              Text('mo-home active=$active'),
              TextButton(
                onPressed: () => select(AppPageIds.mediaLibrary),
                child: const Text('go-library'),
              ),
            ],
          ),
        ),
      );
    }

    testWidgets('画布里的首页换成摩多的，其余页面照旧', (tester) async {
      await _size(tester, const Size(1280, 800));
      final controller = TabController(length: pages.length, vsync: tester);
      addTearDown(controller.dispose);
      await tester.pumpWidget(frame(controller));
      await tester.pumpAndSettle();
      expect(find.text('mo-home active=true'), findsOneWidget);
      expect(find.text('base:${AppPageIds.home}'), findsNothing);
      expect(find.text('打开文件'), findsNothing);
      await tester.tap(find.text('go-library'));
      await tester.pumpAndSettle();
      expect(controller.index, appPageIndexById(pages, AppPageIds.mediaLibrary));
    });

    testWidgets('首页页头的搜索框登记给 Ctrl F；按 Enter 去首页的搜索结果（画在首页上，进历史）', (tester) async {
      await _size(tester, const Size(1280, 800));
      final controller = TabController(length: pages.length, vsync: tester);
      addTearDown(controller.dispose);
      await tester.pumpWidget(frame(controller, home: (_) => const Material(child: Padding(padding: EdgeInsets.all(40), child: SizedBox(width: 400, child: MoHomeSearch())))));
      await tester.pumpAndSettle();
      final nav = tester.state<MoShellFrameState>(find.byType(MoShellFrame)).nav;
      final field = find.descendant(of: find.byKey(const ValueKey('mo-home-search')), matching: find.byType(EditableText));
      expect(tester.widget<EditableText>(field).focusNode.hasFocus, isFalse);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue, reason: 'Ctrl F');
      await tester.enterText(find.byKey(const ValueKey('mo-home-search')), '邮局');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(nav.current, const MoRoute.home(query: '邮局'));
      expect(controller.index, appPageIndexById(pages, AppPageIds.home), reason: '搜索结果画在首页上');
      expect(tester.widget<MoRail>(find.byType(MoRail)).items.first.selected, isTrue, reason: '入口栏上算首页');
      nav.back();
      await tester.pumpAndSettle();
      expect(nav.current, const MoRoute.home());
      expect(controller.index, appPageIndexById(pages, AppPageIds.home));
    });

    testWidgets('拖动时盖一层提示，松开交给外框，旧提示层不再出现', (tester) async {
      await _size(tester, const Size(1280, 800));
      final controller = TabController(length: pages.length, vsync: tester);
      addTearDown(controller.dispose);
      final dropped = <List<String>>[];
      await tester.pumpWidget(frame(controller, onDrop: dropped.add));
      await tester.pumpAndSettle();
      expect(MoFileDrop.claimed, isTrue);
      expect(find.byType(MoDropOverlay), findsNothing);
      MoFileDrop.dragging.value = true;
      await tester.pump();
      expect(find.byType(MoDropOverlay), findsOneWidget);
      expect(find.text('松开鼠标，开始播放'), findsOneWidget);
      expect(MoFileDrop.handleDrop([r'D:\a\01.mkv']), isTrue);
      await tester.pump();
      expect(find.byType(MoDropOverlay), findsNothing);
      expect(dropped.single, [r'D:\a\01.mkv']);
      await tester.pumpWidget(const SizedBox());
      expect(MoFileDrop.claimed, isFalse);
      expect(MoFileDrop.handleDrop([r'D:\a\01.mkv']), isFalse);
    });
  });
}

