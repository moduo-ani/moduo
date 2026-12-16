import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/player/mo_hotkeys.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_text.dart' show moKeyLabel;
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/utils/hotkey_service.dart';

/// 快捷键表的一行：一个名字，对应一个或几个动作（「快退 / 快进」两个键）。
class MoShortcutRow {
  const MoShortcutRow(this.label, this.actions);

  final String label;
  final List<String> actions;
}

/// 快捷键页的分组和行（「播放」「字幕和音轨」两组；其余的
/// 底座动作接在对应分组后面）。隐藏的动作（[moHiddenHotkeyActions]）不列。
List<(String, List<MoShortcutRow>)> moShortcutGroups() {
  const all = <(String, List<MoShortcutRow>)>[
    ('播放', <MoShortcutRow>[
      MoShortcutRow('播放 / 暂停', ['play_pause']),
      MoShortcutRow('快退 / 快进', ['rewind', 'forward']),
      MoShortcutRow('大步快退 / 快进（30 秒）', ['seek_backward_large', 'seek_forward_large']),
      MoShortcutRow('上一集 / 下一集', ['previous_episode', 'next_episode']),
      MoShortcutRow('音量加 / 减', ['volume_up', 'volume_down']),
      MoShortcutRow('静音', ['toggle_mute']),
      MoShortcutRow('全屏', ['fullscreen']),
      MoShortcutRow('截图', ['screenshot']),
      MoShortcutRow('原画截图', ['screenshot_original']),
      MoShortcutRow('倍速加 / 减 / 重置', ['speed_up', 'speed_down', 'speed_reset']),
      MoShortcutRow('跳过片头片尾', ['skip']),
      MoShortcutRow('逐帧后退 / 前进', ['step_backward', 'step_forward']),
      MoShortcutRow('选集面板', ['toggle_episode_panel']),
      MoShortcutRow('播放设置', ['toggle_settings_panel']),
      MoShortcutRow('窗口置顶', ['toggle_always_on_top']),
      MoShortcutRow('窗口适配视频大小', ['resize_to_video']),
      MoShortcutRow('画中画', ['toggle_picture_in_picture']),
      MoShortcutRow('独立播放窗口', ['toggle_detached_player']),
      MoShortcutRow('播放统计', ['toggle_playback_stats']),
    ]),
    ('字幕和音轨', <MoShortcutRow>[
      MoShortcutRow('切换字幕轨', ['cycle_subtitle_track']),
      MoShortcutRow('显示或隐藏字幕', ['toggle_subtitles']),
      MoShortcutRow('字幕提前 / 延后 0.1 秒', ['subtitle_delay_minus', 'subtitle_delay_plus']),
      MoShortcutRow('字幕偏移归零', ['subtitle_delay_reset']),
      MoShortcutRow('切换音轨', ['cycle_audio_track']),
    ]),
    ('弹幕', <MoShortcutRow>[
      MoShortcutRow('显示或隐藏弹幕', ['toggle_danmaku']),
      MoShortcutRow('发送弹幕', ['send_danmaku']),
    ]),
  ];
  return <(String, List<MoShortcutRow>)>[
    for (final (group, rows) in all)
      if (rows.any((r) => r.actions.any((a) => !moHiddenHotkeyActions.contains(a))))
        (
          group,
          <MoShortcutRow>[
            for (final r in rows)
              if (r.actions.every((a) => !moHiddenHotkeyActions.contains(a))) r,
          ],
        ),
  ];
}

