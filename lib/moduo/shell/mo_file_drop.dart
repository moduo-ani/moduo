import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/home/mo_home_text.dart';
import 'package:nipaplay/moduo/player/mo_media_title.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';

/// 把文件拖进窗口。
///
/// 底座在 `lib/main.dart` 里给整个窗口包了一层 `DropTarget`，拖进来时盖一层
/// 旧样式的提示、松开时播放第一个文件。摩多外框在的时候由这里接手：
/// main.dart 把拖动状态写进 [dragging]、松开时先问 [handleDrop]，外框注册了
/// 处理函数就不再走底座那条路，旧的提示层也不显示。
abstract final class MoFileDrop {
  static final ValueNotifier<bool> dragging = ValueNotifier<bool>(false);
  static void Function(List<String> paths)? _handler;

  /// 外框注册了处理函数（底座的旧提示层不要再出现）。
  static bool get claimed => _handler != null;

  static void register(void Function(List<String> paths) handler) {
    _handler = handler;
  }

  static void unregister(void Function(List<String> paths) handler) {
    // 方法的 tear-off 每次取都是新对象，用 == 比较。
    if (_handler == handler) _handler = null;
  }

  /// main.dart 在松开时调用。外框接手了返回 true。
  static bool handleDrop(List<String> paths) {
    dragging.value = false;
    final handler = _handler;
    if (handler == null) return false;
    handler(paths);
    return true;
  }

  /// 拖进来的东西里第一个视频文件；一个都没有返回 null。
  static String? firstVideo(List<String> paths) {
    for (final p in paths) {
      if (moIsVideoPath(p)) return p;
    }
    return null;
  }
  /// 拖进来的东西该怎么办（播放本机文件就是拖进窗口或播放层）：
  /// - 有视频文件：播放第一个（哪个页面、播放层里都一样；正在放别的视频时换成它）。
  /// - 没有视频、有视频开着：字幕文件照字幕菜单「加载字幕文件」的规矩挂上，弹幕文件（XML、JSON）照弹幕页「载入弹幕文件」
  ///   的规矩加一条轨道。
  /// - 别的都不处理。
  static MoDrop classify(List<String> paths, {required bool hasVideo}) {
    final video = firstVideo(paths);
    if (video != null) return MoDrop(MoDropKind.video, video);
    if (hasVideo) {
      for (final p in paths) {
        final ext = _ext(p);
        if (_subtitleExtensions.contains(ext)) return MoDrop(MoDropKind.subtitle, p);
      }
      for (final p in paths) {
        if (_danmakuExtensions.contains(_ext(p))) return MoDrop(MoDropKind.danmaku, p);
      }
    }
    return const MoDrop(MoDropKind.none, null);
  }

  static String _ext(String path) {
    final name = path.replaceAll(r'\', '/').split('/').last;
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot).toLowerCase();
  }

  /// 字幕菜单「加载字幕文件」认的那几种（和 `supportedSubtitleExtensions` 一样）。
  static const Set<String> _subtitleExtensions = {'.ass', '.ssa', '.srt', '.sub', '.sup', '.idx'};

  /// 弹幕页「载入弹幕文件」认的两种。
  static const Set<String> _danmakuExtensions = {'.xml', '.json'};
}

enum MoDropKind { video, subtitle, danmaku, none }

/// 拖进来的东西归成哪一种、用哪个文件。
@immutable
class MoDrop {
  const MoDrop(this.kind, this.path);
  final MoDropKind kind;
  final String? path;

  @override
  bool operator ==(Object other) => other is MoDrop && other.kind == kind && other.path == path;

  @override
  int get hashCode => Object.hash(kind, path);

  @override
  String toString() => 'MoDrop($kind, $path)';
}

/// 拖动时盖在画布上的一层（`.drop-overlay`）：离画布边 12，2px 青色虚线框，
/// 88% 不透明的画布底色，中间一个 48 的图标和一句话。
class MoDropOverlay extends StatelessWidget {
  const MoDropOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return IgnorePointer(
      child: Padding(
        padding: const EdgeInsets.all(MoSpace.s5),
        child: MoDashedBorder(
          color: c.accentDefault,
          radius: MoRadius.xl,
          strokeWidth: 2,
          dash: 8,
          gap: 6,
          child: Container(
            decoration: BoxDecoration(
              color: c.surfaceCanvas.withValues(alpha: 0.88),
              borderRadius: BorderRadius.circular(MoRadius.xl),
            ),
            alignment: Alignment.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.file_download_outlined,
                  size: MoSize.icon.empty,
                  color: c.accentText,
                ),
                const SizedBox(height: MoSpace.s4),
                Text(
                  MoHomeText.dropTitle,
                  textAlign: TextAlign.center,
                  style: MoText.title.copyWith(
                    color: c.textPrimary,
                    fontWeight: MoFont.bold,
                  ),
                ),
                const SizedBox(height: MoSpace.s4),
                Text(
                  MoHomeText.dropBody,
                  textAlign: TextAlign.center,
                  style: MoText.bodySm.copyWith(color: c.textSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
