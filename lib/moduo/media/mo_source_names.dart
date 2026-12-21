import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_source_name.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/moduo/remote/mo_peer_paths.dart';
import 'package:nipaplay/services/smb_service.dart';
import 'package:nipaplay/services/webdav_service.dart';
import 'package:nipaplay/utils/media_source_utils.dart';

/// 把路径所在的来源叫什么告诉 [MoMediaDisplayName]（同一集两个版本时，区分词写「客厅 NAS」
/// 而不是「WebDAV」）。外框启动时调一次。
void moInstallConnectionNames() {
  MoMediaDisplayName.connectionNameOf = moConnectionNameOf;
}

/// `webdav://连接/…`、`smb://连接/…`、`moduo://编号/…`、`\\电脑名\…` 的短名（[MoSourceName.short]）；
/// 本机盘符上的、查不到连接的返回 null。
String? moConnectionNameOf(String path) {
  if (MoPeerPaths.isPeerPath(path)) return MoPeerPaths.nameOf(path);
  try {
    final webdav = MediaSourceUtils.parseWebDavPath(path);
    if (webdav != null) {
      final c = WebDAVService.instance.getConnectionByIdOrName(webdav.connectionName);
      return c == null ? null : MoSourceName.short(MoSourceRef(MoSourceKind.webdav, c.id));
    }
    final smb = MediaSourceUtils.parseSmbMediaPath(path);
    if (smb != null) {
      final c = SMBService.instance.getConnectionByIdOrName(smb.connectionName);
      return c == null ? null : MoSourceName.short(MoSourceRef(MoSourceKind.smb, c.id));
    }
  } catch (_) {
    return null;   // 服务还没初始化：写类型。
  }
  if (!path.startsWith(r'\\')) return null;
  final place = MoSourceName.localPlace(path);
  return place == MoSourceName.here ? null : place;
}
