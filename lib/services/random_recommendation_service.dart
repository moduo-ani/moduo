import 'package:nipaplay/models/search_model.dart';
import 'package:nipaplay/services/dandanplay_http_client.dart'
    show DandanplayServiceDisabled;

/// 底座的「每日随机推荐」挂在上游作者的站点上，摩多不连，所以这里没有数据。
class RandomRecommendationService {
  RandomRecommendationService._();

  static final RandomRecommendationService instance =
      RandomRecommendationService._();

  Future<DailyRandomRecommendations> fetchDailyRecommendations() async {
    throw DandanplayServiceDisabled();
  }
}

class DailyRandomRecommendations {
  final String date;
  final DateTime? generatedAt;
  final List<RandomRecommendationGroup> groups;

  const DailyRandomRecommendations({
    required this.date,
    required this.generatedAt,
    required this.groups,
  });

  factory DailyRandomRecommendations.fromJson(Map<String, dynamic> json) {
    final groups = (json['groups'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .map(RandomRecommendationGroup.fromJson)
            .where((group) => group.items.isNotEmpty)
            .toList() ??
        [];
    if (groups.isEmpty) {
      throw const FormatException('Random recommendations contain no groups');
    }

    return DailyRandomRecommendations(
      date: json['date']?.toString() ?? '',
      generatedAt: DateTime.tryParse(json['generatedAt']?.toString() ?? ''),
      groups: groups,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'success': true,
      'date': date,
      'generatedAt': generatedAt?.toIso8601String(),
      'groups': groups.map((group) => group.toJson()).toList(),
    };
  }
}

class RandomRecommendationGroup {
  final int index;
  final String id;
  final List<RandomRecommendationItem> items;

  const RandomRecommendationGroup({
    required this.index,
    required this.id,
    required this.items,
  });

  factory RandomRecommendationGroup.fromJson(Map<String, dynamic> json) {
    return RandomRecommendationGroup(
      index: (json['index'] as num?)?.toInt() ?? 0,
      id: json['id']?.toString() ?? '',
      items: (json['items'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(RandomRecommendationItem.fromJson)
              .where((item) => item.anime.animeId > 0)
              .toList() ??
          [],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'index': index,
      'id': id,
      'items': items.map((item) => item.toJson()).toList(),
    };
  }
}

class RandomRecommendationItem {
  final String tag;
  final SearchResultAnime anime;

  const RandomRecommendationItem({
    required this.tag,
    required this.anime,
  });

  factory RandomRecommendationItem.fromJson(Map<String, dynamic> json) {
    final anime = json['anime'];
    if (anime is! Map<String, dynamic>) {
      throw const FormatException('Random recommendation item has no anime');
    }
    return RandomRecommendationItem(
      tag: json['tag']?.toString() ?? '',
      anime: SearchResultAnime.fromJson(anime),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'tag': tag,
      'anime': anime.toJson(),
    };
  }
}
