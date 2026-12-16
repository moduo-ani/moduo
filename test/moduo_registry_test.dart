import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/platform/mo_registry.dart';

void main() {
  test('直接读注册表的代理设置和 reg query 读出来的一样（冷启动时不再起 reg）', () async {
    final direct = moInternetSettingsRegText();
    expect(direct, isNotNull);
    final r = await Process.run('reg', [r'query', r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings'],
        stdoutEncoding: systemEncoding);
    final viaReg = MoSystemProxy.parseReg('${r.stdout}');
    final viaDirect = MoSystemProxy.parseReg(direct!);
    expect(viaDirect.enabled, viaReg.enabled);
    expect(viaDirect.server, viaReg.server);
    expect(viaDirect.bypass, viaReg.bypass);
    expect(viaDirect.autoConfigUrl, viaReg.autoConfigUrl);
  }, skip: !Platform.isWindows);
}
