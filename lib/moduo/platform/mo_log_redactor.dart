/// 日志脱敏：调试日志进内存、写文件、导出之前，把常见的
/// 凭据样式遮掉。这是兜底，调用方本来就不该把密码打进日志。
///
/// 遮掉的内容：
/// - 地址里的密码：`http://user:secret@host` → `http://user:***@host`
/// - 认证头：`Authorization: Basic xxx` / `Bearer xxx` / `Digest ...` → `***`
/// - 查询参数和键值里的凭据：`password=`、`token=`、`api_key=`、
///   `access_token=`、`X-Emby-Token=` 等后面的值
String moRedactSecrets(String message) {
  if (message.isEmpty) return message;
  var result = message;
  if (result.contains('@')) {
    result = result.replaceAllMapped(
      _userInfoPattern,
      (m) => '${m[1]}${m[2]}:***@',
    );
  }
  // 先用便宜的子串判断挡掉绝大多数日志，再跑正则。
  final lower = result.toLowerCase();
  if (lower.contains('authorization')) {
    result = result.replaceAllMapped(
      _authHeaderPattern,
      (m) => '${m[1]}***',
    );
  }
  if (lower.contains('pass') ||
      lower.contains('pwd') ||
      lower.contains('secret') ||
      lower.contains('token') ||
      lower.contains('key')) {
    result = result.replaceAllMapped(
      _keyValuePattern,
      (m) => '${m[1]}***',
    );
  }
  return result;
}

// scheme://user:password@ —— 用户名保留，密码遮掉。
final RegExp _userInfoPattern = RegExp(
  r'([A-Za-z][A-Za-z0-9+.\-]*://)([^/\s:@]*):([^/\s@]+)@',
);

// Authorization: Basic xxx / authorization=Bearer xxx / 'Authorization': 'Digest ...'
final RegExp _authHeaderPattern = RegExp(
  r'''((?:proxy-)?authorization['"]?\s*[:=]\s*['"]?\s*(?:Basic|Bearer|Digest|MediaBrowser|Emby)\s+)[^'"\r\n}]+''',
  caseSensitive: false,
);

// password=xxx、"token": "xxx"、api_key: xxx …… 值到分隔符为止。
final RegExp _keyValuePattern = RegExp(
  r'''((?:^|[?&\s,{;("'])(?:password|passwd|pwd|secret|token|access_token|refresh_token|api_token|apitoken|api_key|apikey|x-emby-token|x-mediabrowser-token)['"]?\s*[:=]\s*['"]?)[^&\s,'"})\];]+''',
  caseSensitive: false,
);
