import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:nipaplay/app/app_page_ids.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';

/// 外框里「去哪」：一个入口加「打开的是哪个对象」。
///
/// 历史记的是整个路由，「后退」能回到上一部番、上一条订阅。底座的页面（视频页等）用 [MoPageRoute]。
///
/// 找番并进了首页：入口栏上没有「找番」；首页的搜索结果（[MoHomeRoute.query]）画在首页上，分类浏览
/// （[MoBrowseRoute]）、番剧详情页（[MoSubjectRoute]）也算首页这个入口，画在底座「找番」那一页上（[page]）。
@immutable
sealed class MoRoute {
  const MoRoute();

  const factory MoRoute.home({String? query}) = MoHomeRoute;
  const factory MoRoute.browse(
      {List<String> cats, int? year, int? quarter, List<String> tags, String? sourceType, MoCredit? studio, String? back}) = MoBrowseRoute;
  const factory MoRoute.subject(MoBgmCatalogItem item, {String? back, MoSeriesTab? tab}) = MoSubjectRoute;
  const factory MoRoute.people(MoPeopleRef ref) = MoPeopleRoute;
  const factory MoRoute.library(
      {int? subjectId,
      bool unrecognized,
      bool remote,
      bool folders,
      String? folder,
      String? file,
      MoLibView? view,
      MoBgmCatalogItem? item,
      MoPeopleRef? people}) = MoLibraryRoute;
  const factory MoRoute.downloads(
      {MoDlView view, bool addFeed, int? subjectId, String subjectName, String? task}) = MoDownloadsRoute;
  const factory MoRoute.settings({String? pageId}) = MoSettingsRoute;
  const factory MoRoute.account() = MoAccountRoute;
  const factory MoRoute.page(String pageId) = MoPageRoute;

  /// 入口栏上算哪一项（`AppPageIds`）；设置不是底座的页面，是 [settingsEntry]。
  String get entry;

  /// 画在底座页面清单里的哪一页；默认就是 [entry]。
  String get page => entry;

  static const String settingsEntry = '__moduo_settings__';

  /// 一页的默认路由（不带对象）。
  static MoRoute forPage(String pageId) => switch (pageId) {
        AppPageIds.home => const MoRoute.home(),
        AppPageIds.mediaLibrary => const MoRoute.library(),
        AppPageIds.discover => const MoRoute.browse(),
        AppPageIds.torrent => const MoRoute.downloads(),
        AppPageIds.account => const MoRoute.account(),
        settingsEntry => const MoRoute.settings(),
        _ => MoRoute.page(pageId),
      };
}

class MoHomeRoute extends MoRoute {
  const MoHomeRoute({this.query});

  /// 首页的搜索词（搜 Bangumi 的全部番剧，按 Enter 才搜）；null 是首页本身。搜索结果也画在首页上。
  final String? query;
  @override
  String get entry => AppPageIds.home;
  @override
  bool operator ==(Object other) => other is MoHomeRoute && other.query == query;
  @override
  int get hashCode => Object.hash(entry, query);
  @override
  String toString() => 'MoRoute.home(query: $query)';
}

/// 分类浏览（原来找番的「分类」页签）；入口栏上算首页。带着首页点的那一项（季度、类型、标签）进来，
/// 什么都不带是「全部番剧」。
class MoBrowseRoute extends MoRoute {
  const MoBrowseRoute({this.cats = const [], this.year, this.quarter, this.tags = const [], this.sourceType, this.studio, this.back});

  /// 原作类型（`moSourceTypeNames` 的键）；null 是不限。
  final String? sourceType;

  /// 制作公司（人物 id；只在资料表里写了名字的只有名字）；null 是不限。
  final MoCredit? studio;

  /// 最上面「← …」写的从哪来（番剧页点进来时是番名，后退回去）；null 是「← 首页」。
  final String? back;

  /// 选了的类型（`MoDiscoverCat.name`：tv、movie、ova、web）；空是「全部」。
  final List<String> cats;

  /// 年份；null 是全部。
  final int? year;

  /// 季度（0–3，第一个月是 1、4、7、10 月）；null 是全年。
  final int? quarter;

