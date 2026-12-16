import 'dart:io';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/home/mo_home_catalog.dart';
import 'package:nipaplay/moduo/home/mo_home_model.dart';
import 'package:nipaplay/moduo/home/mo_home_text.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';

/// 首页的界面：不分栏，整页，从上到下只有三块：继续观看、每日放送、分类浏览；页头左边是标题，
/// 右边是搜索框和头像。只接收算好的数据和建好的几块，不读播放状态、观看记录和网络，方便测试；数据在 `mo_home_page.dart` 里接。
///
/// 标题和媒体库、下载中栏的标题同一个位置、同一个字号：左 20、上 20、行高 32，页面内容也从左 20 起。
///
/// - 搜索时三块收起，换成 [results]；
/// - 联网开关没开时 [daily]、[browse] 是 null，换成 [offCard]，页头没有搜索框；
/// - 一部番都没有时继续观看的位置是「还没有番剧」那张卡片（正在扫描时换成「正在扫描 来源名…」和「去媒体库」）；
/// - 第一次启动正在整理旧数据：继续观看的位置一行「正在整理番剧资料…」。
class MoHomeView extends StatelessWidget {
  const MoHomeView({
    super.key,
    required this.data,
    required this.loading,
    required this.onPlay,
    required this.onAddSource,
    this.onOpenSeries,
    this.organizing = false,
    this.search,
    this.results,
    this.daily,
    this.browse,
    this.offCard,
    this.scanningSource,
    this.onGoLibrary,
    this.account,
  });

  /// 页头左右的边距：和中栏标题的左边距一样（中栏的内边距 + 8），标题才和「媒体库」「下载」对齐。
  static const double paddingX = MoMiddleStyle.inset + MoSpace.s4;

  final MoHomeData data;

  /// 首次加载还没出结果：继续观看的位置出骨架。
  final bool loading;
  final ValueChanged<MoResumeEntry> onPlay;
  final VoidCallback onAddSource;

  /// 点番名：去媒体库里这部番的详情页。点卡片本身照旧直接播。
  final ValueChanged<int>? onOpenSeries;

  /// 第一次启动正在整理旧数据（超过 1 秒）。
  final bool organizing;

  /// 页头的搜索框（联网开关开着时才有）。
  final Widget? search;

  /// 搜索结果；给了它时三块都收起。
  final Widget? results;

  /// 每日放送、分类浏览（联网开关开着时）。
  final Widget? daily;
  final Widget? browse;

  /// 联网开关没开时代替每日放送和分类浏览的卡片。
  final Widget? offCard;

  /// 正在扫描的来源名（「还没有番剧」那张卡片的第二句换成「正在扫描 来源名…」）。
  final String? scanningSource;
  final VoidCallback? onGoLibrary;

