import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/models/watch_history_model.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/moduo/series/mo_series_history.dart';
import 'package:nipaplay/moduo/shell/mo_mini_player.dart';

MoSubjectFile _file(String path) => MoSubjectFile(
      source: const MoSourceRef(MoSourceKind.webdav, 'conn'),
      relPath: path,
      dirPath: '',
      name: path.split('/').last,
      locator: path,
      playablePath: 'webdav://conn$path',
    );

WatchHistoryItem _h(String path, int pos) => WatchHistoryItem(
      filePath: path,
      animeName: 'x',
      watchProgress: 0.01,
      lastPosition: pos,
      duration: 1440000,
      lastWatchTime: DateTime(2026, 11, 23),
    );

void main() {
  test('集一律写「第 N 集」：「第5话」「第 12 話」「第3回」都改过来，别的字不动', () {
    expect(moEpisodeWordFix('第5话 继续'), '第 5 集 继续');
    expect(moEpisodeWordFix('第 12 話'), '第 12 集');
    expect(moEpisodeWordFix('第3回'), '第 3 集');
    expect(moEpisodeWordFix('对话'), '对话');
    final d = MoMediaDisplayName.of(videoPath: r'D:/a/b.mkv', animeId: 1, animeTitle: 'Kaguya', episodeTitle: '第1话');
    expect(d.episode, '第 1 集');
  });

  test('番剧页的观看记录按播放路径对上本机文件（WebDAV 路径带百分号编码也算；别的番的不算）', () {
    final files = [_file('/药屋/50.mkv'), _file('/药屋/49.mkv')];
    final map = moSeriesHistoryOf(files, [
      _h('webdav://conn/药屋/50.mkv', 8000),
      _h('webdav://conn/%E8%8D%AF%E5%B1%8B/49.mkv', 1000),
      _h('webdav://conn/别的番/01.mkv', 5000),
    ]);
    expect(map.length, 2);
    expect(map.values.map((e) => e.lastPosition).toSet(), {8000, 1000});
  });

  test('小球在下面两个角时页面底下让出球的高度，在上面两个角时不让', () {
    expect(moMiniBallBottomInset(MoMiniPos.initial), MoMiniPlayer.margin + MoMiniPlayer.diameter + 12);
    expect(moMiniBallBottomInset(const MoMiniPos(MoMiniCorner.bottomLeft, 40, 100)), 100 + MoMiniPlayer.diameter + 12);
    expect(moMiniBallBottomInset(const MoMiniPos(MoMiniCorner.topRight, 24, 24)), 0);
  });
}
