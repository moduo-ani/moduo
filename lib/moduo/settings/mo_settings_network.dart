import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_client.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/download/mo_qbit_managed_section.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/net/mo_net_probe.dart';
import 'package:nipaplay/moduo/settings/mo_settings_forms.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds_view.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/settings/unified_settings_entries.dart';
import 'package:nipaplay/utils/network_settings.dart';

/// 设置 → 网络里摩多自己的几组。
class MoNetText {
  MoNetText._();

  static const lead = '用于订阅源、种子文件和番剧资料，不影响下载器和局域网来源';

  static const proxy = '代理';
  static const modeSystem = '跟随系统代理';
  static const modeManual = '手动填写';
  static const modeManualDesc = 'HTTP 或 SOCKS5';
  static const modeNone = '不用代理';
  static const modeNoneDesc = '直接连接';
  static String systemIs(String hostPort) => '系统代理：$hostPort';
  static const systemNone = '系统未设代理，直接连接';
  static const systemPac = '系统使用自动配置脚本，不支持。请改用「手动填写」';
  static const kind = '类型';
  static const host = '主机';
  static const port = '端口';
  static const user = '用户名（可选）';
  static const password = '密码（可选）';
  static const manualIncomplete = '主机和端口都要填';
  static const noBundled = '摩多不提供代理';

  // 找番、识别、资料来源收到同一组。
  static const discover = '摩多服务';
  static const discoverRow = '找番';
  static const discoverDesc = '浏览、每日放送和搜索，只发送筛选条件和搜索词';
  static const recognitionRow = '识别番剧';
  static const recognitionDesc = '给本机文件认番，取海报和集名，只发送番名、季和集数';
  static const mikan = '蜜柑计划';
  static const sourceRow = '资料来源';
  static const sourceDesc = '找番和识别都从这里取';
  static const sourceOfficial = 'Bangumi 官方';
  static const sourceCustom = '自定义地址';

  // 摩多服务
  static const sourceModuo = '摩多服务';
  static const currentAddress = '当前地址';
  static const currentAddressDesc = '连不上时自动切换';
  static const notConnected = '未连接';
  static const allFailed = '全部连不上';
  static const debugAddress = '服务地址';
  static const debugAddressHint = 'http://127.0.0.1:18787';
  static const debugAddressNote = '填写后可选「摩多服务」';
  static const debugAddressNoteBuiltin = '留空时用默认地址';
  static const debugAddressBad = '需为 https 地址，或本机的 http 地址';
  static const adultRow = '显示成人向条目';
  static const adultDesc = '关闭时不出现在找番和搜索里，媒体库已有的不显示海报';
  static const adultOnlyModuo = '仅摩多服务支持';

  // 年龄确认
  static const ageTitle = '显示成人向条目？';
  static const ageBody = '需年满 18 岁。开启后，找番、搜索和识别会包含成人向条目。';
  static const ageConfirm = '我已满 18 岁';
  static const testModuo = '摩多服务';
  static String allFailedCount(int n) => '全部连不上（$n 个地址）';
  static const apiBase = '接口地址';
  static const imageBase = '图片地址';
  static const httpsOnly = '仅支持 https';
  static const needHttps = '要 https 开头的地址';

  static const test = '测试连接';
  static const testAll = '全部测试';
  static const testOne = '测试';
  static const testFeed = '订阅源';
  static const testApi = 'Bangumi 接口';
  static const testImage = 'Bangumi 图片';
  static const testMikan = '蜜柑计划';

  // 版本来源：每个站一行，地址下拉加开关；原来的「蜜柑计划地址」并进来。
  static const sources = '版本来源';
  static const sourcesNote = '番剧页的版本和订阅从打开的站取，关掉的站不再请求';
  static String hostDefault(String host) => '$host（默认）';
  static const testDmhy = '动漫花园';
  static const testAcgrip = 'ACG.RIP';
  // 蜜柑计划地址
  static const mikanRow = '蜜柑计划地址';
  static const mikanDesc = '用于番剧页的版本和订阅';
  static const mikanDefault = 'mikanani.me（默认）';
  static const mikanCustom = '自定义';
  static const mikanAddress = '地址';
  static const noFeeds = '还没有订阅源';
  static const notTested = '未测试';
  static const testing = '正在测试…';
  static const otherDomain = '部分站点有备用域名，可更换地址里的域名';

  /// 「连不上」那一类错误后面接的入口。
  static const networkSettings = '网络设置';
  static const goNetworkSettings = '去网络设置';

  /// 连不上的统一写法。
  static String unreachable(String host) => '连不上 $host，可能需要代理';

  /// 连不上代理本身。
  static String proxyDown(String hostPort) => '连不上代理 $hostPort';

  /// 笼统的原因不写出来（「连不上 x：网络出了问题。多半是网络问题」说了两遍）。
  static const genericReason = '网络出了问题';
  static const badPort = '端口要填 1 到 65535 的数字';
}

/// 去设置 → 网络的小按钮（ghost，小号）。只给「连不上」那一类错误用。
class MoNetSettingsButton extends StatelessWidget {
  const MoNetSettingsButton({super.key, this.label = MoNetText.networkSettings, this.before});
  final String label;

