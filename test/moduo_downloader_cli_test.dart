import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/download/mo_downloader_cli.dart';
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';

class _FakeQbit extends MoManagedQbit {
  _FakeQbit({this.running = true, this.exitsOnShutdown = true, this.killWorks = true, this.start = MoQbitStartResult.ready});
  bool running;
  final bool exitsOnShutdown;
  final bool killWorks;
  final MoQbitStartResult start;
  final calls = <String>[];

  @override
  Future<bool> processRunning() async => running;

  @override
  Future<void> shutdownForExit() async {
    calls.add('shutdown');
    if (exitsOnShutdown) running = false;
  }

  @override
  Future<bool> killDedicated() async {
    calls.add('kill');
    if (killWorks) running = false;
    return killWorks;
  }

  @override
  Future<MoQbitStartResult> ensureRunning() async {
    calls.add('start');
    if (start == MoQbitStartResult.ready) running = true;
    return start;
  }
}

void main() {
  final lines = <String>[];
  setUp(lines.clear);
  Future<int> run(List<String> args, _FakeQbit q, {bool appRunning = false}) =>
      MoDownloaderCli.run(args, qbit: q, appRunning: () async => appRunning, log: lines.add);

  test('只认这两个开关', () {
    expect(MoDownloaderCli.handles(['--stop-downloader']), isTrue);
    expect(MoDownloaderCli.handles(['--start-downloader']), isTrue);
    expect(MoDownloaderCli.handles(['D:\\a.mkv']), isFalse);
  });

  test('停：正常退出，不结束进程', () async {
    final q = _FakeQbit();
    expect(await run(['--stop-downloader'], q), 0);
    expect(q.calls, ['shutdown']);
    expect(lines.single, contains('正常退出'));
  });

  test('停：等不到正常退出才结束这一个进程', () async {
    final q = _FakeQbit(exitsOnShutdown: false);
    expect(await run(['--stop-downloader'], q), 0);
    expect(q.calls, ['shutdown', 'kill']);
    final q2 = _FakeQbit(exitsOnShutdown: false, killWorks: false);
    expect(await run(['--stop-downloader'], q2), 1);
  });

  test('停：本来就没在运行', () async {
    final q = _FakeQbit(running: false);
    expect(await run(['--stop-downloader'], q), 0);
    expect(q.calls, isEmpty);
  });

  test('起：能连上才算做完', () async {
    expect(await run(['--start-downloader'], _FakeQbit(running: false)), 0);
    expect(await run(['--start-downloader'], _FakeQbit(running: false, start: MoQbitStartResult.timeout)), 1);
  });

  test('摩多正在运行时什么都不做；两个开关一起给是参数不对', () async {
    final q = _FakeQbit();
    expect(await run(['--stop-downloader'], q, appRunning: true), 3);
    expect(await run(['--start-downloader'], q, appRunning: true), 3);
    expect(q.calls, isEmpty);
    expect(await run(['--stop-downloader', '--start-downloader'], q), 64);
  });

  test('日志里不写凭据', () async {
    await run(['--stop-downloader'], _FakeQbit());
    await run(['--start-downloader'], _FakeQbit(running: false));
    for (final l in lines) {
      expect(l.toLowerCase(), isNot(contains('pass')));
      expect(l.toLowerCase(), isNot(contains('sid')));
    }
  });
}
