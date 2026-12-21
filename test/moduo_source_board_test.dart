import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_parser.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/discover/mo_source_board.dart';
import 'package:nipaplay/moduo/discover/mo_source_card.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/series/mo_episode_state.dart';
import 'package:nipaplay/moduo/series/mo_episode_tile.dart';

/// 「片源」的方块：画到哪、每一块是什么、合集放在哪一排。
void main() {
  final now = DateTime(2026, 11, 18, 12);
  String hash(int g, int e) => '$g${e.toString().padLeft(4, '0')}'.padLeft(40, '0');

  MoMikanRow row(int g, String group, String ep, {String spec = '[1080p][简体内嵌]', String? h, int size = 552 << 20}) => MoMikanRow(
      title: '[$group] 星屑邮局 / Hoshikuzu Yuubinkyoku - $ep $spec', infoHash: h ?? hash(g, int.tryParse(ep) ?? 9000), magnet: 'magnet:?xt=urn:btih:x', size: size);
  MoVersionGroup group(int id, String name, List<MoMikanRow> rows, {bool more = false}) =>
      moBuildVersions(MoMikanBangumi(id: 1, title: 'x', groups: [MoMikanGroup(id: id, name: name, rows: rows, hasMore: more)])).firstWhere((g) => !g.misc);

  List<MoBgmEpisode> chapters(int n, {String Function(int i)? air, int sortFrom = 1}) => [
        for (var i = 1; i <= n; i++)
          MoBgmEpisode(id: 100 + i, type: 0, sort: (sortFrom + i - 1).toDouble(), ep: i.toDouble(), nameCn: i == 5 ? '第五封信' : '', airdate: air?.call(i) ?? ''),
      ];
  // 第 8 集 11 月 15 日放送，往后的还没有。
  String weekly(int i) {
    final d = DateTime(2026, 11, 15 + 7 * (i - 8));
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  MoSubjectFile file(int ep, {String group = '晨星字幕组'}) => MoSubjectFile(
        source: const MoSourceRef(MoSourceKind.local, r'D:\Anime'),
        relPath: 'x/$ep.mkv',
        dirPath: 'x',
        name: '[$group] 星屑邮局 - ${ep.toString().padLeft(2, '0')} [1080p].mkv',
        locator: '$ep.mkv',
        playablePath: '$ep.mkv',
        size: 1 << 30,
        episodeId: 100 + ep,
        episodeNumber: ep.toDouble(),
      );
  MoQbitTorrent task(String h, int ep, {String group = '晨星字幕组', String state = 'downloading', double progress = 0.456, int done = 0}) => MoQbitTorrent.fromJson(h, {
        'name': '[$group] 星屑邮局 - ${ep.toString().padLeft(2, '0')} [1080p]',
        'state': state,
        'progress': progress,
        'dlspeed': state == 'downloading' ? 1000 : 0,
        'completion_on': done,
        'tags': 'moduo,bgm:1,ep:$ep',
      });

  MoEpisodeBoard board(List<MoBgmEpisode>? eps, {List<MoSubjectFile> files = const [], List<MoQbitTorrent> tasks = const [], Set<int> watched = const {}}) =>
      moEpisodeBoard(chapters: eps, now: now, total: 13, files: files, tasks: tasks, watchedIds: watched);

  List<MoSourceRow> rowsOf(MoVersionGroup g, MoEpisodeBoard b, {List<MoVersionGroup>? all, List<MoQbitTorrent> tasks = const [], Set<String> added = const {}, int total = 13}) {
    final r = moSourceRange(all ?? [g], b);
    return moSourceRows(g, board: b, numbers: r.numbers, latest: r.latest, tasks: MoSourceTasks(tasks, subjectId: 1), added: added, total: total);
  }

  String line(MoSourceRow r) => [
        for (final t in r.all)
          '${t.label}${switch (t.state) { MoSourceState.none => '-', MoSourceState.open => 'o', MoSourceState.have => '+', MoSourceState.gone => 'g', MoSourceState.loading => '>', MoSourceState.error => '!' }}',
      ].join(' ');

  test('每一排从第 1 集画到最新放送的那一集；没发的补上，还没放送的不画；提前发了的组自己多画', () {
    final a = group(1, '晨星字幕组', [for (final e in ['01', '02', '04', '06']) row(1, '晨星字幕组', e)]);
    final b = group(2, '纸鸢字幕社', [for (final e in ['07', '08', '09']) row(2, '纸鸢字幕社', e)]);
    final x = board(chapters(13, air: weekly));
    expect(line(rowsOf(a, x, all: [a, b]).single), '1o 2o 3- 4o 5- 6o 7- 8-');
    expect(line(rowsOf(b, x, all: [a, b]).single), '1- 2- 3- 4- 5- 6- 7o 8o 9o');
  });

  test('「有文件」「下载中」按集算，不管是哪个组的；「出错」只标在出错的那一条上，别的组照旧能下', () {
    final a = group(1, '晨星字幕组', [for (var e = 1; e <= 8; e++) row(1, '晨星字幕组', '0$e')]);
    final b = group(2, '纸鸢字幕社', [for (var e = 1; e <= 7; e++) row(2, '纸鸢字幕社', '0$e')]);
    final tasks = [task(hash(1, 6), 6, state: 'error'), task(hash(1, 7), 7), task(hash(1, 8), 8, state: 'queuedDL', progress: 0)];
    final x = board(chapters(13, air: weekly), files: [for (var e = 1; e <= 4; e++) file(e)], tasks: tasks, watched: {101, 102});
    final ra = rowsOf(a, x, all: [a, b], tasks: tasks).single, rb = rowsOf(b, x, all: [a, b], tasks: tasks).single;
    expect(line(ra), '1+ 2+ 3+ 4+ 5o 6! 7> 8>');
    expect(line(rb), '1+ 2+ 3+ 4+ 5o 6o 7> 8-', reason: '没发的一律是虚线，哪怕这一集别的组在下');
    expect([for (final t in rb.countable) t.number], [5, 6]);
    expect((ra.tiles[0].fill, ra.tiles[2].fill, ra.tiles[6].fill, ra.tiles[6].live), (1, 0, 0.456, true));
    expect([for (final t in ra.tiles.take(8)) t.look], [
      MoEpLook.have, MoEpLook.have, MoEpLook.have, MoEpLook.have, MoEpLook.empty, MoEpLook.error, MoEpLook.loading, MoEpLook.loading,
    ]);

    // 灰字后面加的。
    expect(moSourceNote(ra.tiles[0]), '媒体库已有 · 晨星字幕组 1080p');
    expect(moSourceNote(ra.tiles[4]), isNull);
    expect(moSourceNote(ra.tiles[5]), '下载出错');
    expect(moSourceNote(ra.tiles[6]), '下载中 45%');
    expect(moSourceNote(ra.tiles[7]), '排队中');
    expect(moSourceNote(rb.tiles[6]), '下载里已有 · 晨星字幕组 1080p');
    // 停在上面那一句。
    expect(moSourceHint(ra.tiles[4], group: '晨星字幕组'), '第 5 集 第五封信 · 可下');
    expect(moSourceHint(rb.tiles[7], group: '纸鸢字幕社'), '纸鸢字幕社还没有第 8 集');
    expect(moSourceHint(rb.tiles[7], group: '纸鸢字幕社', partial: true), '纸鸢字幕社没找到第 8 集');
    expect(moSourceHint(ra.tiles[6], group: '晨星字幕组'), '第 7 集 下载中 45%');
  });

  test('看过、没有文件的是灰的，照样能下，行尾不数它；下完过、文件没了的是空框，数进去', () {
    final a = group(1, '晨星字幕组', [for (var e = 1; e <= 3; e++) row(1, '晨星字幕组', '0$e')]);
    final tasks = [task(hash(1, 2), 2, state: 'missingFiles', progress: 0, done: 1700000000)];
    final r = rowsOf(a, board(chapters(13, air: (i) => i <= 3 ? '2026-10-0$i' : '2027-01-01'), tasks: tasks, watched: {101}), tasks: tasks).single;
    expect(line(r), '1g 2o 3o');
    expect([for (final t in r.tiles) t.canDownload], [true, true, true]);
    expect([for (final t in r.countable) t.number], [2, 3]);
  });

  test('刚加的、下载器的列表里还没有：当成排队中，不再数进「下载 N 集」', () {
    final a = group(1, '晨星字幕组', [for (var e = 1; e <= 3; e++) row(1, '晨星字幕组', '0$e')]);
    final r = rowsOf(a, board(chapters(3, air: (_) => '2026-10-01')), added: {hash(1, 2)}).single;
    expect(line(r), '1o 2> 3o');
    expect(r.countable, hasLength(2));
  });

  test('合集并到规格一样的那一排最后；写不写范围看是不是全部；里面的集都有了才是绿的；规格对不上的自己一排', () {
    final a = group(1, '纸鸢字幕社', [
      for (var e = 1; e <= 8; e++) row(1, '纸鸢字幕社', '0$e'),
      for (var e = 1; e <= 8; e++) row(3, '纸鸢字幕社', '0$e', spec: '[720p][简体内嵌]'),
      row(1, '纸鸢字幕社', '01-06', spec: '[1080p][简体内嵌][合集]', h: 'b' * 40),
      row(1, '纸鸢字幕社', '01-13', spec: '[1080p][简体内嵌][合集]', h: 'c' * 40),
      row(1, '纸鸢字幕社', '01-13', spec: '[2160p][HEVC][合集]', h: 'd' * 40),
    ]);
    final x = board(chapters(13, air: weekly), files: [for (var e = 1; e <= 6; e++) file(e)], watched: {101, 102, 103});
    final rows = rowsOf(a, x);
    expect([for (final r in rows) (r.version.resolution, r.batchOnly, r.batches.length)], [('1080p', false, 2), ('720p', false, 0), ('2160p', true, 1)]);
    final six = rows[0].batches.firstWhere((t) => t.range!.to == 6), all = rows[0].batches.firstWhere((t) => t.range!.to == 13);
    expect((six.label, six.state, six.fill), ('合集 1–6', MoSourceState.have, 0.5));
    expect((all.label, all.state), ('合集', MoSourceState.open));
    expect(moSourceEpisode(all), '第 1–13 集');
    expect(moSourceHint(all, group: 'x'), '合集 第 1–13 集 可下');
    expect(rows[0].countable.every((t) => !t.batch), isTrue, reason: '合集不算在「下载 N 集」里');
    expect(rows[0].having(7)!.batch, isFalse);
    expect(rows[2].having(7)!.batch, isTrue);
    expect(rows[2].having(14), isNull);
  });

  test('第二季连着上一季数集号的，对到这一季的第几集；对不上的不丢，跟在后面', () {
    final a = group(1, '晨星字幕组', [for (final e in ['13', '14', '15']) row(1, '晨星字幕组', e), row(1, '晨星字幕组', '99')]);
    final r = rowsOf(a, board(chapters(12, air: (i) => i <= 3 ? '2026-10-0$i' : '2027-01-01', sortFrom: 13))).single;
    expect(line(r), '1o 2o 3o 99o');
    expect(r.tiles.first.release!.episode, 13);
    expect(r.tiles.last.number, isNull);
  });

  test('还没有章节：从第 1 集画到有人发过的最后一集', () {
    final a = group(1, '晨星字幕组', [row(1, '晨星字幕组', '03')]), b = group(2, '纸鸢字幕社', [row(2, '纸鸢字幕社', '04')]);
    final x = board(null);
    expect(line(rowsOf(a, x, all: [a, b]).single), '1- 2- 3o 4-');
  });

  test('不给 hash 的站：照标题认是不是这一条', () {
    final g = moBuildVersions(MoMikanBangumi(id: 1, title: 'x', groups: [
      MoMikanGroup(id: 1, name: '晨星字幕组', rows: [
        const MoMikanRow(title: '[晨星字幕组] 星屑邮局 - 01 [1080p]', infoHash: 'acgrip:https://x/1', magnet: null),
        const MoMikanRow(title: '[晨星字幕组] 星屑邮局 - 02 [1080p]', infoHash: 'acgrip:https://x/2', magnet: null),
      ]),
    ])).first;
    final t = task('e' * 40, 1, state: 'error');
    final r = rowsOf(g, board(chapters(2, air: (_) => '2026-10-01'), tasks: [t]), tasks: [t]).single;
    expect(line(r), '1! 2o');
  });

  test('1150 集：一页 20 集；窄了一页 10 集；52 集以内不分页、一排 13 块', () {
    final wide = MoSourceLayout.of(711, 1150), narrow = MoSourceLayout.of(600, 1150), normal = MoSourceLayout.of(711, 52);
    expect((wide.dense, wide.columns, wide.page), (true, 20, 20));
    expect((narrow.columns, narrow.page), (10, 10));
    expect((normal.dense, normal.columns, normal.size), (false, 13, MoEpTileSize.source));
    final pages = moSourcePages([for (var i = 1; i <= 1150; i++) i.toDouble()], 20);
    expect((pages.length, moSourcePageLabel(pages.last), moSourcePageLabel(pages[56]), moSourcePageLabel(pages.first)), (58, '1131–1150', '1111–1130', '1–10'),
        reason: '从最后往前分，最新的 20 集总在一页里');
  });

  test('只列了一部分的组：这一页里有更早的集没列出来才要去取', () {
    final a = group(1, '晨星字幕组', [for (final e in ['05', '06', '07', '08']) row(1, '晨星字幕组', e)], more: true);
    final x = board(chapters(13, air: weekly));
    expect(rowsOf(a, x).single.missingEarlier, isTrue);
    final r = moSourceRows(a, board: x, numbers: const [5, 6, 7, 8], latest: 8, tasks: MoSourceTasks(const []));
    expect(r.single.missingEarlier, isFalse);
  });
}
