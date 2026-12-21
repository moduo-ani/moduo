import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart' show kDoubleTapSlop, kDoubleTapTimeout, kPrimaryButton, kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/library/mo_play_progress.dart';
import 'package:nipaplay/moduo/library/mo_video_stills.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 来源目录的看法：详细信息、小图标、中图标、大图标。
enum MoFolderView { detail, small, medium, large }

abstract final class MoFolderViewText {
  static const view = '看法';
  static String label(MoFolderView v) => switch (v) {
        MoFolderView.detail => '详细信息',
        MoFolderView.small => '小图标',
        MoFolderView.medium => '中图标',
        MoFolderView.large => '大图标',
      };
  static IconData icon(MoFolderView v) => switch (v) {
        MoFolderView.detail => Icons.view_list_rounded,
        MoFolderView.small => Icons.apps_rounded,
        MoFolderView.medium => Icons.view_module_rounded,
        MoFolderView.large => Icons.grid_view_rounded,
      };
  static String selected(int n) => '已选 $n 项';
  static const assign = '指定番剧';
  static const reidentify = '重新识别';
  static const reidentifying = '正在识别…';
  static const clear = '取消选择  Esc';
  static String episode(String ep) => ep;
}

/// 上次选的看法：所有文件夹用同一个，记在设置里。
class MoFolderViewPref extends ValueNotifier<MoFolderView> {
  MoFolderViewPref() : super(MoFolderView.detail);

  static final MoFolderViewPref instance = MoFolderViewPref();
  static const String prefsKey = 'moduo_folder_view';
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = (await SharedPreferences.getInstance()).getString(prefsKey);
      final v = MoFolderView.values.where((e) => e.name == raw).firstOrNull;
      if (v != null) value = v;
    } catch (_) {}
  }

  /// 测试：回到没读过设置的样子。
  @visibleForTesting
  void debugReset() {
    _loaded = false;
    value = MoFolderView.detail;
  }

  Future<void> choose(MoFolderView v) async {
    _loaded = true;
    value = v;
    try {
      await (await SharedPreferences.getInstance()).setString(prefsKey, v.name);
    } catch (_) {}
  }
}

/// 工具条右边的看法键：幽灵小键，图标、名字、向下的箭头；菜单四项，当前的后面打勾。
class MoFolderViewButton extends StatefulWidget {
  const MoFolderViewButton({super.key, required this.value, required this.onChanged});
  final MoFolderView value;
  final ValueChanged<MoFolderView> onChanged;

  @override
  State<MoFolderViewButton> createState() => _MoFolderViewButtonState();
}

class _MoFolderViewButtonState extends State<MoFolderViewButton> {
  final MoMenuFocus _focus = MoMenuFocus();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    const width = 168.0;
    return MenuAnchor(
      onClose: () {
        _focus.onClose();
        if (mounted) setState(() {});
      },
      onOpen: () => setState(() {}),
      alignmentOffset: const Offset(0, MoSpace.s2),
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(c.surfaceOverlay),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(0),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(MoSpace.s2)),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(MoRadius.lg), side: BorderSide(color: c.borderDefault))),
      ),
      menuChildren: [
        _focus.wrap([
          for (final v in MoFolderView.values)
            moMenuItemTheme(
              context,
              MenuItemButton(
                key: ValueKey('mo-folder-view-${v.name}'),
                onPressed: () => widget.onChanged(v),
                style: moMenuItemStyle(context, minWidth: width - MoSpace.s2 * 2 - 2),
                leadingIcon: Icon(MoFolderViewText.icon(v), size: MoSize.icon.sm, color: c.textSecondary),
                trailingIcon: SizedBox(
                  width: MoSize.icon.sm,
                  child: v == widget.value ? Icon(Icons.check_rounded, size: MoSize.icon.sm, color: c.textPrimary) : null,
                ),
                child: Text(MoFolderViewText.label(v), style: MoText.bodySm.copyWith(color: c.textPrimary)),
              ),
            ),
        ]),
      ],
      builder: (context, controller, _) => Focus(
        focusNode: _focus.button,
        skipTraversal: true,
        child: Transform.translate(
          // 看得见的右边缘对齐内容的右边（稿子 `margin-right: -6px`）。
          offset: const Offset(6, 0),
          child: MoButton(
            key: const ValueKey('mo-folder-view'),
            label: MoFolderViewText.label(widget.value),
            icon: MoFolderViewText.icon(widget.value),
            trailingIcon: Icons.expand_more_rounded,
            kind: MoButtonKind.ghost,
            small: true,
            tooltip: MoFolderViewText.view,
            onTap: () => controller.isOpen ? controller.close() : controller.open(),
          ),
        ),
      ),
    );
  }
}

