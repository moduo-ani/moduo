import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/library/mo_add_source.dart';
import 'package:nipaplay/moduo/library/mo_library_nfo_writer.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/settings/mo_correction_dialog.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_scope.dart';
import 'package:nipaplay/moduo/library/mo_library_watcher.dart';
import 'package:nipaplay/moduo/library/mo_remove_folder.dart';
import 'package:nipaplay/moduo/library/mo_remote_checks.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/settings/mo_settings_network.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/settings/unified_settings_entries.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/utils/globals.dart' as globals;
import 'package:nipaplay/widgets/in_view_dialog.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 文案（「媒体来源 · 扫描范围」）。
abstract final class MoScanScopeText {
  // WebDAV 不选目录，整个连接就是范围。
  static const lead = '本机和 SMB 只读取勾选的目录';
  static const autoGroup = '自动扫描';
  static const watch = '监视本机文件夹的变动';
  static const watchDesc = '有变动时自动更新媒体库';
  static const startup = '启动时扫描一次';
  static const remoteCheck = '定时检查';
  static const remoteNever = '尚未检查';
  static String remoteChecked(DateTime t) => '上次检查 ${moScanTime(t)}';
  static const group = '来源';
  static const scan = '扫描';
  static const notScanned = '未扫描';
  static String cancelledShort(int found) => '已取消 · 已找到 $found 个视频';
  static String sourcesLeft(int n) => '后面还有 $n 个来源';
  static const scanNow = '立即扫描';
  static const scanning = '扫描中';
  static const pick = '选择目录';
  static const notSelected = '未选目录';
  static const addSource = '添加来源';
  // 在这里直接打开添加来源的弹窗。
  static const addSourceBody = '本机文件夹、WebDAV 或 SMB';
  static const add = '添加';
  static const local = '本机';
  static const localTag = '本机文件夹';
  static const remove = '移除';
  static const removed = '已移除';
  static const dialogTitle = '选择要扫描的目录';
  static const dialogNote = '勾选即包含子目录。未勾选的目录不会被扫描';
  static const loading = '正在读取…';
  static const empty = '里面没有文件夹';
  static const retry = '重试';
  static const included = '已包含';
  static const noLocalFolders = '还没有本机文件夹';
  static const cancel = '取消';
  static const save = '保存';
  static const close = '关闭';

  static String selected(int n) => '已选 $n 个目录';
  static String videos(int n) => '$n 个视频';
  static String lastScan(DateTime t) => '上次扫描 ${moScanTime(t)}';
  static String scanningSource(String name) => '正在扫描 $name';
  static String scanningDetail(int dirs, int added) =>
      added > 0 ? '已读 $dirs 个文件夹，找到 $added 个新视频' : '已读 $dirs 个文件夹';
  static String done(int added, int removed) => removed > 0
      ? '扫描完成：新增 $added 个，移除 $removed 个'
      : '扫描完成：新增 $added 个视频';
  static String cancelled(int added) => '扫描已取消，已新增 $added 个视频';
  static String failedSource(String error) => '$error，未扫描';

  /// 有文件夹一下子少了一大片，先没当真，过一阵自动再看一次。
  static const suspect = '待复查';

  /// 后台在检查这个来源（监视到变动、定时检查、启动后补扫）：来源行上一个安静的状态，不占进度条。
  static const background = '后台检查中';

  // 写入 tvshow.nfo（可选、默认关；每个本机文件夹一个开关）
  static const nfoGroup = '写入 tvshow.nfo';
  static const nfoGroupDesc = '写到认出的番剧文件夹里，带 Bangumi 条目号，Jellyfin、Kodi 等能读取';
  static const nfoWriting = '正在写入…';
  static const nfoNothing = '没有认出的番剧文件夹';

  /// 上一遍的结果：是 0 的那段不写；三段都是 0 时，识别开着写 [nfoNothing]，没开写 [recognitionOff]（和识别那一组同一句）。
  static String nfoStatus(MoNfoWriteStatus s, {required bool recognitionOn}) {
    final parts = [
      if (s.written > 0) '已写入 ${s.written} 个文件夹',
      if (s.foreign > 0) '${s.foreign} 个已有 NFO，未覆盖',
      if (s.failed > 0) '${s.failed} 个写入失败，下次扫描重试',
    ];
    if (parts.isNotEmpty) return parts.join(' · ');
    return recognitionOn ? nfoNothing : recognitionOff;
  }

  // 识别（要用户点头的联网功能）
  static const recognitionGroup = '识别';
  static const recognitionResult = '识别结果';
  // 开关搬到 设置 → 网络：这里只留结果，关着时写一句、行尾去开启。
  static const recognitionOff = '识别未开启';
  static const recognitionGoEnable = '去开启';
  static const recognitionNothing = '没有可识别的文件夹';
  static const recognitionRetry = '重试';
  static const recognitionReview = '去确认';
  static const recognitionView = '查看';
  // 还没数出要认几部时（刚启动、刚开始）不写「0 / 0」。
  static String recognitionRunning(int done, int total) => total > 0 ? '正在识别 $done / $total 部' : '正在识别…';
  static String recognitionOffline(int left) {
    final head = moWithName('连不上', MoNet.instance.sourceName);
    return left > 0 ? '$head，$left 部未识别' : head;
  }

  /// 连不上（网络问题或者需要代理）时的写法，后面带「网络设置」。摩多服务不写
  /// 「可能需要代理」，写「可在设置 → 在线服务里更换来源」。
  static String recognitionUnreachable(int left) =>
      MoNet.instance.sourceIsModuo ? moduoUnreachable : '${recognitionOffline(left)}，可能需要代理';
  static const moduoUnreachable = '连不上摩多服务，可在设置 → 在线服务里更换来源';

  /// 「已识别 23 部 · 待确认 2 部 · 没识别出来 3 个文件夹」，是 0 的不写。
  static String recognitionCounts(int recognized, int pending, int unmatched) {
    final parts = [
      if (recognized > 0) '已识别 $recognized 部',
      if (pending > 0) '待确认 $pending 部',
      if (unmatched > 0) '未识别 $unmatched 个文件夹',
    ];
    return parts.isEmpty ? recognitionNothing : parts.join(' · ');
  }

