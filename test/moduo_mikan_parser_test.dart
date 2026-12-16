import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_parser.dart';

/// 蜜柑页面解析。样本是 2026-11-14 取的公开页面（test/fixtures/mikan/README.md）。
String _f(String name) => File('test/fixtures/mikan/$name').readAsStringSync();

void main() {
  group('番剧页', () {
    test('9 个字幕组：组名、组 id、Bangumi 条目、每行的标题、hash、大小、时间（北京时间换成 UTC）', () {
      final p = MoMikanParser.bangumiPage(4061, _f('bangumi-multi-4061.html'));
      expect(p.title, '某暗部的少女共栖');
      expect(p.bgmId, 537738);
      expect(p.groups, hasLength(9));
      final miao = p.groups.firstWhere((g) => g.id == 382);
      expect(miao.name, '喵萌奶茶屋');
      expect(miao.hasMore, isTrue);
      expect(miao.rows, hasLength(15));
      final r = miao.rows.first;
      expect(r.infoHash, matches(RegExp(r'^[0-9a-f]{40}$')));
      expect(r.torrentPath, startsWith('/Download/'));
      expect(r.magnet, startsWith('magnet:?xt=urn:btih:'));
      expect(r.size, greaterThan(0));
      expect(r.published, isNotNull);
      expect(r.published!.isUtc, isTrue);
      expect(p.groups.where((g) => g.hasMore), isNotEmpty);
    });

    test('老番 18 个组；3 个组、1 个组的页面', () {
      expect(MoMikanParser.bangumiPage(641, _f('bangumi-old-641.html')).groups, hasLength(18));
      final three = MoMikanParser.bangumiPage(4121, _f('bangumi-single-4121.html'));
      expect((three.bgmId, three.groups.length), (616694, 3));
      expect(three.groups.first.rows.first.title, contains('怪兽8号'));
      final one = MoMikanParser.bangumiPage(4128, _f('bangumi-empty-4128.html'));
      expect((one.bgmId, one.groups.length), (502499, 1));
    });

    test('没有字幕组的页面（从真样本里删掉组改出来的）：空列表，不算格式变了', () {
      var s = _f('bangumi-empty-4128.html');
      s = s.replaceAll(RegExp(r'<li class="leftbar-item">[\s\S]*?</li>'), '');
      s = s.replaceAll(RegExp(r'<div class="subgroup-text"[\s\S]*?</table>\s*</div>'), '');
      final p = MoMikanParser.bangumiPage(4128, s);
      expect(p.groups, isEmpty);
      expect(p.bgmId, 502499);
    });

    test('蜜柑自己的 404 页、跳回首页：番剧不存在', () {
      expect(() => MoMikanParser.bangumiPage(3141, _f('bangumi-long-3141.html')), throwsA(isA<MoMikanNotFound>()));
      expect(() => MoMikanParser.bangumiPage(999999, _f('home.html')), throwsA(isA<MoMikanNotFound>()));
    });

    test('页面改版（类名换了、表格结构换了）：报格式变了，不给空结果', () {
      final s = _f('bangumi-multi-4061.html');
      expect(() => MoMikanParser.bangumiPage(4061, s.replaceAll('bangumi-info', 'b-info')), throwsA(isA<MoMikanFormatChanged>()));
      expect(() => MoMikanParser.bangumiPage(4061, s.replaceAll('leftbar-nav', 'side-nav')), throwsA(isA<MoMikanFormatChanged>()));
      expect(() => MoMikanParser.bangumiPage(4061, s.replaceAll('subgroup-text', 'group-block')), throwsA(isA<MoMikanFormatChanged>()));
      expect(() => MoMikanParser.bangumiPage(4061, s.replaceAll('magnet-link-wrap', 'title-link')), throwsA(isA<MoMikanFormatChanged>()));
      expect(() => MoMikanParser.bangumiPage(4061, '<html><body>Just a moment...</body></html>'), throwsA(isA<MoMikanFormatChanged>()));
    });
  });

  test('「显示更多」的片段：一张表，行数多于 15', () {
    final rows = MoMikanParser.expandTable(_f('expand-4061-382.html'));
    expect(rows.length, greaterThan(15));
    expect(rows.every((r) => r.infoHash.length == 40), isTrue);
  });

  test('搜索页：有命中时列出番剧卡片；没有命中是空列表；不是搜索页时报格式变了', () {
    final hits = MoMikanParser.search(_f('search-hits.html'));
    expect(hits.map((h) => h.id), containsAll([3141, 3821]));
    expect(hits.firstWhere((h) => h.id == 3141).title, '葬送的芙莉莲');
    expect(MoMikanParser.search(_f('search-none.html')), isEmpty);
    expect(() => MoMikanParser.search('<html><body>oops</body></html>'), throwsA(isA<MoMikanFormatChanged>()));
  });
}
