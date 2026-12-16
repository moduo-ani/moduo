import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

/// 蜜柑计划的页面解析。纯 Dart，按 DOM 的类名和 id 取，不用正则拆 HTML。
///
/// **防改版**：每种页面有几处「必须有」的锚点。HTTP 200 但锚点缺了，抛 [MoMikanFormatChanged]，
/// 不返回空结果。番剧不存在（蜜柑自己的 404 页、跳回首页）抛 [MoMikanNotFound]。

/// 页面格式变了：认不出来（[page] 是哪种页面，[detail] 是缺了什么，只进日志）。
class MoMikanFormatChanged implements Exception {
  const MoMikanFormatChanged(this.page, this.detail);
  final String page;
  final String detail;
  @override
  String toString() => 'MoMikanFormatChanged($page: $detail)';
}

/// 蜜柑上没有这一页（番剧 id 不存在）。
class MoMikanNotFound implements Exception {
  const MoMikanNotFound();
  @override
  String toString() => 'MoMikanNotFound';
}

/// 一条发布（番剧页表格里的一行）。
class MoMikanRow {
  const MoMikanRow({
    required this.title,
    required this.infoHash,
    this.magnet,
    this.torrentPath,
    this.sizeText = '',
    this.size,
    this.published,
    this.site,
  });

  final String title;

  /// 40 位小写十六进制。别的资源站的发布没有 infohash 时（ACG.RIP）是 `<站>:` 开头的代替键，只用来认这一行。
  final String infoHash;

  /// 来自哪个资源站（`dmhy`、`acgrip`）；蜜柑的是 null。这时 [torrentPath] 是完整地址。
  final String? site;
  final String? magnet;

  /// `/Download/20261114/<hash>.torrent`（相对地址，拼蜜柑的域名）。
  final String? torrentPath;
  final String sizeText;
  final int? size;

  /// 蜜柑写的是北京时间、不带时区，这里换成 UTC。
  final DateTime? published;

  Map<String, Object?> toJson() => {
        'title': title,
        'hash': infoHash,
        if (magnet != null) 'magnet': magnet,
        if (torrentPath != null) 'torrent': torrentPath,
        'sizeText': sizeText,
        if (size != null) 'size': size,
        if (published != null) 'published': published!.toIso8601String(),
        if (site != null) 'site': site,
      };

  static MoMikanRow fromJson(Map<String, Object?> j) => MoMikanRow(
        title: j['title']! as String,
        infoHash: j['hash']! as String,
        magnet: j['magnet'] as String?,
        torrentPath: j['torrent'] as String?,
        sizeText: (j['sizeText'] as String?) ?? '',
        size: (j['size'] as num?)?.toInt(),
        published: j['published'] == null ? null : DateTime.tryParse(j['published']! as String),
        site: j['site'] as String?,
      );
}

/// 番剧页里的一个字幕组。
class MoMikanGroup {
  const MoMikanGroup({required this.id, required this.name, this.rows = const [], this.hasMore = false, this.updated = ''});

  /// 蜜柑的 subgroupid（RSS 里的那个）。
  final int id;
  final String name;
  final List<MoMikanRow> rows;

  /// 表格只显示了一部分（有「显示更多」），全部要再取 `ExpandEpisodeTable`。
  final bool hasMore;

  /// 左栏写的最近更新日期（原样）。
  final String updated;

  MoMikanGroup withRows(List<MoMikanRow> rows, {bool? hasMore}) =>
      MoMikanGroup(id: id, name: name, rows: rows, hasMore: hasMore ?? this.hasMore, updated: updated);

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'more': hasMore, 'updated': updated, 'rows': [for (final r in rows) r.toJson()]};

  static MoMikanGroup fromJson(Map<String, Object?> j) => MoMikanGroup(
        id: (j['id']! as num).toInt(),
        name: j['name']! as String,
        hasMore: j['more'] == true,
        updated: (j['updated'] as String?) ?? '',
        rows: [for (final r in (j['rows'] as List? ?? const [])) MoMikanRow.fromJson((r as Map).cast<String, Object?>())],
      );
}

/// 番剧页。
class MoMikanBangumi {
  const MoMikanBangumi({required this.id, required this.title, this.bgmId, this.groups = const []});
  final int id;
  final String title;

  /// 页面里「Bangumi番组计划链接」的条目 id。
  final int? bgmId;
  final List<MoMikanGroup> groups;

  Map<String, Object?> toJson() => {'id': id, 'title': title, if (bgmId != null) 'bgm': bgmId, 'groups': [for (final g in groups) g.toJson()]};