// ==================================================================== 选中

/// 选中：单击选中，`Ctrl` 加单击加选或去掉，`Shift` 加单击连选，`Ctrl A` 全选；方向键挪、`Shift` 加方向键扩选。
/// 只认键（文件夹的键、文件的相对路径），顺序是现在显示的顺序（[order]）。
class MoSelection extends ChangeNotifier {
  List<String> _order = const [];
  final Set<String> _selected = {};

  /// 连选的起点（最后一次不带 `Shift` 点的那一项）。
  String? anchor;

  /// 方向键从哪里挪、`Enter` 打开哪一项（最后点的那一项）。
  String? focus;

  List<String> get order => _order;
  Set<String> get selected => Set.unmodifiable(_selected);
  bool get isEmpty => _selected.isEmpty;
  int get length => _selected.length;
  bool contains(String key) => _selected.contains(key);

  /// 显示的顺序变了（排序、列表重读）：不在列表里的去掉。
  /// 在 build 里调，不通知（选中的样子由同一次 build 画出来）。
  void setOrder(List<String> order) {
    _order = order;
    final keep = order.toSet();
    _selected.retainWhere(keep.contains);
    if (anchor != null && !keep.contains(anchor)) anchor = null;
    if (focus != null && !keep.contains(focus)) focus = null;
  }

  List<String> _range(String a, String b) {
    var i = _order.indexOf(a), j = _order.indexOf(b);
    if (i < 0 || j < 0) return [b];
    if (i > j) (i, j) = (j, i);
    return _order.sublist(i, j + 1);
  }

  void click(String key, {bool ctrl = false, bool shift = false}) {
    if (shift && anchor != null) {
      final r = _range(anchor!, key);
      if (!ctrl) _selected.clear();
      _selected.addAll(r);
    } else if (ctrl) {
      if (!_selected.remove(key)) _selected.add(key);
      anchor = key;
    } else {
      _selected
        ..clear()
        ..add(key);
      anchor = key;
    }
    focus = key;
    notifyListeners();
  }

  /// 右键：点的那一项已经在选中里就不变，不在就只选它。
  void press(String key) {
    if (_selected.contains(key)) {
      focus = key;
      return;
    }
    click(key);
  }

  void selectAll() {
    if (_order.isEmpty) return;
    _selected
      ..clear()
      ..addAll(_order);
    anchor ??= _order.first;
    focus ??= _order.last;
    notifyListeners();
  }

  void clear() {
    if (_selected.isEmpty && anchor == null) return;
    _selected.clear();
    anchor = null;
    focus = null;
    notifyListeners();
  }

  /// 方向键：从 [focus] 挪 [delta] 项（到头就停）；还没选过时从第一项开始。
  void move(int delta, {bool shift = false}) {
    if (_order.isEmpty) return;
    final from = focus == null ? -1 : _order.indexOf(focus!);
    final to = from < 0 ? 0 : (from + delta).clamp(0, _order.length - 1);
    final key = _order[to];
    if (shift) {
      anchor ??= focus ?? key;
      _selected
        ..clear()
        ..addAll(_range(anchor!, key));
      focus = key;
      notifyListeners();
    } else {
      click(key);
    }
  }
}

/// 一次按下由谁处理：行里的播放键、「更多」、「指定」这些先拿到按下（[MoSelectClaim]），行和空白处就不再当它是选中、
/// 取消选中。按下的事件从最里面的往外传，所以里面的先记下。
abstract final class MoSelectPointer {
  static int? _claimed;
  static void claim(int pointer) => _claimed = pointer;
  static bool claimed(int pointer) => _claimed == pointer;
}

