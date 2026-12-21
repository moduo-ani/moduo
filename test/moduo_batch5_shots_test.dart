import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'moduo_canvas.dart';
import 'moduo_shot_dir.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/gestures.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_versions.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/app/app_page_ids.dart';
import 'package:nipaplay/app/unified_app_pages.dart';
import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:nipaplay/models/watch_history_model.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_account.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_parser.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_import.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_local_apps.dart';
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/home/mo_home_model.dart';
import 'package:nipaplay/moduo/discover/mo_discover_page.dart';
import 'package:nipaplay/moduo/home/mo_home_catalog.dart';
import 'package:nipaplay/moduo/home/mo_home_view.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_play_progress_store.dart' show MoProgressRow;
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/shell/mo_shell.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_parser.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_sub_shows.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/subscribe/mo_updates.dart';
import 'package:nipaplay/moduo/tracking/mo_bangumi_sync.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 下载页三栏、找番、首页的离线截图：显示器休眠时 PrintWindow 截不到实机，用真字体在测试里画。
/// 平时跳过；`MODUO_SHOTS_DIR=<目录>` 时存各状态 × 1440、1280、960，另加没有在运行、没有任务、浅色。
/// 外框是真的，数据都是编的（番名不是真实作品）。
const _fonts = <String, List<String>>{
  'Segoe UI': [r'C:\Windows\Fonts\segoeui.ttf', r'C:\Windows\Fonts\segoeuib.ttf'],
  'Microsoft YaHei UI': [r'C:\Windows\Fonts\msyh.ttc', r'C:\Windows\Fonts\msyhbd.ttc'],
  'Microsoft YaHei': [r'C:\Windows\Fonts\msyh.ttc', r'C:\Windows\Fonts\msyhbd.ttc'],
};

Future<void> _loadFonts() async {
  for (final e in _fonts.entries) {
    final l = FontLoader(e.key);
    for (final p in e.value) {
      l.addFont(Future.value(ByteData.sublistView(File(p).readAsBytesSync())));
    }
    await l.load();
  }
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 8; i++) {
    for (final rel in ['artifacts/material_fonts/materialicons-regular.otf', 'bin/cache/artifacts/material_fonts/materialicons-regular.otf']) {
      final f = File('${dir.path}/$rel');
      if (f.existsSync()) {
        await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())))).load();
        return;
      }
    }
    dir = dir.parent;
  }
}

final List<UnifiedAppPage> _pages = buildUnifiedAppPages(availability: const AppPageAvailability(showWebDAV: false, showDownloader: true));

const _subjects = {
  1: MoBgmSubject(id: 1, name: 'Hoshikuzu Post', nameCn: '星屑邮局', platform: 'TV', eps: 12),
  2: MoBgmSubject(id: 2, name: 'Shiosai Library', nameCn: '潮汐图书馆', platform: 'TV', eps: 12),
  3: MoBgmSubject(id: 3, name: 'Kamihikouki', nameCn: '纸飞机航线', platform: 'TV', eps: 12),
  4: MoBgmSubject(id: 4, name: 'Hokui 30', nameCn: '北纬三十度的雪', platform: 'TV', eps: 12),
};

MoQbitTorrent _t(String hash, int subject, int ep, String group, String state, double progress,
        {int dl = 0, int up = 0, int eta = 0, int uploaded = 0, double ratio = 0, int added = 0}) =>
    MoQbitTorrent(
      hash: hash,
      name: '[$group] ${_subjects[subject]!.nameCn} - ${ep.toString().padLeft(2, '0')} [1080p].mkv',
      state: state,
      progress: progress,
      size: 1288490188,
      dlspeed: dl,
      upspeed: up,
      eta: eta,
      uploaded: uploaded,
      ratio: ratio,
      numSeeds: 14,
      numComplete: 52,
      savePath: '/downloads/${_subjects[subject]!.nameCn}',
      tags: ['moduo', 'bgm:$subject', 'ep:$ep'],
      addedOn: 1763100000 - added * 3600,
    );

final _torrents = [
  _t('a9', 1, 9, '晨星字幕组', 'downloading', 0.62, dl: 2202009, up: 184320, eta: 180, uploaded: 100 << 20, ratio: 0.13),
  _t('b4', 2, 4, '纸鸢字幕社', 'downloading', 0.18, dl: 1153433, eta: 720, added: 1),
  _t('c3', 4, 3, '晨星字幕组', 'queuedDL', 0, added: 2),
  _t('d6', 3, 6, 'Lumen-Raws', 'error', 0.4, added: 3),
  _t('a8', 1, 8, '晨星字幕组', 'uploading', 1, up: 327680, uploaded: 1600 << 20, ratio: 1.24, added: 30),
  _t('a7', 1, 7, '晨星字幕组', 'stalledUP', 1, up: 98304, uploaded: 2700 << 20, ratio: 2.10, added: 200),
  _t('b3', 2, 3, '纸鸢字幕社', 'uploading', 1, up: 215040, uploaded: 1000 << 20, ratio: 0.82, added: 220),
  _t('d5', 3, 5, 'Lumen-Raws', 'stoppedUP', 1, uploaded: 500 << 20, ratio: 0.40, added: 300),
];

/// 找番用的假 Bangumi：每天都是同一批编的番，搜索给前两部。
/// 「连不上」：设了以后假 Bangumi 一律连不上。
bool _bgmDown = false;

/// 截图集的「加载中」：设了以后假 Bangumi 等它完成才回。
Completer<void>? _bgmGate;

