/// 繁体字转简体（只用来生成识别时的搜索词，界面上仍显示原文）。搬到了共用包 `moduo_match`
/// （服务端刮削 M0），这里只转出去，原来的 import 不用改。
library;

export 'package:moduo_match/chinese_variants.dart';
