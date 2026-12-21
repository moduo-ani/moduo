part of video_player_state;

extension VideoPlayerStateMetadata on VideoPlayerState {
  // 添加setter方法以支持手动匹配后立即更新标题
  void setAnimeTitle(String? title) {
    _animeTitle = title;
    _notifyListeners();

    // 立即更新历史记录，确保历史记录卡片显示正确的动画名称
    _updateHistoryWithNewTitles();
  }

  void setEpisodeTitle(String? title) {
    _episodeTitle = title;
    _notifyListeners();

    // 立即更新历史记录，确保历史记录卡片显示正确的动画名称
    _updateHistoryWithNewTitles();
  }

  Future<void> _removeHistoryEntry(String filePath) async {
    try {
      final watchHistoryProvider = _resolveWatchHistoryProvider();
      if (watchHistoryProvider != null) {
        await watchHistoryProvider.removeHistory(filePath);
      } else {
        await WatchHistoryManager.removeHistory(filePath);
      }
    } catch (e) {
      debugPrint('删除历史记录时出错 ($filePath): $e');
    }
  }

  /// 使用新的标题更新历史记录
  Future<void> _updateHistoryWithNewTitles() async {
    final targetVideoPath = _currentVideoPath;
    if (targetVideoPath == null) return;
    final targetGeneration = _playbackGeneration;
    final targetAnimeTitle = _animeTitle;
    final targetEpisodeTitle = _episodeTitle;
    final targetEpisodeId = _episodeId;
    final targetAnimeId = _animeId;
    bool canContinue() =>
        !_isDisposed &&
        _currentVideoPath == targetVideoPath &&
        _playbackGeneration == targetGeneration;

    // 只有当两个标题都有值时才更新
    if (targetAnimeTitle == null || targetAnimeTitle.isEmpty) return;

    try {
      debugPrint(
          '[VideoPlayerState] 使用新标题更新历史记录: $targetAnimeTitle - $targetEpisodeTitle');

      // 获取现有历史记录
      final existingHistory = await WatchHistoryDatabase.instance
          .getHistoryByFilePath(targetVideoPath);
      if (!canContinue()) return;
      if (existingHistory == null) {
        debugPrint('[VideoPlayerState] 未找到现有历史记录，跳过更新');
        return;
      }

      // 创建更新后的历史记录
      final updatedHistory = WatchHistoryItem(
        filePath: existingHistory.filePath,
        animeName: targetAnimeTitle,
        episodeTitle: targetEpisodeTitle ?? existingHistory.episodeTitle,
        episodeId: targetEpisodeId ?? existingHistory.episodeId,
        animeId: targetAnimeId ?? existingHistory.animeId,
        watchProgress: existingHistory.watchProgress,
        lastPosition: existingHistory.lastPosition,
        duration: existingHistory.duration,
        lastWatchTime: DateTime.now(),
        thumbnailPath: existingHistory.thumbnailPath,
        isFromScan: existingHistory.isFromScan,
      );

      // 保存更新后的记录
      if (!canContinue()) return;
      await WatchHistoryDatabase.instance
          .insertOrUpdateWatchHistory(updatedHistory);
      if (!canContinue()) return;

      debugPrint(
          '[VideoPlayerState] 成功更新历史记录: ${updatedHistory.animeName} - ${updatedHistory.episodeTitle}');

      // 通知UI刷新历史记录
      _resolveWatchHistoryProvider()?.refresh();
    } catch (e) {
      debugPrint('[VideoPlayerState] 更新历史记录时出错: $e');
    }
  }

  Future<void> _recognizeVideo(
    String videoPath, {
    String? probePath,
  }) async {
    if (videoPath.isEmpty || _isDisposed || _currentVideoPath != videoPath) {
      return;
    }
    final targetGeneration = _playbackGeneration;
    bool canContinue() =>
        !_isDisposed &&
        _currentVideoPath == videoPath &&
        _playbackGeneration == targetGeneration;

    // 每次识别新视频时重置自动弹幕偏移
    _setAutoDanmakuOffset(0.0);

    try {
      if (!canContinue()) return;
      // 对于自定义媒体（animeId为负数），禁用自动匹配弹幕和手动匹配弹幕
      if (_animeId != null && _animeId! < 0) {
        _danmakuList = [];
        _danmakuListVersion++;
        _danmakuTracks.clear();
        _danmakuTrackEnabled.clear();
        _setStatus(PlayerStatus.recognizing, message: '自定义媒体，跳过弹幕匹配');
        return;
      }

      // 在线识别和取弹幕不由底座的弹弹play 客户端做（它在摩多里没有服务器）。
      debugPrint('[弹幕自动匹配] 未配置弹幕服务，跳过在线匹配');
      _addStatusMessage('未配置弹幕服务，已跳过在线弹幕');
    } catch (e) {
      if (!canContinue()) return;
      //debugPrint('识别视频或加载弹幕时发生严重错误: $e\n$s');
      rethrow;
    }
  }

