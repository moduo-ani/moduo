import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/services/smb_service.dart';
import 'package:nipaplay/services/webdav_service.dart';
import 'package:nipaplay/utils/media_source_utils.dart';

/// 把 WebDAV / SMB 路径对应的连接名告诉 [MoMediaDisplayName]（同一集两个版本
/// 时，区分词写「客厅 NAS」而不是「WebDAV」）。外框启动时调一次。
void moInstallConnectionNames() {
  MoMediaDisplayName.connectionNameOf = moConnectionNameOf;
}

/// `webdav://连接/…`、`smb://连接/…` 的连接名；查不到或没起名字返回 null。
String? moConnectionNameOf(String path) {
  try {
    final webdav = MediaSourceUtils.parseWebDavPath(path);
    if (webdav != null) {
      final c = WebDAVService.instance.getConnectionByIdOrName(webdav.connectionName);
      return _named(c?.name);
    }
    final smb = MediaSourceUtils.parseSmbMediaPath(path);
    if (smb != null) {
      final c = SMBService.instance.getConnectionByIdOrName(smb.connectionName);
      return _named(c?.name);
    }
  } catch (_) {
    // 服务还没初始化：写类型。
  }
  return null;
}

String? _named(String? name) {
  final value = name?.trim() ?? '';
  return value.isEmpty ? null : value;
}
