import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/player/mo_native_video.dart';
import 'package:nipaplay/moduo/player/mo_player_opening.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_overlay.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_text.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/player_abstraction/player_factory.dart';
import 'package:nipaplay/utils/video_player_state.dart';
import 'package:provider/provider.dart';

/// 打开视频时的播放层：黑底，中间一个
/// 24 的转圈，下面一行「正在打开 文件名」（13，`player.textSecondary`）。超过
/// 10 秒加一句在等什么和「取消」。打不开时原地写原因，给「重试」和「返回」。
class MoPlayerOpeningView extends StatefulWidget {
  const MoPlayerOpeningView({
    super.key,
    required this.onCancel,
    required this.onRetry,
    this.opening,
  });

  /// 「取消」和「返回」：作废这次打开、回到进来之前的页面。
  final VoidCallback onCancel;

  /// 「重试」：再打开一次同一个视频。
  final VoidCallback onRetry;

  /// 测试时换掉；默认 [MoPlayerOpening.instance]。
  final MoPlayerOpening? opening;

  @override
  State<MoPlayerOpeningView> createState() => _MoPlayerOpeningViewState();
}

class _MoPlayerOpeningViewState extends State<MoPlayerOpeningView> {
  Timer? _ticker;
  final DateTime _shownAt = DateTime.now();

  MoPlayerOpening get _opening => widget.opening ?? MoPlayerOpening.instance;

  @override
  void initState() {
    super.initState();
    // mpv 接管时 1 秒内什么字都不出（快的时候不闪一下），要看得准一点，250 毫秒刷新一次。
    _ticker = Timer.periodic(
        Duration(milliseconds: PlayerFactory.mpvOwnsPlayback ? 250 : 1000),
        (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Duration get _elapsed =>
      DateTime.now().difference(_opening.startedAt ?? _shownAt);

  @override
  Widget build(BuildContext context) {
    final vs = context.watch<VideoPlayerState>();
    return ListenableBuilder(
      listenable: Listenable.merge([_opening, MoNativeVideo.revealPending]),
      builder: (context, _) {
        final path = _opening.item?.videoPath ?? vs.currentVideoPath;
        final elapsed = _elapsed;
        final revealing = MoNativeVideo.revealPending.value;
        final phase = moOpeningPhase(
          status: vs.status,
          hasVideo: vs.hasVideo && !revealing,
          pending: _opening.pending || revealing,
          pendingFailed: _opening.failure != null,
          hasPath: path != null,
          elapsed: elapsed,
        );
        final name = moOpeningDisplayName(path);
        final owns = PlayerFactory.mpvOwnsPlayback;
        final body = Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: MoSpace.s8),
              child: phase == MoOpeningPhase.failed
                  ? _failed(
                      name,
                      moOpeningErrorText(
                        failure: _opening.failure,
                        playerError: vs.error,
                        statusMessages: vs.statusMessages,
                        path: path,
                        stalled: vs.status != PlayerStatus.error &&
                            _opening.failure == null,
                      ),
                      canRetry: path != null,
                    )
                  : owns && elapsed < moOwnsOpeningQuiet
                      ? const SizedBox.shrink(
                          key: ValueKey('mo-player-opening-quiet'))
                      : _opening_(
                          name,
                          // mpv 接管时超过 1 秒就给「在等什么」和取消
                          slow: elapsed >=
                              (owns
                                  ? moOwnsOpeningQuiet
                                  : moOpeningSlowThreshold),
                          hint: moOpeningWaitHint(
                            statusMessages: vs.statusMessages,
                            path: path,
                          ),
                        ),
            ),
          ),
        );
        // 切集时也是黑底（不垫上一集的最后一帧）
        return ColoredBox(color: MoPlayerColors.canvas, child: body);
      },
    );
  }

  Widget _opening_(String name, {required bool slow, required String hint}) {
    return Column(
      key: const ValueKey('mo-player-opening'),
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: MoPlayerColors.text,
          ),
        ),
        const SizedBox(height: MoSpace.s6),
        Text(
          name.isEmpty ? MoPlayerText.opening : '${MoPlayerText.opening} $name',
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: MoText.bodySm.copyWith(color: MoPlayerColors.textSecondary),
        ),
        if (slow) ...[
          const SizedBox(height: MoSpace.s3),
          Text(
            hint,
            key: const ValueKey('mo-player-opening-hint'),
            textAlign: TextAlign.center,
            style: MoText.caption.copyWith(color: MoPlayerColors.textTertiary),
          ),
          const SizedBox(height: MoSpace.s6),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              MoPCardButton(
                key: const ValueKey('mo-player-opening-cancel'),
                label: MoPlayerText.cancel,
                onTap: widget.onCancel,
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _failed(String name, String reason, {required bool canRetry}) {
    return Column(
      key: const ValueKey('mo-player-open-failed'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          name.isEmpty
              ? MoPlayerText.openFailed
              : '${MoPlayerText.openFailed} $name',
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: MoText.body.copyWith(color: MoPlayerColors.text),
        ),
        const SizedBox(height: MoSpace.s3),
        Text(
          reason,
          textAlign: TextAlign.center,
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          style: MoText.bodySm.copyWith(color: MoPlayerColors.textSecondary),
        ),
        const SizedBox(height: MoSpace.s6),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (canRetry) ...[
              MoPCardButton(
                key: const ValueKey('mo-player-open-retry'),
                label: MoPlayerText.retry,
                primary: true,
                onTap: widget.onRetry,
              ),
              const SizedBox(width: MoSpace.s3),
            ],
            MoPCardButton(
              key: const ValueKey('mo-player-open-back'),
              label: MoPlayerText.back,
              onTap: widget.onCancel,
            ),
          ],
        ),
      ],
    );
  }
}