/// 一个动作单独的名字（冲突提示里用）。
String moShortcutActionName(String action) {
  for (final a in moHotkeyActions) {
    if (a.id == action) return a.label;
  }
  const names = <String, String>{
    'play_pause': '播放 / 暂停',
    'fullscreen': '全屏',
    'rewind': '快退',
    'forward': '快进',
    'toggle_danmaku': '显示或隐藏弹幕',
    'volume_up': '音量加',
    'volume_down': '音量减',
    'speed_up': '倍速加',
    'speed_down': '倍速减',
    'speed_reset': '倍速重置',
    'previous_episode': '上一集',
    'next_episode': '下一集',
    'send_danmaku': '发送弹幕',
    'skip': '跳过片头片尾',
    'step_forward': '逐帧前进',
    'step_backward': '逐帧后退',
    'resize_to_video': '窗口适配视频大小',
    'toggle_picture_in_picture': '画中画',
    'toggle_detached_player': '独立播放窗口',
  };
  return names[action] ?? action;
}

/// 按下的键 → 底座存的写法（`空格`、`Ctrl+←`、`PageUp`）。修饰键单独按下、
/// 认不出的键返回 null。修饰键顺序 Ctrl、Shift、Alt，和默认表一致。
String? moShortcutFromKeyEvent(
  PhysicalKeyboardKey key, {
  bool ctrl = false,
  bool shift = false,
  bool alt = false,
}) {
  final modifiers = <PhysicalKeyboardKey>{
    PhysicalKeyboardKey.shiftLeft,
    PhysicalKeyboardKey.shiftRight,
    PhysicalKeyboardKey.controlLeft,
    PhysicalKeyboardKey.controlRight,
    PhysicalKeyboardKey.altLeft,
    PhysicalKeyboardKey.altRight,
    PhysicalKeyboardKey.metaLeft,
    PhysicalKeyboardKey.metaRight,
  };
  if (modifiers.contains(key)) return null;
  final text = _keyText(key);
  if (text == null) return null;
  return <String>[
    if (ctrl) 'Ctrl',
    if (shift) 'Shift',
    if (alt) 'Alt',
    text,
  ].join('+');
}

String? _keyText(PhysicalKeyboardKey key) {
  final special = <PhysicalKeyboardKey, String>{
    PhysicalKeyboardKey.space: '空格',
    PhysicalKeyboardKey.enter: 'Enter',
    PhysicalKeyboardKey.arrowLeft: '←',
    PhysicalKeyboardKey.arrowRight: '→',
    PhysicalKeyboardKey.arrowUp: '↑',
    PhysicalKeyboardKey.arrowDown: '↓',
    PhysicalKeyboardKey.pageUp: 'PageUp',
    PhysicalKeyboardKey.pageDown: 'PageDown',
    PhysicalKeyboardKey.home: 'Home',
    PhysicalKeyboardKey.end: 'End',
    PhysicalKeyboardKey.tab: 'Tab',
    PhysicalKeyboardKey.backspace: '退格',
    PhysicalKeyboardKey.delete: 'Del',
    PhysicalKeyboardKey.insert: 'Ins',
    PhysicalKeyboardKey.semicolon: ';',
    PhysicalKeyboardKey.equal: '=',
    PhysicalKeyboardKey.comma: ',',
    PhysicalKeyboardKey.minus: '-',
    PhysicalKeyboardKey.period: '.',
    PhysicalKeyboardKey.slash: '/',
    PhysicalKeyboardKey.backquote: '`',
    PhysicalKeyboardKey.bracketLeft: '[',
    PhysicalKeyboardKey.backslash: '\\',
    PhysicalKeyboardKey.bracketRight: ']',
    PhysicalKeyboardKey.quote: '\'',
  };
  final hit = special[key];
  if (hit != null) return hit;
  // 字母、数字、F1–F12 按 USB HID 码认：debugName 只在调试构建里有，发版构建里是 null（发版构建里
  // 字母键认不出来，mpv 接管时焦点在标题条上按 I 没反应，设置页录不了字母键）
  final usage = key.usbHidUsage;
  if (usage >= 0x00070004 && usage <= 0x0007001d) {        // A–Z
    return String.fromCharCode(0x41 + usage - 0x00070004);
  }
  if (usage >= 0x0007001e && usage <= 0x00070026) {        // 1–9
    return String.fromCharCode(0x31 + usage - 0x0007001e);
  }
  if (usage == 0x00070027) return '0';
  if (usage >= 0x0007003a && usage <= 0x00070045) {        // F1–F12
    return 'F${usage - 0x0007003a + 1}';
  }
  return null;
}