  /// 来源不在了的那一行。
  static String missingBody(MoSourceKind kind, int videos) => kind == MoSourceKind.local
      ? '文件夹已移除，媒体库里还有它的 $videos 个视频。移除后视频从媒体库去掉，文件保留。'
      : '连接已删除，媒体库里还有它的 $videos 个视频。移除后视频从媒体库去掉，文件保留。';
}

String _kindTag(MoSourceKind kind) => switch (kind) {
      MoSourceKind.local => MoScanScopeText.localTag,
      MoSourceKind.webdav => 'WebDAV',
      MoSourceKind.smb => 'SMB',
    };

/// 「11 月 14 日 10:32」；今年以外加年份。
String moScanTime(DateTime t, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final hm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  final day = '${t.month} 月 ${t.day} 日';
  return t.year == n.year ? '$day $hm' : '${t.year} 年 $day $hm';
}

/// 设置 → 媒体来源的第一组「扫描范围」。
class MoScanScopeSection extends StatefulWidget {
  const MoScanScopeSection(
      {super.key, this.scope, this.onGoLibrary, this.recognition, this.addSource, this.watcher, this.checks, this.checkStatusOf, this.suspectOf, this.openNetwork, this.nfoWriter});

  /// 测试用：换掉 tvshow.nfo 的写入。
  final MoNfoWriter? nfoWriter;

  /// 测试用：换掉「去开启」（默认打开 设置 → 网络）。
  final VoidCallback? openNetwork;

  /// 测试用：换掉监视服务。
  final MoLibraryWatcher? watcher;

  /// 测试用：换掉网络来源的定时检查。
  final MoRemoteChecks? checks;

  /// 测试用（截图集）：换掉「定时检查」那一行的状态（上次检查的时间、没检查成的原因）。
  final MoRemoteCheckStatus? Function(MoSourceRef source)? checkStatusOf;

  /// 测试用（截图集）：换掉来源行的「待复查」。
  final bool Function(MoSourceRef source)? suspectOf;

  /// 测试时换掉逻辑。
  final MoLibraryScope? scope;
  final MoLibraryRecognition? recognition;
  final VoidCallback? onGoLibrary;

  /// 测试用：换掉「添加来源」的弹窗。
  final Future<Object?> Function(BuildContext context)? addSource;

  @override
  State<MoScanScopeSection> createState() => _MoScanScopeSectionState();
}

class _MoScanScopeSectionState extends State<MoScanScopeSection> {
  late final MoLibraryScope _scope = widget.scope ?? MoLibraryScope();
  late final MoLibraryRecognition _recognition =
      widget.recognition ?? MoLibraryRecognition.instance;
  MoLibraryScanner get _scanner => _scope.scanner;
  MoRecognitionSettings get _settings => _recognition.settings;
  late final MoNfoWriter _nfo = widget.nfoWriter ?? MoNfoWriter.instance;
  bool _showResult = false;

  @override
  void initState() {
    super.initState();
    _scope.addListener(_changed);
    _nfo.addListener(_changed);
    if (!_nfo.loaded) unawaited(_nfo.load());
    _scanner.addListener(_onScanner);
    _recognition.addListener(_changed);
    _settings.addListener(_changed);
    if (!_settings.loaded) unawaited(_settings.load());
    unawaited(_recognition.refreshCounts());
    unawaited(_scope.load().catchError((Object e) {
      debugPrint('[MoScanScope] 读扫描范围失败: $e');
    }));
  }

