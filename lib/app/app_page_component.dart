enum AppPageComponentType {
  homeFeed,
  playback,
  webdavBrowser,
  mediaLibrary,
  torrentTasks,
  account,
  externalPlayerConsole,

  /// 摩多的找番；外框换成 `MoDiscoverPage`，底座这里只占位。
  discover,
}

class AppPageComponent {
  const AppPageComponent({
    required this.id,
    required this.type,
  });

  final String id;
  final AppPageComponentType type;
}