http.Client _bgm() => MockClient((r) async {
      if (_bgmDown) throw const SocketException('down');
      if (_bgmGate != null) await _bgmGate!.future;
      Map<String, Object?> subject(int id) => {
            'id': id,
            'name': _subjects[id]?.name ?? 'Original $id',
            'name_cn': _subjects[id]?.nameCn ?? _extra[id] ?? '番剧 $id',
            'date': '2026-10-0${id % 7 + 1}',
            'platform': 'TV',
            'rating': {'rank': 100 + id, 'total': 1204, 'score': 7.0 + id / 10},
            'eps': 12,
            'summary': '',
          };
      final p = r.url.path;
      if (p == '/calendar') {
        return http.Response.bytes(
            utf8.encode(jsonEncode([
              for (var d = 1; d <= 7; d++)
                {
                  'weekday': {'id': d},
                  'items': [
                    for (final id in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12])
                      {
                        'id': id,
                        'name': _subjects[id]?.name ?? 'Original $id',
                        'name_cn': _subjects[id]?.nameCn ?? _extra[id],
                        'air_date': '2026-10-0${id % 7 + 1}',
                        'air_weekday': d,
                        'rating': {'total': 1000, 'score': 7.0 + id / 10},
                        'rank': 100 + id,
                      },
                  ],
                },
            ])),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }
      if (p == '/v0/search/subjects') {
        // 截图集的「搜索没有结果」：搜「qwerty」什么都没有。
        if (utf8.decode(r.bodyBytes).contains('qwerty')) {
          return http.Response.bytes(utf8.encode(jsonEncode({'total': 0, 'data': []})), 200, headers: {'content-type': 'application/json; charset=utf-8'});
        }
        return http.Response.bytes(utf8.encode(jsonEncode({'total': 3, 'data': [subject(1), subject(2), subject(5)]})), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }
      if (p == '/v0/subjects') {
        // 分类浏览：按类型给不同的几部，月份只认 10 月（本季）。
        final cat = r.url.queryParameters['cat'];
        final month = r.url.queryParameters['month'];
        final ids = month != null && month != '10' ? const <int>[] : cat == '5' ? const [6, 7] : const [1, 2, 3, 4, 5, 8];
        return http.Response.bytes(utf8.encode(jsonEncode({'total': ids.length, 'data': [for (final id in ids) subject(id)]})), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }
      // 截图 A-15：按制作公司浏览（官方来源列这家公司参与的动画；作品类型、日期是本机资料补上的样子）。
      http.Response json(Object v) => http.Response.bytes(utf8.encode(jsonEncode(v)), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      if (p == '/v0/persons/921') return json({'id': 921, 'name': '白砂动画', 'type': 2, 'career': [], 'summary': ''});
      if (p == '/v0/persons/921/characters') return json(const []);
      if (p == '/v0/persons/921/subjects') {
        return json([
          for (final id in const [1, 2, 3, 4, 5, 6, 7, 8])
            {
              'id': id,
              'type': 2,
              'staff': '动画制作',
              'name': _subjects[id]?.name ?? 'Original $id',
              'name_cn': _subjects[id]?.nameCn ?? _extra[id],
              'image': '',
              'platform': 'TV',
              'date': '${2026 - id ~/ 3}-10-0${id % 7 + 1}',
              'eps': 12,
            },
        ]);
      }
      final m = RegExp(r'^/v0/subjects/(\d+)$').firstMatch(p);
      if (m != null) {
        return http.Response.bytes(utf8.encode(jsonEncode(subject(int.parse(m[1]!)))), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }
      return http.Response('', 404);
    });

/// 常见制作公司（编的十家，本机存下的那一份）。
const _shotStudios = ['白砂动画', '青灯工作室', '北辰映像', '星野制作', '蓝鲸动画', '晴空工作室', '白昼映画', '夜航动画', '风车社', '远山动画'];

const _extra = {5: '群青调律师', 6: '雨后的温室', 7: '柠檬与指南针', 8: '海边的修表匠', 9: '夜行动物观察日记', 10: '末班电车以后', 11: '第七号候车室', 12: '玻璃瓶里的季风'};

MoSubscription _discSub(int subject) {
  final now = DateTime(2026, 11, 14);
  return MoSubscription(
    follow: MoFollow(id: 'fd$subject', subjectId: subject, title: 'x', createdAt: now, updatedAt: now),
    rule: MoRule(id: 'rd$subject', followId: 'fd$subject', createdAt: now, updatedAt: now),
  );
}

class _DiscSubs extends MoSubscriptions {
  _DiscSubs(this._list);
  final List<MoSubscription> _list;
  @override
  bool get loaded => true;
  @override
  Future<void> load() async {}
  @override
  List<MoSubscription> get subscriptions => _list;
}

class _Downloads extends MoDownloads {
  _Downloads({this.conn = MoDownloadsConnection.connected, this.list = const []})
      : super(
          settings: MoDownloadsSettings(secrets: MoSecretStore.memory()),
          managed: MoManagedQbit(
            apps: MoLocalApps(reg: (_) async => '', exists: (_) => false, environment: const {}, processes: (_) async => const []),
            secrets: MoSecretStore.memory(),
            dataDir: () async => Directory.systemTemp,
          ),
        );
  MoDownloadsConnection conn;
  List<MoQbitTorrent> list;
  bool notRunning = false;
  bool missing = false;
  bool alt = false;

  @override
  MoDownloadsConnection get connection => conn;
  @override
  bool get configured => true;
  @override
  bool get managedMode => true;
  @override
  bool get managedNotRunning => notRunning;
  @override
  bool get managedMissing => missing;
  @override
  MoQbitVersion? get version => const MoQbitVersion(app: 'v5.0.2', api: '2.11.2');
  @override
  MoQbitServerState get server => MoQbitServerState(dlSpeed: 3355443, upSpeed: 1153433, altSpeedLimits: alt);
  @override
  List<MoQbitTorrent> get torrents => list;
  @override
  int get activeCount => conn == MoDownloadsConnection.connected ? list.where((t) => t.status == MoQbitStatus.downloading).length : 0;
  @override
  MoImportOutcome importOf(MoQbitTorrent t) => t.finished
      ? (t.hash == 'd5' ? const MoImportOutcome(MoImportState.notInScope) : const MoImportOutcome(MoImportState.imported))
      : const MoImportOutcome(MoImportState.notFinished);
  @override
  MoBgmSubject? subjectOf(MoQbitTorrent t) => _subjects[t.subjectId];
  @override
  String? posterOf(MoQbitTorrent t) => null;
  @override
  String? posterOfSubject(int subjectId) => null;
  @override
  Future<List<MoQbitFile>> files(MoQbitTorrent t) async => [MoQbitFile(name: t.name, size: t.size)];
  @override
  Future<List<MoQbitTracker>?> trackersOf(MoQbitTorrent t) async => const [];
  @override
  String? localFolderOfSync(MoQbitTorrent t) => null;
  @override
  ({MoSourceRef source, String relPath})? mapPath(String qbitPath) => (source: const MoSourceRef(MoSourceKind.webdav, 'nas', label: '客厅 NAS'), relPath: 'anime');
  @override
  void setVisible(bool visible) {}
  @override
  Future<void> load() async {}
  @override
  Future<String> defaultSavePath() async => '/downloads/';

  // 添加下载对话框里认番（截图 E-16）：名字里有「星屑邮局」的认成它的第几集，不联网。
  @override
  Future<MoDownloadGuess?> guess(String torrentName) async {
    if (!torrentName.contains('星屑邮局')) return null;
    final ep = RegExp(r' - (\d+) ').firstMatch(torrentName)?.group(1);
    return MoDownloadGuess(subject: _subjects[1]!, episode: ep == null ? null : double.parse(ep));
  }
}

class _Updates extends MoUpdates {
  ({bool stopped, Duration lasted})? now;
  void set(({bool stopped, Duration lasted})? v) {
    now = v;
    notifyListeners();
  }

  @override
  ({bool stopped, Duration lasted})? outage() => now;
}

class _Feeds extends MoFeeds {
  _Feeds(this.views) : super(secrets: MoSecretStore.memory());
  List<MoFeedView> views;
  @override
  bool get loaded => true;
  @override
  List<MoFeedView> get feeds => views;
  @override
  MoFeedView? view(String id) => views.where((v) => v.feed.id == id).firstOrNull;
  @override
  Future<void> load() async {}
}

/// 「全部订阅」的八部番（编的）：放送到第 8 集的、放完的、两季的、一百多集的、一千多集的、自己关的、停下的、没认出是哪部番的。
class _Shows {
  static final _day = DateTime(2026, 11, 14);
  static const titles = {1: '星屑邮局', 2: '潮汐图书馆', 3: '夜行动物观察日记', 4: '机械鲸落', 5: '港町事件簿', 6: '北纬三十度的雪', 7: '纸飞机航线'};
  static const eps = {1: 8, 2: 13, 3: 26, 4: 148, 5: 1150, 6: 3, 7: 6};

  static List<int> _files(int id) => [
        for (final i in switch (id) {
          1 => [1, 2, 3, 4],
          2 => [for (var i = 1; i <= 13; i++) i],
          3 => [for (var i = 4; i <= 25; i++) i],
          4 => [for (var i = 1; i <= 147; i++) if (i != 58) i],
          5 => [for (var i = 1; i <= 1149; i++) if (!const {88, 203, 391, 512, 700, 829, 1013}.contains(i)) i],
          6 => [1, 2],
          _ => [1, 2, 3, 4],
        })
          i,
      ];

  /// 看到第几集，后一集看了一半。
  static const _seen = {1: 2, 2: 9, 3: 20, 4: 40, 5: 1145, 6: 1, 7: 4};
  static const _half = {1, 2, 3, 5};
  static String _path(int id, int ep) => 'D:/v/$id/$ep.mkv';

  static MoSubSources get sources => MoSubSources(
        files: (id) async => [
          for (final i in _files(id))
            MoSubjectFile(
                source: const MoSourceRef(MoSourceKind.local, 's'),
                relPath: '$id/$i.mkv',
                dirPath: '$id',
                name: '$i.mkv',
                locator: '$i',
                playablePath: _path(id, i),
                episodeId: id * 10000 + i),
        ],
        chapters: (id) async => [
          for (var i = 1; i <= eps[id]!; i++)
            MoBgmEpisode(id: id * 10000 + i, type: 0, sort: i.toDouble(), ep: i.toDouble(), airdate: id == 5 && i == eps[id] ? DateTime.now().toIso8601String().substring(0, 10) : '${2026 - (eps[id]! - i) ~/ 50}-01-01'),
        ],
        freshChapters: (_) async => null,
        subject: (_) async => null,
        history: () async => [
          for (final id in titles.keys)
            for (final i in _files(id))
              if (i <= _seen[id]! || (i == _seen[id]! + 1 && _half.contains(id)))
                WatchHistoryItem(
                    filePath: _path(id, i),
                    animeName: '',
                    watchProgress: i <= _seen[id]! ? 1 : 0.5,
                    lastPosition: i <= _seen[id]! ? 1440000 : 720000,
                    duration: 1440000,
                    lastWatchTime: _day),
        ],
        gone: (_) async => {
          3: {for (var i = 1; i <= 3; i++) 30000 + i: MoProgressRow(key: '$i', positionMs: 1440000, durationMs: 1440000, completed: true, updatedAt: _day)},
        },
      );

  static MoQbitTorrent _task(int id, int ep, String state, double progress) => MoQbitTorrent(
      hash: 's$id-$ep',
      name: '[晨星字幕组] ${titles[id]} - $ep [1080p].mkv',
      state: state,
      progress: progress,
      size: 1288490188,
      dlspeed: state == 'downloading' ? 2202009 : 0,
      tags: ['moduo', 'bgm:$id', 'ep:$ep'],
      addedOn: 1763100000);
  static final tasks = [
    _task(1, 6, 'error', 0.4),
    _task(1, 7, 'downloading', 0.4),
    _task(1, 8, 'queuedDL', 0),
    _task(3, 26, 'downloading', 0.3),
    _task(4, 148, 'downloading', 0.4),
  ];

  static MoSubscription _sub(String id, int? subject, String group, String feed, {bool auto = true, String? paused}) => MoSubscription(
        follow: MoFollow(id: 'f$id', subjectId: subject, title: titles[subject] ?? 'Kumo no Ue no Tegami', createdAt: _day, updatedAt: _day),
        rule: MoRule(
            id: id,
            followId: 'f$id',
            feedIds: [feed],
            aliases: const ['x'],
            groups: [if (group.isNotEmpty) group],
            feedScoped: true,
            auto: auto,
            pausedReason: paused,
            createdAt: _day,
            updatedAt: _day),
      );
  static final subs = [
    _sub('w1', 1, '晨星字幕组', 'm'),
    _sub('w2', 2, '晨星字幕组', 'm'),
    _sub('w3', 2, '纸鸢字幕社', 'm'),
    _sub('w4', 3, '晨星字幕组', 'm'),
    _sub('w5', 3, 'Lumen-Raws', 'm', auto: false, paused: 'otherWork:潮汐图书馆'),
    _sub('w6', 4, '纸鸢字幕社', 'm'),
    _sub('w7', 5, 'Lumen-Raws', 'n'),
    _sub('w8', 6, '晨星字幕组', 'm', auto: false),
    _sub('w9', 7, 'Lumen-Raws', 'm', auto: false, paused: 'cap'),
    _sub('w10', null, '', 'p'),
  ];
  static List<MoFeedView> get feeds => [
        for (final (id, origin, items) in [
          ('m', 'site:mikan', null),
          ('n', 'site:mikan', _items('Lumen-Raws', '港町事件簿', const [1148, 1149])),
          ('p', 'user', null),
        ])
          MoFeedView(feed: MoFeed(id: id, host: 'rss.example.com', secretKey: 'k', origin: origin, siteKey: '$id:1', createdAt: _day, updatedAt: _day), items: items),
      ];
}

class _ShowsTracking extends MoTracking {
  @override
  Future<MoTrackRecord> record(int id) async => MoTrackRecord(subjectId: id, watched: {
        if (_Shows.titles.containsKey(id))
          for (var i = 1; i <= _Shows._seen[id]!; i++) id * 10000 + i,
      });
}

class _Subs extends MoSubscriptions {
  _Subs(MoFeeds feeds, MoDownloads downloads) : super(feeds: feeds, downloads: downloads, tracking: _ShowsTracking());
  final List<MoSubscription> list = [];
  final List<MoItemRecord> recs = [];
  @override
  bool get loaded => true;
  @override
  List<MoSubscription> get subscriptions => List.unmodifiable(list);
  @override
  Future<void> load() async {}
  @override
  MoAddedState addedStateOf(MoItemRecord r) => MoAddedState.inQbit;
  @override
  Future<MoEvalContext> contextFor({int? subjectId, String? ruleId}) async {
    final mine = [for (final r in recs) if (r.ruleId == ruleId) r];
    return MoEvalContext(
      addedKeys: {for (final r in mine) r.keyHash},
      addedEpisodes: {for (final r in mine) if (r.episode != null) r.episode!},
      addedStates: {for (final r in mine) r.keyHash: MoAddedState.inQbit},
    );
  }

  @override
  Future<List<MoItemRecord>> records({String? ruleId, String? state, int limit = 500}) async => [
        for (final r in recs.reversed)
          if ((ruleId == null || r.ruleId == ruleId) && (state == null || r.state == state)) r,
      ].take(limit).toList();

  void add(int subject, String group, String feedId, {bool paused = false}) {
    final now = DateTime(2026, 11, 14);
    final i = list.length;
    final title = _subjects[subject]!.nameCn;
    list.add(MoSubscription(
      follow: MoFollow(id: 'f$i', subjectId: subject, title: title, createdAt: now, updatedAt: now),
      rule: MoRule(
        id: 'r$i',
        followId: 'f$i',
        feedIds: [feedId],
        aliases: [title],
        groups: [group],
        resolutions: const ['1080p'],
        feedScoped: true,
        auto: false,
        pausedReason: paused ? 'cap' : null,
        createdAt: now,
        updatedAt: now,
      ),
    ));
  }
}

MoFeed _feed(String id, String label, String host, {String? error}) => MoFeed(
      id: id,
      label: label,
      host: host,
      secretKey: 'k-$id',
      lastFetch: DateTime(2026, 11, 15, 20),
      lastOk: DateTime(2026, 11, 15, 20),
      lastError: error,
      failures: error == null ? 0 : 1,
      itemCount: 6,
      createdAt: DateTime(2026, 11, 1),
      updatedAt: DateTime(2026, 11, 15),
    );

List<MoFeedItem> _items(String group, String name, List<int> eps) => [
      for (final e in eps)
        MoFeedItem(
          title: '[$group] $name - ${e.toString().padLeft(2, '0')} [1080p][简体内嵌].mkv',
          guid: '$group-$name-$e',
          magnet: 'magnet:?xt=urn:btih:${(e.toString() * 40).substring(0, 40)}',
          size: 600 << 20,
          published: DateTime(2026, 11, 15).subtract(Duration(days: 7 * (eps.last - e))),
        ),
    ];

void main() {
  final out = moShotDir('MODUO_SHOTS_DIR');
  final skip = out == null;
  final key = GlobalKey();
  MoSeriesIndex? index;
  MoAutoDownloader? auto;
  var updates = _Updates();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }
    await t.pump(const Duration(seconds: 1));
  }

  Future<void> shot(WidgetTester t, String name) async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final bytes = await t.runAsync(() async {
      final img = await boundary.toImage(pixelRatio: 1);
      return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    });
    File('$out/$name.png').writeAsBytesSync(bytes!);
  }

  Future<(MoShellFrameState, _Downloads, _Subs)> host(WidgetTester t,
      {required Size size,
      bool light = false,
      List<MoQbitTorrent>? list,
      bool notRunning = false,
      bool missing = false,
      bool alt = false,
      bool noSubs = false,
      bool shows = false,
      // false：用例自己已经垫好了追番记录和同步。
      bool ownTracking = true,
      bool homeLibrary = false,
      bool discoverOn = true,
      MoHomeData? home,
      bool organizing = false,
      MoDownloadsConnection? conn}) async {
    await t.runAsync(_loadFonts);
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final d = _Downloads(list: list ?? _torrents, conn: notRunning ? MoDownloadsConnection.unreachable : MoDownloadsConnection.connected)
      ..notRunning = notRunning
      ..missing = missing
      ..alt = alt;
    if (conn != null) d.conn = conn;
    final star = _items('晨星字幕组', '星屑邮局', [7, 8, 9, 10]);
    final tide = _items('纸鸢字幕社', '潮汐图书馆', [3, 4]);
    final snow = _items('晨星字幕组', '北纬三十度的雪', [1, 2, 3]);
    final plane = _items('Lumen-Raws', '纸飞机航线', [5, 6]);
    final feeds = _Feeds([
      MoFeedView(feed: _feed('s1', '星屑邮局 · 晨星字幕组', 'mikanani.me'), items: star),
      MoFeedView(feed: _feed('s2', '潮汐图书馆 · 纸鸢字幕社', 'mikanani.me'), items: tide),
      MoFeedView(feed: _feed('s4', '北纬三十度的雪 · 晨星字幕组', 'mikanani.me'), items: snow),
      MoFeedView(feed: _feed('s3', 'Lumen-Raws', 'acg.example', error: '连不上 acg.example'), items: plane),
    ]);
    final subs = _Subs(feeds, d);
    if (!noSubs) {
      subs
      ..add(1, '晨星字幕组', 's1')
      ..add(2, '纸鸢字幕社', 's2')
      ..add(4, '晨星字幕组', 's4')
      ..add(3, 'Lumen-Raws', 's3', paused: true);
    }
    if (shows) {
      subs.list
        ..clear()
        ..addAll(_Shows.subs);
      feeds.views = _Shows.feeds;
      d.list = _Shows.tasks;
      MoSubSources.debugInstance = _Shows.sources;
    }
    // 已经加过的集（编的记录）：星屑邮局 7–9、潮汐图书馆 3–4、北纬 1–3、纸飞机 5–6。
    for (final (rule, feed, items) in [('r0', 's1', star.take(3)), ('r1', 's2', tide), ('r2', 's4', snow), ('r3', 's3', plane)]) {
      for (final (i, it) in items.indexed) {
        subs.recs.add(MoItemRecord(
          feedId: feed,
          keyHash: it.keyHash,
          title: it.title,
          episode: double.tryParse(RegExp(r' - (\d+) ').firstMatch(it.title)!.group(1)!),
          ruleId: rule,
          state: 'added',
          reason: 'auto',
          seenAt: it.published!,
          actedAt: it.published!.add(Duration(minutes: 5 + i)),
        ));
      }
    }
    MoDownloads.debugInstance = d;
    MoFeeds.debugInstance = feeds;
    MoSubscriptions.debugInstance = subs;
    // 番剧页要读看过哪几集：不去开真的库。
    if (ownTracking) {
      MoTracking.debugInstance = subs.tracking;
      sqfliteFfiInit();
      final synced = (await t.runAsync(() => MoFeedStore.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi)))!;
      MoBangumiSync.debugInstance = MoBangumiSync(tracking: subs.tracking, store: () async => synced);
    }
    MoAutoDownloader.debugInstance = auto = MoAutoDownloader(subs: subs, feeds: feeds, downloads: d, settings: MoAutoSettings(), updates: updates = _Updates());
    // 找番卡片的追番状态（编的）：星屑邮局在看、潮汐图书馆想看、纸飞机航线看过、北纬三十度的雪搁置、群青调律师抛弃。
    MoSeriesIndex.debugInstance = index = MoSeriesIndex(
        load: () async => [
              for (final (id, c) in const [(1, MoCollection.doing), (2, MoCollection.wish), (3, MoCollection.done), (4, MoCollection.onHold), (5, MoCollection.dropped)])
                MoSeriesEntry(subjectId: id, name: _subjects[id]?.nameCn ?? _extra[id]!, collection: c, fileEpisodes: {1}),
            ],
        unrecognized: () async => 0);
    await t.runAsync(() => index!.refresh());
    final discSettings = MoDiscoverSettings();
    await t.runAsync(() => discSettings.setEnabled(discoverOn));
    MoDiscoverSettings.debugInstance = discSettings;
    MoDiscoverPosters.debugInstance = MoDiscoverPosters(dir: () async => Directory.systemTemp, enabled: () => false);
    MoDiscover.debugInstance = MoDiscover(
      repository: () async => MoBangumiRepository(
        MoBangumiClient(httpClient: _bgm(), version: '0.1', enabled: () => false, discoverEnabled: () => true, delay: (_) async {}),
        MoMemoryBangumiCache(),
      ),
      libraryCounts: () async => const {},
      subs: _DiscSubs([_discSub(1), _discSub(2)]),
      settings: discSettings,
    );
    final controller = TabController(length: _pages.length, vsync: t, initialIndex: appPageIndexById(_pages, AppPageIds.torrent));
    addTearDown(controller.dispose);
    await t.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: light ? AppTheme.lightTheme() : AppTheme.darkTheme(),
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MoShellFrame(
          pageDefinitions: _pages,
          pages: [for (final p in _pages) Center(child: Text(p.id))],
          tabController: controller,
          hasVideo: false,
          isMaximized: false,
          onMinimize: () {},
          onMaximizeRestore: () {},
          onClose: () {},
          onOpenSettings: () {},
          onStartWindowDrag: () {},
          onOpenFile: () {},
          // 圆形小窗播放层以外一直在：没有视频时右下角是空的圆，截图集里每屏都该有。
          playerFrameBuilder: (context) => const ColoredBox(color: Colors.black),
          // 首页照 MoHomePage 拼：继续观看是编的，其余三块用真的 moHomeCatalogParts。
          // 外框传进来的 context 在 MoNavScope 上面：套一层 Builder，才拿得到 MoNav、跟着路由（首页搜索）重建。
          homePageBuilder: (_, active, select) => Builder(builder: (context) {
            final nav = MoNav.maybeOf(context);
            final r = nav?.current;
            final data = home ?? (homeLibrary ? _homeData() : const MoHomeData(libraryEmpty: true));
            final parts = moHomeCatalogParts(
              settings: MoDiscoverSettings.instance,
              discover: MoDiscover.instance,
              posters: MoDiscoverPosters.instance,
              seriesIndex: MoSeriesIndex.instance,
              nav: nav,
              query: r is MoHomeRoute ? r.query : null,
              libraryEmpty: data.libraryEmpty && data.resume.isEmpty,
            );
            return MoHomeView(
              data: data,
              loading: false,
              organizing: organizing,
              onPlay: (_) {},
              onAddSource: () {},
              search: parts.search,
              results: parts.results,
              daily: parts.daily,
              browse: parts.browse,
              offCard: parts.offCard,
              // 页头最右的头像：截图集里没连账号，圆里写「登录」（MoHomePage 接的是 Bangumi 账号）。
              account: MoHomeAccountButton(name: null, onTap: () => select(AppPageIds.account)),
            );
          }),
        ),
      ),
    ));
    await settle(t);
    final state = t.state<MoShellFrameState>(find.byType(MoShellFrame));
    state.nav.visit(const MoRoute.downloads());
    await settle(t);
    return (state, d, subs);
  }

  Future<void> finish(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
    // 识别默认开着：启动 1 分钟后的例行识别会再排一个 24 小时的，收尾时停掉。
    MoLibraryRecognition.instance.debugCancelTimers();
    MoBangumiSync.instance.dispose();
    MoBangumiSync.debugInstance = null;
    index?.dispose();
    index = null;
    // 有开着的订阅时它有定时器。
    auto?.dispose();
    auto = null;
    MoAutoDownloader.debugInstance = null;
    MoSeriesIndex.debugInstance = null;
    MoDownloads.debugInstance = null;
    MoFeeds.debugInstance = null;
    MoSubscriptions.debugInstance = null;
    MoSubSources.debugInstance = null;
    MoTracking.debugInstance = null;
    MoDiscover.debugInstance = null;
    MoDiscoverSettings.debugInstance = null;
    MoDiscoverPosters.debugInstance = null;
  }

  for (final size in const [Size(1440, 900), Size(1280, 800), Size(960, 600)]) {
    final w = size.width.toInt();
    testWidgets('下载 $w', (t) async {
      final (state, _, subs) = await host(t, size: size);
      await shot(t, '$w-01-任务');
      await t.tap(find.text('星屑邮局 第 9 集'));
      await settle(t);
      await shot(t, '$w-02-任务详情');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(t);
      state.nav.go(const MoRoute.downloads(view: MoDlView.subscriptions));
      await settle(t);
      await shot(t, '$w-04-全部订阅');
      state.nav.go(const MoRoute.downloads(view: MoDlView.feeds));
      await settle(t);
      await shot(t, '$w-05-订阅源');
      state.nav.go(const MoRoute.downloads(view: MoDlView.records));
      await settle(t);
      await shot(t, '$w-06-记录');
      await finish(t);
    }, skip: skip);
  }

  for (final size in const [Size(1440, 900), Size(1280, 800), Size(960, 600)]) {
    final w = size.width.toInt();
    testWidgets('下载 全部订阅 $w', (t) async {
      final (state, _, _) = await host(t, size: size, shows: true);
      state.nav.go(const MoRoute.downloads(view: MoDlView.subscriptions));
      await settle(t);
      await shot(t, '$w-04b-全部订阅-八部');
      if (w == 1440) {
        await t.tap(find.byKey(const ValueKey('mo-auto-master')));
        await settle(t);
        await shot(t, '1440-04c-全部订阅-全部暂停');
        await t.tap(find.byKey(const ValueKey('mo-auto-master')));
        await settle(t);
        for (final (stopped, name) in const [(true, '1440-04d-全部订阅-服务没有检查'), (false, '1440-04e-全部订阅-连不上服务')]) {
          updates.set((stopped: stopped, lasted: const Duration(hours: 3)));
          await settle(t);
          await shot(t, name);
        }
      }
      await finish(t);
    }, skip: skip);
  }

  testWidgets('下载 没有在运行、没有任务', (t) async {
    for (final size in const [Size(1440, 900), Size(960, 600)]) {
      await host(t, size: size, notRunning: true);
      await shot(t, '${size.width.toInt()}-07-没有在运行');
      await finish(t);
    }
    await host(t, size: const Size(1440, 900), list: const []);
    await shot(t, '1440-08-没有任务');
    await finish(t);
  }, skip: skip);

  testWidgets('下载 浅色', (t) async {
    await host(t, size: const Size(1440, 900), light: true);
    await t.tap(find.text('星屑邮局 第 9 集'));
    await settle(t);
    await shot(t, '浅色-1440-任务详情');
    await finish(t);
  }, skip: skip);

  testWidgets('下载 补的状态：没有订阅、限速开着、连接诊断、黄红横幅、悬停', (t) async {
    await host(t, size: const Size(1440, 900), noSubs: true, alt: true);
    await shot(t, '1440-10-没有订阅-限速开着');
    await t.tap(find.byKey(const ValueKey('mo-dl-diag')));
    await settle(t);
    await shot(t, '1440-11-连接诊断');
    await finish(t);
    await host(t, size: const Size(1440, 900), missing: true, conn: MoDownloadsConnection.unreachable);
    await shot(t, '1440-12-黄横幅-没找到');
    await finish(t);
    await host(t, size: const Size(1440, 900), conn: MoDownloadsConnection.authFailed);
    await shot(t, '1440-13-红横幅-登录被拒');
    await finish(t);
    await host(t, size: const Size(1440, 900));
    // 测试里默认是触屏的高亮方式，悬停不显示；换成鼠标的（实机的桌面就是这样）。
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
    final g = await t.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: t.getCenter(find.text('潮汐图书馆 第 4 集')));
    await t.pump();
    await g.moveTo(t.getCenter(find.text('潮汐图书馆 第 4 集')));
    await settle(t);
    await shot(t, '1440-14-悬停任务行');
    await g.moveTo(t.getCenter(find.byKey(const ValueKey('mo-dl-tab-subs'))));
    await settle(t);
    await shot(t, '1440-15-悬停中栏订阅');
    await g.removePointer();
    await finish(t);
  }, skip: skip);

  for (final size in const [Size(1440, 900), Size(960, 600)]) {
    testWidgets('找番 ${size.width.toInt()}', (t) async {
      final (state, _, _) = await host(t, size: size);
      state.nav.go(const MoRoute.browse());
      await settle(t);
      await settle(t);
      await shot(t, '${size.width.toInt()}-20-找番-追番标记');
      state.nav.go(const MoRoute.home(query: '邮局'));
      await settle(t);
      await settle(t);
      await shot(t, '${size.width.toInt()}-21-找番-搜索结果');
      await finish(t);
    }, skip: skip);
  }

  // ------------------------------------------------------------------ 截图集
  // `MODUO_CANVAS_DIR=<目录> flutter test test/moduo_batch5_shots_test.dart --plain-name 截图集`。
  Future<void> cv(WidgetTester t, String id, String state, String note, {String page = '首页', int width = 1440, bool light = false, required String test}) =>
      moCanvasShot(t, key, id: id, page: page, state: state, note: note, test: test, width: width, light: light);
  const homeData = '继续观看 4 部（编的），每日放送是假 Bangumi 的放送表（每天 12 部），联网开关开着';

  for (final size in const [Size(1440, 900), Size(960, 600)]) {
    final w = size.width.toInt();
    final test = '截图集 A 首页 $w';
    testWidgets(test, (t) async {
      _bgmDown = false;
      final (state, _, _) = await host(t, size: size, homeLibrary: true);
      state.nav.go(const MoRoute.home());
      await settle(t);
      await settle(t);
      await cv(t, 'A-01', '常态', '$w 宽；$homeData', width: w, test: test);
      if (w == 1440) {
        await t.tap(find.byKey(const ValueKey('mo-home-daily-more')));
        await settle(t);
        await t.drag(find.byKey(const PageStorageKey<String>('mo-home-scroll')), const Offset(0, -380));
        await settle(t);
        await cv(t, 'A-02', '每日放送展开', '1440 宽；点了「显示全部」，往下滚了一点', test: test);
        await t.tap(find.byKey(const ValueKey('mo-home-daily-more')));
        await settle(t);
      }
      state.nav.go(const MoRoute.home(query: '邮局'));
      await settle(t);
      await settle(t);
      await cv(t, 'A-03', '搜索结果', '$w 宽；搜「邮局」，假 Bangumi 回 3 部', width: w, test: test);
      if (w == 1440) {
        state.nav.go(const MoRoute.home(query: 'qwerty'));
        await settle(t);
        await settle(t);
        await cv(t, 'A-04', '搜索没有结果', '1440 宽；搜「qwerty」', test: test);
      }
      state.nav.go(const MoRoute.browse(cats: ['tv', 'web'], year: 2026, quarter: 3));
      await settle(t);
      await settle(t);
      await cv(t, 'A-05', '分类浏览·本季新番', '$w 宽；从首页点「本季新番」进来（今年这个季度、TV 和 WEB）', width: w, test: test);
      if (w == 1440) {
        state.nav.go(const MoRoute.browse(tags: ['治愈']));
        await settle(t);
        await settle(t);
        await cv(t, 'A-06', '分类浏览·带标签', '1440 宽；从首页点标签「治愈」进来，带标签时排序只能按排名', test: test);
      }
      await finish(t);
    }, skip: moCanvasSkip);
  }

  testWidgets('截图集 D 番剧页 从首页打开', (t) async {
    const test = '截图集 D 番剧页 从首页打开';
    _bgmDown = false;
    // 番剧页的追番记录用内存库（不碰真的数据目录）。
    sqfliteFfiInit();
    final store = (await t.runAsync(() => MoFeedStore.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi)))!;
    final tracking = MoTracking(store: () async => store, episodesOf: (_) async => null, subjectOf: (_) async => null);
    final account = MoBangumiAccount(secrets: MoSecretStore.memory());
    MoTracking.debugInstance = tracking;
    MoBangumiAccount.debugInstance = account;
    MoBangumiSync.debugInstance = _ShotSync(account: account, tracking: tracking, store: () async => store);
    await t.runAsync(() => tracking.setCollection(1, MoCollection.doing, title: '星屑邮局'));
    addTearDown(() async {
      MoDiscoverVersions.debugInstance = null;
      MoTracking.debugInstance = null;
      MoBangumiAccount.debugInstance = null;
      await store.db.close();
    });
    final (state, d, _) = await host(t, size: const Size(1440, 900), homeLibrary: true, ownTracking: false);
    MoDiscoverVersions.debugInstance = _ShotVersions(d);
    state.nav.go(const MoRoute.home());
    await settle(t);
    state.nav.go(const MoRoute.subject(MoBgmCatalogItem(id: 1, name: 'Hoshikuzu Post', nameCn: '星屑邮局'), back: '首页'));
    await settle(t);
    await settle(t);
    await cv(t, 'D-03', '从首页打开', '1440 宽；首页点「星屑邮局」：左上「← 首页」，下面是字幕组版本表（编的 3 个字幕组）', page: '番剧详情', test: test);
    await finish(t);
  }, skip: moCanvasSkip);

  // 首页「分类浏览」多了原作、制作公司两行；分类浏览页按制作公司（从番剧页点进来）、
  // 「制作公司」「原作」两个下拉。来源是 Bangumi 官方：「原作」没有「其他」。
  testWidgets('截图集 A 首页 分类浏览 原作和制作公司', (t) async {
    const test = '截图集 A 首页 分类浏览 原作和制作公司';
    _bgmDown = false;
    SharedPreferences.setMockInitialValues({
      MoDiscover.studiosKey: jsonEncode([for (final (i, n) in _shotStudios.indexed) {'id': 921 + i, 'name': n, 'name_cn': n}]),
    });
    final (state, _, _) = await host(t, size: const Size(1440, 900), homeLibrary: true);
    state.nav.go(const MoRoute.home());
    await settle(t);
    await settle(t);
    await t.drag(find.byKey(const PageStorageKey<String>('mo-home-scroll')), const Offset(0, -2000));
    await settle(t);
    await cv(t, 'A-14', '首页·分类浏览', '1440 宽；滚到「分类浏览」：五行，季度、类型、原作、制作公司、标签；制作公司是本机存下的常见十家（编的）', test: test);
    state.nav.go(const MoRoute.browse(studio: MoCredit(id: 921, name: '白砂动画'), back: '星屑邮局'));
    await settle(t);
    await settle(t);
    await cv(t, 'A-15', '分类浏览·按制作公司',
        '1440 宽；在番剧页点「白砂动画」进来：只选了这一家，别的筛选都是默认，返回键写番名。来源是 Bangumi 官方：列这家公司参与的动画，只能按日期排，原作、标签两个下拉变灰',
        test: test);
    await t.tap(find.byKey(const ValueKey('mo-disc-studio')));
    await settle(t);
    await cv(t, 'A-16', '分类浏览·制作公司下拉', '1440 宽；点开「制作公司」：不限，小标题「常见」下面十家，白砂动画打勾', test: test);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    // 官方来源选了制作公司时「原作」是灰的：回到不选公司的分类浏览再点开。
    state.nav.go(const MoRoute.browse());
    await settle(t);
    await settle(t);
    await t.tap(find.byKey(const ValueKey('mo-disc-source')));
    await settle(t);
    await cv(t, 'A-17', '分类浏览·原作下拉', '1440 宽；不选制作公司时点开「原作」：不限、原创、漫画改、小说改（含轻小说改）、轻小说改、游戏改；来源是 Bangumi 官方，没有「其他」', test: test);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    await finish(t);
  }, skip: moCanvasSkip);

  testWidgets('截图集 A 首页 各状态', (t) async {
    const test = '截图集 A 首页 各状态';
    // 加载中：假 Bangumi 先不回。
    _bgmDown = false;
    _bgmGate = Completer<void>();
    var (state, _, _) = await host(t, size: const Size(1440, 900), homeLibrary: true);
    state.nav.go(const MoRoute.home());
    await settle(t);
    await cv(t, 'A-07', '加载中', '1440 宽；每日放送还没回来：筛选片不带部数，一行海报骨架', test: test);
    _bgmGate!.complete();
    _bgmGate = null;
    await settle(t);
    await finish(t);
    (state, _, _) = await host(t, size: const Size(1440, 900), homeLibrary: true, discoverOn: false);
    state.nav.go(const MoRoute.home());
    await settle(t);
    await cv(t, 'A-08', '没开联网', '1440 宽；番剧目录的联网开关关着（默认），有继续观看', test: test);
    await finish(t);
    (state, _, _) = await host(t, size: const Size(1440, 900), discoverOn: false, list: const []);
    state.nav.go(const MoRoute.home());
    await settle(t);
    await cv(t, 'A-09', '全新安装', '1440 宽；没有番剧、没有来源，联网开关关着', test: test);
    await finish(t);
    (state, _, _) = await host(t, size: const Size(1440, 900), homeLibrary: true);
    state.nav.go(const MoRoute.home());
    await settle(t);
    await settle(t);
    _bgmDown = true;
    await t.tap(find.descendant(of: find.byKey(const ValueKey('mo-home-daily')), matching: find.byKey(const ValueKey('mo-disc-refresh'))));
    await settle(t);
    await settle(t);
    await cv(t, 'A-10', '连不上·有旧内容', '1440 宽；先取到过一次，再连不上点了刷新', test: test);
    await finish(t);
    (state, _, _) = await host(t, size: const Size(1440, 900), homeLibrary: true);
    state.nav.go(const MoRoute.home());
    await settle(t);
    await settle(t);
    await cv(t, 'A-11', '连不上·没内容', '1440 宽；假 Bangumi 一直连不上，没有存下来的放送表', test: test);
    await finish(t);
    _bgmDown = false;
    (state, _, _) = await host(t, size: const Size(1440, 900), home: const MoHomeData());
    state.nav.go(const MoRoute.home());
    await settle(t);
    await settle(t);
    await cv(t, 'A-12', '没有继续观看', '1440 宽；库里有番，没有看到一半的', test: test);
    await finish(t);
    (state, _, _) = await host(t, size: const Size(1440, 900), home: const MoHomeData(), organizing: true);
    state.nav.go(const MoRoute.home());
    await settle(t);
    await cv(t, 'A-13', '整理旧数据', '1440 宽；第一次启动在整理旧数据，继续观看的位置一行「正在整理番剧资料…」', test: test);
    await finish(t);
    (state, _, _) = await host(t, size: const Size(1440, 900), homeLibrary: true, light: true);
    state.nav.go(const MoRoute.home());
    await settle(t);
    await settle(t);
    await cv(t, 'H-01', '常态', '1440 宽，浅色；$homeData', page: '首页', light: true, test: test);
    await finish(t);
  }, skip: moCanvasSkip);

  const dlData = '假 qBittorrent 连着，5 个任务、2 条订阅、2 个订阅源（编的番名）';
  for (final size in const [Size(1440, 900), Size(960, 600)]) {
    final w = size.width.toInt();
    final test = '截图集 E 下载 $w';
    testWidgets(test, (t) async {
      final (state, _, subs) = await host(t, size: size);
      await cv(t, 'E-01', '任务', '$w 宽；$dlData', page: '下载', width: w, test: test);
      await t.tap(find.text('星屑邮局 第 9 集'));
      await settle(t);
      await cv(t, 'E-02', '任务详情', w == 1440 ? '1440 宽：详情停靠在右边' : '960 宽：详情盖在列表上', page: '下载', width: w, test: test);
      if (w == 1440) {
        // 删除确认：详情里「更多 → 删除任务」。
        await t.tap(find.byTooltip('更多').last);
        await settle(t);
        await t.tap(find.byKey(const ValueKey('mo-dl-detail-delete-files')));
        await settle(t);
        await cv(t, 'E-11', '删除确认', '1440 宽；任务详情里「更多 → 删除任务和文件…」', page: '下载', test: test);
        await t.tap(find.byKey(const ValueKey('mo-dl-delete-cancel')));
        await settle(t);
      }
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(t);
      if (w == 1440) {
        state.nav.go(const MoRoute.downloads(view: MoDlView.subscriptions));
        await settle(t);
        await cv(t, 'E-05', '全部订阅', '1440 宽', page: '下载', test: test);
        state.nav.go(const MoRoute.downloads(view: MoDlView.feeds));
        await settle(t);
        await cv(t, 'E-06', '订阅源', '1440 宽', page: '下载', test: test);
        state.nav.go(const MoRoute.downloads(view: MoDlView.records));
        await settle(t);
        await cv(t, 'E-07', '记录', '1440 宽', page: '下载', test: test);
        state.nav.go(const MoRoute.downloads());
        await settle(t);
        await t.tap(find.byKey(const ValueKey('mo-dl-add')));
        await settle(t);
        await cv(t, 'E-10', '添加下载对话框', '1440 宽；中栏头上的「添加下载」', page: '下载', test: test);
        // 粘贴一条带名字的磁链：认出番以后保存位置换成「默认保存位置\番名」（下载-按番剧分文件夹）。
        await t.enterText(find.byKey(const ValueKey('mo-dl-add-magnet')),
            'magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567&dn=%5B%E6%99%A8%E6%98%9F%E5%AD%97%E5%B9%95%E7%BB%84%5D%20%E6%98%9F%E5%B1%91%E9%82%AE%E5%B1%80%20-%2009%20%5B1080p%5D.mkv');
        await t.pump(const Duration(milliseconds: 500));
        await settle(t);
        await cv(t, 'E-16', '添加下载 · 认出番', '1440 宽；粘贴了一条磁链：认出「星屑邮局 第 9 集」，保存位置换成默认保存位置下的「星屑邮局」', page: '下载', test: test);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle(t);
      }
      await finish(t);
    }, skip: moCanvasSkip);
  }

  testWidgets('截图集 E 下载 各状态', (t) async {
    const test = '截图集 E 下载 各状态';
    await host(t, size: const Size(1440, 900));
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
    final g = await t.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: t.getCenter(find.text('潮汐图书馆 第 4 集')));
    await t.pump();
    await g.moveTo(t.getCenter(find.text('潮汐图书馆 第 4 集')));
    await settle(t);
    await cv(t, 'E-03', '悬停任务行', '1440 宽；鼠标停在一行上', page: '下载', test: test);
    await g.removePointer();
    await finish(t);
    await host(t, size: const Size(1440, 900), noSubs: true, alt: true);
    await t.tap(find.byKey(const ValueKey('mo-dl-diag')));
    await settle(t);
    await cv(t, 'E-08', '连接诊断', '1440 宽；页头的诊断键打开侧栏', page: '下载', test: test);
    await finish(t);
    await host(t, size: const Size(1440, 900), noSubs: true, alt: true);
    await cv(t, 'E-09', '限速开着·没有订阅', '1440 宽；限速模式开着，一条订阅都没有', page: '下载', test: test);
    await finish(t);
    await host(t, size: const Size(1440, 900), list: const []);
    await cv(t, 'E-12', '没有任务', '1440 宽；qBittorrent 连着，一个任务都没有', page: '下载', test: test);
    await finish(t);
    for (final size in const [Size(1440, 900), Size(960, 600)]) {
      await host(t, size: size, notRunning: true);
      await cv(t, 'E-13', 'qBittorrent 没在运行', '${size.width.toInt()} 宽；摩多专用的那一份没有在运行', page: '下载', width: size.width.toInt(), test: test);
      await finish(t);
    }
    await host(t, size: const Size(1440, 900), missing: true, conn: MoDownloadsConnection.unreachable);
    await cv(t, 'E-14', '黄横幅·程序没找到', '1440 宽；设置里选的 qBittorrent 程序不在了', page: '下载', test: test);
    await finish(t);
    await host(t, size: const Size(1440, 900), conn: MoDownloadsConnection.authFailed);
    await cv(t, 'E-15', '红横幅·登录被拒', '1440 宽；WebUI 登录被拒', page: '下载', test: test);
    await finish(t);
    await host(t, size: const Size(1440, 900), light: true);
    await t.tap(find.text('星屑邮局 第 9 集'));
    await settle(t);
    await cv(t, 'H-05', '任务详情', '1440 宽，浅色；$dlData', page: '下载', light: true, test: test);
    await finish(t);
  }, skip: moCanvasSkip);

  // 首页。`MODUO_SHOTS_DIR=<目录> … --plain-name 首页`。
  for (final size in const [Size(1440, 900), Size(1000, 700), Size(960, 600)]) {
    final w = size.width.toInt();
    testWidgets('首页 $w', (t) async {
      _bgmDown = false;
      final (state, _, _) = await host(t, size: size, homeLibrary: true);
      state.nav.go(const MoRoute.home());
      await settle(t);
      await settle(t);
      await shot(t, '$w-6c-01-首页');
      if (w == 1440) {
        await t.drag(find.byKey(const PageStorageKey<String>('mo-home-scroll')), const Offset(0, -500));
        await settle(t);
        await shot(t, '$w-6c-02-首页-往下滚');
        await t.drag(find.byKey(const PageStorageKey<String>('mo-home-scroll')), const Offset(0, 500));
        await settle(t);
      }
      state.nav.go(const MoRoute.home(query: '邮局'));
      await settle(t);
      await settle(t);
      await shot(t, '$w-6c-03-搜索结果');
      state.nav.go(MoRoute.browse(cats: const ['tv', 'web'], year: 2026, quarter: 3));
      await settle(t);
      await settle(t);
      await shot(t, '$w-6c-04-分类浏览-本季新番');
      await t.tap(find.byType(MoDiscoverCard).first);
      await settle(t);
      await settle(t);
      await shot(t, '$w-6c-05-番剧页-从分类浏览来');
      await finish(t);
    }, skip: skip);
  }

  testWidgets('首页 各状态', (t) async {
    // 联网开关没开。
    _bgmDown = false;
    var (state, _, _) = await host(t, size: const Size(1440, 900), homeLibrary: true, discoverOn: false);
    state.nav.go(const MoRoute.home());
    await settle(t);
    await shot(t, '1440-6c-10-没开联网');
    await finish(t);
    // 全新安装。
    (state, _, _) = await host(t, size: const Size(1440, 900), discoverOn: false, list: const []);
    state.nav.go(const MoRoute.home());
    await settle(t);
    await shot(t, '1440-6c-11-全新安装');
    await finish(t);
    // 连不上、没有存下来的内容。
    _bgmDown = true;
    (state, _, _) = await host(t, size: const Size(1440, 900), homeLibrary: true);
    state.nav.go(const MoRoute.home());
    await settle(t);
    await settle(t);
    await shot(t, '1440-6c-12-连不上');
    await finish(t);
    // 连不上、有存下来的内容：先取到一次，再连不上、点刷新。
    _bgmDown = false;
    (state, _, _) = await host(t, size: const Size(1440, 900), homeLibrary: true);
    state.nav.go(const MoRoute.home());
    await settle(t);
    await settle(t);
    _bgmDown = true;
    await t.tap(find.descendant(of: find.byKey(const ValueKey('mo-home-daily')), matching: find.byKey(const ValueKey('mo-disc-refresh'))));
    await settle(t);
    await settle(t);
    await shot(t, '1440-6c-13-连不上有旧内容');
    await finish(t);
    _bgmDown = false;
    // 浅色。
    (state, _, _) = await host(t, size: const Size(1440, 900), homeLibrary: true, light: true);
    state.nav.go(const MoRoute.home());
    await settle(t);
    await settle(t);
    await shot(t, '浅色-1440-6c-首页');
    await finish(t);
  }, skip: skip);

  testWidgets('首页 还没有番剧', (t) async {
    final (state, _, _) = await host(t, size: const Size(1440, 900), list: const []);
    state.nav.go(const MoRoute.home());
    await settle(t);
    await shot(t, '1440-09-首页-还没有番剧');
    await finish(t);
  }, skip: skip);
}

