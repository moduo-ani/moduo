import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:nipaplay/moduo/player/mo_player_ui_bridge.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';

/// 播放层里同一时间只开一个菜单或面板。
enum MoPlayerPopup {
  none,
  subtitles,
  audio,
  speed,
  episodes,
  settings,
  contextMenu,

  /// 截图键旁边小箭头开的菜单：带不带字幕。
  screenshot,
}

/// 播放设置面板的页签。
enum MoSettingsTab { picture, subtitleStyle, danmaku, info }

/// 播放层的界面状态：开着哪个菜单或面板、右键菜单的位置、OSD。
/// 播放本身的状态都在底座的 `VideoPlayerState` 里，这里不重复保存。
class MoPlayerUiController extends ChangeNotifier {
  MoPlayerUiController({this.osdHold = MoMotion.osdHold});

  final Duration osdHold;

  MoPlayerPopup _popup = MoPlayerPopup.none;
  MoSettingsTab _settingsTab = MoSettingsTab.picture;
  Offset? _contextMenuAt;
  MoOsdEvent? _osd;
  Timer? _osdTimer;
  int _hoverCount = 0;
  bool _disposed = false;

  /// 控制条上各个按钮的位置，菜单从对应按钮上方弹出。
  final Map<MoPlayerPopup, GlobalKey> anchors = <MoPlayerPopup, GlobalKey>{
    MoPlayerPopup.subtitles: GlobalKey(debugLabel: 'mo-subtitles'),
    MoPlayerPopup.audio: GlobalKey(debugLabel: 'mo-audio'),
    MoPlayerPopup.speed: GlobalKey(debugLabel: 'mo-speed'),
    MoPlayerPopup.episodes: GlobalKey(debugLabel: 'mo-episodes'),
    MoPlayerPopup.settings: GlobalKey(debugLabel: 'mo-settings'),
    MoPlayerPopup.screenshot: GlobalKey(debugLabel: 'mo-screenshot'),
  };

  /// 右下角浮件（跳过片头、下一集提示卡）的位置，用来把提示条叠在它上面。
  final GlobalKey floatsKey = GlobalKey(debugLabel: 'mo-floats');

  MoPlayerPopup get popup => _popup;
  MoSettingsTab get settingsTab => _settingsTab;
  Offset? get contextMenuAt => _contextMenuAt;
  MoOsdEvent? get osd => _osd;

  bool get hasPopup => _popup != MoPlayerPopup.none;

  /// 鼠标停在控制条、标题条或面板上（这时控制层不隐藏）。
  bool get pointerOverControls => _hoverCount > 0;

  bool isOpen(MoPlayerPopup popup) => _popup == popup;

  /// 再点一次同一个按钮就关掉。
  void toggle(MoPlayerPopup popup) {
    if (_popup == popup) {
      close();
    } else {
      open(popup);
    }
  }

  void open(MoPlayerPopup popup) {
    if (_popup == popup && popup != MoPlayerPopup.contextMenu) return;
    _popup = popup;
    if (popup != MoPlayerPopup.contextMenu) _contextMenuAt = null;
    _notify();
  }

  void openSettings(MoSettingsTab tab) {
    _settingsTab = tab;
    _popup = MoPlayerPopup.settings;
    _contextMenuAt = null;
    _notify();
  }

  void selectSettingsTab(MoSettingsTab tab) {
    if (_settingsTab == tab) return;
    _settingsTab = tab;
    _notify();
  }

  /// [localPosition] 是相对播放层左上角的位置。
  void openContextMenu(Offset localPosition) {
    _contextMenuAt = localPosition;
    _popup = MoPlayerPopup.contextMenu;
    _notify();
  }

  void close() {
    if (_popup == MoPlayerPopup.none) return;
    _popup = MoPlayerPopup.none;
    _contextMenuAt = null;
    _notify();
  }

  void showOsd(MoOsdEvent event) {
    _osd = event;
    _osdTimer?.cancel();
    _osdTimer = Timer(osdHold, () {
      _osd = null;
      _notify();
    });
    _notify();
  }

  void hoverEnter() {
    _hoverCount++;
    if (_hoverCount == 1) _notify();
  }

  void hoverExit() {
    if (_hoverCount == 0) return;
    _hoverCount--;
    if (_hoverCount == 0) _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _osdTimer?.cancel();
    super.dispose();
  }
}

/// 让播放层里的子组件拿到 [MoPlayerUiController]。
class MoPlayerUiScope extends InheritedNotifier<MoPlayerUiController> {
  const MoPlayerUiScope({
    super.key,
    required MoPlayerUiController controller,
    required super.child,
  }) : super(notifier: controller);

  static MoPlayerUiController of(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<MoPlayerUiScope>();
    assert(scope != null, 'MoPlayerUiScope not found');
    return scope!.notifier!;
  }

  static MoPlayerUiController read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<MoPlayerUiScope>();
    return scope!.notifier!;
  }
}