  /// 标签（最多 3 个）。
  final List<String> tags;
  @override
  String get entry => AppPageIds.home;
  @override
  String get page => AppPageIds.discover;
  @override
  bool operator ==(Object other) =>
      other is MoBrowseRoute &&
      listEquals(other.cats, cats) &&
      other.year == year &&
      other.quarter == quarter &&
      listEquals(other.tags, tags) &&
      other.sourceType == sourceType &&
      other.studio == studio &&
      other.back == back;
  @override
  int get hashCode => Object.hash(entry, 'browse', Object.hashAll(cats), year, quarter, Object.hashAll(tags), sourceType, studio, back);
  @override
  String toString() =>
      'MoRoute.browse(cats: $cats, year: $year, quarter: $quarter, tags: $tags${sourceType == null ? '' : ', source: $sourceType'}${studio == null ? '' : ', studio: ${studio!.id ?? studio!.name}'})';
}

/// 人物页还是角色页。
enum MoPeopleKind { person, character }

/// 打开的人物或角色：哪一种、id、先拿来显示的名字、返回键写的从哪来。
@immutable
class MoPeopleRef {
  const MoPeopleRef(this.kind, this.id, {this.name = '', this.back});
  final MoPeopleKind kind;
  final int id;

  /// 资料到之前先写的名字；不参与比较。
  final String name;

  /// 「← 星屑邮局」：从哪部番、哪个人物来；null 时写「返回」。
  final String? back;
  @override
  bool operator ==(Object other) => other is MoPeopleRef && other.kind == kind && other.id == id && other.back == back;
  @override
  int get hashCode => Object.hash(kind, id, back);
  @override
  String toString() => '${kind.name}:$id';
}

/// 人物页、角色页：从首页这个入口里的番剧页、人物页、角色页点进来的；在媒体库里点的是 [MoLibraryRoute.people]（留在右栏）。
class MoPeopleRoute extends MoRoute {
  const MoPeopleRoute(this.ref);
  final MoPeopleRef ref;
  @override
  String get entry => AppPageIds.home;
  @override
  String get page => AppPageIds.discover;
  @override
  bool operator ==(Object other) => other is MoPeopleRoute && other.ref == ref;
  @override
  int get hashCode => Object.hash(entry, 'people', ref);
  @override
  String toString() => 'MoRoute.people($ref)';
}

/// 路由上带的字。
abstract final class MoRouteText {
  /// 从下载页（订阅、任务详情）打开的番剧页，最上面写「← 下载」。
  static const backDownloads = '下载';
}

/// 番剧详情页（不带中栏）：从首页、浏览番剧、搜索结果、下载点进来的都是它，进历史；入口栏上算首页。
class MoSubjectRoute extends MoRoute {
  const MoSubjectRoute(this.item, {this.back, this.tab});

  final MoBgmCatalogItem item;

  /// 进来时停在哪个页签（下载页的订阅里点「番剧页」停在「片源」）；null 是默认的「剧集」。
  final MoSeriesTab? tab;

  /// 最上面「← …」写的从哪来（「首页」「浏览番剧」「搜索结果」……）；null 时写「返回」。
  final String? back;
  @override
  String get entry => AppPageIds.home;
  @override
  String get page => AppPageIds.discover;
  @override
  bool operator ==(Object other) => other is MoSubjectRoute && other.item.id == item.id && other.back == back && other.tab == tab;
  @override
  int get hashCode => Object.hash(entry, item.id, back, tab);
  @override
  String toString() => 'MoRoute.subject(${item.id}, back: $back)';
}

class MoLibraryRoute extends MoRoute {
  const MoLibraryRoute(
      {this.subjectId,
      this.unrecognized = false,
      this.remote = false,
      this.folders = false,
      this.folder,
      this.file,
      this.view,
      this.item,
      this.group,
      this.people});

  /// 右栏是人物页或角色页（从右栏的番剧页点进来的）；中栏一行都不高亮。
  final MoPeopleRef? people;

  /// 中栏点了分组名：右栏是这一组的全部（`MoSeriesGroup.key`，比如 `status-3`、`month-2026-10`）。
  final String? group;