  /// 页头最右的头像（[MoHomeAccountButton]）；null 时不放。
  final Widget? account;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final children = <Widget>[
      SizedBox(
        height: 32,
        child: Row(children: [
          Text(MoHomeText.title, key: const ValueKey('mo-home-title'), maxLines: 1, softWrap: false, style: MoText.title.copyWith(color: c.textPrimary)),
          const SizedBox(width: MoSpace.s8),
          Expanded(
            child: search == null
                ? const SizedBox.shrink()
                : Align(
                    alignment: Alignment.centerRight,
                    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: search!),
                  ),
          ),
          if (account != null) ...[const SizedBox(width: MoSpace.s5), account!],
        ]),
      ),
    ];
    if (results != null) {
      children.addAll([const SizedBox(height: MoSpace.s7), results!]);
    } else {
      final empty = !loading && !organizing && data.libraryEmpty && data.resume.isEmpty;
      if (organizing) {
        children.addAll([const SizedBox(height: MoSpace.s9), const MoOrganizingNotice()]);
      } else if (loading) {
        children.addAll([const SizedBox(height: MoSpace.s7), ..._skeleton()]);
      } else if (empty) {
        children.addAll([const SizedBox(height: MoSpace.s7), _emptyCard()]);
      } else if (data.resume.isNotEmpty) {
        children.addAll([
          const SizedBox(height: MoSpace.s7),
          MoHomeSectionTitle(key: const ValueKey('mo-home-resume'), title: MoHomeText.resume),
          const SizedBox(height: MoSpace.s5),
          // 卡片最小宽 240、间距 16，放得下几列排几列（1440 时 5 列），不够一行不拉宽。
          _MoShelf(
            minWidth: 240,
            gap: MoSpace.s6,
            items: [
              for (final entry in data.resume)
                MoResumeCard(
                  entry: entry,
                  onTap: () => onPlay(entry),
                  onOpenSeries: entry.subjectId == null || onOpenSeries == null ? null : () => onOpenSeries!(entry.subjectId!),
                ),
            ],
          ),
        ]);
      }
      final gapAfterTop = children.length == 1 ? MoSpace.s7 : MoSpace.s9;
      if (daily != null) children.addAll([SizedBox(height: gapAfterTop), daily!]);
      if (browse != null) children.addAll([const SizedBox(height: MoSpace.s9), browse!]);
      if (offCard != null) children.addAll([SizedBox(height: empty ? MoSpace.s5 : gapAfterTop), offCard!]);
    }
    return Scrollbar(
      child: SingleChildScrollView(
        key: const PageStorageKey<String>('mo-home-scroll'),
        padding: const EdgeInsets.fromLTRB(paddingX, MoSpace.s7, paddingX, MoSpace.s11),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    );
  }

  /// 「还没有番剧」：只有主按钮「添加来源」（「打开文件」只在播放器页，这里不放）；
  /// 正在扫描时第二句换成「正在扫描 来源名…」，
  /// 键换成次级的「去媒体库」。
  Widget _emptyCard() {
    final scanning = scanningSource;
    return MoHomeCard(
      key: const ValueKey('mo-home-empty'),
      title: MoHomeCatalogText.empty,
      body: scanning != null ? MoHomeCatalogText.scanning(scanning) : MoHomeCatalogText.emptyBody,
      actions: scanning != null
          ? [
              MoButton(
                key: const ValueKey('mo-home-go-library'),
                label: MoHomeCatalogText.goLibrary,
                kind: MoButtonKind.secondary,
                onTap: onGoLibrary,
              ),
            ]
          : [
              MoButton(key: const ValueKey('mo-home-add-source'), label: MoHomeCatalogText.addSource, kind: MoButtonKind.primary, onTap: onAddSource),
            ],
    );
  }

  /// 首次加载：继续观看的位置按最终布局出骨架（不整页转圈）。
  List<Widget> _skeleton() {
    const lines = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: MoSpace.s4),
        FractionallySizedBox(widthFactor: 0.8, child: MoSkeleton(height: 14)),
        SizedBox(height: MoSpace.s3),
        FractionallySizedBox(widthFactor: 0.5, child: MoSkeleton(height: 12)),
      ],
    );
    return [
      const KeyedSubtree(
        key: ValueKey('mo-home-skeleton'),
        child: Align(alignment: Alignment.centerLeft, child: MoSkeleton(width: 96, height: 20)),
      ),
      const SizedBox(height: MoSpace.s5),
      _MoShelf(
        minWidth: 248,
        gap: MoSpace.s7,
        items: [
          for (var i = 0; i < 8; i++)
            const Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [MoSkeleton(aspectRatio: 16 / 9, radius: MoRadius.lg), lines],
            ),
        ],
      ),
    ];
  }
}

/// 只排一行的卡片（`.shelf`、`.poster-row`）：列宽不小于 [minWidth]，窗口
/// 多宽就放几张，多出来的不显示。
class _MoShelf extends StatelessWidget {
  const _MoShelf({
    required this.minWidth,
    required this.gap,
    required this.items,
  });

  final double minWidth;
  final double gap;
  final List<Widget> items;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns =
            ((width + gap) / (minWidth + gap)).floor().clamp(1, 1000);
        final cardWidth = (width - gap * (columns - 1)) / columns;
        final shown = items.take(columns).toList();
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < shown.length; i++) ...[
              if (i > 0) SizedBox(width: gap),
              SizedBox(width: cardWidth, child: shown[i]),
            ],
          ],
        );
      },
    );
  }
}

