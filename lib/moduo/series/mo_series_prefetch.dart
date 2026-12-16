import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:nipaplay/models/watch_history_database.dart';
import 'package:nipaplay/models/watch_history_model.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_page.dart';
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/meta/mo_meta_store.dart';

/// 界面测试里不提前读（会去碰真的库和观看记录）。
bool moSeriesPrefetchEnabled = !Platform.environment.containsKey('FLUTTER_TEST');

/// 番剧页的资料提前读（不然打开番剧页、换一部番会停 28～34 毫秒）：番剧页一打开先画出标题和空的海报、剧集区，
/// 资料（条目、本机文件、剧集、观看记录）和海报图读完再整页换一次，中间那一帧是「本机没有文件、找片源」。
/// 媒体库中栏的番剧行在鼠标移上去、按下时就开始读（[warm]），松开打开番剧页时多半已经读完，番剧页第一帧就整页画好。
///
/// 只走默认的数据来源（测试里番剧页注入了自己的来源时不用这里）。读到的结果留一会儿（[fresh]），之后番剧页照常自己读。
abstract final class MoSeriesPrefetch {
  /// 读到的结果多久内算新的。
  static const Duration fresh = Duration(seconds: 10);

  static final Map<int, MoSeriesPrefetchEntry> _entries = <int, MoSeriesPrefetchEntry>{};

  /// 开始读这部番的资料（已经在读、刚读过就不再读）。[context] 用来把海报图提前解码进图片缓存。
  static void warm(int id, {BuildContext? context, MoDiscover? discover, MoDiscoverPosters? posters}) {
    final old = _entries[id];
    if (old != null && DateTime.now().difference(old.startedAt) < fresh) return;
    final e = MoSeriesPrefetchEntry._(id);
    _entries[id] = e;
    if (_entries.length > 24) _entries.remove(_entries.keys.first);
    e._start(discover ?? MoDiscover.instance, posters ?? MoDiscoverPosters.instance, context);
  }

  /// 这部番刚开始读、还新鲜的那一份；没有就 null。
  static MoSeriesPrefetchEntry? of(int id) {
    final e = _entries[id];
    if (e == null || DateTime.now().difference(e.startedAt) >= fresh) return null;
    return e;
  }

  @visibleForTesting
  static void clear() => _entries.clear();
}

/// 一部番提前读的那一份：每一样是一个 Future，读完的同时记在字段里（番剧页第一帧同步拿）。
class MoSeriesPrefetchEntry {
  MoSeriesPrefetchEntry._(this.id) : startedAt = DateTime.now();

  final int id;
  final DateTime startedAt;

  late final Future<(({MoBgmCatalogItem? item, Object? error}), MoMetaSubject?)> subject;
  late final Future<List<MoSubjectFile>> files;
  late final Future<List<MoBgmEpisode>?> episodes;
  late final Future<List<WatchHistoryItem>> history;

  (({MoBgmCatalogItem? item, Object? error}), MoMetaSubject?)? subjectValue;
  List<MoSubjectFile>? filesValue;
  List<MoBgmEpisode>? episodesValue;
  bool episodesDone = false;
  List<WatchHistoryItem>? historyValue;

  /// 海报文件（按条目资料里的地址；没有地址时用本机存过的那张），给 MoDiscoverPoster 第一帧同步用。
  File? posterFile;

  bool get localDone => filesValue != null && episodesDone && historyValue != null;

  void _start(MoDiscover discover, MoDiscoverPosters posters, BuildContext? context) {
    subject = () async {
      final r = await discover.subject(id);
      final meta = await MoMetaStore.current?.subject(id);
      return (r, meta);
    }();
    files = () async {
      try {
        return await (await MoLibraryStore.instance()).filesOfSubject(id);
      } catch (_) {
        return const <MoSubjectFile>[];
      }
    }();
    episodes = moSeriesDefaultEpisodes(id);
    history = () async {
      try {
        return await WatchHistoryDatabase.instance.getAllWatchHistory();
      } catch (_) {
        return const <WatchHistoryItem>[];
      }
    }();
    unawaited(subject.then((v) async {
      subjectValue = v;
      final full = v.$1.item;
      final url = full?.imageUrl ?? full?.largeImageUrl;
      final f = url != null ? await posters.file(url, subjectId: id) : await posters.stored(id);
      if (f == null) return;
      posterFile = f;
      MoDiscoverPoster.remember(url, id, f);
      if (context != null && context.mounted) unawaited(precacheImage(FileImage(f), context).catchError((_) {}));
    }).catchError((_) {}));
    unawaited(files.then((v) => filesValue = v).catchError((_) => const <MoSubjectFile>[]));
    unawaited(episodes.then((v) {
      episodesValue = v;
      episodesDone = true;
      return v;
    }).catchError((_) => null));
    unawaited(history.then((v) => historyValue = v).catchError((_) => const <WatchHistoryItem>[]));
  }
}

/// 番剧页默认的剧集来源：识别用的条目仓库，Bangumi 关着或连不上时用本机存过的资料。
Future<List<MoBgmEpisode>?> moSeriesDefaultEpisodes(int id) async {
  List<MoBgmEpisode>? eps;
  try {
    final store = await MoLibraryStore.instance();
    try {
      eps = await (await MoLibraryRecognition.instance.repositoryFor(store)).episodes(id);
    } on MoBangumiDisabled {
      eps = (await MoMetaStore.current?.episodes(id))?.episodes;
    } on MoBangumiUnavailable {
      eps = (await MoMetaStore.current?.episodes(id))?.episodes;
    }
  } catch (_) {
    eps ??= (await MoMetaStore.current?.episodes(id))?.episodes;
  }
  return eps;
}
