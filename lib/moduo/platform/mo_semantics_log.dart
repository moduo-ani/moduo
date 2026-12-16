import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart' show SemanticsBinding;

/// 无障碍语义树开没开：开着时每一帧多出几毫秒（打开设置那一帧 3.5～8.6 毫秒，profile），测试环境里一直开着，
/// 用户那边不知道。启动时、开关变化时往 `Moduo.exe` 旁边 `logs\semantics.log` 写一行：时间、开或关，别的不写。
abstract final class MoSemanticsLog {
  static bool _started = false;

  static void start() {
    if (_started || kIsWeb) return;
    _started = true;
    final b = SemanticsBinding.instance;
    _write('启动 ${b.semanticsEnabled ? '开' : '关'}');
    b.addSemanticsEnabledListener(() => _write('变成 ${SemanticsBinding.instance.semanticsEnabled ? '开' : '关'}'));
  }

  static void _write(String what) {
    try {
      final dir = Directory('${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}logs');
      dir.createSync(recursive: true);
      final f = File('${dir.path}${Platform.pathSeparator}semantics.log');
      if (f.existsSync() && f.lengthSync() > 256 * 1024) f.writeAsStringSync('');
      final t = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      f.writeAsStringSync('${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)} 语义树 $what\n',
          mode: FileMode.append);
    } catch (_) {}
  }
}
