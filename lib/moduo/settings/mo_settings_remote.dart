import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/settings/mo_settings_forms.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/providers/remote_access_settings_provider.dart';
import 'package:nipaplay/providers/service_provider.dart';
import 'package:nipaplay/providers/shared_remote_library_provider.dart';
import 'package:nipaplay/services/remote_access_qr_service.dart';
import 'package:nipaplay/services/remote_control_access_guard_service.dart';
import 'package:nipaplay/services/remote_control_client_service.dart';
import 'package:nipaplay/services/remote_control_settings.dart';
import 'package:nipaplay/settings/adaptive_settings_navigation.dart';
import 'package:nipaplay/themes/cupertino/pages/settings/pages/cupertino_remote_controller_settings_page.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/utils/remote_access_address_utils.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// 文案。
abstract final class MoRemoteText {
  static const lead = '让同一网络的其他设备访问这台电脑的媒体库，或遥控它的播放';
  static const service = '远程访问';
  static const serviceDesc = '其他摩多可以浏览和播放这台电脑的媒体库';
  static const receiver = '被遥控端';
  static const receiverDesc = '允许其他设备遥控这台电脑的播放，需先开启「远程访问」';
  static const autoStart = '打开摩多时自动开启';
  static const connInfo = '连接信息';
  static const port = '端口';
  static const portDesc = '改了以后服务会重新启动';
  static const token = '访问令牌';
  static const tokenDesc = '其他设备连接这台电脑时填写';
  static const regenTitle = '重新生成访问令牌？';
  static const regenBody = '旧令牌立即失效，已连接的设备需重新填写';
  static const regen = '重新生成';
  static const tokenCopied = '访问令牌已复制';
  static const publicAddr = '公网地址';
  static const publicAddrDesc = '查询时访问 api.ipify.org；外网使用需在路由器上转发端口';
  static const qr = '显示二维码';
  static const qrDesc = '另一台设备扫码就能连上';
  static const ipv6 = '包含 IPv6 地址';
  static const ipv6Desc = '地址列表和二维码加入 IPv6 地址，服务将重启';
  static const lanWarn = '局域网自动发现没有启动';
  static const lanAddress = '局域网地址';
  static const noLanAddress = '未找到局域网地址，请检查网络连接';
  static const trusted = '受信任的设备';
  static const trustedEmpty = '没有设备遥控过这台电脑';
  static const removeTitle = '移除这台设备？';
  static const removeBody = '移除后，它再次遥控时需重新确认';
  static const controlOthers = '遥控其他设备';
  static const matched = '当前设备';
  static const unmatched = '未匹配设备';
  static const scan = '扫描局域网';
  static const openRemote = '打开遥控器';
  static const clearMatched = '清除';
}

/// 「连接信息」里列的地址：只列别的设备真能用来连的局域网地址——
/// 10.x、172.16–172.31、192.168.x，打开 IPv6 时再加不是链路本地的 IPv6；不列
/// 169.254（链路本地）和 127.0.0.1 / localhost（只有本机能用）。
List<String> moLanAccessUrls(Iterable<String> urls, {required bool ipv6}) {
  final out = <String>[];
  for (final url in urls) {
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    if (host.isEmpty) continue;
    if (host.contains(':')) {
      if (!ipv6) continue;
      if (host == '::1' || host.startsWith('fe8') || host.startsWith('fe9') ||
          host.startsWith('fea') || host.startsWith('feb')) {
        continue;
      }
      out.add(url);
      continue;
    }
    final parts = host.split('.').map(int.tryParse).toList();
    if (parts.length != 4 || parts.any((p) => p == null)) continue;
    final a = parts[0]!;
    final b = parts[1]!;
    final private = a == 10 || (a == 172 && b >= 16 && b <= 31) || (a == 192 && b == 168);
    if (private) out.add(url);
  }
  return out;
}

/// 「设置 → 网络 → 远程访问」。第一张卡片是服务开关；服务开着
/// 时第二张「连接信息」卡片放端口、访问令牌、地址和二维码；再往下是受信任的
/// 设备和「遥控其他设备」。进页面不扫局域网、不查公网地址（都要点按钮）。
class MoRemoteAccessPage extends StatefulWidget {
  const MoRemoteAccessPage({super.key});

  @override
  State<MoRemoteAccessPage> createState() => _MoRemoteAccessPageState();
}