/// 包住行里自己有用途的键：在它上面按下不改变选中。
class MoSelectClaim extends StatelessWidget {
  const MoSelectClaim({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Listener(onPointerDown: (e) => MoSelectPointer.claim(e.pointer), child: child);
}

/// 能选中的一项（行、图标格）：左键按下就选中（像资源管理器），按两下打开；右键先选中再出菜单。
class MoSelectable extends StatefulWidget {
  const MoSelectable({
    super.key,
    required this.onSelect,
    required this.onOpen,
    required this.builder,
    this.onContextMenu,
    this.semanticLabel,
    this.semanticButton = false,
    this.selected = false,
  });

  final void Function({required bool ctrl, required bool shift}) onSelect;
  final VoidCallback onOpen;
  final ValueChanged<Offset>? onContextMenu;
  final Widget Function(BuildContext context, bool hovered) builder;
  final String? semanticLabel;

  /// 念成按钮：一整块就是一个键（番剧页的方块）。
  final bool semanticButton;
  final bool selected;

  @override
  State<MoSelectable> createState() => _MoSelectableState();
}

/// 上一次左键按下（判断按两下）：在哪一项、什么时候、在哪里。
({Object item, Duration at, Offset where})? _lastDown;

class _MoSelectableState extends State<MoSelectable> {
  bool _hovered = false;

  void _down(PointerDownEvent e) {
    if (MoSelectPointer.claimed(e.pointer)) return;
    MoSelectPointer.claim(e.pointer);
    if (e.buttons == kSecondaryButton) {
      final cb = widget.onContextMenu;
      if (cb != null) cb(e.position);
      return;
    }
    if (e.buttons != kPrimaryButton) return;
    final last = _lastDown;
    final double2 = last != null &&
        identical(last.item, this) &&
        e.timeStamp - last.at <= kDoubleTapTimeout &&
        (e.position - last.where).distance <= kDoubleTapSlop;
    if (double2) {
      _lastDown = null;
      widget.onOpen();
      return;
    }
    _lastDown = (item: this, at: e.timeStamp, where: e.position);
    final keys = HardwareKeyboard.instance;
    widget.onSelect(ctrl: keys.isControlPressed || keys.isMetaPressed, shift: keys.isShiftPressed);
  }

  @override
  Widget build(BuildContext context) => Semantics(
        selected: widget.selected,
        label: widget.semanticLabel,
        button: widget.semanticButton,
        // 下面只认真的按下：读屏软件的「点一下」走这里，和左键按一下一样，选中。
        onTap: () => widget.onSelect(ctrl: false, shift: false),
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: Listener(behavior: HitTestBehavior.opaque, onPointerDown: _down, child: widget.builder(context, _hovered)),
        ),
      );
}

// ==================================================================== 图标看法

/// 图标格里那一项是什么。
enum MoTileKind { folder, video, subtitle, other }

/// 一格的数据。
class MoTileData {
  const MoTileData({
    required this.key,
    required this.kind,
    required this.name,
    this.posterPath,
    this.still,
    this.episode,
    this.detail = '',
    this.onPlay,
    this.mark = MoPlayMark.none,
  });

  /// 播放进度：只有视频有。
  final MoPlayMark mark;

  final String key;
  final MoTileKind kind;
  final String name;

  /// 认出来的视频：那部番的海报（裁成 16:9）。有截图时放截图，截不出来、还没截好时放海报。
  final String? posterPath;

  /// 本机视频：从哪截图（中、大图标的框里放视频截图，mo_video_stills.dart）。
  final MoStillSource? still;

  /// 框左下角的「第 3 集」。
  final String? episode;

  /// 大图标名字下面那一行灰字。
  final String detail;

  /// 悬停时框中间的播放键（视频）；null 时不出。
  final VoidCallback? onPlay;
}

IconData moTileIcon(MoTileKind k, {bool solidFolder = false}) => switch (k) {
      MoTileKind.folder => solidFolder ? Icons.folder_rounded : Icons.folder_outlined,
      MoTileKind.video => Icons.movie_outlined,
      MoTileKind.subtitle => Icons.subtitles_outlined,
      MoTileKind.other => Icons.insert_drive_file_outlined,
    };

/// 图标看法的栅格：小图标最窄 280 一列，中图标一格最窄 148，大图标最窄 236；从左到右排、排满换行。
/// 左右各往外让出 space-3（和详细信息的表一样，文字和地址栏对齐）。
class MoFolderIconGrid extends StatelessWidget {
  const MoFolderIconGrid({super.key, required this.view, required this.count, required this.itemBuilder, this.onColumns});
  final MoFolderView view;
  final int count;
  final Widget Function(BuildContext context, int index, double width) itemBuilder;

  /// 一行放几格（方向键上下挪一行用）。
  final ValueChanged<int>? onColumns;

