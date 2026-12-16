// 同一个文件夹里的视频按解析出的集数排，以及「下一集」跳过同一集的其他版本。
//
// 规则：
// - 正片按（季，集数，范围尾）排；OVA / OAD / SP / 剧场版排在正片后面；
//   NCOP / NCED / PV / CM / Menu 这些再往后；解析不出集数的放最后，彼此之间保持
//   传进来的顺序（调用方先按文件名自然排序）。
// - 同一集（类型、季、集数都一样）有几个版本时，排在一起，彼此之间保持原来顺序。
// - 「下一集」跳过当前这一集的其他版本，直接到下一个集数；那一集也有几个版本时，
//   优先选和当前同一个字幕组的。
// - 只在同一个文件夹里用，假定一个文件夹里是同一部番。

import 'package:nipaplay/moduo/media/mo_release_name.dart';

/// 排序和判断「同一集」用的键。
class MoEpisodeKey {
  MoEpisodeKey._(this.release, this.tier);

  factory MoEpisodeKey.of(String fileNameOrPath) {
    final release = MoReleaseName.parse(fileNameOrPath);
    return MoEpisodeKey._(release, _tierOf(release));
  }

  final MoReleaseName release;

  /// 0 正片，1 OVA / SP / 剧场版，2 NCOP / PV 这类，3 解析不出。
  final int tier;

  bool get parsed => tier < 3;

  static int _tierOf(MoReleaseName r) {
    final kind = r.kind;
    if (kind == null) return 3;
    switch (kind) {
      case MoReleaseKind.episode:
        return r.episode == null ? 3 : 0;
      case MoReleaseKind.ova:
      case MoReleaseKind.oad:
      case MoReleaseKind.sp:
      case MoReleaseKind.movie:
        return 1;
      case MoReleaseKind.ncop:
      case MoReleaseKind.nced:
      case MoReleaseKind.op:
      case MoReleaseKind.ed:
      case MoReleaseKind.pv:
      case MoReleaseKind.cm:
      case MoReleaseKind.menu:
      case MoReleaseKind.preview:
      case MoReleaseKind.extra:
        return 2;
    }
  }

  /// 同一集（不同版本）。解析不出的永远不算同一集。
  bool sameEpisode(MoEpisodeKey other) {
    if (!parsed || !other.parsed) return false;
    return release.kind == other.release.kind &&
        release.season == other.release.season &&
        release.episode == other.release.episode &&
        release.episodeEnd == other.release.episodeEnd;
  }

  /// 按集数比较；解析不出的两条之间返回 0（保持原来顺序）。
  int compareTo(MoEpisodeKey other) {
    if (tier != other.tier) return tier.compareTo(other.tier);
    if (tier == 3) return 0;
    if (tier > 0) {
      final k = release.kind!.index.compareTo(other.release.kind!.index);
      if (k != 0) return k;
    }
    final s = (release.season ?? 0).compareTo(other.release.season ?? 0);
    if (s != 0) return s;
    final e = (release.episode ?? -1).compareTo(other.release.episode ?? -1);
    if (e != 0) return e;
    return (release.episodeEnd ?? -1).compareTo(other.release.episodeEnd ?? -1);
  }
}

/// 把 [items] 按集数稳定排序（[items] 应该已经按文件名自然排序）。
/// 一条都解析不出时原样返回。
List<T> moSortEpisodes<T>(List<T> items, String Function(T item) nameOf) {
  if (items.length < 2) return List<T>.of(items);
  final keyed = <(int, T, MoEpisodeKey)>[
    for (var i = 0; i < items.length; i++)
      (i, items[i], MoEpisodeKey.of(nameOf(items[i]))),
  ];
  if (!keyed.any((k) => k.$3.parsed)) return List<T>.of(items);
  keyed.sort((a, b) {
    final c = a.$3.compareTo(b.$3);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return <T>[for (final k in keyed) k.$2];
}

/// [sorted]（已经按 [moSortEpisodes] 排好）里第 [current] 条的下一集：跳过同一集
/// 的其他版本。没有下一集返回 null。当前这条解析不出集数时就是紧挨着的下一条。
int? moNextEpisodeIndex<T>(
  List<T> sorted,
  int current,
  String Function(T item) nameOf,
) {
  if (current < 0 || current >= sorted.length) return null;
  final keys = <MoEpisodeKey>[for (final item in sorted) MoEpisodeKey.of(nameOf(item))];
  final cur = keys[current];
  var first = -1;
  for (var j = current + 1; j < sorted.length; j++) {
    if (!keys[j].sameEpisode(cur)) {
      first = j;
      break;
    }
  }
  if (first < 0) return null;
  return _preferSameGroup(keys, first, cur);
}

/// 上一集：跳过同一集的其他版本，到前一个集数（几个版本时优先同一个字幕组，
/// 否则取那一集排在最前的版本）。
int? moPreviousEpisodeIndex<T>(
  List<T> sorted,
  int current,
  String Function(T item) nameOf,
) {
  if (current < 0 || current >= sorted.length) return null;
  final keys = <MoEpisodeKey>[for (final item in sorted) MoEpisodeKey.of(nameOf(item))];
  final cur = keys[current];
  var last = -1;
  for (var j = current - 1; j >= 0; j--) {
    if (!keys[j].sameEpisode(cur)) {
      last = j;
      break;
    }
  }
  if (last < 0) return null;
  // 退到那一集的第一个版本。
  var start = last;
  while (start > 0 && keys[start - 1].sameEpisode(keys[last])) {
    start--;
  }
  return _preferSameGroup(keys, start, cur);
}

int _preferSameGroup(List<MoEpisodeKey> keys, int start, MoEpisodeKey cur) {
  final target = keys[start];
  if (!target.parsed) return start;
  final groups = cur.release.groups.join('&').toLowerCase();
  if (groups.isEmpty) return start;
  for (var j = start; j < keys.length && keys[j].sameEpisode(target); j++) {
    if (keys[j].release.groups.join('&').toLowerCase() == groups) return j;
  }
  return start;
}
