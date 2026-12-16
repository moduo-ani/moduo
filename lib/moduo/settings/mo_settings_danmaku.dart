import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/danmaku/mo_danmaku_prefs.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_danmaku_page.dart' show MoDanmakuRanges;
import 'package:nipaplay/moduo/player/ui/mo_player_text.dart';
import 'package:nipaplay/moduo/settings/mo_settings_player_model.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/plugins/plugin_service.dart';
import 'package:provider/provider.dart';

/// 「屏蔽敏感词」开关背后的东西：底座内置的敏感词过滤插件开没开（插件页不露出来，
/// 只给这一个开关）。测试换成替身。
abstract class MoDanmakuFilterSwitch implements Listenable {
  bool get enabled;
  Future<void> setEnabled(bool value);
}

class _MoPluginFilterSwitch implements MoDanmakuFilterSwitch {
  _MoPluginFilterSwitch(this.service);

  final PluginService service;

  @override
  void addListener(VoidCallback listener) => service.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => service.removeListener(listener);

  /// 插件表还没读出来时照默认（开着）显示。
  @override
  bool get enabled {
    final known = service.plugins.any((p) => p.manifest.id == MoDanmakuPrefs.sensitiveFilterPluginId);
    return !known || service.isPluginEnabled(MoDanmakuPrefs.sensitiveFilterPluginId);
  }

  @override
  Future<void> setEnabled(bool value) =>
      service.setPluginEnabled(MoDanmakuPrefs.sensitiveFilterPluginId, value);
}

/// 屏蔽词的存法：底座只认 `名字/正则/`（名字不能空）当正则，界面上让人写 `/正则/`。
abstract final class MoBlockWordFormat {
  static const String regexName = '正则';

  /// 界面上写的 → 存的。写成 `/…/` 的换成底座的正则写法；正则写错时抛 [FormatException]。
  static String toStored(String input) {
    final w = input.trim();
    final m = RegExp(r'^/(.+)/$').firstMatch(w);
    if (m == null) return w;
    RegExp(m.group(1)!); // 写错时抛 FormatException
    return '$regexName/${m.group(1)}/';
  }

  /// 存的 → 界面上显示的。底座正则写法（`名字/正则/`）显示成 `/正则/`。
  static String toDisplay(String stored) {
    final parts = stored.split('/');
    if (parts.length >= 3 && parts.first.isNotEmpty && parts.last.isEmpty) {
      return '/${stored.substring(stored.indexOf('/') + 1, stored.length - 1)}/';
    }
    return stored;
  }
}

/// 设置 › 弹幕：显示、类型、屏蔽词、本地弹幕四张卡片。
class MoDanmakuSettingsPage extends StatefulWidget {
  const MoDanmakuSettingsPage({super.key, this.filterSwitch});

  /// 测试用：「屏蔽敏感词」背后的开关；不给时用底座的插件服务。
  final MoDanmakuFilterSwitch? filterSwitch;

  @override
  State<MoDanmakuSettingsPage> createState() => _MoDanmakuSettingsPageState();
}

class _MoDanmakuSettingsPageState extends State<MoDanmakuSettingsPage> {
  final TextEditingController _word = TextEditingController();
  bool? _autoLoad;
  bool _badRegex = false;
  MoDanmakuFilterSwitch? _filter;

