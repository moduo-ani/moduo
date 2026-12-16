import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_egress.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/people/mo_people_models.dart';
import 'package:nipaplay/moduo/people/mo_people_widgets.dart';
import 'package:nipaplay/moduo/theme/mo_colors.dart';
import 'package:nipaplay/utils/app_theme.dart';

/// 番剧页的资料、角色和声优，人物页、角色页，找番按制作公司和原作：请求怎么拼、资料怎么读、几种写法。
void main() {
  final moduo = MoBgmEndpoint.moduo(apiBases: [Uri.parse('https://moduo.example.com')]);

  group('请求', () {
    test('官方来源：角色、制作人员、人物三段、角色三段都去 api.bgm.tv/v0', () {
      String url(MoBgmCall c) => MoBangumiEgress.build(c, userAgent: 'ua').url.toString();
      expect(url(const MoBgmCharactersCall(7)), 'https://api.bgm.tv/v0/subjects/7/characters');
      expect(url(const MoBgmSubjectPersonsCall(7)), 'https://api.bgm.tv/v0/subjects/7/persons');
      expect(url(const MoBgmPersonCall(5)), 'https://api.bgm.tv/v0/persons/5');
      expect(url(const MoBgmPersonCall(5, part: MoBgmPeoplePart.subjects)), 'https://api.bgm.tv/v0/persons/5/subjects');
      expect(url(const MoBgmPersonCall(5, part: MoBgmPeoplePart.characters)), 'https://api.bgm.tv/v0/persons/5/characters');
      expect(url(const MoBgmCharacterCall(3)), 'https://api.bgm.tv/v0/characters/3');
      expect(url(const MoBgmCharacterCall(3, part: MoBgmPeoplePart.subjects)), 'https://api.bgm.tv/v0/characters/3/subjects');
      expect(url(const MoBgmCharacterCall(3, part: MoBgmPeoplePart.persons)), 'https://api.bgm.tv/v0/characters/3/persons');
      for (final bad in const <MoBgmCall>[
        MoBgmStudiosCall(),
        MoBgmCharactersCall(0),
        MoBgmPersonCall(5, part: MoBgmPeoplePart.persons),
        MoBgmBrowseCall(season: '2026-10'),
        MoBgmBrowseCall(studio: '7357'),
        MoBgmBrowseCall(sourceType: 'manga'),
        MoBgmBrowseCall(tags: ['日常']),
      ]) {
        expect(() => MoBangumiEgress.build(bad, userAgent: 'ua'), throwsA(isA<MoBangumiEgressRejected>()), reason: '$bad');
      }
    });

    test('摩多服务：角色、人物、角色页各一个请求，常见制作公司；分类浏览带季度、公司、原作、标签', () {
      Uri url(MoBgmCall c) => MoBangumiEgress.build(c, userAgent: 'ua', endpoint: moduo).url;
      expect(url(const MoBgmCharactersCall(7)).path, '/v1/subjects/7/characters');
      expect(url(const MoBgmPersonCall(5)).toString(), 'https://moduo.example.com/v1/persons/5?nsfw=0');
      expect(url(const MoBgmCharacterCall(3)).toString(), 'https://moduo.example.com/v1/characters/3?nsfw=0');
      expect(url(const MoBgmStudiosCall()).path, '/v1/studios');
      final b = url(const MoBgmBrowseCall(season: '2026-10', studio: '7357', sourceType: 'light_novel', tags: ['日常', '治愈'], cat: 1));
      expect(b.path, '/v1/browse');
      expect(b.queryParametersAll['season'], ['2026-10']);
      expect(b.queryParametersAll['studio'], ['7357']);
      expect(b.queryParametersAll['source_type'], ['light_novel']);
      expect(b.queryParametersAll['tag'], ['日常', '治愈']);
      expect(b.queryParametersAll['platform'], ['TV']);
      expect(b.queryParameters.containsKey('from'), isFalse, reason: '按季度时不带日期范围');
      for (final bad in const <MoBgmCall>[
        MoBgmSubjectPersonsCall(7),
        MoBgmPersonCall(5, part: MoBgmPeoplePart.subjects),
        MoBgmBrowseCall(season: '2026-11'),
        MoBgmBrowseCall(season: '2026-10', year: 2026),
        MoBgmBrowseCall(sourceType: 'anime'),
        MoBgmBrowseCall(studio: r'D:\anime'),
        MoBgmBrowseCall(tags: ['a', 'b', 'c', 'd']),
      ]) {
        expect(() => MoBangumiEgress.build(bad, userAgent: 'ua', endpoint: moduo), throwsA(isA<MoBangumiEgressRejected>()), reason: '$bad');
      }
    });
  });

  group('写法', () {
    test('名字最多两个，多的「等 N 人」「等 N 家」（N 是一共几个）', () {
      void check(List<String> names, List<String> shown, String? more) {
        final l = moNamesLine(names, '人');
        expect(l.shown, shown);
        expect(l.more, more);
      }

      check(['甲'], ['甲'], null);
      check(['甲', '乙'], ['甲', '乙'], null);
      check(['甲', '乙', '丙', '丁', '戊'], ['甲', '乙'], '等 5 人');
      expect(moNamesLine(['A', 'B', 'C'], '家').more, '等 3 家');
    });

    test('人数：不到一万写「1,204」，上万写「1.2 万」', () {
      expect(moCountLabel(0), '0');
      expect(moCountLabel(58), '58');
      expect(moCountLabel(1204), '1,204');
      expect(moCountLabel(9999), '9,999');
      expect(moCountLabel(10000), '1 万');
      expect(moCountLabel(12345), '1.2 万');
      expect(moCountLabel(1234567), '123 万');
      expect(moThousands(1286), '1,286');
    });

    test('季度、年份；返回键上的名字太长时省略', () {
      expect(MoPeopleText.season('2026-10'), '2026 年 10 月');
      expect(MoPeopleText.season('2027-01'), '2027 年 1 月');
      expect(MoPeopleText.year(2009), '2009 年');
      expect(moBackLabelOf('星屑邮局'), '星屑邮局');
      expect(moBackLabelOf('一二三四五六七八九十一二三四五六七'), '一二三四五六七八九十一二三四五…');
    });

    test('生日只知道一部分就写一部分', () {
      expect(const MoBirthday(year: 1996, month: 4, day: 2).label, '1996 年 4 月 2 日');
      expect(const MoBirthday(month: 3, day: 14).label, '3 月 14 日');
      expect(const MoBirthday(year: 1996).label, '1996 年');
      expect(const MoBirthday().label, isNull);
    });
  });

  group('声优只列原版', () {
    test('摩多服务带配音版本：只要 0（原版 CV）', () {
      final list = [
        const MoActor(id: 1, name: '白石遥', type: 0),
        const MoActor(id: 2, name: 'Some Dub', type: 5),
        const MoActor(id: 3, name: '中配', type: 3),
      ];
      expect([for (final a in moOriginalActors(list)) a.id], [1]);
    });

    test('官方来源分不出配音版本：只有一个时写，几个时不写', () {
      expect(moOriginalActors(const [MoActor(id: 1, name: '白石遥')]).length, 1);
      expect(moOriginalActors(const [MoActor(id: 1, name: '白石遥'), MoActor(id: 2, name: 'Dub')]), isEmpty);
    });

    test('角色列表：主角、配角在前，同组照接口的先后；官方的 actors、摩多服务的 actors 都能读', () {
      final list = MoCharacterEntry.listFromJson([
        {'id': 30, 'name': 'C', 'relation': '客串', 'actors': []},
        {'id': 20, 'name': 'B', 'name_cn': '乙', 'relation_type': 2, 'actors': [{'id': 2, 'name': '高木', 'type': 0}]},
        {'id': 10, 'name': 'A', 'name_cn': '甲', 'relation': '主角', 'actors': [{'id': 1, 'name': '白石'}]},
        {'id': 40, 'name': 'Org', 'type': 4, 'relation': '配角', 'actors': []},
      ]);
      expect([for (final c in list) c.id], [10, 20, 40, 30]);
      expect(list.first.displayName, '甲');
      expect(list.first.originalActors.single.name, '白石');
      expect(list[2].roleName, '组织机构');
      expect(list.last.relationName, '客串');
    });
  });

  group('人物、角色（官方三个接口）', () {
    test('人物：只留动画；同一部番几个职位并成一行；职业、性别、血型、生日', () {
      final p = MoPersonDetail.fromOfficial({
        'id': 5,
        'name': '白石 遥',
        'type': 1,
        'career': ['seiyu', 'artist'],
        'gender': 'female',
        'blood_type': 1,
        'birth_year': 1996,
        'birth_mon': 4,
        'birth_day': 2,
        'summary': '简介',
        'infobox': [
          {'key': '简体中文名', 'value': '白石遥'},
          {'key': '身高', 'value': '160cm'},
        ],
      }, [
        {'id': 1, 'type': 2, 'staff': '片尾曲演出', 'name': 'A', 'name_cn': '星屑邮局', 'image': ''},
        {'id': 1, 'type': 2, 'staff': '主题歌演出', 'name': 'A', 'name_cn': '星屑邮局', 'image': ''},
        {'id': 2, 'type': 4, 'staff': '配音', 'name': 'Game', 'name_cn': '', 'image': ''},
      ], [
        {'id': 9, 'name': '莉拉', 'type': 1, 'staff': '主角', 'subject_id': 1, 'subject_type': 2, 'subject_name': 'A', 'subject_name_cn': '星屑邮局'},
        {'id': 8, 'name': 'X', 'type': 1, 'staff': '主角', 'subject_id': 2, 'subject_type': 4, 'subject_name': 'Game', 'subject_name_cn': ''},
      ]);
      expect(p.displayName, '白石遥');
      expect(p.careerNames.first, '声优');
      expect(p.seiyu, isTrue);
      expect(p.gender, '女');
      expect(p.bloodType, 'A');
      expect(p.height, '160cm');
      expect(p.birthday.label, '1996 年 4 月 2 日');
      expect(p.works.length, 1);
      expect(p.works.single.positions, ['片尾曲演出', '主题歌演出']);
      expect(p.worksTotal, 1);
      expect(p.roles.single.characterId, 9);
      expect(p.roles.single.relationName, '主角');
      expect(p.sourceUrl, 'https://bgm.tv/person/5');
    });

    test('本机的资料补上作品类型、日期、话数', () {
      const r = MoSubjectRef(id: 1, name: 'A');
      final f = r.withLocal(platform: 'TV', date: '2026-10-04', eps: 12);
      expect((f.platform, f.year, f.eps), ('TV', 2026, 12));
    });
  });

  group('界面', () {
    Future<void> pump(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(1440, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: AppTheme.darkTheme(), home: Scaffold(body: SingleChildScrollView(child: child))));
      await tester.pumpAndSettle();
    }

    testWidgets('「角色」卡片：主角全列，配角先 6 个再「显示全部 N 个」，其他默认收起；点声优名字不算点整行', (tester) async {
      final chars = [
        for (var i = 0; i < 3; i++) MoCharacterEntry(id: 100 + i, name: '主$i', relationType: 1, actors: [MoActor(id: 900 + i, name: '声$i', type: 0)]),
        for (var i = 0; i < 9; i++) MoCharacterEntry(id: 200 + i, name: '配$i', relationType: 2),
        const MoCharacterEntry(id: 300, name: '客串甲', relationType: 3, actors: [MoActor(id: 990, name: '声客', type: 0)]),
        const MoCharacterEntry(id: 301, name: '组织', relationType: 4, role: 4),
      ];
      final opened = <int>[], actors = <int>[];
      await pump(
          tester,
          MoCharacterCard(
            characters: chars,
            onOpenCharacter: (c) => opened.add(c.id),
            onOpenActor: (a) => actors.add(a.id),
          ));
      expect(find.text('主角'), findsOneWidget);
      expect(find.text('配角'), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        expect(find.byKey(ValueKey('mo-char-row-${100 + i}')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('mo-char-row-205')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-char-row-206')), findsNothing, reason: '配角先列 6 个');
      expect(find.text('显示全部 9 个'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-char-row-300')), findsNothing, reason: '其他默认收起');
      expect(find.text('其他'), findsOneWidget);
      await tester.tap(find.text('显示全部 9 个'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-char-row-208')), findsOneWidget);
      expect(find.text('收起'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-chars-others-toggle')));
      await tester.pumpAndSettle();
      expect(find.text('客串 · '), findsOneWidget, reason: '其他组的第二行前面写身份');
      expect(find.text('闲角 · 组织机构'), findsOneWidget, reason: '没有声优时写类型名');
      await tester.tap(find.byKey(const ValueKey('mo-cv-900')));
      expect(actors, [900]);
      expect(opened, isEmpty);
      await tester.tap(find.byKey(const ValueKey('mo-char-row-101')));
      expect(opened, [101]);
    });

    testWidgets('评分浮层：评分、人数、排名，十根柱子（最多的那根亮一点），五种收藏人数按状态下拉的先后', (tester) async {
      await pump(
          tester,
          const MoRatingPanel(
            score: 7.8,
            total: 1286,
            rank: 312,
            counts: [0, 0, 5, 10, 40, 120, 300, 500, 250, 61],
            collection: MoCollectionCounts(wish: 1204, doing: 34520, collect: 2108, onHold: 136, dropped: 58),
          ));
      expect(find.text('7.8'), findsOneWidget);
      expect(find.text('1,286 人评分'), findsOneWidget);
      expect(find.text('Bangumi 排名 #312'), findsOneWidget);
      expect(tester.getSize(find.byKey(const ValueKey('mo-rating-panel'))).width, 292);
      expect(tester.getSize(find.byKey(const ValueKey('mo-rating-bar-8'))).height, 64);
      const c = MoColors.dark;
      Color colorOf(int s) => (tester.widget<Container>(find.byKey(ValueKey('mo-rating-bar-$s'))).decoration as BoxDecoration).color!;
      expect(colorOf(8), c.textTertiary);
      expect(colorOf(7), c.borderStrong);
      final labels = [for (var i = 0; i < 5; i++) tester.getTopLeft(find.byKey(ValueKey('mo-rating-collection-$i'))).dx];
      expect(labels, orderedEquals([...labels]..sort()));
      expect(find.text('想看'), findsOneWidget);
      expect(find.text('3.5 万'), findsOneWidget, reason: '在看 34520');
      expect(find.text('1,204'), findsOneWidget);
    });

    testWidgets('评分浮层：没有排名不写第二行', (tester) async {
      await pump(tester, const MoRatingPanel(score: 6.1, total: 12));
      expect(find.textContaining('排名'), findsNothing);
      expect(find.byKey(const ValueKey('mo-rating-bar-1')), findsNothing);
    });

    testWidgets('页脚署名：「Bangumi 番组计划」是链接，摩多服务多一句「经摩多服务整理」', (tester) async {
      await pump(tester, const MoCreditFooter(url: 'https://bgm.tv/subject/1', moduo: true));
      expect(find.text('资料来自 '), findsOneWidget);
      expect(find.text('Bangumi 番组计划'), findsOneWidget);
      expect(find.text('，经摩多服务整理'), findsOneWidget);
      expect(find.text('CC BY-SA 3.0'), findsOneWidget);
      expect(find.text('原条目'), findsNothing);
    });

    testWidgets('资料里能点的字：平时和旁边同色，悬停变亮、加下划线', (tester) async {
      var taps = 0;
      const c = MoColors.dark;
      FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
      await pump(tester, MoInlineLink('白砂动画', key: const ValueKey('link'), style: TextStyle(color: c.textSecondary), onTap: () => taps++));
      Text text() => tester.widget<Text>(find.text('白砂动画'));
      expect(text().style!.color, c.textSecondary);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.text('白砂动画')));
      await tester.pumpAndSettle();
      expect(text().style!.color, c.textPrimary);
      await tester.tap(find.byKey(const ValueKey('link')));
      expect(taps, 1);
    });
  });
}
