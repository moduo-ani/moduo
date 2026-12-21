import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'moduo_canvas.dart';
import 'moduo_shot_dir.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_versions.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/app/app_page_ids.dart';
import 'package:nipaplay/app/unified_app_pages.dart';
import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:nipaplay/models/watch_history_model.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_account.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_user.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_parser.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/library/mo_library_airing.dart' show moDebugAirOffset;
import 'package:nipaplay/moduo/library/mo_library_overview.dart';
import 'package:nipaplay/moduo/library/mo_library_recent.dart';
import 'package:nipaplay/moduo/library/mo_library_page.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_series_other_files.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/library/mo_folder_index.dart';
import 'package:nipaplay/moduo/library/mo_folder_views.dart';
import 'package:nipaplay/moduo/library/mo_folder_columns.dart';
import 'package:nipaplay/moduo/library/mo_play_progress.dart';
import 'package:nipaplay/moduo/library/mo_play_progress_store.dart';
import 'package:nipaplay/moduo/library/mo_library_resume.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/shell/mo_mini_player.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:nipaplay/moduo/library/mo_library_correction.dart';
import 'package:nipaplay/moduo/library/mo_library_folders.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart' show MoScanRoot;
import 'package:nipaplay/moduo/library/mo_library_watcher.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/series/mo_series_page.dart';
import 'package:nipaplay/moduo/shell/mo_shell.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/tracking/mo_bangumi_sync.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/providers/appearance_settings_provider.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 媒体库的离线截图：显示器休眠时 PrintWindow 截不到实机，用真字体在测试里画。平时跳过；
/// `MODUO_SHOTS_DIR=<目录>` 时存各状态 × 1440、1280、960，另加浅色两张。外框是真的，数据都是编的。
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

class _Subs extends MoSubscriptions {
  _Subs([this._list = const []]);
  final List<MoSubscription> _list;
  @override
  bool get loaded => true;
  @override
  Future<void> load() async {}
  @override
  List<MoSubscription> get subscriptions => _list;
  @override
  Future<List<MoItemRecord>> records({String? ruleId, String? state, int limit = 500}) async => const [];
}

/// 截图集用的下载：当作连着 qBittorrent，「下载第 N 集」是能点的样子。
class _ShotDl extends MoDownloads {
  _ShotDl() : super(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()));
  @override
  MoDownloadsConnection get connection => MoDownloadsConnection.connected;
}

/// 截图集用的版本表（番剧页页签）：编的三个字幕组。纸鸢字幕社、Lumen-Raws 到第 10 集，晨星字幕组到第 9 集。
class _ShotVersions extends MoDiscoverVersions {
  // 别的资源站在这里不测，按关着算（不去建客户端、不发请求）。
  @override
  Future<MoSiteVersionsResult> siteVersions(MoBgmCatalogItem subject, MoReleaseSite site, {bool refresh = false}) async =>
      MoSiteVersionsResult(site, MoSiteVersionsState.off);
  _ShotVersions(MoSubscriptions subs) : super(downloads: _ShotDl(), subs: subs);
  @override
  Future<MoVersionsResult> versions(MoBgmCatalogItem subject, {bool refresh = false}) async {
    String h(int g, int e) => (g * 100 + e).toRadixString(16).padLeft(40, '0');
    MoMikanRow row(int g, String group, int e, String spec) =>
        MoMikanRow(title: '[$group] Hoshikuzu Post Office - ${e.toString().padLeft(2, '0')} $spec.mp4', infoHash: h(g, e), magnet: 'magnet:?xt=urn:btih:${h(g, e)}');
    final page = MoMikanBangumi(id: 9, title: 'x', groups: [
      MoMikanGroup(id: 1, name: '纸鸢字幕社', rows: [
        for (var e = 1; e <= 10; e++) row(1, '纸鸢字幕社', e, '[1080p][简体内嵌]'),
        for (var e = 1; e <= 10; e++) row(4, '纸鸢字幕社', e, '[720p][简体内嵌]'),
      ]),
      MoMikanGroup(id: 2, name: 'Lumen-Raws', rows: [for (var e = 1; e <= 10; e++) row(2, 'Lumen-Raws', e, '[1080p][HEVC]')]),
      MoMikanGroup(id: 3, name: '晨星字幕组', rows: [for (var e = 1; e <= 9; e++) row(3, '晨星字幕组', e, '[1080p][简繁外挂]')]),
    ]);
    return MoVersionsResult(MoVersionsState.ok, mikanId: 9, groups: moBuildVersions(page), fetchedAt: DateTime.now());
  }
}

class _NoVersions extends MoDiscoverVersions {
  // 别的资源站在这里不测，按关着算（不去建客户端、不发请求）。
  @override
  Future<MoSiteVersionsResult> siteVersions(MoBgmCatalogItem subject, MoReleaseSite site, {bool refresh = false}) async =>
      MoSiteVersionsResult(site, MoSiteVersionsState.off);
  _NoVersions() : super(downloads: MoDownloads(settings: MoDownloadsSettings(secrets: MoSecretStore.memory())));
  @override
  Future<MoVersionsResult> versions(MoBgmCatalogItem subject, {bool refresh = false}) async => const MoVersionsResult(MoVersionsState.notOnMikan);
}

/// 编的番（不是真实作品）。
const _shows = [
  (1, '星屑邮局', MoCollection.doing, 7, 9, '2026-10-04'),
  (2, '潮汐图书馆', MoCollection.doing, 3, 5, '2026-10-02'),
  (3, '纸飞机航线', MoCollection.doing, 6, 6, '2026-10-05'),
  (4, '北纬三十度的雪', MoCollection.doing, 2, 3, '2026-10-01'),
  (5, '夜行动物观察日记', MoCollection.doing, 15, 15, '2026-07-03'),
  (6, '群青调律师', MoCollection.wish, 0, 0, '2026-10-06'),
  (7, '雨后的温室', MoCollection.wish, 0, 4, '2026-04-07'),
  (8, '柠檬与指南针', MoCollection.wish, 0, 0, '2026-10-08'),
  (9, '旧书店的猫店长', MoCollection.wish, 0, 0, '2026-07-09'),
  (10, '海边的修表匠', MoCollection.done, 12, 12, '2026-01-10'),
  (11, '月面邮差', MoCollection.done, 12, 12, '2025-10-11'),
  (12, '末班电车以后', MoCollection.onHold, 4, 8, '2025-04-12'),
  (13, '迟到的星期天', MoCollection.dropped, 2, 6, '2024-10-13'),
  (14, '机械鲸落', MoCollection.none, 0, 6, '2026-10-14'),
  (15, '玻璃瓶里的季风', MoCollection.none, 0, 13, '2026-07-15'),
];

List<MoSeriesEntry> _entries() => [
      for (final (id, name, c, seen, local, date) in _shows)
        MoSeriesEntry(
          subjectId: id,
          name: name,
          originalName: 'Original $id',
          collection: c,
          epStatus: seen,
          fileEpisodes: {for (var e = 1; e <= local; e++) e.toDouble()},
          date: date,
          platform: id == 7 ? '剧场版' : 'TV',
          eps: 12,
          firstSeen: id * 1000,
          lastWatched: DateTime(2026, 11, 15).subtract(Duration(hours: id)),
        ),
    ];

Map<String, Object?> _subjectJson(int id, String name) => {
      'id': id,
      'name': 'Original $id',
      'name_cn': name,
      'date': '2026-10-04',
      'platform': 'TV',
      'eps': 12,
      'air_weekday': 6,
      'rating': {'score': 7.8, 'total': 10},
      'tags': [{'name': '原创'}, {'name': '日常'}, {'name': '奇幻'}],
      'summary': '开在流星坠落点旁边的小邮局，只收寄不出去的信。新来的分拣员发现，每一封信都会在某个夜里自己找到收件人。',
    };

List<MoBgmEpisode> _eps(DateTime start) => [
      for (var i = 1; i <= 12; i++)
        MoBgmEpisode(id: 100 + i, type: 0, sort: i.toDouble(), ep: i.toDouble(), nameCn: '第 $i 话', airdate: start.add(Duration(days: 7 * (i - 1))).toIso8601String().substring(0, 10)),
    ];

// ------------------------------------------------------------------ 截图集：番剧页的资料、角色，人物页、角色页
// 数据都是编的；形状是 Bangumi 官方接口的。人物、角色参与的番带着作品类型、日期、话数，是本机资料
// 补上以后的样子（官方的这两个接口不给）。
http.Response _shotJson(Object? v) => http.Response.bytes(utf8.encode(jsonEncode(v)), 200, headers: {'content-type': 'application/json; charset=utf-8'});

Map<String, Object?> _shotFactsSubject() => {
      ..._subjectJson(1, '星屑邮局'),
      'name': '星屑郵便局',
      'meta_tags': ['TV', '原创', '日本'],
      'tags': [
        {'name': '原创', 'count': 40},
        {'name': '日常', 'count': 30},
        {'name': '奇幻', 'count': 20},
      ],
      'rating': {
        'score': 7.8,
        'total': 1286,
        'rank': 312,
        'count': {'1': 4, '2': 3, '3': 5, '4': 12, '5': 30, '6': 96, '7': 230, '8': 420, '9': 300, '10': 186},
      },
      'collection': {'wish': 1204, 'doing': 3452, 'collect': 2108, 'on_hold': 136, 'dropped': 58},
      'infobox': [
        {'key': '导演', 'value': '早川千寻'},
        {'key': '动画制作', 'value': '白砂动画'},
      ],
    };

/// 资料不全的老 OVA（从首页的搜索结果打开）：没有季度、导演、制作公司、原作类型，也没有角色。
Map<String, Object?> _shotSparseSubject() => {
      'id': 950,
      'name': '灯台と鯨 特別編',
      'name_cn': '灯塔与鲸 特别篇',
      'date': '2009',
      'platform': 'OVA',
      'eps': 1,
      'rating': {'score': 6.4, 'total': 80},
      'tags': [
        {'name': '短片', 'count': 10},
        {'name': '治愈', 'count': 8},
      ],
      'summary': '剧场版《灯塔与鲸》附赠的短篇。灯塔看守人在暴风雨的夜里收到一封没有邮戳的信。',
    };

List<Map<String, Object?>> _shotCharacters() {
  Map<String, Object?> c(int id, String name, String relation, List<(int, String)> cv, {int type = 1}) =>
      {'id': id, 'name': name, 'relation': relation, 'type': type, 'actors': [for (final (i, n) in cv) {'id': i, 'name': n}]};
  const more = ['镇长', '面包师', '书店老板', '渡船人', '气象员', '钟表匠', '邮差学徒', '花店姑娘', '夜班司机', '图书管理员', '灯塔猫', '旅行者', '画家', '小学老师', '医生', '铁路员', '天文台长', '送奶工'];
  const moreCv = ['青木遥斗', '松本由衣', '加藤悠', '井上明日香', '木村拓真', '林千寻', '清水葵', '山口健', '斋藤结衣', '池田翔', '前田爱', '冈田纯', '藤田真', '后藤彩', '长谷川凛', '村田大地', '近藤舞', '石井光'];
  return [
    c(501, '莉拉', '主角', [(901, '白石遥')]),
    c(502, '小野寺葵', '主角', [(902, '森川七海')]),
    c(503, '邮差先生', '主角', [(903, '高木诚')]),
    c(504, '米娅', '主角', [(904, '桥本千夏')]),
    c(511, '店长', '配角', [(905, '远藤和也')]),
    c(512, '灯塔看守人', '配角', [(906, '村上浩二')]),
    c(513, '卡尔', '配角', [(907, '佐伯翔太')]),
    c(514, '星野老太太', '配角', [(908, '中岛雅子')]),
    c(515, '铁匠托马', '配角', [(909, '石田大辅')]),
    c(516, '流星邮筒', '配角', const [], type: 4),
    for (var i = 0; i < more.length; i++) c(520 + i, more[i], '配角', [(940 + i, moreCv[i])]),
    for (final (i, n) in const ['流浪诗人', '寄信的少年', '雨夜的访客', '老船长', '邻镇邮差'].indexed) c(560 + i, n, '客串', [(970 + i, '客串声优 ${i + 1}')]),
    for (final (i, n) in const ['路人', '茶馆老板', '报童'].indexed) c(570 + i, n, '闲角', const []),
    c(580, '旁白', '旁白', [(980, '远藤和也')]),
  ];
}

List<Map<String, Object?>> _shotPersons() => [
      {'id': 920, 'name': '早川千寻', 'type': 1, 'relation': '导演'},
      {'id': 921, 'name': '白砂动画', 'type': 2, 'relation': '动画制作'},
      {'id': 931, 'name': '某作曲', 'type': 1, 'relation': '音乐'},
    ];

Map<String, Object?> _shotRef(int id, String name, String platform, String date, int eps, String staff) =>
    {'id': id, 'type': 2, 'staff': staff, 'name': name, 'name_cn': name, 'image': '', 'platform': platform, 'date': date, 'eps': eps};

