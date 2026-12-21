// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Moduo';

  @override
  String get tabHome => 'Home';

  @override
  String get tabVideoPlay => 'Video Player';

  @override
  String get tabMediaLibrary => 'Media Library';

  @override
  String get tabTorrentDownload => 'Downloader';

  @override
  String get tabAccount => 'Account';

  @override
  String get tabDanmakuConsole => 'Danmaku Console';

  @override
  String get externalPlayerConsoleTitle => 'External Player Danmaku Console';

  @override
  String get externalPlayerConsoleEmptyTitle => 'No external player is running';

  @override
  String get externalPlayerConsoleEmptyDescription =>
      'Start playback with an external player to see its session and controls here.';

  @override
  String get externalPlayerConsoleAnime => 'Anime';

  @override
  String get externalPlayerConsoleEpisode => 'Episode';

  @override
  String get externalPlayerConsoleEpisodeId => 'Episode ID';

  @override
  String get externalPlayerConsoleProcessId => 'Player PID';

  @override
  String get externalPlayerConsoleMediaPath => 'Media path';

  @override
  String get externalPlayerConsoleUnknownAnime => 'Unknown anime';

  @override
  String get externalPlayerConsoleUnknownEpisode => 'Unknown episode';

  @override
  String get externalPlayerConsoleProgress => 'Playback progress';

  @override
  String get externalPlayerConsoleProgressUnsupported =>
      'This player does not support progress synchronization.';

  @override
  String get externalPlayerConsoleProgressLoading =>
      'Reading playback progress…';

  @override
  String get externalPlayerConsoleTimestampLabel => 'Exact timestamp';

  @override
  String get externalPlayerConsoleTimestampHint => 'HH:MM:SS / MM:SS / seconds';

  @override
  String get externalPlayerConsoleTimestampInvalid => 'Enter a valid timestamp';

  @override
  String get externalPlayerConsoleTimestampSeek => 'Jump';

  @override
  String get externalPlayerConsoleDanmakuList => 'Danmaku list';

  @override
  String externalPlayerConsoleDanmakuStats(int total, int active) {
    return '$total total · $active on screen';
  }

  @override
  String get externalPlayerConsoleDanmakuEmpty =>
      'No danmaku was loaded for this playback session.';

  @override
  String get externalPlayerConsoleDanmakuUnknownSender => 'Unknown';

  @override
  String get externalPlayerConsoleDanmakuSender => 'Sender';

  @override
  String get externalPlayerConsoleDanmakuTypeScroll => 'Scroll';

  @override
  String get externalPlayerConsoleDanmakuTypeTop => 'Top';

  @override
  String get externalPlayerConsoleDanmakuTypeBottom => 'Bottom';

  @override
  String get externalPlayerConsoleDanmakuActive => 'On screen';

  @override
  String get externalPlayerConsoleDanmakuFollowEnabled => 'Following playback';

  @override
  String get externalPlayerConsoleDanmakuFollowDisabled => 'Auto-follow paused';

  @override
  String get externalPlayerConsoleDanmakuKeywordFilter => 'Danmaku block rules';

  @override
  String get externalPlayerConsoleDanmakuKeywordHint => 'Enter rule content';

  @override
  String get externalPlayerConsoleDanmakuKeywordAdd => 'Add';

  @override
  String get externalPlayerConsoleDanmakuBlocked => 'Blocked';

  @override
  String get externalPlayerConsoleDanmakuBlockModeKeyword => 'Keyword';

  @override
  String get externalPlayerConsoleDanmakuBlockModeRegex => 'Regular expression';

  @override
  String get externalPlayerConsoleDanmakuBlockModeSender => 'Sender ID';

  @override
  String get externalPlayerConsoleDanmakuBlockInvalid =>
      'Enter a valid, non-duplicate rule';

  @override
  String get externalPlayerConsoleDanmakuBlockRemove => 'Remove rule';

  @override
  String get externalPlayerConsoleDanmakuShow => 'Show danmaku';

  @override
  String get externalPlayerConsoleDanmakuHide => 'Hide danmaku';

  @override
  String get externalPlayerConsoleDanmakuOffsetTitle => 'Danmaku timing offset';

  @override
  String externalPlayerConsoleDanmakuOffsetAdvance(String seconds) {
    return 'Show ${seconds}s earlier';
  }

  @override
  String externalPlayerConsoleDanmakuOffsetDelay(String seconds) {
    return 'Show ${seconds}s later';
  }

  @override
  String get externalPlayerConsoleDanmakuOffsetReset => 'Reset';

  @override
  String get externalPlayerConsoleDanmakuOffsetCustomLabel =>
      'Custom offset in seconds';

  @override
  String get externalPlayerConsoleDanmakuOffsetCustomHint =>
      'Negative is earlier, positive is later';

  @override
  String get externalPlayerConsoleDanmakuOffsetInvalid =>
      'Enter a valid number of seconds';

  @override
  String get externalPlayerConsoleDanmakuOffsetApply => 'Apply';

  @override
  String externalPlayerConsoleDanmakuOffsetCurrentAdvance(String seconds) {
    return 'Danmaku currently appears ${seconds}s earlier';
  }

  @override
  String externalPlayerConsoleDanmakuOffsetCurrentDelay(String seconds) {
    return 'Danmaku currently appears ${seconds}s later';
  }

  @override
  String get externalPlayerConsoleDanmakuOffsetCurrentNone =>
      'Current danmaku offset is 0s';

  @override
  String get danmakuOpacityTitle => 'Danmaku opacity';

  @override
  String get danmakuFontSizeTitle => 'Danmaku font size';

  @override
  String get danmakuOpacitySubtitle =>
      'Adjust danmaku text opacity. Newly opened videos will use this setting.';

  @override
  String get danmakuOutlineEnabledTitle => 'Enable danmaku outline';

  @override
  String get danmakuOutlineEnabledSubtitle =>
      '0 disables the outline, 1 uses a thin outline, and 2 restores the original thick outline. Newly opened videos use this setting.';

  @override
  String get danmakuOutlineWidthTitle => 'Danmaku outline thickness';

  @override
  String get externalPlayerConsoleResume => 'Resume';

  @override
  String get externalPlayerConsolePause => 'Pause';

  @override
  String get externalPlayerConsoleClose => 'Close Player';

  @override
  String get tabSettings => 'Settings';

  @override
  String get settingsLabel => 'Settings';

  @override
  String get toggleToLightMode => 'Switch to Light Mode';

  @override
  String get toggleToDarkMode => 'Switch to Dark Mode';

  @override
  String get language => 'Language';

  @override
  String get languageSettingsTitle => 'Language Settings';

  @override
  String get languageSettingsSubtitle => 'Choose the display language';

  @override
  String get languageAuto => 'Auto (Follow System)';

  @override
  String get languageSimplifiedChinese => '简体中文';

  @override
  String get languageTraditionalChinese => '繁體中文';

  @override
  String get languageEnglish => 'English';

  @override
  String currentLanguage(Object language) {
    return 'Current: $language';
  }

  @override
  String currentServer(Object server) {
    return 'Current: $server';
  }

  @override
  String currentTheme(Object theme) {
    return 'Current: $theme';
  }

  @override
  String get languageTileSubtitle =>
      'Switch between Simplified Chinese, Traditional Chinese, or English';

  @override
  String get settingsBasicSection => 'Basic Settings';

  @override
  String get settingsAboutSection => 'About';

  @override
  String get appearance => 'Appearance';

  @override
  String get lightMode => 'Light Mode';

  @override
  String get appearanceLightModeSubtitle =>
      'Bright interface with good contrast.';

  @override
  String get darkMode => 'Dark Mode';

  @override
  String get appearanceDarkModeSubtitle =>
      'Reduces brightness, protects eyes and saves battery.';

  @override
  String get followSystem => 'Follow System';

  @override
  String get appearanceFollowSystemSubtitle =>
      'Automatically switch appearance based on system settings.';

  @override
  String get appearancePreviewTitle => 'Preview';

  @override
  String get appearancePreviewFollowSystemDescription =>
      'Automatically switch between light and dark mode based on system appearance.';

  @override
  String get appearancePreviewDarkDescription =>
      'Uses a dark color scheme, suitable for nighttime or low-light environments.';

  @override
  String get appearancePreviewLightDescription =>
      'Uses a bright color scheme, suitable for daytime or bright environments.';

  @override
  String get appearanceAnimeDetailStyle => 'Anime Detail Style';

  @override
  String get appearanceDetailSimple => 'Simple';

  @override
  String get appearanceDetailSimpleSubtitle =>
      'Classic layout with information in separate columns.';

  @override
  String get appearanceDetailVivid => 'Vivid';

  @override
  String get appearanceDetailVividSubtitle =>
      'Poster-driven visuals with horizontal episode cards.';

  @override
  String get appearanceRecentWatchingStyle => 'Recently Watched Style';

  @override
  String get appearanceRecentSimple => 'Simple';

  @override
  String get appearanceRecentSimpleSubtitle => 'Plain text list, saves space.';

  @override
  String get appearanceRecentDetailed => 'Detailed';

  @override
  String get appearanceRecentDetailedSubtitle =>
      'Horizontal scrolling cards with screenshots.';

  @override
  String get appearanceHomeSections => 'Home Sections';

  @override
  String get restoreDefaults => 'Restore Defaults';

  @override
  String get restoreDefaultsSubtitle =>
      'Restore default sorting and display states';

  @override
  String get uiThemeExperimental => 'Theme (Experimental)';

  @override
  String get uiThemeRestartHint =>
      'Tip: Restart the app after switching themes for full effect.';

  @override
  String get uiThemeSwitchDialogTitle => 'Theme Switch Notice';

  @override
  String uiThemeSwitchDialogMessage(Object theme) {
    return 'Switching to the $theme theme requires a restart to take full effect.\n\nWould you like to restart the app now?';
  }

  @override
  String get restartApp => 'Restart App';

  @override
  String get refreshPageApplyTheme =>
      'Please manually refresh the page to apply the new theme';

  @override
  String get player => 'Player';

  @override
  String get playerKernel => 'Player Kernel';

  @override
  String get playerKernelCurrentVideoPlayer => 'Current: Video Player';

  @override
  String get playerKernelCurrentLibmpv => 'Current: Libmpv';

  @override
  String get playerKernelSwitched => 'Player kernel switched';

  @override
  String get playerKernelDescriptionVideoPlayer =>
      'Flutter official Video Player, with good compatibility.';

  @override
  String get playerKernelDescriptionLibmpv =>
      'MediaKit (Libmpv) player, supports hardware decoding and advanced features.';

  @override
  String get externalCall => 'External Player';

  @override
  String get externalPlayerEnabled => 'External player enabled';

  @override
  String get externalPlayerDisabled => 'External player disabled';

  @override
  String get externalPlayerIntroDesktop =>
      'When enabled, all playback will be opened through an external player.';

  @override
  String get externalPlayerIntroUnsupported =>
      'External player is only supported on desktop.';

  @override
  String get externalPlayerEnableTitle => 'Enable External Player';

  @override
  String get externalPlayerEnableSubtitle =>
      'Use an external player for video playback';

  @override
  String get externalPlayerSelectTitle => 'Select External Player';

  @override
  String get externalPlayerNotSelected => 'No external player selected';

  @override
  String get externalPlayerSelectionCanceled =>
      'External player selection canceled';

  @override
  String get externalPlayerUpdated => 'External player updated';

  @override
  String get desktopOnlySupported => 'Desktop only';

  @override
  String get networkSettings => 'Network Settings';

  @override
  String get networkSettingsSubtitle =>
      'DanDanPlay server and custom addresses';

  @override
  String get storage => 'Storage';

  @override
  String get storageSettingsSubtitle =>
      'Manage danmaku cache and cleanup policies';

  @override
  String get networkMediaLibrary => 'Network Media Library';

  @override
  String get mediaServerStatusConnected => 'Connected';

  @override
  String get mediaServerStatusDisconnected => 'Disconnected';

  @override
  String get mediaServerInfoServerUrl => 'Server URL';

  @override
  String get mediaServerInfoUsername => 'Logged in as';

  @override
  String get mediaServerInfoItemCount => 'Media items';

  @override
  String get mediaServerInfoSelectedLibraries => 'Selected libraries';

  @override
  String get mediaServerUnknown => 'Unknown';

  @override
  String get mediaServerAnonymous => 'Anonymous';

  @override
  String get mediaServerViewLibrary => 'View Library';

  @override
  String get mediaServerRefresh => 'Refresh';

  @override
  String get mediaServerManageServer => 'Manage Server';

  @override
  String get mediaServerConnectServer => 'Connect to Server';

  @override
  String get mediaServerDisconnectedHint =>
      'Not connected to this media server yet. Tap the button below to log in.';

  @override
  String get retry => 'Retry';

  @override
  String get save => 'Save';

  @override
  String get disconnect => 'Disconnect';

  @override
  String get loadFailed => 'Load failed';

  @override
  String loadFailedWithError(Object error) {
    return 'Load failed: $error';
  }

  @override
  String operationFailed(Object error) {
    return 'Operation failed: $error';
  }

  @override
  String saveFailedWithError(Object error) {
    return 'Save failed: $error';
  }

  @override
  String connectFailedWithError(Object error) {
    return 'Connection failed: $error';
  }

  @override
  String refreshFailedWithError(Object error) {
    return 'Refresh failed: $error';
  }

  @override
  String disconnectFailedWithError(Object error) {
    return 'Disconnect failed: $error';
  }

  @override
  String get deviceIdTitle => 'Device ID (DeviceId)';

  @override
  String get deviceIdDescription =>
      'Used by Jellyfin / Emby to distinguish different devices and avoid being kicked out.';

  @override
  String get deviceIdCurrent => 'Current DeviceId';

  @override
  String get deviceIdGenerated => 'Auto-generated ID';

  @override
  String get deviceIdCustom => 'Custom DeviceId';

  @override
  String deviceIdCustomSet(Object deviceId) {
    return 'Set to: $deviceId';
  }

  @override
  String get deviceIdCustomUnset => 'Not set (using auto-generated)';

  @override
  String get deviceIdRestoreAuto => 'Restore Auto-Generated';

  @override
  String get deviceIdRestoreAutoSubtitle => 'Clear custom DeviceId';

  @override
  String get deviceIdRestoreSuccess => 'Restored auto-generated device ID';

  @override
  String get deviceIdDialogTitle => 'Custom DeviceId';

  @override
  String get deviceIdDialogHint =>
      'Leave empty to use the auto-generated device ID.';

  @override
  String get deviceIdDialogPlaceholder => 'e.g. My-iPhone-01';

  @override
  String get deviceIdDialogValidationHint =>
      'Do not include double quotes or newlines; max length 128.';

  @override
  String get deviceIdUpdatedHint =>
      'Device ID updated. It is recommended to disconnect and reconnect to the server.';

  @override
  String get deviceIdInvalid =>
      'Invalid DeviceId: avoid double quotes/newlines and keep length ≤ 128';

  @override
  String networkServerConnected(Object server) {
    return '$server server connected';
  }

  @override
  String networkServerSettingsUpdated(Object server) {
    return '$server server settings updated';
  }

  @override
  String disconnectServerConfirm(Object server) {
    return 'Are you sure you want to disconnect from the $server server?';
  }

  @override
  String networkServerDisconnected(Object server) {
    return '$server disconnected';
  }

  @override
  String disconnectServerFailed(Object server, Object error) {
    return 'Failed to disconnect from $server: $error';
  }

  @override
  String networkServerNotConnected(Object server) {
    return 'Not connected to $server server yet';
  }

  @override
  String networkLibraryRefreshed(Object server) {
    return '$server library refreshed';
  }

  @override
  String connectServerDialogTitle(Object server) {
    return 'Connect to $server Server';
  }

  @override
  String get serverUrlInputPlaceholder => 'e.g. http://192.168.1.100:8096';

  @override
  String get inputUsernamePlaceholder => 'Enter username';

  @override
  String get inputPasswordPlaceholder => 'Enter password';

  @override
  String get nextStep => 'Next';

  @override
  String get connectAction => 'Connect';

  @override
  String get testConnection => 'Test Connection';

  @override
  String get canBeEmpty => 'Can be empty';

  @override
  String get leaveEmptyAutoGenerate => 'Leave empty to auto-generate';

  @override
  String get usernameOptional => 'Username (optional)';

  @override
  String get passwordOptional => 'Password (optional)';

  @override
  String get connectFailedCheckCredentials =>
      'Connection failed. Please check the server address and credentials.';

  @override
  String get webdavAddServer => 'Add WebDAV Server';

  @override
  String get webdavEditServer => 'Edit WebDAV Server';

  @override
  String get webdavEnterAddress => 'Enter WebDAV address';

  @override
  String get webdavInvalidUrl => 'Please enter a valid URL (http/https)';

  @override
  String get webdavConnection => 'WebDAV Connection';

  @override
  String webdavTestFailedWithError(Object error) {
    return 'Test failed: $error';
  }

  @override
  String get webdavTestFailedCheckInfo =>
      'Connection test failed. Please check the address and credentials.';

  @override
  String get webdavTestSuccess => 'Connection test successful';

  @override
  String get webdavTestFailed => 'Connection test failed';

  @override
  String get webdavSaveFailedCheckInfo =>
      'Save failed. Please check the address and credentials.';

  @override
  String get webdavConnectHint =>
      'After connecting to a WebDAV server, you can browse directories and select media folders.';

  @override
  String get webdavConnectionNameOptional => 'Connection name (optional)';

  @override
  String get webdavAddress => 'WebDAV Address';

  @override
  String get addressAtLeastOne =>
      'Please fill in at least one of the internal or public address';

  @override
  String get webdavLanAddress => 'Internal Address';

  @override
  String get webdavWanAddress => 'Public Address';

  @override
  String get smbLanHost => 'Internal Host / IP';

  @override
  String get smbWanHost => 'Public Host / IP';

  @override
  String get smbAddServer => 'Add SMB Server';

  @override
  String get smbEditServer => 'Edit SMB Server';

  @override
  String get smbEnterHostOrIp => 'Enter hostname or IP address';

  @override
  String get smbInvalidPortRange =>
      'Invalid port. Please enter a value between 1 and 65535.';

  @override
  String get smbAnonymousHint =>
      'Leave username/password empty for anonymous access. Domain name is supported.';

  @override
  String get smbHostOrIp => 'Host / IP';

  @override
  String get smbHostOrIpPlaceholder => 'e.g. 192.168.1.10 or nas.local';

  @override
  String get smbPort => 'Port';

  @override
  String get smbDefaultPort445 => 'Default: 445';

  @override
  String get smbDomainOptional => 'Domain (optional)';

  @override
  String get smbDomainPlaceholder => 'e.g. WORKGROUP';

  @override
  String get connectJellyfinOrEmbyFirst =>
      'Please connect to a Jellyfin or Emby server first';

  @override
  String get networkMediaLibraryIntro =>
      'Manage Jellyfin / Emby server connections and set up DanDanPlay remote libraries here.';

  @override
  String get currentServerNotConnectedHint =>
      'Current server is not connected. Please go back and select again.';

  @override
  String get loadingRemoteMediaLibrary => 'Loading remote media library...';

  @override
  String get noRemoteMediaItems => 'No remote media items found';

  @override
  String recordedAtDate(Object date) {
    return 'Added on $date';
  }

  @override
  String get jellyfinMediaServerTitle => 'Jellyfin Media Server';

  @override
  String get jellyfinDisconnectedDescription =>
      'Connect to a Jellyfin server to sync your media library and playback history.';

  @override
  String get embyMediaServerTitle => 'Emby Media Server';

  @override
  String get embyDisconnectedDescription =>
      'Connect to an Emby server to browse your media library and play remotely.';

  @override
  String get dandanRemoteCardTitle => 'DanDanPlay Remote Access';

  @override
  String get dandanRemoteManageAccessTitle => 'Manage DanDanPlay Remote Access';

  @override
  String get dandanRemoteConnectAccessTitle =>
      'Connect to DanDanPlay Remote Access';

  @override
  String get dandanRemoteAddressPrompt =>
      'Enter the remote service address shown on your desktop.';

  @override
  String get dandanRemoteAddressPlaceholder => 'e.g. http://192.168.1.2:23333';

  @override
  String get dandanRemoteApiTokenOptionalTitle => 'API Key (optional)';

  @override
  String dandanRemoteApiTokenPrompt(Object actionLabel) {
    return 'If you have enabled API authentication in the DanDanPlay desktop app, enter the corresponding key. Otherwise, just tap $actionLabel.';
  }

  @override
  String get enterApiToken => 'Enter API key';

  @override
  String get optionalApiTokenHint => 'Optional, fill in if needed';

  @override
  String get dandanRemoteStatusSynced => 'Synced';

  @override
  String get dandanRemoteStatusConnectFailed => 'Connection failed';

  @override
  String get dandanRemoteStatusNotConfigured => 'Not configured';

  @override
  String get unknownErrorOccurred => 'An unknown error occurred';

  @override
  String get dandanRemoteServerAddressLabel => 'Server address';

  @override
  String get dandanRemoteLastSyncedLabel => 'Last synced';

  @override
  String get dandanRemoteAnimeEntries => 'Anime entries';

  @override
  String get dandanRemoteVideoFiles => 'Video files';

  @override
  String get dandanRemoteNoRecordsHint =>
      'No remote media records found. Try refreshing or check your remote access settings.';

  @override
  String get dandanRemoteRecentUpdates => 'Recent Updates';

  @override
  String dandanRemoteEpisodeCount(int count) {
    return '$count episodes total';
  }

  @override
  String get dandanRemoteManageConnection => 'Manage Connection';

  @override
  String get dandanRemoteSyncing => 'Syncing...';

  @override
  String get dandanRemoteRefreshLibrary => 'Refresh Library';

  @override
  String get dandanRemoteDisconnectedHintLong =>
      'Enable remote access in the DanDanPlay desktop app to sync anime records from your home PC or NAS and play directly here.';

  @override
  String get pleaseWait => 'Please wait...';

  @override
  String get connectDandanRemoteService =>
      'Connect to DanDanPlay Remote Service';

  @override
  String get noRecordYet => 'No records yet';

  @override
  String get justNow => 'Just now';

  @override
  String minutesAgo(int minutes) {
    return '$minutes min ago';
  }

  @override
  String hoursAgo(int hours) {
    return '$hours hr ago';
  }

  @override
  String daysAgo(int days) {
    return '$days days ago';
  }

  @override
  String get dandanRemoteConfigUpdated =>
      'DanDanPlay remote service configuration updated';

  @override
  String get dandanRemoteConnected => 'DanDanPlay remote service connected';

  @override
  String get dandanRemoteDisconnected =>
      'Disconnected from DanDanPlay remote service';

  @override
  String get disconnectDandanRemoteTitle =>
      'Disconnect DanDanPlay Remote Service';

  @override
  String get disconnectDandanRemoteContent =>
      'Are you sure you want to disconnect from the DanDanPlay remote service?\n\nThis will clear the saved server address and API key.';

  @override
  String get remoteLibraryRefreshed => 'Remote library refreshed';

  @override
  String get noConnectedServer => 'No server connected';

  @override
  String get mediaLibraryNotSelected => 'No library selected';

  @override
  String get mediaLibraryNotMatched => 'No library matched';

  @override
  String mediaLibraryAndCount(Object first, int count) {
    return '$first and $count others';
  }

  @override
  String mediaServerSummary(Object server, Object summary) {
    return '$server · $summary';
  }

  @override
  String serverMediaLibraryTitle(Object server) {
    return '$server Library';
  }

  @override
  String get serverLabel => 'Server';

  @override
  String get accountLabel => 'Account';

  @override
  String get mediaLibrary => 'Media Library';

  @override
  String get noMediaLibrary => 'No libraries available';

  @override
  String get checkServerConnection => 'Please check the server connection';

  @override
  String get transcodeSettings => 'Transcoding Settings';

  @override
  String currentDefaultQuality(Object quality) {
    return 'Current default quality: $quality';
  }

  @override
  String get enableTranscode => 'Enable Transcoding';

  @override
  String get defaultQuality => 'Default Quality';

  @override
  String get tvShowsLibrary => 'TV Shows';

  @override
  String get moviesLibrary => 'Movies';

  @override
  String get boxsetsLibrary => 'Collections';

  @override
  String get folderLibrary => 'Folders';

  @override
  String get mixedLibrary => 'Mixed Library';

  @override
  String get userActivityTitle => 'My Activity';

  @override
  String get userActivityTabWatched => 'Watched';

  @override
  String get userActivityTabFavorites => 'Favorites';

  @override
  String get userActivityTabRated => 'Rated';

  @override
  String userActivityTabWatchedCount(int count) {
    return 'Watched ($count)';
  }

  @override
  String userActivityTabFavoritesCount(int count) {
    return 'Favorites ($count)';
  }

  @override
  String userActivityTabRatedCount(int count) {
    return 'Rated ($count)';
  }

  @override
  String get userActivityNoWatchedRecords => 'No watch history';

  @override
  String get userActivityNoFavorites => 'No favorites';

  @override
  String get userActivityNoRatings => 'No ratings yet';

  @override
  String get userActivityNotLoggedIn => 'Not logged in to DanDanPlay';

  @override
  String userActivityWatchedEpisode(Object episode) {
    return 'Watched: $episode';
  }

  @override
  String userActivityWatchedUpdatedTime(Object time) {
    return 'Updated: $time';
  }

  @override
  String get userActivityWatchedOnly => 'Watched';

  @override
  String userActivityStatusWithValue(Object status) {
    return 'Status: $status';
  }

  @override
  String userActivityRatingWithValue(int rating) {
    return 'Rating: $rating';
  }

  @override
  String get userActivityUnknownTitle => 'Unknown Title';

  @override
  String get ratingLevelMasterpiece => 'Masterpiece';

  @override
  String get ratingLevelGreat => 'Great';

  @override
  String get ratingLevelGood => 'Good';

  @override
  String get ratingLevelAverage => 'Average';

  @override
  String get ratingLevelOkay => 'Okay';

  @override
  String get ratingLevelPoor => 'Poor';

  @override
  String get ratingLevelVeryPoor => 'Very Poor';

  @override
  String get ratingLevelTerrible => 'Terrible';

  @override
  String get favoriteStatusFollowing => 'Following';

  @override
  String get favoriteStatusFinished => 'Finished';

  @override
  String get favoriteStatusAbandoned => 'Dropped';

  @override
  String get favoriteStatusFavorited => 'Favorited';

  @override
  String get weekdaySunday => 'Sun';

  @override
  String get weekdayMonday => 'Mon';

  @override
  String get weekdayTuesday => 'Tue';

  @override
  String get weekdayWednesday => 'Wed';

  @override
  String get weekdayThursday => 'Thu';

  @override
  String get weekdayFriday => 'Fri';

  @override
  String get weekdaySaturday => 'Sat';

  @override
  String get newSeriesNoTodayAnime => 'No new anime today';

  @override
  String get newSeriesUpdateTimeTbd => 'Update time TBD';

  @override
  String get newSeriesSearchDescription =>
      'Search new anime\nFilter by tags and genres\nFind anime you\'re interested in';

  @override
  String get newSeriesSortDescriptionAscending =>
      'Switch to ascending order\nToday\'s new anime shown first';

  @override
  String get newSeriesSortDescriptionDescending =>
      'Switch to descending order\nToday\'s new anime shown last';

  @override
  String get newSeriesInitializingPlayer => 'Initializing player...';

  @override
  String newSeriesPlayerLoadFailedWithError(Object error) {
    return 'Player load failed: $error';
  }

  @override
  String newSeriesErrorOccurredWithError(Object error) {
    return 'Error occurred: $error';
  }

  @override
  String newSeriesHandlePlayRequestFailedWithError(Object error) {
    return 'Error handling play request: $error';
  }

  @override
  String newSeriesAnimeCount(int count) {
    return '$count anime';
  }

  @override
  String get newSeriesRemoteAddressNotConfigured =>
      'Remote access address not configured';

  @override
  String get newSeriesNetworkTimeout =>
      'Network request timed out. Please check your connection and try again.';

  @override
  String get newSeriesNetworkConnectionFailed =>
      'Network connection failed. Please check your network settings.';

  @override
  String get newSeriesServerUnavailableRetryLater =>
      'Server is unavailable. Please try again later.';

  @override
  String get newSeriesServerDataFormatError =>
      'Invalid data format received from server';

  @override
  String get developerOptions => 'Developer Options';

  @override
  String get developerOptionsSubtitle =>
      'Terminal output, dependency versions, build info';

  @override
  String get terminalOutput => 'Terminal Output';

  @override
  String get terminalOutputSubtitle =>
      'View logs, copy content, or generate QR code to share';

  @override
  String get dependencyVersions => 'Dependency Versions';

  @override
  String get dependencyVersionsSubtitle =>
      'View dependencies and version numbers (with GitHub links)';

  @override
  String get invalidLink => 'Invalid link';

  @override
  String get unknown => 'Unknown';

  @override
  String get localSource => 'Local';

  @override
  String get dependencyTypeDirectMain => 'Direct dependency';

  @override
  String get dependencyTypeDirectDev => 'Dev dependency';

  @override
  String get dependencyTypeTransitive => 'Transitive dependency';

  @override
  String get dependencyTypeUnknown => 'Unknown source';

  @override
  String get parsingDependencyInfo => 'Parsing dependency info...';

  @override
  String get readDependencyListFailed => 'Failed to read dependency list';

  @override
  String dependencySummaryWithOther(
      int total, int directMain, int directDev, int transitive, int other) {
    return '$total total · Direct $directMain / Dev $directDev / Transitive $transitive / Other $other';
  }

  @override
  String dependencySummaryNoOther(
      int total, int directMain, int directDev, int transitive) {
    return '$total total · Direct $directMain / Dev $directDev / Transitive $transitive';
  }

  @override
  String dependencyEntrySubtitle(
      Object version, Object dependencyType, Object sourceType) {
    return 'Version: $version · $dependencyType · $sourceType';
  }

  @override
  String get buildInfo => 'Build Info';

  @override
  String get buildInfoSubtitle =>
      'View build time, processor, memory, and system architecture';

  @override
  String get fileLogWriteTitle => 'Write Logs to File';

  @override
  String get fileLogWriteSubtitle =>
      'Writes to disk every 1 second, keeps the last 5 log files';

  @override
  String get fileLogWriteEnabled => 'Log file writing enabled';

  @override
  String get fileLogWriteDisabled => 'Log file writing disabled';

  @override
  String get openLogDirectoryTitle => 'Open Log Directory';

  @override
  String get openLogDirectorySubtitle =>
      'Open the log directory in file manager';

  @override
  String get logDirectoryOpened => 'Log directory opened';

  @override
  String get openLogDirectoryFailed => 'Failed to open log directory';

  @override
  String get spoilerAiDebugPrintTitle => 'Debug: Print AI Response';

  @override
  String get spoilerAiDebugPrintEnabledHint =>
      'When enabled, raw AI response text and matched danmaku will be printed to logs.';

  @override
  String get spoilerAiDebugPrintNeedSpoilerMode =>
      'Enable spoiler prevention mode first';

  @override
  String get spoilerAiDebugPrintEnabled => 'AI debug printing enabled';

  @override
  String get spoilerAiDebugPrintDisabled => 'AI debug printing disabled';

  @override
  String get playerUnavailableOnWeb =>
      'Player settings are not available on the web platform';

  @override
  String get danmakuRenderEngine => 'Danmaku Render Engine';

  @override
  String get danmakuRenderEngineSwitched => 'Danmaku render engine switched';

  @override
  String get danmakuRenderEngineDescriptionCpu =>
      'CPU Rendering: Best compatibility, suitable for most scenarios.';

  @override
  String get danmakuRenderEngineDescriptionGpuExperimental =>
      'GPU Rendering (Experimental): Higher performance, still under development.';

  @override
  String get danmakuRenderEngineDescriptionCanvasExperimental =>
      'Canvas Danmaku (Experimental): High performance, low power consumption.';

  @override
  String get danmakuRenderEngineDescriptionNipaplayNext =>
      'NipaPlay Next: Combines the strengths of both CPU and Canvas danmaku, featuring all advantages of both.';

  @override
  String get danmakuRenderEngineTitleCpu => 'CPU Rendering';

  @override
  String get danmakuRenderEngineTitleGpuExperimental =>
      'GPU Rendering (Experimental)';

  @override
  String get danmakuRenderEngineTitleCanvasExperimental =>
      'Canvas Danmaku (Experimental)';

  @override
  String get danmakuRenderEngineTitleNipaplayNext => 'NipaPlay Next';

  @override
  String get qualityProfileOff => 'Off';

  @override
  String get qualityProfileLite => 'Lite';

  @override
  String get qualityProfileStandard => 'Standard';

  @override
  String get qualityProfileHigh => 'High Quality';

  @override
  String get doubleResolutionPlaybackTitle => 'Double Resolution Playback';

  @override
  String get doubleResolutionPlaybackSubtitle =>
      'Render at 2x resolution for sharper embedded subtitles (Libmpv only, not combinable with Anime4K)';

  @override
  String get settingSavedReopenVideoToApply =>
      'Saved. Reopen the video to apply.';

  @override
  String get doubleResolutionPlaybackEnabled =>
      'Double resolution playback enabled';

  @override
  String get doubleResolutionPlaybackDisabled =>
      'Double resolution playback disabled';

  @override
  String get anime4kSuperResolutionTitle =>
      'Anime4K Super Resolution (Experimental)';

  @override
  String get anime4kProfileDescriptionOff =>
      'Keep original image, no super resolution processing.';

  @override
  String get anime4kProfileDescriptionLite =>
      'Moderate super resolution and denoising with low performance impact.';

  @override
  String get anime4kProfileDescriptionStandard =>
      'Balanced quality and performance.';

  @override
  String get anime4kProfileDescriptionHigh =>
      'Best image quality, highest performance requirements.';

  @override
  String get anime4kDisabled => 'Anime4K disabled';

  @override
  String anime4kSwitchedTo(Object option) {
    return 'Anime4K switched to $option';
  }

  @override
  String get crtDisplayEffectTitle => 'CRT Display Effect';

  @override
  String get crtProfileDescriptionOff => 'Keep original image, no CRT effect.';

  @override
  String get crtProfileDescriptionLite =>
      'Scanlines + vignette, minimal performance impact.';

  @override
  String get crtProfileDescriptionStandard =>
      'Adds curvature and grid for a more authentic CRT look.';

  @override
  String get crtProfileDescriptionHigh =>
      'Adds glow and color fringing, best effect but higher performance cost.';

  @override
  String get crtDisabled => 'CRT disabled';

  @override
  String crtSwitchedTo(Object option) {
    return 'CRT switched to $option';
  }

  @override
  String get enterAiApiUrl => 'Enter AI API URL';

  @override
  String get enterModelName => 'Enter model name';

  @override
  String get enterApiKey => 'Enter API Key';

  @override
  String get spoilerAiSettingsSaved => 'Spoiler prevention AI settings saved';

  @override
  String get spoilerPreventionMode => 'Spoiler Prevention';

  @override
  String get spoilerPreventionModeSubtitle =>
      'When enabled, AI will identify and filter suspected spoiler danmaku after loading.';

  @override
  String get fillAndSaveAiConfigFirst =>
      'Please fill in and save the AI API configuration first';

  @override
  String get spoilerPreventionModeEnabled => 'Spoiler prevention enabled';

  @override
  String get spoilerPreventionModeDisabled => 'Spoiler prevention disabled';

  @override
  String get autoMatchDanmakuOnPlayTitle => 'Auto-Match Danmaku on Play';

  @override
  String get autoMatchDanmakuOnPlaySubtitle =>
      'When disabled, danmaku won\'t be auto-matched on playback. You can manually match in danmaku settings.';

  @override
  String get autoMatchDanmakuOnPlayEnabled =>
      'Auto-match danmaku on play enabled';

  @override
  String get autoMatchDanmakuOnPlayDisabledManual =>
      'Auto-match on play disabled (manual matching available)';

  @override
  String get skipDanmakuMatchingTitle => 'Skip Danmaku Matching';

  @override
  String get skipDanmakuMatchingDescription =>
      'Do not automatically identify or load danmaku, or open a matching dialog, when playing videos from any source. Manual matching remains available from the player.';

  @override
  String get skipDanmakuMatchingEnabled => 'Danmaku matching will be skipped';

  @override
  String get skipDanmakuMatchingDisabled => 'Danmaku matching restored';

  @override
  String get danmakuAutoLoadStrategyTitle => 'Danmaku Auto-Load';

  @override
  String get danmakuAutoLoadStrategySubtitle =>
      'Choose what danmaku should be loaded automatically when opening a local video.';

  @override
  String get danmakuAutoLoadStrategyRemoteAndLocal =>
      'Remote + Local Same-Name';

  @override
  String get danmakuAutoLoadStrategyRemoteAndLocalDescription =>
      'Default: auto-load remote danmaku and also add same-name .xml/.json files from the video folder.';

  @override
  String get danmakuAutoLoadStrategyRemote => 'Remote Danmaku';

  @override
  String get danmakuAutoLoadStrategyRemoteDescription =>
      'Auto-match and load danmaku from DanDanPlay.';

  @override
  String get danmakuAutoLoadStrategyLocal => 'Local Same-Name File';

  @override
  String get danmakuAutoLoadStrategyLocalDescription =>
      'Load a same-name .xml or .json danmaku file from the video folder.';

  @override
  String get danmakuAutoLoadStrategyManual => 'Manual Selection';

  @override
  String get danmakuAutoLoadStrategyManualDescription =>
      'Do not auto-load danmaku; choose a match manually.';

  @override
  String get danmakuAutoLoadStrategyUpdated =>
      'Danmaku auto-load strategy updated';

  @override
  String get autoMatchOnHashFailTitle => 'Auto-Match on Hash Failure';

  @override
  String get autoMatchOnHashFailSubtitle =>
      'When hash matching fails, automatically use the first filename search result. When disabled, the search danmaku menu will be shown instead.';

  @override
  String get autoMatchOnHashFailEnabled => 'Auto-match on hash failure enabled';

  @override
  String get autoMatchOnHashFailDisabledShowSearch =>
      'Auto-match on hash failure disabled (search menu will be shown)';

  @override
  String get hardwareDecoding => 'Hardware Decoding';

  @override
  String get hardwareDecodingSubtitle => 'Only applies to the Libmpv kernel';

  @override
  String get hardwareDecodingEnabled => 'Hardware decoding enabled';

  @override
  String get hardwareDecodingDisabled => 'Hardware decoding disabled';

  @override
  String get pauseOnBackgroundTitle => 'Pause on Background';

  @override
  String get pauseOnBackgroundSubtitle =>
      'Automatically pause playback when switching to background or locking screen';

  @override
  String get pauseOnBackgroundEnabled => 'Pause on background enabled';

  @override
  String get pauseOnBackgroundDisabled => 'Pause on background disabled';

  @override
  String get playbackEndActionTitle => 'Action After Playback';

  @override
  String get playbackEndActionAutoNextMessage =>
      'Automatically play the next episode after playback ends';

  @override
  String get playbackEndActionLoopMessage =>
      'Loop from the beginning after playback ends';

  @override
  String get playbackEndActionPauseMessage =>
      'Stay on the current page after playback ends';

  @override
  String get playbackEndActionExitMessage =>
      'Return to the previous page after playback ends';

  @override
  String get autoNextCountdownTitle => 'Auto-Next Countdown';

  @override
  String autoNextCountdownWaitSeconds(int seconds) {
    return 'Wait $seconds seconds before auto-playing next episode';
  }

  @override
  String get autoNextCountdownNeedAutoNext =>
      'Enable auto-play next episode first';

  @override
  String get timelinePreviewTitle => 'Timeline Preview Thumbnails';

  @override
  String get timelinePreviewSubtitle =>
      'Show thumbnails when hovering over the progress bar (works for local/WebDAV/SMB/shared libraries)';

  @override
  String get enableWarning => 'Warning';

  @override
  String get timelinePreviewEnableWarningContent =>
      'Enabling timeline preview will generate screenshots in real-time during playback, which may cause stuttering or performance degradation. Continue?';

  @override
  String get timelinePreviewEnabled => 'Timeline preview enabled';

  @override
  String get timelinePreviewDisabled => 'Timeline preview disabled';

  @override
  String get playPrecacheDuration => 'Pre-cache Duration';

  @override
  String get playPrecacheSize => 'Pre-cache Size';

  @override
  String currentPrecacheDurationSeconds(int seconds) {
    return 'Current: $seconds seconds. Changes take effect immediately.';
  }

  @override
  String currentPrecacheSizeMb(int mb) {
    return 'Current: $mb MB. Reopen the video to apply changes.';
  }

  @override
  String get libmpvKernelOnly => 'Only applies to Libmpv kernel';

  @override
  String get spoilerAiSettingsTitle => 'Spoiler Prevention AI Settings';

  @override
  String get spoilerAiSettingsDescription =>
      'Fill in and save the configuration before enabling spoiler prevention (API URL / Key / Model are required).';

  @override
  String get spoilerAiGeminiUrlNote =>
      'Gemini: URL can end at /v1beta/models. The request path /<model>:generateContent will be appended automatically.';

  @override
  String get spoilerAiOpenAiUrlNote =>
      'OpenAI: URL should be /v1/chat/completions (compatible endpoints also work).';

  @override
  String get apiFormatLabel => 'API Format';

  @override
  String get openAiCompatible => 'OpenAI Compatible';

  @override
  String get enterYourApiKey => 'Enter your API Key';

  @override
  String temperatureLabel(Object value) {
    return 'Temperature: $value';
  }

  @override
  String get saveConfiguration => 'Save Configuration';

  @override
  String get about => 'About';

  @override
  String get loading => 'Loading…';

  @override
  String currentVersion(Object version) {
    return 'Current version: $version';
  }

  @override
  String get versionLoadFailed => 'Failed to load version info';

  @override
  String get general => 'General';

  @override
  String get backupAndRestore => 'Backup & Restore';

  @override
  String get shortcuts => 'Shortcuts';

  @override
  String get remoteAccess => 'Remote Access';

  @override
  String get remoteMediaLibrary => 'Remote Media Library';

  @override
  String get appearanceSettings => 'Appearance Settings';

  @override
  String get generalSettings => 'General Settings';

  @override
  String get storageSettings => 'Storage Settings';

  @override
  String get playerSettings => 'Player Settings';

  @override
  String get shortcutsSettings => 'Shortcuts Settings';

  @override
  String get rememberDanmakuOffset => 'Remember Danmaku Offset';

  @override
  String get rememberDanmakuOffsetSubtitle =>
      'Keep the current manual offset when switching videos (auto-matched offset will still reset).';

  @override
  String get rememberDanmakuOffsetEnabled => 'Danmaku offset memory enabled';

  @override
  String get rememberDanmakuOffsetDisabled => 'Danmaku offset memory disabled';

  @override
  String get danmakuConvertToSimplified =>
      'Convert Danmaku to Simplified Chinese';

  @override
  String get danmakuConvertToSimplifiedSubtitle =>
      'When enabled, Traditional Chinese danmaku will be displayed in Simplified Chinese.';

  @override
  String get danmakuConvertToSimplifiedEnabled =>
      'Danmaku conversion to Simplified Chinese enabled';

  @override
  String get danmakuConvertToSimplifiedDisabled =>
      'Danmaku conversion to Simplified Chinese disabled';

  @override
  String get cancel => 'Cancel';

  @override
  String get confirm => 'Confirm';

  @override
  String get close => 'Close';

  @override
  String get saving => 'Saving...';

  @override
  String networkServerSwitchedTo(Object server) {
    return 'DanDanPlay server switched to $server';
  }

  @override
  String get enterServerAddress => 'Enter server address';

  @override
  String get invalidServerAddress =>
      'Invalid server address. Must start with http/https.';

  @override
  String get switchedToCustomServer => 'Switched to custom server';

  @override
  String get networkPrimaryServerRecommended => 'Primary Server (Recommended)';

  @override
  String get networkBackupServer => 'Backup Server';

  @override
  String get networkCurrentCustomServer => 'Current Custom Server';

  @override
  String get networkSelectServer => 'Select DanDanPlay Server';

  @override
  String get primaryServer => 'Primary Server';

  @override
  String get backupServer => 'Backup Server';

  @override
  String get dandanplayServer => 'DanDanPlay Server';

  @override
  String get customServer => 'Custom Server';

  @override
  String get customServerInputHint =>
      'Enter a danmaku server address compatible with DanDanPlay API, e.g. https://example.com';

  @override
  String get customServerPlaceholder => 'https://your-danmaku-server.com';

  @override
  String get useThisServer => 'Use This Server';

  @override
  String get currentServerInfo => 'Current Server Info';

  @override
  String get serverDescriptionTitle => 'Server Description';

  @override
  String serverField(Object server) {
    return 'Server: $server';
  }

  @override
  String urlField(Object url) {
    return 'URL: $url';
  }

  @override
  String serverBullet(Object name, Object description) {
    return '• $name: $description';
  }

  @override
  String get networkServerDescriptionPrimary =>
      'Dandanplay online services require a Dandanplay account. Custom third-party danmaku services do not.';

  @override
  String get networkServerSelectSubtitle =>
      'Choose the default Dandanplay service or a custom third-party danmaku service.';

  @override
  String customServerWithValue(Object server) {
    return 'Custom: $server';
  }

  @override
  String get enabledClearOnLaunchSnack =>
      'Danmaku cache cleanup on launch enabled';

  @override
  String get danmakuCacheCleared => 'Danmaku cache cleared';

  @override
  String clearFailed(Object error) {
    return 'Clear failed: $error';
  }

  @override
  String get imageCacheCleared => 'Image cache cleared';

  @override
  String get confirmClearCacheTitle => 'Confirm Cache Clear';

  @override
  String get confirmClearImageCacheContent =>
      'Are you sure you want to clear the cover and thumbnail image cache?';

  @override
  String get clearDanmakuCacheOnLaunchTitle => 'Clear Danmaku Cache on Launch';

  @override
  String get clearDanmakuCacheOnLaunchSubtitle =>
      'Automatically delete danmaku cache in the cache/danmaku/ directory';

  @override
  String get screenshotSaveLocation => 'Screenshot Save Location';

  @override
  String get defaultDownloadDir => 'Default: Downloads';

  @override
  String get screenshotSaveLocationUpdated =>
      'Screenshot save location updated';

  @override
  String get screenshotDefaultSaveTarget => 'Default Screenshot Save Target';

  @override
  String get screenshotDefaultSaveTargetMessage =>
      'Choose how screenshots are saved by default';

  @override
  String get clearDanmakuCacheNow => 'Clear Danmaku Cache Now';

  @override
  String get clearingInProgress => 'Clearing...';

  @override
  String get clearDanmakuCacheManualHint =>
      'Manually clear when danmaku is abnormal or using too much space';

  @override
  String get clearImageCache => 'Clear Image Cache';

  @override
  String get clearImageCacheHint => 'Clear cover and thumbnail image cache';

  @override
  String get danmakuCacheDescription =>
      'Danmaku cache is stored in the app cache directory cache/danmaku/. Enable auto-cleanup to reduce storage usage.';

  @override
  String get imageCacheDescription =>
      'Image cache includes covers and playback thumbnails, stored in the app cache directory. Can be cleared as needed.';

  @override
  String get clearDanmakuCacheOnLaunchSubtitleNipaplay =>
      'Automatically delete all cached danmaku files when restarting the app to ensure fresh data';

  @override
  String get clearDanmakuCacheManualHintNipaplay =>
      'Manually clear when cache is deleted or abnormal';

  @override
  String get danmakuCacheDescriptionNipaplay =>
      'Danmaku cache files are stored in the cache/danmaku/ directory. Clear anytime if taking up too much space.';

  @override
  String get imageCacheDescriptionNipaplay =>
      'Image cache includes covers and playback thumbnails, stored in the app cache directory. Can be cleared periodically.';

  @override
  String clearDanmakuCacheFailed(Object error) {
    return 'Failed to clear danmaku cache: $error';
  }

  @override
  String clearImageCacheFailed(Object error) {
    return 'Failed to clear image cache: $error';
  }

  @override
  String get screenshotSaveAskDescription =>
      'Show save dialog each time you take a screenshot';

  @override
  String get screenshotSavePhotosDescription =>
      'Save screenshots directly to the photo gallery';

  @override
  String get screenshotSaveFileDescription =>
      'Save screenshots directly as files';

  @override
  String get aboutNoReleaseNotes => 'No release notes available';

  @override
  String aboutFoundNewVersion(Object version) {
    return 'New version $version available';
  }

  @override
  String get aboutCurrentIsLatest => 'You are on the latest version';

  @override
  String aboutCurrentVersionLabel(Object version) {
    return 'Current version: $version';
  }

  @override
  String aboutLatestVersionLabel(Object version) {
    return 'Latest version: $version';
  }

  @override
  String aboutReleaseNameLabel(Object name) {
    return 'Release name: $name';
  }

  @override
  String aboutPublishedAtLabel(Object publishedAt) {
    return 'Published: $publishedAt';
  }

  @override
  String get aboutReleaseNotesTitle => 'Release Notes';

  @override
  String get aboutOpenReleasePage => 'View Release Page';

  @override
  String get updateCheckFailed => 'Update check failed';

  @override
  String get pleaseTryAgainLater => 'Please try again later';

  @override
  String cannotOpenLink(Object url) {
    return 'Cannot open link: $url';
  }

  @override
  String get acknowledgements => 'Acknowledgements';

  @override
  String get aboutStoryPrefix =>
      'Moduo is based on NipaPlay-Reload 1.11.11 (MIT License). The name NipaPlay comes from Furude Rika\'s catchphrase \"';

  @override
  String get aboutStorySuffix =>
      '\" from Higurashi: When They Cry; its author created it to make watching anime on macOS, Linux and iOS easier. Thanks to the author and all contributors of NipaPlay-Reload.';

  @override
  String get aboutThanksDandanplayPrefix =>
      'Thanks to DanDanPlay and developer ';

  @override
  String get aboutThanksDandanplaySuffix =>
      ' for providing the API and development support.';

  @override
  String get aboutThanksSakikoPrefix => 'Thanks to developer ';

  @override
  String get aboutThanksSakikoSuffix =>
      ' for helping implement Emby and Jellyfin media library support.';

  @override
  String get thanksSponsorUsers =>
      'Thanks to the following users for sponsoring NipaPlay:';

  @override
  String aboutVersionBanner(Object version) {
    return 'Moduo Version: $version';
  }

  @override
  String get aboutCheckingUpdates => 'Checking…';

  @override
  String get aboutCheckUpdates => 'Check for Updates';

  @override
  String get aboutAutoCheckUpdates => 'Auto-check for Updates';

  @override
  String get aboutManualOnlyWhenDisabled => 'Manual check only when disabled';

  @override
  String get aboutUpstreamProject => 'Upstream project: NipaPlay-Reload';

  @override
  String get aboutUpstreamProjectHint =>
      'Moduo is a modified version of this open-source project. This is the upstream author\'s repository, not Moduo\'s own.';

  @override
  String get newSeriesDanmakuServiceNotConfigured =>
      'No danmaku service is configured, so the new season schedule is unavailable (its data comes from DanDanPlay).';

  @override
  String get moduoMainNavigation => 'Main navigation';

  @override
  String get moduoToggleSidebar => 'Collapse or expand sidebar';

  @override
  String get moduoNavBack => 'Back';

  @override
  String get moduoNavForward => 'Forward';

  @override
  String get moduoOpenFile => 'Open file';

  @override
  String get moduoNowPlaying => 'Now playing';

  @override
  String get moduoReturnToPlayer => 'Back to player';

  @override
  String get moduoReturnToShell => 'Collapse player (video stays open)';

  @override
  String get moduoWindowMinimize => 'Minimize';

  @override
  String get moduoWindowMaximize => 'Maximize';

  @override
  String get moduoWindowRestore => 'Restore';

  @override
  String get moduoWindowClose => 'Close';

  @override
  String get moduoLargeScreenMode => 'Large screen mode';

  @override
  String moduoOpenFileFailed(String error) {
    return 'Could not open the file: $error';
  }

  @override
  String get moduoNavHome => 'Home';

  @override
  String get moduoNavDownloads => 'Downloads';

  @override
  String get moduoLocalUser => 'Local user';

  @override
  String get moduoCloseVideo => 'Close video';

  @override
  String get moduoLargeScreenModeSubtitle =>
      'A full-screen interface for gamepads and remote controls';

  @override
  String get moduoEnter => 'Enter';

  @override
  String get moduoPinWindow => 'Keep window on top  T';

  @override
  String get moduoUnpinWindow => 'Stop keeping on top  T';

  @override
  String get moduoTitlebarPin => 'Keep window on top';

  @override
  String get moduoTitlebarUnpin => 'Stop keeping on top';

  @override
  String get moduoSubtitleOff => 'Subtitles off';

  @override
  String get moduoStartupWindowRemember => 'Remember last';

  @override
  String get moduoIntroSkipSubtitle =>
      'Show a skip button during openings and endings, using AniSkip community data and danmaku markers. When on, anime titles are sent to AniList and AniSkip to look up opening times.';

  @override
  String moduoLaunchFileNotFound(String name) {
    return 'File not found: $name';
  }

  @override
  String get moduoWebDavTestSucceeded => 'Connection test succeeded';

  @override
  String get moduoResetSubtitleOffset => 'Reset offset';

  @override
  String get moPBack => 'Back';

  @override
  String get moPPin => 'Keep on top';

  @override
  String get moPUnpin => 'Stop keeping on top';

  @override
  String get moPPrevious => 'Previous episode';

  @override
  String get moPNext => 'Next episode';

  @override
  String get moPPlay => 'Play';

  @override
  String get moPPause => 'Pause';

  @override
  String get moPMute => 'Mute';

  @override
  String get moPUnmute => 'Unmute';

  @override
  String get moPVolume => 'Volume';

  @override
  String get moPSubtitles => 'Subtitles';

  @override
  String get moPAudio => 'Audio';

  @override
  String get moPSpeed => 'Speed';

  @override
  String get moPEpisodes => 'Episodes';

  @override
  String get moPScreenshot => 'Screenshot';

  @override
  String get moPSettings => 'Playback settings';

  @override
  String get moPFullscreen => 'Fullscreen';

  @override
  String get moPExitFullscreen => 'Exit fullscreen';

  @override
  String get moPClose => 'Close';

  @override
  String get moPCloseVideo => 'Close video';

  @override
  String get moPShow => 'Show';

  @override
  String get moPEmbedded => 'Embedded';

  @override
  String get moPExternal => 'External';

  @override
  String get moPSameFolder => 'Same folder';

  @override
  String get moPSubtitleDelay => 'Subtitle delay';

  @override
  String get moPLoadSubtitle => 'Load subtitle file';

  @override
  String get moPSubtitleStyle => 'Subtitle style';

  @override
  String get moPNoSubtitles => 'This video has no subtitles';

  @override
  String get moPDelayEarlier => '0.1 s earlier  Z';

  @override
  String get moPDelayLater => '0.1 s later  X';

  @override
  String get moPSubtitleFileUnsupported =>
      'This subtitle file isn\'t supported';

  @override
  String get moPNoAudioTracks => 'No audio tracks to choose from';

  @override
  String get moPDefaultTrack => 'Default';

  @override
  String get moPCustom => 'Custom';

  @override
  String get moPWatched => 'Watched';

  @override
  String get moPPlayingNow => 'Now playing';

  @override
  String get moPUnwatched => 'Not watched';

  @override
  String get moPWatchedTo => 'Watched to';

  @override
  String get moPLoadingEpisodes => 'Loading episodes…';

  @override
  String get moPNoEpisodes => 'No other episodes of this series';

  @override
  String get moPEpisodesLoadFailed => 'Couldn\'t load the episode list';

  @override
  String get moPTabPicture => 'Picture';

  @override
  String get moPTabSubtitleStyle => 'Subtitle style';

  @override
  String get moPTabDanmaku => 'Danmaku';

  @override
  String get moPDanmaku => 'Danmaku';

  @override
  String get moPShowDanmaku => 'Show danmaku';

  @override
  String get moPHideDanmaku => 'Hide danmaku';

  @override
  String get moPDanmakuShownOsd => 'Danmaku shown';

  @override
  String get moPDanmakuHiddenOsd => 'Danmaku hidden';

  @override
  String get moPDanmakuShownEmptyOsd => 'Danmaku shown; this video has none';

  @override
  String get moPDanmakuTracks => 'Tracks';

  @override
  String get moPNoDanmaku => 'No danmaku';

  @override
  String moPDanmakuCount(String count) {
    return '$count';
  }

  @override
  String get moPDanmakuAutoLoaded => 'Auto-loaded';

  @override
  String get moPDanmakuDelay => 'Danmaku delay';

  @override
  String get moPDanmakuEarlier => '0.5 s earlier';

  @override
  String get moPDanmakuLater => '0.5 s later';

  @override
  String get moPLoadDanmakuFile => 'Load danmaku file…';

  @override
  String moPDanmakuLoaded(String count) {
    return 'Loaded $count comments';
  }

  @override
  String get moPDanmakuFileUnreadable =>
      'Couldn\'t load the danmaku file: unrecognized format';

  @override
  String get moPDanmakuFileEmpty => 'This file has no danmaku';

  @override
  String moPOnlineLoadedOsd(String count) {
    return '$count comments · 来自弹弹play开放弹幕网络';
  }

  @override
  String moPOnlineEpisode(String number) {
    return 'Episode $number';
  }

  @override
  String get moPOnlineLoading => 'Getting comments';

  @override
  String get moPOnlineNotMatched => '弹弹play does not have this episode';

  @override
  String get moPOnlineNotRecognized => 'This episode was not recognized';

  @override
  String get moPOnlineRecognitionOff =>
      'Online recognition is off, so this episode is unknown';

  @override
  String get moPOnlineNotConfigured => 'Not set up';

  @override
  String moPOnlineUnreachable(String host) {
    return 'Cannot reach $host';
  }

  @override
  String get moPOnlineDenied =>
      '弹弹play refused the request; the key or this computer\'s clock may be wrong';

  @override
  String get moPOnlineQuota => 'Today\'s online danmaku requests are used up';

  @override
  String get moPOnlineServer => '弹弹play had an error; try again later';

  @override
  String get moPOnlineDeniedClock =>
      '弹弹play refused the request; the computer clock may be wrong';

  @override
  String get moPOnlineBusy => 'Too many requests; try again later';

  @override
  String get moPOnlineInternal => 'Could not load danmaku';

  @override
  String get moPOnlineHidden => 'Danmaku is hidden; it loads when shown';

  @override
  String get moPOnlineOff => 'Online danmaku is off';

  @override
  String get moPOnlineOpen => 'Turn on';

  @override
  String get moPOnlineOpenTip =>
      'Only the Bangumi subject ID and the 弹弹play episode ID are sent, never file names';

  @override
  String get moPGoSettings => 'Settings';

  @override
  String get moPDanmakuDisplayGroup => 'Display';

  @override
  String get moPOpacity => 'Opacity';

  @override
  String get moPDanmakuSpeed => 'Speed';

  @override
  String get moPDisplayArea => 'Display area';

  @override
  String get moPAreaOneLine => 'One line';

  @override
  String moPAreaFraction(String fraction) {
    return '$fraction of the screen';
  }

  @override
  String get moPAreaFull => 'Whole screen';

  @override
  String get moPAreaHalf => 'Half the screen';

  @override
  String get moPDanmakuTypes => 'Kinds';

  @override
  String get moPDanmakuScroll => 'Scrolling';

  @override
  String get moPDanmakuTop => 'Top';

  @override
  String get moPDanmakuBottom => 'Bottom';

  @override
  String get moPDanmakuNoTypes => 'None shown';

  @override
  String get moPMoreDanmakuSettings => 'More comment settings';

  @override
  String get moPListSeparator => ', ';

  @override
  String get moPResetDefaults => 'Reset to default';

  @override
  String get moPTabInfo => 'Playback info';

  @override
  String get moPAspectRatio => 'Aspect ratio';

  @override
  String get moPQuality => 'Quality';

  @override
  String get moPHardwareDecoding => 'Hardware decoding';

  @override
  String get moPPlayback => 'Playback';

  @override
  String get moPSkipOpening => 'Skip opening and ending';

  @override
  String get moPSkipOpeningSub =>
      'When on, the series title is sent to AniList and AniSkip to find the opening';

  @override
  String get moPAutoNext => 'Play next episode automatically';

  @override
  String get moPSeekStep => 'Seek step';

  @override
  String get moPSizeAndPosition => 'Size and position';

  @override
  String get moPFontSize => 'Size';

  @override
  String get moPFromBottom => 'From bottom';

  @override
  String get moPOutline => 'Outline';

  @override
  String get moPOutlineWidth => 'Width';

  @override
  String get moPShadow => 'Shadow';

  @override
  String get moPFont => 'Font';

  @override
  String get moPFollowSubtitleFile => 'Subtitle\'s own font';

  @override
  String get moPApplyToAss => 'Apply these styles to ASS subtitles too';

  @override
  String get moPApplyToAssSub =>
      'When off, ASS subtitles keep the fansub\'s styling; size and outline only apply to plain-text subtitles like SRT';

  @override
  String get moPResetStyle => 'Reset to default';

  @override
  String get moPGroupFile => 'File';

  @override
  String get moPGroupVideo => 'Video';

  @override
  String get moPGroupAudio => 'Audio';

  @override
  String get moPGroupNow => 'Now';

  @override
  String get moPCopyAll => 'Copy all info';

  @override
  String get moPCopyAllHint => 'Paste this when reporting a problem';

  @override
  String get moPCopied => 'Playback info copied';

  @override
  String get moPMore => 'More';

  @override
  String get moPSkipOpeningButton => 'Skip opening';

  @override
  String get moPSkipEndingButton => 'Skip ending';

  @override
  String get moPPlayNow => 'Play now';

  @override
  String get moPCancel => 'Cancel';

  @override
  String get moPRetry => 'Retry';

  @override
  String get moPOpening => 'Opening';

  @override
  String get moPOpenFailed => 'Couldn\'t open';

  @override
  String get moPSeconds => 's';

  @override
  String get moPSameNameSubtitle => 'Matching subtitle';

  @override
  String moPKeyToSwitch(String key) {
    return '$key to switch';
  }

  @override
  String moPKeyToToggle(String key) {
    return '$key to toggle';
  }

  @override
  String get moPScreenshotFailed => 'Screenshot failed';

  @override
  String moPScreenshotSaved(String path) {
    return 'Screenshot saved: $path';
  }

  @override
  String get moPScreenshotSavedShort => 'Screenshot saved';

  @override
  String get moPOriginalScreenshotSavedShort =>
      'Original-size screenshot saved';

  @override
  String get moPOriginalScreenshotFailed => 'Original-size screenshot failed';

  @override
  String get moPOpenFolder => 'Open folder';

  @override
  String get moPScreenshotWithSubs => 'With subtitles';

  @override
  String get moPScreenshotNoSubs => 'Without subtitles';

  @override
  String get moPScreenshotOptions => 'Screenshot options';

  @override
  String get moPKernelUnsupported => 'Not supported by this player';

  @override
  String moPScreenshotTip(String mode) {
    return 'Screenshot ($mode)';
  }

  @override
  String moPScreenshotUsesLast(String key) {
    return '$key uses the last choice';
  }

  @override
  String get moPSegmentOpening => 'Opening';

  @override
  String get moPSegmentEnding => 'Ending';

  @override
  String get moPSegmentMain => 'Episode';

  @override
  String moPNextIn(String seconds) {
    return 'Next · plays in $seconds s';
  }

  @override
  String get moPChannelsMono => 'Mono';

  @override
  String get moPChannelsStereo => 'Stereo';

  @override
  String get moPChannels51 => '5.1';

  @override
  String get moPChannels71 => '7.1';

  @override
  String moPChannelsCount(String count) {
    return '$count ch';
  }

  @override
  String moPHoldForBoost(String key, String rate) {
    return 'Hold $key for $rate× speed';
  }

  @override
  String get moPAspectAuto => 'Auto';

  @override
  String get moPAspectCover => 'Fill';

  @override
  String get moPAspectFill => 'Stretch';

  @override
  String get moPDecoderSoftwareNow => 'Now: software';

  @override
  String moPDecoderNow(String name) {
    return 'Now: $name';
  }

  @override
  String moPSecondsValue(String value) {
    return '$value s';
  }

  @override
  String get moPInfoFileName => 'File name';

  @override
  String get moPInfoLocation => 'Location';

  @override
  String get moPInfoSize => 'Size';

  @override
  String get moPInfoResolution => 'Resolution';

  @override
  String get moPInfoCodec => 'Codec';

  @override
  String get moPInfoBitrate => 'Bitrate';

  @override
  String get moPInfoFrameRate => 'Frame rate';

  @override
  String moPInfoFps(String value) {
    return '$value fps';
  }

  @override
  String get moPInfoColor => 'Color';

  @override
  String get moPInfoDecoder => 'Decoder';

  @override
  String get moPInfoSoftware => 'Software';

  @override
  String moPInfoHardware(String name) {
    return 'Hardware · $name';
  }

  @override
  String get moPInfoOutputFps => 'Output frame rate';

  @override
  String moPInfoDisplay(String hz) {
    return 'Display $hz Hz';
  }

  @override
  String get moPInfoDropped => 'Dropped frames';

  @override
  String moPInfoDrops(String decoder, String render) {
    return 'Decode $decoder · Render $render';
  }

  @override
  String get moPInfoBuffer => 'Buffer';

  @override
  String get moPInfoReadSpeed => 'Read speed';

  @override
  String get moHTitle => 'Home';

  @override
  String get moHOpenLink => 'Open link';

  @override
  String get moHOpenFile => 'Open file';

  @override
  String get moHResume => 'Continue watching';

  @override
  String get moHRecent => 'Recently added';

  @override
  String get moHUnseen => 'Not started yet';

  @override
  String get moHToHistory => 'Watch history';

  @override
  String get moHToLibrary => 'Library';

  @override
  String get moHToUnseen => 'All unwatched';

  @override
  String get moHNextTag => 'Next';

  @override
  String get moHPlay => 'Play';

  @override
  String get moHResumePlay => 'Resume';

  @override
  String get moHRemainingUnderMinute => 'Less than 1 min left';

  @override
  String moHRemainingMinutes(String minutes) {
    return '$minutes min left';
  }

  @override
  String get moHUnwatchedText => 'Not watched';

  @override
  String moHUnwatchedMinutes(String minutes) {
    return 'Not watched · $minutes min';
  }

  @override
  String moHVideoCountText(String count) {
    return '$count videos';
  }

  @override
  String get moHNeverWatched => 'None watched';

  @override
  String moHFolderCountText(String count) {
    return '$count folders';
  }

  @override
  String get moHWeekday1 => 'Mon';

  @override
  String get moHWeekday2 => 'Tue';

  @override
  String get moHWeekday3 => 'Wed';

  @override
  String get moHWeekday4 => 'Thu';

  @override
  String get moHWeekday5 => 'Fri';

  @override
  String get moHWeekday6 => 'Sat';

  @override
  String get moHWeekday7 => 'Sun';

  @override
  String moHTodayHeader(String month, String day, String weekday) {
    return '$weekday, $month/$day';
  }

  @override
  String get moHDayToday => 'Today';

  @override
  String get moHDayYesterday => 'Yesterday';

  @override
  String moHDateThisYear(String month, String day) {
    return '$month/$day';
  }

  @override
  String moHDateFull(String year, String month, String day) {
    return '$year/$month/$day';
  }

  @override
  String get moHWelcomeTitle => 'First, tell Moduo where your anime is';

  @override
  String get moHWelcomeLead =>
      'Moduo scans the places you choose, reads the file names, groups the episodes of each series and remembers where you left off. Your files are never moved or renamed.';

  @override
  String get moHAddFolderTitle => 'Add a local folder';

  @override
  String get moHAddFolderBody =>
      'Pick one or more folders with your anime. New files are added automatically.';

  @override
  String get moHAddFolderAction => 'Choose folder';

  @override
  String get moHRemoteTitle => 'Connect a remote source';

  @override
  String get moHRemoteBody =>
      'If your videos are on another computer or a NAS, play them over the network without downloading first.';

  @override
  String get moHQuickTitle => 'Just watch a video';

  @override
  String get moHQuickBody =>
      'No library needed. Open a single file or paste an http link to play it.';

  @override
  String get moHDropHint => 'You can also drag a video file into this window';

  @override
  String get moHScanBusy => 'A scan is already running. Try again later';

  @override
  String moHScanStartedText(String name) {
    return 'Scanning $name';
  }

  @override
  String moHAddFolderFailedText(String error) {
    return 'Couldn\'t add the folder: $error';
  }

  @override
  String get moHLinkHint =>
      'Direct http and https video links work. Add magnet links in Downloads.';

  @override
  String get moHLinkInvalid =>
      'This isn\'t an http or https link. Check it and try again.';

  @override
  String get moHCancel => 'Cancel';

  @override
  String get moHClose => 'Close';

  @override
  String moHPlayLinkFailedText(String error) {
    return 'Couldn\'t play the link: $error';
  }

  @override
  String get moHDropTitle => 'Release to play';

  @override
  String get moHDropBody => 'If you drop several videos, the first one plays.';

  @override
  String get moHDropNotVideo => 'That\'s not a video file.';

  @override
  String get moHScopeBanner =>
      'Moduo doesn\'t know which folders to scan yet. Once you choose, anime on WebDAV and SMB will show up here too.';

  @override
  String get moHScopeBannerAction => 'Choose folders to scan';

  @override
  String get moHScanBanner => 'Sources haven\'t been scanned yet';

  @override
  String get moHScanBannerAction => 'Scan';

  @override
  String moHScanningSource(String name) {
    return 'Scanning $name';
  }

  @override
  String moHScanningDirs(int dirs) {
    return '$dirs folders read';
  }

  @override
  String moHScanningDirsFound(int dirs, int added) {
    return '$dirs folders read, $added new videos';
  }

  @override
  String get moHScanCancel => 'Cancel';

  @override
  String moHSeriesUnwatched(String total) {
    return 'Not started · $total episodes';
  }

  @override
  String moHSeriesWatched(String total) {
    return 'Finished · $total episodes';
  }

  @override
  String moHSeriesProgress(String episode, String total) {
    return 'Watched to ep. $episode · $total episodes';
  }

  @override
  String get moHSeriesUnwatchedNoTotal => 'Not started';

  @override
  String moHSeriesProgressNoTotal(String episode) {
    return 'Watched to ep. $episode';
  }

  @override
  String moHSeriesWatchedCount(String count, String total) {
    return 'Watched $count · $total episodes';
  }

  @override
  String moHSeriesWatchedCountNoTotal(String count) {
    return 'Watched $count';
  }

  @override
  String moHSeriesCount(String count) {
    return '$count series';
  }

  @override
  String get moHSeriesFinishedNoTotal => 'Finished';

  @override
  String get moHIdentify => 'Which anime is this…';

  @override
  String get moHIdentifyNotInLibrary =>
      'This folder is not in the scan scope. Select it in Settings → Media sources first.';
}
