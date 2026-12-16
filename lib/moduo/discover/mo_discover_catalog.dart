import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_page.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/settings/mo_settings_network.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/settings/unified_settings_entries.dart';

/// 番剧目录一个列表的状态（分类浏览、首页的每日放送和搜索结果各一个）。
class MoCatalogList {
  List<MoBgmCatalogItem> items = const [];
  int total = 0;
  int page = 0;
  bool loading = false;
  bool loaded = false;
  Object? error;
  DateTime? fetchedAt;
  final ScrollController scroll = ScrollController();

  /// 收下一次结果：出错且没新内容时留着原来的（旧内容加横幅）。
  void apply(MoDiscoverResult r, int page, bool more) {
    loading = false;
    loaded = true;
    error = r.error;
    if (r.error != null && r.items.isEmpty && more) return;
    if (r.items.isNotEmpty || r.error == null) {
      items = more ? [...items, ...r.items.where((i) => !items.any((x) => x.id == i.id))] : r.items;
      total = r.total;
      this.page = page;
    }
    fetchedAt = r.fetchedAt ?? fetchedAt;
  }

  void reset() {
    items = const [];
    total = 0;
    page = 0;
    loaded = false;
    error = null;
  }

  void dispose() => scroll.dispose();
}

/// 番剧目录几处共用的样子：卡片格子的列数、出错的写法、空状态、横幅、骨架。
abstract final class MoCatalogUi {
  /// 卡片之间的空（横向）。
  static const double gap = MoSpace.s7;

  /// 卡片最窄 144。
  static int columns(double width) => ((width + gap) / (144 + gap)).floor().clamp(1, 1000);

  static double cardWidth(double width) {
    final cols = columns(width);
    return (width - gap * (cols - 1)) / cols;
  }

  /// 番剧资料来源的主机（「连不上 api.bgm.tv」）。
  static String host() {
    try {
      return MoNet.instance.bangumiEndpoint.api.host;
    } catch (_) {
      return 'api.bgm.tv';
    }
  }

  /// 摩多服务的地址全部连不上（限流不算，照旧写「请求过于频繁」）。
  static bool moduoDown(Object e) => e is MoBangumiUnavailable && e.moduo;

  static bool connectivity(Object e) => moduoDown(e) || e is MoBangumiUnavailable && e.connectivity;

  static String errorText(Object e, MoDiscover d) {
    if (e is MoBangumiHttpError) return MoDiscoverText.httpError(e.status);
    if (moduoDown(e)) return MoDiscoverText.moduoUnreachable;
    if (e is MoBangumiUnavailable) {
      if (e.connectivity) return MoDiscoverText.unreachable(host());
      final m = RegExp(r'HTTP (\d+)').firstMatch(e.reason);
      if (m != null && m[1] != '429') return MoDiscoverText.httpError(int.parse(m[1]!));
      return MoDiscoverText.tooFast(d.retryMinutes());
    }
    return MoDiscoverText.unreachable(host());
  }

  static void openNetworkSettings(VoidCallback? f) {
    if (f != null) {
      f();
    } else {
      MoSettingsRouter.open(UnifiedSettingEntryIds.network);
    }
  }