http.Response? _shotFactsRoute(String p) {
  switch (p) {
    case '/v0/subjects/1':
      return _shotJson(_shotFactsSubject());
    case '/v0/subjects/950':
      return _shotJson(_shotSparseSubject());
    case '/v0/episodes':
      return _shotJson({
        'total': 1,
        'data': [
          {'id': 9501, 'type': 0, 'sort': 1, 'ep': 1, 'name': 'Special', 'name_cn': '特别篇', 'airdate': '2009-08-01'},
        ],
      });
    case '/v0/subjects/1/characters':
      return _shotJson(_shotCharacters());
    case '/v0/subjects/1/persons':
      return _shotJson(_shotPersons());
    // 声优：配音的角色在前。
    case '/v0/persons/901':
      return _shotJson({
        'id': 901,
        'name': '白石 遥',
        'type': 1,
        'career': ['seiyu'],
        'gender': 'female',
        'blood_type': 1,
        'birth_year': 1996,
        'birth_mon': 4,
        'birth_day': 2,
        'summary': '日本女性声优，隶属青叶事务所。2016 年出道，第一部担任主角的作品是《潮汐图书馆》。',
        'infobox': [
          {'key': '简体中文名', 'value': '白石遥'},
        ],
      });
    case '/v0/persons/901/subjects':
      return _shotJson([
        _shotRef(1, '星屑邮局', 'TV', '2026-10-04', 12, '片尾曲演出'),
        _shotRef(2, '潮汐图书馆', 'TV', '2025-04-05', 12, '主题歌演出'),
      ]);
    case '/v0/persons/901/characters':
      Map<String, Object?> r(int id, String name, int sid, String subject, String staff) =>
          {'id': id, 'name': name, 'type': 1, 'staff': staff, 'subject_id': sid, 'subject_type': 2, 'subject_name': subject, 'subject_name_cn': subject};
      return _shotJson([
        r(501, '莉拉', 1, '星屑邮局', '主角'),
        r(601, '千岁', 2, '潮汐图书馆', '主角'),
        r(602, '雪代', 4, '北纬三十度的雪', '主角'),
        r(603, '风见', 3, '纸飞机航线', '配角'),
        r(604, '阿凛', 5, '夜行动物观察日记', '配角'),
        r(605, '艾琳', 8, '柠檬与指南针', '配角'),
        r(606, '小百合', 6, '群青调律师', '配角'),
        r(607, '小夏', 12, '海边的修表匠', '客串'),
        r(608, '莉拉', 11, '星屑邮局 开业之前', '主角'),
        r(609, '真昼', 13, '白昼的观测站', '配角'),
        r(610, '奈绪', 14, '末班电车以后', '配角'),
        r(611, '小铃', 15, '第七号候车室', '客串'),
      ]);
    // 导演：只有参与的动画。
    case '/v0/persons/920':
      return _shotJson({
        'id': 920,
        'name': '早川 千寻',
        'type': 1,
        'career': ['producer'],
        'gender': 'female',
        'birth_year': 1984,
        'summary': '动画导演、演出家。原画出身，2018 年起参与白砂动画的作品，第一部担任导演的电视动画是《星屑邮局 开业之前》。',
        'infobox': [
          {'key': '简体中文名', 'value': '早川千寻'},
        ],
      });
    case '/v0/persons/920/subjects':
      return _shotJson([
        _shotRef(1, '星屑邮局', 'TV', '2026-10-04', 12, '导演'),
        _shotRef(1, '星屑邮局', 'TV', '2026-10-04', 12, '系列构成'),
        _shotRef(11, '星屑邮局 开业之前', 'TV', '2024-04-06', 12, '导演'),
        _shotRef(902, '星屑邮局 剧场版 寄往银河的信', '剧场版', '2025-08-01', 1, '导演'),
        _shotRef(7, '雨后的温室', 'TV', '2024-01-08', 12, '分镜'),
        _shotRef(7, '雨后的温室', 'TV', '2024-01-08', 12, '演出'),
        _shotRef(922, '雨后的温室 第二季', 'TV', '2025-10-02', 12, '分镜'),
        _shotRef(12, '海边的修表匠', 'TV', '2023-07-03', 12, '演出'),
        _shotRef(4, '北纬三十度的雪', 'TV', '2022-01-10', 12, '分镜'),
        _shotRef(990, '灯塔与鲸', '剧场版', '2019-08-01', 1, '原画'),
        _shotRef(8, '柠檬与指南针', 'TV', '2021-04-02', 12, '原画'),
        _shotRef(907, '群青调律师 序曲', 'OVA', '2025-03-01', 2, '演出'),
        _shotRef(3, '纸飞机航线', 'TV', '2020-10-01', 24, '分镜'),
        _shotRef(5, '夜行动物观察日记', 'TV', '2018-07-05', 12, '原画'),
      ]);
    case '/v0/persons/920/characters':
      return _shotJson(const []);
    // 角色：资料下面一行 CV；剧场版里换了声优的那一部行尾写「CV 某某」。
    case '/v0/characters/501':
      return _shotJson({
        'id': 501,
        'name': '莉拉',
        'type': 1,
        'gender': 'female',
        'birth_mon': 3,
        'birth_day': 14,
        'summary': '星屑邮局新来的分拣员，十六岁。总能在信封上闻到寄信人那天的天气。',
        'infobox': [
          {'key': '身高', 'value': '152cm'},
        ],
      });
    case '/v0/characters/501/subjects':
      return _shotJson([
        _shotRef(1, '星屑邮局', 'TV', '2026-10-04', 12, '主角'),
        _shotRef(11, '星屑邮局 开业之前', 'TV', '2024-04-06', 12, '主角'),
        _shotRef(902, '星屑邮局 剧场版 寄往银河的信', '剧场版', '2025-08-01', 1, '主角'),
        _shotRef(903, '星屑邮局 分拣员的假日', 'OVA', '2025-06-01', 2, '主角'),
      ]);
    case '/v0/characters/501/persons':
      return _shotJson([
        for (final s in const [1, 11, 903]) {'id': 901, 'name': '白石遥', 'type': 1, 'subject_id': s, 'subject_name': '', 'staff': '主角'},
        {'id': 910, 'name': '小林真由', 'type': 1, 'subject_id': 902, 'subject_name': '', 'staff': '主角'},
      ]);
  }
  if (RegExp(r'^/v0/subjects/\d+/(characters|persons)$').hasMatch(p)) return _shotJson(const []);
  return null;
}

