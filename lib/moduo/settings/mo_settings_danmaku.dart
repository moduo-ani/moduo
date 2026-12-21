import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/danmaku/mo_danmaku_prefs.dart';
import 'package:nipaplay/moduo/danmaku/mo_danmaku_source.dart';
import 'package:nipaplay/moduo/danmaku/mo_danmaku_style.dart';
import 'package:nipaplay/moduo/danmaku/mo_online_danmaku_service.dart';
import 'package:nipaplay/moduo/download/mo_qbit_managed_section.dart' show MoCardNote, MoDotState, MoDotTone, MoStateRow;
import 'package:nipaplay/moduo/player/ui/mo_player_danmaku_page.dart' show MoDanmakuRanges;
import 'package:nipaplay/moduo/player/ui/mo_player_text.dart';
import 'package:nipaplay/moduo/settings/mo_danmaku_preview.dart';
import 'package:nipaplay/moduo/settings/mo_danmaku_settings_tab.dart';
import 'package:nipaplay/moduo/settings/mo_settings_page.dart' show MoSettingsPageIds;
import 'package:nipaplay/moduo/settings/mo_settings_player_model.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/moduo/widgets/mo_page_tabs.dart';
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

/// 设置 › 弹幕「在线弹幕」一组的文案。来源标注在 [MoDandanSource]。
abstract final class MoOnlineDanmakuText {
  static const String title = '在线弹幕';
  static const String description = '播放认出来的集时取弹幕。只发送番剧的 Bangumi 条目号和弹弹play 的集编号，不发送文件名';
  static const String connection = '连接方式';
  static const String direct = '直连弹弹play';
  static const String directHint = '用本机的弹弹play 密钥文件';
  static const String notConfigured = '没有配置';
  static const String notConfiguredHint = '没有本机的密钥文件';
  static const String chConvert = '转成简体';
  static const String chConvertHint = '繁体弹幕显示成简体';
  static const String openNetwork = '网络设置';

  /// [builtInKey]：用的是随摩多带的密钥，用户改不了，不提密钥。
  static String failed(MoDanmakuFailure f, String host, {bool builtInKey = false}) => switch (f) {
        MoDanmakuFailure.unreachable => '连不上 $host，可能需要代理',
        MoDanmakuFailure.denied => '弹弹play 拒绝了请求，${builtInKey ? '' : '密钥或'}电脑时间可能不对',
        MoDanmakuFailure.quota => '今天的在线弹幕次数用完了',
        MoDanmakuFailure.busy => '请求太频繁，稍后再试',
        MoDanmakuFailure.server => '弹弹play 那边出错了，稍后再试',
        MoDanmakuFailure.internal => '上次没有取到弹幕',
      };
}

/// 设置 › 弹幕：样式、位置和速度、屏蔽、来源四个页签（[MoDanmakuSettingsTab]）。
class MoDanmakuSettingsPage extends StatefulWidget {
  const MoDanmakuSettingsPage({super.key, this.filterSwitch, this.online, this.style});

  /// 测试用：「屏蔽敏感词」背后的开关；不给时用底座的插件服务。
  final MoDanmakuFilterSwitch? filterSwitch;

  /// 测试用：在线弹幕；不给时用 [MoOnlineDanmaku.instance]。
  final MoOnlineDanmaku? online;

  /// 测试用：粗体、白色、同屏最多那几项；不给时用 [MoDanmakuStyle.instance]。
  final MoDanmakuStyle? style;

  @override
  State<MoDanmakuSettingsPage> createState() => _MoDanmakuSettingsPageState();
}

class _MoDanmakuSettingsPageState extends State<MoDanmakuSettingsPage> {
  final TextEditingController _word = TextEditingController();
  bool? _autoLoad;
  bool _badRegex = false;
  MoDanmakuFilterSwitch? _filter;
  MoDanmakuSettingsTab _tab = MoDanmakuSettingsTab.style;
  List<String>? _fonts;
  final List<(String, String)> _systemFonts = MoDanmakuFonts.system();

  /// 正在拖的字号、不透明度：预览跟着动。
  double? _dragFont;
  double? _dragOpacity;

  @override
  void initState() {
    super.initState();
    _takeWanted();
    MoDanmakuSettingsTab.wanted.addListener(_wantedChanged);
    unawaited(_style.load());
    unawaited(MoDanmakuPrefs.autoLoadLocal().then((v) {
      if (mounted) setState(() => _autoLoad = v);
    }));
    unawaited(_online.load());   // 读开关，顺带看一下密钥文件在不在（只看有没有）
  }

  MoOnlineDanmaku get _online => widget.online ?? MoOnlineDanmaku.instance;
  MoDanmakuStyle get _style => widget.style ?? MoDanmakuStyle.instance;

