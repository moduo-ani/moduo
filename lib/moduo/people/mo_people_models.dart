/// 番剧页「角色」页签、人物页、角色页的数据。摩多服务（`/v1`）和 Bangumi 官方（`/v0`）的形状都换成这一套。纯 Dart。
///
/// 两边能给的不一样，差的地方：
/// - 声优：摩多服务每个配音带 `type`（0 原版、1 配音、2 演员、3 中配、4 日配、5 英配、6 韩配，来自 Bangumi 导出的
///   `person-characters.type`）；官方 `/v0` 列出所有配音，没有区分原版和译配的字段（[MoActor.type] 为 null）。
/// - 官方的人物「参与的动画」、角色「出场的动画」没有作品类型、日期、话数，调用方用本机已有的资料补（[MoSubjectRef.withLocal]）。
library;

import 'package:moduo_match/facts.dart';

/// 角色在番里的身份（Bangumi 的 `relation_type`）。
abstract final class MoCharRelation {
  static const main = 1;
  static const supporting = 2;
  static const guest = 3;
  static const extra = 4;
  static const narrator = 5;
  static const voicebank = 6;

  static const names = {1: '主角', 2: '配角', 3: '客串', 4: '闲角', 5: '旁白', 6: '声库'};

  /// 官方 `/v0` 写的是名字。
  static int? of(Object? relation) {
    if (relation is num) return relation.toInt();
    if (relation is String) {
      for (final e in names.entries) {
        if (e.value == relation.trim()) return e.key;
      }
    }
    return null;
  }
}

/// 角色类型（1 角色、2 机体、3 舰船、4 组织机构）。
const moCharacterRoleNames = {1: '角色', 2: '机体', 3: '舰船', 4: '组织机构'};

/// 人物职业（Bangumi 的 career）→ 名字。
const moCareerNames = {
  'producer': '制作人员',
  'mangaka': '漫画家',
  'artist': '音乐人',
  'seiyu': '声优',
  'writer': '作家',
  'illustrator': '绘师',
  'actor': '演员',
};

/// 中文名在前（有中文名用中文名）。
String moPeopleName(String name, String nameCn) => nameCn.trim().isNotEmpty ? nameCn.trim() : name.trim();

String _str(Object? v) => v is String ? v.trim() : '';
int? _int(Object? v) => v is num ? v.toInt() : (v is String ? int.tryParse(v) : null);

/// 一个声优（配音的人）。[type] 是配音的类别（见库的说明），官方来源是 null。
class MoActor {
  const MoActor({required this.id, required this.name, this.nameCn = '', this.type});
  final int id;
  final String name;
  final String nameCn;
  final int? type;

  String get displayName => moPeopleName(name, nameCn);

  static MoActor? fromJson(Object? j) {
    if (j is! Map || _int(j['id']) == null) return null;
    return MoActor(id: _int(j['id'])!, name: _str(j['name']), nameCn: _str(j['name_cn']), type: _int(j['type']));
  }

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'name_cn': nameCn, 'type': type};
}

/// 只要原版配音：有类别的取 0；官方来源没有类别，只有一位时取它，不止一位（可能混着译配）时一个都不取。
List<MoActor> moOriginalActors(List<MoActor> actors) {
  if (actors.any((a) => a.type != null)) return [for (final a in actors) if (a.type == 0) a];
  return actors.length == 1 ? actors : const [];
}

/// 一部番（人物页、角色页的列表里）。
class MoSubjectRef {
  const MoSubjectRef({required this.id, required this.name, this.nameCn = '', this.platform = '', this.date, this.eps, this.imageUrl, this.nsfw = false});
  final int id;
  final String name;
  final String nameCn;
  final String platform;
  final String? date;
  final int? eps;
  final String? imageUrl;
  final bool nsfw;

  String get displayName => moPeopleName(name, nameCn);