void main() {
  sqfliteFfiInit();
  final out = moShotDir('MODUO_SHOTS_DIR');
  final skip = out == null;
  final key = GlobalKey();
  final now = DateTime.now();
  late MoFeedStore store;
  late MoTracking tracking;
  late MoBangumiAccount account;
  late MoBangumiSync sync;
  var seriesDown = false; // 截图 D-05：详情页的资料和剧集都取不到
  // 番剧页页签的截图：「关联」、订阅、版本表换成编的。
  List<MoRelatedItem>? Function(int id)? shotRelated;
  var shotSubs = <MoSubscription>[];
  var shotVersions = false;
  // 番剧页的资料、角色、人物用编的（[_shotFactsRoute]）。
  var shotFacts = false;

  setUp(() async {
    // 外框起来几秒以后会补扫一次、盯着扫描目录，都要开真的资料库：截图用编的数据，关掉。
    SharedPreferences.setMockInitialValues({MoLibraryWatcher.startupKey: false, MoLibraryWatcher.watchKey: false});
    store = await MoFeedStore.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
    tracking = MoTracking(store: () async => store, clock: () => now, episodesOf: (_) async => _eps(DateTime(2026, 10, 4)), subjectOf: (_) async => null);
    account = MoBangumiAccount(
        secrets: MoSecretStore.memory(),
        client: MoBangumiUserClient(client: () => MockClient((_) async => http.Response('', 500)), userAgent: 'ua', minInterval: Duration.zero, delay: (_) async {}));
    sync = MoBangumiSync(account: account, tracking: tracking, store: () async => store, clock: () => now, pushDelay: const Duration(hours: 1));
    // 详情页「我的记录」和中栏一致（编的）。
    for (final (id, name, c, seen, _, _) in _shows) {
      if (c != MoCollection.none) await tracking.setCollection(id, c, title: name);
      if (seen > 0) await tracking.setEpStatus(id, seen, episodes: _eps(DateTime(2026, 10, 4)), title: name);
    }
    // 概览的接着看、本周放送（编的）。
    MoLibraryNames.instance.debugSet([
      for (final id in [1, 3, 5, 2])
        MoRecognizedFileRow(playablePath: 'D:\\Anime\\$id\\${_shows[id - 1].$4 + 1}.mkv', subjectId: id, seriesTitle: _shows[id - 1].$2, episodeNumber: _shows[id - 1].$4 + 1.0),
    ]);
    MoLibraryOverview.debugHistoryOf = () async => [
          for (final id in [1, 3, 5, 2])
            WatchHistoryItem(
              filePath: 'D:\\Anime\\$id\\${_shows[id - 1].$4 + 1}.mkv',
              animeName: _shows[id - 1].$2,
              watchProgress: 0.3 + id * 0.1,
              lastPosition: (12 * 60 + 47) * 1000,
              duration: 24 * 60 * 1000,
              lastWatchTime: now.subtract(Duration(hours: id)),
            ),
        ];
    // 「接着看」读摩多自己存的进度：同样这四部，各自看到下一集的 12:47
    MoLibraryOverview.debugProgressOf = (ids) async => {
          for (final id in [1, 3, 5, 2])
            if (ids.contains(id))
              id: () {
                final ep = _shows[id - 1].$4 + 1;
                final f = MoSubjectFile(
                    source: const MoSourceRef(MoSourceKind.local, 'D:\\Anime'),
                    relPath: '$id/$ep.mkv',
                    dirPath: '$id',
                    name: '$ep.mkv',
                    locator: 'D:\\Anime\\$id\\$ep.mkv',
                    playablePath: 'D:\\Anime\\$id\\$ep.mkv',
                    episodeId: id * 100 + ep,
                    episodeNumber: ep.toDouble());
                return MoSubjectProgress(files: [f], rows: {
                  id * 100 + ep: MoProgressRow(
                      key: 'ep:${id * 100 + ep}',
                      positionMs: (12 * 60 + 47) * 1000,
                      durationMs: 24 * 60 * 1000,
                      completed: false,
                      updatedAt: now.subtract(Duration(hours: id)),
                      lastSource: f.source.key,
                      lastRel: f.relPath),
                });
              }(),
        };
    final monday = DateTime(now.year, now.month, now.day).subtract(Duration(days: now.weekday - 1));
    MoLibraryOverview.debugEpisodesOf = (id) async => id <= 9 ? _eps(monday.add(Duration(days: id % 7)).subtract(const Duration(days: 7 * 6))) : null;
    // 文件夹看法：编的两个来源。
    MoFolderIndex.debugInstance = _shotIndex(MoFolderIndex(), now);
    MoLibraryPage.debugFolderFiles = (source, dir) async => _shotFiles(source, dir);
    MoLibraryPage.debugSeriesBuilder = (context, entry, id, onOpenFolder) {
      final hasFiles = entry?.hasFiles ?? false;
      return MoSeriesPage(
        key: ValueKey('shot-series-$id'),
        item: MoBgmCatalogItem(id: id, name: 'Original $id', nameCn: entry?.name ?? ''),
        discover: MoDiscover(
          repository: () async => MoBangumiRepository(
            MoBangumiClient(
              httpClient: MockClient((r) async {
                if (seriesDown) throw http.ClientException('down');
                if (shotFacts) {
                  final routed = _shotFactsRoute(r.url.path);
                  if (routed != null) return routed;
                }
                return http.Response.bytes(utf8.encode(jsonEncode(_subjectJson(id, entry?.name ?? ''))), 200,
                    headers: {'content-type': 'application/json; charset=utf-8'});
              }),
              version: '0.1',
              enabled: () => true,
              discoverEnabled: () => true,
              delay: (_) async {},
            ),
            MoMemoryBangumiCache(),
          ),
          libraryCounts: () async => const {},
          subs: _Subs([for (final s in shotSubs) if (s.follow.subjectId == id) s]),
          clock: () => now,
        ),
        posters: MoDiscoverPosters(dir: () async => Directory.systemTemp, enabled: () => false),
        versions: shotVersions ? _ShotVersions(_Subs(shotSubs)) : _NoVersions(),
        relatedOf: (id) async => shotRelated?.call(id),
        tracking: tracking,
        sync: sync,
        account: account,
        filesOf: (_) async => [
          if (hasFiles)
            for (final e in entry!.fileEpisodes)
              MoSubjectFile(
                source: const MoSourceRef(MoSourceKind.local, r'D:\Anime'),
                relPath: 'x/$e.mkv',
                dirPath: 'x',
                name: '${e.toInt()}.mkv',
                locator: 'D:\\Anime\\x\\${e.toInt()}.mkv',
                playablePath: 'D:\\Anime\\x\\${e.toInt()}.mkv',
                size: 1600 << 20,
                episodeId: 100 + e.toInt(),
                episodeNumber: e,
              ),
        ],
        // 「其他文件」（截图 D-10、D-11）：只给星屑邮局编几条，别的番这一节不出现。
        otherFilesOf: (subjectId, _) async => subjectId == 1 && hasFiles ? _shotOtherFiles : MoOtherFiles.empty,
        historyOf: () async => const [],
        episodesOf: (_) async => seriesDown ? null : _eps(DateTime(2026, 10, 4)),
        onOpenFolder: onOpenFolder,
        clock: () => now,
      );
    };
  });

  tearDown(() async {
    seriesDown = false;
    shotFacts = false;
    shotRelated = null;
    shotSubs = [];
    shotVersions = false;
    MoBangumiAccount.debugInstance = null;
    MoTracking.debugInstance = null;
    MoLibraryOverview.debugHistoryOf = null;
    MoLibraryOverview.debugProgressOf = null;
    MoLibraryOverview.debugEpisodesOf = null;
    MoLibraryPage.debugSeriesBuilder = null;
    MoLibraryPage.debugFolderFiles = null;
    MoFolderIndex.debugInstance = null;
    MoSeriesIndex.debugInstance = null;
    sync.dispose();
    await store.db.close();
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

  Future<MoSeriesIndex> host(WidgetTester t,
      {required Size size, bool light = false, List<MoSeriesEntry>? entries, int unrecognized = 15, bool video = false}) async {
    await t.runAsync(_loadFonts);
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final index = MoSeriesIndex(load: () async => entries ?? _entries(), unrecognized: () async => unrecognized);
    MoSeriesIndex.debugInstance = index;
    final controller = TabController(length: _pages.length, vsync: t, initialIndex: appPageIndexById(_pages, AppPageIds.mediaLibrary));
    addTearDown(controller.dispose);
    await t.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: light ? AppTheme.lightTheme() : AppTheme.darkTheme(),
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        // 「添加来源」的选来源对话框要读外观设置（截图 B-11）。
        builder: (context, child) => ChangeNotifierProvider<AppearanceSettingsProvider>(
          create: (_) => AppearanceSettingsProvider(),
          child: child ?? const SizedBox.shrink(),
        ),
        home: MoShellFrame(
          pageDefinitions: _pages,
          pages: [for (final p in _pages) Center(child: Text(p.id))],
          tabController: controller,
          hasVideo: video,
          // 视频还开着（截图 B-01）：窗口右下角是圆形小窗。画面用一张编的「画」代替：天空渐变、太阳、地平线和一行
          // 白字，有细节，看得出圆里的模糊。
          playerFrameBuilder: (context) => const _ShotVideoFrame(),
          miniTooltipBuilder: (context, build) => build('星屑邮局 第 8 集'),
          // 播放层顶栏的标题（和摩多里一样占满中间，窗口按钮靠右）；空的播放层里是空的。
          playerTitleBuilder: (context) => const MoPlayerTitles(title: ''),
          isMaximized: false,
          onMinimize: () {},
          onMaximizeRestore: () {},
          onClose: () {},
          onOpenSettings: () {},
          onStartWindowDrag: () {},
          onOpenFile: () {},
          onOpenLink: () {},
          // 设置各分类的内容要底座的 Provider；这里只看外框和中栏，右栏放占位。
          settingsPageBuilder: (context, id, ctx) => const SizedBox.expand(),
        ),
      ),
    ));
    await t.runAsync(() => index.refresh());
    await settle(t);
    // 启动 1 分钟后的例行识别也要开真的资料库，走得久的几条会碰上。
    MoLibraryRecognition.instance.debugCancelTimers();
    return index;
  }

  Future<void> finish(WidgetTester t, MoSeriesIndex index) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
    // 识别默认开着：启动 1 分钟后的例行识别会再排一个 24 小时的，收尾时停掉。
    MoLibraryRecognition.instance.debugCancelTimers();
    index.dispose();
    MoBangumiSync.instance.dispose();
    MoBangumiSync.debugInstance = null;
    MoSeriesIndex.debugInstance = null;
  }

  Finder inLibrary(Finder f) => find.descendant(of: find.byType(MoLibraryPage), matching: f);

  // 中栏的一行：「最近观看」里也有同一部番时点下面状态组里的那一行。
  Finder libRow(String key) => find.byKey(ValueKey(key)).last;

  for (final size in const [Size(1440, 900), Size(1280, 800), Size(960, 600)]) {
    final w = size.width.toInt();
    testWidgets('媒体库 $w', (t) async {
      final index = await host(t, size: size);
      await shot(t, '$w-01-概览');
      await t.tap(libRow('mo-lib-row-1'));
      await settle(t);
      await shot(t, '$w-02-番剧详情');
      await t.tap(libRow('mo-lib-row-6'));
      await settle(t);
      await shot(t, '$w-03-详情-只在追');
      await t.tap(find.byKey(const ValueKey('mo-lib-files')));
      await settle(t);
      await shot(t, '$w-04-文件管理');
      await t.tap(find.byKey(const ValueKey('mo-lib-files-bar')));
      await settle(t);
      await t.tap(find.byKey(const ValueKey('mo-lib-filter')));
      await settle(t);
      await shot(t, '$w-05-筛选');
      await t.tapAt(const Offset(5, 5));
      await settle(t);
      await t.enterText(inLibrary(find.byType(TextField)), '邮');
      await settle(t);
      await shot(t, '$w-06-搜索');
      await t.enterText(inLibrary(find.byType(TextField)), '没有的番');
      await settle(t);
      await shot(t, '$w-07-搜不到');
      await t.enterText(inLibrary(find.byType(TextField)), '');
      await t.tap(find.byKey(const ValueKey('mo-lib-sort-time')));
      await settle(t);
      await shot(t, '$w-08-按时间');
      await finish(t, index);
    }, skip: skip);
  }

  testWidgets('媒体库 库是空的', (t) async {
    for (final size in const [Size(1440, 900), Size(960, 600)]) {
      final index = await host(t, size: size, entries: const [], unrecognized: 0);
      await shot(t, '${size.width.toInt()}-10-库是空的');
      await finish(t, index);
    }
  }, skip: skip);

  // 入口栏只留图标，个人中心换成 SVG 图标，中栏始终显示、标题栏没有收起键。
  // `MODUO_SHOTS_DIR=<目录> flutter test ... --plain-name 入口栏`。
  for (final size in const [Size(1440, 900), Size(1000, 700), Size(960, 600)]) {
    final w = size.width.toInt();
    testWidgets('入口栏 $w', (t) async {
      final index = await host(t, size: size);
      await shot(t, '$w-01-媒体库');
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(t.getCenter(find.byKey(ValueKey('mo-rail-${AppPageIds.torrent}'))));
      await settle(t);
      await shot(t, '$w-02-悬停-下载的提示');
      await mouse.moveTo(t.getCenter(find.byKey(const ValueKey('mo-rail-account'))));
      await settle(t);
      await shot(t, '$w-03-悬停-个人中心的提示');
      await mouse.moveTo(const Offset(700, 450));
      await t.tap(find.byKey(const ValueKey('mo-rail-account')));
      await settle(t);
      await shot(t, '$w-04-个人中心选中');
      await t.tap(find.byKey(const ValueKey('mo-rail-settings')));
      await settle(t);
      await shot(t, '$w-05-设置');
      await t.tap(find.byKey(ValueKey('mo-rail-${AppPageIds.home}')));
      await settle(t);
      await shot(t, '$w-06-首页');
      await finish(t, index);
    }, skip: skip);
  }

  // ------------------------------------------------------------------ 截图集
  Future<void> cv(WidgetTester t, String id, String page, String state, String note, {int width = 1440, bool light = false, required String test}) =>
      moCanvasShot(t, key, id: id, page: page, state: state, note: note, test: test, width: width, light: light);
  const libData = '媒体库 15 部（编的番名），在看 5 部，15 个文件没认出来（和文件夹看法同一份）';
  const folderData = '两个来源（客厅 NAS 两个扫描目录、本机一个），13 个作品文件夹和一个空文件夹（编的）';
  const nasStar = 'webdav|nas|anime/连载中/[晨星字幕组] Hoshikuzu Post Office [1080p][CHS]';
  const nasSerial = 'webdav|nas|anime/连载中';

  for (final size in const [Size(1440, 900), Size(960, 600)]) {
    final w = size.width.toInt();
    final test = '截图集 B 媒体库番剧 $w';
    testWidgets(test, (t) async {
      final index = await host(t, size: size, video: true);
      await cv(t, 'B-01', '媒体库（番剧）', '概览', '$w 宽；$libData；按追番状态排；视频还开着（右下角是圆形小窗）', width: w, test: test);
      if (w == 1440) {
        await t.enterText(inLibrary(find.byType(TextField)), '邮');
        await settle(t);
        await cv(t, 'B-02', '媒体库（番剧）', '搜索', '1440 宽；搜「邮」', test: test);
        await t.enterText(inLibrary(find.byType(TextField)), '没有的番');
        await settle(t);
        await cv(t, 'B-08', '媒体库（番剧）', '搜不到', '1440 宽；搜「没有的番」', test: test);
        await t.enterText(inLibrary(find.byType(TextField)), '');
        await settle(t);
        await t.tap(find.byKey(const ValueKey('mo-lib-filter')));
        await settle(t);
        await cv(t, 'B-04', '媒体库（番剧）', '筛选弹层', '1440 宽；筛选键在搜索框末尾，弹层和搜索框等宽：只看本机有文件的、连载中的', test: test);
        await t.tapAt(const Offset(5, 5));
        await settle(t);
        await t.tap(find.byKey(const ValueKey('mo-lib-sort-time')));
        await settle(t);
        await cv(t, 'B-03', '媒体库（番剧）', '按时间', '1440 宽；时钟键按下：最近观看、最近四个季度、更早的收起', test: test);
        await t.tap(find.byKey(const ValueKey('mo-lib-sort-status')));
        await settle(t);
        // 类型多选：勾 TV、剧场版两个（下拉开着）；再只勾 TV。
        await t.tap(find.byKey(const ValueKey('mo-lib-kinds')));
        await settle(t);
        for (final k in ['ova', 'other']) {
          await t.tap(find.byKey(ValueKey('mo-lib-kind-$k')));
          await settle(t);
        }
        await cv(t, 'B-12', '媒体库（番剧）', '类型多选', '1440 宽；下拉开着，勾了 TV、剧场版；下拉上写「TV、剧场版」', test: test);
        await t.tap(find.byKey(const ValueKey('mo-lib-kind-movie')));
        await settle(t);
        await t.tapAt(const Offset(5, 5));
        await settle(t);
        await cv(t, 'B-13', '媒体库（番剧）', '只勾 TV', '1440 宽；下拉上写「TV」', test: test);
        await t.tap(find.byKey(const ValueKey('mo-lib-kinds')));
        await settle(t);
        for (final k in ['movie', 'ova', 'other']) {
          await t.tap(find.byKey(ValueKey('mo-lib-kind-$k')));
          await settle(t);
        }
        await t.tapAt(const Offset(5, 5));
        await settle(t);
        await t.tap(libRow('mo-lib-row-1'));
        await settle(t);
        await cv(t, 'B-14', '媒体库（番剧）', '选中一部', '1440 宽；右栏是番剧详情（没有改）', test: test);
        await t.tap(find.byKey(const ValueKey('mo-lib-overview')));
        await settle(t);
        final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(t.getCenter(find.byKey(ValueKey('mo-rail-${AppPageIds.torrent}'))));
        await settle(t);
        await cv(t, 'B-07', '媒体库（番剧）', '入口栏悬停提示', '1440 宽；鼠标停在入口栏的「下载」上', test: test);
        await mouse.moveTo(const Offset(700, 450));
        await settle(t);
        await mouse.removePointer();
        await settle(t);
        // 「+」只管添加来源：点了直接出对话框（B-11），没有菜单。
        final hover = await t.createGesture(kind: PointerDeviceKind.mouse);
        await hover.addPointer(location: Offset.zero);
        await hover.moveTo(t.getCenter(find.byKey(const ValueKey('mo-lib-add'))));
        await t.pump(const Duration(milliseconds: 700));
        await settle(t);
        await cv(t, 'B-05', '媒体库（番剧）', '「+」悬停提示', '1440 宽；鼠标停在「+」上：「添加来源」；点了直接出添加来源的对话框（B-11），没有菜单', test: test);
        await hover.moveTo(const Offset(700, 450));
        await settle(t);
        await hover.removePointer();
        await settle(t);
      }
      await finish(t, index);
    }, skip: moCanvasSkip);
  }

  // 圆形小窗：视频开着、离开播放器时窗口里浮一个圆。圆里的画面在测试里用一块渐变代替；
  // 收成圆、放回去的遮罩动画出不来，只摆停下来的样子。
  testWidgets('截图集 P 圆形小窗', (t) async {
    const test = '截图集 P 圆形小窗';
    addTearDown(() => MoMiniPlayerPosition.instance.value = MoMiniPos.initial);
    MoMiniPlayerPosition.instance.value = MoMiniPos.initial;
    final index = await host(t, size: const Size(1440, 900), video: true);
    const frameNote = '圆里的画面用一张编的「画」代替，做了高斯模糊（8）：看得出色调、看不清内容，红点不模糊；收成圆、放回去的动画截图上看不到';
    const mini = ValueKey('mo-mini-player');
    await cv(t, 'P-18', '播放器', '圆形小窗·默认位置', '1440 宽；视频开着、回到媒体库：直径 76 的圆在右下角，离两边各 24，右上角红点表示有视频开着；$frameNote', test: test);
    MoMiniPlayerPosition.instance.value = const MoMiniPos(MoMiniCorner.topRight, 120, 160);
    await settle(t);
    await cv(t, 'P-19', '播放器', '圆形小窗·拖到别处', '1440 宽；拖到右上方松手：记下离最近那个角的距离，下次启动还在这里', test: test);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(t.getCenter(find.byKey(mini)));
    await t.pump(const Duration(milliseconds: 700));
    await settle(t);
    await cv(t, 'P-20', '播放器', '圆形小窗·悬停提示', '1440 宽；鼠标停在圆上：「星屑邮局 第 8 集」', test: test);
    await mouse.moveTo(const Offset(700, 450));
    await settle(t);
    await mouse.removePointer();
    await settle(t);
    await t.tap(find.byKey(mini), buttons: kSecondaryButton);
    await settle(t);
    await cv(t, 'P-21', '播放器', '圆形小窗·右键菜单', '1440 宽；只有「关闭该视频」一项', test: test);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    await finish(t, index);
  }, skip: moCanvasSkip);

  // 没有视频时圆也在，点它进空的播放层。
  testWidgets('截图集 P 圆形小窗 没有视频', (t) async {
    const test = '截图集 P 圆形小窗 没有视频';
    addTearDown(() => MoMiniPlayerPosition.instance.value = MoMiniPos.initial);
    MoMiniPlayerPosition.instance.value = MoMiniPos.initial;
    final index = await host(t, size: const Size(1440, 900));
    await cv(t, 'P-22', '播放器', '圆形小窗·没有视频', '1440 宽；没有视频开着：圆照样在右下角，表面色底、中间播放图标，没有红点，右键没有菜单；悬停写「播放器」', test: test);
    await t.tap(find.byKey(const ValueKey('mo-mini-player')));
    await settle(t);
    await cv(t, 'P-23', '播放器', '空的播放层', '1440 宽；没有视频时点圆进来：正中「没有正在播放的视频」，主按钮「打开文件」（Ctrl O）、次级「打开链接」，左上角返回；进出照样是圆形遮罩', test: test);
    await finish(t, index);
  }, skip: moCanvasSkip);

  testWidgets('截图集 B 媒体库番剧 扫描、添加来源', (t) async {
    const test = '截图集 B 媒体库番剧 扫描、添加来源';
    MoLibraryScanner.instance.debugSetScanning(const MoScanProgress(sourceLabel: '客厅 NAS', dirsRead: 128, added: 6));
    addTearDown(() => MoLibraryScanner.instance.debugSetScanning(null));
    final index = await host(t, size: const Size(1440, 900));
    await cv(t, 'B-10', '媒体库（番剧）', '概览·正在扫描', '1440 宽；正在扫描客厅 NAS，读了 128 个文件夹、新加 6 个文件', test: test);
    MoLibraryScanner.instance.debugSetScanning(null);
    await settle(t);
    await t.tap(find.byKey(const ValueKey('mo-lib-add')));
    await settle(t);
    await cv(t, 'B-11', '媒体库（番剧）', '添加来源对话框', '1440 宽；点中栏的「+」直接出来', test: test);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    await finish(t, index);
  }, skip: moCanvasSkip);

  testWidgets('截图集 B 媒体库番剧 库是空的', (t) async {
    const test = '截图集 B 媒体库番剧 库是空的';
    for (final size in const [Size(1440, 900), Size(960, 600)]) {
      final index = await host(t, size: size, entries: const [], unrecognized: 0);
      await cv(t, 'B-09', '媒体库（番剧）', '库是空的', '${size.width.toInt()} 宽；一部番都没有', width: size.width.toInt(), test: test);
      await finish(t, index);
    }
    final light = await host(t, size: const Size(1440, 900), light: true);
    await cv(t, 'H-02', '媒体库（番剧）', '概览', '1440 宽，浅色；$libData', light: true, test: test);
    await finish(t, light);
  }, skip: moCanvasSkip);

  // ------------------------------------------------------------------ 截图集：概览
  // 今日放送、每日放送页、最近入库页。放送表是编的番名（不是真实作品），追的番的剧集从
  // `MoLibraryOverview.debugEpisodesOf` 来；海报都没有，画成写番名的字卡。
  const airingFillers = [
    '檐下气象台', '午后三点的渡轮', '橡果通讯社', '云端裁缝铺', '山茶花信号', '半岛铁匠铺', '夏夜标本室', '蓝莓星系', '纸鹤工坊', '听雨电台',
    '榕树下的棋手', '冬青巷七号', '萤火虫邮路', '浅滩灯会', '铃兰书简', '拾光杂货店', '候鸟观测站', '青柠海岸线', '钟楼守夜人', '麦田测绘队',
    '雾中养蜂人', '石板路尽头', '旧码头的钟', '海风图书车',
  ];
  // 一周每天几部别的番（第一个是今天）。
  const airingPerDay = [5, 4, 2, 3, 0, 4, 2];

  Future<MoDiscoverSettings> airingSetup({required bool enabled, required Future<List<MoBgmEpisode>?> Function(int id) episodes}) async {
    final settings = MoDiscoverSettings();
    await settings.setEnabled(enabled);
    MoDiscoverSettings.debugInstance = settings;
    MoLibraryOverview.debugEpisodesOf = episodes;
    moDebugAirOffset = const Duration(hours: 8);
    var next = 0;
    final days = <Map<String, Object?>>[];
    for (var i = 0; i < 7; i++) {
      final weekday = (now.weekday - 1 + i) % 7 + 1;
      final items = <Map<String, Object?>>[];
      for (var k = 0; k < airingPerDay[i]; k++) {
        items.add({
          'id': 700 + next,
          'name': 'Filler $next',
          'name_cn': airingFillers[next % airingFillers.length],
          'air_weekday': weekday,
          'eps': 12,
          'rating': {'total': 900 - k * 50, 'score': 7.2},
          // 摩多服务的条目带收藏人数和放送时间（日本时间，深夜档写过 24 点）。
          'collects': 5000 - k * 300,
          'air_time': const ['23:00', '24:30', '25:30', '22:00', '26:00'][k % 5],
        });
        next++;
      }
      days.add({'weekday': {'id': weekday}, 'items': items});
    }
    MoDiscover.debugInstance = MoDiscover(
      repository: () async => MoBangumiRepository(
        MoBangumiClient(
          httpClient: MockClient((r) async => http.Response.bytes(utf8.encode(jsonEncode(days)), 200, headers: {'content-type': 'application/json; charset=utf-8'})),
          version: '0.1',
          enabled: () => false,
          discoverEnabled: () => settings.enabled,
          delay: (_) async {},
        ),
        MoMemoryBangumiCache(),
      ),
      libraryCounts: () async => const {},
      subs: _Subs(),
      settings: settings,
      clock: () => now,
    );
    return settings;
  }

  void airingTearDown() {
    moDebugAirOffset = null;
    MoDiscover.debugInstance = null;
    MoDiscoverSettings.debugInstance = null;
    MoLibraryRecentPage.debugFiles = null;
  }

  // 追的番每周在 [offset] 那天放（那天是第 7 集）。
  final today0 = DateTime(now.year, now.month, now.day);
  final todayKey = today0.toIso8601String().substring(0, 10);
  List<MoBgmEpisode> weekly(int offset) => _eps(today0.add(Duration(days: offset)).subtract(const Duration(days: 7 * 6)));

  void goLib(WidgetTester t, MoLibView? view) => t.state<MoShellFrameState>(find.byType(MoShellFrame)).nav.go(MoRoute.library(view: view));

  testWidgets('截图集 B 媒体库番剧 今日放送和每日放送', (t) async {
    const test = '截图集 B 媒体库番剧 今日放送和每日放送';
    addTearDown(airingTearDown);
    // 追得多：在看、想看的 9 部今天都放，一行放不下。
    await airingSetup(enabled: true, episodes: (id) async => id <= 9 ? weekly(0) : null);
    var index = await host(t, size: const Size(1440, 900));
    await cv(t, 'B-15', '媒体库（番剧）', '今日放送·追得多', '1440 宽；$libData；在看想看的 9 部今天都放：一行全是追的番（在看在前），没有补别的番', test: test);
    await finish(t, index);
    // 追得少：今天只有 2 部追的番，开关开着，用今天放送的别的番按热度补满一行。
    await airingSetup(enabled: true, episodes: (id) async => id <= 9 ? weekly(id == 2 || id == 6 ? 0 : 1 + id % 6) : null);
    index = await host(t, size: const Size(1440, 900));
    await cv(t, 'B-16', '媒体库（番剧）', '今日放送·追得少要补', '1440 宽；今天放送的在看 1 部、想看 1 部在前，后面用今天放送的别的番按热度（先按收藏人数）补满；补的没有标；第二行写集数或评分和放送时间', test: test);
    // 「更多」进去的那一页：首页的每日放送（同一个组件），在媒体库右栏里。
    await t.tap(find.byKey(const ValueKey('mo-lib-overview-today-more')));
    await settle(t);
    await cv(t, 'B-18', '媒体库（番剧）', '每日放送', '1440 宽；点今日放送的「更多」：媒体库右栏里是首页的每日放送（同一排星期片，今天那一片选中、星期两个字青色）；下面列出那一天全部的番，没有「显示全部」，往下滚时星期片留在顶上；左上角「← 概览」；中栏「概览」照旧选中', test: test);
    // 从这一页点一部中栏里没有的番：番剧页照旧在右栏，中栏一项都不高亮。
    await t.tap(find.byKey(const ValueKey('mo-disc-card-701')));
    await settle(t);
    await cv(t, 'B-24', '媒体库（番剧）', '右栏打开中栏没有的番', '1440 宽；在每日放送里点了一部媒体库里没有的番：番剧页在右栏，中栏照旧在、一项都不高亮', test: test);
    await finish(t, index);
    // 开关没开：不出「开启」卡片，只列在看和想看的番（照概览的今日放送，不发请求）。
    await airingSetup(enabled: false, episodes: (id) async => id <= 9 ? weekly(id % 7) : null);
    index = await host(t, size: const Size(1440, 900));
    goLib(t, MoLibView.airing);
    await settle(t);
    await cv(t, 'B-19', '媒体库（番剧）', '每日放送·开关没开', '1440 宽；联网开关没开：不出「开启」卡片；只列在看和想看的番，星期片的数也只算这些，卡片第二行照概览的今日放送写「第 7 集」；页头灰字「在看和想看的番」，没有来源和刷新', test: test);
    await finish(t, index);
    // 今天没有放送：开关没开，追的番都没有剧集。（B-20「这一周没有」随七列日历去掉，编号不再用。）
    await airingSetup(enabled: false, episodes: (id) async => null);
    index = await host(t, size: const Size(1440, 900));
    await cv(t, 'B-17', '媒体库（番剧）', '今日放送·今天没有', '1440 宽；今天没有放送：一行灰字「今天没有放送」，「更多」照常', test: test);
    // 同一个设置点「更多」：一周都没有。
    await t.tap(find.byKey(const ValueKey('mo-lib-overview-today-more')));
    await settle(t);
    await cv(t, 'B-25', '媒体库（番剧）', '每日放送·这一周没有', '1440 宽；联网开关没开、在看和想看的番这一周都不放：星期片照留（不带部数），下面「这一周没有要放送的番」「现在只算在看和想看的番」，没有按钮', test: test);
    await finish(t, index);
  }, skip: moCanvasSkip);

  testWidgets('截图集 B 媒体库番剧 最近入库', (t) async {
    const test = '截图集 B 媒体库番剧 最近入库';
    addTearDown(airingTearDown);
    await airingSetup(enabled: false, episodes: (id) async => null);
    const nas = MoSourceRef(MoSourceKind.webdav, 'nas');
    const local = MoSourceRef(MoSourceKind.local, r'D:\Anime');
    final h = now.hour + now.minute / 60;
    // [d] 天前、那天的 [hour] 点入库（今天的不晚于现在）。
    int at(int d, double hour) => now.subtract(Duration(minutes: ((h - hour + d * 24) * 60).round())).millisecondsSinceEpoch;
    MoRecentFile f(int subject, int ep, int d, double hour, String group) {
      final name = '[$group] Show $subject - ${ep.toString().padLeft(2, '0')} [1080p].mkv';
      return MoRecentFile(
        source: nas,
        relPath: 'anime/$subject/$name',
        dirPath: 'anime/$subject',
        name: name,
        playablePath: 'webdav://nas/anime/$subject/$name',
        firstSeen: at(d, hour),
        subjectId: subject,
        episode: ep.toDouble(),
      );
    }

    MoRecentFile u(int i, int d, double hour) => MoRecentFile(
          source: local,
          relPath: '下载临时/clip$i.mkv',
          dirPath: '下载临时',
          name: 'clip$i.mkv',
          playablePath: 'D:\\Anime\\下载临时\\clip$i.mkv',
          firstSeen: at(d, hour),
        );
    MoLibraryRecentPage.debugFiles = () async => [
          f(1, 9, 0, h - 0.5, '晨星字幕组'),
          f(2, 4, 0, h - 1, '纸鸢字幕社'),
          f(2, 5, 0, h - 1, '纸鸢字幕社'),
          for (var i = 1; i <= 3; i++) u(i, 0, h - 2),
          f(4, 3, 1, 21, '晨星字幕组'),
          f(3, 6, 1, 20, 'Lumen-Raws'),
          f(7, 1, 1, 19, '纸鸢字幕社'),
          f(7, 2, 1, 19, '纸鸢字幕社'),
          f(5, 15, 1, 18, 'Lumen-Raws'),
          for (var e = 1; e <= 12; e++) f(12, e, 2, 21, '晨星字幕组'),
          f(15, 4, 2, 20, '晨星字幕组'),
          f(14, 1, 4, 21, 'Lumen-Raws'),
          f(5, 13, 4, 20, 'Lumen-Raws'),
          f(5, 14, 4, 20, 'Lumen-Raws'),
          for (var e = 1; e <= 12; e++) f(10, e, 10, 21, '北极光汉化'),
        ];
    final index = await host(t, size: const Size(1440, 900));
    await t.tap(find.byKey(const ValueKey('mo-lib-overview-recent-more')));
    await settle(t);
    // 卡片的悬停态只在鼠标的高亮模式下出（测试平台默认是触屏）。
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(t.getCenter(find.byKey(ValueKey('mo-recent-card-2@$todayKey'))));
    await settle(t);
    await cv(t, 'B-21', '媒体库（番剧）', '最近入库', '1440 宽；点最近入库的「更多」：按入库那一天分组（日期在上面），一部番当天的几集一张卡，一行 7 张；鼠标停在第二张上：播放键和「更多」；没认出来的文件夹也列', test: test);
    await mouse.moveTo(t.getCenter(find.byKey(ValueKey('mo-recent-card-${local.key}|下载临时@$todayKey'))));
    await settle(t);
    await cv(t, 'B-22', '媒体库（番剧）', '最近入库·悬停未识别', '1440 宽；鼠标停在没认出来的文件夹上：框压暗，正中间「指定」', test: test);
    await mouse.moveTo(Offset.zero);
    await finish(t, index);
    MoLibraryRecentPage.debugFiles = () async => const [];
    final empty = await host(t, size: const Size(1440, 900), entries: const [], unrecognized: 0);
    goLib(t, MoLibView.recent);
    await settle(t);
    await cv(t, 'B-23', '媒体库（番剧）', '最近入库·还没有入库', '1440 宽；一部番都没有：空状态和「添加来源」', test: test);
    await finish(t, empty);
  }, skip: moCanvasSkip);

  void openFolder(WidgetTester t, String? key) =>
      t.state<MoShellFrameState>(find.byType(MoShellFrame)).nav.go(MoRoute.library(folders: true, folder: key));

  for (final size in const [Size(1440, 900), Size(960, 600)]) {
    final w = size.width.toInt();
    final test = '截图集 C 媒体库文件夹 $w';
    testWidgets(test, (t) async {
      MoLibraryPage.debugCorrection = _ShotCorrection();
      addTearDown(() => MoLibraryPage.debugCorrection = null);
      // 「重新扫描」一直扫不完（截图 C-10）。
      MoLibraryPage.debugRescan = (source, dir) => Completer<void>().future;
      addTearDown(() => MoLibraryPage.debugRescan = null);
      final index = await host(t, size: size);
      // 脚上的「文件管理」：升到标题下面，列表换成大纲，右栏「全部来源」。
      await t.tap(find.byKey(const ValueKey('mo-lib-files')));
      await settle(t);
      await cv(t, 'C-02', '媒体库（来源目录）', '全部来源', '$w 宽；$folderData；地址栏只有「全部来源」，「上一级」禁用', width: w, test: test);
      openFolder(t, nasStar);
      await settle(t);
      await cv(t, 'C-01', '媒体库（来源目录）', '认出来的', '$w 宽；13 个文件（10 个视频，9 个认成「星屑邮局」，1 个没认出来；两个字幕、一个压缩包）', width: w, test: test);
      openFolder(t, nasSerial);
      await settle(t);
      await cv(t, 'C-12', '媒体库（来源目录）', '一层目录', '$w 宽；客厅 NAS › anime › 连载中：子文件夹在前，大小一栏写有几个文件', width: w, test: test);
      if (w == 1440) {
        await _sourcesV3(t, cv, settle, openFolder, test: test, nasStar: nasStar, nasSerial: nasSerial);
        openFolder(t, nasStar);
        await settle(t);
        await t.tap(find.byKey(const ValueKey('mo-folder-bar-more')));
        await settle(t);
        await cv(t, 'C-11', '媒体库（来源目录）', '「更多」', '1440 宽；地址栏右边的「更多」：打开番剧页、重新指定番剧', test: test);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle(t);
        await t.tap(find.byTooltip('更多').last);
        await settle(t);
        await cv(t, 'C-06', '媒体库（来源目录）', '文件「更多」菜单', '1440 宽；最后一行（外挂音轨 .mka）只有「复制路径」；视频的还有「指定番剧」，没有删除', test: test);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle(t);
        openFolder(t, 'webdav|nas|anime/连载中/2026 秋季合集');
        await settle(t);
        await cv(t, 'C-03', '媒体库（来源目录）', '两部番', '1440 宽；一个文件夹里放了两部番：「识别为」里各写各的番名', test: test);
        openFolder(t, moFolderKey(_shotLocal, '新建文件夹'));
        await settle(t);
        await cv(t, 'C-04', '媒体库（来源目录）', '没认出来', '1440 宽；本机来源（键是「打开位置」），5 个视频都没认出来：灰字后面直接一个「指定番剧」', test: test);
        await t.tap(find.byKey(const ValueKey('mo-folder-assign')));
        await settle(t);
        await cv(t, 'C-07', '媒体库（来源目录）', '指定番剧对话框', '1440 宽；没认出来的文件夹点「指定番剧」', test: test);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle(t);
        openFolder(t, moFolderKey(_shotLocal, '新建文件夹 (2)'));
        await settle(t);
        await cv(t, 'C-13', '媒体库（来源目录）', '空文件夹', '1440 宽；「没有文件」，空状态不带框', test: test);
        // C-14（筛选）、C-05（只看未识别）撤掉了：文件管理没有筛选。这两个号以后不用。
        openFolder(t, 'webdav|nas|anime/完结/[北极光汉化] Umibe no Tokeishi [13-24][1080p]');
        await settle(t);
        await cv(t, 'C-09', '媒体库（来源目录）', '名字开头一样的两个', '1440 宽；客厅 NAS · 完结 里两个文件夹名字开头一长段相同：大纲里加第二行写不同的那一段', test: test);
        await t.tap(find.byKey(const ValueKey('mo-folder-rescan')));
        await settle(t);
        await cv(t, 'C-10', '媒体库（来源目录）', '正在重新扫描', '1440 宽；点了「重新扫描」：键转圈，地址栏下面写「正在扫描…」', test: test);
      }
      await finish(t, index);
    }, skip: moCanvasSkip);
  }

  testWidgets('截图集 C 媒体库文件夹 连不上、浅色', (t) async {
    const test = '截图集 C 媒体库文件夹 连不上、浅色';
    final index = await host(t, size: const Size(1440, 900));
    _shotIndex(MoFolderIndex.instance, DateTime.now(), unreachable: {'webdav|nas'});
    await t.tap(find.byKey(const ValueKey('mo-lib-files')));
    await settle(t);
    openFolder(t, nasStar);
    await settle(t);
    await cv(t, 'C-08', '媒体库（来源目录）', '来源连不上', '1440 宽；客厅 NAS 连不上：大纲里那个来源的行尾写黄字「连不上」，右栏横幅，显示的是扫描时存下来的', test: test);
    await finish(t, index);
    MoFolderIndex.debugInstance = _shotIndex(MoFolderIndex(), DateTime.now());
    final light = await host(t, size: const Size(1440, 900), light: true);
    // 上一段进过文件管理（记着），这次进来就是它。
    if (find.byKey(const ValueKey('mo-lib-files')).evaluate().isNotEmpty) {
      await t.tap(find.byKey(const ValueKey('mo-lib-files')));
      await settle(t);
    }
    openFolder(t, nasStar);
    await settle(t);
    await cv(t, 'H-03', '媒体库（来源目录）', '认出来的', '1440 宽，浅色；$folderData', light: true, test: test);
    await finish(t, light);
  }, skip: moCanvasSkip);

  // 截图集 G：个人中心（外框里点入口栏的头像；页面用的单例换成测试自己的）。
  MoBangumiSync accountSingletons() {
    MoBangumiAccount.debugInstance = account;
    MoTracking.debugInstance = tracking;
    final s = _ShotSync(account: account, tracking: tracking, store: () async => store, clock: () => now);
    MoBangumiSync.debugInstance = s;
    return s;
  }

  Future<void> connected(WidgetTester t, {bool expired = false}) async {
    account.debugSet(
        user: const MoBgmUser(id: 7, username: 'acheng', nickname: '阿澄'), expiresAt: expired ? null : now.add(const Duration(days: 12)), unauthorized: expired);
    await t.runAsync(() async {
      for (final k in [MoBangumiSync.firstSyncKey, MoBangumiSync.readBackKey, MoBangumiSync.candidatesKey, MoBangumiSync.lastSyncKey]) {
        await store.db.delete('kv', where: 'key = ?', whereArgs: [k]);
      }
      await store.db.insert('kv', {'key': MoBangumiSync.firstSyncKey, 'value': '7'});
      await store.db.insert('kv', {'key': MoBangumiSync.readBackKey, 'value': '{"3":5,"2":7,"1":4,"4":1,"5":1}'});
      // 等着加到 Bangumi 的两部：本机真在追的（没有标记的番不进「添加到 Bangumi」对话框，G-04 要它们）。
      await store.db.insert('kv', {'key': MoBangumiSync.candidatesKey, 'value': '{"user":7,"items":[{"id":9,"t":"旧书店的猫店长","c":1},{"id":4,"t":"北纬三十度的雪","c":3}]}'});
      await store.db.insert('kv', {'key': MoBangumiSync.lastSyncKey, 'value': '${now.subtract(const Duration(minutes: 2)).millisecondsSinceEpoch}'});
    });
  }

  // 截图集 D：番剧详情（从媒体库点开，右栏是详情页）。连着 Bangumi 的几张：入口栏头像、中栏脚、详情页用同一个账号。
  Future<void> syncedRow(WidgetTester t, int id, {int remote = 3, String dirty = '[]'}) async {
    final followId = (await t.runAsync(() => tracking.record(id)))!.followId!;
    await t.runAsync(() => store.db.insert(
        'sync_state', {'follow_id': followId, 'target': 'bangumi', 'remote_snapshot': '{"collection":$remote}', 'synced_at': 1, 'dirty': dirty},
        conflictAlgorithm: ConflictAlgorithm.replace));
  }

  for (final size in const [Size(1440, 900), Size(960, 600)]) {
    final w = size.width.toInt();
    final test = '截图集 D 番剧详情 $w';
    testWidgets(test, (t) async {
      await connected(t);
      await syncedRow(t, 1);
      await syncedRow(t, 6, remote: 1);
      accountSingletons();
      final index = await host(t, size: size);
      await t.tap(libRow('mo-lib-row-1'));
      await settle(t);
      await cv(t, 'D-01', '番剧详情', '本机有文件', '$w 宽；媒体库里点「星屑邮局」：在看、看到第 7 集，本机有 9 集，已同步到 Bangumi', width: w, test: test);
      if (w == 1440) {
        await t.tap(find.byKey(const ValueKey('mo-series-status')));
        await settle(t);
        await cv(t, 'D-08', '番剧详情', '追番状态下拉', '1440 宽；点开「状态」', test: test);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle(t);
        // 「其他文件」：接在「剧集」页签的剧集列表下面，默认收起，标题行写总数。
        final seriesList = find.descendant(of: find.byKey(const ValueKey('mo-disc-subject-page-1')), matching: find.byType(Scrollable)).first;
        await t.scrollUntilVisible(find.byKey(const ValueKey('mo-series-other')), 200, scrollable: seriesList);
        await t.drag(seriesList, const Offset(0, -300));
        await settle(t);
        await cv(t, 'D-10', '番剧详情', '其他文件 · 收起', '1440 宽；往下滚到剧集列表后面：「其他文件」默认收起，标题行写总数 5', test: test);
        await t.tap(find.byKey(const ValueKey('mo-series-other-header')));
        await settle(t);
        await t.drag(seriesList, const Offset(0, -400));
        await settle(t);
        await cv(t, 'D-11', '番剧详情', '其他文件 · 展开', '1440 宽；点开「其他文件」：「未对上集」两个（一个等章节），「可能是这部番」三个（一个现在认成别的番），行尾「指定」', test: test);
        await t.tap(libRow('mo-lib-row-6'));
        await settle(t);
        await cv(t, 'D-02', '番剧详情', '只在追', '1440 宽；「群青调律师」想看，本机没有文件，连着 Bangumi', test: test);
      }
      await finish(t, index);
    }, skip: moCanvasSkip);
  }

  // ------------------------------------------------------------------ 截图集：番剧页页签
  // 番名、字幕组都是编的。「关联」里「月面邮差」借了媒体库里第 11 部的位置（看过、本机有文件，标题亮、行尾「看过」）。
  MoRelatedItem rel(int id, String name, {String relation = '续集', String platform = 'TV', String? date, int eps = 12}) =>
      MoRelatedItem(id: id, relation: relation, name: name, nameCn: name, platform: platform, date: date, eps: eps);
  // 摩多服务排好的样子（六个组）：Bangumi 记成「续集」的 OVA 排在番外，关系名照旧。
  List<MoRelatedItem> starRelated({bool many = false}) => [
        rel(11, '星屑邮局 开业之前', relation: '前传', date: '2024-04-01').withGroup(moGroupPrequel),
        rel(901, '星屑邮局 第二季', date: '2027-04-01', eps: 0).withGroup(moGroupSequel),
        if (many)
          for (var i = 0; i < 9; i++) rel(910 + i, '星屑邮局 第${i + 3}季', date: '${2028 + i}-04-01').withGroup(moGroupSequel),
        rel(902, '星屑邮局 剧场版 寄往银河的信', platform: '剧场版', date: '2025-08-01', eps: 1).withGroup(moGroupMovie),
        rel(903, '星屑邮局 分拣员的假日', relation: '番外篇', platform: 'OVA', date: '2025-06-01', eps: 2).withGroup(moGroupExtra),
        rel(908, '星屑邮局 夜班特辑', platform: 'OVA', date: '2026-03-01', eps: 1).withGroup(moGroupExtra),
        rel(906, '月面邮差', relation: '相同世界观', date: '2024-10-01').withGroup(moGroupOther),
        rel(904, '星屑邮局 总集篇 写给迟到的人', relation: '总集篇', date: '2025-12-01', eps: 1).withGroup(moGroupOther),
        rel(905, '邮差小队出动！', relation: '衍生', platform: 'WEB', date: '2026-01-01', eps: 8).withGroup(moGroupOther),
      ];
  MoSubscription starSub() {
    final t = DateTime(2026, 11, 1);
    return MoSubscription(
      follow: MoFollow(id: 'f1', subjectId: 1, title: '星屑邮局', createdAt: t, updatedAt: t),
      rule: MoRule(id: 'r1', followId: 'f1', groups: const ['晨星字幕组'], resolutions: const ['1080p'], subtitleLangs: const ['简繁外挂'], auto: true, createdAt: t, updatedAt: t),
    );
  }

  Finder seriesScroll(int id) => find.descendant(of: find.byKey(ValueKey('mo-disc-subject-page-$id')), matching: find.byType(Scrollable)).first;

  testWidgets('截图集 D 番剧详情 页签', (t) async {
    const test = '截图集 D 番剧详情 页签';
    await connected(t);
    await syncedRow(t, 1);
    await syncedRow(t, 6, remote: 1);
    accountSingletons();
    shotRelated = (id) => switch (id) {
          1 => starRelated(),
          6 => [rel(907, '群青调律师 序曲', relation: '前传', platform: 'OVA', date: '2025-03-01', eps: 2).withGroup(moGroupExtra)],
          // 「雨后的温室」是剧场版（不是电视动画正篇）：最上面「正篇」列它所属的电视动画两季。
          7 => [
              rel(921, '雨后的温室', relation: '前传', date: '2024-04-01').withGroup(moGroupMain),
              rel(922, '雨后的温室 第二季', relation: '', date: '2025-10-01').withGroup(moGroupMain),
              rel(923, '雨后的温室 温室里的冬天', relation: '续集', platform: 'OVA', date: '2026-02-01', eps: 1).withGroup(moGroupExtra),
            ],
          _ => null,
        };
    shotSubs = [starSub()];
    shotVersions = true;
    final index = await host(t, size: const Size(1440, 900));
    await t.tap(libRow('mo-lib-row-1'));
    await settle(t);
    await cv(t, 'D-12', '番剧详情', '剧集·有文件', '1440 宽；订阅了的番：资料头「播放」右边是「已订阅」，第一行本机文件的情况和「打开文件夹」「查看文件」；右列只有「关联」', test: test);
    await t.tap(find.byKey(const ValueKey('mo-series-tab-sources')));
    await settle(t);
    await cv(t, 'D-15', '番剧详情', '片源·订阅了', '1440 宽；「片源」只有「字幕组版本」，订了的组写「已订阅」', test: test);
    await t.tap(find.byKey(const ValueKey('mo-series-tab-episodes')));
    await settle(t);
    await t.drag(seriesScroll(1), const Offset(0, -220));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('mo-related-others-toggle')));
    await settle(t);
    await cv(t, 'D-17', '番剧详情', '关联·其他展开', '1440 宽；往下滚了一点，右列「番外」「其他」的第二行最前面写 Bangumi 的关系名（记成续集的 OVA 写「续集」），「其他」点开', test: test);
    await t.tap(libRow('mo-lib-row-6'));
    await settle(t);
    await cv(t, 'D-13', '番剧详情', '剧集·没有文件', '1440 宽；「群青调律师」想看、没订阅、本机没有文件：主按钮「订阅」，放送了的集写「没有文件」，行尾「找片源」', test: test);
    await t.tap(find.byKey(const ValueKey('mo-series-tab-sources')));
    await settle(t);
    await cv(t, 'D-14', '番剧详情', '片源·没订阅', '1440 宽；没订阅：只有「字幕组版本」，订阅的入口在版本行上', test: test);
    await t.tap(find.byKey(const ValueKey('mo-series-tab-episodes')));
    await settle(t);
    // 「找片源」在「章节」的行上，平时收着。
    await t.ensureVisible(find.byKey(const ValueKey('mo-series-chapters-header')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('mo-series-chapters-header')));
    await settle(t);
    addTearDown(() => MoSeriesPage.debugChaptersOpen = null);
    final find6 = find.byWidgetPredicate((w) => w.key is ValueKey && '${(w.key as ValueKey).value}'.startsWith('mo-series-ep-find-')).last;
    await t.ensureVisible(find6);
    await settle(t);
    await t.tap(find6);
    await settle(t);
    await cv(t, 'D-16', '番剧详情', '片源·找某一集', '1440 宽；从剧集行的「找片源」过来：筛选片「第 N 集」，只留有这一集的版本，行尾「下载第 N 集」，表下面写谁还没有', test: test);
    await t.tap(libRow('mo-lib-row-7'));
    await settle(t);
    await cv(t, 'D-21', '番剧详情', '关联·正篇在前', '1440 宽；「雨后的温室」是剧场版（不是电视动画正篇）：右列最上面「正篇」列它所属的电视动画两季，不分前传后续；Bangumi 记成「续集」的 OVA 在「番外」，第二行写「续集」', test: test);
    await finish(t, index);
  }, skip: moCanvasSkip);

  testWidgets('截图集 D 番剧详情 页签 窄窗口、没有关联、关联很多', (t) async {
    const test = '截图集 D 番剧详情 页签 窄窗口、没有关联、关联很多';
    await connected(t);
    await syncedRow(t, 1);
    accountSingletons();
    shotSubs = [starSub()];
    shotVersions = true;
    shotRelated = (id) => id == 1 ? starRelated() : null;
    var index = await host(t, size: const Size(960, 600));
    await t.tap(libRow('mo-lib-row-1'));
    await settle(t);
    await t.drag(seriesScroll(1), const Offset(0, -260));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('mo-series-tab-related')));
    await settle(t);
    await cv(t, 'D-18', '番剧详情', '窄窗口·关联页签', '960 宽：没有右列，三个页签，停在「关联」', width: 960, test: test);
    await finish(t, index);
    shotRelated = (id) => null;
    index = await host(t, size: const Size(1440, 900));
    await t.tap(libRow('mo-lib-row-1'));
    await settle(t);
    await cv(t, 'D-19', '番剧详情', '没有关联', '1440 宽；没有可显示的关联：单列，页签栏和内容占满整行', test: test);
    await finish(t, index);
    shotRelated = (id) => id == 1 ? starRelated(many: true) : null;
    index = await host(t, size: const Size(1440, 900));
    await t.tap(libRow('mo-lib-row-1'));
    await settle(t);
    await cv(t, 'D-20', '番剧详情', '关联很多', '1440 宽；后续 10 部：先显示 5 部，下面「显示全部 10 部」；下面依次是剧场版、番外、其他', test: test);
    await finish(t, index);
  }, skip: moCanvasSkip);

  testWidgets('截图集 D 番剧详情 各状态', (t) async {
    const test = '截图集 D 番剧详情 各状态';
    // 详情页用的同步换成能摆出「没同步上」的。
    sync.dispose();
    final shotSync = _ShotSync(account: account, tracking: tracking, store: () async => store, clock: () => now);
    sync = shotSync;
    await connected(t);
    await syncedRow(t, 1);
    accountSingletons();
    var index = await host(t, size: const Size(1440, 900));
    await t.tap(libRow('mo-lib-row-1'));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('mo-series-status')));
    await settle(t);
    await t.tap(find.text('未标记').last);
    await settle(t);
    await cv(t, 'D-04', '番剧详情', '改成未标记确认框', '1440 宽；同步过 Bangumi 的番，状态改回「未标记」', test: test);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    seriesDown = true;
    await t.tap(libRow('mo-lib-row-3'));
    await settle(t);
    await cv(t, 'D-05', '番剧详情', '资料没取到', '1440 宽；Bangumi 连不上，本机有 6 集', test: test);
    await finish(t, index);
    seriesDown = false;

    await syncedRow(t, 1, dirty: '["collection","ep_status"]');
    shotSync.shotFailure = MoBgmUserFailure.unavailable;
    accountSingletons();
    index = await host(t, size: const Size(1440, 900));
    await t.tap(libRow('mo-lib-row-1'));
    await settle(t);
    await cv(t, 'D-06', '番剧详情', '没同步上', '1440 宽；改了状态和进度，连不上 Bangumi，等着重试', test: test);
    await finish(t, index);
    shotSync.shotFailure = null;

    await connected(t, expired: true);
    accountSingletons();
    index = await host(t, size: const Size(1440, 900));
    await t.tap(libRow('mo-lib-row-1'));
    await settle(t);
    await cv(t, 'D-07', '番剧详情', '令牌到期', '1440 宽；Bangumi 令牌失效，有改动等着同步', test: test);
    await finish(t, index);

    account.debugSet();
    accountSingletons();
    index = await host(t, size: const Size(1440, 900));
    await t.tap(libRow('mo-lib-row-1'));
    await settle(t);
    await cv(t, 'D-09', '番剧详情', '没连账号', '1440 宽；本机有 9 集，没连 Bangumi（记录只在本机）', test: test);
    await finish(t, index);

    await connected(t);
    await syncedRow(t, 1);
    accountSingletons();
    index = await host(t, size: const Size(1440, 900), light: true);
    await t.tap(libRow('mo-lib-row-1'));
    await settle(t);
    await cv(t, 'H-04', '番剧详情', '本机有文件', '1440 宽，浅色；媒体库里点「星屑邮局」', light: true, test: test);
    await finish(t, index);
  }, skip: moCanvasSkip);

  // 番剧页新的资料头、评分浮层、「角色」页签、资料不全，人物页（声优、制作人员）、
  // 角色页。人物页、角色页开在媒体库右栏（中栏一行都不高亮）；资料不全那一部从首页的搜索结果打开。
  testWidgets('截图集 D 番剧详情 资料、角色、人物', (t) async {
    const test = '截图集 D 番剧详情 资料、角色、人物';
    await connected(t);
    await syncedRow(t, 1);
    accountSingletons();
    // 编的是官方来源的资料：导演、制作公司的编号另外取。
    final source = MoNet.instance.bgmSource;
    MoNet.instance.bgmSource = MoBgmSource.official;
    addTearDown(() => MoNet.instance.bgmSource = source);
    shotFacts = true;
    shotRelated = (id) => id == 1 ? starRelated() : null;
    shotSubs = [starSub()];
    // 人物页、角色页和首页打开的番剧页用的单例。首页打开的番剧页取剧集要先开媒体库的库，测试里没有，剧集表是空的。
    final repo = MoBangumiRepository(
      MoBangumiClient(
        httpClient: MockClient((r) async => _shotFactsRoute(r.url.path) ?? http.Response('', 404)),
        version: '0.1',
        enabled: () => true,
        discoverEnabled: () => true,
        delay: (_) async {},
      ),
      MoMemoryBangumiCache(),
    );
    MoDiscover.debugInstance = MoDiscover(
      repository: () async => repo,
      libraryCounts: () async => const {},
      subs: _Subs(const []),
      clock: () => now,
    );
    addTearDown(() => MoDiscover.debugInstance = null);
    final index = await host(t, size: const Size(1440, 900));
    await t.tap(libRow('mo-lib-row-1'));
    await settle(t);
    // 鼠标停在「白砂动画」上：悬停变亮、加下划线（测试里默认是触屏的高亮方式，换成鼠标的）。
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
    final studio = find.byKey(const ValueKey('mo-series-credit-studio-0'));
    final g = await t.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: t.getCenter(studio));
    await t.pump();
    await g.moveTo(t.getCenter(studio));
    await settle(t);
    await cv(t, 'D-20', '番剧详情', '资料头·导演和制作公司',
        '1440 宽；资料行加了季度、原作类型，下面一行「导演 早川千寻　制作公司 白砂动画」（鼠标停在「白砂动画」上），动作行最右边「去 Bangumi」，页签栏多了「角色」',
        test: test);
    await g.removePointer();
    await settle(t);
    await t.tap(find.byKey(const ValueKey('mo-series-fact-rating')));
    await settle(t);
    await cv(t, 'D-21', '番剧详情', '评分浮层', '1440 宽；点「Bangumi 7.8」：评分、1,286 人评分、排名，1–10 分的分布，五种收藏人数', test: test);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    await t.tap(find.byKey(const ValueKey('mo-series-tab-characters')));
    await settle(t);
    await cv(t, 'D-22', '番剧详情', '角色页签', '1440 宽；「角色」页签：主角 4 个全列，配角先列 6 个、后面「显示全部 24 个」，「其他 9」收起', test: test);
    await t.tap(find.byKey(const ValueKey('mo-cv-901')));
    await settle(t);
    await settle(t);
    await cv(t, 'D-24', '番剧详情', '人物页·声优', '1440 宽；角色页签里点「CV 白石遥」：开在右栏，「配音的角色」在前（先列 9 个），「参与的动画」在后', test: test);
    await t.tap(find.byKey(const ValueKey('mo-people-back')));
    await settle(t);
    await t.drag(seriesScroll(1), const Offset(0, 600));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('mo-series-credit-director-0')));
    await settle(t);
    await settle(t);
    await cv(t, 'D-25', '番剧详情', '人物页·制作人员', '1440 宽；资料头里点「导演 早川千寻」：只有「参与的动画」（先列 12 部），第二行写职位', test: test);
    await t.tap(find.byKey(const ValueKey('mo-people-back')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('mo-series-tab-characters')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('mo-char-row-501')));
    await settle(t);
    await settle(t);
    await cv(t, 'D-26', '番剧详情', '角色页', '1440 宽；角色页签里点「莉拉」：资料下面一行「CV 白石遥」，正文「出场的动画」，剧场版换了声优的那一部写「CV 小林真由」', test: test);
    MoNav.maybeOf(t.element(find.byType(MoLibraryPage)))!
        .go(const MoRoute.subject(MoBgmCatalogItem(id: 950, name: '灯台と鯨 特別編', nameCn: '灯塔与鲸 特别篇'), back: '搜索结果'));
    await settle(t);
    await settle(t);
    await cv(t, 'D-23', '番剧详情', '资料不全', '1440 宽；首页搜索结果里打开一部老 OVA：只知道年份写「2009 年」，没有导演、制作公司那一行，没有「角色」页签；页脚是新的署名（剧集表是空的：测试里取不到剧集）', test: test);
    await finish(t, index);
  }, skip: moCanvasSkip);

  for (final size in const [Size(1440, 900), Size(960, 600)]) {
    final w = size.width.toInt();
    final test = '截图集 G 个人中心 $w';
    testWidgets(test, (t) async {
      await connected(t);
      final s = accountSingletons();
      await t.runAsync(() => s.reload());
      final index = await host(t, size: size);
      await t.tap(find.byKey(const ValueKey('mo-rail-account')));
      await settle(t);
      await cv(t, 'G-01', '个人中心', '连着·快到期', '$w 宽；连着 Bangumi，令牌 12 天后到期，2 部番等着加到 Bangumi', width: w, test: test);
      if (w == 1440) {
        await t.tap(find.byKey(const ValueKey('mo-account-add')));
        await settle(t);
        await cv(t, 'G-04', '个人中心', '「添加到 Bangumi」对话框', '1440 宽；本机在追、Bangumi 上没有的 2 部', test: test);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle(t);
        await t.tap(find.byKey(const ValueKey('mo-account-disconnect')));
        await settle(t);
        await cv(t, 'G-05', '个人中心', '断开确认', '1440 宽；已连接的服务里点「断开」', test: test);
      }
      await finish(t, index);
    }, skip: moCanvasSkip);
  }

  testWidgets('截图集 G 个人中心 各状态', (t) async {
    const test = '截图集 G 个人中心 各状态';
    accountSingletons();
    var index = await host(t, size: const Size(1440, 900));
    await t.tap(find.byKey(const ValueKey('mo-rail-account')));
    await settle(t);
    await cv(t, 'G-02', '个人中心', '没连', '1440 宽；没连 Bangumi，本机有在追的番', test: test);
    await t.tap(find.byKey(const ValueKey('mo-account-connect')));
    await settle(t);
    await t.enterText(find.byKey(const ValueKey('mo-bgm-token')), 'abcdefghijklmnopqrstuvwxyz0123456789');
    await settle(t);
    await cv(t, 'G-03', '个人中心', '连接 Bangumi 对话框', '1440 宽；贴了一串编的令牌', test: test);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    await finish(t, index);

    await connected(t, expired: true);
    var s = accountSingletons();
    await t.runAsync(() => s.reload());
    index = await host(t, size: const Size(1440, 900));
    await t.tap(find.byKey(const ValueKey('mo-rail-account')));
    await settle(t);
    await cv(t, 'G-06', '个人中心', '令牌过期', '1440 宽；Bangumi 令牌失效，等着重新连接', test: test);
    await finish(t, index);

    await connected(t);
    s = accountSingletons();
    await t.runAsync(() => s.reload());
    index = await host(t, size: const Size(1440, 900), light: true);
    await t.tap(find.byKey(const ValueKey('mo-rail-account')));
    await settle(t);
    await cv(t, 'H-07', '个人中心', '连着', '1440 宽，浅色；连着 Bangumi', light: true, test: test);
    await finish(t, index);
  }, skip: moCanvasSkip);

  // 文件夹看法（现在的文件管理）。`MODUO_SHOTS_DIR=… --plain-name "文件夹看法"`。
  for (final size in const [Size(1440, 900), Size(960, 600)]) {
    final w = size.width.toInt();
    testWidgets('文件夹看法 $w', (t) async {
      final index = await host(t, size: size);
      await t.tap(find.byKey(const ValueKey('mo-lib-files')));
      await settle(t);
      await shot(t, '$w-6d-01-全部来源');
      for (final (dir, name) in const [
        ('anime/连载中/[晨星字幕组] Hoshikuzu Post Office [1080p][CHS]', '02-认出来的'),
        ('anime/连载中/Kohaku Houkago BD', '03-没认出来'),
        ('anime/连载中/2026 秋季合集', '04-两部番'),
      ]) {
        final row = find.byKey(ValueKey('mo-lib-tree-webdav|nas|$dir'));
        // 窗口矮的时候这一行可能在树的外面，从头往下找。
        final shown = find.byWidgetPredicate((w) => w.key is ValueKey && '${(w.key as ValueKey).value}'.startsWith('mo-lib-tree-webdav|nas'));
        final tree = Scrollable.of(t.element(shown.first)).position;
        for (var at = 0.0; row.evaluate().isEmpty && at <= tree.maxScrollExtent; at += 60) {
          tree.jumpTo(at);
          await t.pump();
        }
        await t.ensureVisible(row);
        await settle(t);
        await t.tap(row);
        await settle(t);
        await shot(t, '$w-6d-$name');
      }
      await t.tap(find.byKey(const ValueKey('mo-lib-files-bar')));
      await settle(t);
      await t.tap(find.byKey(const ValueKey('mo-lib-filter')));
      await settle(t);
      await shot(t, '$w-6d-06-番剧-筛选');
      await t.tapAt(const Offset(5, 5));
      await settle(t);
      await t.tap(find.byKey(const ValueKey('mo-lib-add')));
      await settle(t);
      await shot(t, '$w-6d-08-添加来源对话框');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(t);
      await finish(t, index);
    }, skip: skip);
  }

  testWidgets('文件夹看法 来源连不上、浅色', (t) async {
    final index = await host(t, size: const Size(1440, 900));
    _shotIndex(MoFolderIndex.instance, DateTime.now(), unreachable: {'webdav|nas'});
    await t.tap(find.byKey(const ValueKey('mo-lib-files')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('mo-lib-tree-webdav|nas|anime/连载中/[晨星字幕组] Hoshikuzu Post Office [1080p][CHS]')));
    await settle(t);
    await shot(t, '1440-6d-07-来源连不上');
    await finish(t, index);
    MoFolderIndex.debugInstance = _shotIndex(MoFolderIndex(), DateTime.now());
    final light = await host(t, size: const Size(1440, 900), light: true);
    if (find.byKey(const ValueKey('mo-lib-files')).evaluate().isNotEmpty) {
      await t.tap(find.byKey(const ValueKey('mo-lib-files')));
      await settle(t);
    }
    await t.tap(find.byKey(const ValueKey('mo-lib-tree-webdav|nas|anime/连载中/[晨星字幕组] Hoshikuzu Post Office [1080p][CHS]')));
    await settle(t);
    await shot(t, '浅色-1440-6d-文件夹');
    await finish(t, light);
  }, skip: skip);

  testWidgets('入口栏 浅色', (t) async {
    final index = await host(t, size: const Size(1440, 900), light: true);
    await shot(t, '浅色-1440-媒体库');
    await finish(t, index);
  }, skip: skip);

  testWidgets('媒体库 浅色', (t) async {
    final index = await host(t, size: const Size(1440, 900), light: true);
    await shot(t, '浅色-1440-概览');
    await t.tap(libRow('mo-lib-row-1'));
    await settle(t);
    await shot(t, '浅色-1440-番剧详情');
    await finish(t, index);
  }, skip: skip);
}

