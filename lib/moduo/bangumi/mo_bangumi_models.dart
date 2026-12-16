/// Bangumi 公开接口（`api.bgm.tv/v0`）返回的数据里摩多用到的部分。搬到了共用包
/// `moduo_match`（服务端刮削 M0），这里只转出去，原来的 import 不用改。
library;

export 'package:moduo_match/models.dart';
// 番剧页「关联」的归类（番剧页-关联方案 R2）。
export 'package:moduo_match/related.dart';