  static MoMikanBangumi fromJson(Map<String, Object?> j) => MoMikanBangumi(
        id: (j['id']! as num).toInt(),
        title: j['title']! as String,
        bgmId: (j['bgm'] as num?)?.toInt(),
        groups: [for (final g in (j['groups'] as List? ?? const [])) MoMikanGroup.fromJson((g as Map).cast<String, Object?>())],
      );
}

/// 搜索页顶部的番剧卡片。
class MoMikanSearchHit {
  const MoMikanSearchHit(this.id, this.title);
  final int id;
  final String title;
}

final _hash40 = RegExp(r'btih:([0-9a-fA-F]{40})');
final _torrentPath = RegExp(r'^/Download/\d{8}/([0-9a-fA-F]{40})\.torrent$');

abstract final class MoMikanParser {
  static bool _isNotFoundPage(Document doc) {
    final title = doc.querySelector('title')?.text.trim() ?? '';
    // 蜜柑自己的 404 页和跳回首页：标题是「蜜柑计划 - Mikan Project」，没有番剧的标题块。
    return doc.querySelector('.bangumi-title') == null && title.startsWith('蜜柑计划');
  }

  /// 番剧页 `/Home/Bangumi/{id}`。
  static MoMikanBangumi bangumiPage(int id, String body) {
    final doc = html.parse(body);
    if (_isNotFoundPage(doc)) throw const MoMikanNotFound();
    final titleEl = doc.querySelector('.bangumi-title');
    if (titleEl == null) throw const MoMikanFormatChanged('bangumi', '没有 .bangumi-title');
    final infos = doc.querySelectorAll('.bangumi-info');
    if (infos.isEmpty) throw const MoMikanFormatChanged('bangumi', '没有 .bangumi-info');
    int? bgm;
    for (final a in doc.querySelectorAll('.bangumi-info a')) {
      final m = RegExp(r'bgm\.tv/subject/(\d+)').firstMatch(a.attributes['href'] ?? '');
      if (m != null) bgm = int.parse(m[1]!);
    }
    final nav = doc.querySelector('.leftbar-nav');
    if (nav == null) throw const MoMikanFormatChanged('bangumi', '没有字幕组列表 .leftbar-nav');
    final names = <int, ({String name, String updated})>{};
    for (final li in nav.querySelectorAll('.leftbar-item')) {
      final a = li.querySelector('a.subgroup-name');
      final anchor = a?.attributes['data-anchor'] ?? '';
      final gid = int.tryParse(anchor.replaceFirst('#', ''));
      if (a == null || gid == null) throw const MoMikanFormatChanged('bangumi', '字幕组列表里认不出组 id');
      names[gid] = (name: a.text.trim(), updated: li.querySelector('.date')?.text.trim() ?? '');
    }
    final groups = <MoMikanGroup>[];
    for (final block in doc.querySelectorAll('div.subgroup-text')) {
      final gid = int.tryParse(block.id);
      if (gid == null) throw const MoMikanFormatChanged('bangumi', '字幕组块没有数字 id');
      // 表格紧跟在组标题块后面（`.episode-table` 里），「显示更多」在表格后面。
      final table = _nextEpisodeTable(block);
      if (table == null) throw MoMikanFormatChanged('bangumi', '字幕组 $gid 后面没有表格');
      final rows = _rows(table, 'bangumi');
      final more = _hasExpandAfter(table, gid);
      final n = names[gid];
      groups.add(MoMikanGroup(id: gid, name: n?.name ?? block.querySelector('a')?.text.trim() ?? '$gid', rows: rows, hasMore: more, updated: n?.updated ?? ''));
    }
    if (names.isNotEmpty && groups.isEmpty) throw const MoMikanFormatChanged('bangumi', '左栏有组、正文没有字幕组块');
    return MoMikanBangumi(id: id, title: titleEl.text.trim(), bgmId: bgm, groups: groups);
  }

  /// `ExpandEpisodeTable` 的片段：只有一张表。
  static List<MoMikanRow> expandTable(String body) {
    final doc = html.parse(body);
    final table = doc.querySelector('table');
    if (table == null) throw const MoMikanFormatChanged('expand', '没有表格');
    return _rows(table, 'expand');
  }