// ------------------------------------------------------------------ 文件夹看法的编的数据

const _shotNas = MoSourceRef(MoSourceKind.webdav, 'nas', label: '客厅 NAS', address: 'https://nas.example.test/anime');
const _shotLocal = MoSourceRef(MoSourceKind.local, r'D:\Anime', label: '本机');

List<MoFolderSource> _shotSources(DateTime now) => [
      MoFolderSource(source: _shotNas, lastScanAt: DateTime(now.year, now.month, now.day, 21, 40), roots: const [
        MoScanRoot(id: 1, source: _shotNas, relPath: 'anime/连载中', locator: '/anime/连载中/'),
        MoScanRoot(id: 2, source: _shotNas, relPath: 'anime/完结', locator: '/anime/完结/'),
      ]),
      MoFolderSource(source: _shotLocal, lastScanAt: DateTime(now.year, now.month, now.day, 9, 12), roots: const [
        MoScanRoot(id: 3, source: _shotLocal, relPath: '', locator: r'D:\Anime'),
      ]),
    ];

/// 文件管理：作品文件夹、两个来源的扫描目录、一个空文件夹（本机 › 新建文件夹 (2)），
/// 星屑邮局那个文件夹里另有两个字幕和一个压缩包（后台现列时才看得到的那些）。
MoFolderIndex _shotIndex(MoFolderIndex index, DateTime now, {Set<String> unreachable = const {}}) {
  final folders = _shotFolders();
  return index
    ..debugSet(
      folders: folders,
      sources: _shotSources(now),
      unreachable: unreachable,
      dirs: [
        for (final f in folders)
          MoDirRow(source: f.source, rel: f.groupDir, videos: f.files, recognized: f.recognized, bytes: f.bytes, modified: DateTime(2026, 11, 20, 21, 40)),
        const MoDirRow(source: _shotLocal, rel: '新建文件夹 (2)'),
      ],
      extras: {
        'webdav|nas|anime/连载中/[晨星字幕组] Hoshikuzu Post Office [1080p][CHS]': [
          MoListedEntry(
              name: '[晨星字幕组] Hoshikuzu Post Office - 08 [1080p][CHS].ass', isDirectory: false, locator: '/a.ass', size: 41 << 10, modified: DateTime(2026, 11, 16, 1, 23)),
          MoListedEntry(
              name: '[晨星字幕组] Hoshikuzu Post Office - 09 [1080p][CHS].ass', isDirectory: false, locator: '/b.ass', size: 38 << 10, modified: DateTime(2026, 11, 23, 0, 48)),
          // 压缩包、字体这些不列，样本照实际：外挂音轨
          MoListedEntry(
              name: '[晨星字幕组] Hoshikuzu Post Office - 09 [1080p][CHS].mka', isDirectory: false, locator: '/c.mka', size: 37 << 20, modified: DateTime(2026, 11, 23, 0, 50)),
        ],
      },
    );
}

