import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_overlay.dart';
import 'package:nipaplay/moduo/shell/mo_mini_player.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';

/// 没有视频时的播放层（没有视频时点圆也能进播放层）。黑底，正中一句「没有正在播放的视频」，下面
/// 主按钮「打开文件」（和 `Ctrl O` 一样）、次级「打开链接」。左上角的返回在外框的标题条上。
class MoPlayerEmptyView extends StatelessWidget {
  const MoPlayerEmptyView({super.key, required this.onOpenFile, this.onOpenLink});

  final VoidCallback onOpenFile;

  /// 为 null 时不放「打开链接」。
  final VoidCallback? onOpenLink;

  @override
  Widget build(BuildContext context) {
    final link = onOpenLink;
    return ColoredBox(
      key: const ValueKey('mo-player-empty'),
      color: MoPlayerColors.canvas,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              MoMiniText.noVideo,
              textAlign: TextAlign.center,
              style: MoText.body.copyWith(color: MoPlayerColors.textSecondary),
            ),
            const SizedBox(height: MoSpace.s6),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                MoPCardButton(
                  key: const ValueKey('mo-player-empty-open-file'),
                  label: MoMiniText.openFile,
                  primary: true,
                  onTap: onOpenFile,
                ),
                if (link != null) ...[
                  const SizedBox(width: MoSpace.s3),
                  MoPCardButton(
                    key: const ValueKey('mo-player-empty-open-link'),
                    label: MoMiniText.openLink,
                    onTap: link,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
