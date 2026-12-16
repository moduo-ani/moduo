import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 详细信息看法里名称后面那几列，从左到右。名称一直显示，不在这里。
enum MoFolderCol {
  recognized(120, 480, 220),
  type(72, 160, 96),
  size(60, 160, 72),
  modified(120, 200, 140);

  const MoFolderCol(this.min, this.max, this.defaultWidth);

  /// 能拖的范围和默认宽度（「识别为」窄窗口默认 150，见 [MoFolderWidths.defaultOf]）。
  final double min;
  final double max;
  final double defaultWidth;
}

/// 来源目录详细信息看法的列：名称后面几列能拖，
/// 名称列吃剩下的宽度。全局一份（不分文件夹），记在设置里；双击分隔处恢复它右边那一列的默认宽度；右键列标题选显示哪几列、
/// 「恢复默认」。
@immutable
class MoFolderWidths {
  const MoFolderWidths({this.recognized, this.type, this.size, this.modified, this.shown});

  /// 拖过的宽度；没拖过（或恢复了默认）时 null。
  final double? recognized;
  final double? type;
  final double? size;
  final double? modified;

  /// 显示哪几列；null 是默认（[defaultShown]）。
  final Set<MoFolderCol>? shown;

  static const Set<MoFolderCol> defaultShown = {MoFolderCol.recognized, MoFolderCol.type, MoFolderCol.size};

  static double get minRecognized => MoFolderCol.recognized.min;
  static double get maxRecognized => MoFolderCol.recognized.max;
  static double get minSize => MoFolderCol.size.min;
  static double get maxSize => MoFolderCol.size.max;
  static const double minName = 120;
  static double get defaultSize => MoFolderCol.size.defaultWidth;

  /// 「识别为」的默认宽度：窄窗口 150，否则 220（原来固定的两档）。
  static double defaultRecognized({required bool compact}) => compact ? 150 : 220;

  static double defaultOf(MoFolderCol col, {required bool compact}) =>
      col == MoFolderCol.recognized ? defaultRecognized(compact: compact) : col.defaultWidth;

  double? widthOf(MoFolderCol col) => switch (col) {
        MoFolderCol.recognized => recognized,
        MoFolderCol.type => type,
        MoFolderCol.size => size,
        MoFolderCol.modified => modified,
      };

  bool isShown(MoFolderCol col) => (shown ?? defaultShown).contains(col);

  MoFolderWidths copyWith({double? recognized, double? size, bool resetRecognized = false, bool resetSize = false}) => MoFolderWidths(
        recognized: resetRecognized ? null : (recognized ?? this.recognized),
        type: type,
        size: resetSize ? null : (size ?? this.size),
        modified: modified,
        shown: shown,
      );

  /// 改一列的宽度（[width] 是 null 时恢复默认）。
  MoFolderWidths withWidth(MoFolderCol col, double? width) => MoFolderWidths(
        recognized: col == MoFolderCol.recognized ? width : recognized,
        type: col == MoFolderCol.type ? width : type,
        size: col == MoFolderCol.size ? width : size,
        modified: col == MoFolderCol.modified ? width : modified,
        shown: shown,
      );

  /// 勾上、去掉一列。和默认一样时记成 null。
  MoFolderWidths withShown(MoFolderCol col, bool on) {
    final next = {...(shown ?? defaultShown)};
    on ? next.add(col) : next.remove(col);
    final same = next.length == defaultShown.length && next.containsAll(defaultShown);
    return MoFolderWidths(recognized: recognized, type: type, size: size, modified: modified, shown: same ? null : next);
  }

  Map<String, Object> toJson() => {
        if (recognized != null) 'recognized': recognized!,
        if (type != null) 'type': type!,
        if (size != null) 'size': size!,
        if (modified != null) 'modified': modified!,
        if (shown != null) 'shown': [for (final c in MoFolderCol.values) if (shown!.contains(c)) c.name],
      };