MoFolderSummary _sf(MoSourceRef s, String dir, int files, int recognized, Map<int, String> subjects) => MoFolderSummary(
      source: s,
      groupDir: dir,
      files: files,
      recognized: recognized,
      bytes: files * (1500 << 20),
      subjects: {for (final e in subjects.entries) e.key: (title: e.value, files: recognized ~/ subjects.length)},
    );

List<MoFolderSummary> _shotFolders() => [
      _sf(_shotNas, 'anime/连载中/[晨星字幕组] Hoshikuzu Post Office [1080p][CHS]', 10, 9, {1: '星屑邮局'}),
      _sf(_shotNas, 'anime/连载中/Shiokaze Library', 6, 6, {2: '潮汐图书馆'}),
      _sf(_shotNas, 'anime/连载中/Kamihikouki Kouro', 7, 7, {3: '纸飞机航线'}),
      _sf(_shotNas, 'anime/连载中/Hokui 30do no Yuki', 5, 5, {4: '北纬三十度的雪'}),
      _sf(_shotNas, 'anime/连载中/Kohaku Houkago BD', 6, 0, {}),
      _sf(_shotNas, 'anime/连载中/2026 秋季合集', 5, 5, {3: '纸飞机航线', 4: '北纬三十度的雪'}),
      _sf(_shotNas, 'anime/完结/Dai7 Machiaishitsu', 12, 12, {11: '第七号候车室'}),
      _sf(_shotNas, 'anime/完结/[北极光汉化] Umibe no Tokeishi [01-12][1080p]', 12, 12, {10: '海边的修表匠'}),
      _sf(_shotNas, 'anime/完结/[北极光汉化] Umibe no Tokeishi [13-24][1080p]', 12, 12, {10: '海边的修表匠'}),
      _sf(_shotNas, 'anime/完结/未整理', 3, 0, {}),
      _sf(_shotLocal, 'Yakou Doubutsu', 25, 25, {5: '夜行动物观察日记'}),
      _sf(_shotLocal, 'Yakou Doubutsu SP', 2, 2, {5: '夜行动物观察日记'}),
      _sf(_shotLocal, '新建文件夹', 5, 0, {}),
    ];

