import 'package:flutter/widgets.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/library/mo_folder_index.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';

/// 移除本机文件夹的确认。
abstract final class MoRemoveFolderText {
  static const remove = '移除';
  static String title(String name) => '移除 $name？';
  static const body = '只从媒体库移除，文件不会删除';
  static const saveDirTitle = '移除下载保存位置？';
  static const saveDirBody = '新下载的番存在这里，移除后不会再自动进媒体库。';
}

/// 下载的保存位置在这个本机文件夹里（或就是它）。[savePath] 是测试注入，默认读下载设置。
Future<bool> moHoldsSaveDir(MoSourceRef source, {Future<String> Function()? savePath}) async {
  if (source.kind != MoSourceKind.local) return false;
  String save;
  try {
    save = await (savePath ?? () => MoDownloadsSettings().savePath())();
  } catch (_) {
    return false;
  }
  if (save.trim().isEmpty) return false;
  final folder = MoPathMapping.norm(source.id);
  final path = MoPathMapping.norm(save);
  return path == folder || path.startsWith('$folder/');
}

/// 移除前问一句：是下载的保存位置时用那一句；不是时 [always] 为 true 才问（来源那一块的「移除」，设置里「选择目录」的
/// 「移除」照旧不问）。返回要不要移除。
Future<bool> moConfirmRemoveFolder(BuildContext context, MoSourceRef source,
    {bool always = true, Future<String> Function()? savePath}) async {
  final saveDir = await moHoldsSaveDir(source, savePath: savePath);
  if (!saveDir && !always) return true;
  if (!context.mounted) return false;
  return moConfirm(
    context,
    title: saveDir ? MoRemoveFolderText.saveDirTitle : MoRemoveFolderText.title(moSourceDisplayName(source)),
    body: saveDir ? MoRemoveFolderText.saveDirBody : MoRemoveFolderText.body,
    confirmLabel: MoRemoveFolderText.remove,
  );
}
