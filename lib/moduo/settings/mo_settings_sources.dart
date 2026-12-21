import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:nipaplay/app/app_page_ids.dart';
import 'package:nipaplay/models/shared_remote_library.dart';
import 'package:nipaplay/moduo/settings/mo_settings_forms.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/library/mo_library_scope.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_remote_checks.dart';
import 'package:nipaplay/moduo/settings/mo_settings_scan_scope.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/providers/dandanplay_remote_provider.dart';
import 'package:nipaplay/providers/emby_provider.dart';
import 'package:nipaplay/providers/jellyfin_provider.dart';
import 'package:nipaplay/providers/shared_remote_library_provider.dart';
import 'package:nipaplay/services/media_server_device_id_service.dart';
import 'package:nipaplay/services/media_server_service_base.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_login_dialog.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/themes/nipaplay/widgets/network_media_server_dialog.dart'
    show MediaServerType, NetworkMediaServerDialog;
import 'package:nipaplay/utils/tab_change_notifier.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:nipaplay/moduo/remote/mo_peer_sync.dart';
import 'package:nipaplay/moduo/library/mo_library_folder_pages.dart' show MoFolderText;

/// 文案。
abstract final class MoSourcesText {
  static const lead = MoScanScopeText.lead;
  static const otherModuo = '另一台摩多';
  static const addOther = '添加另一台摩多';
  static const editOther = '编辑另一台摩多';
  static const name = '名称';
  static const namePlaceholder = '比如：客厅电脑';
  static const address = '地址';
  static const addressPlaceholder = 'http://192.168.1.20:1280';
  static const addressHint = '例如 http://192.168.1.10:1280';
  static const token = '访问令牌';
  static const tokenHint = '见那台电脑的「设置 → 远程访问」';
  static const tokenWrong = '访问令牌不对';
  static const tokenLocked = '令牌错误次数过多，已被暂时拒绝';
  static const connecting = '正在连接…';
  static const unreachable = '连不上';
  static const retry = '重试';
  static const rescan = '重新扫描';
  static const add = '添加';
  static const addDesc = '那台电脑要先打开「设置 → 远程访问」';

  /// 加的地址就是这台电脑自己的。
  static const selfHost = '就是这台电脑，不用添加';
  static const oldVersion = MoFolderText.peerOld;
  static String online(int folders, int videos, {bool scanning = false}) =>
      '${scanning ? '正在扫描' : '已连接'} · ${MoFolderText.sourceCounts(folders: folders, videos: videos, unrecognized: 0)}';
  static const removeTitle = '删除这台摩多？';
  static const removeBody = '只删除连接，那台电脑上的文件保留';
}

/// 「设置 → 媒体库 → 媒体来源」：Jellyfin、Emby、弹弹play 远程访问、另一台摩多，
/// 以及连媒体服务器用的设备标识和 User-Agent（底座「远程媒体库」的全部项）。
class MoSourcesPage extends StatefulWidget {
  const MoSourcesPage({super.key, this.scope, this.checkStatusOf, this.suspectOf});

  /// 测试用（截图集）：换掉扫描范围，传给 [MoScanScopeSection]。正式运行时不传。
  final MoLibraryScope? scope;

  /// 测试用（截图集）：换掉网络来源「定时检查」那一行的状态，传给 [MoScanScopeSection]。正式运行时不传。
  final MoRemoteCheckStatus? Function(MoSourceRef source)? checkStatusOf;

  /// 测试用（截图集）：换掉来源行的「待复查」，传给 [MoScanScopeSection]。正式运行时不传。
  final bool Function(MoSourceRef source)? suspectOf;

  @override
  State<MoSourcesPage> createState() => _MoSourcesPageState();
}

class _MoSourcesPageState extends State<MoSourcesPage> {
  String? _customDeviceId;
  String _effectiveDeviceId = '';
  String _userAgent = '';

  @override
  void initState() {
    super.initState();
    unawaited(_loadDeviceInfo());
  }