  /// 跳过去之前先做的事（比如关掉对话框）。
  final VoidCallback? before;

  @override
  Widget build(BuildContext context) => MoButton(
        key: const ValueKey('mo-net-settings'),
        label: label,
        kind: MoButtonKind.ghost,
        small: true,
        onTap: () {
          before?.call();
          MoSettingsRouter.open(UnifiedSettingEntryIds.network);
        },
      );
}

/// 设置 → 网络的前三组：代理、番剧资料来源、测试连接。
class MoNetSections extends StatefulWidget {
  const MoNetSections({super.key, this.net, this.feeds, this.probe, this.recognition});
  final MoNet? net;
  final MoFeeds? feeds;
  final MoNetProbe? probe;

  /// 「识别番剧」开关（测试注入）；默认 [MoRecognitionSettings.instance]，和以前媒体来源页的是同一份设置。
  final MoRecognitionSettings? recognition;

  @override
  State<MoNetSections> createState() => _MoNetSectionsState();
}

class _MoNetSectionsState extends State<MoNetSections> {
  MoNet get _net => widget.net ?? MoNet.instance;
  MoFeeds get _feeds => widget.feeds ?? MoFeeds.instance;
  MoRecognitionSettings get _recognition => widget.recognition ?? MoRecognitionSettings.instance;
  late final MoNetProbe _probe = widget.probe ?? MoNetProbe(net: _net);

  final _host = TextEditingController();
  final _port = TextEditingController();
  final _user = TextEditingController();
  final _password = TextEditingController();
  final _api = TextEditingController();
  final _image = TextEditingController();

  /// 摩多服务的调试地址（调试版和测试配置）。
  final _moduoAddr = TextEditingController();
  Timer? _saveModuo;

  /// 动漫花园、ACG.RIP 的地址：选了「自定义」时的输入框（照蜜柑计划的）。
  final Map<MoReleaseSite, TextEditingController> _siteHost = {for (final s in MoReleaseSite.values) s: TextEditingController()};
  final Map<MoReleaseSite, bool> _siteCustom = {};
  final Map<MoReleaseSite, Timer> _siteSave = {};

  /// 蜜柑计划地址：选了「自定义」时的输入框。
  final _mikan = TextEditingController();
  bool _mikanCustom = false;
  Timer? _saveMikan;
  Timer? _saveProxy;
  Timer? _saveSource;
  bool _passwordTouched = false;

  String? _feedId;
  final Map<MoProbeTarget, MoProbeResult?> _results = {};
  final Set<MoProbeTarget> _running = {};

  @override
  void initState() {
    super.initState();
    _net.addListener(_changed);
    _feeds.addListener(_changed);
    unawaited(_init());
  }

  Future<void> _init() async {
    if (!_net.loaded) await _net.load();
    if (!_recognition.loaded) await _recognition.load();
    if (!_feeds.loaded) {
      try {
        await _feeds.load();
      } catch (_) {
        // 读不了订阅源：测试连接那一行写「还没有订阅源」。
      }
    }
    // 打开这一页时重读一次系统代理（不轮询）。
    await _net.refreshSystem();
    if (!mounted) return;
    _host.text = _net.host;
    _port.text = _net.port == null || _net.port == 0 ? '' : '${_net.port}';
    _user.text = _net.username;
    _password.text = '';
    _api.text = _net.bgmApi;
    _image.text = _net.bgmImage;
    _moduoAddr.text = _net.moduo.override;
    await MoMikanSettings.load();
    // 直接打开设置 → 网络时找番的开关还没读过，会显示成关（实机发现，收尾任务）。
    if (!MoDiscoverSettings.instance.loaded) await MoDiscoverSettings.instance.load();
    if (!mounted) return;
    final h = MoMikanSettings.host;
    _mikanCustom = h != MoMikanSettings.defaultHost && h != MoMikanSettings.mirrorHost;
    _mikan.text = _mikanCustom ? 'https://$h' : '';
    await MoReleaseSiteSettings.load();
    if (!mounted) return;
    for (final s in MoReleaseSite.values) {
      final sh = MoReleaseSiteSettings.hostOf(s);
      _siteCustom[s] = sh != s.defaultHost;
      _siteHost[s]!.text = _siteCustom[s]! ? 'https://$sh' : '';
    }
    setState(() {});
  }

  void _siteEdited(MoReleaseSite s) {
    _siteSave[s]?.cancel();
    _siteSave[s] = Timer(const Duration(milliseconds: 400), () => _flushSite(s));
  }

  void _flushSite(MoReleaseSite s) {
    final t = _siteSave.remove(s);
    if (t == null) return;
    t.cancel();
    final text = _siteHost[s]!.text;
    if (MoMikanSettings.parse(text) != null) unawaited(MoReleaseSiteSettings.save(s, text));
  }

