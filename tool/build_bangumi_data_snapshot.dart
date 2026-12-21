// 生成随应用打包的 bangumi-data 精简快照。
//
//   dart tool/build_bangumi_data_snapshot.dart <data.json 路径>
//
// 输入是 bangumi-data 的 `dist/data.json`（https://github.com/bangumi-data/bangumi-data ，CC BY 4.0）。
// 只留「Bangumi 条目 id → 蜜柑番剧 id」和开播日期，写到 `assets/moduo/bangumi_data_mikan.json`。
// 署名见 `MoBangumiData.attribution`。
import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln('用法：dart tool/build_bangumi_data_snapshot.dart <data.json>');
    exit(64);
  }
  final data = jsonDecode(File(args.first).readAsStringSync()) as Map<String, dynamic>;
  final items = data['items'] as List;
  final map = <String, List<Object>>{};
  for (final it in items.cast<Map<String, dynamic>>()) {
    String? bgm;
    String? mikan;
    for (final s in (it['sites'] as List? ?? const []).cast<Map<String, dynamic>>()) {
      if (s['site'] == 'bangumi') bgm = '${s['id']}';
      if (s['site'] == 'mikan') mikan = '${s['id']}';
    }
    final b = int.tryParse(bgm ?? '');
    final m = int.tryParse(mikan ?? '');
    if (b == null || m == null) continue;
    final begin = (it['begin'] as String? ?? '');
    map['$b'] = [m, begin.length >= 10 ? begin.substring(0, 10) : ''];
  }
  final out = File('assets/moduo/bangumi_data_mikan.json')..createSync(recursive: true);
  out.writeAsStringSync(jsonEncode({
    'source': 'bangumi-data',
    'license': 'CC BY 4.0',
    'url': 'https://github.com/bangumi-data/bangumi-data',
    'generated': DateTime.now().toUtc().toIso8601String().substring(0, 10),
    'items': items.length,
    'mikan': map,
  }));
  stdout.writeln('${map.length} 条 → ${out.path}（${out.lengthSync()} 字节）');
  // 一个蜜柑页对着几个条目的，列出来给人看一眼：同一季分成两个条目是对的，指到别的季就是表错了。
  final byPage = <Object, List<String>>{};
  for (final e in map.entries) {
    (byPage[e.value.first] ??= []).add('${e.key}（${e.value.last}）');
  }
  for (final e in byPage.entries) {
    if (e.value.length > 1) stdout.writeln('同一页：蜜柑 ${e.key} ← ${e.value.join('、')}');
  }
}