/// 首页的继续观看（编的四张，没有缩略图）。
MoHomeData _homeData() {
  final now = DateTime(2026, 11, 16, 20);
  MoResumeEntry e(int i, String title, String meta, double progress) => MoResumeEntry(
        filePath: 'D:/anime/$title/0$i.mkv',
        title: title,
        meta: meta,
        isNext: false,
        progress: progress,
        lastWatchTime: now.subtract(Duration(hours: i)),
      );
  return MoHomeData(resume: [
    e(1, '星屑邮局', '第 8 集 · 看到 12:47 · 更新到第 9 集', 0.55),
    e(2, '纸飞机航线', '第 6 集 · 看到 19:02', 0.8),
    e(3, '夜行动物观察日记', '第 15 集 · 看到 11:30', 0.5),
    e(4, '海边的修表匠', '第 10 集 · 看到 03:21', 0.15),
  ]);
}

/// 截图 D-03 的版本表：编的三个字幕组（标题照常见写法，解析器认得出集号和分辨率）。
class _ShotVersions extends MoDiscoverVersions {
  // 别的资源站在这里不测，按关着算（不去建客户端、不发请求）。
  @override
  Future<MoSiteVersionsResult> siteVersions(MoBgmCatalogItem subject, MoReleaseSite site, {bool refresh = false}) async =>
      MoSiteVersionsResult(site, MoSiteVersionsState.off);
  _ShotVersions(MoDownloads d) : super(downloads: d);