  static ({double min, double colGap, double rowGap}) metrics(MoFolderView v) => switch (v) {
        MoFolderView.small => (min: 280, colGap: MoSpace.s3, rowGap: 0),
        MoFolderView.medium => (min: 148, colGap: MoSpace.s2, rowGap: MoSpace.s3),
        _ => (min: 236, colGap: MoSpace.s3, rowGap: MoSpace.s4),
      };

  static int columnsFor(MoFolderView v, double width) {
    final m = metrics(v);
    return ((width + m.colGap) / (m.min + m.colGap)).floor().clamp(1, 1 << 20);
  }

  @override
  Widget build(BuildContext context) {
    final m = metrics(view);
    return LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth + MoSpace.s3 * 2;
      final cols = columnsFor(view, width);
      onColumns?.call(cols);
      final w = ((width - m.colGap * (cols - 1)) / cols).floorToDouble();
      return _MoWiden(
        extra: MoSpace.s3,
        child: Wrap(
          key: const ValueKey('mo-folder-icons'),
          spacing: m.colGap,
          runSpacing: m.rowGap,
          children: [for (var i = 0; i < count; i++) SizedBox(width: w, child: itemBuilder(context, i, w))],
        ),
      );
    });
  }
}

/// 让孩子左右各宽出 [extra]（稿子 `margin: 0 -6px`）：自己的宽度照父亲给的，高度跟着孩子。
class _MoWiden extends SingleChildRenderObjectWidget {
  const _MoWiden({required this.extra, super.child});
  final double extra;

  @override
  RenderObject createRenderObject(BuildContext context) => _MoRenderWiden(extra);

  @override
  void updateRenderObject(BuildContext context, _MoRenderWiden renderObject) => renderObject.extra = extra;
}

class _MoRenderWiden extends RenderProxyBox {
  _MoRenderWiden(this._extra);
  double _extra;
  set extra(double v) {
    if (v == _extra) return;
    _extra = v;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final c = child!;
    final w = constraints.maxWidth + _extra * 2;
    c.layout(BoxConstraints(minWidth: w, maxWidth: w, maxHeight: constraints.maxHeight), parentUsesSize: true);
    size = constraints.constrain(Size(constraints.maxWidth, c.size.height));
  }

  @override
  void paint(PaintingContext context, Offset offset) => context.paintChild(child!, offset.translate(-_extra, 0));

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => result.addWithPaintOffset(
        offset: Offset(-_extra, 0),
        position: position,
        hitTest: (result, transformed) => child!.hitTest(result, position: transformed),
      );

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) => transform.translateByDouble(-_extra, 0, 0, 1);
}

/// 一格（小、中、大图标）。选中是 `state.selected` 的底，悬停 `state.hover`。
class MoFolderTile extends StatelessWidget {
  const MoFolderTile({super.key, required this.view, required this.data, required this.selected, required this.hovered});
  final MoFolderView view;
  final MoTileData data;
  final bool selected;
  final bool hovered;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final bg = selected ? c.stateSelected : (hovered ? c.stateHover : null);
    final deco = BoxDecoration(color: bg, borderRadius: BorderRadius.circular(MoRadius.md));
    if (view == MoFolderView.small) {
      return Tooltip(
        message: data.name,
        waitDuration: const Duration(milliseconds: 600),
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: MoSpace.s3),
          decoration: deco,
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned.fill(
              child: Row(children: [
                Icon(moTileIcon(data.kind), size: MoSize.icon.sm, color: c.textSecondary),
                const SizedBox(width: MoSpace.s4),
                Flexible(child: Text(data.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary))),
                if (data.mark.state == MoPlayState.done) ...[const SizedBox(width: MoSpace.s2), MoPlayDoneCheck(key: ValueKey('mo-play-done-${data.key}'))],
              ]),
            ),
            if (data.mark.state == MoPlayState.partial)
              Positioned(
                left: MoSize.icon.sm + MoSpace.s4,
                right: 6 - MoSpace.s3,
                bottom: 3,
                height: 2,
                child: MoPlayBar(data.mark.progress, key: ValueKey('mo-play-bar-${data.key}')),
              ),
          ]),
        ),
      );
    }
    final large = view == MoFolderView.large;
    final nameStyle = (large ? MoText.bodySm : MoText.caption).copyWith(color: c.textPrimary);
    final lineH = (nameStyle.fontSize ?? 12) * (nameStyle.height ?? 1.4);
    return Tooltip(
      message: data.name,
      waitDuration: const Duration(milliseconds: 600),
      child: Container(
        padding: const EdgeInsets.all(MoSpace.s3),
        decoration: deco,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          AspectRatio(aspectRatio: 16 / 9, child: _MoTileFrame(data: data, large: large, hovered: hovered)),
          const SizedBox(height: MoSpace.s3),
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: lineH * 2),
            // 文字一律左对齐、贴着框的左沿
            child: Text(_breakAnywhere(data.name), maxLines: 2, overflow: TextOverflow.ellipsis, style: nameStyle),
          ),
          if (large) ...[
            const SizedBox(height: MoSpace.s1),
            Text(data.detail,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
          ],
        ]),
      ),
    );
  }
}