class _MoRemoteAccessPageState extends State<MoRemoteAccessPage> {
  bool _loaded = false;
  bool _running = false;
  bool _busy = false;
  bool _receiver = false;
  bool _autoStart = false;
  bool _ipv6 = false;
  int _port = 1180;
  String? _token;
  bool _tokenVisible = false;
  List<String> _urls = const <String>[];
  String? _publicUrl;
  bool _loadingPublic = false;
  bool _lanRunning = true;
  String? _lanError;
  List<Map<String, dynamic>> _trusted = const <Map<String, dynamic>>[];

  String? _matchedBaseUrl;
  String? _matchedHostname;
  Map<String, dynamic>? _remoteState;
  bool _scanning = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final server = ServiceProvider.webServer;
    await server.loadSettings();
    final receiver = await RemoteControlSettings.isReceiverEnabled();
    final baseUrl = await RemoteControlSettings.getMatchedBaseUrl();
    final hostname = await RemoteControlSettings.getMatchedHostname();
    await _loadTrusted();
    if (!mounted) return;
    setState(() {
      _loaded = true;
      _running = server.isRunning;
      _receiver = receiver;
      _autoStart = server.autoStart;
      _ipv6 = server.ipv6Enabled;
      _port = server.port;
      _matchedBaseUrl = baseUrl;
      _matchedHostname = hostname;
    });
    if (server.isRunning) await _refreshConnInfo();
  }

  Future<void> _loadTrusted() async {
    try {
      final guard = RemoteControlAccessGuardService.instance;
      await guard.loadTrustedDevices();
      final devices = await guard.getTrustedDevices();
      if (mounted) setState(() => _trusted = devices);
    } catch (e) {
      debugPrint('[MoRemoteAccess] 读取受信任设备失败: $e');
    }
  }

  Future<void> _refreshConnInfo() async {
    final server = ServiceProvider.webServer;
    final urls = await server.getAccessUrls();
    String? token;
    try {
      token = await server.accessToken();
    } catch (e) {
      debugPrint('[MoRemoteAccess] 读取访问令牌失败（${e.runtimeType}）');
    }
    if (!mounted) return;
    setState(() {
      _urls = urls;
      _token = token;
      _lanRunning = server.lanDiscoveryRunning;
      _lanError = server.lanDiscoveryError;
    });
  }

  void _toast(String message) {
    if (mounted) BlurSnackBar.show(context, message);
  }

  Future<void> _showStartError() async {
    final message = ServiceProvider.webServer.lastStartErrorMessage ?? '原因不明';
    await moConfirm(
      context,
      title: '远程访问无法启动',
      body: message,
      confirmLabel: '知道了',
    );
  }

  Future<void> _setRunning(bool on) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _running = on;
    });
    final server = ServiceProvider.webServer;
    try {
      if (on) {
        final ok = await server.startServer(port: _port);
        if (!mounted) return;
        if (!ok) {
          setState(() => _running = false);
          await _showStartError();
          return;
        }
        await _refreshConnInfo();
      } else {
        await server.stopServer();
        if (!mounted) return;
        setState(() {
          _urls = const <String>[];
          _publicUrl = null;
          _token = null;
          _tokenVisible = false;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setReceiver(bool on) async {
    setState(() => _receiver = on);
    await RemoteControlSettings.setReceiverEnabled(on);
    if (on) await _loadTrusted();
  }

  Future<void> _setAutoStart(bool on) async {
    setState(() => _autoStart = on);
    await ServiceProvider.webServer.setAutoStart(on);
  }

  Future<void> _setIpv6(bool on) async {
    final previous = _ipv6;
    setState(() => _ipv6 = on);
    final server = ServiceProvider.webServer;
    final ok = await server.setIpv6Enabled(on);
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _ipv6 = previous;
        _running = server.isRunning;
      });
      await _showStartError();
      return;
    }
    setState(() => _running = server.isRunning);
    if (server.isRunning) await _refreshConnInfo();
  }

  Future<void> _editPort() async {
    final input = await moPromptText(
      context,
      title: '修改端口',
      label: MoRemoteText.port,
      initialValue: '$_port',
      hint: '1 到 65535 之间的数字',
      allowEmpty: false,
      validate: (v) {
        final n = int.tryParse(v);
        if (n == null || n <= 0 || n >= 65536) return '端口要是 1 到 65535 之间的数字';
        return null;
      },
    );
    if (input == null || !mounted) return;
    final port = int.parse(input);
    if (port == _port) return;
    final wasRunning = _running;
    setState(() => _port = port);
    final server = ServiceProvider.webServer;
    await server.setPort(port);
    if (!mounted) return;
    if (wasRunning) {
      if (server.isRunning) {
        await _refreshConnInfo();
      } else {
        setState(() => _running = false);
        await _showStartError();
      }
    }
  }

  void _copy(String text, String message) {
    Clipboard.setData(ClipboardData(text: text));
    _toast(message);
  }

  Future<void> _regenerate() async {
    final ok = await moConfirm(
      context,
      title: MoRemoteText.regenTitle,
      body: MoRemoteText.regenBody,
      confirmLabel: MoRemoteText.regen,
    );
    if (!ok || !mounted) return;
    try {
      final token = await ServiceProvider.webServer.regenerateAccessToken();
      if (!mounted) return;
      setState(() => _token = token);
      _toast('访问令牌已重新生成');
    } catch (e) {
      debugPrint('[MoRemoteAccess] 重新生成令牌失败（${e.runtimeType}）');
      _toast('无法重新生成访问令牌');
    }
  }

  Future<void> _fetchPublicIp() async {
    if (_loadingPublic) return;
    setState(() => _loadingPublic = true);
    try {
      final response = await http
          .get(Uri.parse('https://api.ipify.org'))
          .timeout(const Duration(seconds: 5));
      final ip = response.statusCode == 200 ? response.body.trim() : '';
      if (!mounted) return;
      setState(() => _publicUrl = ip.isEmpty ? null : 'http://$ip:$_port');
      if (ip.isEmpty) _toast('没查到公网地址');
    } catch (e) {
      debugPrint('[MoRemoteAccess] 查询公网地址失败: ${e.runtimeType}');
      _toast('没查到公网地址');
    } finally {
      if (mounted) setState(() => _loadingPublic = false);
    }
  }

  Future<void> _removeTrusted(String clientKey) async {
    final ok = await moConfirm(
      context,
      title: MoRemoteText.removeTitle,
      body: MoRemoteText.removeBody,
      confirmLabel: '移除',
    );
    if (!ok) return;
    try {
      await RemoteControlAccessGuardService.instance.removeTrustedDevice(clientKey);
      if (!mounted) return;
      setState(() {
        _trusted = _trusted.where((d) => d['clientKey'] != clientKey).toList();
      });
    } catch (e) {
      debugPrint('[MoRemoteAccess] 移除受信任设备失败: $e');
      _toast('无法移除这台设备');
    }
  }

  Future<void> _scan() async {
    if (_scanning) return;
    setState(() => _scanning = true);
    try {
      final matched = await RemoteControlClientService.autoMatchDevice();
      if (!mounted) return;
      if (matched == null) {
        _toast('局域网里未找到已开启被遥控的摩多');
        return;
      }
      setState(() {
        _matchedBaseUrl = matched.baseUrl;
        _matchedHostname = matched.hostname;
      });
      try {
        await context.read<SharedRemoteLibraryProvider>().connectOrActivateHost(
              displayName: matched.hostname?.trim().isNotEmpty == true
                  ? matched.hostname!.trim()
                  : matched.baseUrl,
              baseUrl: matched.baseUrl,
            );
      } catch (e) {
        debugPrint('[MoRemoteAccess] 同步共享媒体库目标失败: $e');
      }
      await _refreshRemoteState();
    } catch (e) {
      _toast('扫描失败：$e');
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _refreshRemoteState() async {
    final baseUrl = _matchedBaseUrl;
    if (baseUrl == null || baseUrl.isEmpty) return;
    try {
      final payload = await RemoteControlClientService.fetchState(baseUrl);
      if (mounted) setState(() => _remoteState = payload);
    } catch (e) {
      debugPrint('[MoRemoteAccess] 读取对方状态失败: $e');
    }
  }

  Future<void> _openRemote() async {
    if (_matchedBaseUrl == null || _matchedBaseUrl!.isEmpty) {
      await _scan();
      if (_matchedBaseUrl == null) return;
    }
    if (!mounted) return;
    await AdaptiveSettingsNavigation.openChildPage<void>(
      context,
      title: '遥控器',
      child: buildRemoteControllerPanel(
        baseUrl: _matchedBaseUrl!,
        hostname: _matchedHostname,
      ),
    );
    await _refreshRemoteState();
  }

  Future<void> _clearMatched() async {
    await RemoteControlSettings.clearMatchedTarget();
    if (!mounted) return;
    setState(() {
      _matchedBaseUrl = null;
      _matchedHostname = null;
      _remoteState = null;
    });
  }

  static String _masked(String token) {
    if (token.length <= 8) return '••••••••';
    return '${token.substring(0, 4)}••••••••${token.substring(token.length - 4)}';
  }

  String? get _qrUrl {
    String? lan;
    String? reachable;
    for (final url in _urls) {
      final type = RemoteAccessAddressUtils.classifyUrl(url);
      if (type == RemoteAccessAddressType.lan) lan ??= url;
      if (type != RemoteAccessAddressType.local) reachable ??= url;
    }
    return lan ?? _publicUrl ?? reachable ?? (_urls.isNotEmpty ? _urls.first : null);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final showQr = context.watch<RemoteAccessSettingsProvider>().showRemoteAccessQrCode;
    return MoSetBody(
      title: '远程访问',
      lead: MoRemoteText.lead,
      children: [
        MoSetCard(children: [
          MoSetRow(
            key: const ValueKey('mo-remote-service'),
            title: MoRemoteText.service,
            description: MoRemoteText.serviceDesc,
            trailing: MoSwitch(
              value: _running,
              semanticLabel: MoRemoteText.service,
              onChanged: !_loaded || _busy ? null : (v) => unawaited(_setRunning(v)),
            ),
          ),
          MoSetRow(
            key: const ValueKey('mo-remote-receiver'),
            title: MoRemoteText.receiver,
            description: MoRemoteText.receiverDesc,
            enabled: _running,
            trailing: MoSwitch(
              value: _receiver,
              semanticLabel: MoRemoteText.receiver,
              onChanged: _running ? (v) => unawaited(_setReceiver(v)) : null,
            ),
          ),
          MoSetRow(
            title: MoRemoteText.autoStart,
            trailing: MoSwitch(
              value: _autoStart,
              semanticLabel: MoRemoteText.autoStart,
              onChanged: _loaded ? (v) => unawaited(_setAutoStart(v)) : null,
            ),
          ),
        ]),
        if (_running) ...[
          const MoSetGroup(MoRemoteText.connInfo),
          MoSetCard(key: const ValueKey('mo-remote-conn'), children: [
            MoSetRow(
              title: MoRemoteText.port,
              description: MoRemoteText.portDesc,
              trailing: MoSetControls(children: [
                Text('$_port', style: _mono(c)),
                MoButton(
                  label: '修改',
                  small: true,
                  onTap: () => unawaited(_editPort()),
                ),
              ]),
            ),
            MoSetRow(
              key: const ValueKey('mo-remote-token'),
              title: MoRemoteText.token,
              description: MoRemoteText.tokenDesc,
              trailing: _token == null
                  ? null
                  : MoSetControls(children: [
                      Text(
                        _tokenVisible ? _token! : _masked(_token!),
                        key: const ValueKey('mo-remote-token-text'),
                        style: _mono(c),
                      ),
                      MoIconButton(
                        icon: _tokenVisible
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        tooltip: _tokenVisible ? '隐藏' : '显示',
                        small: true,
                        onTap: () => setState(() => _tokenVisible = !_tokenVisible),
                      ),
                      MoButton(
                        label: '复制',
                        small: true,
                        onTap: () => _copy(_token!, MoRemoteText.tokenCopied),
                      ),
                      MoButton(
                        key: const ValueKey('mo-remote-regen'),
                        label: MoRemoteText.regen,
                        kind: MoButtonKind.ghost,
                        small: true,
                        onTap: () => unawaited(_regenerate()),
                      ),
                    ]),
            ),
            for (final url in moLanAccessUrls(_urls, ipv6: _ipv6))
              MoSetRow(
                title: MoRemoteText.lanAddress,
                description: url,
                trailing: MoButton(
                  label: '复制',
                  small: true,
                  onTap: () => _copy(url, '地址已复制'),
                ),
              ),
            if (moLanAccessUrls(_urls, ipv6: _ipv6).isEmpty)
              const MoSetRow(
                title: MoRemoteText.lanAddress,
                description: MoRemoteText.noLanAddress,
              ),
            MoSetRow(
              title: MoRemoteText.publicAddr,
              description: _publicUrl ?? MoRemoteText.publicAddrDesc,
              trailing: _publicUrl != null
                  ? MoButton(
                      label: '复制',
                      small: true,
                      onTap: () => _copy(_publicUrl!, '地址已复制'),
                    )
                  : MoButton(
                      label: _loadingPublic ? '正在查询…' : '查询',
                      kind: MoButtonKind.ghost,
                      small: true,
                      onTap: _loadingPublic ? null : () => unawaited(_fetchPublicIp()),
                    ),
            ),
            if (!_lanRunning)
              MoSetRow(
                title: MoRemoteText.lanWarn,
                description: _lanError == null || _lanError!.isEmpty
                    ? '其他设备扫描不到这台电脑（UDP 32223），可直接填地址连接'
                    : '其他设备扫描不到这台电脑：$_lanError',
                descriptionColor: c.statusWarning,
              ),
            MoSetRow(
              title: MoRemoteText.qr,
              description: MoRemoteText.qrDesc,
              trailing: MoSwitch(
                value: showQr,
                semanticLabel: MoRemoteText.qr,
                onChanged: (v) => unawaited(context
                    .read<RemoteAccessSettingsProvider>()
                    .setShowRemoteAccessQrCode(v)),
              ),
              below: showQr && _qrUrl != null ? _qrPanel(c) : null,
            ),
            MoSetRow(
              title: MoRemoteText.ipv6,
              description: MoRemoteText.ipv6Desc,
              trailing: MoSwitch(
                value: _ipv6,
                semanticLabel: MoRemoteText.ipv6,
                onChanged: (v) => unawaited(_setIpv6(v)),
              ),
            ),
          ]),
        ],
        if (_receiver) ...[
          const MoSetGroup(MoRemoteText.trusted),
          MoSetCard(children: [
            if (_trusted.isEmpty)
              const MoSetRow(title: MoRemoteText.trustedEmpty)
            else
              for (final device in _trusted)
                MoSetRow(
                  title: device['clientName'] as String? ?? '未知设备',
                  description: [
                    device['platform'] as String? ?? '',
                    device['remoteIp'] as String? ?? '',
                  ].where((s) => s.isNotEmpty).join(' · '),
                  trailing: MoButton(
                    label: '移除',
                    kind: MoButtonKind.ghost,
                    small: true,
                    onTap: device['clientKey'] is String
                        ? () => unawaited(_removeTrusted(device['clientKey'] as String))
                        : null,
                  ),
                ),
          ]),
        ],
        const MoSetGroup(MoRemoteText.controlOthers),
        MoSetCard(children: [
          MoSetRow(
            title: MoRemoteText.matched,
            description: _matchedBaseUrl == null
                ? MoRemoteText.unmatched
                : _matchedHostname?.trim().isNotEmpty == true
                    ? '${_matchedHostname!.trim()} · $_matchedBaseUrl'
                    : _matchedBaseUrl,
            trailing: _matchedBaseUrl == null || _remoteState == null
                ? null
                : MoConnState(
                    ok: _remoteState?['receiverEnabled'] == true,
                    label: _remoteState!['receiverEnabled'] == true
                        ? '已连接'
                        : '对方关了被遥控端',
                  ),
          ),
          MoSetRow(
            title: MoRemoteText.openRemote,
            description: '控制那台电脑的播放、音量和弹幕',
            trailing: MoSetControls(children: [
              if (_matchedBaseUrl != null)
                MoButton(
                  label: '刷新',
                  kind: MoButtonKind.ghost,
                  small: true,
                  onTap: () => unawaited(_refreshRemoteState()),
                ),
              if (_matchedBaseUrl != null)
                MoButton(
                  label: MoRemoteText.clearMatched,
                  kind: MoButtonKind.ghost,
                  small: true,
                  onTap: () => unawaited(_clearMatched()),
                ),
              MoButton(
                label: _scanning ? '正在扫描…' : MoRemoteText.scan,
                kind: MoButtonKind.ghost,
                small: true,
                onTap: _scanning ? null : () => unawaited(_scan()),
              ),
              MoButton(
                label: MoRemoteText.openRemote,
                small: true,
                onTap: _scanning ? null : () => unawaited(_openRemote()),
              ),
            ]),
          ),
        ]),
      ],
    );
  }

  TextStyle _mono(MoColors c) => MoText.bodySm.copyWith(
        color: c.textPrimary,
        fontFamily: MoFont.monoStack.first,
        fontFamilyFallback: MoFont.monoStack,
      );

  Widget _qrPanel(MoColors c) {
    final url = _qrUrl!;
    final candidates = <String>{..._urls, if (_publicUrl != null) _publicUrl!}.toList();
    final payload = RemoteAccessQrService.buildPayload(
      baseUrl: url,
      candidateBaseUrls: candidates,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(MoSpace.s4),
          decoration: BoxDecoration(
            // 二维码要白底黑码，深色主题下也一样（扫码软件认不出反色码）。
            color: Colors.white,
            borderRadius: BorderRadius.circular(MoRadius.lg),
          ),
          child: QrImageView(
            data: payload,
            version: QrVersions.auto,
            size: 132,
            backgroundColor: Colors.white,
          ),
        ),
        const SizedBox(width: MoSpace.s6),
        Expanded(
          child: Text(
            '扫码后连接 $url',
            style: MoText.caption.copyWith(color: c.textTertiary),
          ),
        ),
      ],
    );
  }
}
