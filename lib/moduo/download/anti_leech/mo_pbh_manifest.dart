import 'package:nipaplay/moduo/download/components/mo_component_manifest.dart';

export 'package:nipaplay/moduo/download/components/mo_component.dart' show MoComponentArtifact, moCompareVersions;
export 'package:nipaplay/moduo/download/components/mo_component_manifest.dart';

/// 反吸血原来的名字：清单现在是几个组件共用的一份（[MoComponentManifest]，多了下载器那一项）。
typedef MoPbhManifest = MoComponentManifest;
typedef MoPbhManifestSource = MoComponentManifestSource;
typedef MoBuiltinPbhManifest = MoBuiltinComponentManifest;
typedef MoFilePbhManifest = MoFileComponentManifest;