  @override
  void dispose() {
    _hideResult?.cancel();
    _scope.removeListener(_changed);
    _nfo.removeListener(_changed);
    _scanner.removeListener(_onScanner);
    _recognition.removeListener(_changed);
    _settings.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  bool _wasScanning = false;

  /// 扫描结束（不管是不是这一页点的：加了本机文件夹、下完入库、启动时那次）：重读来源那几行的视频数和扫描时间
  /// （以前只有这一页点「立即扫描」才重读，别处扫完还是旧的数）。
  void _onScanner() {
    final scanning = _scanner.isScanning;
    if (_wasScanning && !scanning && mounted) unawaited(_scope.load().catchError((Object _) {}));
    _wasScanning = scanning;
    _changed();
  }

  Timer? _hideResult;

  Future<void> _scanNow({MoSourceRef? only}) async {
    _hideResult?.cancel();
    setState(() => _showResult = false);
    final result = await _scope.scanNow(only: only);
    if (mounted) {
      setState(() => _showResult = true);
      // 取消以后那一条几秒后收起，已经找到的留着。
      if (result.cancelled) {
        _hideResult = Timer(const Duration(seconds: 4), () {
          if (mounted) setState(() => _showResult = false);
        });
      }
    } else {
      // 人不在这一页时扫完，用提示条说结果。
      final ctx = globals.navigatorKey.currentState?.overlay?.context;
      if (ctx != null && ctx.mounted) {
        BlurSnackBar.show(ctx, _resultText(result));
      }
    }
  }

  static String _resultText(MoScanResult r) => r.cancelled
      ? MoScanScopeText.cancelled(r.progress.added)
      : MoScanScopeText.done(r.progress.added, r.progress.removed);

  /// 「添加来源」：和媒体库「+」同一个弹窗，不跳到媒体库。加完重读。
  Future<void> _addSource() async {
    final add = widget.addSource ?? (BuildContext c) => moShowAddSource(c, scope: _scope);
    await add(context);
    if (mounted) await _scope.load();
  }

  Future<void> _pick(List<MoScopeSourceRow> rows) async {
    final saved = await showInViewDialog<bool>(
      context: context,
      barrierColor: context.mo.scrimModal,
      builder: (_) => MoScanScopeDialog(scope: _scope, rows: rows),
    );
    if (saved == true && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final suspectOf = widget.suspectOf;
    final rows = suspectOf == null
        ? _scope.rows
        : [
            for (final r in _scope.rows)
              MoScopeSourceRow(source: r.source, roots: r.roots, videoCount: r.videoCount, missing: r.missing, suspect: suspectOf(r.source)),
          ];
    final local = rows.where((r) => r.source.kind == MoSourceKind.local && !r.missing).toList();
    final remote = rows.where((r) => r.source.kind != MoSourceKind.local && !r.missing).toList();
    final missing = rows.where((r) => r.missing).toList();
    // 只有用户点的、下完入库的扫描算「扫描中」；后台的只在来源行写一个安静的状态。
    final scanning = _scanner.isForegroundScanning;
    final background = scanning ? null : _scanner.backgroundSource;
    final result = _scanner.lastResult;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: MoSpace.s4),
          child: Row(
            children: [
              Expanded(
                child: Text(MoScanScopeText.group,
                    style: MoText.bodySm.copyWith(color: c.textSecondary)),
              ),
              if (scanning)
                const _ScanningLabel(key: ValueKey('mo-scan-now'))
              else
                MoButton(
                  key: const ValueKey('mo-scan-now'),
                  label: MoScanScopeText.scanNow,
                  icon: Icons.sync_rounded,
                  small: true,
                  onTap: !_scope.hasRoots ? null : () => unawaited(_scanNow()),
                ),
            ],
          ),
        ),
        MoSetCard(children: [
          if (scanning)
            _ScanStatus.scanning(
              progress: _scanner.progress,
              cancelling: _scanner.cancelRequested,
              onCancel: _scanner.cancel,
            )
          else if (_showResult && result != null)
            _ScanStatus.done(
              result: result,
              onClose: () => setState(() => _showResult = false),
            ),
          _SourceRow(
            key: const ValueKey('mo-scope-local'),
            title: MoScanScopeText.local,
            kind: MoSourceKind.local,
            rows: local,
            background: background != null && local.any((r) => r.source == background),
            onPick: () => unawaited(_pick(local)),
          ),
          for (final row in remote) ...[
            if (row.source.kind.wholeConnection)
              _WholeConnectionRow(
                key: ValueKey('mo-scope-${row.source.key}'),
                row: row,
                // 正在扫的就是这个连接：转圈加「扫描中」；在扫别的：「扫描」点不了。
                scanningThis: scanning &&
                    (_scanner.scanningOnly == null
                        ? _scanner.progress.sourceLabel == row.source.label
                        : _scanner.scanningOnly == row.source),
                busy: scanning,
                background: background == row.source,
                onScan: () => unawaited(_scanNow(only: row.source)),
              )
            else
              _SourceRow(
                key: ValueKey('mo-scope-${row.source.key}'),
                title: row.source.label.isEmpty ? row.source.id : row.source.label,
                kind: row.source.kind,
                rows: [row],
                background: background == row.source,
                onPick: () => unawaited(_pick([row])),
              ),
            // 网络来源的定时检查：状态和间隔。勾了目录（WebDAV 整个连接）的才有。
            if (row.roots.isNotEmpty) _RemoteCheckRow(source: row.source, checks: widget.checks ?? MoRemoteChecks.instance, statusOf: widget.checkStatusOf),
          ],
          for (final row in missing)
            MoSetRow(
              key: ValueKey('mo-scope-missing-${row.source.key}'),
              title: row.source.kind == MoSourceKind.local
                  ? row.source.id
                  : '已删除的 ${_kindTag(row.source.kind)} 连接',
              description: MoScanScopeText.missingBody(row.source.kind, row.videoCount),
              trailing: MoButton(
                label: MoScanScopeText.remove,
                kind: MoButtonKind.ghost,
                small: true,
                onTap: () => unawaited(_scope.forget(row.source)),
              ),
            ),
          MoSetRow(
            title: MoScanScopeText.addSource,
            description: MoScanScopeText.addSourceBody,
            trailing: MoButton(
              key: const ValueKey('mo-scope-add-source'),
              label: MoScanScopeText.add,
              kind: MoButtonKind.ghost,
              small: true,
              onTap: () => unawaited(_addSource()),
            ),
          ),
        ]),
        ..._autoGroup(context),
        ..._recognitionGroup(context),
        if (local.isNotEmpty) ..._nfoGroup(local),
      ],
    );
  }

  /// 「写入 tvshow.nfo」：每个本机文件夹一个开关，下面一行写上一遍的结果。
  List<Widget> _nfoGroup(List<MoScopeSourceRow> local) {
    return [
      const MoSetGroup(MoScanScopeText.nfoGroup, description: MoScanScopeText.nfoGroupDesc),
      MoSetCard(children: [
        for (final row in local)
          MoSetRow(
            key: ValueKey('mo-nfo-${row.source.key}'),
            title: row.source.id,
            description: !_nfo.isEnabled(row.source)
                ? null
                : _nfo.isBusy(row.source)
                    ? MoScanScopeText.nfoWriting
                    : switch (_nfo.statusOf(row.source)) {
                        final st? => MoScanScopeText.nfoStatus(st, recognitionOn: _settings.enabled),
                        null => null,
                      },
            trailing: MoSwitch(
              key: ValueKey('mo-nfo-switch-${row.source.key}'),
              value: _nfo.isEnabled(row.source),
              semanticLabel: '${MoScanScopeText.nfoGroup} ${row.source.id}',
              onChanged: (v) => unawaited(_nfo.setEnabled(row.source, v)),
            ),
          ),
      ]),
    ];
  }

  bool _watch = true;
  bool _startup = true;
  bool _autoLoaded = false;
  bool _autoLoading = false;

  Future<void> _loadAuto() async {
    if (_autoLoading) return;
    _autoLoading = true;
    try {
      final w = await MoLibraryWatcher.watchEnabled();
      final s = await MoLibraryWatcher.startupEnabled();
      if (mounted) {
        setState(() {
          _watch = w;
          _startup = s;
          _autoLoaded = true;
        });
      }
    } catch (_) {}
  }

  /// 「自动扫描」：监视本机文件夹、启动时扫描一次，都默认开。
  List<Widget> _autoGroup(BuildContext context) {
    if (!_autoLoaded) unawaited(_loadAuto());
    return [
      const MoSetGroup(MoScanScopeText.autoGroup),
      MoSetCard(children: [
        MoSetRow(
          title: MoScanScopeText.watch,
          description: MoScanScopeText.watchDesc,
          trailing: MoSwitch(
            key: const ValueKey('mo-scope-watch'),
            value: _watch,
            semanticLabel: MoScanScopeText.watch,
            onChanged: (v) async {
              setState(() => _watch = v);
              await (await SharedPreferences.getInstance()).setBool(MoLibraryWatcher.watchKey, v);
              final w = widget.watcher ?? MoLibraryWatcher.instance;
              await (v ? w.start() : w.stop());
            },
          ),
        ),
        MoSetRow(
          title: MoScanScopeText.startup,
          trailing: MoSwitch(
            key: const ValueKey('mo-scope-startup'),
            value: _startup,
            semanticLabel: MoScanScopeText.startup,
            onChanged: (v) async {
              setState(() => _startup = v);
              await (await SharedPreferences.getInstance()).setBool(MoLibraryWatcher.startupKey, v);
            },
          ),
        ),
      ]),
    ];
  }

  Widget _recognitionResultRow(BuildContext context) {
    final c = context.mo;
    final counts = _recognition.counts;
    final running = _recognition.isRunning;
    final offline = !running && _recognition.lastError != null;
    final total = _recognition.total;
    Widget line;
    if (running) {
      line = Text(MoScanScopeText.recognitionRunning(_recognition.done, total),
          style: MoText.caption.copyWith(color: c.textTertiary));
    } else if (offline) {
      line = Row(children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: c.statusWarning, shape: BoxShape.circle),
        ),
        const SizedBox(width: MoSpace.s3),
        Flexible(
          child: Text(
              _recognition.lastErrorConnectivity
                  ? MoScanScopeText.recognitionUnreachable(counts.waiting)
                  : MoScanScopeText.recognitionOffline(counts.waiting),
              style: MoText.caption.copyWith(color: c.textTertiary)),
        ),
      ]);
    } else {
      line = Text(
          MoScanScopeText.recognitionCounts(counts.recognized, counts.pending, counts.unmatched),
          style: MoText.caption.copyWith(color: c.textTertiary));
    }
    return Padding(
      key: const ValueKey('mo-recognition-result'),
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
      child: Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(MoScanScopeText.recognitionResult,
                  style: MoText.body.copyWith(color: c.textPrimary)),
              line,
              if (running) ...[
                const SizedBox(height: MoSpace.s3),
                ClipRRect(
                  borderRadius: BorderRadius.circular(MoRadius.xs),
                  child: LinearProgressIndicator(
                    key: const ValueKey('mo-recognition-progress'),
                    value: total <= 0 ? 0 : (_recognition.done / total).clamp(0.0, 1.0),
                    minHeight: 2,
                    color: c.accentDefault,
                    backgroundColor: c.borderSubtle,
                  ),
                ),
              ],
            ],
          ),
        ),
        // 待确认大于 0 时「去确认」，只有没识别出来的时候「查看」。
        if (!running && !offline && (counts.pending > 0 || counts.unmatched > 0)) ...[
          const SizedBox(width: MoSpace.s6),
          // 行尾的幽灵键：字的右边缘落在基准线上。
          moFlushEnd(MoButton(
            key: const ValueKey('mo-recognition-review'),
            label: counts.pending > 0 ? MoScanScopeText.recognitionReview : MoScanScopeText.recognitionView,
            kind: MoButtonKind.ghost,
            small: true,
            onTap: () async {
              await moShowPendingDialog(context);
              await _recognition.refreshCounts();
            },
          )),
        ],
        if (offline && _recognition.lastErrorConnectivity) ...[
          const SizedBox(width: MoSpace.s6),
          const MoNetSettingsButton(),
        ],
        if (offline) ...[
          const SizedBox(width: MoSpace.s3),
          MoButton(
            key: const ValueKey('mo-recognition-retry'),
            label: MoScanScopeText.recognitionRetry,
            kind: MoButtonKind.ghost,
            small: true,
            onTap: () => unawaited(_recognition.run()),
          ),
        ],
      ]),
    );
  }

  /// 「识别」那一组：只有「识别结果」一行（开关在 设置 → 网络）。关着时写「识别未开启」，行尾「去开启」；
  /// 开着时一行数量或进度。
  List<Widget> _recognitionGroup(BuildContext context) {
    return [
      const MoSetGroup(MoScanScopeText.recognitionGroup),
      MoSetCard(children: [
        if (_settings.enabled)
          _recognitionResultRow(context)
        else
          MoSetRow(
            key: const ValueKey('mo-recognition-off'),
            title: MoScanScopeText.recognitionResult,
            description: MoScanScopeText.recognitionOff,
            trailing: moFlushEnd(MoButton(
              key: const ValueKey('mo-recognition-go-enable'),
              label: MoScanScopeText.recognitionGoEnable,
              kind: MoButtonKind.ghost,
              small: true,
              onTap: () => (widget.openNetwork ?? () => MoSettingsRouter.open(UnifiedSettingEntryIds.network))(),
            )),
          ),
      ]),
    ];
  }
}

