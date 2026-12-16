import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/download/components/mo_component_ui.dart';
import 'package:nipaplay/moduo/download/mo_dl_settings_common.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';
import 'package:nipaplay/moduo/download/mo_qbit_managed_section.dart';
import 'package:nipaplay/moduo/download/mo_qbit_component.dart';
import 'package:nipaplay/moduo/download/mo_qbit_prefs.dart';
import 'package:nipaplay/moduo/library/mo_add_source.dart';
import 'package:nipaplay/moduo/library/mo_library_scope.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/platform/mo_autostart.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/settings/mo_settings_scan_scope.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/services/desktop_exit_preferences.dart';
import 'package:nipaplay/settings/unified_settings_entries.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 文案。
abstract final class MoDownloaderText {
  static const title = '下载器';
  static const gSave = '保存位置';
  static const savePath = '默认保存位置';
  static const savePathEmpty = '默认位置';
  static String free(String size) => '剩余 $size';
  static const tempEnabled = '未下完的文件另放一处';
  static const tempEnabledDesc = '下完后移到保存位置';
  static const tempPath = '临时位置';
  static const unreachable = '这个位置现在打不开，新任务会出错';
  static const saveNote = '更改只用于以后新加的任务，已有的任务不搬动';
  static const fallbackNote = '程序目录不能写入，改用这里';
  static const outOfLibraryHint = '新的保存位置不在媒体库里，可以在 设置 › 媒体来源 添加';
  // 老用户改用程序目录下的 dkp\anime。
  static String get animeOffer => '可改为程序目录下的 ${MoManagedQbit.animeFolderLabel} 文件夹';
  static const animeUse = '改用';
  static const animeDecline = '不用';
  // 下载-按番剧分文件夹。
  static const seriesFolders = '按番剧分文件夹';
  static const seriesFoldersDesc = '知道是哪部番时，放进以番名命名的文件夹';
  static const tasks = '任务';
  static const change = '更改';
  static const sequential = '边下边播';
  static const sequentialDesc = '按顺序下载，未下完也能播放';
  static const gRun = '运行';
  static const startWithModuo = '随摩多启动';
  static const keepRunning = '关闭窗口后继续在后台运行';
  static const keepRunningDesc = '缩到系统托盘，下载、做种和远程访问不中断';
  static const autostart = '开机时自动启动摩多';
  static const autostartDesc = '启动后缩在系统托盘';
  static const import = '下完入库';
  static String mappingTo(String source, String rel) => '对应 $source${rel.isEmpty ? '' : ' · $rel'}';
  static const notInScope = '目录不在扫描范围内，下完不入库';
  static const goPick = '去勾选';
  static const addMapping = '添加对应';
  static const addMappingDesc = '把保存位置对应到媒体来源，下完才能入库';
  static const remove = '移除';
  static const mappingTitle = '这个路径在摩多里是哪里？';
  static const mappingQbit = '下载的保存位置';
  static const mappingQbitHint = r'D:\Downloads\anime';
  static const mappingQbitDesc = '包含子目录';
  static const mappingPick = '从现有的保存路径里选';
  static const mappingSource = '摩多里的来源和目录';
  static const wholeSource = '整个来源';
  static const inScope = '在扫描范围里';
  static String mappingOutOfScope(String name) => '「$name」不在扫描范围内，在媒体来源里勾选后才会入库';
  static const loading = '正在读取…';
  static const empty = '里面没有文件夹';
  static const retry = '重试';
  static const noSources = '还没有媒体来源，先在媒体库里添加';
  static const cancel = '取消';
  static const save = '保存';
}

/// 下载器的「从本地文件导入」（宽 480，和反吸血同一个对话框）。返回要导入的结果；取消时 null。
Future<MoQbitImportCheck?> moQbitImportDialog(BuildContext context, MoQbitComponent qc, {List<String>? initial}) =>
    moComponentImportDialog<MoQbitImportCheck>(
      context,
      keyPrefix: 'mo-dlver',
      body: MoQbitUpdateText.importBody,
      okLabel: MoComponentText.importUpdate,
      check: qc.checkImport,
      debugPickFiles: MoDownloaderSettingsPage.debugPickFiles,
      initial: initial,
      verdict: (c) {
        final (MoDotTone tone, String text) = switch (c.kind) {
          MoQbitImportKind.verified => (MoDotTone.success, MoComponentText.importVerified(c.version)),
          MoQbitImportKind.unverified => (MoDotTone.warning, MoComponentText.importUnverified(c.version)),
          MoQbitImportKind.older => (MoDotTone.danger, MoComponentText.importOlder(qc.activeVersion)),
          MoQbitImportKind.same => (MoDotTone.danger, MoQbitUpdateText.importSame),
          MoQbitImportKind.notQbit => (MoDotTone.danger, MoQbitUpdateText.importNotQbit),
        };
        return MoImportVerdict(tone: tone, text: text, name: c.kind.name, usable: c.usable);
      },
    );