  static MoMikanRow _row(String title, int n, int day) => MoMikanRow(
        title: title,
        infoHash: (title.hashCode.toRadixString(16).padLeft(8, '0') * 5).substring(0, 40),
        sizeText: '${(560 + n * 7)}.4MB',
        published: DateTime(2026, 10, 4).add(Duration(days: day)),
      );

  @override
  Future<MoVersionsResult> versions(MoBgmCatalogItem subject, {bool refresh = false}) async {
    final page = MoMikanBangumi(id: 9001, title: '星屑邮局', bgmId: 1, groups: [
      MoMikanGroup(id: 1, name: '晨星字幕组', updated: '2026/11/15', rows: [
        for (var e = 1; e <= 7; e++) _row('[晨星字幕组] 星屑邮局 / Hoshikuzu Post - ${e.toString().padLeft(2, '0')} [1080p][简体内嵌].mp4', e, 7 * (e - 1)),
        for (var e = 1; e <= 7; e++) _row('[晨星字幕组] 星屑邮局 / Hoshikuzu Post - ${e.toString().padLeft(2, '0')} [720p][简体内嵌].mp4', e, 7 * (e - 1)),
      ]),
      MoMikanGroup(id: 2, name: '纸鸢字幕社', updated: '2026/11/14', rows: [
        for (var e = 1; e <= 6; e++) _row('[纸鸢字幕社] 星屑邮局 Hoshikuzu Post [${e.toString().padLeft(2, '0')}][1080p][HEVC][简繁内封].mkv', e, 7 * (e - 1) + 1),
      ]),
      MoMikanGroup(id: 3, name: 'Lumen-Raws', updated: '2026/11/13', rows: [
        for (var e = 1; e <= 7; e++) _row('[Lumen-Raws] Hoshikuzu Post - ${e.toString().padLeft(2, '0')} (WEB 1920x1080 AVC AAC).mkv', e, 7 * (e - 1)),
      ]),
    ]);
    return MoVersionsResult(MoVersionsState.ok, mikanId: 9001, groups: moBuildVersions(page), fetchedAt: DateTime.now());
  }
}

/// 截图集的番剧页：外框启动时不接上同步（真的 attach 会起 6 小时的定时器）。
class _ShotSync extends MoBangumiSync {
  _ShotSync({super.account, super.tracking, super.store}) : super(pushDelay: const Duration(hours: 1));

  @override
  Future<void> attach() async {}
}