List<MoFolderFile> _shotFiles(MoSourceRef source, String dir) {
  // 修改时间：一周一集，周六深夜；没认出来的放去年的。集的 id 是番号乘 100 加集数（播放进度按集算）。
  MoFolderFile f(String name, {int? subject, String? title, double? ep, int mb = 1600}) => MoFolderFile(
        source: source,
        relPath: '$dir/$name',
        dirPath: dir,
        name: name,
        locator: '/$dir/$name',
        playablePath: 'webdav://nas/$dir/$name',
        size: mb << 20,
        subjectId: subject,
        seriesTitle: title,
        episodeId: subject == null || ep == null ? null : subject * 100 + ep.round(),
        episodeNumber: ep,
        modified: ep == null ? DateTime(2025, 3, 2, 12) : DateTime(2026, 9, 20 + 7 * (ep.round() - 1), 23, 30),
      );
  if (dir.contains('Hoshikuzu')) {
    return [
      for (var i = 1; i <= 9; i++) f('[晨星字幕组] Hoshikuzu Post Office - 0$i [1080p][CHS].mkv', subject: 1, title: '星屑邮局', ep: i.toDouble(), mb: 1500 + i * 20),
      f('[晨星字幕组] Hoshikuzu Post Office - NCOP [1080p].mkv', mb: 212),
    ];
  }
  if (dir.contains('Umibe')) {
    final base = dir.contains('13-24') ? 12 : 0;
    return [
      for (var i = 1; i <= 12; i++)
        f('[北极光汉化] Umibe no Tokeishi - ${(base + i).toString().padLeft(2, '0')} [1080p].mkv', subject: 10, title: '海边的修表匠', ep: (base + i).toDouble(), mb: 1100),
    ];
  }
  if (dir.endsWith('(2)') || dir.isEmpty || dir == 'anime' || dir == 'anime/连载中' || dir == 'anime/完结') return const [];
  if (dir.contains('新建文件夹')) return [for (var i = 1; i <= 5; i++) f('Hanabi Sketch - 0$i [1080p].mp4', mb: 900)];
  if (dir.contains('Kohaku')) return [for (var i = 1; i <= 6; i++) f('Kohaku Houkago - 0$i [BD 1080p].mkv', mb: 2100)];
  if (dir.contains('秋季合集')) {
    return [
      f('[Lumen-Raws] Kamihikouki Kouro - 05 [1080p].mkv', subject: 3, title: '纸飞机航线', ep: 5, mb: 1300),
      f('[Lumen-Raws] Kamihikouki Kouro - 06 [1080p].mkv', subject: 3, title: '纸飞机航线', ep: 6, mb: 1200),
      for (var i = 1; i <= 3; i++) f('[晨星字幕组] Hokui 30do no Yuki - 0$i [1080p].mkv', subject: 4, title: '北纬三十度的雪', ep: i.toDouble(), mb: 1000),
    ];
  }
  return [f('ep01.mkv')];
}

