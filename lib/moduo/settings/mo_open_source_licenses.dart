import 'dart:io';

import 'package:flutter/foundation.dart';

/// pub 包以外、随摩多带的组件：在 Flutter 的许可证页里补登（pub 包和 Flutter 引擎的由构建自动汇总在 NOTICES.Z 里）。
/// 文本读 exe 旁边的文件（`licenses\`、`qbittorrent-nox\licenses\`、`uosc\`，见仓库的 THIRD_PARTY_LICENSES.md）；
/// 文件不在（开发构建、测试）时那一项不出。
@immutable
class MoBundledLicense {
  const MoBundledLicense(this.packages, this.files, {this.header});

  /// 许可证页里显示的名字。
  final List<String> packages;

  /// 相对 exe 目录的文件，按顺序拼起来；用正斜杠写，读的时候换成系统分隔符。
  final List<String> files;

  /// 放在全文前面的一两行（版本、来源）。
  final String? header;
}

const List<MoBundledLicense> moBundledLicenses = [
  MoBundledLicense(['NipaPlay-Reload'], ['licenses/components/NipaPlay-Reload-MIT.txt']),
  MoBundledLicense(['libmpv (mpv, FFmpeg)'], ['licenses/texts/GPL-3.0.txt'],
      header: 'mpv v0.42.0-38-gbcde6b93c, shinchiro/mpv-winbuild-cmake 20261111 (GPL build). '
          'Corresponding source: see SOURCES.md in the Moduo repository.'),
  MoBundledLicense(['osc.lua (mpv)'], ['licenses/texts/GPL-2.0.txt'],
      header: 'From mpv v0.42.0-38-gbcde6b93c, modified by Moduo. GPL-2.0-or-later.'),
  MoBundledLicense(['uosc'], ['uosc/LICENSE.LGPL'], header: 'uosc 5.13.0, modified by Moduo.'),
  MoBundledLicense(['thumbfast'], ['licenses/components/thumbfast-MPL-2.0.txt'],
      header: 'thumbfast (po5/thumbfast, commit 3b02f84d), unmodified. '
          r'Source: uosc\scripts\thumbfast.lua next to Moduo.exe.'),
  MoBundledLicense(['Material Icons'], ['licenses/components/Material-Icons-CC-BY-4.0.txt']),
  MoBundledLicense(['qBittorrent'], ['qbittorrent-nox/licenses/COPYING', 'qbittorrent-nox/licenses/COPYING.GPLv3']),
  MoBundledLicense(['libtorrent'], ['qbittorrent-nox/licenses/libtorrent-LICENSE.txt']),
  MoBundledLicense(['libdatachannel', 'libjuice'], ['licenses/components/qbittorrent-nox-extra/libdatachannel-MPL-2.0.txt']),
  MoBundledLicense(['usrsctp'], ['licenses/components/qbittorrent-nox-extra/usrsctp-BSD-3-Clause.txt']),
  MoBundledLicense(['plog'], ['licenses/components/qbittorrent-nox-extra/plog-MIT.txt']),
  MoBundledLicense(['nlohmann/json'], ['licenses/components/qbittorrent-nox-extra/nlohmann-json-MIT.txt']),
  MoBundledLicense(['try_signal'], ['licenses/components/qbittorrent-nox-extra/try_signal-BSD-3-Clause.txt']),
  MoBundledLicense(['Lua'], ['licenses/components/qbittorrent-nox-extra/Lua-MIT.txt']),
  MoBundledLicense(['LuaBridge3'], ['licenses/components/qbittorrent-nox-extra/LuaBridge-MIT.txt', 'licenses/texts/MIT.txt']),
  MoBundledLicense(['expected-lite'], ['licenses/components/qbittorrent-nox-extra/expected-lite-BSL-1.0.txt', 'licenses/texts/BSL-1.0.txt']),
  MoBundledLicense(['Qt'], ['qbittorrent-nox/licenses/qt/LGPL-3.0-only.txt']),
  MoBundledLicense(['OpenSSL'], ['qbittorrent-nox/licenses/openssl-copyright.txt']),
  MoBundledLicense(['Boost'], ['qbittorrent-nox/licenses/boost-LICENSE_1_0.txt']),
  MoBundledLicense(['zlib'], ['licenses/components/zlib.txt']),
  MoBundledLicense(['ANGLE'], ['licenses/components/ANGLE-BSD-3-Clause.txt']),
  MoBundledLicense(['SwiftShader', 'Vulkan Loader'], ['licenses/texts/Apache-2.0.txt']),
  MoBundledLicense(['SDL3'], ['licenses/components/SDL3-zlib.txt']),
  MoBundledLicense(['libsmb2'], ['licenses/components/libsmb2-COPYING.txt', 'licenses/texts/LGPL-2.1.txt']),
  MoBundledLicense(['pugixml'], ['licenses/components/pugixml-MIT.txt']),
  MoBundledLicense(['RapidJSON'], ['licenses/components/rapidjson.txt']),
  MoBundledLicense(['QuickJS'], ['licenses/components/QuickJS-MIT.txt']),
  MoBundledLicense(['Droid Sans Fallback'], ['licenses/texts/Apache-2.0.txt'],
      header: 'Digitized data copyright Google Corporation © 2006, Ascender Corporation.'),
  MoBundledLicense(['Noto Sans Yi', 'Noto Sans Georgian', 'Noto Sans Lao'], ['licenses/texts/OFL-1.1.txt'],
      header: 'Copyright 2017 Google Inc. / Copyright 2019 Google LLC. All Rights Reserved.'),
  MoBundledLicense(['Rust crates'], [],
      header: 'The Rust crates compiled into rust_lib_nipaplay.dll and their license files are listed in '
          'licenses\\rust-crates.txt next to Moduo.exe.'),
];

bool _registered = false;

/// 把 [moBundledLicenses] 登记进 [LicenseRegistry]（只登记一次）。[baseDir] 默认是 exe 所在的目录。
void moRegisterBundledLicenses({String? baseDir}) {
  if (_registered) return;
  _registered = true;
  final base = baseDir ?? File(Platform.resolvedExecutable).parent.path;
  LicenseRegistry.addLicense(() => moBundledLicenseEntries(base));
}

/// 读出来的条目；某一项的文件一个都不在时跳过那一项（只有说明、没有文件的照样出）。
Stream<LicenseEntry> moBundledLicenseEntries(String base) async* {
  for (final l in moBundledLicenses) {
    final parts = <String>[];
    if (l.header != null) parts.add(l.header!);
    var found = false;
    for (final rel in l.files) {
      final f = File([base, ...rel.split('/')].join(Platform.pathSeparator));
      if (await f.exists()) {
        parts.add(await f.readAsString());
        found = true;
      }
    }
    if (l.files.isNotEmpty && !found) continue;
    yield LicenseEntryWithLineBreaks(l.packages, parts.join('\n\n'));
  }
}
