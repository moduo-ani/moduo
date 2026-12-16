import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:nipaplay/moduo/platform/mo_log_clock.dart';

/// 语义树诊断（只在测试配置下、设了 `MODUO_TEST_SEMANTICS_DIAG=1` 时生效；不改任何行为）。
///
/// 引擎在收不下语义更新时打一行 `Failed to update ui::AXTree, error: Nodes left pending by the update: 46 47 49`，
/// 后面那串是**节点 id**：这一次更新里发了、却没有父节点认领的节点（Flutter 3.44.6 的已知毛病）。
/// 要知道它们出自哪块界面，就得知道那一刻每个 id 是什么。
///
/// 每次语义更新发出去以后（[SemanticsOwner] 的监听），走一遍语义树，和上一次比：
/// - 往 `Moduo.exe` 旁边 `logs\semantics-diag.log` 写这次多出、少了、换了父节点的节点：id、父节点、文字、位置、
///   往上最近几个有文字的祖先（看得出是哪块界面）；
/// - 往标准输出写一行摘要 `[MoSemDiag] #序号 nodes=总数 +多 -少 ~换父`，和引擎那行报错、摩多自己的界面日志
///   （进出播放层、开片）在同一个输出里按先后排着，拿报错里的 id 回到诊断文件里查。
abstract final class MoSemanticsDiag {
  static const String envVariable = 'MODUO_TEST_SEMANTICS_DIAG';

  static bool _started = false;
  static final Set<SemanticsOwner> _hooked = <SemanticsOwner>{};
  static Map<int, _Node> _last = <int, _Node>{};

  static int _serial = 0;
  static IOSink? _sink;

  static bool get enabled {
    if (kIsWeb) return false;
    final env = Platform.environment;
    return (env['MODUO_PROFILE'] ?? '').isNotEmpty && env[envVariable] == '1';
  }

  static void start() {
    if (_started || !enabled) return;
    _started = true;
    try {
      final dir = Directory('${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}logs');
      dir.createSync(recursive: true);
      _sink = File('${dir.path}${Platform.pathSeparator}semantics-diag.log').openWrite(mode: FileMode.write);
    } catch (_) {}
    debugPrint('[MoSemDiag] 语义树诊断开着 ${moLogClock()}');
    // 语义开关打开以后才有 SemanticsOwner：每帧看一次有没有新的，有就挂上监听
    SchedulerBinding.instance.addPersistentFrameCallback((_) => _hookOwners());
  }

  static void _hookOwners() {
    for (final view in RendererBinding.instance.renderViews) {
      final owner = view.owner?.semanticsOwner;
      if (owner != null && _hooked.add(owner)) {
        owner.addListener(() => _onUpdate(owner));
        debugPrint('[MoSemDiag] 挂上语义树 ${moLogClock()}');
      }
    }
  }

