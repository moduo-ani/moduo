import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:xml/xml.dart';

/// 订阅源里的一条。
///
/// [magnet]、[torrentUrl] 可能带用户在资源站的私人密钥：粘贴的订阅源的只在内存里，加任务那一下交给
/// qBittorrent，不写数据库。公开站点的订阅源（从番剧页建的）才存一份在本机。都不写日志。
class MoFeedItem {
  const MoFeedItem({
    required this.title,
    this.guid,
    this.link,
    this.magnet,
    this.torrentUrl,
    this.infoHash,
    this.size,
    this.published,
    this.category,
  });

  final String title;
  final String? guid;

  /// RSS 的 `<category>`（第一个）：花园写「動畫」「音樂」「漫畫」这些（用来挡掉不是视频的）。
  final String? category;
  final String? link;

  /// 磁链（`magnet:?xt=urn:btih:…`）。
  final String? magnet;

  /// http(s) 种子地址。
  final String? torrentUrl;

  /// 小写的 btih（40 位十六进制，或磁链里给的 32 位 base32）。
  final String? infoHash;

  /// 字节；订阅源没给时 null。
  final int? size;
  final DateTime? published;

  /// 交给 qBittorrent 的地址：磁链优先，其次种子地址。都没有时这一条不能下。
  String? get downloadUrl => magnet ?? torrentUrl;

  Map<String, Object?> toJson() => {
        'title': title,
        if (guid != null) 'guid': guid,
        if (link != null) 'link': link,
        if (magnet != null) 'magnet': magnet,
        if (torrentUrl != null) 'torrent': torrentUrl,
        if (infoHash != null) 'hash': infoHash,
        if (size != null) 'size': size,
        if (published != null) 'at': published!.toIso8601String(),
        if (category != null) 'category': category,
      };

  static MoFeedItem fromJson(Map<String, Object?> j) => MoFeedItem(
        title: j['title']! as String,
        guid: j['guid'] as String?,
        link: j['link'] as String?,
        magnet: j['magnet'] as String?,
        torrentUrl: j['torrent'] as String?,
        infoHash: j['hash'] as String?,
        size: j['size'] as int?,
        published: DateTime.tryParse(j['at'] as String? ?? ''),
        category: j['category'] as String?,
      );

  /// 去重键的 SHA-1（infohash → guid → 种子地址 → 链接 → 标题）。只存哈希，不存原文
  /// （原文可能带密钥）。
  String get keyHash {
    final raw = infoHash != null
        ? 'btih:$infoHash'
        : guid != null
            ? 'guid:$guid'
            : torrentUrl != null
                ? 'url:$torrentUrl'
                : link != null
                    ? 'link:$link'
                    : 'title:$title';
    return sha1.convert(utf8.encode(raw)).toString();
  }
}

/// 解析出来的订阅源。
class MoParsedFeed {
  const MoParsedFeed({this.title, required this.items});
  final String? title;
  final List<MoFeedItem> items;
}

/// 不是 RSS / Atom。
class MoFeedFormatException implements Exception {
  const MoFeedFormatException(this.message);
  final String message;
  @override
  String toString() => 'MoFeedFormatException: $message';
}

/// 解析一条时可以补充字段的钩子（各资源站自己的命名空间元素）。
typedef MoFeedItemExtension = void Function(XmlElement element, MoFeedItemBuilder item);

/// 解析一条时先往这里填，最后 [build]。
class MoFeedItemBuilder {
  String title = '';
  String? guid;
  String? link;
  String? magnet;
  String? torrentUrl;
  String? infoHash;
  int? size;
  DateTime? published;
  String? category;

