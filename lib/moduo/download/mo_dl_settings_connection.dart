import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:nipaplay/app/app_page_ids.dart';
import 'package:nipaplay/moduo/download/mo_conn_text.dart';
import 'package:nipaplay/moduo/download/mo_dl_settings_common.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_qbit_diagnosis.dart';
import 'package:nipaplay/moduo/download/mo_qbit_inbound.dart';
import 'package:nipaplay/moduo/download/mo_qbit_managed_section.dart';
import 'package:nipaplay/moduo/download/mo_qbit_prefs.dart';
import 'package:nipaplay/moduo/download/mo_tracker_settings_section.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/settings/mo_settings_forms.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';

export 'package:nipaplay/moduo/download/mo_conn_text.dart';

/// 设置 → 连接。从连接诊断的「连接设置」来时滚到对应的组（[MoDlSettingsAnchor]）。
class MoConnectionSettingsPage extends StatefulWidget {
  const MoConnectionSettingsPage({super.key, this.downloads, this.prefs, this.net, this.anchor});

  final MoDownloads? downloads;
  final MoQbitPrefs? prefs;
  final MoNet? net;

  /// 打开时滚到的组；不给时看 [MoDlSettingsAnchor.pending]。
  final String? anchor;

  @override
  State<MoConnectionSettingsPage> createState() => _MoConnectionSettingsPageState();
}

class _MoConnectionSettingsPageState extends State<MoConnectionSettingsPage> with MoDlPrefsApply {
  @override
  MoDownloads get downloads => widget.downloads ?? MoDownloads.instance;
  @override
  MoQbitPrefs get qbitPrefs => widget.prefs ?? MoQbitPrefs.instance;
  MoNet get _net => widget.net ?? MoNet.instance;

  final _portKey = GlobalKey();
  final _findKey = GlobalKey();
  final _proxyKey = GlobalKey();
  final _portFocus = FocusNode();
  final _dhtFocus = FocusNode(skipTraversal: false);
  final _proxyFocus = FocusNode();

  /// 下载器列出来的网卡；没在运行或还没问到时 null。
  List<({String name, String value})>? _ifaces;
  List<String>? _addresses;
  bool _wasRunning = false;

  late final TextEditingController _host = TextEditingController(text: qbitPrefs.text('moduo_proxy_host'));
  late final TextEditingController _proxyPort =
      TextEditingController(text: qbitPrefs.number('moduo_proxy_port') > 0 ? '${qbitPrefs.number('moduo_proxy_port')}' : '');
  late final TextEditingController _user = TextEditingController(text: qbitPrefs.text('moduo_proxy_user'));
  final TextEditingController _pass = TextEditingController();

  @override
  void initState() {
    super.initState();
    downloads.addListener(_changed);
    // 开着这一页时也同步下载器的状态、读它的日志（连入状态）。
    downloads.setWatchingInbound(true);
    qbitPrefs.addListener(_changed);
    _net.addListener(_changed);
    if (!qbitPrefs.loaded) {
      unawaited(qbitPrefs.load().then((_) => _syncProxyFields()));
    }
    _wasRunning = downloaderRunning;
    if (_wasRunning) unawaited(_loadIfaces());
    final anchor = widget.anchor ?? MoDlSettingsAnchor.take();
    if (anchor != null) WidgetsBinding.instance.addPostFrameCallback((_) => _scrollTo(anchor));
  }

  @override
  void dispose() {
    downloads.removeListener(_changed);
    downloads.setWatchingInbound(false);
    qbitPrefs.removeListener(_changed);
    _net.removeListener(_changed);
    for (final c in [_host, _proxyPort, _user, _pass]) {
      c.dispose();
    }
    for (final f in [_portFocus, _dhtFocus, _proxyFocus]) {
      f.dispose();
    }
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    final running = downloaderRunning;
    if (running && !_wasRunning) unawaited(_loadIfaces());
    if (!running) _ifaces = null;
    _wasRunning = running;
    setState(() {});
  }

  void _syncProxyFields() {
    if (!mounted) return;
    _host.text = qbitPrefs.text('moduo_proxy_host');
    final p = qbitPrefs.number('moduo_proxy_port');
    _proxyPort.text = p > 0 ? '$p' : '';
    _user.text = qbitPrefs.text('moduo_proxy_user');
    setState(() {});
  }