/// 没有海报 / 缩略图时的中性底（`.poster-img.blank`、`.thumb.blank`）：
/// `surface.raised` 加一圈 `border.subtle`，中间一个 32 的文件夹图标。
class _MoBlankArt extends StatelessWidget {
  const _MoBlankArt({required this.radius, this.icon = Icons.folder_outlined});

  final double radius;

  /// 文件夹卡是文件夹图标；继续观看卡（一个视频）是 `movie_outlined`。
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Container(
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        border: Border.all(color: c.borderSubtle),
        borderRadius: BorderRadius.circular(radius),
      ),
      alignment: Alignment.center,
      child: Icon(
        icon,
        size: MoSize.icon.xl,
        color: c.textDisabled,
      ),
    );
  }
}

/// 「继续观看」的卡（`.resume-card`）：16:9 缩略图圆角 8；没看完的底边 3px
/// 青色进度；下一集左上角「下一集」角标、没有进度条；悬停压暗 44% 加白色
/// 圆形播放键。下面一行标题（14）、一行说明（12，`text.tertiary`）。
/// 「继续观看」的一张卡（首页、媒体库概览的「接着看」共用）。点卡片播；[onOpenSeries] 不为 null 时番名是个链接，
/// 去媒体库里这部番的详情页。
class MoResumeCard extends StatelessWidget {
  const MoResumeCard({super.key, required this.entry, required this.onTap, this.onOpenSeries});

  final MoResumeEntry entry;
  final VoidCallback onTap;
  final VoidCallback? onOpenSeries;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return MoPressable(
      key: ValueKey('mo-home-resume-card-${entry.filePath}'),
      onTap: onTap,
      tooltip: entry.tooltip,
      semanticLabel: entry.tooltip,
      focusRadius: MoRadius.lg,
      builder: (context, state) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(MoRadius.lg),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _MoThumbImage(path: entry.thumbnailPath, poster: entry.posterPath),
                    if (entry.isNext)
                      const Positioned(
                        left: MoSpace.s3,
                        top: MoSpace.s3,
                        child: _MoNextTag(),
                      ),
                    _MoHoverPlay(visible: state.hovered),
                    if (!entry.isNext && entry.progress > 0)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 3,
                        // 颜色和来源目录、剧集的播放进度一套：轨道 border.default，填充 accent.default。
                        child: ColoredBox(
                          color: c.borderDefault,
                          child: FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: entry.progress.clamp(0.0, 1.0),
                            child: ColoredBox(color: c.accentDefault),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: MoSpace.s4),
            MoSeriesLink(
              key: ValueKey('mo-home-resume-title-${entry.filePath}'),
              text: entry.title,
              onTap: onOpenSeries,
              style: MoText.body.copyWith(color: c.textPrimary),
            ),
            Text(
              entry.meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              softWrap: false,
              style: MoText.num(MoText.caption).copyWith(color: c.textTertiary),
            ),
          ],
        );
      },
    );
  }
}

class _MoThumbImage extends StatelessWidget {
  const _MoThumbImage({required this.path, this.poster});

  final String? path;

  /// 没有抓帧时用的海报：`surface.sunken` 底，整张等高居中，
  /// 不裁切。
  final String? poster;

  @override
  Widget build(BuildContext context) {
    final value = path?.trim() ?? '';
    const placeholder = _MoBlankArt(radius: MoRadius.lg, icon: Icons.movie_outlined);
    final posterPath = poster;
    final Widget blank = posterPath == null
        ? placeholder
        : ColoredBox(
            key: const ValueKey('mo-home-resume-poster'),
            color: context.mo.surfaceSunken,
            child: Center(
              child: Image.file(
                File(posterPath),
                fit: BoxFit.fitHeight,
                height: double.infinity,
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => placeholder,
              ),
            ),
          );
    if (value.isEmpty || value.contains('://')) return blank;
    final file = File(value);
    // 缩略图会被覆盖成新的一帧（离开播放层时），同一路径的图片缓存
    // 要按修改时间区分，否则首页一直显示旧图。
    int stamp = 0;
    try {
      stamp = file.statSync().modified.millisecondsSinceEpoch;
    } catch (_) {}
    return Image(
      image: ResizeImage(_MoFileImageAt(file, stamp), width: 640),
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (context, error, stackTrace) => blank,
    );
  }
}