  /// 遇到一个地址：磁链、种子地址还是普通链接，按样子分。
  void offerUrl(String? url, {String? type, bool enclosure = false}) {
    final u = url?.trim();
    if (u == null || u.isEmpty) return;
    if (u.toLowerCase().startsWith('magnet:')) {
      magnet ??= u;
      infoHash ??= moBtihOf(u);
      return;
    }
    final lower = u.toLowerCase();
    if (!(lower.startsWith('http://') || lower.startsWith('https://'))) return;
    // 有的站种子地址里的空格、中文、方括号没转义，交给 qBittorrent 前编码；
    // 已经是 %xx 的不重复编码。
    final Uri parsed;
    try {
      parsed = Uri.parse(u);
    } on FormatException {
      return;
    }
    final normalized = parsed.toString();
    final isTorrent = (type != null && type.toLowerCase().contains('bittorrent')) ||
        parsed.path.toLowerCase().endsWith('.torrent') ||
        enclosure;
    if (isTorrent) {
      torrentUrl ??= normalized;
      infoHash ??= moBtihInUrl(parsed);
    } else {
      link ??= normalized;
    }
  }

  MoFeedItem build() => MoFeedItem(
        title: title.trim(),
        guid: guid,
        link: link,
        magnet: magnet,
        torrentUrl: torrentUrl,
        infoHash: infoHash,
        // 有的站大小填 0 或 1 当占位，拿不准就不显示。
        size: size != null && size! >= 1024 ? size : null,
        published: published,
        category: category,
      );
}

/// 磁链里的 btih，统一成 40 位小写十六进制（32 位 base32 的也转过来）；不是磁链或没有时 null。
String? moBtihOf(String magnet) {
  final m = RegExp(r'xt=urn:btih:([0-9a-zA-Z]{32,40})', caseSensitive: false).firstMatch(magnet);
  final v = m?.group(1);
  return v == null ? null : moNormalizeInfoHash(v);
}

/// infohash 统一成 40 位小写十六进制：40 位 hex 原样小写，32 位 base32 解码。别的写法 null。
String? moNormalizeInfoHash(String text) {
  final t = text.trim();
  if (RegExp(r'^[0-9a-fA-F]{40}$').hasMatch(t)) return t.toLowerCase();
  if (RegExp(r'^[A-Za-z2-7]{32}$').hasMatch(t)) {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
    var bits = 0, value = 0;
    final out = StringBuffer();
    for (final ch in t.toUpperCase().split('')) {
      value = (value << 5) | alphabet.indexOf(ch);
      bits += 5;
      if (bits >= 8) {
        bits -= 8;
        out.write(((value >> bits) & 0xff).toRadixString(16).padLeft(2, '0'));
      }
    }
    return out.toString();
  }
  return null;
}

/// 种子地址里带着的 40 位 infohash：文件名就是它（`…/{hash}.torrent`），或者 `hash=` 参数。
/// 没有时 null。
String? moBtihInUrl(Uri url) {
  final q = url.queryParameters['hash'];
  if (q != null) {
    final h = moNormalizeInfoHash(q);
    if (h != null) return h;
  }
  final last = url.pathSegments.isEmpty ? '' : url.pathSegments.last;
  final m = RegExp(r'^([0-9a-fA-F]{40})(\.torrent)?$').firstMatch(last);
  return m?.group(1)!.toLowerCase();
}

/// 订阅源解析（RSS 2.0、RSS 1.0 和 Atom）。
///
/// 标准部分：RSS 的 `<title>` `<link>` `<guid>` `<pubDate>` `<enclosure>`；Atom 的
/// `<title>` `<id>` `<updated>` / `<published>` `<link rel="enclosure|alternate">`。
/// 磁链在 `<link>`、`<guid>`、`<enclosure>` 里都认。各站额外的元素走 [extensions]；
/// 默认的 [moGenericFeedExtension] 认名字是 `infoHash`、`contentLength`、`size` 的元素
/// （不管命名空间，各站具体写法待核实）。
class MoFeedParser {
  const MoFeedParser({this.extensions = const [moGenericFeedExtension]});

  final List<MoFeedItemExtension> extensions;

