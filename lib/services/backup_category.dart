/// Data categories shared by full backup and incremental synchronization.
enum BackupCategory {
  preferences,
  mediaLibraries,
  watchHistory,
  episodeMatches,
  accounts,

  /// 摩多：片库记录（识别结果和人工改正，`lib/moduo/library/mo_library_records.dart`）。只进完整备份，不进增量同步
  /// （同步要按条合并，另做）。
  libraryRecords,
}

/// 增量同步（自动同步）用的类别：片库记录不在里面。
const Set<BackupCategory> backupSyncCategories = {
  BackupCategory.preferences,
  BackupCategory.mediaLibraries,
  BackupCategory.watchHistory,
  BackupCategory.episodeMatches,
  BackupCategory.accounts,
};