  static String _platformLabel() {
    if (kIsWeb || kDebugMode) return 'Flutter';
    switch (defaultTargetPlatform) {
      case TargetPlatform.windows:
        return 'Windows';
      case TargetPlatform.macOS:
        return 'Macos';
      case TargetPlatform.linux:
        return 'Linux';
      case TargetPlatform.android:
        return 'Android';
      case TargetPlatform.iOS:
        return 'Ios';
      default:
        return 'Flutter';
    }
  }

  Future<void> _loadDeviceInfo() async {
    var appName = 'Moduo';
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.appName.isNotEmpty) appName = info.appName;
    } catch (_) {}
    final service = MediaServerDeviceIdService.instance;
    final custom = await service.getCustomDeviceId();
    final effective = await service.getEffectiveDeviceId(
        appName: appName, platform: _platformLabel());
    final ua = await MediaServerServiceBase.getStoredConnectionUserAgent();
    if (!mounted) return;
    setState(() {
      _customDeviceId = custom;
      _effectiveDeviceId = effective;
      _userAgent = ua;
    });
  }

  void _toast(String message) {
    if (mounted) BlurSnackBar.show(context, message);
  }

  void _goLibrary(String sectionId) {
    MoSettingsRouter.leaveTo(AppPageIds.mediaLibrary);
    context.read<TabChangeNotifier>().changeToMediaLibrarySection(sectionId);
  }

  Future<void> _connectServer(MediaServerType type) async {
    final ok = await NetworkMediaServerDialog.show(context, type);
    if (ok == true) _toast('已保存');
  }

  Future<void> _disconnectServer(MediaServerType type, String label) async {
    final ok = await moConfirm(
      context,
      title: '断开 $label？',
      body: '断开后媒体库里不再显示这台服务器的内容，随时可以重新连接。',
      confirmLabel: '断开',
    );
    if (!ok || !mounted) return;
    try {
      if (type == MediaServerType.jellyfin) {
        await context.read<JellyfinProvider>().disconnectFromServer();
      } else {
        await context.read<EmbyProvider>().disconnectFromServer();
      }
    } catch (e) {
      _toast('没能断开：$e');
    }
  }

  Future<void> _refreshServer(MediaServerType type) async {
    try {
      if (type == MediaServerType.jellyfin) {
        final p = context.read<JellyfinProvider>();
        await p.loadMediaItems();
        await p.loadMovieItems();
      } else {
        final p = context.read<EmbyProvider>();
        await p.loadMediaItems();
        await p.loadMovieItems();
      }
      _toast('已刷新');
    } catch (e) {
      _toast('刷新失败：$e');
    }
  }

  Future<void> _connectDandan(DandanplayRemoteProvider provider) async {
    final existing = provider.serverUrl?.isNotEmpty == true;
    await BlurLoginDialog.show(
      context,
      title: existing ? '管理弹弹play 远程访问' : '连接弹弹play 远程访问',
      loginButtonText: existing ? '保存' : '连接',
      fields: [
        LoginField(
          key: 'baseUrl',
          label: '服务器地址',
          hint: 'http://192.168.1.20:80',
          initialValue: provider.serverUrl ?? '',
        ),
        const LoginField(
          key: 'token',
          label: 'API Token（可选）',
          hint: '弹弹play 桌面端开了 API 验证时才要填',
          isPassword: true,
          required: false,
        ),
      ],
      onLogin: (values) async {
        final baseUrl = values['baseUrl'] ?? '';
        if (baseUrl.isEmpty) {
          return const LoginResult(success: false, message: '请填服务器地址');
        }
        try {
          await provider.connect(baseUrl, token: values['token']);
          return const LoginResult(success: true, message: '已连接');
        } catch (e) {
          return LoginResult(success: false, message: e.toString());
        }
      },
    );
  }

  Future<void> _disconnectDandan(DandanplayRemoteProvider provider) async {
    final ok = await moConfirm(
      context,
      title: '断开弹弹play 远程访问？',
      body: '断开后媒体库里不再显示它的番剧，随时可以重新连接。',
      confirmLabel: '断开',
    );
    if (!ok) return;
    try {
      await provider.disconnect();
    } catch (e) {
      _toast('没能断开：$e');
    }
  }

  /// 另一台摩多：一台一行（名称、地址、状态），最后一行是添加。
  Widget _peerRow(BuildContext context, SharedRemoteLibraryProvider shared, SharedRemoteHost host, MoPeer? peer) {
    final state = peer?.state ?? MoPeerState.connecting;
    final id = host.id;
    final scanning = peer?.scanning ?? false;
    final retrying = _retrying.contains(id);
    return MoPeerRow(
      key: ValueKey('mo-host-$id'),
      name: peer?.host.name ?? host.displayName,
      address: MoPeerSync.addressOf(host.baseUrl),
      peer: peer,
      trailing: MoSetControls(children: [
        if (state == MoPeerState.online && !peer!.legacy)
          MoButton(
            key: ValueKey('mo-host-rescan-$id'),
            label: MoSourcesText.rescan,
            kind: MoButtonKind.ghost,
            small: true,
            onTap: scanning ? null : () => unawaited(moRescanPeer(context, peer)),
          )
        else if (state == MoPeerState.offline || state == MoPeerState.badToken)
          MoButton(
            key: ValueKey('mo-host-retry-$id'),
            label: MoSourcesText.retry,
            kind: MoButtonKind.ghost,
            small: true,
            onTap: retrying ? null : () => unawaited(_retryPeer(id)),
          ),
        MoButton(
          label: '删除',
          kind: MoButtonKind.ghost,
          small: true,
          onTap: () => unawaited(_removeHost(shared, host)),
        ),
        MoButton(
          label: '编辑',
          small: true,
          onTap: () => unawaited(moShowRemoteHostDialog(context, host: host)),
        ),
      ]),
    );
  }

  final Set<String> _retrying = {};
  Future<void> _retryPeer(String hostId) async {
    setState(() => _retrying.add(hostId));
    await MoPeerSync.instance.sync(hostId, fresh: true);
    if (mounted) setState(() => _retrying.remove(hostId));
  }

  Future<void> _removeHost(SharedRemoteLibraryProvider p, SharedRemoteHost host) async {
    final ok = await moConfirm(
      context,
      title: MoSourcesText.removeTitle,
      body: MoSourcesText.removeBody,
      confirmLabel: '删除',
    );
    if (ok) await p.removeHost(host.id);
  }

  Future<void> _editDeviceId() async {
    final input = await moPromptText(
      context,
      title: '设备标识',
      label: 'DeviceId',
      initialValue: _customDeviceId ?? '',
      hint: 'Jellyfin / Emby 用它区分设备；留空用自动生成的',
    );
    if (input == null) return;
    await MediaServerDeviceIdService.instance
        .setCustomDeviceId(input.isEmpty ? null : input);
    await _loadDeviceInfo();
  }

  Future<void> _editUserAgent() async {
    final input = await moPromptText(
      context,
      title: '连接 User-Agent',
      label: 'User-Agent',
      initialValue: _userAgent,
      placeholder: MediaServerServiceBase.defaultConnectionUserAgent,
      hint: '连 Jellyfin / Emby 时发送；留空用默认值',
    );
    if (input == null) return;
    final saved = await MediaServerServiceBase.saveConnectionUserAgent(input);
    if (mounted) setState(() => _userAgent = saved);
  }

  @override
  Widget build(BuildContext context) {
    final jellyfin = context.watch<JellyfinProvider>();
    final emby = context.watch<EmbyProvider>();
    final dandan = context.watch<DandanplayRemoteProvider>();
    final shared = context.watch<SharedRemoteLibraryProvider>();
    return MoSetBody(
      title: '媒体来源',
      lead: MoSourcesText.lead,
      children: [
        // 扫描范围：摩多的媒体库只读这里选的目录。
        MoScanScopeSection(
          scope: widget.scope,
          checkStatusOf: widget.checkStatusOf,
          suspectOf: widget.suspectOf,
        ),
        const MoSetGroup('媒体服务器'),
        MoSetCard(children: [
          _serverRow(
            label: 'Jellyfin',
            type: MediaServerType.jellyfin,
            connected: jellyfin.isConnected,
            detail: [jellyfin.serverUrl, jellyfin.username],
            section: MediaLibrarySectionIds.jellyfin,
          ),
          _serverRow(
            label: 'Emby',
            type: MediaServerType.emby,
            connected: emby.isConnected,
            detail: [emby.serverUrl, emby.username],
            section: MediaLibrarySectionIds.emby,
          ),
          MoSetRow(
            title: '弹弹play 远程访问',
            description: dandan.isConnected
                ? null
                : '需先在弹弹play 桌面端开启远程访问',
            below: dandan.isConnected
                ? MoConnState(ok: true, label: '已连接 · ${dandan.serverUrl ?? ''}')
                : null,
            trailing: MoSetControls(children: [
              if (dandan.isConnected) ...[
                MoButton(
                  label: '断开',
                  kind: MoButtonKind.ghost,
                  small: true,
                  onTap: () => unawaited(_disconnectDandan(dandan)),
                ),
                MoButton(
                  label: '刷新',
                  kind: MoButtonKind.ghost,
                  small: true,
                  onTap: () => unawaited(dandan.refresh()),
                ),
              ],
              MoButton(
                label: dandan.isConnected ? '管理' : '连接',
                small: true,
                onTap: () => unawaited(_connectDandan(dandan)),
              ),
            ]),
          ),
        ]),
        const MoSetGroup(MoSourcesText.otherModuo),
        ListenableBuilder(
          listenable: MoPeerSync.instance,
          builder: (context, _) => MoSetCard(key: const ValueKey('mo-sources-hosts'), children: [
            for (final host in shared.hosts) _peerRow(context, shared, host, MoPeerSync.instance.peerOfHost(host.id)),
            MoSetRow(
              title: MoSourcesText.addOther,
              description: MoSourcesText.addDesc,
              trailing: MoButton(
                key: const ValueKey('mo-sources-add-host'),
                label: MoSourcesText.add,
                kind: MoButtonKind.ghost,
                small: true,
                onTap: () => unawaited(moShowRemoteHostDialog(context)),
              ),
            ),
          ]),
        ),
        const MoSetGroup('连接媒体服务器时'),
        MoSetCard(children: [
          MoSetRow(
            title: '设备标识',
            description: _customDeviceId != null
                ? '自己设的：$_customDeviceId'
                : '自动生成：$_effectiveDeviceId',
            trailing: MoSetControls(children: [
              if (_customDeviceId != null)
                MoButton(
                  label: '恢复自动生成',
                  kind: MoButtonKind.ghost,
                  small: true,
                  onTap: () async {
                    await MediaServerDeviceIdService.instance.setCustomDeviceId(null);
                    await _loadDeviceInfo();
                  },
                ),
              MoButton(
                label: '修改',
                small: true,
                onTap: () => unawaited(_editDeviceId()),
              ),
            ]),
          ),
          MoSetRow(
            title: 'User-Agent',
            description: _userAgent.isEmpty
                ? '默认：${MediaServerServiceBase.defaultConnectionUserAgent}'
                : _userAgent,
            trailing: MoButton(
              label: '修改',
              small: true,
              onTap: () => unawaited(_editUserAgent()),
            ),
          ),
        ]),
      ],
    );
  }

  Widget _serverRow({
    required String label,
    required MediaServerType type,
    required bool connected,
    required List<String?> detail,
    required String section,
  }) {
    final info = detail.whereType<String>().where((s) => s.isNotEmpty).join(' · ');
    return MoSetRow(
      title: label,
      description: connected ? null : '连接后在媒体库里浏览和播放',
      below: connected ? MoConnState(ok: true, label: '已连接 · $info') : null,
      trailing: MoSetControls(children: [
        if (connected) ...[
          MoButton(
            label: '断开',
            kind: MoButtonKind.ghost,
            small: true,
            onTap: () => unawaited(_disconnectServer(type, label)),
          ),
          MoButton(
            label: '刷新',
            kind: MoButtonKind.ghost,
            small: true,
            onTap: () => unawaited(_refreshServer(type)),
          ),
          MoButton(
            label: '去媒体库',
            kind: MoButtonKind.ghost,
            small: true,
            onTap: () => _goLibrary(section),
          ),
        ],
        MoButton(
          label: connected ? '管理' : '连接',
          small: true,
          onTap: () => unawaited(_connectServer(type)),
        ),
      ]),
    );
  }
}