/// 稿子 `word-break: break-all`：文件名不按词换行，一行排满再换（零宽空格让每个字符之间都能断）。
String _breakAnywhere(String s) => s.runes.map(String.fromCharCode).join('​');

/// 16:9 的框：视频截图，没有截图时海报，都没有时图标。
class _MoTileFrame extends StatelessWidget {
  const _MoTileFrame({required this.data, required this.large, required this.hovered});
  final MoTileData data;
  final bool large;
  final bool hovered;

  @override
  Widget build(BuildContext context) {
    final still = data.still;
    if (still == null) return _frame(context, data.posterPath);
    return MoVideoStillView(source: still, builder: (context, path) => _frame(context, path ?? data.posterPath));
  }

  Widget _frame(BuildContext context, String? poster) {
    final c = context.mo;
    // 文件夹也画框：和字幕、别的文件一样的框，框里居中一个实心文件夹图标。
    final folder = data.kind == MoTileKind.folder;
    final children = <Widget>[
      if (poster != null)
        Positioned.fill(
          child: Image.file(File(poster),
              key: ValueKey('mo-folder-tile-image-${data.key}'),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => ColoredBox(color: c.surfaceRaised)),
        )
      else
        Center(
          child: folder
              ? Icon(Icons.folder_rounded, size: large ? 56 : 40, color: c.textSecondary)
              : Icon(moTileIcon(data.kind), size: large ? 40 : MoSize.icon.xl, color: c.textTertiary),
        ),
      // 「第 N 集」：文件名两行以后就看不到集数了；海报还没下来时也写。
      if (data.episode != null)
        Positioned(
          left: MoSpace.s2,
          bottom: MoSpace.s2,
          child: Container(
            key: ValueKey('mo-folder-tile-ep-${data.key}'),
            height: 20,
            padding: const EdgeInsets.symmetric(horizontal: MoSpace.s3),
            decoration: BoxDecoration(color: const Color.fromRGBO(0, 0, 0, 0.62), borderRadius: BorderRadius.circular(MoRadius.sm)),
            child: Center(widthFactor: 1, child: Text(data.episode!, style: MoText.num(MoText.micro).copyWith(color: Colors.white, height: 1))),
          ),
        ),
      if (data.mark.state == MoPlayState.partial)
        Positioned(
            left: 0, right: 0, bottom: 0, height: 3, child: MoPlayBar(data.mark.progress, key: ValueKey('mo-play-bar-${data.key}'))),
      if (data.mark.state == MoPlayState.done)
        Positioned(top: 4, right: 4, child: MoPlayDoneBadge(key: ValueKey('mo-play-done-${data.key}'))),
      if (data.onPlay != null && hovered)
        Positioned.fill(
          child: ColoredBox(
            color: c.scrimPoster,
            child: Center(
              child: MoSelectClaim(
                child: GestureDetector(
                  key: ValueKey('mo-folder-tile-play-${data.key}'),
                  onTap: data.onPlay,
                  child: Container(
                    width: large ? 44 : 32,
                    height: large ? 44 : 32,
                    decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                    alignment: Alignment.center,
                    child: Icon(Icons.play_arrow_rounded, size: large ? MoSize.icon.lg : MoSize.icon.md, color: const Color(0xFF111111)),
                  ),
                ),
              ),
            ),
          ),
        ),
    ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(MoRadius.sm),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: poster == null ? Border.all(color: c.borderSubtle) : null,
          borderRadius: BorderRadius.circular(MoRadius.sm),
        ),
        child: ColoredBox(color: c.surfaceRaised, child: Stack(children: children)),
      ),
    );
  }
}