  Future<void> _setSiteChoice(MoReleaseSite s, String choice) async {
    _siteSave.remove(s)?.cancel();
    _results.remove(s == MoReleaseSite.dmhy ? MoProbeTarget.dmhy : MoProbeTarget.acgrip);
    if (choice == 'custom') {
      setState(() {
        _siteCustom[s] = true;
        if (_siteHost[s]!.text.trim().isEmpty) _siteHost[s]!.text = 'https://';
      });
      return;
    }
    setState(() => _siteCustom[s] = false);
    await MoReleaseSiteSettings.save(s, s.defaultHost);
  }

  void _mikanEdited() {
    _saveMikan?.cancel();
    _saveMikan = Timer(const Duration(milliseconds: 400), _flushMikan);
    setState(() {});
  }

  /// 自定义地址认得出才存；认不出时红字，照旧用原来的地址。
  void _flushMikan() {
    final t = _saveMikan;
    if (t == null) return;
    t.cancel();
    _saveMikan = null;
    if (MoMikanSettings.parse(_mikan.text) != null) unawaited(MoMikanSettings.save(_mikan.text));
  }

  Future<void> _setMikanChoice(String choice) async {
    _saveMikan?.cancel();
    _saveMikan = null;
    _results.remove(MoProbeTarget.mikan);
    if (choice == 'custom') {
      setState(() {
        _mikanCustom = true;
        if (_mikan.text.trim().isEmpty) _mikan.text = 'https://';
      });
      return;
    }
    setState(() => _mikanCustom = false);
    await MoMikanSettings.save(choice == 'mirror' ? MoMikanSettings.mirrorHost : MoMikanSettings.defaultHost);
    if (mounted) setState(() {});
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _net.removeListener(_changed);
    _feeds.removeListener(_changed);
    _flushProxy();
    _flushSource();
    _flushMikan();
    _flushModuo();
    for (final s in MoReleaseSite.values) {
      _flushSite(s);
    }
    for (final c in [_host, _port, _user, _password, _api, _image, _mikan, _moduoAddr, ..._siteHost.values]) {
      c.dispose();
    }
    super.dispose();
  }

  // ------------------------------------------------------------------ 保存（填好即生效）

  void _proxyEdited() {
    _saveProxy?.cancel();
    _saveProxy = Timer(const Duration(milliseconds: 400), _flushProxy);
    setState(() {});
  }

  void _flushProxy() {
    final t = _saveProxy;
    if (t == null) return;
    t.cancel();
    _saveProxy = null;
    unawaited(_net.saveProxy(
      mode: _net.mode,
      host: _host.text,
      port: int.tryParse(_port.text.trim()) ?? 0,
      username: _user.text,
      password: _passwordTouched ? _password.text : null,
    ));
    _passwordTouched = false;
  }

  void _sourceEdited() {
    _saveSource?.cancel();
    _saveSource = Timer(const Duration(milliseconds: 400), _flushSource);
    setState(() {});
  }

  void _flushSource() {
    final t = _saveSource;
    if (t == null) return;
    t.cancel();
    _saveSource = null;
    unawaited(_saveSourceNow(_net.bgmSource));
  }

  void _moduoEdited() {
    _saveModuo?.cancel();
    _saveModuo = Timer(const Duration(milliseconds: 400), _flushModuo);
    setState(() {});
  }

  /// 调试地址认得出（或清空）才存。
  void _flushModuo() {
    final t = _saveModuo;
    if (t == null) return;
    t.cancel();
    _saveModuo = null;
    final text = _moduoAddr.text.trim();
    if (text.isEmpty || _net.moduo.parse(text) != null) unawaited(_net.moduo.saveOverride(text));
  }

  Future<void> _saveSourceNow(MoBgmSource source) async {
    await _net.saveBangumiSource(source: source, api: _api.text, image: _image.text);
    // 底座自己的 Bangumi 服务跟着「番剧资料来源」的接口地址走：一页里只留一处 Bangumi 地址。
    try {
      final ep = _net.bangumiEndpoint;
      // 摩多服务不是 Bangumi 的接口：底座自己的 Bangumi 服务照旧用官方地址。
      if (ep.isOfficial || ep.moduo) {
        await NetworkSettings.resetBangumiServer();
      } else if (await NetworkSettings.getBangumiServer() != ep.api.toString()) {
        await NetworkSettings.setBangumiServer(ep.api.toString());
      }
    } catch (_) {
      // 底座的设置写不进去不影响摩多自己的识别。
    }
  }

  Future<void> _setMode(MoProxyMode m) async {
    _flushProxy();
    await _net.saveProxy(mode: m);
    if (m == MoProxyMode.system) await _net.refreshSystem();
  }

  // ------------------------------------------------------------------ 测试连接