  /// 滚到那一组：组标题在画布顶上往下 24，焦点落在这一组的第一个控件上。不闪、不加高亮。
  void _scrollTo(String anchor) {
    final (key, focus) = switch (anchor) {
      MoDlSettingsAnchor.port => (_portKey, _portFocus),
      MoDlSettingsAnchor.discovery => (_findKey, _dhtFocus),
      MoDlSettingsAnchor.proxy => (_proxyKey, _proxyFocus),
      _ => (null, null),
    };
    final ctx = key?.currentContext;
    if (ctx == null) return;
    final box = ctx.findRenderObject();
    final scrollable = Scrollable.maybeOf(ctx);
    if (box == null || scrollable == null) return;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return;
    final target = viewport.getOffsetToReveal(box, 0).offset - 24;
    final pos = scrollable.position;
    pos.jumpTo(target.clamp(pos.minScrollExtent, pos.maxScrollExtent));
    focus?.requestFocus();
  }

  Future<void> _loadIfaces() async {
    final c = await managed.connectedClient();
    if (c == null) return;
    try {
      final list = await c.networkInterfaces();
      final iface = qbitPrefs.text('current_network_interface');
      final addrs = iface.isEmpty ? null : await c.interfaceAddresses(iface);
      if (!mounted) return;
      setState(() {
        _ifaces = list;
        _addresses = addrs;
      });
    } catch (_) {
    } finally {
      c.close();
    }
  }

  Future<void> _setIface(String value) async {
    final name = value.isEmpty ? '' : (_ifaces?.firstWhere((i) => i.value == value, orElse: () => (name: value, value: value)).name ?? value);
    await applyPrefs({
      'current_network_interface': value,
      'current_interface_name': name,
      'current_interface_address': '',
    });
    _addresses = null;
    if (value.isNotEmpty) unawaited(_loadIfaces());
  }

  int? _unlimited(String key) {
    final v = qbitPrefs.number(key);
    return v <= 0 ? null : v;
  }

  Widget _countRow(String key, String title, String unit, {String? description}) => MoPrefNumberRow(
        fieldKey: key,
        title: title,
        description: description,
        value: _unlimited(key),
        unit: unit,
        blankMeansUnlimited: true,
        onCommit: (v) => unawaited(applyPrefs({key: v ?? -1})),
      );

