/// 摩多服务（`/v1`）的返回换成 Bangumi `/v0` 的样子。纯 Dart。
///
/// 这样识别器、找番和缓存都不用改：模型照旧用 `MoBgmSubject.fromJson` 这些读。条目和关联的换法在共用包
/// `moduo_match`（服务端认番时也要用）。
library;

import 'package:moduo_match/v1_shape.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_egress.dart';

export 'package:moduo_match/v1_shape.dart';

Map<String, Object?> _withImages(Map w, Uri? imageBase) {
  final images = moModuoImages(w['poster'], imageBase);
  return {...w.cast<String, Object?>(), if (images != null) 'images': images};
}

/// 按请求的种类换形状。不认得的原样返回。
Object? moModuoToBangumi(MoBgmCall call, Object? j, Uri? imageBase) {
  if (j is! Map) return j;
  List<Map> items() => [for (final i in (j['items'] as List? ?? const [])) if (i is Map) i];
  switch (call) {
    case MoBgmSearchCall():
      return {'data': [for (final i in items()) moModuoSubject(i, imageBase)], 'total': j['total'] ?? items().length};
    case MoBgmFindCall() || MoBgmBrowseCall():
      return {'data': [for (final i in items()) moModuoSubject(i, imageBase)], 'total': j['total'] ?? items().length};
    case MoBgmSubjectCall():
      return moModuoSubject(j, imageBase);
    case MoBgmRelationsCall():
      return moModuoRelations(j);
    case MoBgmEpisodesCall(:final offset):
      final all = items();
      // 摩多服务一次给全；翻页的后几页是空的。
      return {'data': offset == 0 ? all : const [], 'total': all.length};
    case MoBgmCalendarCall():
      return [
        for (final d in items())
          {
            'weekday': {'id': d['weekday']},
            'items': [
              for (final i in (d['items'] as List? ?? const []))
                if (i is Map) {...moModuoSubject(i, imageBase), 'air_weekday': d['weekday']},
            ],
          },
      ];
    case MoBgmPersonCall():
      // 人物页、角色页列表里的番：海报换成三档地址，和条目一样读。
      return {...j, 'works': [for (final w in (j['works'] as List? ?? const [])) if (w is Map) _withImages(w, imageBase)]};
    case MoBgmCharacterCall():
      return {...j, 'subjects': [for (final s in (j['subjects'] as List? ?? const [])) if (s is Map) _withImages(s, imageBase)]};
    case MoBgmMetaCall() || MoBgmImageCall() || MoBgmChangesCall() || MoBgmMatchCall() || MoBgmCharactersCall() || MoBgmSubjectPersonsCall() || MoBgmStudiosCall():
      return j;
  }
}