/// 播放进度的细条：轨道 `border.default`，填充 `accent.default`，没有圆角。高由外面给。
class MoPlayBar extends StatelessWidget {
  const MoPlayBar(this.progress, {super.key});
  final double progress;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return ColoredBox(
      color: c.borderDefault,
      child: Align(
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(widthFactor: progress.clamp(0.0, 1.0), heightFactor: 1, child: ColoredBox(color: c.accentDefault)),
      ),
    );
  }
}

/// 列表里看完的对勾：14 的 `check_rounded`，`text.tertiary`，悬停「已看完」。
class MoPlayDoneCheck extends StatelessWidget {
  const MoPlayDoneCheck({super.key});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: MoPlayText.done,
        child: Icon(Icons.check_rounded, size: 14, color: context.mo.textTertiary),
      );
}

/// 框上看完的标：20 的圆，黑 60% 底，白对勾 14，悬停「已看完」。
class MoPlayDoneBadge extends StatelessWidget {
  const MoPlayDoneBadge({super.key});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: MoPlayText.done,
        child: Container(
          width: 20,
          height: 20,
          decoration: const BoxDecoration(color: Color.fromRGBO(0, 0, 0, 0.6), shape: BoxShape.circle),
          alignment: Alignment.center,
          child: const Icon(Icons.check_rounded, size: 14, color: Colors.white),
        ),
      );
}

abstract final class MoPlayText {
  static const done = '已看完';
}

/// 右键菜单（选中的那几项）：每一项一行，32 高；[enabled] 为 false 的灰掉。
Future<String?> moShowSelectionMenu(BuildContext context, Offset at, List<({String value, String label, bool enabled})> items) =>
    moShowContextMenu(context, at, [
      for (final it in items) MoContextEntry(key: ValueKey('mo-folder-context-${it.value}'), value: it.value, label: it.label, enabled: it.enabled),
    ]);

/// 右键菜单的一项；[divider] 为 true 时是一条分隔线（别的不看）。
class MoContextEntry {
  const MoContextEntry({this.value, this.label = '', this.enabled = true, this.key, this.checked, this.divider = false});

  const MoContextEntry.divider() : this(divider: true);

  final String? value;
  final String label;
  final bool enabled;
  final Key? key;

  /// 不是 null 时项前面留一格勾（16 宽），true 画勾。
  final bool? checked;
  final bool divider;
}

/// 在 [at]（全局坐标）弹出一个右键菜单，返回选的那一项的 value（点别处、`Esc` 是 null）。
/// 和「更多」菜单同一种：MenuAnchor，`surface.overlay` 底、`border.default` 边、
/// 圆角 8、内边距 4、项高 32、最小宽 [minWidth] 200；没有出现和消失的动画，按下就整个出现，选了或点别处直接没有。
/// 放不下时往里挪（MenuAnchor 自己管）。关掉后焦点回到打开前的地方。
Future<String?> moShowContextMenu(BuildContext context, Offset at, List<MoContextEntry> entries, {double minWidth = 200}) {
  final overlay = Overlay.of(context);
  final box = overlay.context.findRenderObject()! as RenderBox;
  final done = Completer<String?>();
  final before = FocusManager.instance.primaryFocus;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _MoContextMenu(
      at: box.globalToLocal(at),
      entries: entries,
      minWidth: minWidth,
      onDone: (value) {
        if (done.isCompleted) return;
        done.complete(value);
        // 这时已经在帧外（帧后回调之后的微任务里），直接拆掉浮层
        entry.remove();
        entry.dispose();
        if (before != null && before.context != null && before.canRequestFocus) before.requestFocus();
      },
    ),
  );
  overlay.insert(entry);
  return done.future;
}

class _MoContextMenu extends StatefulWidget {
  const _MoContextMenu({required this.at, required this.entries, required this.minWidth, required this.onDone});

  final Offset at;
  final List<MoContextEntry> entries;
  final double minWidth;
  final ValueChanged<String?> onDone;

  @override
  State<_MoContextMenu> createState() => _MoContextMenuState();
}

