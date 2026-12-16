import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 蜜柑以外的两个资源站。都没有按番、按字幕组的页面，
/// 只有标题；番剧页和订阅都用站内的搜索 RSS（两个站的 RSS 摩多本来就认）。
enum MoReleaseSite {
  /// 动漫花园：`/topics/rss/rss.xml?keyword=`，只回匹配的条目（取样 54 条）；条目里是磁链（base32 btih），
  /// 没有字幕组字段，`author` 是发布账号。
  dmhy(
    label: '动漫花园',
    id: 'dmhy',
    defaultHost: 'share.dmhy.org',
    testEnv: 'MODUO_TEST_DMHY_BASE',
  ),

  /// ACG.RIP：动画分类的搜索 `/1.xml?term=`，翻页 `/1/page/N.xml?term=`（各核实过一次：认关键词、只出动画分类，
  /// 原声、画册进不来，第 2 页和第 1 页不重复），每页 30 条。条目里是种子地址，没有 infohash、没有字幕组字段。
  acgrip(
    label: 'ACG.RIP',
    id: 'acgrip',
    defaultHost: 'acg.rip',
    testEnv: 'MODUO_TEST_ACGRIP_BASE',
  );

  const MoReleaseSite({required this.label, required this.id, required this.defaultHost, required this.testEnv});

  /// 界面上的名字。
  final String label;

  /// 订阅源 `origin`（`site:<id>`）、`siteKey`、缓存键里用的短名。
  final String id;
  final String defaultHost;

  /// 测试钩子的环境变量（只在测试配置下认，见 [MoReleaseSiteSettings.testBase]）。
  final String testEnv;

  /// 站点订阅源的 `origin`。
  String get origin => 'site:$id';

  /// 一页最多几条，满了算可能还有下一页（花园一次全给、不翻页）。
  int? get pageSize => this == acgrip ? 30 : null;

  /// 搜索 RSS 的路径和查询（不含主机）。
  String searchPath(String keyword, {int page = 1}) {
    final k = Uri.encodeQueryComponent(keyword.trim());
    switch (this) {
      case dmhy:
        return '/topics/rss/rss.xml?keyword=$k';
      case acgrip:
        return page <= 1 ? '/1.xml?term=$k' : '/1/page/$page.xml?term=$k';
    }
  }

  /// 这个分类是不是动画视频：花园的搜索不分分类，`音樂` `漫畫` `遊戲` 这些不要；ACG.RIP 搜的就是动画分类。
  /// 没有分类字段时算是（宁可交给名字去筛）。
  bool videoCategory(String? category) {
    if (this != dmhy || category == null || category.trim().isEmpty) return true;
    return const {'動畫', '动画', '季度全集'}.contains(category.trim());
  }

  /// 站点订阅源的键：这个站 × 这个关键词（同一部番、同一个站的几条订阅共用一个订阅源）。
  String siteKeyOf(String keyword) => '$id:kw:${moSiteKeyword(keyword)}';

  static MoReleaseSite? byOrigin(String? origin) {
    for (final s in values) {
      if (s.origin == origin) return s;
    }
    return null;
  }
}

/// 关键词的写法：去掉首尾空白、中间的空白并成一个。
String moSiteKeyword(String keyword) => keyword.trim().replaceAll(RegExp(r'\s+'), ' ');

/// 两个站的地址（设置 → 网络，照「蜜柑计划地址」：默认地址或自填的域名，只用 https）。两个站都没有查到站方的
/// 大陆镜像，所以只有默认和自定义。改了以后番剧页的搜索、种子地址和站点订阅源都跟着走（每次请求时读 [hostOf]）。
abstract final class MoReleaseSiteSettings {
  static String hostKey(MoReleaseSite site) => 'moduo_${site.id}_host';

  static final Map<MoReleaseSite, String> _hosts = {};

  /// 设置页听它（改了地址时刷新）。
  static final ValueNotifier<int> changes = ValueNotifier(0);

  static String hostOf(MoReleaseSite site) => _hosts[site] ?? site.defaultHost;

  /// 「版本来源」开关（设置 › 找番）：默认开。关着的站番剧页不去搜。
  static String enabledKey(MoReleaseSite site) => 'moduo_${site.id}_on';
  static final Map<MoReleaseSite, bool> _enabled = {};
  static bool enabled(MoReleaseSite site) => _enabled[site] ?? true;

  static Future<void> setEnabled(MoReleaseSite site, bool on) async {
    final p = await SharedPreferences.getInstance();
    if (on) {
      await p.remove(enabledKey(site));
    } else {
      await p.setBool(enabledKey(site), false);
    }
    _enabled[site] = on;
    changes.value++;
  }

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    for (final s in MoReleaseSite.values) {
      final v = MoMikanSettings.parse(p.getString(hostKey(s)) ?? '');
      _hosts[s] = v ?? s.defaultHost;
      _enabled[s] = p.getBool(enabledKey(s)) ?? true;
    }
    changes.value++;
  }

  /// 存地址（主机名，也可以写 `https://主机/`）。认不出时不存，返回 false。和默认一样时删掉这一项。
  static Future<bool> save(MoReleaseSite site, String hostOrUrl) async {
    final h = MoMikanSettings.parse(hostOrUrl);
    if (h == null) return false;
    final p = await SharedPreferences.getInstance();
    if (h == site.defaultHost) {
      await p.remove(hostKey(site));
    } else {
      await p.setString(hostKey(site), h);
    }
    _hosts[site] = h;
    changes.value++;
    return true;
  }

  /// 测试钩子：测试配置（设了 MODUO_PROFILE）下 `MODUO_TEST_DMHY_BASE` / `MODUO_TEST_ACGRIP_BASE`
  /// 是 `http://127.0.0.1:端口` 时，这个站的所有请求（搜索、种子、订阅的 RSS）都发到这里。正式配置里不认。
  static Uri? testBase(MoReleaseSite site) {
    if (kIsWeb) return null;
    final env = Platform.environment;
    final v = env[site.testEnv] ?? '';
    if (v.isEmpty || (env['MODUO_PROFILE'] ?? '').isEmpty) return null;
    return Uri.tryParse(v.endsWith('/') ? v.substring(0, v.length - 1) : v);
  }

  @visibleForTesting
  static void debugSetEnabled(MoReleaseSite site, bool? on) {
    if (on == null) {
      _enabled.remove(site);
    } else {
      _enabled[site] = on;
    }
  }

  @visibleForTesting
  static void debugSetHost(MoReleaseSite site, String? host) {
    if (host == null) {
      _hosts.remove(site);
    } else {
      _hosts[site] = host;
    }
    changes.value++;
  }
}