  @override
  void initState() {
    super.initState();
    unawaited(MoDanmakuPrefs.autoLoadLocal().then((v) {
      if (mounted) setState(() => _autoLoad = v);
    }));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_filter != null) return;
    final custom = widget.filterSwitch;
    if (custom != null) {
      _filter = custom;
    } else {
      final service = Provider.of<PluginService?>(context, listen: false);
      if (service != null) _filter = _MoPluginFilterSwitch(service);
    }
    _filter?.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _filter?.removeListener(_refresh);
    _word.dispose();
    super.dispose();
  }

  Future<void> _addWord(MoPlayerSettings vs) async {
    final input = _word.text.trim();
    if (input.isEmpty) return;
    final String stored;
    try {
      stored = MoBlockWordFormat.toStored(input);
    } on FormatException {
      setState(() => _badRegex = true);
      return;
    }
    final words = vs.danmakuBlockWords;
    if (!words.contains(stored)) await vs.setDanmakuBlockWords(<String>[...words, stored]);
    _word.clear();
    if (mounted) setState(() => _badRegex = false);
  }

  Future<void> _removeWord(MoPlayerSettings vs, String w) async {
    await vs.setDanmakuBlockWords(vs.danmakuBlockWords.where((x) => x != w).toList());
    if (mounted) setState(() {});
  }

  /// 「恢复默认」：只恢复不透明度、字号、速度、显示区域（底座的默认值；字号 0 是跟着默认字号）。
  Future<void> _resetDisplay(MoPlayerSettings vs) async {
    await vs.setDanmakuOpacity(1.0);
    await vs.setDanmakuFontSize(0);
    await vs.setDanmakuSpeedMultiplier(1.0);
    await vs.setDanmakuDisplayArea(1.0);
  }

  @override
  Widget build(BuildContext context) {
    final vs = MoPlayerSettings.of(context);
    final c = context.mo;
    final area = MoDanmakuRanges.snapArea(vs.danmakuDisplayArea);
    final words = vs.danmakuBlockWords;
    final filter = _filter;
    return MoSetBody(
      title: '弹幕',
      lead: '弹幕的显示和屏蔽，对所有视频生效',
      children: [
        MoSetGroup(
          MoPlayerText.danmakuDisplayGroup,
          first: true,
          trailing: MoButton(
            key: const ValueKey('mo-dm-reset'),
            label: MoPlayerText.resetDefaults,
            kind: MoButtonKind.ghost,
            small: true,
            onTap: () => unawaited(_resetDisplay(vs)),
          ),
        ),
        MoSetCard(children: [
          MoSetRow(
            key: const ValueKey('mo-dm-visible'),
            title: MoPlayerText.showDanmaku,
            description: '播放时按 D 也能切换',
            trailing: MoSwitch(
              value: vs.danmakuVisible,
              semanticLabel: MoPlayerText.showDanmaku,
              onChanged: (v) => unawaited(vs.setDanmakuVisible(v)),
            ),
          ),
          MoSetRow(
            key: const ValueKey('mo-dm-opacity'),
            title: MoPlayerText.opacity,
            trailing: MoSetSlider(
              // 存着的值比 10% 小时滑条停在 10%，不改存的值，动了滑条才写。
              value: vs.danmakuOpacity.clamp(MoDanmakuRanges.minOpacity, MoDanmakuRanges.maxOpacity),
              min: MoDanmakuRanges.minOpacity,
              max: MoDanmakuRanges.maxOpacity,
              divisions: 18,
              format: (v) => '${(v * 100).round()}%',
              onChangeEnd: (v) => unawaited(vs.setDanmakuOpacity(MoDanmakuRanges.snapOpacity(v))),
            ),
          ),
          MoSetRow(
            key: const ValueKey('mo-dm-font'),
            title: MoPlayerText.fontSize,
            trailing: MoSetSlider(
              value: vs.danmakuFontSize.clamp(MoDanmakuRanges.minFontSize, MoDanmakuRanges.maxFontSize),
              min: MoDanmakuRanges.minFontSize,
              max: MoDanmakuRanges.maxFontSize,
              divisions: (MoDanmakuRanges.maxFontSize - MoDanmakuRanges.minFontSize).round(),
              format: (v) => '${v.round()}',
              onChangeEnd: (v) => unawaited(vs.setDanmakuFontSize(v.roundToDouble())),
            ),
          ),
          MoSetRow(
            key: const ValueKey('mo-dm-speed'),
            title: MoPlayerText.danmakuSpeed,
            description: '滚动弹幕飘过画面的快慢',
            trailing: MoSetSlider(
              value: vs.danmakuSpeedMultiplier.clamp(MoDanmakuRanges.minSpeed, MoDanmakuRanges.maxSpeed),
              min: MoDanmakuRanges.minSpeed,
              max: MoDanmakuRanges.maxSpeed,
              divisions: 15,
              format: moFormatRate,
              onChangeEnd: (v) => unawaited(vs.setDanmakuSpeedMultiplier((v * 10).round() / 10)),
            ),
          ),
          MoSetRow(
            key: const ValueKey('mo-dm-area'),
            title: MoPlayerText.displayArea,
            description: '弹幕最多占画面上面多大一块',
            trailing: MoSelect<double>(
              value: area,
              semanticLabel: MoPlayerText.displayArea,
              options: [
                for (final a in MoDanmakuRanges.areas) MoSelectOption(a, MoPlayerText.displayAreaLabel(a)),
              ],
              onChanged: (v) => unawaited(vs.setDanmakuDisplayArea(v)),
            ),
          ),
          MoSetRow(
            key: const ValueKey('mo-dm-merge'),
            title: '合并重复弹幕',
            description: '内容完全相同的弹幕只显示一条，后面写上条数',
            trailing: MoSwitch(
              value: vs.mergeDanmaku,
              semanticLabel: '合并重复弹幕',
              onChanged: (v) => unawaited(vs.setMergeDanmaku(v)),
            ),
          ),
        ]),
        const MoSetGroup('类型'),
        MoSetCard(children: [
          for (final (key, title, blocked, set) in <(String, String, bool, Future<void> Function(bool))>[
            ('mo-dm-scroll', '滚动弹幕', vs.blockScrollDanmaku, vs.setBlockScrollDanmaku),
            ('mo-dm-top', '顶部弹幕', vs.blockTopDanmaku, vs.setBlockTopDanmaku),
            ('mo-dm-bottom', '底部弹幕', vs.blockBottomDanmaku, vs.setBlockBottomDanmaku),
          ])
            MoSetRow(
              key: ValueKey(key),
              title: title,
              // 开 = 显示；存的还是底座的「屏蔽」，只在界面上反过来。
              trailing: MoSwitch(
                value: !blocked,
                semanticLabel: title,
                onChanged: (v) => unawaited(set(!v)),
              ),
            ),
        ]),
        const MoSetGroup('屏蔽'),
        MoSetCard(children: [
          MoSetRow(
            key: const ValueKey('mo-dm-sensitive'),
            title: '屏蔽敏感词',
            description: '不显示含有常见敏感词的弹幕',
            trailing: MoSwitch(
              value: filter?.enabled ?? true,
              semanticLabel: '屏蔽敏感词',
              onChanged: filter == null ? null : (v) => unawaited(filter.setEnabled(v)),
            ),
          ),
          MoSetRow(
            key: const ValueKey('mo-dm-words'),
            title: '屏蔽词',
            description: '含有这些词的弹幕不显示。写成 /…/ 的按正则匹配。',
            stack: true,
            below: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  MoTextInput(
                    key: const ValueKey('mo-dm-word-input'),
                    controller: _word,
                    hint: '要屏蔽的词',
                    width: 280,
                    error: _badRegex,
                    onChanged: (_) {
                      if (_badRegex) setState(() => _badRegex = false);
                    },
                    onSubmitted: (_) => unawaited(_addWord(vs)),
                  ),
                  const SizedBox(width: MoSpace.s3),
                  MoButton(
                    key: const ValueKey('mo-dm-word-add'),
                    label: '添加',
                    onTap: () => unawaited(_addWord(vs)),
                  ),
                ]),
                if (_badRegex)
                  Padding(
                    padding: const EdgeInsets.only(top: MoSpace.s2),
                    child: Text('这个正则写得不对',
                        key: const ValueKey('mo-dm-word-error'),
                        style: MoText.caption.copyWith(color: c.statusDanger)),
                  ),
                if (words.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: MoSpace.s4),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final w in words)
                          _MoWordChip(
                            key: ValueKey('mo-dm-word-$w'),
                            label: MoBlockWordFormat.toDisplay(w),
                            onDelete: () => unawaited(_removeWord(vs, w)),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ]),
        const MoSetGroup('本地弹幕'),
        MoSetCard(children: [
          MoSetRow(
            key: const ValueKey('mo-dm-autoload'),
            title: '自动载入同名弹幕文件',
            description: '打开视频时，载入同一个文件夹里同名的 XML 或 JSON 文件',
            trailing: MoSwitch(
              value: _autoLoad ?? true,
              semanticLabel: '自动载入同名弹幕文件',
              onChanged: _autoLoad == null
                  ? null
                  : (v) {
                      setState(() => _autoLoad = v);
                      unawaited(MoDanmakuPrefs.setAutoLoadLocal(v));
                    },
            ),
          ),
        ]),
      ],
    );
  }
}

/// 屏蔽词的小块（标签带删除键，只在这里用）：高 24、圆角 4、灰底、12 号字，
/// 左内边距 8，右边 20 的「×」；最宽 240，放不下末尾省略，完整的放 tooltip。
class _MoWordChip extends StatelessWidget {
  const _MoWordChip({super.key, required this.label, required this.onDelete});

  final String label;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Tooltip(
      message: label,
      waitDuration: const Duration(milliseconds: 600),
      child: Container(
        height: 24,
        constraints: const BoxConstraints(maxWidth: 240),
        padding: const EdgeInsets.only(left: 8),
        decoration: BoxDecoration(color: c.surfaceSunken, borderRadius: BorderRadius.circular(4)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MoText.caption.copyWith(fontSize: 12, color: c.textSecondary),
              ),
            ),
            Tooltip(
              message: '删除',
              child: InkWell(
                onTap: onDelete,
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  width: 20,
                  height: 24,
                  child: Icon(Icons.close_rounded, size: 14, color: c.textTertiary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