  /// 旧版本存过的列先后（'order'）不认：后来去掉了拖动换顺序，照默认顺序显示，下次存时就不带它了。
  static MoFolderWidths fromJson(Object? json) {
    if (json is! Map) return const MoFolderWidths();
    double? v(Object? x) => x is num ? x.toDouble() : null;
    final s = json['shown'];
    return MoFolderWidths(
      recognized: v(json['recognized']),
      type: v(json['type']),
      size: v(json['size']),
      modified: v(json['modified']),
      shown: s is List ? {for (final c in MoFolderCol.values) if (s.contains(c.name)) c} : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MoFolderWidths &&
      other.recognized == recognized &&
      other.type == type &&
      other.size == size &&
      other.modified == modified &&
      setEquals(other.shown, shown);

  @override
  int get hashCode => Object.hash(recognized, type, size, modified, shown == null ? null : Object.hashAllUnordered(shown!));
}

/// 这一页实际用的列宽（不显示的是 0）：拖过的照拖的（在能拖的范围里），名称列至少留 [MoFolderWidths.minName]，放不下时先挤
/// 「识别为」。[rest] 是名称列和这几列一共能分的宽度（表格宽减去图标、间隔、操作那几块）。窄窗口（小于 1100）只留「识别为」。
({double recognized, double type, double size, double modified}) moFolderColumnWidths(MoFolderWidths w,
    {required bool compact, required double rest}) {
  double fixed(MoFolderCol col) {
    if (compact || !w.isShown(col)) return 0;
    return (w.widthOf(col) ?? col.defaultWidth).clamp(col.min, col.max).toDouble();
  }

  final type = fixed(MoFolderCol.type), size = fixed(MoFolderCol.size), modified = fixed(MoFolderCol.modified);
  var recognized = 0.0;
  if (w.isShown(MoFolderCol.recognized)) {
    final wanted = (w.recognized ?? MoFolderWidths.defaultRecognized(compact: compact))
        .clamp(MoFolderWidths.minRecognized, MoFolderWidths.maxRecognized)
        .toDouble();
    final cap = rest - type - size - modified - MoFolderWidths.minName;
    recognized = cap < MoFolderWidths.minRecognized ? MoFolderWidths.minRecognized : (wanted > cap ? cap : wanted);
  }
  return (recognized: recognized, type: type, size: size, modified: modified);
}

/// 一列在 [moFolderColumnWidths] 结果里的宽度。
double moFolderColumnWidth(({double recognized, double type, double size, double modified}) w, MoFolderCol col) => switch (col) {
      MoFolderCol.recognized => w.recognized,
      MoFolderCol.type => w.type,
      MoFolderCol.size => w.size,
      MoFolderCol.modified => w.modified,
    };

/// 列宽，记在设置里。测试和截图集出图可以直接设 [value]。
class MoFolderColumns extends ValueNotifier<MoFolderWidths> {
  MoFolderColumns() : super(const MoFolderWidths());

  static final MoFolderColumns instance = MoFolderColumns();
  static const String prefsKey = 'moduo_folder_columns';
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = (await SharedPreferences.getInstance()).getString(prefsKey);
      if (raw != null) value = MoFolderWidths.fromJson(jsonDecode(raw));
    } catch (_) {}
  }

  /// 拖完、双击恢复后记下。
  Future<void> save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final json = value.toJson();
      if (json.isEmpty) {
        await prefs.remove(prefsKey);
      } else {
        await prefs.setString(prefsKey, jsonEncode(json));
      }
    } catch (_) {}
  }
}

/// 列标题之间的分界：左右拖改列宽，鼠标移上去是调整宽度的光标，双击恢复默认。拖动用的是独立的一块，不会触发旁边列标题的
/// 排序。鼠标在表头上时（[showLine]）画一条 `border.default` 的细线；拖的时候那一条由表格画到列表底。
class MoColumnHandle extends StatefulWidget {
  const MoColumnHandle({
    super.key,
    required this.onDragStart,
    required this.onDrag,
    required this.onDragEnd,
    required this.onReset,
    this.semanticLabel = '',
    this.showLine = false,
  });