  MoParsedFeed parse(String text) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(text);
    } on XmlException catch (e) {
      throw MoFeedFormatException('不是 XML：${e.message}');
    }
    final root = doc.rootElement;
    switch (root.localName.toLowerCase()) {
      case 'rss':
        final channel = _child(root, 'channel');
        if (channel == null) throw const MoFeedFormatException('RSS 里没有 channel');
        return MoParsedFeed(
          title: _text(_child(channel, 'title')),
          items: [for (final e in _children(channel, 'item')) _rssItem(e)],
        );
      case 'rdf':
        final channel = _child(root, 'channel');
        return MoParsedFeed(
          title: channel == null ? null : _text(_child(channel, 'title')),
          items: [for (final e in _children(root, 'item')) _rssItem(e)],
        );
      case 'feed':
        return MoParsedFeed(
          title: _text(_child(root, 'title')),
          items: [for (final e in _children(root, 'entry')) _atomEntry(e)],
        );
      default:
        throw MoFeedFormatException('不认识的根元素 <${root.localName}>');
    }
  }

  MoFeedItem _rssItem(XmlElement e) {
    final b = MoFeedItemBuilder()..title = _text(_child(e, 'title')) ?? '';
    final guid = _text(_child(e, 'guid'));
    b.guid = guid;
    for (final enc in _children(e, 'enclosure')) {
      b.offerUrl(enc.getAttribute('url'), type: enc.getAttribute('type'), enclosure: true);
      final len = int.tryParse(enc.getAttribute('length') ?? '');
      if (len != null && len > 0) b.size ??= len;
    }
    b.offerUrl(_text(_child(e, 'link')));
    if (guid != null && guid.toLowerCase().startsWith('magnet:')) b.offerUrl(guid);
    b.published = moParseFeedDate(_text(_child(e, 'pubDate')) ?? _text(_child(e, 'date')));
    b.category = _text(_child(e, 'category'));
    for (final x in extensions) {
      x(e, b);
    }
    return b.build();
  }

  MoFeedItem _atomEntry(XmlElement e) {
    final b = MoFeedItemBuilder()
      ..title = _text(_child(e, 'title')) ?? ''
      ..guid = _text(_child(e, 'id'));
    for (final l in _children(e, 'link')) {
      final rel = (l.getAttribute('rel') ?? 'alternate').toLowerCase();
      b.offerUrl(l.getAttribute('href'), type: l.getAttribute('type'), enclosure: rel == 'enclosure');
      if (rel == 'enclosure') {
        final len = int.tryParse(l.getAttribute('length') ?? '');
        if (len != null && len > 0) b.size ??= len;
      }
    }
    b.published = moParseFeedDate(_text(_child(e, 'published')) ?? _text(_child(e, 'updated')));
    for (final x in extensions) {
      x(e, b);
    }
    return b.build();
  }

  static XmlElement? _child(XmlElement e, String name) {
    for (final c in e.childElements) {
      if (c.localName.toLowerCase() == name.toLowerCase()) return c;
    }
    return null;
  }

  static Iterable<XmlElement> _children(XmlElement e, String name) =>
      e.childElements.where((c) => c.localName.toLowerCase() == name.toLowerCase());

  static String? _text(XmlElement? e) {
    final t = e?.innerText.trim();
    return t == null || t.isEmpty ? null : t;
  }
}

