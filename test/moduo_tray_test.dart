import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/platform/mo_profile.dart';
import 'package:nipaplay/moduo/shell/mo_tray.dart';
import 'package:nipaplay/services/desktop_exit_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 托盘和关窗口（托盘菜单只有「打开摩多」「退出」，
/// 「关闭窗口后继续在后台运行」默认开）。托盘本身是系统行为，界面测试覆盖不到。
void main() {
  test('托盘菜单只有「打开摩多」和「退出」；有任务时写「退出（停止下载和做种）」；退出中两项都灰', () {
    final items = moTrayMenu();
    expect(items.map((i) => i.toString()), ['打开摩多', '---', '退出']);
    expect(items.first.key, 'show');
    expect(items.last.key, 'exit');
    expect(moTrayMenu(hasTasks: true).last.label, '退出（停止下载和做种）');
    expect(moTrayMenu(hasTasks: true, quitting: true).map((i) => i.toString()),
        ['打开摩多（灰）', '---', '退出（停止下载和做种）（灰）']);
  });

  test('提示文字：默认配置「摩多」，测试配置「摩多 [test]」', () {
    addTearDown(() => MoProfile.debugSetName(null));
    MoProfile.debugSetName(null);
    expect(MoTrayText.tooltip(), '摩多');
    MoProfile.debugSetName('test');
    expect(MoTrayText.tooltip(), '摩多 [test]');
    // 下载器在运行、有任务时多一行上下行速度。
    expect(MoTrayText.tooltip('↓ 3.2 MB/s · ↑ 1.1 MB/s'), '摩多 [test]\n↓ 3.2 MB/s · ↑ 1.1 MB/s');
    // 退出途中等下载器存完的那几秒。
    expect(MoTrayText.quittingTooltip(downloader: true), '摩多 [test]\n正在退出，保存下载进度');
    expect(MoTrayText.quittingTooltip(downloader: false), '摩多 [test]\n正在退出');
  });

  group('关闭窗口后继续在后台运行', () {
    test('默认开；以前选「每次都问」「缩到系统托盘」的也是开', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await DesktopExitPreferences.keepRunningInBackground(), isTrue);
      SharedPreferences.setMockInitialValues({DesktopExitPreferences.key: 'minimize'});
      expect(await DesktopExitPreferences.keepRunningInBackground(), isTrue);
    });

    test('以前选过「直接退出」的升级后是关', () async {
      SharedPreferences.setMockInitialValues({DesktopExitPreferences.key: 'close'});
      expect(await DesktopExitPreferences.keepRunningInBackground(), isFalse);
    });

    test('改了就记住；底座旧设置页的值跟着写', () async {
      SharedPreferences.setMockInitialValues({});
      await DesktopExitPreferences.setKeepRunningInBackground(false);
      expect(await DesktopExitPreferences.keepRunningInBackground(), isFalse);
      expect(await DesktopExitPreferences.load(), DesktopExitBehavior.closePlayer);
      await DesktopExitPreferences.setKeepRunningInBackground(true);
      expect(await DesktopExitPreferences.keepRunningInBackground(), isTrue);
      expect(await DesktopExitPreferences.load(), DesktopExitBehavior.minimizeToTrayOrTaskbar);
    });
  });
}