  int? get year => date != null && date!.length >= 4 ? int.tryParse(date!.substring(0, 4)) : null;

  /// 官方来源缺的几样用本机的资料补（本机没有的照旧空着）。
  MoSubjectRef withLocal({String? platform, String? date, int? eps, bool? nsfw}) => MoSubjectRef(
        id: id,
        name: name,
        nameCn: nameCn,
        platform: this.platform.isNotEmpty ? this.platform : (platform ?? ''),
        date: this.date ?? date,
        eps: this.eps ?? (eps != null && eps > 0 ? eps : null),
        imageUrl: imageUrl,
        nsfw: this.nsfw || (nsfw ?? false),
      );

  static MoSubjectRef? fromJson(Object? j) {
    if (j is! Map || _int(j['id']) == null) return null;
    final images = j['images'];
    String? image;
    if (images is Map) {
      for (final k in const ['common', 'medium', 'large', 'grid', 'small']) {
        if (images[k] is String && (images[k] as String).isNotEmpty) {
          image = images[k] as String;
          break;
        }
      }
    }
    image ??= j['image'] is String && (j['image'] as String).isNotEmpty ? j['image'] as String : null;
    final eps = _int(j['eps']);
    return MoSubjectRef(
      id: _int(j['id'])!,
      name: _str(j['name']),
      nameCn: _str(j['name_cn']),
      platform: _str(j['platform']),
      date: j['date'] is String && (j['date'] as String).isNotEmpty ? j['date'] as String : null,
      eps: eps != null && eps > 0 ? eps : null,
      imageUrl: image,
      nsfw: j['nsfw'] == true,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'name_cn': nameCn,
        'platform': platform,
        'date': date,
        'eps': eps,
        if (imageUrl != null) 'images': {'common': imageUrl},
        'nsfw': nsfw,
      };
}

/// 「角色」页签的一行：角色、它在这部番里的身份、声优。
class MoCharacterEntry {
  const MoCharacterEntry({
    required this.id,
    required this.name,
    this.nameCn = '',
    this.role,
    this.relationType,
    this.actors = const [],
  });
  final int id;
  final String name;
  final String nameCn;

  /// 1 角色、2 机体、3 舰船、4 组织机构。
  final int? role;
  final int? relationType;
  final List<MoActor> actors;

  String get displayName => moPeopleName(name, nameCn);
  String? get roleName => moCharacterRoleNames[role];
  String? get relationName => MoCharRelation.names[relationType];
  List<MoActor> get originalActors => moOriginalActors(actors);

  static MoCharacterEntry? fromJson(Object? j) {
    if (j is! Map || _int(j['id']) == null) return null;
    return MoCharacterEntry(
      id: _int(j['id'])!,
      name: _str(j['name']),
      nameCn: _str(j['name_cn']),
      role: _int(j['role']) ?? _int(j['type']),
      relationType: _int(j['relation_type']) ?? MoCharRelation.of(j['relation']),
      actors: [for (final a in (j['actors'] is List ? j['actors'] as List : const [])) if (MoActor.fromJson(a) case final a?) a],
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'name_cn': nameCn,
        'role': role,
        'relation_type': relationType,
        'actors': [for (final a in actors) a.toJson()],
      };

  /// 一串角色（两边的列表都是 `items` 或数组）：主角、配角、其他，同组照原来的先后。
  static List<MoCharacterEntry> listFromJson(Object? j) {
    final raw = j is Map ? j['items'] : j;
    final out = [for (final i in (raw is List ? raw : const [])) if (fromJson(i) case final c?) c];
    final order = {for (final (i, c) in out.indexed) c.id: i};
    int rank(MoCharacterEntry c) => switch (c.relationType) { 1 => 0, 2 => 1, _ => 2 };
    out.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      return r != 0 ? r : order[a.id]!.compareTo(order[b.id]!);
    });
    return out;
  }
}

