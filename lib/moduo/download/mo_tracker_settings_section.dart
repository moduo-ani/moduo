import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/download/mo_qbit_managed_section.dart';
import 'package:nipaplay/moduo/download/mo_tracker_supplement.dart';
import 'package:nipaplay/moduo/settings/mo_settings_network.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';

/// 设置 → 下载器里的「补充 Tracker」一组。
class MoTrackerSettingsText {
  MoTrackerSettingsText._();

  static const group = '补充 Tracker';
  static const auto = '给摩多加的任务补充 Tracker';
  static const autoDesc = '添加任务时附加以下地址，私有种子除外';
  static const emptyWarn = '地址列表为空';
  static const listLabel = 'Tracker 地址，一行一个';
  static String count(int n, DateTime? updated) =>
      '共 $n 个${updated == null ? '' : ' · ${updated.month} 月 ${updated.day} 日更新'}';
  static String dropped(int n) => '已移除 $n 行无效地址';
  static const fromUrl = '从地址更新';
  static const urlHint = 'https://…/trackers.txt';
  static const update = '更新';
  static const presets = '常用的公开列表';
  static const note = '更新会替换现有地址。列表未经摩多验证';
  static String updated(int n) => '已更新，共 $n 个';
}

class MoTrackerSettingsSection extends StatefulWidget {
  const MoTrackerSettingsSection({super.key, this.settings, this.fetch});
  final MoTrackerSettings? settings;

  /// 测试用：换掉取列表（默认走摩多的联网出口）。
  final Future<List<String>> Function(Uri url)? fetch;

  @override
  State<MoTrackerSettingsSection> createState() => _MoTrackerSettingsSectionState();
}

class _MoTrackerSettingsSectionState extends State<MoTrackerSettingsSection> {
  late final MoTrackerSettings _s = widget.settings ?? MoTrackerSettings();
  final _list = TextEditingController();
  final _url = TextEditingController();
  final _listFocus = FocusNode();
  bool _enabled = false;
  bool _loaded = false;
  DateTime? _updated;
  int _dropped = 0;
  bool _busy = false;
  String? _error;
  bool _errorConnectivity = false;
  Timer? _save;

  @override
  void initState() {
    super.initState();
    _listFocus.addListener(() {
      if (!_listFocus.hasFocus) unawaited(_clean());
      setState(() {});
    });
    unawaited(_load());
  }

  Future<void> _load() async {
    final enabled = await _s.enabled();
    final text = await _s.listText();
    final source = await _s.source();
    final updated = await _s.updatedAt();
    if (!mounted) return;
    setState(() {
      _enabled = enabled;
      _list.text = text;
      _url.text = source;
      _updated = updated;
      _loaded = true;
    });
  }

  @override
  void dispose() {
    _save?.cancel();
    if (_save != null) unawaited(_s.setListText(_list.text));
    _list.dispose();
    _url.dispose();
    _listFocus.dispose();
    super.dispose();
  }