  // 计算文件前16MB数据的MD5哈希值
  Future<String> _calculateFileHash(String filePath) async {
    if (kIsWeb) {
      // 在Web平台上，我们没有直接的文件访问权限，所以返回一个基于路径的哈希值
      return md5.convert(utf8.encode(filePath)).toString();
    }
    if (filePath.startsWith('http://') ||
        filePath.startsWith('https://') ||
        MoPeerPaths.isPeerPath(filePath) ||
        MediaSourceUtils.isContentUri(filePath) ||
        filePath.startsWith('jellyfin://') ||
        filePath.startsWith('emby://')) {
      return md5.convert(utf8.encode(filePath)).toString();
    }
    try {
      final file = File(filePath);
      if (!file.existsSync()) {
        throw Exception('文件不存在: $filePath');
      }

      const int maxBytes = 16 * 1024 * 1024; // 16MB
      final bytes =
          await file.openRead(0, maxBytes).expand((chunk) => chunk).toList();
      return md5.convert(bytes).toString();
    } catch (e) {
      //debugPrint('计算文件哈希值失败: $e');
      // 返回一个基于文件名的备用哈希值
      return md5.convert(utf8.encode(filePath)).toString();
    }
  }

  // 添加缩略图更新监听器
  void addThumbnailUpdateListener(VoidCallback listener) {
    if (!_thumbnailUpdateListeners.contains(listener)) {
      _thumbnailUpdateListeners.add(listener);
    }
  }

  // 移除缩略图更新监听器
  void removeThumbnailUpdateListener(VoidCallback listener) {
    _thumbnailUpdateListeners.remove(listener);
  }

  // 通知所有缩略图更新监听器
  void _notifyThumbnailUpdateListeners() {
    for (final listener in _thumbnailUpdateListeners) {
      try {
        listener();
      } catch (e) {
        //debugPrint('缩略图更新监听器执行错误: $e');
      }
    }
  }

  // 立即更新观看记录中的缩略图
  Future<void> _updateWatchHistoryWithNewThumbnail(String thumbnailPath) async {
    if (_currentVideoPath == null) return;

    try {
      // 获取当前播放记录
      WatchHistoryItem? existingHistory;

      final watchHistoryProvider = _resolveWatchHistoryProvider();
      if (watchHistoryProvider != null) {
        existingHistory =
            await watchHistoryProvider.getHistoryItem(_currentVideoPath!);
      } else {
        existingHistory = await WatchHistoryDatabase.instance
            .getHistoryByFilePath(_currentVideoPath!);
      }

      if (existingHistory != null) {
        // 仅更新缩略图和时间戳，保留其他所有字段
        final updatedHistory = WatchHistoryItem(
          filePath: existingHistory.filePath,
          animeName: existingHistory.animeName,
          episodeTitle: existingHistory.episodeTitle,
          episodeId:
              _episodeId ?? existingHistory.episodeId, // 优先使用存储的 episodeId
          animeId: _animeId ?? existingHistory.animeId, // 优先使用存储的 animeId
          watchProgress: _progress, // 更新当前进度
          lastPosition: _position.inMilliseconds, // 更新当前位置
          duration: _duration.inMilliseconds,
          lastWatchTime: DateTime.now(),
          thumbnailPath: thumbnailPath,
          isFromScan: existingHistory.isFromScan,
        );

        // 保存更新后的记录
        if (watchHistoryProvider != null) {
          await watchHistoryProvider.addOrUpdateHistory(updatedHistory);
        } else {
          await WatchHistoryDatabase.instance
              .insertOrUpdateWatchHistory(updatedHistory);
        }

        debugPrint('观看记录缩略图已更新: $thumbnailPath');

        // 通知缩略图已更新，需要刷新UI
        _notifyThumbnailUpdateListeners();

        // 尝试刷新已显示的缩略图
        _triggerImageCacheRefresh(thumbnailPath);

        if (SharedRemoteHistoryHelper.isSharedRemoteStreamPath(
            _currentVideoPath!)) {
          unawaited(
            SharedRemotePlaybackSyncService.instance.syncThumbnail(
              videoUrl: _currentVideoPath!,
              thumbnailPath: thumbnailPath,
              clientUpdatedAt: DateTime.now(),
            ),
          );
        }
      }
    } catch (e) {
      // 添加 stackTrace
      //debugPrint('更新观看记录缩略图时出错: $e\n$s'); // 打印堆栈信息
    }
  }
}