/// 卡片最上面一行：扫描中 / 扫描结果。
class _ScanStatus extends StatelessWidget {
  const _ScanStatus.scanning({
    required MoScanProgress this.progress,
    required this.cancelling,
    required VoidCallback this.onCancel,
  })  : result = null,
        onClose = null;

  const _ScanStatus.done({required MoScanResult this.result, required VoidCallback this.onClose})
      : progress = null,
        cancelling = false,
        onCancel = null;

  final MoScanProgress? progress;
  final bool cancelling;
  final VoidCallback? onCancel;
  final MoScanResult? result;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final p = progress;
    final r = result;
    Widget text(String main, String? sub) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(main, style: MoText.body.copyWith(color: c.textPrimary)),
            if (sub != null && sub.isNotEmpty)
              Text(sub, style: MoText.caption.copyWith(color: c.textTertiary)),
          ],
        );
    if (p != null) {
      return Padding(
        key: const ValueKey('mo-scan-status'),
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  text(MoScanScopeText.scanningSource(p.sourceLabel), [
                    MoScanScopeText.scanningDetail(p.dirsRead, p.added),
                    if (p.sourcesLeft > 0) MoScanScopeText.sourcesLeft(p.sourcesLeft),
                  ].join(' · ')),
                  const SizedBox(height: MoSpace.s3),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(MoRadius.xs),
                    child: LinearProgressIndicator(
                      minHeight: 2,
                      color: c.accentDefault,
                      backgroundColor: c.borderSubtle,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: MoSpace.s6),
            moFlushEnd(MoButton(
              key: const ValueKey('mo-scan-cancel'),
              label: MoScanScopeText.cancel,
              kind: MoButtonKind.ghost,
              small: true,
              onTap: cancelling ? null : onCancel,
            )),
          ],
        ),
      );
    }
    final res = r!;
    final errors = res.errors.map(MoScanScopeText.failedSource).join('；');
    return Padding(
      key: const ValueKey('mo-scan-result'),
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
      child: Row(
        children: [
          Icon(
            res.cancelled ? Icons.info_outline_rounded : Icons.check_circle_outline_rounded,
            size: MoSize.icon.md,
            color: res.cancelled ? c.textTertiary : c.statusSuccess,
          ),
          const SizedBox(width: MoSpace.s5),
          Expanded(
            child: res.cancelled
                ? text(MoScanScopeText.cancelledShort(res.progress.added), errors.isEmpty ? null : errors)
                : text(
                    MoScanScopeText.done(res.progress.added, res.progress.removed),
                    ['刚刚', if (errors.isNotEmpty) errors].join(' · '),
                  ),
          ),
          MoIconButton(
            icon: Icons.close_rounded,
            tooltip: MoScanScopeText.close,
            small: true,
            onTap: onClose,
          ),
        ],
      ),
    );
  }
}

