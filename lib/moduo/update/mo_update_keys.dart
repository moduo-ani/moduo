// 摩多内置的更新清单公钥。
//
// **这是测试用的钥匙**（钥匙号 1C2CB9761D8AFAC6，私钥不进仓库）。
// 正式钥匙以后和用户一起生成，换掉这一行；换之前用测试钥匙签的清单都只能在测试里用。
import 'package:nipaplay/moduo/update/mo_minisign.dart';

/// true：内置的是测试钥匙（关于页、日志可以据此标明）。换成正式钥匙时改成 false。
const bool moUpdateKeyIsTest = true;

const String _publicKeyLine = 'RWTG+ooddrksHNtb3oKHSbjxnYxpslHFAg2FHyaexPXmVCLBJRPKlbTJ';

final MoMinisignPublicKey moUpdatePublicKey = MoMinisignPublicKey.parse(_publicKeyLine);
