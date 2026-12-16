import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/download/mo_dl_settings_common.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_qbit_managed_section.dart';
import 'package:nipaplay/moduo/download/mo_qbit_prefs.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';

/// 文案（12.18「速度页」）。
abstract final class MoSpeedText {
  static const title = '速度';
  static const gNormal = '平时';
  static const gAlt = '限速时';
  static const gSchedule = '按时间限速';
  static const dl = '下载限速';
  static const up = '上传限速';
  static const unit = 'KB/s';
  static const normalNote = '留空为不限';
  static const altNote = '下载页的限速键打开时，改用这一组';
  static const schedule = '到时间自动限速';
  static const scheduleRange = '时间段';
  static const scheduleRangeDesc = '结束早于开始时，算到第二天';
  static const to = '到';
  static const days = '哪几天';
  static const inRange = '现在在时间段里，正在限速';
  static const dayOptions = ['每天', '工作日', '周末', '周一', '周二', '周三', '周四', '周五', '周六', '周日'];
}

/// 按时间限速现在是不是在时间段里（`scheduler_days`：0 每天、1 工作日、2 周末、3–9 周一到周日；
/// 结束早于开始时算到第二天）。
bool moScheduleActive({
  required DateTime now,
  required int fromHour,
  required int fromMin,
  required int toHour,
  required int toMin,
  required int days,
}) {
  final wd = now.weekday; // 1 = 周一
  final dayOk = switch (days) {
    0 => true,
    1 => wd <= 5,
    2 => wd >= 6,
    >= 3 && <= 9 => wd == days - 2,
    _ => true,
  };
  if (!dayOk) return false;
  final n = now.hour * 60 + now.minute;
  final f = fromHour * 60 + fromMin;
  final t = toHour * 60 + toMin;
  if (f == t) return false;
  return f < t ? (n >= f && n < t) : (n >= f || n < t);
}

/// 设置 → 速度。
class MoSpeedSettingsPage extends StatefulWidget {
  const MoSpeedSettingsPage({super.key, this.downloads, this.prefs, this.now});

  final MoDownloads? downloads;
  final MoQbitPrefs? prefs;

  /// 测试用：现在几点。
  final DateTime Function()? now;

  @override
  State<MoSpeedSettingsPage> createState() => _MoSpeedSettingsPageState();
}

class _MoSpeedSettingsPageState extends State<MoSpeedSettingsPage> with MoDlPrefsApply {
  @override
  MoDownloads get downloads => widget.downloads ?? MoDownloads.instance;
  @override
  MoQbitPrefs get qbitPrefs => widget.prefs ?? MoQbitPrefs.instance;

  @override
  void initState() {
    super.initState();
    downloads.addListener(_changed);
    qbitPrefs.addListener(_changed);
    if (!qbitPrefs.loaded) unawaited(qbitPrefs.load());
  }