/// 设置里另一台摩多的一行：名称、地址、状态三行字，高 78，右边的键在整行的中间。
class MoPeerRow extends StatelessWidget {
  const MoPeerRow({super.key, required this.name, required this.address, required this.peer, required this.trailing});
  final String name;
  final String address;
  final MoPeer? peer;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final p = peer;
    final state = p?.state ?? MoPeerState.connecting;
    final (text, color) = switch (state) {
      MoPeerState.connecting => (MoSourcesText.connecting, c.textSecondary),
      MoPeerState.offline => (MoSourcesText.unreachable, c.statusWarning),
      MoPeerState.badToken => (MoSourcesText.tokenWrong, c.statusWarning),
      MoPeerState.self => (MoSourcesText.selfHost, c.statusWarning),
      MoPeerState.online when p!.legacy => ('已连接 · ${MoSourcesText.oldVersion}', c.textSecondary),
      MoPeerState.online => (MoSourcesText.online(p!.folders, p.videos, scanning: p.scanning), c.textSecondary),
    };
    final busy = state == MoPeerState.connecting || (state == MoPeerState.online && p!.scanning);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 78),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
        child: Row(children: [
          Expanded(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.body.copyWith(color: c.textPrimary)),
              Text(address, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
              const SizedBox(height: MoSpace.s2),
              Row(children: [
                if (busy)
                  const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.5))
                else
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(color: state == MoPeerState.online ? c.statusSuccess : c.statusWarning, shape: BoxShape.circle),
                  ),
                const SizedBox(width: MoSpace.s3),
                Flexible(
                  child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.num(MoText.caption).copyWith(color: color)),
                ),
              ]),
            ]),
          ),
          const SizedBox(width: MoSpace.s6),
          moFlushEnd(trailing),
        ]),
      ),
    );
  }
}