/// 扫描中：转圈加「扫描中」，点不了。
class _ScanningLabel extends StatelessWidget {
  const _ScanningLabel({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return SizedBox(
      height: MoSize.control.heightSm,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: 12,
          height: 12,
          child: CircularProgressIndicator(strokeWidth: 1.5, color: c.textTertiary),
        ),
        const SizedBox(width: MoSpace.s3),
        Text(MoScanScopeText.scanning, style: MoText.caption.copyWith(color: c.textTertiary)),
        const SizedBox(width: MoSpace.s3),
      ]),
    );
  }
}

/// WebDAV：一个连接一行。名字加描边标签；第二行「地址 · 多少个视频 · 上次扫描」，
/// 没扫过「地址 · 未扫描」，连不上时前面黄点；右边「扫描」只扫这一个连接。没有「选择目录」。
class _WholeConnectionRow extends StatelessWidget {
  const _WholeConnectionRow({
    super.key,
    required this.row,
    required this.scanningThis,
    required this.busy,
    required this.onScan,
    this.background = false,
  });

  final MoScopeSourceRow row;
  final bool scanningThis;
  final bool busy;

  /// 后台在检查这个来源：说明里加一段「后台检查中」。
  final bool background;
  final VoidCallback onScan;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final source = row.source;
    final title = source.label.isEmpty ? source.id : source.label;
    final last = row.lastScanAt;
    final error = row.lastError;
    final parts = <String>[
      if (error != null) error,
      if (error == null && row.suspect) MoScanScopeText.suspect,
      if (background) MoScanScopeText.background,
      if (source.address.isNotEmpty) source.address,
      if (last == null) MoScanScopeText.notScanned else ...[
        MoScanScopeText.videos(row.videoCount),
        MoScanScopeText.lastScan(last),
      ],
    ];
    final line = Text(
      parts.join(' · '),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: MoText.caption.copyWith(color: c.textTertiary),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56 - MoSpace.s4 * 2),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Flexible(
                  child: Text(title, overflow: TextOverflow.ellipsis, style: MoText.body.copyWith(color: c.textPrimary)),
                ),
                const SizedBox(width: MoSpace.s3),
                MoTag(_kindTag(source.kind), outline: true),
              ]),
              if (error != null)
                Row(children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(color: c.statusWarning, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: MoSpace.s3),
                  Flexible(child: line),
                ])
              else
                line,
            ]),
          ),
          const SizedBox(width: MoSpace.s6),
          if (scanningThis)
            _ScanningLabel(key: ValueKey('mo-scope-scan-${source.key}'))
          else
            moFlushEnd(MoButton(
              key: ValueKey('mo-scope-scan-${source.key}'),
              label: MoScanScopeText.scan,
              kind: MoButtonKind.ghost,
              small: true,
              onTap: busy ? null : onScan,
            )),
        ]),
      ),
    );
  }
}

/// 一个来源一行（本机的几个媒体库文件夹合成一行「本机」）。
class _SourceRow extends StatelessWidget {
  const _SourceRow({
    super.key,
    required this.title,
    required this.kind,
    required this.rows,
    required this.onPick,
    this.background = false,
  });

  final String title;
  final MoSourceKind kind;
  final List<MoScopeSourceRow> rows;
  final VoidCallback onPick;