  Future<void> _test(MoProbeTarget t) async {
    if (_running.contains(t)) return;
    _flushProxy();
    _flushMikan();
    _flushSource();
    _flushModuo();
    setState(() => _running.add(t));
    if (_net.mode == MoProxyMode.system) await _net.refreshSystem();
    MoProbeResult? r;
    switch (t) {
      case MoProbeTarget.feed:
        final id = _currentFeedId;
        final origin = id == null ? null : await _feeds.originOf(id);
        if (origin != null) r = await _probe.feed(origin);
      case MoProbeTarget.bangumiApi:
        r = await _probe.bangumiApi();
      case MoProbeTarget.bangumiImage:
        r = await _probe.bangumiImage();
      case MoProbeTarget.moduo:
        r = await _probe.moduo();
      case MoProbeTarget.mikan:
        r = await _probe.mikan(MoMikanSettings.host);
      case MoProbeTarget.dmhy:
        r = await _probe.site(MoReleaseSiteSettings.hostOf(MoReleaseSite.dmhy));
      case MoProbeTarget.acgrip:
        r = await _probe.site(MoReleaseSiteSettings.hostOf(MoReleaseSite.acgrip));
    }
    if (!mounted) return;
    setState(() {
      _running.remove(t);
      _results[t] = r;
    });
  }

  /// 「全部测试」测哪几行：来源是摩多服务时一行「摩多服务」，否则 Bangumi 接口和图片两行。
  List<MoProbeTarget> get _targets => [
        if (_currentFeedId != null) MoProbeTarget.feed,
        if (_net.sourceIsModuo) MoProbeTarget.moduo else ...[MoProbeTarget.bangumiApi, MoProbeTarget.bangumiImage],
        if (MoMikanSettings.enabled) MoProbeTarget.mikan,
        if (MoReleaseSiteSettings.enabled(MoReleaseSite.dmhy)) MoProbeTarget.dmhy,
        if (MoReleaseSiteSettings.enabled(MoReleaseSite.acgrip)) MoProbeTarget.acgrip,
      ];

  Future<void> _testAll() async {
    await Future.wait([for (final t in _targets) _test(t)]);
  }

  String? get _currentFeedId {
    final views = _feeds.feeds;
    if (views.isEmpty) return null;
    return views.any((v) => v.feed.id == _feedId) ? _feedId : views.first.feed.id;
  }