/// 「剩余 182 GB」。
String moFreeSize(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var v = bytes.toDouble();
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v >= 100 || i == 0 ? v.toStringAsFixed(0) : v.toStringAsFixed(1)} ${units[i]}';
}

/// 设置 → 下载器：保存位置、下完入库、任务、运行、版本（单独更新，照反吸血的「版本」一组）。
class MoDownloaderSettingsPage extends StatefulWidget {
  const MoDownloaderSettingsPage(
      {super.key, this.downloads, this.scope, this.managed, this.prefs, this.pathExists, this.component, this.now});

  final MoDownloads? downloads;

  /// 测试用：托管模式（默认跟 [downloads] 用同一个）。
  final MoManagedQbit? managed;

  /// 测试用：来源和扫描范围（默认读媒体库）。
  final MoLibraryScope? scope;

  /// 测试用：下载器的设置。
  final MoQbitPrefs? prefs;

  /// 测试用：位置打不打得开。
  final bool Function(String path)? pathExists;

  /// 测试用：下载器的版本和单独更新。
  final MoQbitComponent? component;
  final DateTime Function()? now;

  /// 测试用：「从本地文件导入」选文件。
  static Future<List<String>> Function()? debugPickFiles;

  /// 测试用（截图集）：经设置页打开时位置打不打得开。
  @visibleForTesting
  static bool Function(String path)? debugPathExists;

  @override
  State<MoDownloaderSettingsPage> createState() => _MoDownloaderSettingsPageState();
}

class _MoDownloaderSettingsPageState extends State<MoDownloaderSettingsPage> with MoDlPrefsApply {
  bool _sequential = false;
  bool _seriesFolders = true;
  bool _startOnLaunch = true;
  bool _keepRunning = true;
  bool _autostart = false;
  List<MoPathMapping> _mappings = const [];
  late final MoLibraryScope _scope = widget.scope ?? MoLibraryScope();

  @override
  MoDownloads get downloads => widget.downloads ?? MoDownloads.instance;
  @override
  MoQbitPrefs get qbitPrefs => widget.prefs ?? MoQbitPrefs.instance;
  @override
  MoManagedQbit get managed => widget.managed ?? downloads.managed;

  MoDownloads get _d => downloads;
  MoDownloadsSettings get _s => _d.settings;
  MoQbitComponent get _qc => widget.component ?? managed.component;

  bool _exists(String p) =>
      (widget.pathExists ?? MoDownloaderSettingsPage.debugPathExists ?? (x) => Directory(x).existsSync())(p);

  @override
  void initState() {
    super.initState();
    _d.addListener(_changed);
    managed.addListener(_changed);
    qbitPrefs.addListener(_changed);
    _scope.addListener(_changed);
    _qc.addListener(_changed);
    unawaited(_load());
    unawaited(_loadAnimeOffer());
  }

  /// 要试写程序目录，单独读，不挡别的。
  Future<void> _loadAnimeOffer() async {
    String? offer;
    try {
      offer = await managed.animeDirOffer();
    } catch (_) {}
    if (mounted && offer != null) setState(() => _animeOffer = offer);
  }

  @override
  void dispose() {
    _d.removeListener(_changed);
    managed.removeListener(_changed);
    qbitPrefs.removeListener(_changed);
    _scope.removeListener(_changed);
    _qc.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final v = _qc.justUpdatedTo;
    if (v != null && mounted) {
      _qc.justUpdatedTo = null;
      BlurSnackBar.show(context, MoQbitUpdateText.updated(v));
    }
    if (mounted) setState(() {});
  }

  Future<void> _import() async {
    final c = await moQbitImportDialog(context, _qc);
    if (c != null) unawaited(_qc.applyImport(c));
  }