/// 带修改时间的 [FileImage]：文件被覆盖后换一个缓存键。
class _MoFileImageAt extends FileImage {
  const _MoFileImageAt(super.file, this.stamp);

  final int stamp;

  @override
  bool operator ==(Object other) =>
      other is _MoFileImageAt &&
      other.file.path == file.path &&
      other.stamp == stamp &&
      other.scale == scale;

  @override
  int get hashCode => Object.hash(file.path, stamp, scale);
}

class _MoNextTag extends StatelessWidget {
  const _MoNextTag();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s3),
      decoration: BoxDecoration(
        color: const Color.fromRGBO(0, 0, 0, 0.62),
        borderRadius: BorderRadius.circular(MoRadius.sm),
      ),
      child: Center(
        widthFactor: 1,
        child: Text(
          MoHomeText.nextTag,
          style: MoText.micro.copyWith(color: Colors.white, height: 1),
        ),
      ),
    );
  }
}

/// 悬停：压暗 44%（`scrim.poster`），中间 44 的白色圆形播放键。
class _MoHoverPlay extends StatelessWidget {
  const _MoHoverPlay({required this.visible});

  final bool visible;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: MoMotion.fast,
        curve: MoMotion.standard,
        child: ColoredBox(
          color: c.scrimPoster,
          child: Center(
            child: Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.play_arrow_rounded,
                size: MoSize.icon.lg,
                color: const Color(0xFF111111),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 识别之前的海报卡：2:3 中性底加文件夹图标，下面一行
/// 文件夹名（13）、一行「12 个视频 · 都没看过」（12，`text.tertiary`）。
/// 番名链接：悬停加下划线，点了去媒体库里这部番。[onTap] 为 null 时就是普通的字。
class MoSeriesLink extends StatefulWidget {
  const MoSeriesLink({super.key, required this.text, required this.style, this.onTap});
  final String text;
  final TextStyle style;
  final VoidCallback? onTap;

  @override
  State<MoSeriesLink> createState() => _MoSeriesLinkState();
}

class _MoSeriesLinkState extends State<MoSeriesLink> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      widget.text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      softWrap: false,
      style: _hover ? widget.style.copyWith(decoration: TextDecoration.underline) : widget.style,
    );
    final onTap = widget.onTap;
    if (onTap == null) return text;
    return Align(
      alignment: Alignment.centerLeft,
      widthFactor: 1,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: text),
      ),
    );
  }
}

/// 扫描进行中的横幅：`accent.subtle` 底、转圈、「正在扫描 客厅 NAS」、灰字进度、
/// 右边幽灵键「取消」。扫完或取消以后由首页拿掉。
class MoHomeScanBanner extends StatelessWidget {
  const MoHomeScanBanner({super.key, required this.progress, this.cancelling = false, this.onCancel});

  final MoScanProgress progress;
  final bool cancelling;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final p = progress;
    final detail = p.added > 0 ? MoHomeText.scanningDirsFound(p.dirsRead, p.added) : MoHomeText.scanningDirs(p.dirsRead);
    return Container(
      key: const ValueKey('mo-home-scan-banner'),
      padding: const EdgeInsets.fromLTRB(MoSpace.s6, MoSpace.s4, MoSpace.s4, MoSpace.s4),
      decoration: BoxDecoration(
        color: c.accentSubtle,
        borderRadius: BorderRadius.circular(MoRadius.lg),
      ),
      child: Row(children: [
        SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2, color: c.accentDefault),
        ),
        const SizedBox(width: MoSpace.s5),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(MoHomeText.scanningSource(p.sourceLabel), style: MoText.bodySm.copyWith(color: c.textPrimary)),
            Text(detail, style: MoText.caption.copyWith(color: c.textTertiary)),
          ]),
        ),
        const SizedBox(width: MoSpace.s5),
        MoButton(
          key: const ValueKey('mo-home-scan-cancel'),
          label: MoHomeText.scanCancel,
          kind: MoButtonKind.ghost,
          small: true,
          onTap: cancelling ? null : onCancel,
        ),
      ]),
    );
  }
}