/// 快捷键在设置页上的写法：`Page Up`、`Ctrl ←`、`空格`。
String moShortcutDisplay(String stored) => stored.isEmpty ? '' : moKeyLabel(stored);

/// 读写快捷键的接口（测试时换成假的）。
abstract class MoShortcutStore implements Listenable {
  Map<String, String> get all;
  Future<void> set(String action, String shortcut);
}

class _HotkeyServiceStore implements MoShortcutStore {
  _HotkeyServiceStore(this._service);

  final HotkeyService _service;

  @override
  Map<String, String> get all => _service.allShortcuts;

  @override
  Future<void> set(String action, String shortcut) =>
      _service.updateShortcut(action, shortcut);

  @override
  void addListener(VoidCallback listener) => _service.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _service.removeListener(listener);
}

/// 快捷键页：搜索、全部恢复默认、两组按键表。点按键进入录入状态（青色
/// 边框「请按下新的按键…」），按下即生效；和别的动作冲突时在这一行下面提示，
/// 选覆盖还是取消。
class MoShortcutsPage extends StatefulWidget {
  const MoShortcutsPage({super.key, this.store});

  final MoShortcutStore? store;

  /// 正在录入新按键：外框的全局快捷键（`F6`、`Alt ←` 这些）这时让开。
  static final ValueNotifier<bool> recording = ValueNotifier<bool>(false);

  @override
  State<MoShortcutsPage> createState() => _MoShortcutsPageState();
}

class _MoShortcutsPageState extends State<MoShortcutsPage> {
  late final MoShortcutStore _store =
      widget.store ?? _HotkeyServiceStore(HotkeyService());
  final TextEditingController _search = TextEditingController();
  final FocusNode _keyFocus = FocusNode(debugLabel: 'mo-shortcut-recorder');
  String? _recordingAction;

  String? get _recording => _recordingAction;
  set _recording(String? value) {
    _recordingAction = value;
    MoShortcutsPage.recording.value = value != null;
  }

  /// 冲突待确认：（要改的动作、新键、已经占用它的动作）。
  (String, String, String)? _conflict;

  @override
  void initState() {
    super.initState();
    _store.addListener(_changed);
    _search.addListener(_changed);
  }

  @override
  void dispose() {
    _store.removeListener(_changed);
    if (_recordingAction != null) MoShortcutsPage.recording.value = false;
    _search.dispose();
    _keyFocus.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _startRecording(String action) {
    setState(() {
      _recording = action;
      _conflict = null;
    });
    _keyFocus.requestFocus();
  }

  void _cancel() => setState(() {
        _recording = null;
        _conflict = null;
      });

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final action = _recording;
    if (action == null) return KeyEventResult.ignored;
    if (event is! KeyDownEvent) return KeyEventResult.handled;
    if (event.physicalKey == PhysicalKeyboardKey.escape) {
      _cancel();
      return KeyEventResult.handled;
    }
    final keyboard = HardwareKeyboard.instance;
    final shortcut = moShortcutFromKeyEvent(
      event.physicalKey,
      ctrl: keyboard.isControlPressed,
      shift: keyboard.isShiftPressed,
      alt: keyboard.isAltPressed,
    );
    if (shortcut == null) return KeyEventResult.handled;
    unawaited(_apply(action, shortcut));
    return KeyEventResult.handled;
  }

  Future<void> _apply(String action, String shortcut) async {
    String? owner;
    _store.all.forEach((key, value) {
      if (key != action && value == shortcut && !moHiddenHotkeyActions.contains(key)) {
        owner = key;
      }
    });
    if (owner != null) {
      setState(() {
        _recording = null;
        _conflict = (action, shortcut, owner!);
      });
      return;
    }
    setState(() => _recording = null);
    await _store.set(action, shortcut);
  }