  Future<void> _load() async {
    if (!qbitPrefs.loaded) await qbitPrefs.load();
    final sequential = await _s.sequential();
    final seriesFolders = await _s.seriesFolders();
    final mappings = await _s.mappings();
    final start = await managed.startOnLaunch();
    final keep = await DesktopExitPreferences.keepRunningInBackground();
    final auto = await MoAutostart.instance.enabled();
    try {
      await _scope.load();
    } catch (_) {}
    String? fallbackFrom;
    String? defaultDir;
    try {
      final prefs = await SharedPreferences.getInstance();
      fallbackFrom = prefs.getString(MoManagedQbit.defaultSaveFallbackKey);
      defaultDir = prefs.getString(MoManagedQbit.defaultSaveDirKey);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _fallbackFrom = fallbackFrom;
      _defaultDir = defaultDir;
      _sequential = sequential;
      _seriesFolders = seriesFolders;
      _mappings = mappings;
      _startOnLaunch = start;
      _keepRunning = keep;
      _autostart = auto;
    });
  }

  String get _savePath => qbitPrefs.text('save_path');

  /// 新装时程序目录下的默认文件夹（dkp\anime）写不进去、退回了别处：本来想用的那个；没退回时 null。
  String? _fallbackFrom;
  String? _defaultDir;

  /// 程序目录下的 dkp\anime（能写、没点过「不用」时）；现在的默认保存位置不是它时，多一行提议改用。
  String? _animeOffer;
  bool _adopting = false;

  bool get _showAnimeOffer =>
      _animeOffer != null && MoPathMapping.norm(_animeOffer!) != MoPathMapping.norm(_savePath);

  /// 「改用」：建 dkp\anime，默认保存位置改成它（摩多记的那份和下载器两处；已有任务不搬，见 [MoQbitPrefs.toApi]），
  /// 记进来源列表、整个文件夹算进扫描范围（照新装的做法）。送不过去时这一行留着。
  Future<void> _adoptAnime() async {
    if (_adopting) return;
    setState(() => _adopting = true);
    try {
      final dir = await managed.adoptAnimeDir();
      final r = await applyPrefs({'save_path': dir});
      if (r == MoQbitPrefResult.failed) return;
      await _s.setSavePath(dir);
      try {
        await _scope.addLocalFolder(dir, scan: false);
        await (await SharedPreferences.getInstance()).setBool(moDefaultSaveDirAddedKey, true);
      } catch (e) {
        debugPrint('[MoDownloaderSettings] 默认文件夹没加进媒体库: ${e.runtimeType}');
      }
      if (mounted) setState(() => _animeOffer = null);
    } catch (e) {
      if (mounted) BlurSnackBar.show(context, '没能改用：$e');
    } finally {
      if (mounted) setState(() => _adopting = false);
    }
  }

  Future<void> _declineAnime() async {
    await managed.declineAnimeDir();
    if (mounted) setState(() => _animeOffer = null);
  }

  /// 现在的保存位置就是退回去的那个默认位置：下面写一行说明。
  bool get _onFallback =>
      _fallbackFrom != null && _defaultDir != null && MoPathMapping.norm(_defaultDir!) == MoPathMapping.norm(_savePath);

  /// 保存位置换到了媒体库扫描范围以外：提示一次（只一次，以后不再提示；不自动跟着加进媒体库）。
  static const outOfLibraryHintKey = 'moduo_save_path_out_of_library_hinted';

  bool _inLibrary(String path) {
    final want = MoPathMapping.norm(path);
    for (final row in _scope.rows) {
      if (row.source.kind != MoSourceKind.local) continue;
      for (final r in row.roots) {
        final root = MoPathMapping.norm(r.locator);
        if (want == root || want.startsWith('$root/')) return true;
      }
    }
    return false;
  }

  String _label(MoSourceRef s) {
    for (final r in _scope.rows) {
      if (r.source == s) return r.source.label.isNotEmpty ? r.source.label : r.source.id;
    }
    return s.label.isNotEmpty ? s.label : s.id;
  }

  bool _covered(MoSourceRef source, String rel) =>
      _scope.rows.any((r) => r.source == source && r.roots.any((root) => root.covers(rel)));

  Future<void> _editMapping([MoPathMapping? existing]) async {
    final suggestions = <String>{
      if (_savePath.isNotEmpty) _savePath,
      for (final t in _d.torrents) t.savePath,
    }..removeWhere((s) => s.isEmpty);
    final def = await _d.defaultSavePath();
    if (def.isNotEmpty) suggestions.add(def);
    if (!mounted) return;
    final m = await showInViewDialog<MoPathMapping>(
      context: context,
      barrierColor: context.mo.scrimModal,
      builder: (_) => MoPathMappingDialog(
        scope: _scope,
        suggestions: suggestions.toList()..sort(),
        initial: existing,
      ),
    );
    if (m == null) return;
    final next = [
      for (final x in _mappings)
        if (!identical(x, existing)) x,
      m,
    ];
    await _s.setMappings(next);
    await _d.reloadMappings();
    if (mounted) setState(() => _mappings = next);
  }

  Future<void> _removeMapping(MoPathMapping m) async {
    final next = [..._mappings]..remove(m);
    await _s.setMappings(next);
    await _d.reloadMappings();
    if (mounted) setState(() => _mappings = next);
  }

  Future<void> _pickSavePath() async {
    final v = await getDirectoryPath(initialDirectory: _savePath.isEmpty ? null : _savePath);
    if (v == null || v.trim().isEmpty) return;
    final r = await applyPrefs({'save_path': v.trim()});
    // 摩多加任务时带的保存位置跟着改（加的任务照旧走这个位置）。
    if (r != MoQbitPrefResult.failed) {
      await _s.setSavePath(v.trim());
      await _hintIfOutOfLibrary(v.trim());
    }
  }

  Future<void> _hintIfOutOfLibrary(String path) async {
    if (_inLibrary(path)) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(outOfLibraryHintKey) ?? false) return;
    await prefs.setBool(outOfLibraryHintKey, true);
    if (mounted) BlurSnackBar.show(context, MoDownloaderText.outOfLibraryHint);
  }

  Future<void> _pickTempPath() async {
    final cur = qbitPrefs.text('temp_path');
    final v = await getDirectoryPath(initialDirectory: cur.isEmpty ? null : cur);
    if (v == null || v.trim().isEmpty) return;
    await applyPrefs({'temp_path': v.trim()});
  }

  /// 第二行：路径 ·「剩余 182 GB」；打不开时不写剩余空间，下面一行黄点。
  (String, Widget?) _pathLine(String path, {bool sameDiskAsSave = true}) {
    if (path.isEmpty) return (MoDownloaderText.savePathEmpty, null);
    if (!_exists(path)) {
      return (
        path,
        const MoDotState(key: ValueKey('mo-dlset-path-unreachable'), tone: MoDotTone.warning, label: MoDownloaderText.unreachable),
      );
    }
    final free = sameDiskAsSave ? _d.server.freeSpace : null;
    return (free == null ? path : '$path · ${MoDownloaderText.free(moFreeSize(free))}', null);
  }

  static String _drive(String p) => p.length >= 2 && p[1] == ':' ? p.substring(0, 2).toUpperCase() : p;

  @override
  Widget build(BuildContext context) {
    var (saveDesc, saveBelow) = _pathLine(_savePath);
    if (saveBelow == null && _onFallback) {
      saveBelow = const MoDotState(key: ValueKey('mo-dlset-save-fallback'), tone: MoDotTone.warning, label: MoDownloaderText.fallbackNote);
    }
    final temp = qbitPrefs.text('temp_path');
    final (tempDesc, tempBelow) = _pathLine(temp, sameDiskAsSave: _drive(temp) == _drive(_savePath));
    return MoSetBody(
      title: MoDownloaderText.title,
      children: [
        MoDlRunBanner(downloads: _d),
        const MoSetGroup(MoDownloaderText.gSave, first: true),
        MoSetCard(children: [
          MoSetRow(
            key: const ValueKey('mo-qbit-save-path'),
            title: MoDownloaderText.savePath,
            description: saveDesc,
            below: saveBelow,
            trailing: MoButton(
              key: const ValueKey('mo-qbit-save-path-change'),
              label: MoDownloaderText.change,
              kind: MoButtonKind.secondary,
              small: true,
              onTap: () => unawaited(_pickSavePath()),
            ),
          ),
          if (_showAnimeOffer)
            MoSetRow(
              key: const ValueKey('mo-dlset-anime-offer'),
              title: MoDownloaderText.animeOffer,
              description: _animeOffer!,
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                MoButton(
                  key: const ValueKey('mo-dlset-anime-use'),
                  label: MoDownloaderText.animeUse,
                  kind: MoButtonKind.secondary,
                  small: true,
                  onTap: _adopting ? null : () => unawaited(_adoptAnime()),
                ),
                const SizedBox(width: MoSpace.s3),
                MoButton(
                  key: const ValueKey('mo-dlset-anime-decline'),
                  label: MoDownloaderText.animeDecline,
                  kind: MoButtonKind.ghost,
                  small: true,
                  onTap: _adopting ? null : () => unawaited(_declineAnime()),
                ),
              ]),
            ),
          MoSetRow(
            title: MoDownloaderText.seriesFolders,
            description: MoDownloaderText.seriesFoldersDesc,
            trailing: MoSwitch(
              key: const ValueKey('mo-dlset-series-folders'),
              value: _seriesFolders,
              semanticLabel: MoDownloaderText.seriesFolders,
              onChanged: (v) async {
                await _s.setSeriesFolders(v);
                if (mounted) setState(() => _seriesFolders = v);
              },
            ),
          ),
          MoSetRow(
            title: MoDownloaderText.tempEnabled,
            description: MoDownloaderText.tempEnabledDesc,
            trailing: MoSwitch(
              key: const ValueKey('mo-dlset-temp-enabled'),
              value: qbitPrefs.flag('temp_path_enabled'),
              semanticLabel: MoDownloaderText.tempEnabled,
              onChanged: (v) {
                final sep = Platform.pathSeparator;
                unawaited(applyPrefs({
                  'temp_path_enabled': v,
                  // 第一次打开时临时位置用保存位置下的 temp（和下载器自己的默认一样）。
                  if (v && temp.isEmpty && _savePath.isNotEmpty) 'temp_path': '$_savePath${sep}temp',
                }));
              },
            ),
          ),
          if (qbitPrefs.flag('temp_path_enabled'))
            moIndented(MoSetRow(
              key: const ValueKey('mo-dlset-temp-path'),
              title: MoDownloaderText.tempPath,
              description: tempDesc,
              below: tempBelow,
              trailing: MoButton(
                key: const ValueKey('mo-dlset-temp-path-change'),
                label: MoDownloaderText.change,
                kind: MoButtonKind.secondary,
                small: true,
                onTap: () => unawaited(_pickTempPath()),
              ),
            )),
        ]),
        const MoCardNote(MoDownloaderText.saveNote),
        const MoSetGroup(MoDownloaderText.import),
        MoSetCard(children: [
          for (final m in _mappings) _mappingRow(context, m),
          MoSetRow(
            title: MoDownloaderText.addMapping,
            description: MoDownloaderText.addMappingDesc,
            trailing: MoButton(
              key: const ValueKey('mo-qbit-add-mapping'),
              label: MoDownloaderText.addMapping,
              small: true,
              onTap: () => unawaited(_editMapping()),
            ),
          ),
        ]),
        const MoSetGroup(MoDownloaderText.tasks),
        MoSetCard(children: [
          MoSetRow(
            title: MoDownloaderText.sequential,
            description: MoDownloaderText.sequentialDesc,
            trailing: MoSwitch(
              value: _sequential,
              semanticLabel: MoDownloaderText.sequential,
              onChanged: (v) async {
                await _s.setSequential(v);
                setState(() => _sequential = v);
              },
            ),
          ),
        ]),
        const MoSetGroup(MoDownloaderText.gRun),
        MoSetCard(children: [
          MoDlStatusRow(downloads: _d),
          MoSetRow(
            title: MoDownloaderText.startWithModuo,
            trailing: MoSwitch(
              key: const ValueKey('mo-qbit-start-on-launch'),
              value: _startOnLaunch,
              semanticLabel: MoDownloaderText.startWithModuo,
              onChanged: (v) async {
                await managed.setStartOnLaunch(v);
                setState(() => _startOnLaunch = v);
              },
            ),
          ),
          MoSetRow(
            title: MoDownloaderText.keepRunning,
            description: MoDownloaderText.keepRunningDesc,
            trailing: MoSwitch(
              key: const ValueKey('mo-keep-running'),
              value: _keepRunning,
              semanticLabel: MoDownloaderText.keepRunning,
              onChanged: (v) async {
                await DesktopExitPreferences.setKeepRunningInBackground(v);
                setState(() => _keepRunning = v);
              },
            ),
          ),
          MoSetRow(
            title: MoDownloaderText.autostart,
            description: MoDownloaderText.autostartDesc,
            trailing: MoSwitch(
              key: const ValueKey('mo-dlset-autostart'),
              value: _autostart,
              semanticLabel: MoDownloaderText.autostart,
              onChanged: (v) async {
                await MoAutostart.instance.setEnabled(v);
                final now = await MoAutostart.instance.enabled();
                if (mounted) setState(() => _autostart = now);
              },
            ),
          ),
        ]),
        MoComponentVersionSection(
          updates: _qc,
          keyPrefix: 'mo-dlver',
          title: MoQbitUpdateText.versionTitle(_qc.activeVersion),
          currentVersion: _qc.activeVersion,
          note: MoQbitUpdateText.versionNote,
          now: (widget.now ?? DateTime.now)(),
          availableVersion: _qc.latest?.version,
          availableNotes: _qc.latest?.notes,
          releasePage: _qc.latest?.releasePage,
          updateEnabled: !managed.updating,
          onImport: () => unawaited(_import()),
          onCancel: _qc.cancelDownload,
          onUpdate: () => unawaited(() async {
                if (_qc.latest == null) await _qc.checkUpdate();
                await _qc.update();
              }()),
        ),
      ],
    );
  }

  Widget _mappingRow(BuildContext context, MoPathMapping m) {
    final c = context.mo;
    final covered = _covered(m.source, m.relPath);
    return MoSetRow(
      key: ValueKey('mo-qbit-mapping-${m.qbitPrefix}'),
      title: m.qbitPrefix,
      description: covered ? MoDownloaderText.mappingTo(_label(m.source), m.relPath) : null,
      below: covered
          ? null
          : Row(children: [
              Container(width: 6, height: 6, decoration: BoxDecoration(color: c.statusWarning, shape: BoxShape.circle)),
              const SizedBox(width: MoSpace.s3),
              Flexible(
                child: Text(
                  '${MoDownloaderText.mappingTo(_label(m.source), m.relPath)} · ${MoDownloaderText.notInScope}',
                  style: MoText.caption.copyWith(color: c.textTertiary),
                ),
              ),
            ]),
      trailing: MoSetControls(children: [
        if (!covered)
          MoButton(
            key: ValueKey('mo-qbit-mapping-pick-${m.qbitPrefix}'),
            label: MoDownloaderText.goPick,
            small: true,
            onTap: () => MoSettingsRouter.open(UnifiedSettingEntryIds.remoteMediaLibrary),
          ),
        MoButton(
          label: MoDownloaderText.change,
          kind: MoButtonKind.ghost,
          small: true,
          onTap: () => unawaited(_editMapping(m)),
        ),
        MoIconButton(
          key: ValueKey('mo-qbit-mapping-remove-${m.qbitPrefix}'),
          icon: Icons.close_rounded,
          tooltip: MoDownloaderText.remove,
          small: true,
          onTap: () => unawaited(_removeMapping(m)),
        ),
      ]),
    );
  }
}