  // ------------------------------------------------------------------ 界面

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      const MoSetGroup(MoNetText.proxy, first: true),
      _proxyCard(context),
      const MoCardNote(MoNetText.noBundled),
      // 联网的两个开关和资料来源放在一组（找番的开关；识别番剧从媒体来源页搬过来，存的值照旧）。
      const MoSetGroup(MoNetText.discover),
      ListenableBuilder(
        listenable: Listenable.merge([MoDiscoverSettings.instance, _recognition]),
        builder: (context, _) => MoSetCard(children: [
          MoSetRow(
            title: MoNetText.discoverRow,
            description: MoNetText.discoverDesc,
            trailing: MoSwitch(
              key: const ValueKey('mo-net-discover'),
              value: MoDiscoverSettings.instance.enabled,
              semanticLabel: MoNetText.discoverRow,
              onChanged: (v) => unawaited(MoDiscoverSettings.instance.setEnabled(v)),
            ),
          ),
          MoSetRow(
            title: MoNetText.recognitionRow,
            description: MoNetText.recognitionDesc,
            trailing: MoSwitch(
              key: const ValueKey('mo-net-recognition'),
              value: _recognition.enabled,
              semanticLabel: MoNetText.recognitionRow,
              onChanged: (v) => unawaited(_recognition.setEnabled(v)),
            ),
          ),
        ]),
      ),
      const SizedBox(height: MoSpace.s4),
      _sourceCard(context),
      // 版本来源：紧跟「番剧目录」；每个站一行，地址下拉加开关。
      const MoSetGroup(MoNetText.sources),
      MoSetCard(children: [
        _sourceRow(
          context,
          key: 'mikan',
          name: MoNetText.mikan,
          on: MoMikanSettings.enabled,
          onToggle: (v) async {
            await MoMikanSettings.setEnabled(v);
            if (mounted) setState(() {});
          },
          select: _mikanSelect(),
        ),
        if (_mikanCustom && MoMikanSettings.enabled) _mikanCustomField(context),
        for (final s in MoReleaseSite.values) ...[
          _sourceRow(
            context,
            key: s.id,
            name: s.label,
            on: MoReleaseSiteSettings.enabled(s),
            onToggle: (v) async {
              await MoReleaseSiteSettings.setEnabled(s, v);
              if (mounted) setState(() {});
            },
            select: _siteSelect(s),
          ),
          if ((_siteCustom[s] ?? false) && MoReleaseSiteSettings.enabled(s)) _siteCustomField(context, s),
        ],
      ]),
      const MoCardNote(MoNetText.sourcesNote),
      _testHeader(context),
      _testCard(context),
    ]);
  }

  Widget _radio(BuildContext context, MoProxyMode m, String title, Widget desc) {
    final c = context.mo;
    final selected = _net.mode == m;
    return MoPressable(
      key: ValueKey('mo-net-mode-${m.name}'),
      onTap: () => unawaited(_setMode(m)),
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

  Widget _caption(BuildContext context, String text, {Color? color}) =>
      Text(text, style: MoText.caption.copyWith(color: color ?? context.mo.textTertiary));

  Widget _systemDesc(BuildContext context) {
    final s = _net.system;
    if (s.usesPac) {
      return const MoDotState(key: ValueKey('mo-net-system-pac'), tone: MoDotTone.warning, label: MoNetText.systemPac);
    }
    final r = s.routeFor(Uri.parse('https://example.com/'));
    if (r == null) return _caption(context, MoNetText.systemNone);
    final hp = '${r.kind == MoProxyKind.socks5 ? 'SOCKS5 ' : ''}${r.host}:${r.port}';
    return Text(MoNetText.systemIs(hp), style: MoText.caption.copyWith(color: context.mo.textTertiary, fontFeatures: const [FontFeature.tabularFigures()]));
  }

  Widget _proxyCard(BuildContext context) {
    final manual = _net.mode == MoProxyMode.manual;
    // 没填全写「主机和端口都要填」；端口填了但不是 1–65535 的数字另写一句。
    final hostEmpty = _host.text.trim().isEmpty;
    final portText = _port.text.trim();
    final portNum = int.tryParse(portText);
    final portEmpty = portText.isEmpty;
    final portBad = !portEmpty && (portNum == null || portNum < 1 || portNum > 65535);
    final problem = !manual
        ? null
        : hostEmpty || portEmpty
            ? MoNetText.manualIncomplete
            : portBad
                ? MoNetText.badPort
                : null;
    return MoSetCard(children: [
      _radio(context, MoProxyMode.system, MoNetText.modeSystem, _systemDesc(context)),
      _radio(context, MoProxyMode.manual, MoNetText.modeManual, _caption(context, MoNetText.modeManualDesc)),
      if (manual)
        Padding(
          key: const ValueKey('mo-net-manual'),
          padding: const EdgeInsets.fromLTRB(MoSpace.s6, MoSpace.s5, MoSpace.s6, MoSpace.s6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 140,
                child: MoField(
                  label: MoNetText.kind,
                  child: MoSelect<MoProxyKind>(
                    key: const ValueKey('mo-net-kind'),
                    value: _net.kind,
                    options: const [
                      MoSelectOption(MoProxyKind.http, 'HTTP'),
                      MoSelectOption(MoProxyKind.socks5, 'SOCKS5'),
                    ],
                    onChanged: (k) {
                      _flushProxy();
                      unawaited(_net.saveProxy(mode: MoProxyMode.manual, kind: k));
                    },
                  ),
                ),
              ),
              const SizedBox(width: MoSpace.s6),
              Expanded(
                child: MoField(
                  label: MoNetText.host,
                  child: MoTextInput(
                    key: const ValueKey('mo-net-host'),
                    controller: _host,
                    hint: '127.0.0.1',
                    error: problem != null && hostEmpty,
                    onChanged: (_) => _proxyEdited(),
                  ),
                ),
              ),
              const SizedBox(width: MoSpace.s6),
              SizedBox(
                width: 120,
                child: MoField(
                  label: MoNetText.port,
                  child: MoTextInput(
                    key: const ValueKey('mo-net-port'),
                    controller: _port,
                    hint: '7890',
                    error: problem != null && (portEmpty || portBad),
                    onChanged: (_) => _proxyEdited(),
                  ),
                ),
              ),
            ]),
            const SizedBox(height: MoSpace.s5),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: MoField(
                  label: MoNetText.user,
                  child: MoTextInput(
                    key: const ValueKey('mo-net-user'),
                    controller: _user,
                    onChanged: (_) => _proxyEdited(),
                  ),
                ),
              ),
              const SizedBox(width: MoSpace.s6),
              Expanded(
                child: MoField(
                  label: MoNetText.password,
                  child: MoSecretInput(
                    inputKey: const ValueKey('mo-net-password'),
                    controller: _password,
                    hint: _net.hasPassword ? '已保存，不改就留空' : null,
                    onChanged: (_) {
                      _passwordTouched = true;
                      _proxyEdited();
                    },
                  ),
                ),
              ),
            ]),
            if (problem != null) ...[
              const SizedBox(height: MoSpace.s4),
              Text(problem,
                  key: const ValueKey('mo-net-incomplete'), style: MoText.caption.copyWith(color: context.mo.statusDanger)),
            ],
          ]),
        ),
      _radio(context, MoProxyMode.none, MoNetText.modeNone, _caption(context, MoNetText.modeNoneDesc)),
    ]);
  }

  bool _badUrl(String text) => text.trim().isNotEmpty && MoBgmEndpoint.parseCustom(text) == null;

  Widget _sourceCard(BuildContext context) {
    final custom = _net.bgmSource == MoBgmSource.custom;
    final offered = _net.moduoOffered;
    // 没有可用地址时「摩多服务」不能选（下面先填「服务地址」）；以前选过的照官方显示（实际也按官方走）。
    final source = !offered && _net.bgmSource == MoBgmSource.moduo ? MoBgmSource.official : _net.bgmSource;
    final moduo = source == MoBgmSource.moduo;
    final apiBad = _badUrl(_api.text);
    final imageBad = _badUrl(_image.text);
    return MoSetCard(children: [
      MoSetRow(
        title: MoNetText.sourceRow,
        description: MoNetText.sourceDesc,
        trailing: MoSelect<MoBgmSource>(
          key: const ValueKey('mo-net-source'),
          value: source,
          options: [
            if (offered) const MoSelectOption(MoBgmSource.moduo, MoNetText.sourceModuo),
            const MoSelectOption(MoBgmSource.official, MoNetText.sourceOfficial),
            const MoSelectOption(MoBgmSource.custom, MoNetText.sourceCustom),
          ],
          onChanged: (s) {
            _saveSource?.cancel();
            _saveSource = null;
            unawaited(_saveSourceNow(s));
          },
        ),
      ),
      if (custom)
        Padding(
          key: const ValueKey('mo-net-custom'),
          padding: const EdgeInsets.fromLTRB(MoSpace.s6, MoSpace.s5, MoSpace.s6, MoSpace.s6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: MoField(
                  label: MoNetText.apiBase,
                  error: apiBad ? MoNetText.needHttps : null,
                  child: MoTextInput(
                    key: const ValueKey('mo-net-api'),
                    controller: _api,
                    hint: 'https://bgm-api.example.net',
                    error: apiBad,
                    onChanged: (_) => _sourceEdited(),
                  ),
                ),
              ),
              const SizedBox(width: MoSpace.s6),
              Expanded(
                child: MoField(
                  label: MoNetText.imageBase,
                  error: imageBad ? MoNetText.needHttps : null,
                  child: MoTextInput(
                    key: const ValueKey('mo-net-image'),
                    controller: _image,
                    hint: 'https://bgm-img.example.net',
                    error: imageBad,
                    onChanged: (_) => _sourceEdited(),
                  ),
                ),
              ),
            ]),
            const SizedBox(height: MoSpace.s4),
            _caption(context, MoNetText.httpsOnly),
          ]),
        ),
      if (moduo) _currentAddressRow(context),
      // 「服务地址」：一直显示（正式版也能填本机跑的摩多服务，服务端刮削）。
      if (!custom) _debugAddressField(context),
      if (offered) _adultRow(context, enabled: moduo),
    ]);
  }

  /// 「当前地址」：只读，右边灰字主机名；还没连过「未连接」；全部连不上红字。
  Widget _currentAddressRow(BuildContext context) {
    final c = context.mo;
    final m = _net.moduo;
    final host = m.currentHost;
    final text = m.allFailed ? MoNetText.allFailed : host ?? MoNetText.notConnected;
    return MoSetRow(
      key: const ValueKey('mo-net-moduo-current'),
      title: MoNetText.currentAddress,
      description: MoNetText.currentAddressDesc,
      trailing: Text(text,
          key: const ValueKey('mo-net-moduo-host'),
          style: MoText.bodySm.copyWith(color: m.allFailed ? c.statusDanger : c.textTertiary)),
    );
  }

  /// 「服务地址」输入框：https 或本机的 http。
  Widget _debugAddressField(BuildContext context) {
    final text = _moduoAddr.text.trim();
    final bad = text.isNotEmpty && _net.moduo.parse(text) == null;
    return Padding(
      key: const ValueKey('mo-net-moduo-debug'),
      padding: const EdgeInsets.fromLTRB(MoSpace.s6, MoSpace.s5, MoSpace.s6, MoSpace.s6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        MoField(
          label: MoNetText.debugAddress,
          error: bad ? MoNetText.debugAddressBad : null,
          child: MoTextInput(
            key: const ValueKey('mo-net-moduo-address'),
            controller: _moduoAddr,
            hint: MoNetText.debugAddressHint,
            error: bad,
            onChanged: (_) => _moduoEdited(),
          ),
        ),
        const SizedBox(height: MoSpace.s4),
        _caption(context, _net.moduo.builtinApi.isEmpty ? MoNetText.debugAddressNote : MoNetText.debugAddressNoteBuiltin),
      ]),
    );
  }

  /// 第一次打开时问一次年龄：取消、关闭、Esc 都留在关；确认过以后再开关不再问。
  Future<void> _setAdult(bool on) async {
    final m = _net.moduo;
    if (on && !m.adultConfirmed) {
      final ok = await moConfirm(
        context,
        title: MoNetText.ageTitle,
        body: MoNetText.ageBody,
        confirmLabel: MoNetText.ageConfirm,
        danger: true, // Enter 不算确认
        focusCancel: true,
      );
      if (!ok || !mounted) return;
      await m.confirmAdultAge();
    }
    await m.setShowAdult(on);
  }

  /// 「显示成人向条目」：只对摩多服务起作用，别的来源时禁用、显示成关，存的值留着。
  Widget _adultRow(BuildContext context, {required bool enabled}) {
    final row = MoSetRow(
      key: const ValueKey('mo-net-adult'),
      title: MoNetText.adultRow,
      description: enabled ? MoNetText.adultDesc : MoNetText.adultOnlyModuo,
      trailing: MoSwitch(
        key: const ValueKey('mo-net-adult-switch'),
        value: enabled && _net.moduo.showAdult,
        semanticLabel: MoNetText.adultRow,
        onChanged: enabled ? (v) => unawaited(_setAdult(v)) : null,
      ),
    );
    return enabled ? row : Opacity(opacity: 0.4, child: row);
  }

  /// 版本来源的一行：左边站名，右边地址下拉（216 宽）和开关；关着时下拉灰掉、站名用次级色。
  Widget _sourceRow(BuildContext context,
      {required String key, required String name, required bool on, required ValueChanged<bool> onToggle, required Widget select}) {
    final c = context.mo;
    return ConstrainedBox(
      key: ValueKey('mo-net-source-$key'),
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
        child: Row(children: [
          Expanded(child: Text(name, style: MoText.body.copyWith(color: on ? c.textPrimary : c.textSecondary))),
          SizedBox(
            width: 216,
            child: IgnorePointer(ignoring: !on, child: Opacity(opacity: on ? 1 : MoOpacity.disabled, child: select)),
          ),
          const SizedBox(width: MoSpace.s4),
          MoSwitch(key: ValueKey('mo-net-source-on-$key'), value: on, semanticLabel: name, onChanged: onToggle),
        ]),
      ),
    );
  }

  Widget _mikanSelect() {
    final h = MoMikanSettings.host;
    final choice = _mikanCustom
        ? 'custom'
        : h == MoMikanSettings.mirrorHost
            ? 'mirror'
            : h == MoMikanSettings.defaultHost
                ? 'default'
                : 'custom';
    return MoSelect<String>(
      key: const ValueKey('mo-net-mikan'),
      value: choice,
      semanticLabel: MoNetText.mikanRow,
      options: const [
        MoSelectOption('default', MoNetText.mikanDefault),
        MoSelectOption('mirror', MoMikanSettings.mirrorHost),
        MoSelectOption('custom', MoNetText.mikanCustom),
      ],
      onChanged: (v) => unawaited(_setMikanChoice(v)),
    );
  }

  Widget _siteSelect(MoReleaseSite s) => MoSelect<String>(
        key: ValueKey('mo-net-site-${s.id}'),
        value: (_siteCustom[s] ?? false) ? 'custom' : 'default',
        semanticLabel: s.label,
        options: [
          MoSelectOption('default', MoNetText.hostDefault(s.defaultHost)),
          const MoSelectOption('custom', MoNetText.mikanCustom),
        ],
        onChanged: (v) => unawaited(_setSiteChoice(s, v)),
      );

  Widget _siteCustomField(BuildContext context, MoReleaseSite s) {
    final ctl = _siteHost[s]!;
    final text = ctl.text.trim();
    final bad = text.isNotEmpty && text != 'https://' && MoMikanSettings.parse(text) == null;
    return Padding(
      key: ValueKey('mo-net-site-custom-${s.id}'),
      padding: const EdgeInsets.fromLTRB(MoSpace.s6, MoSpace.s5, MoSpace.s6, MoSpace.s6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        MoField(
          label: MoNetText.mikanAddress,
          error: bad ? MoNetText.needHttps : null,
          child: MoTextInput(
            key: ValueKey('mo-net-site-host-${s.id}'),
            controller: ctl,
            hint: 'https://${s.id}.example.net',
            error: bad,
            onChanged: (_) => _siteEdited(s),
          ),
        ),
        const SizedBox(height: MoSpace.s4),
        _caption(context, MoNetText.httpsOnly),
      ]),
    );
  }

  Widget _mikanCustomField(BuildContext context) {
    final text = _mikan.text.trim();
    final bad = text.isNotEmpty && text != 'https://' && MoMikanSettings.parse(text) == null;
    return Padding(
      key: const ValueKey('mo-net-mikan-custom'),
      padding: const EdgeInsets.fromLTRB(MoSpace.s6, MoSpace.s5, MoSpace.s6, MoSpace.s6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        MoField(
          label: MoNetText.mikanAddress,
          error: bad ? MoNetText.needHttps : null,
          child: MoTextInput(
            key: const ValueKey('mo-net-mikan-host'),
            controller: _mikan,
            hint: 'https://mikan.example.net',
            error: bad,
            onChanged: (_) => _mikanEdited(),
          ),
        ),
        const SizedBox(height: MoSpace.s4),
        _caption(context, MoNetText.httpsOnly),
      ]),
    );
  }

  Widget _testHeader(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: MoSpace.s8, bottom: MoSpace.s4),
        child: Row(children: [
          Expanded(child: Text(MoNetText.test, style: MoText.bodySm.copyWith(color: context.mo.textSecondary))),
          MoButton(
            key: const ValueKey('mo-net-test-all'),
            label: MoNetText.testAll,
            small: true,
            onTap: _targets.every(_running.contains) ? null : () => unawaited(_testAll()),
          ),
        ]),
      );

  Widget _testButton(MoProbeTarget t) => MoButton(
        key: ValueKey('mo-net-test-${t.name}'),
        label: MoNetText.testOne,
        kind: MoButtonKind.ghost,
        small: true,
        onTap: _running.contains(t) ? null : () => unawaited(_test(t)),
      );

  Widget _resultLine(BuildContext context, MoProbeTarget t) {
    final c = context.mo;
    if (_running.contains(t)) {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(width: 10, height: 10, child: CircularProgressIndicator(strokeWidth: 1.5, color: c.textTertiary)),
        const SizedBox(width: MoSpace.s3),
        Text(MoNetText.testing, style: MoText.bodySm.copyWith(color: c.textTertiary)),
      ]);
    }
    final r = _results[t];
    if (r == null) return const MoDotState(tone: MoDotTone.neutral, label: MoNetText.notTested, dot: false);
    final via = r.via == null ? '' : ' · 经代理 ${r.via}';
    switch (r.outcome) {
      case MoProbeOutcome.ok:
        final ms = r.elapsed?.inMilliseconds ?? 0;
        return MoDotState(
          key: ValueKey('mo-net-result-${t.name}'),
          tone: MoDotTone.success,
          label: '正常 · $ms ms${t == MoProbeTarget.feed || t == MoProbeTarget.moduo ? ' · ${r.host}' : ''}$via',
        );
      case MoProbeOutcome.httpError:
        return MoDotState(
          key: ValueKey('mo-net-result-${t.name}'),
          tone: MoDotTone.warning,
          label: '返回错误（${r.status}）',
        );
      case MoProbeOutcome.unreachable when t == MoProbeTarget.moduo && r.via == null:
        // 摩多服务每个地址都试过了。
        return MoDotState(key: ValueKey('mo-net-result-${t.name}'), tone: MoDotTone.danger, label: MoNetText.allFailedCount(r.tried));
      case MoProbeOutcome.unreachable:
      case MoProbeOutcome.proxy:
      case MoProbeOutcome.proxyDown:
        // 按走哪条路分三种写；原因有就写在冒号后面，笼统的不写。
        final reason = r.reason == null || r.reason == MoNetText.genericReason ? '' : '：${r.reason}';
        final text = switch (r.outcome) {
          MoProbeOutcome.proxyDown => MoNetText.proxyDown(r.via ?? ''),
          MoProbeOutcome.proxy => '连不上 ${r.host}${reason.isEmpty ? '：代理拒绝连接或认证失败' : reason}',
          _ when r.via != null => '连不上 ${r.host}$reason（经代理 ${r.via}）',
          _ => '连不上 ${r.host}$reason，可能需要代理',
        };
        return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          MoDotState(key: ValueKey('mo-net-result-${t.name}'), tone: MoDotTone.danger, label: text),
          if (t == MoProbeTarget.feed && r.outcome == MoProbeOutcome.unreachable)
            Text(MoNetText.otherDomain, style: MoText.caption.copyWith(color: c.textTertiary)),
        ]);
    }
  }

  Widget _testCard(BuildContext context) {
    final views = _feeds.feeds;
    final feedId = _currentFeedId;
    // 和下载页同一套名字：同名的后面加「（2）」（实机发现下拉里两项都叫「示例订阅源」）。
    final titles = moFeedTitles([for (final v in views) v.feed]);
    return MoSetCard(children: [
      MoStateRow(
        title: MoNetText.testFeed,
        state: views.isEmpty
            ? const MoDotState(tone: MoDotTone.neutral, label: MoNetText.noFeeds, dot: false)
            : _resultLine(context, MoProbeTarget.feed),
        trailing: views.isEmpty
            ? null
            : MoSetControls(children: [
                MoSelect<String>(
                  key: const ValueKey('mo-net-test-feed-pick'),
                  value: feedId!,
                  options: [
                    for (final v in views) MoSelectOption(v.feed.id, titles[v.feed.id] ?? v.feed.host),
                  ],
                  onChanged: (id) => setState(() {
                    _feedId = id;
                    _results.remove(MoProbeTarget.feed);
                  }),
                ),
                _testButton(MoProbeTarget.feed),
              ]),
      ),
      if (_net.sourceIsModuo)
        MoStateRow(
          key: const ValueKey('mo-net-test-row-moduo'),
          title: MoNetText.testModuo,
          state: _resultLine(context, MoProbeTarget.moduo),
          trailing: _testButton(MoProbeTarget.moduo),
        )
      else ...[
        MoStateRow(
          title: MoNetText.testApi,
          state: _resultLine(context, MoProbeTarget.bangumiApi),
          trailing: _testButton(MoProbeTarget.bangumiApi),
        ),
        MoStateRow(
          title: MoNetText.testImage,
          state: _resultLine(context, MoProbeTarget.bangumiImage),
          trailing: _testButton(MoProbeTarget.bangumiImage),
        ),
      ],
      // 版本来源：测的是设置里现在的地址；关掉的站不列。
      if (MoMikanSettings.enabled)
        MoStateRow(
          title: MoNetText.testMikan,
          state: _resultLine(context, MoProbeTarget.mikan),
          trailing: _testButton(MoProbeTarget.mikan),
        ),
      if (MoReleaseSiteSettings.enabled(MoReleaseSite.dmhy))
        MoStateRow(
          title: MoNetText.testDmhy,
          state: _resultLine(context, MoProbeTarget.dmhy),
          trailing: _testButton(MoProbeTarget.dmhy),
        ),
      if (MoReleaseSiteSettings.enabled(MoReleaseSite.acgrip))
        MoStateRow(
          title: MoNetText.testAcgrip,
          state: _resultLine(context, MoProbeTarget.acgrip),
          trailing: _testButton(MoProbeTarget.acgrip),
        ),
    ]);
  }
}