  Future<void> _overwrite() async {
    final conflict = _conflict;
    if (conflict == null) return;
    final (action, shortcut, owner) = conflict;
    setState(() => _conflict = null);
    // 原来用这个键的动作改成「未设置」，不出现两个动作抢一个键。
    await _store.set(owner, '');
    await _store.set(action, shortcut);
  }

  Future<void> _resetAll() async {
    final ok = await moConfirm(
      context,
      title: '恢复所有快捷键的默认键位？',
      body: '改过的键位都会恢复默认，不能撤销',
      confirmLabel: '恢复默认',
    );
    if (!ok) return;
    for (final entry in moDefaultShortcuts.entries) {
      await _store.set(entry.key, entry.value);
    }
    _cancel();
  }

  bool _matches(MoShortcutRow row, String query) {
    if (query.isEmpty) return true;
    final q = query.toLowerCase();
    if (row.label.toLowerCase().contains(q)) return true;
    for (final a in row.actions) {
      final key = _store.all[a] ?? '';
      if (key.toLowerCase().contains(q) ||
          moShortcutDisplay(key).toLowerCase().contains(q)) {
        return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim();
    final groups = <Widget>[];
    var first = true;
    for (final (group, rows) in moShortcutGroups()) {
      final visible = rows.where((r) => _matches(r, query)).toList();
      if (visible.isEmpty) continue;
      groups.add(MoSetGroup(group, first: first));
      first = false;
      groups.add(MoSetCard(children: [
        for (final row in visible) _buildRow(context, row),
      ]));
    }
    final c = context.mo;
    return Focus(
      focusNode: _keyFocus,
      onKeyEvent: _onKey,
      child: MoSetBody(
        title: '快捷键',
        lead: '点右边的按键，再按新的组合键',
        children: [
          Row(
            children: [
              MoTextInput(
                key: const ValueKey('mo-shortcuts-search'),
                controller: _search,
                width: 280,
                icon: Icons.search_rounded,
                hint: '搜索动作或按键',
              ),
              const Spacer(),
              // 幽灵键：往右挪它看不见的内边距，字的右边缘落在卡片外边缘上。
              moFlushEnd(MoButton(
                key: const ValueKey('mo-shortcuts-reset'),
                label: '全部恢复默认',
                kind: MoButtonKind.ghost,
                onTap: () => unawaited(_resetAll()),
              )),
            ],
          ),
          const SizedBox(height: MoSpace.s6),
          if (groups.isEmpty)
            Text('没有符合的动作或按键',
                style: MoText.bodySm.copyWith(color: c.textTertiary))
          else
            ...groups,
        ],
      ),
    );
  }

  Widget _buildRow(BuildContext context, MoShortcutRow row) {
    final c = context.mo;
    final recordingHere = row.actions.contains(_recording);
    final conflict = _conflict;
    final conflictHere = conflict != null && row.actions.contains(conflict.$1);
    final keys = <Widget>[];
    for (final action in row.actions) {
      if (keys.isNotEmpty) keys.add(const SizedBox(width: MoSpace.s2));
      if (_recording == action) {
        keys.add(_MoRecordingChip(key: ValueKey('mo-shortcut-rec-$action')));
        keys.add(const SizedBox(width: MoSpace.s4));
        keys.add(MoButton(
          label: '取消',
          kind: MoButtonKind.ghost,
          small: true,
          onTap: _cancel,
        ));
      } else {
        keys.add(_MoKeyChip(
          key: ValueKey('mo-shortcut-$action'),
          label: moShortcutDisplay(_store.all[action] ?? ''),
          tooltip: '改「${moShortcutActionName(action)}」的按键',
          onTap: () => _startRecording(action),
        ));
      }
    }
    // 全屏的固定备用键 F：不能改，别的动作用了 F 时不出现（它会让位）。
    if (row.actions.contains('fullscreen') &&
        _recording != 'fullscreen' &&
        HotkeyService.moFullscreenBackupKeyAvailable(_store.all)) {
      keys.add(const SizedBox(width: MoSpace.s2));
      keys.add(const _MoFixedKeyChip(
        key: ValueKey('mo-shortcut-fullscreen-backup'),
        label: 'F',
        tooltip: '固定的备用键，不可修改；F 被其他动作占用时无效',
      ));
    }
    Widget? below;
    if (conflictHere) {
      below = Row(
        children: [
          Expanded(
            child: Text(
              '「${moShortcutDisplay(conflict.$2)}」已用于「${moShortcutActionName(conflict.$3)}」，覆盖后该项变为未设置',
              style: MoText.caption.copyWith(color: c.statusWarning),
            ),
          ),
          const SizedBox(width: MoSpace.s4),
          MoButton(label: '取消', kind: MoButtonKind.ghost, small: true, onTap: _cancel),
          const SizedBox(width: MoSpace.s4),
          MoButton(
            key: const ValueKey('mo-shortcut-overwrite'),
            label: '覆盖',
            small: true,
            onTap: () => unawaited(_overwrite()),
          ),
        ],
      );
    }
    return Container(
      color: recordingHere ? c.stateHover : null,
      constraints: const BoxConstraints(minHeight: 40),
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(row.label,
                    style: MoText.bodySm.copyWith(color: c.textPrimary)),
              ),
              ...keys,
            ],
          ),
          if (below != null) ...[const SizedBox(height: MoSpace.s3), below],
        ],
      ),
    );
  }
}

