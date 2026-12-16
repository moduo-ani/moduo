import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/player/mo_track_memory.dart';

/// mpv 接管时手动选的轨道等 mpv 确认了再记：只有「这一集刚手动选过」时 mpv 的变化才记。
void main() {
  setUp(MoTrackMemory.clear);
  final t0 = DateTime(2026, 11, 24, 12);

  test('没手动选过（恢复、自动选）：不记', () {
    expect(MoTrackMemory.takeIntent('sub', 'a.mkv', now: t0), isFalse);
  });

  test('刚手动选过：记；连着按几下，mpv 每变一次都记', () {
    MoTrackMemory.noteIntent('sub', 'a.mkv', now: t0);
    expect(MoTrackMemory.takeIntent('sub', 'a.mkv', now: t0.add(const Duration(milliseconds: 300))), isTrue);
    expect(MoTrackMemory.takeIntent('sub', 'a.mkv', now: t0.add(const Duration(milliseconds: 600))), isTrue);
  });

  test('音轨和字幕分开', () {
    MoTrackMemory.noteIntent('audio', 'a.mkv', now: t0);
    expect(MoTrackMemory.takeIntent('sub', 'a.mkv', now: t0), isFalse);
    expect(MoTrackMemory.takeIntent('audio', 'a.mkv', now: t0), isTrue);
  });

  test('mpv 迟迟没变：过了时间作废，之后的变化不记', () {
    MoTrackMemory.noteIntent('audio', 'a.mkv', now: t0);
    final late = t0.add(MoTrackMemory.intentWindow + const Duration(milliseconds: 1));
    expect(MoTrackMemory.takeIntent('audio', 'a.mkv', now: late), isFalse);
    expect(MoTrackMemory.takeIntent('audio', 'a.mkv', now: t0), isFalse);   // 已经丢了
  });

  test('换了集：上一集的记号不算', () {
    MoTrackMemory.noteIntent('sub', 'a - 01.mkv', now: t0);
    expect(MoTrackMemory.takeIntent('sub', 'a - 02.mkv', now: t0), isFalse);
  });

  test('摩多自己记了（挂外挂字幕）：记号作废', () {
    MoTrackMemory.noteIntent('sub', 'a.mkv', now: t0);
    MoTrackMemory.drop('sub');
    expect(MoTrackMemory.takeIntent('sub', 'a.mkv', now: t0), isFalse);
  });

  test('这一集手动选过：晚到的恢复不改（WebDAV 上恢复排在字幕自动加载后面）', () {
    expect(MoTrackMemory.pickedManually('sub', 'a - 01.mkv'), isFalse);
    MoTrackMemory.noteIntent('sub', 'a - 01.mkv', now: t0);
    expect(MoTrackMemory.pickedManually('sub', 'a - 01.mkv'), isTrue);
    expect(MoTrackMemory.pickedManually('audio', 'a - 01.mkv'), isFalse);
    expect(MoTrackMemory.pickedManually('sub', 'a - 02.mkv'), isFalse);   // 下一集照常恢复
    MoTrackMemory.noteManual('audio', 'a - 01.mkv');
    expect(MoTrackMemory.pickedManually('audio', 'a - 01.mkv'), isTrue);
  });

  test('不是 mpv 接管时默认不等确认', () {
    expect(MoTrackMemory.mpvConfirms, isFalse);
  });
}
