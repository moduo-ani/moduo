import 'dart:typed_data';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/platform/mo_port_table.dart';

void main() {
  group('系统端口表（防火墙不弹窗地挑端口）', () {
    test('按真表的格式解析：行数、每行长度、网络字节序的端口；0 不算', () {
      for (final (row, off) in [(24, 8), (56, 20), (12, 4), (28, 20)]) {
        final t = moDebugPortTable([51413, 18180, 0, 443], rowSize: row, portOffset: off);
        expect(moParsePortTable(t, rowSize: row, portOffset: off), {51413, 18180, 443});
      }
    });

    test('监听表：端口对上的那几行的进程号（IPv4 一行 24 字节、进程号在 20；IPv6 一行 56、在 52）', () {
      for (final (row, portOff, pidOff) in const [(24, 8, 20), (56, 20, 52)]) {
        final rows = [(18181, 111), (18380, 222), (18181, 333)];
        final bytes = Uint8List(4 + rows.length * row);
        final d = ByteData.sublistView(bytes)..setUint32(0, rows.length, Endian.little);
        for (final (i, (port, pid)) in rows.indexed) {
          d.setUint16(4 + i * row + portOff, port, Endian.big);
          d.setUint32(4 + i * row + pidOff, pid, Endian.little);
        }
        expect(moParseListenerPids(bytes, 18181, rowSize: row, portOffset: portOff, pidOffset: pidOff), {111, 333});
        expect(moParseListenerPids(bytes, 18999, rowSize: row, portOffset: portOff, pidOffset: pidOff), isEmpty);
      }
    });

    test('真读这台电脑：自己开着监听的端口，监听表里是自己的进程号', () async {
      final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      try {
        final pids = await moTcpListenerPids(s.port);
        if (pids != null) expect(pids, contains(pid));
      } finally {
        await s.close();
      }
    }, skip: !Platform.isWindows);

    test('表坏了（太短、行数对不上）时抛出，调用方退回只在 127.0.0.1 上试', () {
      final t = moDebugPortTable([1, 2, 3], rowSize: 24, portOffset: 8);
      expect(() => moParsePortTable(t.sublist(0, 30), rowSize: 24, portOffset: 8), throwsFormatException);
      expect(() => moParsePortTable(t.sublist(0, 2), rowSize: 24, portOffset: 8), throwsFormatException);
    });

    test('真读这台电脑：本机开着的 TCP、UDP 端口都在表里', () async {
      final tcp = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final udp = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await tcp.close();
        udp.close();
      });
      final onlyTcp = await moUsedLocalPorts(udp: false);
      final both = await moUsedLocalPorts(udp: true);
      expect(onlyTcp, isNotNull);
      expect(onlyTcp, contains(tcp.port));
      expect(both, containsAll([tcp.port, udp.port]));
    }, skip: !Platform.isWindows);
  });
}