  void _edited() {
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 400), () {
      _save = null;
      unawaited(_s.setListText(_list.text));
    });
    setState(() => _dropped = 0);
  }

  /// 离开文本框时去掉不像地址的行，保存，并说去掉了几行。
  Future<void> _clean() async {
    _save?.cancel();
    _save = null;
    final lines = _list.text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty && !l.startsWith('#')).toList();
    final good = moParseTrackerList(_list.text);
    final dropped = lines.length - good.length - (lines.length - lines.toSet().length);
    final cleaned = good.join('\n');
    if (cleaned != _list.text) _list.text = cleaned;
    await _s.setListText(cleaned);
    if (mounted) setState(() => _dropped = dropped < 0 ? 0 : dropped);
  }

  Future<void> _update() async {
    final url = Uri.tryParse(_url.text.trim());
    if (url == null || url.host.isEmpty) {
      setState(() {
        _error = '要 http 或 https 开头的地址';
        _errorConnectivity = false;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _errorConnectivity = false;
    });
    try {
      final list = await (widget.fetch?.call(url) ?? moFetchTrackerList(url));
      final now = DateTime.now();
      _list.text = list.join('\n');
      await _s.setListText(_list.text);
      await _s.setSource(_url.text);
      await _s.setUpdatedAt(now);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _updated = now;
        _dropped = 0;
      });
      BlurSnackBar.show(context, MoTrackerSettingsText.updated(list.length));
    } on MoTrackerListFetchException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        // 连不上的写法：后半句说多半是网络问题或者需要代理，带「网络设置」。
        _error = e.connectivity ? MoNetText.unreachable(url.host) : '${e.message}。';
        _errorConnectivity = e.connectivity;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final count = moParseTrackerList(_list.text).length;
    return Column(key: const ValueKey('mo-trackers-settings'), crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      const MoSetGroup(MoTrackerSettingsText.group),
      MoSetCard(children: [
        MoSetRow(
          title: MoTrackerSettingsText.auto,
          description: MoTrackerSettingsText.autoDesc,
          trailing: MoSwitch(
            key: const ValueKey('mo-trackers-auto'),
            value: _enabled,
            semanticLabel: MoTrackerSettingsText.auto,
            onChanged: _loaded
                ? (v) async {
                    await _s.setEnabled(v);
                    setState(() => _enabled = v);
                  }
                : null,
          ),
          below: _enabled && count == 0
              ? Text(MoTrackerSettingsText.emptyWarn,
                  key: const ValueKey('mo-trackers-empty-warn'), style: MoText.caption.copyWith(color: c.statusWarning))
              : null,
        ),
        Padding(
          padding: const EdgeInsets.all(MoSpace.s6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text(MoTrackerSettingsText.listLabel, style: MoText.bodySm.copyWith(color: c.textSecondary)),
            const SizedBox(height: MoSpace.s3),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5, vertical: MoSpace.s4),
              decoration: BoxDecoration(
                color: c.surfaceSunken,
                border: Border.all(color: _listFocus.hasFocus ? c.accentDefault : c.borderDefault, width: _listFocus.hasFocus ? 2 : 1),
                borderRadius: BorderRadius.circular(MoRadius.md),
              ),
              child: TextField(
                key: const ValueKey('mo-trackers-list'),
                controller: _list,
                focusNode: _listFocus,
                minLines: 6,
                maxLines: 16,
                keyboardType: TextInputType.multiline,
                onChanged: (_) => _edited(),
                style: MoText.bodySm.copyWith(color: c.textPrimary),
                cursorColor: c.accentDefault,
                decoration: InputDecoration(
                  isCollapsed: true,
                  border: InputBorder.none,
                  hintText: 'udp://tracker.example.com:6969/announce',
                  hintStyle: MoText.bodySm.copyWith(color: c.textTertiary),
                ),
              ),
            ),
            const SizedBox(height: MoSpace.s3),
            Text(MoTrackerSettingsText.count(count, _updated),
                key: const ValueKey('mo-trackers-count'),
                style: MoText.caption.copyWith(color: c.textTertiary, fontFeatures: const [FontFeature.tabularFigures()])),
            if (_dropped > 0)
              Text(MoTrackerSettingsText.dropped(_dropped),
                  key: const ValueKey('mo-trackers-dropped'), style: MoText.caption.copyWith(color: c.textSecondary)),
            const SizedBox(height: MoSpace.s6),
            Text(MoTrackerSettingsText.fromUrl, style: MoText.bodySm.copyWith(color: c.textSecondary)),
            const SizedBox(height: MoSpace.s3),
            Row(children: [
              Expanded(
                child: MoTextInput(
                  key: const ValueKey('mo-trackers-url'),
                  controller: _url,
                  hint: MoTrackerSettingsText.urlHint,
                  error: _error != null,
                  onChanged: (_) => setState(() => _error = null),
                  onSubmitted: (_) => unawaited(_update()),
                ),
              ),
              const SizedBox(width: MoSpace.s4),
              MoButton(
                key: const ValueKey('mo-trackers-update'),
                label: MoTrackerSettingsText.update,
                icon: _busy ? null : Icons.refresh_rounded,
                onTap: _busy || _url.text.trim().isEmpty ? null : () => unawaited(_update()),
              ),
              if (_busy) ...[
                const SizedBox(width: MoSpace.s4),
                SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.5, color: c.textTertiary)),
              ],
            ]),
            if (_error != null) ...[
              const SizedBox(height: MoSpace.s3),
              Text(_error!, key: const ValueKey('mo-trackers-error'), style: MoText.caption.copyWith(color: c.statusDanger)),
              if (_errorConnectivity) ...[
                const SizedBox(height: MoSpace.s2),
                const Align(alignment: Alignment.centerLeft, child: MoNetSettingsButton()),
              ],
            ],
            const SizedBox(height: MoSpace.s4),
            Wrap(spacing: MoSpace.s3, runSpacing: MoSpace.s3, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(MoTrackerSettingsText.presets, style: MoText.caption.copyWith(color: c.textTertiary)),
              for (final p in MoTrackerListPreset.all)
                Tooltip(
                  message: '${p.url}\n${p.note}',
                  child: MoButton(
                    key: ValueKey('mo-trackers-preset-${p.name}'),
                    label: p.name,
                    kind: MoButtonKind.secondary,
                    small: true,
                    // 只把地址填进输入框，不直接联网。
                    onTap: () => setState(() {
                      _url.text = p.url;
                      _error = null;
                    }),
                  ),
                ),
            ]),
          ]),
        ),
      ]),
      const MoCardNote(MoTrackerSettingsText.note),
    ]);
  }
}