/// 让那台重新扫描，出一条提示。
Future<void> moRescanPeer(BuildContext context, MoPeer peer) async {
  final ok = await MoPeerSync.instance.rescan(peer.host.id);
  if (!context.mounted) return;
  BlurSnackBar.show(context, ok ? MoFolderText.rescanStarted(peer.host.name) : MoFolderText.peerDown(peer.host.name));
}

/// 打开「编辑另一台摩多」。
Future<void> moEditPeer(BuildContext context, String hostId) async {
  final host = context.read<SharedRemoteLibraryProvider>().hosts.where((h) => h.id == hostId).firstOrNull;
  if (host != null) await moShowRemoteHostDialog(context, host: host);
}

/// 「添加另一台摩多」/「编辑」对话框（560 宽）：名称、地址、访问
/// 令牌。令牌框和 Bangumi 令牌一样遮住、右边「粘贴」和显示 / 隐藏；对方回 401
/// 时令牌框变红并提示重新复制，对话框不关。
Future<void> moShowRemoteHostDialog(BuildContext context, {SharedRemoteHost? host}) {
  return showInViewDialog<void>(
    context: context,
    barrierColor: context.mo.scrimModal,
    builder: (dialogContext) => ChangeNotifierProvider<SharedRemoteLibraryProvider>.value(
      value: context.read<SharedRemoteLibraryProvider>(),
      child: _MoRemoteHostDialog(host: host),
    ),
  );
}