/// 中性横幅：`surface.sunken` 底加一圈 `border.subtle`。提示
/// 用户去选扫描范围，右边「选择扫描范围」和关闭键。
class MoHomeScopeBanner extends StatelessWidget {
  const MoHomeScopeBanner({super.key, this.onPick, this.onClose, this.scan = false});

  /// 只有 WebDAV 来源、还没扫过：「来源还没有扫描」加「去扫描」（WebDAV 不选目录）。
  final bool scan;

  final VoidCallback? onPick;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Container(
      key: const ValueKey('mo-home-scope-banner'),
      padding: const EdgeInsets.fromLTRB(MoSpace.s6, MoSpace.s4, MoSpace.s4, MoSpace.s4),
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        border: Border.all(color: c.borderSubtle),
        borderRadius: BorderRadius.circular(MoRadius.lg),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outlined, size: MoSize.icon.md, color: c.textSecondary),
          const SizedBox(width: MoSpace.s5),
          Expanded(
            child: Text(scan ? MoHomeText.scanBanner : MoHomeText.scopeBanner,
                style: MoText.bodySm.copyWith(color: c.textPrimary)),
          ),
          const SizedBox(width: MoSpace.s5),
          MoButton(
            key: const ValueKey('mo-home-scope-pick'),
            label: scan ? MoHomeText.scanBannerAction : MoHomeText.scopeBannerAction,
            small: true,
            onTap: onPick,
          ),
          const SizedBox(width: MoSpace.s3),
          MoIconButton(
            key: const ValueKey('mo-home-scope-close'),
            icon: Icons.close_rounded,
            tooltip: MoHomeText.close,
            small: true,
            onTap: onClose,
          ),
        ],
      ),
    );
  }
}

/// 「正在整理番剧资料…」加一条来回走的细进度条（7.12 的不定进度）。首页内容区、以后媒体库中栏的列表区用。
class MoOrganizingNotice extends StatelessWidget {
  const MoOrganizingNotice({super.key});

  static const text = '正在整理番剧资料…';

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Column(key: const ValueKey('mo-organizing'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(text, style: MoText.bodySm.copyWith(color: c.textTertiary)),
      const SizedBox(height: MoSpace.s4),
      SizedBox(
        width: 240,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(MoRadius.full),
          child: LinearProgressIndicator(minHeight: 2, color: c.accentDefault, backgroundColor: c.borderSubtle),
        ),
      ),
    ]);
  }
}

/// 首页页头最右的圆形头像：连上账号时是名字的第一个字（和个人中心一样，不放卡通头像），
/// 没连账号时圆里写「登录」。点了去个人中心。
class MoHomeAccountButton extends StatelessWidget {
  const MoHomeAccountButton({super.key, required this.name, required this.onTap});

  /// 连上的账号的显示名；没连账号时 null。
  final String? name;
  final VoidCallback onTap;

  static const double size = 32;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final n = name?.trim() ?? '';
    final initial = n.isEmpty ? null : n.characters.first;
    return MoPressable(
      key: const ValueKey('mo-home-account'),
      onTap: onTap,
      tooltip: MoHomeText.account,
      semanticLabel: MoHomeText.account,
      focusRadius: size / 2,
      builder: (context, state) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: state.pressed ? c.statePressed : (state.hovered ? c.stateHover : c.surfaceRaised),
          shape: BoxShape.circle,
          border: Border.all(color: state.hovered || state.pressed ? c.borderStrong : c.borderDefault),
        ),
        child: Text(
          initial ?? MoHomeText.login,
          maxLines: 1,
          softWrap: false,
          style: initial == null
              ? MoText.caption.copyWith(color: c.textPrimary)
              : MoText.bodySm.copyWith(color: c.textPrimary, fontWeight: MoFont.bold),
        ),
      ),
    );
  }
}