/// 生日的三段（只知道一部分就只写一部分）。
class MoBirthday {
  const MoBirthday({this.year, this.month, this.day});
  final int? year, month, day;
  bool get isEmpty => month == null && year == null;

  /// 「1996 年 4 月 2 日」「3 月 14 日」「1996 年」。
  String? get label {
    if (isEmpty) return null;
    final b = StringBuffer();
    if (year != null) b.write('$year 年');
    if (month != null) b.write('${b.isEmpty ? '' : ' '}$month 月');
    if (month != null && day != null) b.write(' $day 日');
    return b.toString();
  }
}

/// 官方的性别、血型写法换成中文。
String? _gender(Object? v) => switch (v) { 'male' => '男', 'female' => '女', '男' => '男', '女' => '女', _ => null };
String? _blood(Object? v) => switch (v) { 1 || 'A' => 'A', 2 || 'B' => 'B', 3 || 'AB' => 'AB', 4 || 'O' => 'O', _ => null };

/// 人物页参与的一部番（带职位）。
class MoPersonWork {
  const MoPersonWork({required this.subject, this.positions = const []});
  final MoSubjectRef subject;
  final List<String> positions;
}

/// 人物页配音的一个角色。
class MoPersonRole {
  const MoPersonRole({required this.characterId, required this.characterName, this.characterNameCn = '', required this.subject, this.relationType});
  final int characterId;
  final String characterName;
  final String characterNameCn;
  final MoSubjectRef subject;
  final int? relationType;

  String get characterDisplayName => moPeopleName(characterName, characterNameCn);
  String? get relationName => MoCharRelation.names[relationType];
}

/// 人物页。
class MoPersonDetail {
  const MoPersonDetail({
    required this.id,
    required this.name,
    this.nameCn = '',
    this.type,
    this.careerNames = const [],
    this.gender,
    this.birthday = const MoBirthday(),
    this.bloodType,
    this.height,
    this.summary = '',
    this.works = const [],
    this.worksTotal = 0,
    this.roles = const [],
    this.rolesTotal = 0,
    this.seiyu = false,
  });
  final int id;
  final String name;
  final String nameCn;

  /// 1 个人、2 公司、3 组合。
  final int? type;
  final List<String> careerNames;
  final String? gender;
  final MoBirthday birthday;
  final String? bloodType;
  final String? height;
  final String summary;
  final List<MoPersonWork> works;
  final int worksTotal;
  final List<MoPersonRole> roles;
  final int rolesTotal;

  /// 职业里有声优。
  final bool seiyu;

  String get displayName => moPeopleName(name, nameCn);
  String get sourceUrl => 'https://bgm.tv/person/$id';

  /// 摩多服务的 `/v1/persons/{id}`（海报已换成 `images`）。
  static MoPersonDetail fromModuo(Map<String, Object?> j) {
    final career = [for (final c in (j['career'] is List ? j['career'] as List : const [])) if (c is String) c];
    return MoPersonDetail(
      id: _int(j['id'])!,
      name: _str(j['name']),
      nameCn: _str(j['name_cn']),
      type: _int(j['type']),
      careerNames: [for (final c in (j['career_names'] is List ? j['career_names'] as List : const [])) if (c is String) c],
      gender: _gender(j['gender']),
      birthday: MoBirthday(year: _int(j['birth_year']), month: _int(j['birth_month']), day: _int(j['birth_day'])),
      bloodType: _blood(j['blood_type']),
      height: j['height'] is String && (j['height'] as String).isNotEmpty ? j['height'] as String : null,
      summary: _str(j['summary']),
      works: [
        for (final w in (j['works'] is List ? j['works'] as List : const []))
          if (MoSubjectRef.fromJson(w) case final s?)
            MoPersonWork(subject: s, positions: [
              for (final p in ((w as Map)['positions'] is List ? w['positions'] as List : const []))
                if (p is Map && p['name'] is String) p['name'] as String,
            ]),
      ],
      worksTotal: _int(j['works_total']) ?? 0,
      roles: [
        for (final r in (j['roles'] is List ? j['roles'] as List : const []))
          if (r is Map && r['character'] is Map && MoSubjectRef.fromJson(r['subject']) != null)
            MoPersonRole(
              characterId: _int((r['character'] as Map)['id']) ?? 0,
              characterName: _str((r['character'] as Map)['name']),
              characterNameCn: _str((r['character'] as Map)['name_cn']),
              subject: MoSubjectRef.fromJson(r['subject'])!,
              relationType: _int(r['relation_type']) ?? MoCharRelation.of(r['relation']),
            ),
      ],
      rolesTotal: _int(j['roles_total']) ?? 0,
      seiyu: career.contains('seiyu'),
    );
  }