/// 截图集的「指定番剧」对话框：不读数据库，直接给一个没认出来的作品组。
class _ShotCorrection extends MoLibraryCorrection {
  _ShotCorrection() : super(store: () async => throw StateError('截图测试不读库'), sources: () async => const []);

  @override
  bool get searchEnabled => true;

  @override
  Future<MoCorrectionTarget?> target(MoSourceRef source, String groupDir) async => MoCorrectionTarget(
        source: source,
        groupDir: groupDir,
        // 和文件夹页同一份编的文件。
        files: [for (final f in _shotFiles(source, groupDir)) MoRecFile(relPath: f.relPath, title: f.name.split(' - ').first, episode: f.episodeNumber)],
        state: MoRecState.unmatched,
      );

  @override
  Future<List<MoBgmSubject>> search(String keyword) async => const [];

  /// 一起指定（C-25）：候选是选中的视频现在认成的那部。
  @override
  Future<MoBgmSubject?> subject(int id) async => MoBgmSubject(id: id, name: 'Hoshikuzu Yuubinkyoku', nameCn: '星屑邮局', eps: 12);
}

/// 截图集的个人中心：外框启动时不接上同步（真的 attach 会从设置重读账号、连着就去同步），状态由测试写进库再 reload。
class _ShotSync extends MoBangumiSync {
  _ShotSync({super.account, super.tracking, super.store, super.clock}) : super(pushDelay: const Duration(hours: 1));

