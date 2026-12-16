import 'dart:convert';
import 'dart:io';

import 'package:nipaplay/moduo/download/components/mo_component.dart';

/// 反吸血要下载的两样东西。
enum MoPbhArtifactKind { pbh, jre }

/// 反吸血清单里的一项：多一个种类，和 PeerBanHelper.jar 本身的 sha256。
class MoPbhArtifact extends MoComponentArtifact {
  const MoPbhArtifact({
    required this.kind,
    required super.version,
    required super.urls,
    required super.sha256,
    required super.size,
    super.notes,
    super.releasePage,
    this.jarSha256,
  });

  final MoPbhArtifactKind kind;

  /// PeerBanHelper.jar 本身的 sha256：导入同一版本的其他压缩包（便携版）时用它认「摩多验证过」。
  final String? jarSha256;

  factory MoPbhArtifact.fromJson(MoPbhArtifactKind kind, Map<String, Object?> j) {
    final a = MoComponentArtifact.fromJson(j);
    return MoPbhArtifact(
      kind: kind,
      version: a.version,
      urls: a.urls,
      sha256: a.sha256,
      size: a.size,
      notes: a.notes,
      releasePage: a.releasePage,
      jarSha256: (j['jar_sha256'] as String?)?.toLowerCase(),
    );
  }

  @override
  Map<String, Object?> toJson() => {...super.toJson(), if (jarSha256 != null) 'jar_sha256': jarSha256};
}

/// 摩多验证过的版本清单：PeerBanHelper、Java 运行时、下载器各一项。
class MoComponentManifest {
  const MoComponentManifest({required this.pbh, required this.jre, this.qbit});
  final MoPbhArtifact pbh;
  final MoPbhArtifact jre;

  /// 下载器（qbittorrent-nox）。旧格式的清单里没有这一项：当作没有更新的版本。
  final MoComponentArtifact? qbit;

  MoPbhArtifact of(MoPbhArtifactKind k) => k == MoPbhArtifactKind.pbh ? pbh : jre;

  factory MoComponentManifest.fromJson(Map<String, Object?> j) => MoComponentManifest(
        pbh: MoPbhArtifact.fromJson(MoPbhArtifactKind.pbh, (j['pbh'] as Map).cast<String, Object?>()),
        jre: MoPbhArtifact.fromJson(MoPbhArtifactKind.jre, (j['jre'] as Map).cast<String, Object?>()),
        qbit: j['qbit'] is Map ? MoComponentArtifact.fromJson((j['qbit'] as Map).cast<String, Object?>()) : null,
      );

  Map<String, Object?> toJson() => {'pbh': pbh.toJson(), 'jre': jre.toJson(), if (qbit != null) 'qbit': qbit!.toJson()};
}

/// 读清单的地方。现在只有随摩多带的一份（[MoBuiltinComponentManifest]）；以后换成从摩多服务端取、和本体更新
/// 信息一起签名的清单，实现这个接口就行。
abstract class MoComponentManifestSource {
  Future<MoComponentManifest> fetch();
}

/// 随摩多带的下载器版本。
const String moBundledQbitVersion = '5.3.0';

/// 随摩多带的清单：2026-11-17 实测过的 PeerBanHelper 9.5.5 和 Temurin 25.0.5；下载器只有随包带的 5.3.0
/// （没有下载地址，不用下载）。
class MoBuiltinComponentManifest implements MoComponentManifestSource {
  const MoBuiltinComponentManifest();

  static final MoComponentManifest manifest = MoComponentManifest(
    pbh: MoPbhArtifact(
      kind: MoPbhArtifactKind.pbh,
      version: '9.5.5',
      urls: [Uri.parse('https://github.com/PBH-BTN/PeerBanHelper/releases/download/v9.5.5/PeerBanHelper_9.5.5.zip')],
      sha256: 'dd47c14c05d99630389269228ae915f04578e76294c96e57617200164437081e',
      size: 65414903,
      releasePage: Uri.parse('https://github.com/PBH-BTN/PeerBanHelper/releases/tag/v9.5.5'),
      jarSha256: '636298fe0fc6fbd2b4506227c1a3b77b95783874e261ef859758a5514dca73b8',
    ),
    jre: MoPbhArtifact(
      kind: MoPbhArtifactKind.jre,
      version: '25.0.5',
      urls: [
        Uri.parse('https://mirrors.tuna.tsinghua.edu.cn/Adoptium/25/jre/x64/windows/OpenJDK25U-jre_x64_windows_hotspot_25.0.5_8.zip'),
        Uri.parse('https://github.com/adoptium/temurin25-binaries/releases/download/jdk-25.0.5%2B8/OpenJDK25U-jre_x64_windows_hotspot_25.0.5_8.zip'),
      ],
      sha256: 'da78d54a2fcdbba1e92d5e3f07dd30236f96297891c4a21a781c3f38f5c0beae',
      size: 58589419,
    ),
    qbit: const MoComponentArtifact(version: moBundledQbitVersion, urls: [], sha256: '', size: 0),
  );

  @override
  Future<MoComponentManifest> fetch() async => manifest;
}

/// 测试配置用：从一个本地 JSON 文件读清单，测更新流程。
class MoFileComponentManifest implements MoComponentManifestSource {
  const MoFileComponentManifest(this.path);
  final String path;

  @override
  Future<MoComponentManifest> fetch() async =>
      MoComponentManifest.fromJson((jsonDecode(await File(path).readAsString()) as Map).cast<String, Object?>());
}

/// 默认读哪份清单：测试配置下设了环境变量 `MODUO_COMPONENT_MANIFEST`（或者以前的 `MODUO_PBH_MANIFEST`）就读
/// 那个文件，否则用随摩多带的。
MoComponentManifestSource moDefaultManifestSource({required bool testProfile}) {
  if (testProfile) {
    for (final k in ['MODUO_COMPONENT_MANIFEST', 'MODUO_PBH_MANIFEST']) {
      final env = Platform.environment[k];
      if (env != null && env.isNotEmpty) return MoFileComponentManifest(env);
    }
  }
  return const MoBuiltinComponentManifest();
}