  /// 官方的三个接口：`/v0/persons/{id}`、`/subjects`、`/characters`。只留动画（条目类型 2）；同一部番的几个职位并成一行。
  static MoPersonDetail fromOfficial(Map<String, Object?> detail, Object? subjects, Object? characters) {
    final info = moInfoboxValues(detail['infobox']);
    final career = [for (final c in (detail['career'] is List ? detail['career'] as List : const [])) if (c is String) c];
    final works = <int, MoPersonWork>{};
    for (final s in (subjects is List ? subjects : const [])) {
      if (s is! Map || _int(s['type']) != 2) continue;
      final ref = MoSubjectRef.fromJson(s);
      if (ref == null) continue;
      final staff = _str(s['staff']);
      final prev = works[ref.id];
      works[ref.id] = MoPersonWork(subject: prev?.subject ?? ref, positions: [...?prev?.positions, if (staff.isNotEmpty && !(prev?.positions.contains(staff) ?? false)) staff]);
    }
    final roles = <MoPersonRole>[
      for (final c in (characters is List ? characters : const []))
        if (c is Map && _int(c['subject_type']) == 2 && _int(c['id']) != null && _int(c['subject_id']) != null)
          MoPersonRole(
            characterId: _int(c['id'])!,
            characterName: _str(c['name']),
            subject: MoSubjectRef(id: _int(c['subject_id'])!, name: _str(c['subject_name']), nameCn: _str(c['subject_name_cn'])),
            relationType: MoCharRelation.of(c['staff']),
          ),
    ];
    return MoPersonDetail(
      id: _int(detail['id'])!,
      name: _str(detail['name']),
      nameCn: info['简体中文名'] ?? '',
      type: _int(detail['type']),
      careerNames: [for (final c in career) moCareerNames[c] ?? c],
      gender: _gender(detail['gender']),
      birthday: MoBirthday(year: _int(detail['birth_year']), month: _int(detail['birth_mon']), day: _int(detail['birth_day'])),
      bloodType: _blood(detail['blood_type']),
      height: info['身高'],
      summary: _str(detail['summary']),
      works: works.values.toList(),
      worksTotal: works.length,
      roles: roles,
      rolesTotal: roles.length,
      seiyu: career.contains('seiyu'),
    );
  }
}

/// 角色页出场的一部番。
class MoCharacterAppearance {
  const MoCharacterAppearance({required this.subject, this.relationType, this.actors = const []});
  final MoSubjectRef subject;
  final int? relationType;
  final List<MoActor> actors;
  String? get relationName => MoCharRelation.names[relationType];
}

/// 角色页。
class MoCharacterDetail {
  const MoCharacterDetail({
    required this.id,
    required this.name,
    this.nameCn = '',
    this.role,
    this.gender,
    this.birthday = const MoBirthday(),
    this.bloodType,
    this.height,
    this.weight,
    this.summary = '',
    this.subjects = const [],
    this.subjectsTotal = 0,
  });
  final int id;
  final String name;
  final String nameCn;
  final int? role;
  final String? gender;
  final MoBirthday birthday;
  final String? bloodType;
  final String? height;
  final String? weight;
  final String summary;
  final List<MoCharacterAppearance> subjects;
  final int subjectsTotal;

