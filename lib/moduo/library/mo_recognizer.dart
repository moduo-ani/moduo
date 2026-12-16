import 'package:moduo_match/matcher.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';

export 'package:moduo_match/matcher.dart';

/// 番剧识别：输入一个作品组（一个文件夹里的视频和解析出的
/// 字段），输出它是哪个条目、每个文件对哪一集。
///
/// 打分、判定、续集和对集的规则在共用包 `moduo_match`（服务端的 `/v1/match` 用的是同一份）。
/// 这里只把取数据时的错误（联网识别关着、连不上、服务端报错）换成「这次没识别成」。

/// 作品组的文件夹：去掉末尾的特典、字体、字幕、只写季数的子文件夹。
String moRecognitionGroupDir(String dirPath) {
  final parts = dirPath.split('/').where((s) => s.isNotEmpty).toList();
  while (parts.length > 1 && (moIsContainerFolder(parts.last) || moIsSeasonOnlyFolder(parts.last))) {
    parts.removeLast();
  }
  return parts.join('/');
}

/// 拆开的作品组的键：文件夹（[moRecognitionGroupDir]）+ 这个记号 + 那一部的作品名。相对路径里不会有连续两个「/」。
const String moGroupSplitMark = '//';

/// 作品组的键 → 它所在的文件夹（没拆的组键就是文件夹）。
String moGroupDirOf(String key) {
  final i = key.indexOf(moGroupSplitMark);
  return i < 0 ? key : key.substring(0, i);
}

/// 拆开的作品组的作品名（显示用）；没拆的组 null。
String? moGroupTitleOf(String key) {
  final i = key.indexOf(moGroupSplitMark);
  return i < 0 ? null : key.substring(i + moGroupSplitMark.length);
}

/// 一个文件夹里混着几部番时拆开（识别-混放文件夹分组）：按解析出的作品名把正片分成几堆，两个文件的名字（作品名和
/// 文件名里的别名，比如中文名和英文名）有一个相同、或者一个包含另一个（至少 4 个字）就算同一部。只有一堆时原样一组
/// （键就是 [groupDir]，和以前完全一样）；分出两堆以上时每堆一组，键是 `文件夹//作品名`。SP、OVA、特典、解析不出作品名
/// 的文件跟着最大的那一堆。季不拆：一部番的几季放在一个文件夹时照旧一组（对集时沿续集走）。
Map<String, List<MoRecFile>> moSplitMixedGroup(String groupDir, List<MoRecFile> files) {
  final strip = RegExp(r'[\s\p{P}\p{S}]', unicode: true);
  String norm(String s) => s.toLowerCase().replaceAll(strip, '');
  Set<String> names(MoRecFile f) => {
        for (final t in [if (f.title != null) f.title!, ...f.searchTitles])
          if (norm(t).isNotEmpty) norm(t),
      };
  bool feature(MoRecFile f) => f.isMain || f.kind == 'movie' || f.kind == null;
  final titled = [for (final f in files) if (feature(f) && names(f).isNotEmpty) f];
  if (titled.length < 2) return {groupDir: files};
  final nameSets = [for (final f in titled) names(f)];
  bool same(Set<String> a, Set<String> b) {
    for (final x in a) {
      for (final y in b) {
        if (x == y) return true;
        if (x.length >= 4 && y.length >= 4 && (x.contains(y) || y.contains(x))) return true;
      }
    }
    return false;
  }

  // 并查集。
  final parent = List<int>.generate(titled.length, (i) => i);
  int find(int i) => parent[i] == i ? i : (parent[i] = find(parent[i]));
  for (var i = 0; i < titled.length; i++) {
    for (var j = i + 1; j < titled.length; j++) {
      if (find(i) != find(j) && same(nameSets[i], nameSets[j])) parent[find(j)] = find(i);
    }
  }
  final clusters = <int, List<MoRecFile>>{};
  for (var i = 0; i < titled.length; i++) {
    clusters.putIfAbsent(find(i), () => []).add(titled[i]);
  }
  if (clusters.length < 2) return {groupDir: files};
  // 每堆的名字：出现最多的作品名（一样多时按字典序，结果稳定）。
  String nameOf(List<MoRecFile> list) {
    final count = <String, int>{};
    for (final f in list) {
      final t = (f.title ?? '').trim();
      if (t.isNotEmpty) count[t] = (count[t] ?? 0) + 1;
    }
    final best = count.entries.toList()..sort((a, b) => b.value != a.value ? b.value - a.value : a.key.compareTo(b.key));
    return best.isEmpty ? '' : best.first.key.replaceAll('/', ' ');
  }

  final piles = clusters.values.toList()
    ..sort((a, b) => b.length != a.length ? b.length - a.length : nameOf(a).compareTo(nameOf(b)));
  final inPiles = {for (final f in titled) f.relPath};
  final out = <String, List<MoRecFile>>{};
  for (final (i, pile) in piles.indexed) {
    final rest = i == 0 ? [for (final f in files) if (!inPiles.contains(f.relPath)) f] : const <MoRecFile>[];
    var key = '$groupDir$moGroupSplitMark${nameOf(pile)}';
    while (out.containsKey(key)) {
      key = '$key ';
    }
    out[key] = [...pile, ...rest];
  }
  return out;
}

/// 取数据时出的错换成识别结果；不是这几类错误时 null（照样往外抛）。
MoRecResult? moRecErrorOf(Object e) => switch (e) {
      MoBangumiDisabled() => const MoRecResult(state: MoRecState.error, error: '识别未开启'),
      MoBangumiUnavailable() => MoRecResult(
          state: MoRecState.error,
          error: e.moduo ? '连不上摩多服务（${e.reason}）' : '暂时连不上 Bangumi（${e.reason}）',
          connectivity: e.connectivity),
      MoBangumiHttpError() => MoRecResult(state: MoRecState.error, error: 'Bangumi 返回 ${e.status}'),
      _ => null,
    };

/// 识别器：共用的 [MoMatcher]，数据从 [repository]（Bangumi 或摩多服务加缓存）取。
class MoRecognizer extends MoMatcher {
  MoRecognizer(this.repository) : super(repository);

  final MoBangumiRepository repository;

  @override
  Future<MoRecResult> recognize(MoRecGroup group) async {
    try {
      return await super.recognize(group);
    } catch (e) {
      final r = moRecErrorOf(e);
      if (r == null) rethrow;
      return r;
    }
  }
}