  static void _onUpdate(SemanticsOwner owner) {
    final root = owner.rootSemanticsNode;
    if (root == null) return;
    final now = <int, _Node>{};
    void walk(SemanticsNode node, int? parent, List<String> path) {
      final data = node.getSemanticsData();
      final text = _text(data);
      final r = node.rect;
      // 位置：节点自己的矩形加上相对父节点的平移（transform 的平移部分）
      final t = node.transform;
      final dx = (t == null ? 0.0 : t.storage[12]) + r.left, dy = (t == null ? 0.0 : t.storage[13]) + r.top;
      final entry = _Node(
        parent: parent,
        text: text,
        rect: '${dx.round()},${dy.round()},${r.width.round()}x${r.height.round()}',
        path: path.length > 3 ? path.sublist(path.length - 3).join(' > ') : path.join(' > '),
        children: node.childrenCount,
        // 没有文字的节点靠这两个认是哪块：动作（点按、滚动…）和标记（按钮、隐藏、作用域…）的位
        // ignore: deprecated_member_use
        bits: text.isEmpty ? ' 动作=0x${data.actions.toRadixString(16)} 标记=0x${data.flags.toRadixString(16)}' : '',
      );
      now[node.id] = entry;
      final next = text.isEmpty ? path : <String>[...path, text];
      node.visitChildren((child) {
        walk(child, node.id, next);
        return true;
      });
    }

    walk(root, null, const <String>[]);
    final added = <int>[for (final id in now.keys) if (!_last.containsKey(id)) id];
    final removed = <int>[for (final id in _last.keys) if (!now.containsKey(id)) id];
    final moved = <int>[
      for (final e in now.entries)
        if (_last[e.key] != null && _last[e.key]!.parent != e.value.parent) e.key
    ];
    // 留着的节点位置、大小变了（相对父节点）：引擎那边要跟着改，UI 自动化读到的位置才对
    final shifted = <int>[
      for (final e in now.entries)
        if (_last[e.key] != null && _last[e.key]!.parent == e.value.parent && _last[e.key]!.rect != e.value.rect) e.key
    ];
    final serial = ++_serial;
    final clock = moLogClock();
    final head = '#$serial nodes=${now.length} +${added.length} -${removed.length} ~${moved.length} =${shifted.length}';
    debugPrint('[MoSemDiag] $head $clock');
    final sink = _sink;
    if (sink != null && (added.isNotEmpty || removed.isNotEmpty || moved.isNotEmpty || shifted.isNotEmpty)) {
      sink.writeln('$head $clock');
      for (final id in added) {
        sink.writeln('  + ${now[id]!.line(id)}');
      }
      // 挂在最上面两层、没有文字的新节点：查是哪个渲染对象造出来的（同样大小的语义边界，连同往上几层的类型）
      for (final id in added) {
        final n = now[id]!;
        if (n.text.isEmpty && n.parent != null && (now[n.parent!]?.parent ?? -1) <= 0 && id > 20) {
          _whoMakes(sink, n.rect.split(',').last);
        }
      }
      for (final id in removed) {
        final n = _last[id]!;
        if (n.text.isEmpty && n.parent != null && (_last[n.parent!]?.parent ?? -1) <= 0 && id > 20) {
          sink.writeln('    （它走了以后的主干）');
          _whoMakes(sink, n.rect.split(',').last);
        }
      }
      for (final id in removed) {
        sink.writeln('  - ${_last[id]!.line(id)}');
      }
      for (final id in moved) {
        sink.writeln('  ~ ${now[id]!.line(id)} (原来父 ${_last[id]!.parent})');
      }
      for (final id in shifted) {
        sink.writeln('  = ${now[id]!.line(id)} (原来 @${_last[id]!.rect})');
      }
    }
    _last = now;
  }

  static void _whoMakes(IOSink sink, String size) {
    // 和这个节点一样大的渲染对象一路往下（窗口大小的那条主干），每个记下：类型、是不是语义边界(界)、子节点各自成节点(显)、
    // 有没有自己的语义内容(注)、往下有几个参与语义的孩子；主干分叉的地方就是多出这个节点的地方
    var lines = 0;
    void visit(RenderObject ro, int depth) {
      if (lines >= 80) return;
      final sz = ro is RenderBox && ro.hasSize ? '${ro.size.width.round()}x${ro.size.height.round()}' : '';
      final kids = <RenderObject>[];
      ro.visitChildrenForSemantics(kids.add);
      if (ro is RenderView || sz == size) {
        final config = SemanticsConfiguration();
        // ignore: invalid_use_of_protected_member
        ro.describeSemanticsConfiguration(config);
        lines++;
        sink.writeln('    $depth ${ro.runtimeType}${config.isSemanticBoundary ? ' 界' : ''}'
            '${config.explicitChildNodes ? ' 显' : ''}${config.hasBeenAnnotated ? ' 注' : ''} 孩子=${kids.length}');
        for (final c in kids) {
          visit(c, depth + 1);
        }
      }
    }

    for (final view in RendererBinding.instance.renderViews) {
      visit(view, 0);
    }
  }

  static String _text(SemanticsData d) {
    String clip(String v) {
      final s = v.replaceAll('\n', ' ').trim();
      return s.length > 24 ? '${s.substring(0, 24)}…' : s;
    }

    for (final v in <String>[d.label, d.tooltip, d.value, d.hint]) {
      if (v.trim().isNotEmpty) return clip(v);
    }
    return '';
  }
}

class _Node {
  const _Node({required this.parent, required this.text, required this.rect, required this.path, required this.children, this.bits = ''});

  final int? parent;
  final String text;
  final String rect;
  final String path;
  final int children;
  final String bits;

  String line(int id) => '$id 父=$parent 子=$children 「$text」$bits @$rect 在「$path」';
}