  Widget _switchRow(String key, String title, String desc, {FocusNode? focusNode}) => MoSetRow(
        title: title,
        description: desc,
        trailing: Focus(
          focusNode: focusNode,
          child: MoSwitch(
            key: ValueKey('mo-dlset-$key'),
            value: qbitPrefs.flag(key),
            semanticLabel: title,
            onChanged: (v) => unawaited(applyPrefs({key: v})),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = qbitPrefs;
    final inbound = downloads.inboundWith(portForwarding: p.flag('upnp'));
    return MoSetBody(
      title: MoConnText.title,
      action: MoButton(
        key: const ValueKey('mo-dlset-open-diagnosis'),
        label: MoConnText.diagnosis,
        icon: Icons.network_check_rounded,
        kind: MoButtonKind.ghost,
        small: true,
        onTap: () {
          MoDlDiagnosisRequest.pending = true;
          MoSettingsRouter.leaveTo(AppPageIds.torrent);
        },
      ),
      children: [
        MoDlRunBanner(downloads: downloads),
        MoSetGroup(MoConnText.gPort, key: _portKey, first: true),
        MoSetCard(children: [
          MoPrefNumberRow(
            fieldKey: 'listen_port',
            title: MoConnText.listenPort,
            description: MoConnText.listenPortDesc,
            value: p.number('listen_port') > 0 ? p.number('listen_port') : null,
            min: 1024,
            max: 65535,
            errorText: MoDlSetText.needPort,
            focusNode: _portFocus,
            leading: MoButton(
              key: const ValueKey('mo-dlset-random-port'),
              label: MoConnText.random,
              icon: Icons.shuffle_rounded,
              kind: MoButtonKind.ghost,
              small: true,
              onTap: () => unawaited(applyPrefs({'listen_port': p.randomListenPort()})),
            ),
            onCommit: (v) {
              if (v != null) unawaited(applyPrefs({'listen_port': v}));
            },
          ),
          _switchRow('upnp', MoConnText.upnp, MoConnText.upnpDesc),
          MoInboundRow(inbound: inbound),
        ]),
        if (inbound.state == MoInboundState.blocked) const MoCardNote(MoConnText.inboundNote),
        const MoSetGroup(MoConnText.gConn),
        MoSetCard(children: [
          _countRow('max_connec', MoConnText.maxConn, MoConnText.unitConn, description: MoConnText.total),
          _countRow('max_connec_per_torrent', MoConnText.maxConnPer, MoConnText.unitConn),
          _countRow('max_uploads', MoConnText.maxUp, MoConnText.unitPeople, description: MoConnText.total),
          _countRow('max_uploads_per_torrent', MoConnText.maxUpPer, MoConnText.unitPeople),
        ]),
        const MoCardNote(MoConnText.connNote),
        MoSetGroup(MoConnText.gFind, key: _findKey),
        MoSetCard(children: [
          _switchRow('dht', MoConnText.dht, MoConnText.dhtDesc, focusNode: _dhtFocus),
          _switchRow('pex', MoConnText.pex, MoConnText.pexDesc),
          _switchRow('lsd', MoConnText.lsd, MoConnText.lsdDesc),
        ]),
        const MoSetGroup(MoConnText.gProto),
        MoSetCard(children: [
          MoSetRow(
            title: MoConnText.protocol,
            description: MoConnText.protocolDesc,
            trailing: MoSelect<int>(
              key: const ValueKey('mo-dlset-protocol'),
              value: p.number('bittorrent_protocol').clamp(0, 2),
              semanticLabel: MoConnText.protocol,
              options: [for (final (i, l) in MoConnText.protocolOptions.indexed) MoSelectOption(i, l)],
              onChanged: (v) => unawaited(applyPrefs({'bittorrent_protocol': v})),
            ),
          ),
          MoSetRow(
            title: MoConnText.encryption,
            description: MoConnText.encryptionDesc,
            trailing: MoSelect<int>(
              key: const ValueKey('mo-dlset-encryption'),
              value: p.number('encryption').clamp(0, 2),
              semanticLabel: MoConnText.encryption,
              options: [for (final (i, l) in MoConnText.encryptionOptions.indexed) MoSelectOption(i, l)],
              onChanged: (v) => unawaited(applyPrefs({'encryption': v})),
            ),
          ),
          _switchRow('anonymous_mode', MoConnText.anonymous, MoConnText.anonymousDesc),
        ]),
        const MoSetGroup(MoConnText.gIface),
        _ifaceCard(context),
        MoSetGroup(MoConnText.gProxy, key: _proxyKey),
        _proxyCard(context),
        const MoCardNote(MoConnText.proxyNote),
        // 补充 Tracker：内容不变，从下载器页搬到这一页最下面。
        const MoTrackerSettingsSection(),
      ],
    );
  }

  Widget _ifaceCard(BuildContext context) {
    final p = qbitPrefs;
    final running = downloaderRunning;
    final cur = p.text('current_network_interface');
    final curName = p.text('current_interface_name');
    final list = _ifaces;
    final gone = cur.isNotEmpty && list != null && !list.any((i) => i.value == cur);
    final options = <MoSelectOption<String>>[
      const MoSelectOption('', MoConnText.ifaceAll),
      if (list != null)
        for (final i in list) MoSelectOption(i.value, i.name),
      // 选中的网卡现在不在：下拉里仍然写着它的名字（不自动改回「所有网卡」）。
      if (cur.isNotEmpty && (list == null || gone)) MoSelectOption(cur, curName.isEmpty ? cur : curName),
    ];
    final addr = p.text('current_interface_address');
    return MoSetCard(children: [
      MoSetRow(
        title: MoConnText.iface,
        description: running ? MoConnText.ifaceDesc : MoConnText.ifaceNotRunning,
        below: gone
            ? const MoDotState(key: ValueKey('mo-dlset-iface-gone'), tone: MoDotTone.warning, label: MoConnText.ifaceGone)
            : null,
        trailing: MoSelect<String>(
          key: const ValueKey('mo-dlset-iface'),
          value: cur,
          semanticLabel: MoConnText.iface,
          options: options,
          onChanged: running && list != null ? (v) => unawaited(_setIface(v)) : null,
        ),
      ),
      if (cur.isNotEmpty)
        moIndented(MoSetRow(
          title: MoConnText.address,
          trailing: MoSelect<String>(
            key: const ValueKey('mo-dlset-iface-address'),
            value: addr,
            semanticLabel: MoConnText.address,
            options: [
              const MoSelectOption('', MoConnText.addressAll),
              for (final a in _addresses ?? const <String>[]) MoSelectOption(a, a),
              if (addr.isNotEmpty && !(_addresses ?? const <String>[]).contains(addr)) MoSelectOption(addr, addr),
            ],
            onChanged: running && _addresses != null
                ? (v) => unawaited(applyPrefs({'current_interface_address': v}))
                : null,
          ),
        )),
    ]);
  }

  Widget _radio(BuildContext context, MoQbitProxyMode m, String title, Widget desc, {FocusNode? focusNode}) {
    final c = context.mo;
    final selected = qbitPrefs.proxyMode == m;
    return MoPressable(
      key: ValueKey('mo-dlset-proxy-${m.name}'),
      focusNode: focusNode,
      onTap: () => unawaited(applyPrefs({'moduo_proxy_mode': m.name})),
      selected: selected,
      semanticLabel: title,
      builder: (context, state) => Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
        color: state.hovered ? c.stateHover : Colors.transparent,
        child: Row(children: [
          Icon(
            selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
            size: 16,
            color: selected ? c.accentDefault : c.textTertiary,
          ),
          const SizedBox(width: MoSpace.s5),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(title, style: MoText.body.copyWith(color: c.textPrimary)),
              desc,
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _caption(BuildContext context, String text) =>
      Text(text, style: MoText.caption.copyWith(color: context.mo.textTertiary));

  Widget _moduoDesc(BuildContext context) {
    if (_net.mode == MoProxyMode.system && _net.system.usesPac) {
      return const MoDotState(key: ValueKey('mo-dlset-proxy-pac'), tone: MoDotTone.warning, label: MoConnText.proxyModuoPac);
    }
    final r = qbitPrefs.moduoProxy();
    if (r == null) return _caption(context, MoConnText.proxyModuoNone);
    final hp = '${r.kind == MoProxyKind.socks5 ? 'SOCKS5 ' : ''}${r.host}:${r.port}';
    return _caption(context, MoConnText.proxyModuoIs(hp));
  }

  /// 单独填写的几格：按 Enter 或焦点离开时生效（主机、端口、用户名一起送）。
  void _commitCustom() {
    final host = _host.text.trim();
    final portText = _proxyPort.text.trim();
    final port = int.tryParse(portText);
    if (portText.isNotEmpty && (port == null || port < 1 || port > 65535)) return;
    final changes = <String, Object?>{
      'moduo_proxy_host': host,
      'moduo_proxy_port': port ?? 0,
      'moduo_proxy_user': _user.text.trim(),
    };
    final p = qbitPrefs;
    final same = changes.entries.every((e) => p[e.key] == e.value) && _pass.text.isEmpty;
    if (same) return;
    unawaited(applyPrefs(changes, proxyPassword: _pass.text.isEmpty ? null : _pass.text));
    _pass.clear();
  }

  Widget _commitOnBlur(Widget child) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (f) {
          if (!f) _commitCustom();
        },
        child: child,
      );

  Widget _proxyCard(BuildContext context) {
    final p = qbitPrefs;
    final mode = p.proxyMode;
    final kind = p.proxyKind;
    final portText = _proxyPort.text.trim();
    final portBad = portText.isNotEmpty && (int.tryParse(portText) == null || int.parse(portText) < 1 || int.parse(portText) > 65535);
    return MoSetCard(children: [
      _radio(context, MoQbitProxyMode.none, MoConnText.proxyNone, _caption(context, MoConnText.proxyNoneDesc),
          focusNode: _proxyFocus),
      _radio(context, MoQbitProxyMode.moduo, MoConnText.proxyModuo, _moduoDesc(context)),
      _radio(context, MoQbitProxyMode.custom, MoConnText.proxyCustom, _caption(context, MoConnText.proxyCustomDesc)),
      if (mode == MoQbitProxyMode.custom)
        Padding(
          key: const ValueKey('mo-dlset-proxy-fields'),
          padding: const EdgeInsets.fromLTRB(MoSpace.s6, MoSpace.s5, MoSpace.s6, MoSpace.s6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 140,
                child: MoField(
                  label: MoConnText.kind,
                  child: MoSelect<MoQbitProxyKind>(
                    key: const ValueKey('mo-dlset-proxy-kind'),
                    value: kind,
                    options: const [
                      MoSelectOption(MoQbitProxyKind.http, 'HTTP'),
                      MoSelectOption(MoQbitProxyKind.socks5, 'SOCKS5'),
                      MoSelectOption(MoQbitProxyKind.socks4, 'SOCKS4'),
                    ],
                    onChanged: (k) => unawaited(applyPrefs({'moduo_proxy_kind': k.api})),
                  ),
                ),
              ),
              const SizedBox(width: MoSpace.s6),
              Expanded(
                child: MoField(
                  label: MoConnText.host,
                  child: _commitOnBlur(MoTextInput(
                    key: const ValueKey('mo-dlset-proxy-host'),
                    controller: _host,
                    hint: '127.0.0.1',
                    onSubmitted: (_) => _commitCustom(),
                  )),
                ),
              ),
              const SizedBox(width: MoSpace.s6),
              SizedBox(
                width: 120,
                child: MoField(
                  label: MoConnText.port,
                  child: _commitOnBlur(MoTextInput(
                    key: const ValueKey('mo-dlset-proxy-port'),
                    controller: _proxyPort,
                    hint: '1080',
                    error: portBad,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _commitCustom(),
                  )),
                ),
              ),
            ]),
            if (kind != MoQbitProxyKind.socks4) ...[
              const SizedBox(height: MoSpace.s5),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: MoField(
                    label: MoConnText.user,
                    child: _commitOnBlur(MoTextInput(
                      key: const ValueKey('mo-dlset-proxy-user'),
                      controller: _user,
                      onSubmitted: (_) => _commitCustom(),
                    )),
                  ),
                ),
                const SizedBox(width: MoSpace.s6),
                Expanded(
                  child: MoField(
                    label: MoConnText.password,
                    child: _commitOnBlur(MoSecretInput(
                      inputKey: const ValueKey('mo-dlset-proxy-password'),
                      controller: _pass,
                      hint: p.hasProxyPassword ? MoConnText.passwordKept : null,
                      onSubmitted: (_) => _commitCustom(),
                    )),
                  ),
                ),
              ]),
            ],
            if (!p.customProxyReady) ...[
              const SizedBox(height: MoSpace.s4),
              const MoDotState(key: ValueKey('mo-dlset-proxy-incomplete'), tone: MoDotTone.warning, label: MoConnText.incomplete),
            ] else if (kind == MoQbitProxyKind.http) ...[
              const SizedBox(height: MoSpace.s4),
              const MoDotState(key: ValueKey('mo-dlset-proxy-http'), tone: MoDotTone.warning, label: MoConnText.httpUdp),
            ],
          ]),
        ),
      if (mode != MoQbitProxyMode.none)
        MoSetRow(
          title: MoConnText.peers,
          description: MoConnText.peersDesc,
          trailing: MoSwitch(
            key: const ValueKey('mo-dlset-proxy-peers'),
            value: p.flag('proxy_peer_connections'),
            semanticLabel: MoConnText.peers,
            onChanged: (v) => unawaited(applyPrefs({'proxy_peer_connections': v})),
          ),
        ),
    ]);
  }
}