  /// 后台在检查这里的来源：说明里加一段「后台检查中」。
  final bool background;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final roots = rows.fold<int>(0, (n, r) => n + r.roots.length);
    final videos = rows.fold<int>(0, (n, r) => n + r.videoCount);
    DateTime? last;
    String? error;
    for (final r in rows) {
      final t = r.lastScanAt;
      if (t != null && (last == null || t.isAfter(last))) last = t;
      error ??= r.lastError;
    }
    final parts = <String>[
      if (roots == 0) MoScanScopeText.notSelected else MoScanScopeText.selected(roots),
      if (roots > 0) MoScanScopeText.videos(videos),
      if (roots > 0 && last != null) MoScanScopeText.lastScan(last),
      if (rows.any((r) => r.suspect)) MoScanScopeText.suspect,
      if (background) MoScanScopeText.background,
    ];
    final line = Text(
      parts.join(' · '),
      style: MoText.caption.copyWith(color: c.textTertiary),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56 - MoSpace.s4 * 2),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(children: [
                    Flexible(
                      child: Text(title,
                          overflow: TextOverflow.ellipsis,
                          style: MoText.body.copyWith(color: c.textPrimary)),
                    ),
                    const SizedBox(width: MoSpace.s3),
                    MoTag(_kindTag(kind), outline: true),
                  ]),
                  if (error != null && roots > 0)
                    Row(children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration:
                            BoxDecoration(color: c.statusWarning, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: MoSpace.s3),
                      Flexible(
                        child: Text(
                          [error, ...parts].join(' · '),
                          style: MoText.caption.copyWith(color: c.textTertiary),
                        ),
                      ),
                    ])
                  else
                    line,
                ],
              ),
            ),
            const SizedBox(width: MoSpace.s6),
            MoButton(
              key: ValueKey('mo-scope-pick-${kind.name}-$title'),
              label: MoScanScopeText.pick,
              small: true,
              onTap: onPick,
            ),
          ],
        ),
      ),
    );
  }
}

// ======================================================================
// 选目录的对话框
// ======================================================================

class _TreeNode {
  _TreeNode(this.source, this.folder);

  final MoSourceRef source;
  final MoScopeFolder folder;
  List<_TreeNode>? children;
  bool expanded = false;
  bool loading = false;
  String? error;

  String get key => '${source.key}|${folder.relPath}';
}

enum _Check { off, on, inherited, partial }

/// 选择要扫描的目录。本机那一行的树最上面一层是各个媒体库文件夹；WebDAV / SMB
/// 是连接根下面的文件夹（不提供「整个连接」）。
class MoScanScopeDialog extends StatefulWidget {
  const MoScanScopeDialog({super.key, required this.scope, required this.rows, this.downloadSavePath});

  final MoLibraryScope scope;
  final List<MoScopeSourceRow> rows;

  /// 下载的默认保存位置（测试注入）；默认读下载设置。
  final Future<String> Function()? downloadSavePath;

  @override
  State<MoScanScopeDialog> createState() => _MoScanScopeDialogState();
}

class _MoScanScopeDialogState extends State<MoScanScopeDialog> {
  final List<_TreeNode> _top = [];
  bool _topLoading = true;
  String? _topError;
  bool _saving = false;

  /// 勾上的目录：来源 → (相对路径 → locator)。
  final Map<MoSourceRef, Map<String, String>> _selected = {};

  /// 在这个对话框里移除了的本机文件夹（保存时跳过）。
  final Set<MoSourceRef> _removed = {};

  bool get _isLocal => widget.rows.every((r) => r.source.kind == MoSourceKind.local);

  @override
  void initState() {
    super.initState();
    for (final row in widget.rows) {
      _selected[row.source] = {for (final r in row.roots) r.relPath: r.locator};
    }
    unawaited(_loadTop());
  }

  Future<void> _loadTop() async {
    setState(() {
      _topLoading = true;
      _topError = null;
    });
    try {
      final nodes = <_TreeNode>[];
      if (_isLocal) {
        for (final row in widget.rows) {
          final root = await widget.scope.rootFolder(row.source);
          if (root == null) continue;
          nodes.add(_TreeNode(row.source, root));
        }
      } else {
        final source = widget.rows.single.source;
        final folders = await widget.scope.browse(source, null);
        nodes.addAll(folders.map((f) => _TreeNode(source, f)));
      }
      if (!mounted) return;
      setState(() {
        _top
          ..clear()
          ..addAll(nodes);
        _topLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _topLoading = false;
        _topError = _errorText(e);
      });
    }
  }

  Future<void> _expand(_TreeNode node) async {
    if (node.expanded) {
      setState(() => node.expanded = false);
      return;
    }
    setState(() {
      node.expanded = true;
      node.error = null;
      node.loading = node.children == null;
    });
    if (node.children != null) return;
    try {
      final folders = await widget.scope.browse(node.source, node.folder);
      if (!mounted) return;
      setState(() {
        node.children = folders.map((f) => _TreeNode(node.source, f)).toList();
        node.loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        node.loading = false;
        node.error = _errorText(e);
      });
    }
  }

  static String _errorText(Object e) => moScopeBrowseError(e);

  _Check _check(_TreeNode node) {
    final sel = _selected[node.source] ?? const <String, String>{};
    final rel = node.folder.relPath;
    if (sel.containsKey(rel)) return _Check.on;
    for (final s in sel.keys) {
      if (s != rel && (s.isEmpty || rel.startsWith('$s/'))) return _Check.inherited;
    }
    for (final s in sel.keys) {
      if (rel.isEmpty ? s.isNotEmpty : s.startsWith('$rel/')) return _Check.partial;
    }
    return _Check.off;
  }

  void _toggle(_TreeNode node) {
    final state = _check(node);
    if (state == _Check.inherited) return;
    final sel = _selected.putIfAbsent(node.source, () => <String, String>{});
    final rel = node.folder.relPath;
    setState(() {
      if (state == _Check.on) {
        sel.remove(rel);
      } else {
        // 勾上父目录：下面单独勾过的并进来。
        sel.removeWhere((s, _) => rel.isEmpty ? true : s.startsWith('$rel/'));
        sel[rel] = node.folder.locator;
      }
    });
  }