class _Node {
  _Node(this.folder);
  final MoScopeFolder folder;
  List<_Node>? children;
  bool expanded = false;
  bool loading = false;
  String? error;
}

/// 「这个路径在摩多里是哪里？」（560 宽）：qBittorrent 的路径（可以从
/// 现有的保存路径里选）、来源下拉、单选的目录树。目录树只在用户点开某一层时读那一层
/// （和选扫描范围一样）。选的目录不在扫描范围里只提醒，不替用户改扫描范围。
class MoPathMappingDialog extends StatefulWidget {
  const MoPathMappingDialog({super.key, required this.scope, this.suggestions = const [], this.initial});

  final MoLibraryScope scope;
  final List<String> suggestions;
  final MoPathMapping? initial;

  @override
  State<MoPathMappingDialog> createState() => _MoPathMappingDialogState();
}

class _MoPathMappingDialogState extends State<MoPathMappingDialog> {
  late final _qbit = TextEditingController(
      text: widget.initial?.qbitPrefix ?? (widget.suggestions.isEmpty ? '' : widget.suggestions.first));
  MoSourceRef? _source;
  String _rel = '';
  String _relName = '';
  List<_Node>? _top;
  String? _topError;

  List<MoScopeSourceRow> get _rows => widget.scope.rows.where((r) => !r.missing).toList();

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial != null) {
      _source = initial.source;
      _rel = initial.relPath;
      _relName = initial.relPath.split('/').last;
    } else if (_rows.isNotEmpty) {
      _source = _rows.first.source;
    }
    unawaited(_loadTop());
  }

  @override
  void dispose() {
    _qbit.dispose();
    super.dispose();
  }

  Future<void> _loadTop() async {
    final s = _source;
    if (s == null) return;
    setState(() {
      _top = null;
      _topError = null;
    });
    try {
      final folders = await widget.scope.browse(s, null);
      if (mounted && _source == s) setState(() => _top = [for (final f in folders) _Node(f)]);
    } catch (e) {
      if (mounted && _source == s) setState(() => _topError = moScopeBrowseError(e));
    }
  }

  Future<void> _expand(_Node n) async {
    if (n.expanded) {
      setState(() => n.expanded = false);
      return;
    }
    setState(() {
      n.expanded = true;
      n.loading = n.children == null;
      n.error = null;
    });
    if (n.children != null) return;
    try {
      final folders = await widget.scope.browse(_source!, n.folder);
      if (mounted) {
        setState(() {
          n.children = [for (final f in folders) _Node(f)];
          n.loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          n.error = moScopeBrowseError(e);
          n.loading = false;
        });
      }
    }
  }

  bool _covered(String rel) =>
      _rows.any((r) => r.source == _source && r.roots.any((root) => root.covers(rel)));

  void _save() {
    final prefix = _qbit.text.trim();
    final s = _source;
    if (prefix.isEmpty || s == null) return;
    final row = _rows.firstWhere((r) => r.source == s);
    Navigator.of(context).pop(MoPathMapping(
      qbitPrefix: prefix,
      source: MoSourceRef(s.kind, s.id, label: row.source.label),
      relPath: _rel,
    ));
  }

  List<Widget> _rowsOf(BuildContext context, List<_Node> nodes, int level) => [
        for (final n in nodes) ...[
          _radioRow(context, n.folder.relPath, n.folder.name, level, expandable: true, expanded: n.expanded, onExpand: () => unawaited(_expand(n))),
          if (n.expanded && n.loading)
            Padding(
              padding: EdgeInsets.only(left: MoSpace.s4 + (level + 1) * 20.0 + 28, top: MoSpace.s2, bottom: MoSpace.s2),
              child: Text(MoDownloaderText.loading, style: MoText.caption.copyWith(color: context.mo.textTertiary)),
            ),
          if (n.expanded && n.error != null)
            _message(context, n.error!, level + 1, error: true, onRetry: () {
              setState(() => n.expanded = false);
              unawaited(_expand(n));
            }),
          if (n.expanded && n.children != null && n.children!.isEmpty) _message(context, MoDownloaderText.empty, level + 1),
          if (n.expanded && n.children != null) ..._rowsOf(context, n.children!, level + 1),
        ],
      ];

  /// 树里的一行提示：读不出来时写原因加「重试」，没有子文件夹时说一声。
  Widget _message(BuildContext context, String text, int level, {bool error = false, VoidCallback? onRetry}) {
    final c = context.mo;
    return SizedBox(
      height: 32,
      child: Padding(
        padding: EdgeInsets.only(left: MoSpace.s4 + level * 20.0 + 28, right: MoSpace.s5),
        child: Row(children: [
          Expanded(
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MoText.caption.copyWith(color: error ? c.statusDanger : c.textTertiary)),
          ),
          if (onRetry != null)
            MoButton(
              key: const ValueKey('mo-qbit-mapping-retry'),
              label: MoDownloaderText.retry,
              kind: MoButtonKind.ghost,
              small: true,
              onTap: onRetry,
            ),
        ]),
      ),
    );
  }

  Widget _radioRow(BuildContext context, String rel, String name, int level,
      {bool expandable = false, bool expanded = false, VoidCallback? onExpand}) {
    final c = context.mo;
    final selected = _rel == rel;
    return SizedBox(
      key: ValueKey('mo-map-dir-$rel'),
      height: 32,
      child: Padding(
        padding: EdgeInsets.only(left: MoSpace.s4 + level * 20.0, right: MoSpace.s5),
        child: Row(children: [
          SizedBox(
            width: 20,
            child: expandable
                ? MoPressable(
                    onTap: onExpand,
                    semanticLabel: expanded ? '收起' : '展开',
                    builder: (context, state) => Icon(
                      expanded ? Icons.expand_more_rounded : Icons.chevron_right_rounded,
                      size: 16,
                      color: state.hovered ? c.textPrimary : c.textTertiary,
                    ),
                  )
                : null,
          ),
          const SizedBox(width: MoSpace.s2),
          Expanded(
            child: MoPressable(
              onTap: () => setState(() {
                _rel = rel;
                _relName = name;
              }),
              semanticLabel: name,
              builder: (context, state) => Row(children: [
                Icon(
                  selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                  size: 16,
                  color: selected ? c.accentDefault : c.textTertiary,
                ),
                const SizedBox(width: MoSpace.s4),
                Icon(Icons.folder_outlined, size: 16, color: c.textSecondary),
                const SizedBox(width: MoSpace.s4),
                Expanded(
                  child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: MoText.bodySm.copyWith(color: c.textPrimary)),
                ),
                if (_covered(rel))
                  Text(MoDownloaderText.inScope, style: MoText.caption.copyWith(color: c.textTertiary)),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final heading = MoText.bodySm.copyWith(color: c.textSecondary);
    final rows = _rows;
    final source = _source;
    return MoDialogFrame(
      width: MoSize.layout.dialogWidthMd,
      title: MoDownloaderText.mappingTitle,
      showClose: true,
      autofocus: false,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(MoDownloaderText.mappingQbit, style: heading),
          const SizedBox(height: MoSpace.s3),
          MoTextInput(
            key: const ValueKey('mo-qbit-mapping-prefix'),
            controller: _qbit,
            hint: MoDownloaderText.mappingQbitHint,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            trailing: widget.suggestions.isEmpty
                ? null
                : MenuAnchor(
                    menuChildren: [
                      for (final s in widget.suggestions)
                        moMenuItemTheme(context, MenuItemButton(
                          onPressed: () => setState(() => _qbit.text = s),
                          style: moMenuItemStyle(context),
                          child: Text(s, style: MoText.bodySm.copyWith(color: c.textPrimary)),
                        )),
                    ],
                    builder: (context, controller, _) => MoIconButton(
                      key: const ValueKey('mo-qbit-mapping-suggest'),
                      icon: Icons.expand_more_rounded,
                      tooltip: MoDownloaderText.mappingPick,
                      small: true,
                      onTap: () => controller.isOpen ? controller.close() : controller.open(),
                    ),
                  ),
          ),
          const SizedBox(height: MoSpace.s3),
          Text(MoDownloaderText.mappingQbitDesc, style: MoText.caption.copyWith(color: c.textTertiary)),
          const SizedBox(height: MoSpace.s6),
          Text(MoDownloaderText.mappingSource, style: heading),
          const SizedBox(height: MoSpace.s3),
          if (rows.isEmpty)
            Text(MoDownloaderText.noSources, style: MoText.caption.copyWith(color: c.textTertiary))
          else ...[
            Align(
              alignment: Alignment.centerLeft,
              child: MoSelect<String>(
                key: const ValueKey('mo-qbit-mapping-source'),
                value: source?.key ?? rows.first.source.key,
                semanticLabel: MoDownloaderText.mappingSource,
                options: [
                  for (final r in rows)
                    MoSelectOption(r.source.key, r.source.label.isNotEmpty ? r.source.label : r.source.id),
                ],
                onChanged: (k) {
                  setState(() {
                    _source = rows.firstWhere((r) => r.source.key == k).source;
                    _rel = '';
                    _relName = '';
                  });
                  unawaited(_loadTop());
                },
              ),
            ),
            const SizedBox(height: MoSpace.s4),
            Container(
              height: 168,
              decoration: BoxDecoration(
                color: c.surfaceSunken,
                border: Border.all(color: c.borderDefault),
                borderRadius: BorderRadius.circular(MoRadius.md),
              ),
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: MoSpace.s2),
                children: [
                  _radioRow(context, '', MoDownloaderText.wholeSource, 0),
                  if (_top == null && _topError == null) _message(context, MoDownloaderText.loading, 0),
                  if (_topError != null)
                    _message(context, _topError!, 0, error: true, onRetry: () => unawaited(_loadTop())),
                  if (_top != null && _top!.isEmpty) _message(context, MoDownloaderText.empty, 0),
                  if (_top != null) ..._rowsOf(context, _top!, 0),
                ],
              ),
            ),
            if (source != null && !_covered(_rel)) ...[
              const SizedBox(height: MoSpace.s3),
              Text(
                MoDownloaderText.mappingOutOfScope(_rel.isEmpty ? MoDownloaderText.wholeSource : _relName),
                key: const ValueKey('mo-qbit-mapping-out-of-scope'),
                style: MoText.caption.copyWith(color: c.statusWarning),
              ),
            ],
          ],
        ],
      ),
      actions: [
        MoButton(label: MoDownloaderText.cancel, kind: MoButtonKind.ghost, onTap: () => Navigator.of(context).pop()),
        MoButton(
          key: const ValueKey('mo-qbit-mapping-save'),
          label: MoDownloaderText.save,
          kind: MoButtonKind.primary,
          onTap: rows.isEmpty || _qbit.text.trim().isEmpty ? null : _save,
        ),
      ],
    );
  }
}