  /// 没有内容又出错时的原地空状态：「连不上 主机」「可能需要代理」，「重试」「网络设置」。
  static Widget errorEmpty(BuildContext context, Object e, MoDiscover d,
      {required VoidCallback retry, VoidCallback? onNetworkSettings, Key key = const ValueKey('mo-disc-error')}) {
    final c = context.mo;
    final moduo = moduoDown(e);
    final conn = connectivity(e);
    return Center(
      key: key,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.cloud_off_outlined, size: 40, color: c.textTertiary),
        const SizedBox(height: MoSpace.s6),
        Text(
            moduo
                ? MoDiscoverText.moduoUnreachableTitle
                : conn
                    ? MoDiscoverText.unreachableTitle(host())
                    : errorText(e, d),
            style: MoText.title.copyWith(color: c.textPrimary)),
        if (conn) ...[
          const SizedBox(height: MoSpace.s3),
          Text(moduo ? MoDiscoverText.moduoUnreachableBody : MoDiscoverText.maybeProxy,
              style: MoText.bodySm.copyWith(color: c.textSecondary)),
        ],
        const SizedBox(height: MoSpace.s7),
        Row(mainAxisSize: MainAxisSize.min, children: [
          MoButton(key: const ValueKey('mo-disc-retry'), label: MoDiscoverText.retry, onTap: retry),
          if (conn) ...[
            const SizedBox(width: MoSpace.s4),
            MoButton(label: MoNetText.networkSettings, kind: MoButtonKind.ghost, onTap: () => openNetworkSettings(onNetworkSettings)),
          ],
        ]),
      ]),
    );
  }

  /// 有存下来的内容但这次出错：上面一条黄色横幅（「网络设置」只在连不上时给）。
  static Widget? errorBanner(BuildContext context, Object? e, MoDiscover d, {VoidCallback? onNetworkSettings}) {
    if (e == null || e is MoBangumiDisabled) return null;
    final c = context.mo;
    return Container(
      key: const ValueKey('mo-disc-banner'),
      margin: const EdgeInsets.only(bottom: MoSpace.s5),
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
      decoration: BoxDecoration(color: c.statusWarningSubtle, borderRadius: BorderRadius.circular(MoRadius.md)),
      child: Row(children: [
        Icon(Icons.cloud_off_outlined, size: MoSize.icon.sm, color: c.statusWarning),
        const SizedBox(width: MoSpace.s4),
        Expanded(child: Text(errorText(e, d), style: MoText.bodySm.copyWith(color: c.textPrimary))),
        if (connectivity(e)) ...[
          const SizedBox(width: MoSpace.s5),
          MoButton(label: MoNetText.networkSettings, small: true, onTap: () => openNetworkSettings(onNetworkSettings)),
        ],
      ]),
    );
  }

  /// 一张海报卡的骨架。
  static Widget skeletonCard() => const Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        MoSkeleton(aspectRatio: 2 / 3, radius: MoRadius.md),
        SizedBox(height: MoSpace.s4),
        MoSkeleton(height: 12),
        SizedBox(height: MoSpace.s2),
        MoSkeleton(height: 10, width: 60),
      ]);

  /// 「Bangumi · 12 分钟前更新」和刷新键（加载中是小圈）。
  static Widget updated(BuildContext context, MoCatalogList s, MoDiscover d, VoidCallback onRefresh) {
    final c = context.mo;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (!s.loading && s.fetchedAt != null)
        Text(MoDiscoverText.updated(MoDiscoverText.ago(s.fetchedAt!, d.now)),
            key: const ValueKey('mo-disc-updated'), style: MoText.caption.copyWith(color: c.textTertiary)),
      const SizedBox(width: MoSpace.s3),
      if (s.loading)
        const SizedBox(width: 32, height: 32, child: Center(child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))))
      else if (!(s.items.isEmpty && s.error != null))
        MoIconButton(key: const ValueKey('mo-disc-refresh'), icon: Icons.refresh_rounded, tooltip: MoDiscoverText.refresh, onTap: onRefresh),
    ]);
  }

  /// 「已显示 50 / 120 部」和「再显示 50 部」。
  static Widget moreFooter(BuildContext context, MoCatalogList s, VoidCallback more, {int step = 50}) {
    final c = context.mo;
    if (s.items.isEmpty || s.total <= step) return const SizedBox.shrink();
    final left = s.total - s.items.length;
    return Padding(
      padding: const EdgeInsets.only(top: MoSpace.s9),
      child: Column(children: [
        Text(MoDiscoverText.shown(s.items.length, s.total),
            key: const ValueKey('mo-disc-shown'), style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
        if (left > 0) ...[
          const SizedBox(height: MoSpace.s4),
          MoButton(
            key: const ValueKey('mo-disc-more'),
            label: MoDiscoverText.showMore(left < step ? left : step),
            onTap: s.loading ? null : more,
          ),
        ],
      ]),
    );
  }

  /// 卡片第二行：「7.8 分 · 12 集」，都没有时写类型。
  static String cardMeta(MoBgmCatalogItem i, String main) => main.isNotEmpty ? main : i.platform;
}