  /// 搜索页顶部的番剧卡片；没有命中时是空列表（页面本身要认得出来）。
  static List<MoMikanSearchHit> search(String body) {
    final doc = html.parse(body);
    final list = doc.querySelector('ul.an-ul');
    final hits = <MoMikanSearchHit>[];
    if (list != null) {
      for (final a in list.querySelectorAll('a[href^="/Home/Bangumi/"]')) {
        final id = int.tryParse((a.attributes['href'] ?? '').split('/').last);
        if (id == null) continue;
        final title = a.querySelector('.an-text')?.attributes['title'] ?? a.querySelector('.an-text')?.text.trim() ?? '';
        if (!hits.any((h) => h.id == id)) hits.add(MoMikanSearchHit(id, title));
      }
      return hits;
    }
    // 没有命中时也没有卡片列表：认搜索框在不在，确定这是搜索页而不是别的东西。
    if (doc.querySelector('input[name="searchstr"]') == null && doc.querySelector('#header-search') == null) {
      throw const MoMikanFormatChanged('search', '没有番剧卡片列表，也不像搜索页');
    }
    return hits;
  }

  static Element? _nextEpisodeTable(Element block) {
    Element? e = block.nextElementSibling;
    var guard = 0;
    while (e != null && guard++ < 6) {
      if (e.classes.contains('subgroup-text')) return null;
      final t = e.localName == 'table' ? e : e.querySelector('table');
      if (t != null) return t;
      e = e.nextElementSibling;
    }
    return null;
  }

  static bool _hasExpandAfter(Element table, int gid) {
    Element? e = table.parent?.classes.contains('episode-table') == true ? table.parent!.nextElementSibling : table.nextElementSibling;
    var guard = 0;
    while (e != null && guard++ < 4) {
      if (e.classes.contains('subgroup-text')) return false;
      if (e.classes.contains('js-expand-episode') || e.querySelector('.js-expand-episode') != null) return true;
      e = e.nextElementSibling;
    }
    return false;
  }

  static List<MoMikanRow> _rows(Element table, String page) {
    final trs = table.querySelectorAll('tbody tr');
    final rows = <MoMikanRow>[];
    var bad = 0;
    for (final tr in trs) {
      final row = _row(tr);
      if (row == null) {
        bad++;
      } else {
        rows.add(row);
      }
    }
    // 坏行超过一半：多半是表格结构变了。
    if (trs.isNotEmpty && bad * 2 > trs.length) throw MoMikanFormatChanged(page, '$bad / ${trs.length} 行认不出');
    return rows;
  }

  static MoMikanRow? _row(Element tr) {
    final titleA = tr.querySelector('a.magnet-link-wrap');
    final title = titleA?.text.trim() ?? '';
    final magnet = tr.querySelector('[data-magnet]')?.attributes['data-magnet'] ??
        tr.querySelector('[data-clipboard-text^="magnet:"]')?.attributes['data-clipboard-text'];
    String? torrent;
    for (final a in tr.querySelectorAll('a[href^="/Download/"]')) {
      torrent = a.attributes['href'];
    }
    final fromMagnet = magnet == null ? null : _hash40.firstMatch(magnet)?[1];
    final fromTorrent = torrent == null ? null : _torrentPath.firstMatch(torrent)?[1];
    final hash = (fromMagnet ?? fromTorrent)?.toLowerCase();
    if (title.isEmpty || hash == null) return null;
    final tds = tr.querySelectorAll('td');
    String sizeText = '';
    DateTime? published;
    for (final td in tds) {
      final t = td.text.trim();
      if (sizeText.isEmpty && RegExp(r'^[\d.]+\s*(B|KB|MB|GB|TB)$', caseSensitive: false).hasMatch(t)) sizeText = t;
      final d = RegExp(r'^(\d{4})/(\d{2})/(\d{2}) (\d{2}):(\d{2})$').firstMatch(t);
      if (published == null && d != null) {
        // 北京时间 → UTC。
        published = DateTime.utc(int.parse(d[1]!), int.parse(d[2]!), int.parse(d[3]!), int.parse(d[4]!), int.parse(d[5]!))
            .subtract(const Duration(hours: 8));
      }
    }
    return MoMikanRow(
      title: title,
      infoHash: hash,
      magnet: magnet,
      torrentPath: fromTorrent != null ? torrent : null,
      sizeText: sizeText,
      size: _bytes(sizeText),
      published: published,
    );
  }

  static int? _bytes(String text) {
    final m = RegExp(r'^([\d.]+)\s*(B|KB|MB|GB|TB)$', caseSensitive: false).firstMatch(text.trim());
    if (m == null) return null;
    final v = double.tryParse(m[1]!);
    if (v == null) return null;
    const units = {'B': 1, 'KB': 1024, 'MB': 1024 * 1024, 'GB': 1024 * 1024 * 1024, 'TB': 1024 * 1024 * 1024 * 1024};
    return (v * units[m[2]!.toUpperCase()]!).round();
  }
}
