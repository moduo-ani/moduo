import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/download/mo_qbit_ini.dart';

/// qBittorrent.ini 的解析和 WebUI 密码哈希。不读这台机器上真的 qBittorrent 配置；
/// 改用户自己那一份配置的流程已经删掉。
void main() {
  test('PBKDF2-HMAC-SHA512：RFC 测试向量，和 qBittorrent 的默认密码哈希对得上', () {
    final v = MoQbitPassword.pbkdf2(utf8.encode('password'), utf8.encode('salt'), 1, 64);
    expect(v.sublist(0, 16).map((b) => b.toRadixString(16).padLeft(2, '0')).join(), '867f70cf1ade02cff3752599a3a53dc4');
    // qBittorrent 文档和常见镜像里 adminadmin 的哈希（盐固定）。
    const stored = 'ARQ77eY1NUZaQsuDHbIMCA==:0WMRkYTUWVT9wVvdDtHAjU9b3b7uB8NR1Gur2hmQCvCDpm39Q+PsJRJPaCU51dEiz+dTzh8qbPsL8WkFljQYFQ==';
    expect(MoQbitPassword.hash('adminadmin', salt: base64.decode('ARQ77eY1NUZaQsuDHbIMCA==')), stored);
    expect(MoQbitPassword.verify('adminadmin', '"@ByteArray($stored)"'), isTrue);
    expect(MoQbitPassword.verify('wrong', stored), isFalse);
  });

  test('新生成的哈希：盐 16 字节、输出 64 字节、共 113 个字符；ini 里写成带引号的 @ByteArray', () {
    final h = MoQbitPassword.hash('s3cret-pass');
    final parts = h.split(':');
    expect(base64.decode(parts[0]), hasLength(16));
    expect(base64.decode(parts[1]), hasLength(64));
    expect(h.length, 113);
    expect(moQbitPasswordIniValue(h), '"@ByteArray($h)"');
    expect(MoQbitPassword.verify('s3cret-pass', moQbitPasswordIniValue(h)), isTrue);
    expect(MoQbitPassword.randomPassword(), hasLength(24));
  });

  test('摩多专用那一份的 ini：WebUI、127.0.0.1、端口、密码、法律声明、关更新检查、隐藏启动、BT 端口', () {
    final h = MoQbitPassword.hash('pw-pw-pw');
    final ini = MoQbitIni.parse(moQbitDedicatedIni(
        webUiPort: 18182, username: 'moduo', passwordHash: h, torrentingPort: 42001, savePath: r'D:\Moduo\downloads'));
    expect(ini.get('LegalNotice', 'Accepted'), 'true');
    expect(ini.get('Preferences', r'WebUI\Enabled'), 'true');
    expect(ini.get('Preferences', r'WebUI\Address'), '127.0.0.1');
    expect(ini.get('Preferences', r'WebUI\Port'), '18182');
    expect(ini.get('Preferences', r'WebUI\Username'), 'moduo');
    expect(MoQbitPassword.verify('pw-pw-pw', ini.get('Preferences', r'WebUI\Password_PBKDF2')!), isTrue);
    expect(ini.get('Preferences', r'Advanced\updateCheck'), 'false');
    expect(ini.get('Preferences', r'General\SystrayEnabled'), 'true');
    expect(ini.get('GUI', 'StartUpWindowState'), 'Hidden');
    expect(ini.get('BitTorrent', r'Session\Port'), '42001');
    expect(ini.get('BitTorrent', r'Session\DefaultSavePath'), 'D:/Moduo/downloads');
  });

  group('队列、文件关联、[WebUI] 三处（对着 qBittorrent 源码核实）', () {
    String fresh() => moQbitDedicatedIni(
        webUiPort: 18182, username: 'moduo', passwordHash: MoQbitPassword.hash('pw'), torrentingPort: 42001, savePath: r'D:\M');

    test('新写的 ini：关队列、4.6 不问文件关联、WebUI 的键 [Preferences] 和 [WebUI] 两处都有且一样', () {
      final ini = MoQbitIni.parse(fresh());
      expect(ini.get('BitTorrent', r'Session\QueueingSystemEnabled'), 'false');
      expect(ini.get('Preferences', r'Win32\NeverCheckFileAssocation'), 'true');
      for (final k in moQbitWebUiKeys) {
        expect(ini.get('WebUI', k), isNotNull, reason: k);
        expect(ini.get('WebUI', k), ini.get('Preferences', 'WebUI\\$k'), reason: k);
      }
      expect(ini.get('WebUI', 'Port'), '18182');
      expect(ini.get('WebUI', 'Address'), '127.0.0.1');
      expect(MoQbitPassword.verify('pw', ini.get('WebUI', 'Password_PBKDF2')!), isTrue);
      // 已有的键不变。
      expect(ini.get('LegalNotice', 'Accepted'), 'true');
      expect(ini.get('GUI', 'StartUpWindowState'), 'Hidden');
    });

    test('补旧的 ini（qBittorrent 首次启动后写了队列开）：队列改成关，补上文件关联和 [WebUI]；别的行原样', () {
      const old = '[BitTorrent]\r\nSession\\Port=42001\r\nSession\\QueueingSystemEnabled=true\r\n\r\n'
          '[LegalNotice]\r\nAccepted=true\r\n\r\n'
          '[Preferences]\r\nWebUI\\Enabled=true\r\nWebUI\\Address=127.0.0.1\r\nWebUI\\Port=18182\r\n'
          'WebUI\\Username=moduo\r\nWebUI\\Password_PBKDF2="@ByteArray(abc:def)"\r\nConnection\\ResolvePeerCountries=true\r\n\r\n'
          '[RSS]\r\nAutoDownloader\\DownloadRepacks=true\r\n';
      final text = moQbitPatchDedicatedIni(old);
      final ini = MoQbitIni.parse(text);
      expect(ini.get('BitTorrent', r'Session\QueueingSystemEnabled'), 'false');
      expect(ini.get('Preferences', r'Win32\NeverCheckFileAssocation'), 'true');
      expect(ini.get('WebUI', 'Port'), '18182');
      expect(ini.get('WebUI', 'Username'), 'moduo');
      expect(ini.get('WebUI', 'Password_PBKDF2'), '"@ByteArray(abc:def)"');
      expect(ini.get('Preferences', r'WebUI\Port'), '18182');
      expect(ini.get('Preferences', r'Connection\ResolvePeerCountries'), 'true');
      expect(ini.get('RSS', r'AutoDownloader\DownloadRepacks'), 'true');
      // 原来的行一行不少。
      for (final line in old.split('\r\n').where((l) => l.isNotEmpty && !l.contains('Queueing'))) {
        expect(text, contains(line));
      }
    });

    test('5.3 迁移过的（只剩 [WebUI]）：抄回 [Preferences]；只补一项时另一项不动', () {
      const migrated = '[Meta]\r\nMigrationVersion=12\r\n\r\n[WebUI]\r\nAddress=127.0.0.1\r\nEnabled=true\r\nPort=18190\r\n'
          'Username=moduo\r\nPassword_PBKDF2="@ByteArray(x:y)"\r\n\r\n[BitTorrent]\r\nSession\\QueueingSystemEnabled=true\r\n';
      final keysOnly = MoQbitIni.parse(moQbitPatchDedicatedIni(migrated, queueingOff: false));
      expect(keysOnly.get('Preferences', r'WebUI\Port'), '18190');
      expect(keysOnly.get('Preferences', r'WebUI\Password_PBKDF2'), '"@ByteArray(x:y)"');
      expect(keysOnly.get('WebUI', 'Port'), '18190');
      expect(keysOnly.get('BitTorrent', r'Session\QueueingSystemEnabled'), 'true');
      final queueOnly = MoQbitIni.parse(moQbitPatchDedicatedIni(migrated, keys: false));
      expect(queueOnly.get('BitTorrent', r'Session\QueueingSystemEnabled'), 'false');
      expect(queueOnly.get('Preferences', r'WebUI\Port'), isNull);
      expect(queueOnly.get('Preferences', r'Win32\NeverCheckFileAssocation'), isNull);
    });

    test('新写的 ini 续传 5 分钟、不查对端国家；空白网页界面的目录加引号；测试配置只绑本机', () {
      final plain = MoQbitIni.parse(fresh());
      expect(plain.get('BitTorrent', r'Session\SaveResumeDataInterval'), '5');
      expect(plain.get('Preferences', r'Connection\ResolvePeerCountries'), 'false');
      expect(plain.get('WebUI', 'AlternativeUIEnabled'), isNull);
      expect(plain.get('BitTorrent', r'Session\InterfaceAddress'), isNull);
      final full = MoQbitIni.parse(moQbitDedicatedIni(
          webUiPort: 18182,
          username: 'moduo',
          passwordHash: MoQbitPassword.hash('pw'),
          torrentingPort: 42001,
          savePath: r'D:\M',
          blankUiDir: r'C:\Program Files\摩多, 测试\qbittorrent-nox\blank-ui',
          loopbackOnly: true));
      expect(full.get('WebUI', 'AlternativeUIEnabled'), 'true');
      expect(full.get('WebUI', 'RootFolder'), '"C:/Program Files/摩多, 测试/qbittorrent-nox/blank-ui"');
      expect(full.get('BitTorrent', r'Session\InterfaceAddress'), '127.0.0.1');
      expect(full.get('BitTorrent', r'Session\DHTEnabled'), 'false');
      expect(full.get('Network', 'PortForwardingEnabled'), 'false');
    });

    test('补旧的：只补每次都写的键时，队列和别的不动', () {
      const old = '[BitTorrent]\r\nSession\\QueueingSystemEnabled=true\r\n\r\n[WebUI]\r\nAlternativeUIEnabled=false\r\n';
      final ini = MoQbitIni.parse(moQbitPatchDedicatedIni(old, queueingOff: false, keys: false, blankUiDir: r'D:\x'));
      expect(ini.get('BitTorrent', r'Session\QueueingSystemEnabled'), 'true');
      expect(ini.get('WebUI', 'AlternativeUIEnabled'), 'true');
      expect(ini.get('WebUI', 'RootFolder'), '"D:/x"');
      expect(ini.get('BitTorrent', r'Session\SaveResumeDataInterval'), isNull);
      final nox = MoQbitIni.parse(moQbitPatchDedicatedIni(old, queueingOff: false, keys: false, noxDefaults: true));
      expect(nox.get('BitTorrent', r'Session\SaveResumeDataInterval'), '5');
      expect(nox.get('Preferences', r'Connection\ResolvePeerCountries'), 'false');
    });

    test('两处都有、值不同：不动；用户写过的文件关联键不改', () {
      const both = '[Preferences]\r\nWebUI\\Port=1\r\nWin32\\NeverCheckFileAssocation=false\r\n\r\n[WebUI]\r\nPort=2\r\n';
      final ini = MoQbitIni.parse(moQbitPatchDedicatedIni(both, queueingOff: false));
      expect(ini.get('Preferences', r'WebUI\Port'), '1');
      expect(ini.get('WebUI', 'Port'), '2');
      expect(ini.get('Preferences', r'Win32\NeverCheckFileAssocation'), 'false');
    });
  });
}
