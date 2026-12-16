import 'dart:io';

import 'package:nipaplay/moduo/media/mo_subtitle_match.dart';
import 'package:nipaplay/moduo/player/mo_media_title.dart';
import 'package:nipaplay/utils/subtitle_file_utils.dart';
import 'package:path/path.dart' as p;

/// 本机视频旁边能找到的外挂字幕。
class MoLocalSubtitleScan {
  const MoLocalSubtitleScan({
    required this.subtitleFiles,
    required this.folderVideoNames,
  });

  /// 同目录和字幕子文件夹（`Subs`、`字幕`、和视频同名的文件夹……）里的字幕文件。
  final List<File> subtitleFiles;

  /// 视频所在文件夹里所有视频的文件名（包括它自己）。
  final List<String> folderVideoNames;

  /// 底座按名字 / 集数没认下的字幕里，按摩多的补充规则算候选的那些（路径）。
  Set<String> extraMatches(String videoPath) {
    final videoName = p.basename(videoPath);
    final videoStem = p.basenameWithoutExtension(videoPath);
    return <String>{
      for (final file in subtitleFiles)
        if (!subtitleMatchesVideo(
                videoStem, p.basenameWithoutExtension(file.path)) &&
            moExtraSubtitleMatch(
              videoFileName: videoName,
              subtitleFileName: p.basename(file.path),
              folderVideoNames: folderVideoNames,
            ))
          file.path,
    };
  }
}

/// 扫描 [videoPath] 所在文件夹。读不到时返回空结果。
MoLocalSubtitleScan moScanLocalSubtitles(String videoPath) {
  final subtitleExtensions = subtitleExtensionMatchScore.keys.toSet();
  final videoName = p.basename(videoPath);
  final subtitles = <File>[];
  final videos = <String>[];
  bool isSubtitle(File file) =>
      subtitleExtensions.contains(p.extension(file.path).toLowerCase()) &&
      isVobSubPairComplete(file.path);
  try {
    final dir = File(videoPath).parent;
    for (final entity in dir.listSync()) {
      if (entity is File) {
        if (isSubtitle(entity)) {
          subtitles.add(entity);
        } else if (moIsVideoPath(entity.path)) {
          videos.add(p.basename(entity.path));
        }
      } else if (entity is Directory &&
          moIsSubtitleSubfolder(p.basename(entity.path), videoName)) {
        try {
          for (final child in entity.listSync()) {
            if (child is File && isSubtitle(child)) subtitles.add(child);
          }
        } on FileSystemException {
          // 子文件夹读不到就算了。
        }
      }
    }
  } on FileSystemException {
    return const MoLocalSubtitleScan(subtitleFiles: [], folderVideoNames: []);
  }
  if (!videos.any((v) => v.toLowerCase() == videoName.toLowerCase())) {
    videos.add(videoName);
  }
  return MoLocalSubtitleScan(subtitleFiles: subtitles, folderVideoNames: videos);
}