/// 设置 → 连接页头的「连接诊断」：回到下载页并打开诊断侧栏（下载页取一次就清掉）。
abstract final class MoDlDiagnosisRequest {
  static bool pending = false;

  static bool take() {
    final p = pending;
    pending = false;
    return p;
  }
}

/// 「连入状态」那一行：左边说明或原因，右边圆点加状态。只显示，不能点。
class MoInboundRow extends StatelessWidget {
  const MoInboundRow({super.key, required this.inbound});
  final MoInbound inbound;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final off = inbound.state == MoInboundState.notRunning || inbound.state == MoInboundState.unknown;
    final color = switch (inbound.dot) {
      MoDiagDot.ok => c.statusSuccess,
      MoDiagDot.warning => c.statusWarning,
      MoDiagDot.neutral => c.textTertiary,
    };
    final row = MoSetRow(
      key: const ValueKey('mo-dlset-inbound'),
      title: MoConnText.inbound,
      description: MoConnText.inboundDetail(inbound),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          key: const ValueKey('mo-dlset-inbound-dot'),
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: MoSpace.s4),
        Text(MoConnText.inboundTitle(inbound), style: MoText.bodySm.copyWith(color: off ? c.textTertiary : c.textPrimary)),
      ]),
    );
    final raw = inbound.routerMessage;
    return raw == null || raw.isEmpty ? row : Tooltip(message: raw, child: row);
  }
}