  String get displayName => moPeopleName(name, nameCn);
  String? get roleName => moCharacterRoleNames[role];
  String get sourceUrl => 'https://bgm.tv/character/$id';

  /// 资料头「CV …」那一行：出场最多的那部（列表第一部）的原版配音；没有时找下一部。
  List<MoActor> get mainActors {
    for (final s in subjects) {
      final a = moOriginalActors(s.actors);
      if (a.isNotEmpty) return a;
    }
    return const [];
  }

  static MoCharacterDetail fromModuo(Map<String, Object?> j) => MoCharacterDetail(
        id: _int(j['id'])!,
        name: _str(j['name']),
        nameCn: _str(j['name_cn']),
        role: _int(j['role']),
        gender: _gender(j['gender']),
        birthday: MoBirthday(year: _int(j['birth_year']), month: _int(j['birth_month']), day: _int(j['birth_day'])),
        bloodType: _blood(j['blood_type']),
        height: j['height'] is String && (j['height'] as String).isNotEmpty ? j['height'] as String : null,
        weight: j['weight'] is String && (j['weight'] as String).isNotEmpty ? j['weight'] as String : null,
        summary: _str(j['summary']),
        subjects: [
          for (final s in (j['subjects'] is List ? j['subjects'] as List : const []))
            if (MoSubjectRef.fromJson(s) case final ref?)
              MoCharacterAppearance(
                subject: ref,
                relationType: _int((s as Map)['relation_type']) ?? MoCharRelation.of(s['relation']),
                actors: [for (final a in (s['actors'] is List ? s['actors'] as List : const [])) if (MoActor.fromJson(a) case final a?) a],
              ),
        ],
        subjectsTotal: _int(j['subjects_total']) ?? 0,
      );

  /// 官方的三个接口：`/v0/characters/{id}`、`/subjects`、`/persons`。只留动画。
  static MoCharacterDetail fromOfficial(Map<String, Object?> detail, Object? subjects, Object? persons) {
    final info = moInfoboxValues(detail['infobox']);
    final actors = <int, List<MoActor>>{};
    for (final p in (persons is List ? persons : const [])) {
      if (p is! Map || _int(p['subject_id']) == null || _int(p['id']) == null) continue;
      (actors[_int(p['subject_id'])!] ??= []).add(MoActor(id: _int(p['id'])!, name: _str(p['name'])));
    }
    final list = [
      for (final s in (subjects is List ? subjects : const []))
        if (s is Map && _int(s['type']) == 2)
          if (MoSubjectRef.fromJson(s) case final ref?)
            MoCharacterAppearance(subject: ref, relationType: MoCharRelation.of(s['staff']), actors: actors[ref.id] ?? const []),
    ];
    return MoCharacterDetail(
      id: _int(detail['id'])!,
      name: _str(detail['name']),
      nameCn: info['简体中文名'] ?? '',
      role: _int(detail['type']),
      gender: _gender(detail['gender']),
      birthday: MoBirthday(year: _int(detail['birth_year']), month: _int(detail['birth_mon']), day: _int(detail['birth_day'])),
      bloodType: _blood(detail['blood_type']),
      height: info['身高'],
      weight: info['体重'],
      summary: _str(detail['summary']),
      subjects: list,
      subjectsTotal: list.length,
    );
  }
}

/// 官方 `/v0/subjects/{id}/persons` 的一项（番剧页补导演、制作公司的人物 id 用）。
({int id, String name, int? type, String relation})? moSubjectPersonOf(Object? j) {
  if (j is! Map || _int(j['id']) == null) return null;
  return (id: _int(j['id'])!, name: _str(j['name']), type: _int(j['type']), relation: _str(j['relation']));
}