class _MoContextMenuState extends State<_MoContextMenu> {
  final MenuController _menu = MenuController();
  final MoMenuFocus _focus = MoMenuFocus();
  String? _picked;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _menu.open(position: widget.at);
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final checks = widget.entries.any((e) => e.checked != null);
    return MenuAnchor(
      controller: _menu,
      onClose: () {
        _focus.onClose();
        // MenuItemButton 先关菜单，onPressed 放在下一帧的帧后回调里调（Flutter menu_anchor.dart _handleSelect）：
        // 这里也排一个帧后回调（排在它前面），里面再等一个微任务（帧后回调都跑完以后）交结果，那时选了哪一项已经记下
        WidgetsBinding.instance.addPostFrameCallback((_) => scheduleMicrotask(() => widget.onDone(_picked)));
        WidgetsBinding.instance.ensureVisualUpdate();
      },
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(c.surfaceOverlay),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(0),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(MoSpace.s2)),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(MoRadius.lg), side: BorderSide(color: c.borderDefault))),
      ),
      menuChildren: [
        _focus.wrap([
          for (final e in widget.entries)
            if (e.divider)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: MoSpace.s2),
                child: Divider(height: 1, thickness: 1, color: c.borderSubtle),
              )
            else
              moMenuItemTheme(
                context,
                MenuItemButton(
                  key: e.key,
                  onPressed: e.enabled ? () => _picked = e.value : null,
                  // 面板最小宽 [minWidth]：项的最小宽 = 它减去左右内边距
                  style: moMenuItemStyle(context, minWidth: widget.minWidth - MoSpace.s2 * 2),
                  leadingIcon: !checks
                      ? null
                      : SizedBox(
                          width: MoSize.icon.sm,
                          child: e.checked == true
                              ? Icon(Icons.check_rounded, size: MoSize.icon.sm, color: e.enabled ? c.textSecondary : c.textDisabled)
                              : null),
                  child: Text(e.label, style: MoText.bodySm.copyWith(color: e.enabled ? c.textPrimary : c.textDisabled)),
                ),
              ),
        ]),
      ],
      // 菜单的锚是整个浮层（不接点击），[at] 就是相对它左上角的位置
      child: const IgnorePointer(child: SizedBox.expand()),
    );
  }
}

/// 选中以后才有的那几个键是一组的：键盘焦点在列表上时 `Ctrl A`、`Esc`、方向键、`Enter`。
class MoSelectionKeys extends StatelessWidget {
  const MoSelectionKeys({
    super.key,
    required this.focusNode,
    required this.selection,
    required this.columns,
    required this.onOpen,
    required this.child,
  });

  final FocusNode focusNode;
  final MoSelection selection;

  /// 方向键上下一次挪几项（详细信息是 1，图标看法是一行的格数；小于 1 时左右不动）。
  final int Function() columns;
  final ValueChanged<String> onOpen;
  final Widget child;

  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final ctrl = keys.isControlPressed || keys.isMetaPressed;
    final shift = keys.isShiftPressed;
    final k = e.logicalKey;
    if (ctrl && k == LogicalKeyboardKey.keyA) {
      selection.selectAll();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape) {
      if (selection.isEmpty) return KeyEventResult.ignored;
      selection.clear();
      return KeyEventResult.handled;
    }
    final cols = columns();
    final delta = switch (k) {
      LogicalKeyboardKey.arrowDown => cols < 1 ? 1 : cols,
      LogicalKeyboardKey.arrowUp => cols < 1 ? -1 : -cols,
      LogicalKeyboardKey.arrowRight => cols > 1 ? 1 : 0,
      LogicalKeyboardKey.arrowLeft => cols > 1 ? -1 : 0,
      _ => null,
    };
    if (delta != null) {
      if (delta != 0) selection.move(delta, shift: shift);
      return KeyEventResult.handled;
    }
    if ((k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) && selection.focus != null && selection.contains(selection.focus!)) {
      onOpen(selection.focus!);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => Focus(focusNode: focusNode, onKeyEvent: _key, child: child);
}

/// 列表空白处按下取消选中（行和行里的键先拿到的不算）。
class MoSelectionBackground extends StatelessWidget {
  const MoSelectionBackground({super.key, required this.selection, required this.focusNode, required this.child});
  final MoSelection selection;
  final FocusNode focusNode;
  final Widget child;

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (e) {
          if (MoSelectPointer.claimed(e.pointer)) {
            // 点在一项上：键盘焦点放到列表上，`Ctrl A`、方向键才有用。
            if (!focusNode.hasFocus) focusNode.requestFocus();
            return;
          }
          if (e.buttons != kPrimaryButton) return;
          selection.clear();
        },
        child: child,
      );
}
