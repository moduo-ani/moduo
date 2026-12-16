import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nipaplay/app/app_page_ids.dart';
import 'package:nipaplay/media_library/adaptive_add_media_flow.dart';
import 'package:nipaplay/moduo/library/mo_folder_index.dart';
import 'package:nipaplay/moduo/library/mo_library_scope.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

abstract final class MoAddSourceText {
  /// 加了本机文件夹。
  static String added(String name) => '已添加 $name，正在扫描';
}

/// 添加来源的弹窗（媒体库「+」、首页、设置 › 媒体来源都用这一个）。和底座的是同一个弹窗；
/// 本机文件夹由摩多自己处理：记进来源列表、整个文件夹算进扫描范围、马上扫，不用再去勾选、
/// 再点扫描，也不走底座的扫描。新加的 WebDAV 连接也马上扫一次（整个连接就是扫描范围）；SMB 要先
/// 勾目录，不扫。
Future<AdaptiveAddMediaResult?> moShowAddSource(BuildContext context, {MoLibraryScope? scope}) async {
  final s = scope ?? MoLibraryScope();
  final before = await moWebdavKeys(s);
  if (!context.mounted) return null;
  final result = await showAdaptiveAddMediaFlow(
    context,
    onLocalFolder: (ctx, directory) async {
      await s.addLocalFolder(directory);
      if (ctx.mounted) BlurSnackBar.show(ctx, MoAddSourceText.added(p.basename(directory)));
      return const AdaptiveAddMediaResult(sectionId: MediaLibrarySectionIds.localManagement);
    },
  );
  if (result != null && result.connectionsChanged && result.sectionId == MediaLibrarySectionIds.webdavManagement) {
    final added = await moScanAddedConnections(s, before);
    if (added.isNotEmpty && context.mounted) BlurSnackBar.show(context, MoAddSourceText.added(moSourceDisplayName(added.first)));
  }
  return result;
}

/// 现在已有的 WebDAV 连接（来源的键）。
Future<Set<String>> moWebdavKeys(MoLibraryScope scope) async {
  try {
    return {for (final s in await scope.sources()) if (s.kind == MoSourceKind.webdav) s.key};
  } catch (_) {
    return {};
  }
}

/// 比 [before] 多出来的 WebDAV 连接各扫一次（不等扫完），返回是哪几个。
Future<List<MoSourceRef>> moScanAddedConnections(MoLibraryScope scope, Set<String> before) async {
  List<MoSourceRef> now;
  try {
    now = await scope.sources();
  } catch (_) {
    return const [];
  }
  final added = [for (final s in now) if (s.kind == MoSourceKind.webdav && !before.contains(s.key)) s];
  for (final a in added) {
    unawaited(scope.scanNow(only: a));
  }
  return added;
}

/// 新装的下载器的默认保存位置（Moduo.exe 旁边的 dkp\anime）算进媒体库的扫描范围：在媒体来源里照常
/// 显示、能取消、能移除；只加一次，取消或移除以后不再自动加回来。里面还是空的，不扫。
const String moDefaultSaveDirAddedKey = 'moduo_default_save_dir_added';

Future<void> moAddDefaultSaveDirToLibrary(String dir, {MoLibraryScope? scope}) async {
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getBool(moDefaultSaveDirAddedKey) ?? false) return;
  await prefs.setBool(moDefaultSaveDirAddedKey, true);
  await (scope ?? MoLibraryScope()).addLocalFolder(dir, scan: false);
}