  /// 别处点名要看的页签。
  void _takeWanted() {
    final wanted = MoDanmakuSettingsTab.wanted.value;
    if (wanted == null) return;
    _tab = wanted;
    MoDanmakuSettingsTab.wanted.value = null;
  }

  void _wantedChanged() {
    if (mounted && MoDanmakuSettingsTab.wanted.value != null) setState(_takeWanted);
  }

  Future<void> _loadFonts(MoPlayerSettings vs) async {
    _fonts = const <String>[];
    final fonts = await vs.listSubtitleFonts();
    if (mounted) setState(() => _fonts = fonts);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_fonts == null) unawaited(_loadFonts(MoPlayerSettings.of(context)));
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
    MoDanmakuSettingsTab.wanted.removeListener(_wantedChanged);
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

  /// 「恢复默认」：三组各管自己的（[MoDanmakuDefaults]）。
  Future<void> _resetStyle(MoPlayerSettings vs) async {
    await vs.setDanmakuFontSize(MoDanmakuDefaults.fontSize);
    await vs.setDanmakuOpacity(MoDanmakuDefaults.opacity);
    await vs.setDanmakuFontFamily('');
    await vs.setDanmakuOutline(MoDanmakuDefaults.outline);
    await _style.setBold(MoDanmakuDefaults.bold);
    await _style.setWhite(MoDanmakuDefaults.white);
  }

  Future<void> _resetPosition(MoPlayerSettings vs) async {
    await vs.setDanmakuDisplayArea(MoDanmakuDefaults.displayArea);
    await vs.setDanmakuRowGap(MoDanmakuDefaults.rowGap);
    await vs.setDanmakuStacking(MoDanmakuDefaults.stacking);
    await _style.setMaxOnScreen(MoDanmakuDefaults.maxOnScreen);
    await _style.setKeepSubtitles(MoDanmakuDefaults.keepSubtitles);
  }

  Future<void> _resetSpeed(MoPlayerSettings vs) async {
    await vs.setDanmakuSpeedMultiplier(MoDanmakuDefaults.speed);
    await _style.setFollowRate(MoDanmakuDefaults.followRate);
    await _style.setStaySeconds(MoDanmakuDefaults.staySeconds);
  }

  Widget _resetKey(String id, VoidCallback onTap) => MoButton(
        key: ValueKey('mo-dm-reset-$id'),
        label: MoPlayerText.resetDefaults,
        kind: MoButtonKind.ghost,
        small: true,
        onTap: onTap,
      );

  @override
  Widget build(BuildContext context) {
    final vs = MoPlayerSettings.of(context);
    return ListenableBuilder(
      listenable: _style,
      builder: (context, _) => MoSetBody(
        title: '弹幕',
        lead: '弹幕的显示和屏蔽，对所有视频生效',
        children: [
          MoPageTabs<MoDanmakuSettingsTab>(
            key: const ValueKey('mo-dm-tabs'),
            tabs: [for (final t in MoDanmakuSettingsTab.values) (t, t.label)],
            current: _tab,
            onChanged: (t) => setState(() => _tab = t),
            keyOf: (t) => 'mo-dm-tab-${t.name}',
          ),
          const SizedBox(height: MoSpace.s7),
          ...switch (_tab) {
            MoDanmakuSettingsTab.style => _styleTab(vs),
            MoDanmakuSettingsTab.position => _positionTab(vs),
            MoDanmakuSettingsTab.block => _blockTab(vs),
            MoDanmakuSettingsTab.source => _sourceTab(context),
          },
        ],
      ),
    );
  }

  Widget _preview(MoPlayerSettings vs) => MoDanmakuPreview(
        key: const ValueKey('mo-dm-preview'),
        fontSize: _dragFont ?? vs.danmakuFontSize,
        opacity: _dragOpacity ?? vs.danmakuOpacity,
        fontFamily: vs.danmakuFontFamily,
        bold: _style.bold,
        outline: vs.danmakuOutline,
        white: _style.white,
        rowGap: vs.danmakuRowGap,
      );