/// 表里的一个按键（`.keys-table .kbd`）：高 22、12 号字、`text.primary`；可以点。
/// 没设置时写「未设置」。
class _MoKeyChip extends StatelessWidget {
  const _MoKeyChip({super.key, required this.label, required this.tooltip, required this.onTap});

  final String label;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final empty = label.isEmpty;
    return MoPressable(
      onTap: onTap,
      tooltip: tooltip,
      semanticLabel: tooltip,
      builder: (context, state) => Container(
        height: 22,
        padding: const EdgeInsets.symmetric(horizontal: 5),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: state.hovered ? c.stateHover : Colors.transparent,
          border: Border.all(color: state.hovered ? c.borderStrong : c.borderDefault),
          borderRadius: BorderRadius.circular(MoRadius.sm),
        ),
        // 方向键画成 12 的图标（箭头字符比键帽中心低 2）。
        child: empty
            ? Text('未设置', style: MoText.caption.copyWith(color: c.textTertiary))
            : MoKeyLabel(label, style: MoText.caption.copyWith(color: c.textPrimary)),
      ),
    );
  }
}

/// 不能改的按键（全屏的备用键 `F`）：和 [_MoKeyChip] 一样的框，字用
/// `text.secondary`，点不了。
class _MoFixedKeyChip extends StatelessWidget {
  const _MoFixedKeyChip({super.key, required this.label, required this.tooltip});

  final String label;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Tooltip(
      message: tooltip,
      child: Container(
        height: 22,
        padding: const EdgeInsets.symmetric(horizontal: 5),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border.all(color: c.borderSubtle),
          borderRadius: BorderRadius.circular(MoRadius.sm),
        ),
        child: MoKeyLabel(label, style: MoText.caption.copyWith(color: c.textSecondary)),
      ),
    );
  }
}

/// 录入状态（`.keys-table .rec`）：青色边框加「请按下新的按键…」。
class _MoRecordingChip extends StatelessWidget {
  const _MoRecordingChip({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border.all(color: c.accentDefault, width: 2),
        borderRadius: BorderRadius.circular(MoRadius.sm),
      ),
      child: Text('请按下新的按键…',
          style: MoText.caption.copyWith(color: c.accentText)),
    );
  }
}
