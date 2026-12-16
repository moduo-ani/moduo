import 'package:flutter/widgets.dart';
import 'package:nipaplay/l10n/l10n.dart';
import 'package:nipaplay/models/playable_item.dart';
import 'package:nipaplay/models/watch_history_model.dart';
import 'package:nipaplay/moduo/player/mo_media_title.dart';
import 'package:nipaplay/services/file_picker_service.dart';
import 'package:nipaplay/services/playback_service.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:path/path.dart' as path;

/// `Ctrl O`、首页的「打开文件」：选一个视频文件直接播放。
Future<void> moPickAndPlayVideoFile(BuildContext context) async {
  try {
    final filePath = await FilePickerService().pickVideoFile();
    if (filePath == null || !context.mounted) return;
    await moPlayVideoPath(filePath);
  } catch (e) {
    debugPrint('[MoShell] 打开文件失败: $e');
    if (context.mounted) {
      BlurSnackBar.show(context, context.l10n.moduoOpenFileFailed('$e'));
    }
  }
}

/// 播放一个本机视频（打开文件、拖进窗口）。流程和底座的全局「上传视频」入口
/// 一致（`lib/main.dart` 的 `_showGlobalUploadDialog`）：有观看记录就接着记录播。
Future<bool> moPlayVideoPath(String filePath) async {
  final historyItem = await WatchHistoryManager.getHistoryItem(filePath) ??
      WatchHistoryItem(
        filePath: filePath,
        animeName: path.basenameWithoutExtension(filePath),
        watchProgress: 0,
        lastPosition: 0,
        duration: 0,
        lastWatchTime: DateTime.now(),
      );
  return PlaybackService().play(
    PlayableItem(
      videoPath: filePath,
      title: historyItem.animeName,
      historyItem: historyItem,
    ),
  );
}

/// 打开链接：http 或 https 的视频直链。不合法返回 null。
Uri? moParseVideoLink(String input) {
  final uri = Uri.tryParse(input.trim());
  if (uri == null ||
      !(uri.scheme == 'http' || uri.scheme == 'https') ||
      uri.host.isEmpty) {
    return null;
  }
  return uri;
}

/// 播放一个链接（首页的「打开链接」）。有观看记录就接着记录播。
Future<bool> moPlayVideoLink(String url) async {
  final historyItem = await WatchHistoryManager.getHistoryItem(url);
  return PlaybackService().play(
    PlayableItem(
      videoPath: url,
      title: historyItem?.animeName ?? moTitleFromMediaPath(url),
      historyItem: historyItem,
    ),
  );
}
