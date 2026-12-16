import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/home/mo_home_view.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/services/scan_service.dart';
import 'package:nipaplay/settings/unified_settings_entries.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 扫描中的横幅、扫描范围的横幅（从首页挪到媒体库：番剧看法在概览的页头下面）。写法不变。
///
/// - 扫描中：跟着 [MoLibraryScanner] 的进度变，有「取消」；
/// - 扫描范围：一个扫描目录都没选、也没关过时出；只有 WebDAV 来源时写「来源还没有扫描」加「去扫描」。
///   选过目录或点了关闭就记下来，以后不再出。只读本机的设置和数据库，不连服务器。
class MoLibraryBanners extends StatefulWidget {
  const MoLibraryBanners({super.key, this.scanner, this.hasRoots, this.onlyWebDav});

  final MoLibraryScanner? scanner;

  /// 测试注入：有没有勾过扫描目录、来源是不是只有 WebDAV。
  final Future<bool> Function()? hasRoots;
  final Future<bool> Function()? onlyWebDav;

  /// 以前首页用的键，挪过来照旧用（关过的不再出）。
  static const String scopeBannerDoneKey = 'moduo_home_scope_banner_done';

  @override
  State<MoLibraryBanners> createState() => _MoLibraryBannersState();
}

class _MoLibraryBannersState extends State<MoLibraryBanners> {
  MoLibraryScanner get _scanner => widget.scanner ?? MoLibraryScanner.instance;
  bool _scope = false;
  bool _scopeScan = false;

  @override
  void initState() {
    super.initState();
    _scanner.addListener(_changed);
    unawaited(_checkScope());
  }

  @override
  void dispose() {
    _scanner.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
    if (!_scanner.isScanning && _scope) unawaited(_checkScope());
  }

  Future<bool> _hasRoots() async {
    final f = widget.hasRoots;
    if (f != null) return f();
    return (await MoLibraryStore.instance()).hasRoots();
  }

  Future<bool> _onlyWebDav() async {
    final f = widget.onlyWebDav;
    if (f != null) return f();
    List<String> local = const [];
    try {
      local = List<String>.from(context.read<ScanService>().scannedFolders);
    } catch (_) {}
    final sources = await MoLibrarySources.available(localFolders: local);
    return sources.isNotEmpty && sources.every((s) => s.kind == MoSourceKind.webdav);
  }

  Future<void> _checkScope() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(MoLibraryBanners.scopeBannerDoneKey) ?? false) {
        if (_scope && mounted) setState(() => _scope = false);
        return;
      }
      if (await _hasRoots()) {
        await prefs.setBool(MoLibraryBanners.scopeBannerDoneKey, true);
        if (_scope && mounted) setState(() => _scope = false);
        return;
      }
      final scan = await _onlyWebDav();
      if (mounted) {
        setState(() {
          _scope = true;
          _scopeScan = scan;
        });
      }
    } catch (_) {}
  }

  void _dismiss() {
    setState(() => _scope = false);
    unawaited(SharedPreferences.getInstance().then((p) => p.setBool(MoLibraryBanners.scopeBannerDoneKey, true)).catchError((_) => false));
  }

  @override
  Widget build(BuildContext context) {
    // 只有用户点的、下完入库的扫描显示进度；后台检查安安静静地跑（缺陷「扫描反复」）。
    final scanning = _scanner.isForegroundScanning;
    final children = <Widget>[
      if (scanning)
        MoHomeScanBanner(progress: _scanner.progress, cancelling: _scanner.cancelRequested, onCancel: _scanner.cancel)
      else if (_scope)
        MoHomeScopeBanner(
          scan: _scopeScan,
          onPick: () => MoSettingsRouter.open(UnifiedSettingEntryIds.remoteMediaLibrary),
          onClose: _dismiss,
        ),
    ];
    if (children.isEmpty) return const SizedBox.shrink();
    return Padding(
      key: const ValueKey('mo-lib-banners'),
      padding: const EdgeInsets.only(top: MoSpace.s6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }
}