  @override
  void dispose() {
    downloads.removeListener(_changed);
    qbitPrefs.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// 限速：0 是不限，界面上留空。
  int? _limit(String key) {
    final v = qbitPrefs.number(key);
    return v <= 0 ? null : v;
  }

  Widget _limitRow(String key, String title) => MoPrefNumberRow(
        fieldKey: key,
        title: title,
        value: _limit(key),
        unit: MoSpeedText.unit,
        blankMeansUnlimited: true,
        onCommit: (v) => unawaited(applyPrefs({key: v ?? 0})),
      );

  @override
  Widget build(BuildContext context) {
    final p = qbitPrefs;
    final on = p.flag('scheduler_enabled');
    final active = on &&
        moScheduleActive(
          now: (widget.now ?? DateTime.now)(),
          fromHour: p.number('schedule_from_hour'),
          fromMin: p.number('schedule_from_min'),
          toHour: p.number('schedule_to_hour'),
          toMin: p.number('schedule_to_min'),
          days: p.number('scheduler_days'),
        );
    return MoSetBody(
      title: MoSpeedText.title,
      children: [
        MoDlRunBanner(downloads: downloads),
        const MoSetGroup(MoSpeedText.gNormal, first: true),
        MoSetCard(children: [
          _limitRow('dl_limit', MoSpeedText.dl),
          _limitRow('up_limit', MoSpeedText.up),
        ]),
        const MoCardNote(MoSpeedText.normalNote),
        const MoSetGroup(MoSpeedText.gAlt),
        MoSetCard(children: [
          _limitRow('alt_dl_limit', MoSpeedText.dl),
          _limitRow('alt_up_limit', MoSpeedText.up),
        ]),
        const MoCardNote(MoSpeedText.altNote),
        const MoSetGroup(MoSpeedText.gSchedule),
        MoSetCard(children: [
          MoSetRow(
            title: MoSpeedText.schedule,
            below: active
                ? const MoDotState(key: ValueKey('mo-dlset-schedule-active'), tone: MoDotTone.accent, label: MoSpeedText.inRange)
                : null,
            trailing: MoSwitch(
              key: const ValueKey('mo-dlset-scheduler'),
              value: on,
              semanticLabel: MoSpeedText.schedule,
              onChanged: (v) => unawaited(applyPrefs({'scheduler_enabled': v})),
            ),
          ),
          if (on) ...[
            moIndented(MoSetRow(
              title: MoSpeedText.scheduleRange,
              description: MoSpeedText.scheduleRangeDesc,
              trailing: MoSetControls(children: [
                _MoTimeField(
                  key: const ValueKey('mo-dlset-schedule-from'),
                  hour: p.number('schedule_from_hour'),
                  minute: p.number('schedule_from_min'),
                  onCommit: (h, m) => unawaited(applyPrefs({'schedule_from_hour': h, 'schedule_from_min': m})),
                ),
                Text(MoSpeedText.to, style: MoText.bodySm.copyWith(color: context.mo.textSecondary)),
                _MoTimeField(
                  key: const ValueKey('mo-dlset-schedule-to'),
                  hour: p.number('schedule_to_hour'),
                  minute: p.number('schedule_to_min'),
                  onCommit: (h, m) => unawaited(applyPrefs({'schedule_to_hour': h, 'schedule_to_min': m})),
                ),
              ]),
            )),
            moIndented(MoSetRow(
              title: MoSpeedText.days,
              trailing: MoSelect<int>(
                key: const ValueKey('mo-dlset-scheduler-days'),
                value: p.number('scheduler_days').clamp(0, 9),
                semanticLabel: MoSpeedText.days,
                options: [
                  for (final (i, label) in MoSpeedText.dayOptions.indexed) MoSelectOption(i, label),
                ],
                onChanged: (v) => unawaited(applyPrefs({'scheduler_days': v})),
              ),
            )),
          ],
        ]),
      ],
    );
  }
}

/// 时间输入框（宽 72，写成 01:00）：按 Enter 或焦点离开时生效，Esc 退回；填错红框、不送。
class _MoTimeField extends StatefulWidget {
  const _MoTimeField({super.key, required this.hour, required this.minute, required this.onCommit});
  final int hour;
  final int minute;
  final void Function(int hour, int minute) onCommit;

  @override
  State<_MoTimeField> createState() => _MoTimeFieldState();
}

class _MoTimeFieldState extends State<_MoTimeField> {
  late final TextEditingController _ctl = TextEditingController(text: _show());
  final FocusNode _focus = FocusNode();
  bool _bad = false;

  String _show() => '${widget.hour.toString().padLeft(2, '0')}:${widget.minute.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(covariant _MoTimeField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && (old.hour != widget.hour || old.minute != widget.minute)) _ctl.text = _show();
  }

  @override
  void dispose() {
    _focus.dispose();
    _ctl.dispose();
    super.dispose();
  }

  static final _re = RegExp(r'^([01]?\d|2[0-3])[:：]([0-5]\d)$');

  void _commit() {
    final m = _re.firstMatch(_ctl.text.trim());
    if (m == null) return;
    final h = int.parse(m[1]!);
    final mi = int.parse(m[2]!);
    if (h == widget.hour && mi == widget.minute) return;
    widget.onCommit(h, mi);
  }

  @override
  Widget build(BuildContext context) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (node, e) {
          if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) {
            _ctl.text = _show();
            setState(() => _bad = false);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: MoTextInput(
          controller: _ctl,
          focusNode: _focus,
          width: 72,
          mono: true,
          error: _bad,
          onChanged: (t) => setState(() => _bad = _re.firstMatch(t.trim()) == null),
          onSubmitted: (_) => _commit(),
        ),
      );
}