  /// 截图 D-06：上一次同步没完成的原因。
  MoBgmUserFailure? shotFailure;

  @override
  MoBgmUserFailure? get failure => shotFailure ?? super.failure;

  @override
  Future<void> attach() async {}
}

/// 截图 D-10、D-11：星屑邮局的「其他文件」。未对上集两个（一个等章节），可能是这部番三个（一个现在认成别的番）。
MoOtherFile _otherFile(String dir, String name, {bool waiting = false, String? otherTitle}) => MoOtherFile(
      file: MoSubjectFile(
        source: const MoSourceRef(MoSourceKind.webdav, 'nas', label: '客厅 NAS'),
        relPath: '$dir/$name',
        dirPath: dir,
        name: name,
        locator: '/$dir/$name',
        playablePath: '/$dir/$name',
        size: 1200 << 20,
      ),
      waiting: waiting,
      otherTitle: otherTitle,
    );

final _shotOtherFiles = MoOtherFiles(
  unmatched: [
    _otherFile('anime/连载中/星屑邮局', '[晨星字幕组] 星屑邮局 - 10 [1080p].mkv', waiting: true),
    _otherFile('anime/连载中/星屑邮局', '[晨星字幕组] 星屑邮局 - 06.5 总集篇 [1080p].mkv'),
  ],
  unmatchedTotal: 2,
  maybe: [
    _otherFile('anime/下载', '[Lumen-Raws] Hoshikuzu Post - 03 [1080p].mkv'),
    _otherFile('anime/下载', '[Lumen-Raws] Hoshikuzu Post - 04 [1080p].mkv'),
    _otherFile('anime/旧番/星降邮便', '[北极光汉化] Hoshikuzu Post - 01 [720p].mp4', otherTitle: '星降邮便'),
  ],
  maybeTotal: 3,
);

/// 截图 C-15～C-24：来源目录。四种看法、选中、多选、拖列宽、全部来源。
Future<void> _sourcesV3(
  WidgetTester t,
  Future<void> Function(WidgetTester t, String id, String page, String state, String note, {int width, bool light, required String test}) cv,
  Future<void> Function(WidgetTester t) settle,
  void Function(WidgetTester t, String? key) openFolder, {
  required String test,
  required String nasStar,
  required String nasSerial,
}) async {
  const page = '媒体库（来源目录）';
  addTearDown(() => MoFolderViewPref.instance.value = MoFolderView.detail);
  // 播放进度：星屑邮局第 1、2 集标了看过，第 3 集看到 40%；没认出来的 NCOP 看完了。
  MoPlayProgress.debugLoad = (videos) async {
    MoProgressRow r(String key, double at, {bool done = false}) =>
        MoProgressRow(key: key, positionMs: (1440000 * at).round(), durationMs: 1440000, completed: done, updatedAt: DateTime(2026, 11, 25));
    return MoPlayProgress.build({
      'ep:103': r('ep:103', 0.4),
      'ncop': r('ncop', 0.99, done: true),
    }, fileKeys: {
      for (final v in videos)
        if (v.name.contains('NCOP')) '${v.source.key}|${v.relPath}': 'ncop',
    }, watchedOf: {1: {101, 102}});
  };
  addTearDown(() => MoPlayProgress.debugLoad = null);
  Finder file(int i) => find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('mo-folder-file-')).at(i);
  Future<void> click(Finder f, {LogicalKeyboardKey? hold}) async {
    if (hold != null) await t.sendKeyDownEvent(hold);
    await t.tap(f);
    if (hold != null) await t.sendKeyUpEvent(hold);
    await settle(t);
  }

  Future<void> clear() async {
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
  }

  // 全部来源：选中一个来源，「更多」开着。
  openFolder(t, null);
  await settle(t);
  final nas = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value == 'mo-folder-source-webdav|nas');
  await click(nas);
  await t.tap(find.byKey(const ValueKey('mo-folder-source-more-webdav|nas')));
  await settle(t);
  await cv(t, 'C-24', page, '全部来源·选中一个来源', '1440 宽；单击选中（底色加深一档、边框加亮），工具条照旧是灰字；右上角「更多」开着：重新扫描、管理来源；双击进去才列扫描目录', test: test);
  await t.sendKeyEvent(LogicalKeyboardKey.escape);
  await settle(t);

  openFolder(t, nasStar);
  await settle(t);
  await click(file(2));
  await cv(t, 'C-15', page, '详细信息·选中一项', '1440 宽；单击选中：state.selected 的底，工具条左边换成「已选 1 项」、大小、指定番剧、重新识别、×；双击才打开（视频播放，字幕和别的文件打开位置）', test: test);
  await click(file(4), hold: LogicalKeyboardKey.shiftLeft);
  await click(file(11), hold: LogicalKeyboardKey.controlLeft);
  await cv(t, 'C-16', page, '详细信息·多选', '1440 宽；Shift 连选三行、Ctrl 再加一行：连着的几行连成一块，只有头尾圆角', test: test);
  await t.tap(find.byKey(const ValueKey('mo-folder-sel-assign')));
  await settle(t);
  await cv(t, 'C-25', page, '一起指定番剧', '1440 宽；选了四个视频点「指定番剧」：顶上写一共几项几个视频，没有集数对法；主按钮上面一行灰字，主按钮「指定 4 个文件」，对话框本身就是确认，做完出提示条带「撤销」', test: test);
  await t.sendKeyEvent(LogicalKeyboardKey.escape);
  await settle(t);
  await clear();
  // 拖列宽：按住「识别为」左边的分界往左拖 100，拖的时候那一条画到列表底。
  final handle = find.byKey(const ValueKey('mo-folder-col-handle-recognized'));
  final drag = await t.startGesture(t.getCenter(handle), kind: PointerDeviceKind.mouse);
  await drag.moveBy(const Offset(-100, 0));
  await t.pump();
  await cv(t, 'C-17', page, '详细信息·拖列宽', '1440 宽；拖着「名称」和「识别为」之间的分界：那一条加深、画到列表底，「识别为」跟着变宽（120 到 480）', test: test);
  await drag.up();
  await drag.removePointer();
  await settle(t);
  MoFolderColumns.instance.value = const MoFolderWidths();
  await settle(t);
  // 右键列标题
  final right = await t.createGesture(kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
  await right.addPointer(location: t.getCenter(find.text('类型')));
  await right.down(t.getCenter(find.text('类型')));
  await right.up();
  await right.removePointer();
  await settle(t);
  await cv(t, 'C-26', page, '详细信息·右键列标题', '1440 宽；多「类型」一列（MKV 视频、ASS 字幕、MKA 音频）；右键列标题出勾选菜单，名称勾灰着点不了，分隔线下面「恢复默认」；第 3 集名字下面是看到 40% 的条，第 1、2 集和 NCOP 名字后面是看完的对勾', test: test);
  await t.tap(find.byKey(const ValueKey('mo-folder-colmenu-modified')));
  await settle(t);
  await cv(t, 'C-27', page, '详细信息·打开修改日期', '1440 宽；勾上「修改日期」：大小后面多一列，今年的「9 月 20 日 23:30」，往年的「2025 年 3 月 2 日」不写时刻；所有文件夹用同一套，摩多记着', test: test);
  MoFolderColumns.instance.value = const MoFolderWidths();
  await settle(t);
  await t.tap(find.byKey(const ValueKey('mo-folder-view')));
  await settle(t);
  await cv(t, 'C-18', page, '看法菜单', '1440 宽；工具条右边的看法键：详细信息、小图标、中图标、大图标，当前的打勾；所有文件夹用同一个，摩多记着', test: test);
  await t.sendKeyEvent(LogicalKeyboardKey.escape);
  await settle(t);
  MoFolderViewPref.instance.value = MoFolderView.small;
  await settle(t);
  await click(file(4));
  await cv(t, 'C-19', page, '小图标·选中一项', '1440 宽；一项 32 高、图标加一行名字，最窄 280 一列；播放进度：第 3 集看到 40% 画条，第 1、2 集和 NCOP 看完了打勾', test: test);
  await clear();
  MoFolderViewPref.instance.value = MoFolderView.medium;
  await settle(t);
  final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  await mouse.moveTo(t.getCenter(file(1)));
  await settle(t);
  await cv(t, 'C-20', page, '中图标', '1440 宽；一格最窄 148：上面 16:9 的框（认出来的放番的海报、左下角「第 N 集」，以后换成视频缩略图），没认出来的、字幕、别的文件是类型图标；鼠标在第二格上：压暗、中间播放键；播放进度：第 3 集看到 40% 画条，第 1、2 集和 NCOP 看完了打勾', test: test);
  await mouse.moveTo(const Offset(5, 5));
  await mouse.removePointer();
  await settle(t);
  await click(file(2));
  await click(file(4), hold: LogicalKeyboardKey.shiftLeft);
  await click(file(11), hold: LogicalKeyboardKey.controlLeft);
  await cv(t, 'C-21', page, '中图标·多选', '1440 宽；选中是整格的底色', test: test);
  await clear();
  MoFolderViewPref.instance.value = MoFolderView.large;
  await settle(t);
  await click(file(1));
  await cv(t, 'C-22', page, '大图标·选中一项', '1440 宽；一格最窄 236，名字下面一行灰字「星屑邮局 第 3 集 · 1.5 GB」，没认出来的「未识别 · 212 MB」，字幕和别的文件只写大小；播放进度：第 3 集看到 40% 画条，第 1、2 集和 NCOP 看完了打勾', test: test);
  await clear();
  MoFolderViewPref.instance.value = MoFolderView.medium;
  openFolder(t, nasSerial);
  await settle(t);
  await click(find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('mo-folder-dir-')).first);
  await cv(t, 'C-23', page, '一层目录·中图标', '1440 宽；文件夹也画框，框里居中一个文件夹图标，名字贴框的左沿；选中一个文件夹时「已选 1 项」后面写它有几个文件', test: test);
  await clear();
  MoFolderViewPref.instance.value = MoFolderView.detail;
  await settle(t);
}

/// 截图集里代替视频画面的一张「画」：天空渐变、太阳、地平线、几道横线和一行白字（有细节，圆形小窗的模糊看得出来）。
class _ShotVideoFrame extends StatelessWidget {
  const _ShotVideoFrame();

  @override
  Widget build(BuildContext context) => const Stack(fit: StackFit.expand, children: [
        DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF2B4A6F), Color(0xFF8A5A83), Color(0xFFE59A6B)], begin: Alignment.topCenter, end: Alignment.bottomCenter))),
        Align(alignment: Alignment(0.35, -0.1), child: FractionallySizedBox(widthFactor: 0.28, heightFactor: 0.42, child: DecoratedBox(decoration: BoxDecoration(color: Color(0xFFFFE1A8), shape: BoxShape.circle)))),
        Align(alignment: Alignment.bottomCenter, child: FractionallySizedBox(heightFactor: 0.38, widthFactor: 1, child: ColoredBox(color: Color(0xFF1C2A44)))),
        Align(alignment: Alignment(0, 0.42), child: FractionallySizedBox(heightFactor: 0.03, widthFactor: 1, child: ColoredBox(color: Color(0xFFF4C27A)))),
        Align(alignment: Alignment(-0.6, 0.75), child: Text('第 8 集', style: TextStyle(color: Colors.white, fontSize: 64, fontWeight: FontWeight.w700))),
      ]);
}