  int get _selectedCount => _selected.values.fold(0, (n, m) => n + m.length);

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      for (final row in widget.rows) {
        if (_removed.contains(row.source)) continue;
        final sel = _selected[row.source] ?? const <String, String>{};
        await widget.scope.save(row.source, [
          for (final e in sel.entries)
            MoScopeFolder(relPath: e.key, name: e.key.split('/').last, locator: e.value),
        ]);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        BlurSnackBar.show(context, '没能保存：$e');
      }
    }
  }

  /// 移除一个本机文件夹：从来源列表、扫描范围里马上去掉，已扫到的记录一起删。
  Future<void> _remove(_TreeNode node) async {
    // 移除的正好是下载的保存位置（或它的上层）时先确认。
    if (!await moConfirmRemoveFolder(context, node.source, always: false, savePath: widget.downloadSavePath) || !mounted) return;
    try {
      await widget.scope.removeLocalFolder(node.source);
      if (!mounted) return;
      setState(() {
        _removed.add(node.source);
        _selected.remove(node.source);
        _top.remove(node);
      });
      BlurSnackBar.show(context, '${MoScanScopeText.removed} ${node.source.label.isEmpty ? node.source.id : node.source.label}');
    } catch (e) {
      if (mounted) BlurSnackBar.show(context, '没能移除：$e');
    }
  }

  List<Widget> _rows(List<_TreeNode> nodes, int level) {
    final out = <Widget>[];
    for (final node in nodes) {
      out.add(_TreeRow(
        key: ValueKey('mo-tree-${node.key}'),
        level: level,
        name: node.folder.name.isEmpty ? node.source.label : node.folder.name,
        // 本机树最上层写完整路径，两个同名文件夹才分得清。
        detail: level == 0 && node.source.kind == MoSourceKind.local ? node.source.id : null,
        expanded: node.expanded,
        check: _check(node),
        onExpand: () => unawaited(_expand(node)),
        onToggle: () => _toggle(node),
        // 本机文件夹最上面一层能移除。
        onRemove: level == 0 && node.source.kind == MoSourceKind.local ? () => unawaited(_remove(node)) : null,
      ));
      if (!node.expanded) continue;
      if (node.loading) {
        out.add(_TreeMessage(level: level + 1, text: MoScanScopeText.loading, loading: true));
      } else if (node.error != null) {
        out.add(_TreeMessage(
          level: level + 1,
          text: node.error!,
          error: true,
          onRetry: () {
            node.expanded = false;
            unawaited(_expand(node));
          },
        ));
      } else if (node.children != null && node.children!.isEmpty) {
        out.add(_TreeMessage(level: level + 1, text: MoScanScopeText.empty));
      } else if (node.children != null) {
        out.addAll(_rows(node.children!, level + 1));
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final title = _isLocal
        ? MoScanScopeText.local
        : (widget.rows.single.source.label.isEmpty
            ? widget.rows.single.source.id
            : widget.rows.single.source.label);
    final subtitle = '$title · ${_kindTag(widget.rows.first.source.kind)}';
    Widget treeContent;
    if (_topLoading) {
      treeContent = const _TreeMessage(level: 0, text: MoScanScopeText.loading, loading: true);
    } else if (_topError != null) {
      treeContent = _TreeMessage(
          level: 0, text: _topError!, error: true, onRetry: () => unawaited(_loadTop()));
    } else if (_top.isEmpty) {
      treeContent = _TreeMessage(
          level: 0, text: _isLocal ? MoScanScopeText.noLocalFolders : MoScanScopeText.empty);
    } else {
      treeContent = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _rows(_top, 0),
      );
    }
    return MoDialogFrame(
      width: MoSize.layout.dialogWidthMd,
      title: MoScanScopeText.dialogTitle,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(subtitle, style: MoText.bodySm.copyWith(color: c.textSecondary)),
          const SizedBox(height: MoSpace.s5),
          Container(
            key: const ValueKey('mo-scope-tree'),
            height: 360,
            decoration: BoxDecoration(
              color: c.surfaceSunken,
              border: Border.all(color: c.borderDefault),
              borderRadius: BorderRadius.circular(MoRadius.md),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(MoRadius.md),
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: MoSpace.s2),
                child: treeContent,
              ),
            ),
          ),
          const SizedBox(height: MoSpace.s4),
          Text(MoScanScopeText.dialogNote,
              style: MoText.caption.copyWith(color: c.textTertiary)),
        ],
      ),
      actions: [
        Expanded(
          child: Text(
            MoScanScopeText.selected(_selectedCount),
            key: const ValueKey('mo-scope-count'),
            style: MoText.caption.copyWith(color: c.textTertiary),
          ),
        ),
        MoButton(
          label: MoScanScopeText.cancel,
          kind: MoButtonKind.ghost,
          onTap: () => Navigator.of(context).pop(false),
        ),
        MoButton(
          key: const ValueKey('mo-scope-save'),
          label: MoScanScopeText.save,
          kind: MoButtonKind.primary,
          onTap: _saving ? null : () => unawaited(_save()),
        ),
      ],
    );
  }
}

/// 树的一行：展开箭头（16）、勾选框（16）、文件夹图标（16）、名字；行高 32，
/// 每层缩进 20。
class _TreeRow extends StatelessWidget {
  const _TreeRow({
    super.key,
    required this.level,
    required this.name,
    required this.expanded,
    required this.check,
    required this.onExpand,
    required this.onToggle,
    this.detail,
    this.onRemove,
  });

  final int level;
  final String name;

  /// 名字右边的灰字（本机媒体库文件夹的完整路径），放不下截断，tooltip 给全。
  final String? detail;
  final bool expanded;
  final _Check check;
  final VoidCallback onExpand;
  final VoidCallback onToggle;