  List<Widget> _styleTab(MoPlayerSettings vs) {
    final family = vs.danmakuFontFamily;
    final fonts = <(String, String)>[
      ..._systemFonts,
      for (final f in {...?_fonts, if (family.isNotEmpty) family})
        if (!_systemFonts.any((s) => s.$1 == f)) (f, f),
    ];
    return [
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
        ]),
        const SizedBox(height: MoSpace.s6),
        _preview(vs),
        MoSetGroup('样式', trailing: _resetKey('style', () => unawaited(_resetStyle(vs)))),
        MoSetCard(children: [
          MoSetRow(
            key: const ValueKey('mo-dm-font'),
            title: MoPlayerText.fontSize,
            trailing: MoSetSlider(
              value: vs.danmakuFontSize.clamp(MoDanmakuRanges.minFontSize, MoDanmakuRanges.maxFontSize),
              min: MoDanmakuRanges.minFontSize,
              max: MoDanmakuRanges.maxFontSize,
              divisions: (MoDanmakuRanges.maxFontSize - MoDanmakuRanges.minFontSize).round(),
              format: (v) => '${v.round()}',
              onChanging: (v) => setState(() => _dragFont = v),
              onChangeEnd: (v) => unawaited(vs.setDanmakuFontSize(v.roundToDouble())),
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
              onChanging: (v) => setState(() => _dragOpacity = v),
              onChangeEnd: (v) => unawaited(vs.setDanmakuOpacity(MoDanmakuRanges.snapOpacity(v))),
            ),
          ),
          MoSetRow(
            key: const ValueKey('mo-dm-family'),
            title: MoPlayerText.font,
            trailing: MoSelect<String>(
              value: family,
              semanticLabel: MoPlayerText.font,
              options: [for (final (value, label) in fonts) MoSelectOption(value, label)],
              onChanged: (v) => unawaited(vs.setDanmakuFontFamily(v)),
            ),
          ),
          MoSetRow(
            key: const ValueKey('mo-dm-bold'),
            title: '粗体',
            trailing: MoSwitch(
              value: _style.bold,
              semanticLabel: '粗体',
              onChanged: (v) => unawaited(_style.setBold(v)),
            ),
          ),
          MoSetRow(
            key: const ValueKey('mo-dm-outline'),
            title: '描边',
            trailing: MoSelect<MoDanmakuOutline>(
              value: vs.danmakuOutline,
              semanticLabel: '描边',
              options: [for (final o in MoDanmakuOutline.values) MoSelectOption(o, o.label)],
              onChanged: (v) => unawaited(vs.setDanmakuOutline(v)),
            ),
          ),
          MoSetRow(
            key: const ValueKey('mo-dm-color'),
            title: '颜色',
            trailing: MoSegmented<bool>(
              value: _style.white,
              options: const [MoSelectOption(false, '原色'), MoSelectOption(true, '白色')],
              onChanged: (v) => unawaited(_style.setWhite(v)),
            ),
          ),
        ]),
    ];
  }

  List<Widget> _positionTab(MoPlayerSettings vs) => [
        _preview(vs),
        MoSetGroup('位置', trailing: _resetKey('position', () => unawaited(_resetPosition(vs)))),
        MoSetCard(children: [
          MoSetRow(
            key: const ValueKey('mo-dm-area'),
            title: MoPlayerText.displayArea,
            description: '弹幕最多占画面上面多大一块',
            trailing: MoSelect<double>(
              value: MoDanmakuAreas.snap(vs.danmakuDisplayArea),
              semanticLabel: MoPlayerText.displayArea,
              options: [
                for (final a in MoDanmakuAreas.all) MoSelectOption(a, MoPlayerText.displayAreaLabel(a)),
              ],
              onChanged: (v) => unawaited(vs.setDanmakuDisplayArea(v)),
            ),
          ),
          MoSetRow(
            key: const ValueKey('mo-dm-gap'),
            title: '行距',
            trailing: MoSegmented<double>(
              value: MoDanmakuStyle.snapGap(vs.danmakuRowGap),
              options: [for (final (v, label) in MoDanmakuStyle.rowGaps) MoSelectOption(v, label)],
              onChanged: (v) => unawaited(vs.setDanmakuRowGap(v)),
            ),
          ),
          MoSetRow(
            key: const ValueKey('mo-dm-max'),
            title: '同屏最多',
            trailing: MoSelect<int>(
              value: _style.maxOnScreen,
              semanticLabel: '同屏最多',
              options: [for (final n in MoDanmakuStyle.maxChoices) MoSelectOption(n, n == 0 ? '不限' : '$n 条')],
              onChanged: (v) => unawaited(_style.setMaxOnScreen(v)),
            ),
          ),
          MoSetRow(
            key: const ValueKey('mo-dm-stacking'),
            title: '允许重叠',
            description: '放不下时叠着显示。关掉时，放不下的不显示',
            trailing: MoSwitch(
              value: vs.danmakuStacking,
              semanticLabel: '允许重叠',
              onChanged: (v) => unawaited(vs.setDanmakuStacking(v)),
            ),
          ),
          MoSetRow(
            key: const ValueKey('mo-dm-keep-subtitles'),
            title: '不挡字幕',
            description: '画面最下面留给字幕',
            trailing: MoSwitch(
              value: _style.keepSubtitles,
              semanticLabel: '不挡字幕',
              onChanged: (v) => unawaited(_style.setKeepSubtitles(v)),
            ),
          ),
        ]),
        MoSetGroup('速度', trailing: _resetKey('speed', () => unawaited(_resetSpeed(vs)))),
        MoSetCard(children: [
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
            key: const ValueKey('mo-dm-follow-rate'),
            title: '倍速时跟着变快',
            description: '倍速播放时，弹幕也按倍速飘',
            trailing: MoSwitch(
              value: _style.followRate,
              semanticLabel: '倍速时跟着变快',
              onChanged: (v) => unawaited(_style.setFollowRate(v)),
            ),
          ),
          MoSetRow(
            key: const ValueKey('mo-dm-stay'),
            title: '停留时间',
            description: '顶部和底部弹幕显示多久',
            trailing: MoSetSlider(
              value: _style.staySeconds.toDouble(),
              min: MoDanmakuStyle.minStay.toDouble(),
              max: MoDanmakuStyle.maxStay.toDouble(),
              divisions: MoDanmakuStyle.maxStay - MoDanmakuStyle.minStay,
              format: (v) => '${v.round()} 秒',
              onChangeEnd: (v) => unawaited(_style.setStaySeconds(v.round())),
            ),
          ),
        ]),
      ];

  List<Widget> _blockTab(MoPlayerSettings vs) {
    final c = context.mo;
    final words = vs.danmakuBlockWords;
    final filter = _filter;
    return [
        const MoSetGroup('类型', first: true),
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
        const MoSetGroup('内容'),
        MoSetCard(children: [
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
    ];
  }

  List<Widget> _sourceTab(BuildContext context) => [
        const MoSetGroup(MoOnlineDanmakuText.title, first: true),
        ListenableBuilder(
          listenable: _online,
          builder: (context, _) => MoSetCard(children: [
            MoSetRow(
              key: const ValueKey('mo-dm-online'),
              title: MoOnlineDanmakuText.title,
              description: MoOnlineDanmakuText.description,
              trailing: MoSwitch(
                value: _online.enabled,
                semanticLabel: MoOnlineDanmakuText.title,
                onChanged: (v) => unawaited(_online.setEnabled(v)),
              ),
            ),
            _connectionRow(context),
            MoSetRow(
              key: const ValueKey('mo-dm-chconvert'),
              title: MoOnlineDanmakuText.chConvert,
              description: MoOnlineDanmakuText.chConvertHint,
              trailing: MoSwitch(
                value: _online.chConvert,
                semanticLabel: MoOnlineDanmakuText.chConvert,
                onChanged: (v) => unawaited(_online.setChConvert(v)),
              ),
            ),
          ]),
        ),
        const MoCardNote(MoDandanSource.line, key: ValueKey('mo-dm-source')),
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
      ];

  /// 「连接方式」：只写出来，不能改。开着却用不了（没有密钥、上次没取到）时第二行前面加黄点写原因。
  Widget _connectionRow(BuildContext context) {
    final configured = _online.configured;
    final failure = configured == true ? _online.lastFailure : null;
    final value = Text(
      switch (configured) {
        null => '',
        true => MoOnlineDanmakuText.direct,
        false => MoOnlineDanmakuText.notConfigured,
      },
      key: const ValueKey('mo-dm-connection-value'),
      style: MoText.bodySm.copyWith(color: context.mo.textSecondary),
    );
    if (_online.enabled && (configured == false || failure != null)) {
      return MoStateRow(
        key: const ValueKey('mo-dm-connection'),
        title: MoOnlineDanmakuText.connection,
        state: MoDotState(
          tone: MoDotTone.warning,
          label: failure == null
              ? MoOnlineDanmakuText.notConfiguredHint
              : MoOnlineDanmakuText.failed(failure, MoDirectDanmakuSource.defaultBase().host, builtInKey: _online.builtInKey),
        ),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          value,
          if (failure == MoDanmakuFailure.unreachable) ...[
            const SizedBox(width: MoSpace.s4),
            MoButton(
              key: const ValueKey('mo-dm-open-network'),
              label: MoOnlineDanmakuText.openNetwork,
              small: true,
              onTap: () => MoSettingsRouter.open(MoSettingsPageIds.network),
            ),
          ],
        ]),
      );
    }
    return MoSetRow(
      key: const ValueKey('mo-dm-connection'),
      title: MoOnlineDanmakuText.connection,
      description: switch (configured) {
        true => _online.builtInKey ? null : MoOnlineDanmakuText.directHint,
        false => MoOnlineDanmakuText.notConfiguredHint,
        null => null,
      },
      trailing: value,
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