class _MoRemoteHostDialog extends StatefulWidget {
  const _MoRemoteHostDialog({this.host});

  final SharedRemoteHost? host;

  @override
  State<_MoRemoteHostDialog> createState() => _MoRemoteHostDialogState();
}

class _MoRemoteHostDialogState extends State<_MoRemoteHostDialog> {
  late final TextEditingController _name =
      TextEditingController(text: widget.host?.displayName ?? '');
  late final TextEditingController _url =
      TextEditingController(text: widget.host?.baseUrl ?? '');
  final TextEditingController _token = TextEditingController();
  String? _urlError;
  String? _tokenError;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final host = widget.host;
    if (host != null) {
      unawaited(context
          .read<SharedRemoteLibraryProvider>()
          .loadHostAccessToken(host.id)
          .then((t) {
        if (mounted && t != null && _token.text.isEmpty) _token.text = t;
      }));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  static String? _validateUrl(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return '请填地址';
    final withScheme = value.contains('://') ? value : 'http://$value';
    final uri = Uri.tryParse(withScheme);
    if (uri == null || uri.host.isEmpty) return '地址看起来不对，应该像 ${MoSourcesText.addressPlaceholder}';
    return null;
  }

  Future<void> _submit() async {
    if (_busy) return;
    final urlError = _validateUrl(_url.text);
    if (urlError != null) {
      setState(() => _urlError = urlError);
      return;
    }
    final provider = context.read<SharedRemoteLibraryProvider>();
    final url = _url.text.trim().contains('://') ? _url.text.trim() : 'http://${_url.text.trim()}';
    final name = _name.text.trim().isEmpty ? MoPeerSync.addressOf(url) : _name.text.trim();
    final token = _token.text.trim();
    setState(() {
      _busy = true;
      _urlError = null;
      _tokenError = null;
    });
    try {
      String hostId;
      final existing = widget.host;
      if (existing == null) {
        final added = await provider.addHost(
          displayName: name,
          baseUrl: url,
          accessToken: token.isEmpty ? null : token,
        );
        hostId = added.id;
      } else {
        hostId = existing.id;
        if (name != existing.displayName) await provider.renameHost(hostId, name);
        if (url != existing.baseUrl) await provider.updateHostUrl(hostId, url);
        await provider.updateHostAccessToken(hostId, token);
      }
      await MoPeerSync.instance.sync(hostId, fresh: true);
      final peer = MoPeerSync.instance.peerOfHost(hostId);
      final self = peer?.state == MoPeerState.self;
      if (self || peer?.state == MoPeerState.badToken) {
        // 令牌不对、填的是自己的地址：新加的这条先删掉，免得留下一条没用的；对话框不关，改了再试。
        if (existing == null) await provider.removeHost(hostId);
        if (!mounted) return;
        setState(() {
          if (self) {
            _urlError = MoSourcesText.selfHost;
          } else {
            _tokenError = peer!.locked ? MoSourcesText.tokenLocked : MoSourcesText.tokenWrong;
          }
        });
        return;
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _urlError = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MoDialogFrame(
      width: MoSize.layout.dialogWidthMd,
      title: widget.host == null ? MoSourcesText.addOther : MoSourcesText.editOther,
      onSubmit: () => unawaited(_submit()),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MoField(
            label: MoSourcesText.name,
            child: MoTextInput(
              key: const ValueKey('mo-host-name'),
              controller: _name,
              hint: MoSourcesText.namePlaceholder,
              autofocus: widget.host == null,
            ),
          ),
          const SizedBox(height: MoSpace.s6),
          MoField(
            label: MoSourcesText.address,
            hint: MoSourcesText.addressHint,
            error: _urlError,
            child: MoTextInput(
              key: const ValueKey('mo-host-url'),
              controller: _url,
              hint: MoSourcesText.addressPlaceholder,
              icon: Icons.dns_outlined,
              error: _urlError != null,
              onChanged: (_) {
                if (_urlError != null) setState(() => _urlError = null);
              },
            ),
          ),
          const SizedBox(height: MoSpace.s6),
          MoField(
            label: MoSourcesText.token,
            hint: MoSourcesText.tokenHint,
            error: _tokenError,
            child: MoSecretInput(
              inputKey: const ValueKey('mo-host-token'),
              controller: _token,
              error: _tokenError != null,
              onChanged: (_) {
                if (_tokenError != null) setState(() => _tokenError = null);
              },
              onSubmitted: (_) => unawaited(_submit()),
            ),
          ),
        ],
      ),
      actions: [
        MoButton(
          label: '取消',
          kind: MoButtonKind.ghost,
          onTap: _busy ? null : () => Navigator.of(context).pop(),
        ),
        MoButton(
          key: const ValueKey('mo-host-submit'),
          label: _busy
              ? '正在连接…'
              : widget.host == null
                  ? '添加'
                  : '保存',
          kind: MoButtonKind.primary,
          onTap: _busy ? null : () => unawaited(_submit()),
        ),
      ],
    );
  }
}