  /// 行尾的「移除」（本机文件夹最上面一层）；null 时不显示。
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final inherited = check == _Check.inherited;
    return SizedBox(
      height: 32,
      child: Padding(
        padding: EdgeInsets.only(left: MoSpace.s4 + level * 20.0, right: MoSpace.s5),
        child: Row(
          children: [
            MoPressable(
              onTap: onExpand,
              semanticLabel: expanded ? '收起' : '展开',
              builder: (context, state) => SizedBox(
                width: 20,
                height: 32,
                child: Icon(
                  expanded ? Icons.expand_more_rounded : Icons.chevron_right_rounded,
                  size: 16,
                  color: state.hovered ? c.textPrimary : c.textTertiary,
                ),
              ),
            ),
            const SizedBox(width: MoSpace.s2),
            MoPressable(
              onTap: inherited ? null : onToggle,
              semanticLabel: name,
              focusRadius: MoRadius.sm,
              builder: (context, state) => _MoCheckBox(check: check, hovered: state.hovered),
            ),
            const SizedBox(width: MoSpace.s4),
            Icon(Icons.folder_outlined,
                size: 16, color: inherited ? c.textDisabled : c.textSecondary),
            const SizedBox(width: MoSpace.s4),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onExpand,
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: MoText.bodySm.copyWith(
                            color: inherited ? c.textTertiary : c.textPrimary),
                      ),
                    ),
                    if (detail != null) ...[
                      const SizedBox(width: MoSpace.s5),
                      Expanded(
                        child: Tooltip(
                          message: detail!,
                          child: Text(
                            detail!,
                            key: const ValueKey('mo-tree-detail'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.right,
                            style: MoText.caption.copyWith(color: c.textTertiary),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (inherited)
              Text(MoScanScopeText.included,
                  style: MoText.caption.copyWith(color: c.textTertiary)),
            if (onRemove != null) ...[
              const SizedBox(width: MoSpace.s4),
              MoButton(
                key: ValueKey('mo-tree-remove-$name'),
                label: MoScanScopeText.remove,
                kind: MoButtonKind.ghost,
                small: true,
                onTap: onRemove,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 16 × 16 的勾选框，四种样子。
class _MoCheckBox extends StatelessWidget {
  const _MoCheckBox({required this.check, this.hovered = false});

  final _Check check;
  final bool hovered;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final on = check == _Check.on;
    final inherited = check == _Check.inherited;
    final partial = check == _Check.partial;
    final fill = on
        ? c.accentDefault
        : inherited
            ? c.textDisabled
            : Colors.transparent;
    final border = on
        ? c.accentDefault
        : inherited
            ? c.textDisabled
            : partial
                ? c.accentDefault
                : (hovered ? c.borderStrong : c.borderDefault);
    return Container(
      key: ValueKey('mo-check-${check.name}'),
      width: 16,
      height: 16,
      decoration: BoxDecoration(
        color: fill,
        border: Border.all(color: border, width: partial ? 1.5 : 1),
        borderRadius: BorderRadius.circular(MoRadius.sm),
      ),
      child: on || inherited
          ? Icon(Icons.check_rounded, size: 12, color: c.textOnAccent)
          : partial
              ? Center(
                  child: Container(width: 8, height: 2, color: c.accentDefault),
                )
              : null,
    );
  }
}

/// 树里的一行提示：正在读取、读不出来（加「重试」）、里面没有文件夹。
class _TreeMessage extends StatelessWidget {
  const _TreeMessage({
    required this.level,
    required this.text,
    this.loading = false,
    this.error = false,
    this.onRetry,
  });

  final int level;
  final String text;
  final bool loading;
  final bool error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return SizedBox(
      height: 32,
      child: Padding(
        padding: EdgeInsets.only(left: MoSpace.s4 + level * 20.0 + 22, right: MoSpace.s5),
        child: Row(
          children: [
            if (loading) ...[
              SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 1.5, color: c.textTertiary),
              ),
              const SizedBox(width: MoSpace.s4),
            ],
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MoText.caption.copyWith(color: error ? c.statusDanger : c.textTertiary),
              ),
            ),
            if (onRetry != null)
              MoButton(
                label: MoScanScopeText.retry,
                kind: MoButtonKind.ghost,
                small: true,
                onTap: onRetry,
              ),
          ],
        ),
      ),
    );
  }
}

/// 目录树读不出来时写的原因。路径对应的对话框也用。
String moScopeBrowseError(Object e) {
  final text = e.toString();
  if (text.contains('SocketException') || text.contains('Connection refused')) return '连不上';
  if (text.contains('401') || text.contains('403')) return '没有权限（账号或密码不对）';
  if (text.contains('PathNotFoundException') || text.contains('cannot find')) return '文件夹不存在';
  return text.length > 60 ? '读不出来：${text.substring(0, 60)}…' : '读不出来：$text';
}

/// 网络来源下面那一行：「定时检查」，说明写上次检查的时间（没检查成时黄点写原因），右边选间隔。
class _RemoteCheckRow extends StatelessWidget {
  const _RemoteCheckRow({required this.source, required this.checks, this.statusOf});
  final MoSourceRef source;
  final MoRemoteChecks checks;
  final MoRemoteCheckStatus? Function(MoSourceRef source)? statusOf;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: checks,
        builder: (context, _) {
          final st = statusOf != null ? statusOf!(source) : checks.statusOf(source);
          final error = st?.error;
          final at = st?.checkedAt;
          final c = context.mo;
          return Padding(
            padding: const EdgeInsets.only(left: MoSpace.s8),
            child: MoSetRow(
            key: ValueKey('mo-scope-check-${source.key}'),
            title: MoScanScopeText.remoteCheck,
            description: error != null ? null : (at == null ? MoScanScopeText.remoteNever : MoScanScopeText.remoteChecked(at)),
            below: error == null
                ? null
                : Row(key: ValueKey('mo-scope-check-error-${source.key}'), children: [
                    Container(width: 6, height: 6, decoration: BoxDecoration(color: c.statusWarning, shape: BoxShape.circle)),
                    const SizedBox(width: MoSpace.s3),
                    Flexible(child: Text(error, style: MoText.caption.copyWith(color: c.textTertiary))),
                  ]),
            trailing: MoSelect<MoCheckEvery>(
              key: ValueKey('mo-scope-check-every-${source.key}'),
              value: checks.everyOf(source),
              semanticLabel: MoScanScopeText.remoteCheck,
              options: [for (final e in MoCheckEvery.values) MoSelectOption(e, e.label)],
              onChanged: (e) => unawaited(checks.setEvery(source, e)),
            ),
          ));
        },
      );
}