/// 默认的扩展：不管命名空间，认 `infoHash`、`contentLength`、`size`（数字或「1.2 GiB」）。
///
/// 也看名为 `torrent` 的子元素里面一层（有的站把 `contentLength`、`pubDate` 放在一个带默认
/// 命名空间的 `<torrent>` 里，`pubDate` 是不带时区的 ISO 时间，实际是 UTC+8）。
void moGenericFeedExtension(XmlElement element, MoFeedItemBuilder item) {
  void scan(XmlElement parent, {required bool nested}) {
    for (final c in parent.childElements) {
      final name = c.localName.toLowerCase();
      if (!nested && name == 'torrent' && c.childElements.isNotEmpty) {
        scan(c, nested: true);
        continue;
      }
      final text = c.innerText.trim();
      if (text.isEmpty) continue;
      if (name == 'infohash') {
        item.infoHash ??= moNormalizeInfoHash(text);
      } else if (name == 'contentlength' || name == 'size') {
        item.size ??= moParseHumanSize(text);
      } else if (name == 'magneturi' || name == 'magnet') {
        item.offerUrl(text);
      } else if (nested && name == 'pubdate' && item.published == null) {
        item.published = moParseFeedDate(text, assumeOffset: c.namespaceUri == moFeedUtc8Namespace ? 8 : null);
      }
    }
  }

  scan(element, nested: false);
}

/// 这个命名空间里不带时区的时间是 UTC+8。
const moFeedUtc8Namespace = 'https://mikanani.me/0.1/';

/// 「123456」「1.2 GiB」「700MB」「1,024 KB」这样的大小，按 1024 进位。认不出时 null。
int? moParseHumanSize(String text) {
  final t = text.replaceAll(',', '').trim();
  final plain = int.tryParse(t);
  if (plain != null) return plain;
  final m = RegExp(r'^([0-9]+(?:\.[0-9]+)?)\s*([KMGT]?)i?B$', caseSensitive: false).firstMatch(t);
  if (m == null) return null;
  final n = double.parse(m.group(1)!);
  final unit = m.group(2)!.toUpperCase();
  const pow = {'': 0, 'K': 1, 'M': 2, 'G': 3, 'T': 4};
  var v = n;
  for (var i = 0; i < pow[unit]!; i++) {
    v *= 1024;
  }
  return v.round();
}

const _months = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
  'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
};

/// RSS 的 RFC 822 时间（`Sat, 14 Nov 2026 08:30:00 +0800`、`… GMT`）或 Atom 的 ISO 8601。
/// 认不出时 null（这一条照样留着，只是没有时间）。结果是 UTC。不带时区的 ISO 时间按
/// [assumeOffset]（小时）算，没给时当本地时间。
DateTime? moParseFeedDate(String? text, {int? assumeOffset}) {
  if (text == null) return null;
  final t = text.trim();
  final m = RegExp(
    r'(\d{1,2})\s+([A-Za-z]{3})[A-Za-z]*\s+(\d{2,4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([+-]\d{4}|[A-Za-z]{1,5})?',
  ).firstMatch(t);
  if (m != null) {
    final month = _months[m.group(2)!.toLowerCase()];
    if (month != null) {
      var year = int.parse(m.group(3)!);
      if (year < 100) year += 2000;
      final utc = DateTime.utc(year, month, int.parse(m.group(1)!), int.parse(m.group(4)!), int.parse(m.group(5)!),
          int.tryParse(m.group(6) ?? '') ?? 0);
      final zone = m.group(7);
      var offset = Duration.zero;
      if (zone != null && (zone.startsWith('+') || zone.startsWith('-'))) {
        final sign = zone.startsWith('-') ? -1 : 1;
        offset = Duration(hours: int.parse(zone.substring(1, 3)), minutes: int.parse(zone.substring(3, 5))) * sign;
      } else if (zone != null) {
        const zones = {'EST': -5, 'EDT': -4, 'CST': -6, 'CDT': -5, 'MST': -7, 'MDT': -6, 'PST': -8, 'PDT': -7, 'JST': 9};
        final h = zones[zone.toUpperCase()];
        if (h != null) offset = Duration(hours: h);
      }
      return utc.subtract(offset);
    }
  }
  final iso = DateTime.tryParse(t);
  if (iso == null) return null;
  final hasZone = RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(t);
  if (!hasZone && assumeOffset != null) {
    return DateTime.utc(iso.year, iso.month, iso.day, iso.hour, iso.minute, iso.second, iso.millisecond, iso.microsecond)
        .subtract(Duration(hours: assumeOffset));
  }
  return iso.toUtc();
}