  /// 打开的番不在中栏列表里时（从每日放送、「关联」点进来的），先拿来显示的番名和海报；不参与比较。
  final MoBgmCatalogItem? item;

  /// 概览里点「更多」进的右栏整栏页面：每日放送、最近入库。中栏的「概览」照旧选中。
  final MoLibView? view;

  /// 文件夹看法；[folder] 是 null 时右栏是「全部来源」。
  final bool folders;

  /// 文件夹看法里打开的作品文件夹（`moFolderKey`：`kind|id|groupDir`）。
  final String? folder;

  /// 打开 [folder] 以后选中的那个文件（相对来源的路径），滚到看得见；番剧页的「来源目录」用。
  final String? file;

  /// 中栏是文件夹看法：[folders]、打开了文件夹，或者「未识别的文件」（文件夹看法加「只看有未识别文件的」）。
  bool get folderView => folders || folder != null || unrecognized;

  /// 媒体库里打开的番（右栏是番剧详情页）；都没有是概览。
  final int? subjectId;

  /// 「未识别的文件」：文件夹看法、打开「只看有未识别文件的」。
  final bool unrecognized;

  /// 右栏是远程媒体库（底座原来的媒体库页：Jellyfin、Emby、弹弹play 远程库）。
  final bool remote;

  /// 右栏是概览。
  bool get overview => subjectId == null && !unrecognized && !remote && !folderView && group == null && people == null;
  @override
  String get entry => AppPageIds.mediaLibrary;
  @override
  bool operator ==(Object other) =>
      other is MoLibraryRoute &&
      other.subjectId == subjectId &&
      other.unrecognized == unrecognized &&
      other.remote == remote &&
      other.folders == folders &&
      other.folder == folder &&
      other.file == file &&
      other.view == view &&
      other.group == group &&
      other.people == people;
  @override
  int get hashCode => Object.hash(entry, subjectId, unrecognized, remote, folders, folder, file, view, group, people);
  @override
  String toString() =>
      'MoRoute.library(subjectId: $subjectId, unrecognized: $unrecognized, remote: $remote, folders: $folders, folder: $folder${file == null ? '' : ', file'}${view == null ? '' : ', view: ${view!.name}'}${group == null ? '' : ', group: $group'}${people == null ? '' : ', people: $people'})';
}

/// 番剧详情页的页签：剧集、片源、角色（有角色资料才有）；窗口窄时有关联的番多一个「关联」。
enum MoSeriesTab { episodes, sources, characters, related }

/// 概览的「更多」进的整栏页面。
enum MoLibView { airing, recent }

/// 下载页右栏显示的那一项（中栏的任务四行、订阅、订阅源、记录）。
enum MoDlView { all, downloading, seeding, error, subscriptions, feeds, records }

class MoDownloadsRoute extends MoRoute {
  const MoDownloadsRoute(
      {this.view = MoDlView.all, this.addFeed = false, this.subjectId, this.subjectName = '', this.task, this.undecided = false});

  /// 右栏显示的那一项。
  final MoDlView view;

  /// 打开「添加订阅源」（番剧页版本表的「没有找到想要的版本」）。
  final bool addFeed;

  /// 任务只列这部番的（番剧页的「下载任务」「查看」）。
  final int? subjectId;

  /// [subjectId] 那部番的番名，写在筛选片上；不参与比较。
  final String subjectName;

  /// 打开这个任务的详情，滚到看得见。
  final String? task;

  /// 还没读出有没有订阅，先停在「全部订阅」；读完一条都没有时换到「全部任务」。不参与比较。
  final bool undecided;
  @override
  String get entry => AppPageIds.torrent;
  @override
  bool operator ==(Object other) =>
      other is MoDownloadsRoute &&
      other.view == view &&
      other.addFeed == addFeed &&
      other.subjectId == subjectId &&
      other.task == task;
  @override
  int get hashCode => Object.hash(entry, view, addFeed, subjectId, task);
  @override
  String toString() =>
      'MoRoute.downloads(view: ${view.name}, addFeed: $addFeed${subjectId == null ? '' : ', subjectId: $subjectId'}${task == null ? '' : ', task: $task'})';
}

class MoSettingsRoute extends MoRoute {
  const MoSettingsRoute({this.pageId});