  final bool showLine;

  /// 开始拖：调用的地方记下这时的列宽。
  final VoidCallback onDragStart;

  /// 从开始拖到现在一共拖了多远（往右是正数）。按开始时的列宽加上它来算，一帧里来几下也不会丢。
  final ValueChanged<double> onDrag;
  final VoidCallback onDragEnd;
  final VoidCallback onReset;
  final String semanticLabel;

  static const double hitWidth = 8;

  @override
  State<MoColumnHandle> createState() => _MoColumnHandleState();
}

class _MoColumnHandleState extends State<MoColumnHandle> {
  bool _hovered = false;
  bool _dragging = false;
  double _total = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Semantics(
      label: widget.semanticLabel,
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // 从按下的地方就开始算（拖多少就是多少，不扣掉起步的那一小段）。
          dragStartBehavior: DragStartBehavior.down,
          onHorizontalDragStart: (_) {
            setState(() => _dragging = true);
            _total = 0;
            widget.onDragStart();
          },
          onHorizontalDragUpdate: (d) {
            _total += d.delta.dx;
            widget.onDrag(_total);
          },
          onHorizontalDragEnd: (_) {
            setState(() => _dragging = false);
            widget.onDragEnd();
          },
          onHorizontalDragCancel: () {
            if (_dragging) {
              setState(() => _dragging = false);
              widget.onDragEnd();
            }
          },
          onDoubleTap: widget.onReset,
          child: SizedBox(
            width: MoColumnHandle.hitWidth,
            child: Center(
              child: Container(width: 1, height: 20, color: !_dragging && (widget.showLine || _hovered) ? c.borderDefault : Colors.transparent),
            ),
          ),
        ),
      ),
    );
  }
}

/// 拖动时的进行中宽度：按开始拖时的宽度加上拖的总距离改，松手存（[MoFolderColumns.save]）。
extension MoFolderColumnsDrag on MoFolderColumns {
  /// 名称列和「识别为」之间：往左拖「识别为」变宽。[startRecognized] 是开始拖时实际的宽度（可能被名称列的最小宽度挤过）。
  /// [maxRecognized]：这个窗口里最多能给多宽（名称列留够最小宽度），存下的不超过它。
  void dragNameEdge(double total, {required double startRecognized, double maxRecognized = double.infinity}) =>
      dragFirstEdge(MoFolderCol.recognized, total, start: startRecognized, maxWidth: maxRecognized);

  /// 名称列和它右边第一列 [col] 之间：往左拖 [col] 变宽，名称列吃剩下的。[maxWidth]：名称列留够最小宽度时最多能给多宽。
  void dragFirstEdge(MoFolderCol col, double total, {required double start, double maxWidth = double.infinity}) {
    final cap = maxWidth < col.max ? maxWidth : col.max;
    final max = cap < col.min ? col.min : cap;
    value = value.withWidth(col, (start - total).clamp(col.min, max).toDouble());
  }

  /// 「识别为」和「大小」之间（旧的两列时的写法）。
  void dragRecognizedEdge(double total, {required double startRecognized, required double startSize}) =>
      dragBetween(MoFolderCol.recognized, MoFolderCol.size, total, startLeft: startRecognized, startRight: startSize);

  /// 相邻两列 [left]、[right] 之间：往右拖 [left] 变宽、[right] 变窄（总宽不变；有一列到头就不再动）。
  void dragBetween(MoFolderCol left, MoFolderCol right, double total, {required double startLeft, required double startRight}) {
    var r = (startRight - total).clamp(right.min, right.max).toDouble();
    var l = (startLeft + startRight - r).clamp(left.min, left.max).toDouble();
    r = startLeft + startRight - l;
    value = value.withWidth(left, l).withWidth(right, r.clamp(right.min, right.max).toDouble());
  }

  void finish() => unawaited(save());
}