  /// 设置的分类（`MoSettingsPageIds`）；null 是上次看的那一类。
  final String? pageId;
  @override
  String get entry => MoRoute.settingsEntry;
  @override
  bool operator ==(Object other) => other is MoSettingsRoute && other.pageId == pageId;
  @override
  int get hashCode => Object.hash(entry, pageId);
  @override
  String toString() => 'MoRoute.settings(pageId: $pageId)';
}

class MoAccountRoute extends MoRoute {
  const MoAccountRoute();
  @override
  String get entry => AppPageIds.account;
  @override
  bool operator ==(Object other) => other is MoAccountRoute;
  @override
  int get hashCode => entry.hashCode;
  @override
  String toString() => 'MoRoute.account()';
}

/// 底座的其余页面（视频页、WebDAV 等），只按页面 id。
class MoPageRoute extends MoRoute {
  const MoPageRoute(this.pageId);
  final String pageId;
  @override
  String get entry => pageId;
  @override
  bool operator ==(Object other) => other is MoPageRoute && other.pageId == pageId;
  @override
  int get hashCode => pageId.hashCode;
  @override
  String toString() => 'MoRoute.page($pageId)';
}

/// 外框的导航：当前路由、后退和前进。外框持有一个，用 [MoNavScope] 往下传。
///
/// [go] 记一次历史再交给外框去显示（[onApply]）；别处切了页（比如开始播放、底座设了 `TabController`）
/// 用 [visit] 只记历史、不再去显示。
class MoNav extends ChangeNotifier {
  MoNav({MoRoute initial = const MoRoute.home()}) : _current = initial;

  MoRoute _current;
  final List<MoRoute> _back = <MoRoute>[];
  final List<MoRoute> _forward = <MoRoute>[];

  /// 外框装上：把路由显示出来（切入口、把对象交给页面）。
  void Function(MoRoute route)? onApply;

  MoRoute get current => _current;
  bool get canGoBack => _back.isNotEmpty;
  bool get canGoForward => _forward.isNotEmpty;

  @visibleForTesting
  List<MoRoute> get backStack => List.unmodifiable(_back);

  void _push(MoRoute route) {
    if (route == _current) return;
    if (_back.isEmpty || _back.last != _current) _back.add(_current);
    _forward.clear();
    _current = route;
  }

  /// 去 [route]：记历史、显示。去的就是当前路由时只再显示一次（比如再次打开同一部番）。
  void go(MoRoute route) {
    _push(route);
    onApply?.call(route);
    notifyListeners();
  }

  /// 已经显示了 [route]（不是经 [go] 去的）：只记历史。
  void visit(MoRoute route) {
    if (route == _current) return;
    _push(route);
    notifyListeners();
  }

  /// 当前路由换成 [route]，不记历史（同一个入口里换了对象、但不该算一步，比如关掉了番剧页）。
  void replace(MoRoute route) {
    if (route == _current) return;
    _current = route;
    notifyListeners();
  }

  void back() {
    if (_back.isEmpty) return;
    _forward.add(_current);
    _current = _back.removeLast();
    onApply?.call(_current);
    notifyListeners();
  }

  void forward() {
    if (_forward.isEmpty) return;
    _back.add(_current);
    _current = _forward.removeLast();
    onApply?.call(_current);
    notifyListeners();
  }

  /// 页面清单变了（比如关掉了下载模块）时，去掉已经不存在的入口。
  void retainEntries(Set<String> entries) {
    _back.removeWhere((r) => !entries.contains(r.entry));
    _forward.removeWhere((r) => !entries.contains(r.entry));
    notifyListeners();
  }

  static MoNav? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<MoNavScope>()?.notifier;

  static MoNav of(BuildContext context) {
    final nav = maybeOf(context);
    assert(nav != null, '外框外面没有 MoNav');
    return nav!;
  }
}

/// 把外框的 [MoNav] 传给页面：`MoNav.of(context).go(MoRoute.downloads(view: …))`。
class MoNavScope extends InheritedNotifier<MoNav> {
  const MoNavScope({super.key, required MoNav nav, required super.child}) : super(notifier: nav);
}
