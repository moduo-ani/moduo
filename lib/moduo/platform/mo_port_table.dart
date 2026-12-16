import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

/// 这台电脑上已经被占用的本机端口：读系统的连接表（`GetExtendedTcpTable` / `GetExtendedUdpTable`，IPv4 和 IPv6），
/// 不绑任何套接字。给下载器第一次挑端口用：在 0.0.0.0 上试绑会让 Windows 防火墙弹「允许访问」。
///
/// [udp] 为 true 时 TCP 和 UDP 占用的都算。读不出来（不是 Windows、调用失败）时 null，调用方退回只在 127.0.0.1 上试。
Future<Set<int>?> moUsedLocalPorts({required bool udp}) async {
  if (kIsWeb || !Platform.isWindows) return null;
  try {
    final ports = <int>{
      ..._read(_Table.tcp4),
      ..._read(_Table.tcp6),
      if (udp) ..._read(_Table.udp4),
      if (udp) ..._read(_Table.udp6),
    };
    return ports;
  } catch (e) {
    debugPrint('[MoPortTable] 读系统端口表失败: $e');
    return null;
  }
}

/// 在本机 [port] 上监听 TCP 的进程号（测试配置连下载器之前核对对面是不是自己起的那一个）。
/// 读不出来时 null；没人监听时空集合。
Future<Set<int>?> moTcpListenerPids(int port) async {
  if (kIsWeb || !Platform.isWindows) return null;
  try {
    return {
      ...moParseListenerPids(_bytes(_Table.tcp4, _tcpTableOwnerPidListener), port, rowSize: 24, portOffset: 8, pidOffset: 20),
      ...moParseListenerPids(_bytes(_Table.tcp6, _tcpTableOwnerPidListener), port, rowSize: 56, portOffset: 20, pidOffset: 52),
    };
  } catch (e) {
    debugPrint('[MoPortTable] 读监听表失败: $e');
    return null;
  }
}

/// 解析监听表里本机端口是 [port] 的那几行的进程号。
@visibleForTesting
Set<int> moParseListenerPids(Uint8List bytes, int port, {required int rowSize, required int portOffset, required int pidOffset}) {
  if (bytes.length < 4) throw const FormatException('端口表太短');
  final data = ByteData.sublistView(bytes);
  final count = data.getUint32(0, Endian.little);
  if (4 + count * rowSize > bytes.length) throw const FormatException('端口表行数和长度对不上');
  return {
    for (var i = 0; i < count; i++)
      if (data.getUint16(4 + i * rowSize + portOffset, Endian.big) == port) data.getUint32(4 + i * rowSize + pidOffset, Endian.little),
  };
}

/// 一张表的样子：每行多长、本机端口在行里的哪个位置（`*_OWNER_PID` 那几种结构）。
enum _Table {
  /// MIB_TCPROW_OWNER_PID：state, localAddr, localPort, remoteAddr, remotePort, pid。
  tcp4(tcp: true, family: 2, rowSize: 24, portOffset: 8),

  /// MIB_TCP6ROW_OWNER_PID：localAddr[16], localScopeId, localPort, remoteAddr[16], remoteScopeId, remotePort, state, pid。
  tcp6(tcp: true, family: 23, rowSize: 56, portOffset: 20),

  /// MIB_UDPROW_OWNER_PID：localAddr, localPort, pid。
  udp4(tcp: false, family: 2, rowSize: 12, portOffset: 4),

  /// MIB_UDP6ROW_OWNER_PID：localAddr[16], localScopeId, localPort, pid。
  udp6(tcp: false, family: 23, rowSize: 28, portOffset: 20);

  const _Table({required this.tcp, required this.family, required this.rowSize, required this.portOffset});
  final bool tcp;
  final int family;
  final int rowSize;
  final int portOffset;
}

/// 解析一张表：开头一个 DWORD 是行数，后面一行接一行；端口是网络字节序，放在那个 DWORD 的低 16 位。
@visibleForTesting
Set<int> moParsePortTable(Uint8List bytes, {required int rowSize, required int portOffset}) {
  if (bytes.length < 4) throw const FormatException('端口表太短');
  final data = ByteData.sublistView(bytes);
  final count = data.getUint32(0, Endian.little);
  if (4 + count * rowSize > bytes.length) throw const FormatException('端口表行数和长度对不上');
  return {
    for (var i = 0; i < count; i++) data.getUint16(4 + i * rowSize + portOffset, Endian.big),
  }..remove(0);
}

/// 测试用：照真表的格式拼一张（只填端口）。
@visibleForTesting
Uint8List moDebugPortTable(List<int> ports, {required int rowSize, required int portOffset}) {
  final bytes = Uint8List(4 + ports.length * rowSize);
  final data = ByteData.sublistView(bytes)..setUint32(0, ports.length, Endian.little);
  for (final (i, p) in ports.indexed) {
    data.setUint16(4 + i * rowSize + portOffset, p, Endian.big);
  }
  return bytes;
}

typedef _GetTableNative = Uint32 Function(Pointer<Uint8> table, Pointer<Uint32> size, Int32 order, Uint32 af, Int32 tableClass, Uint32 reserved);
typedef _GetTableDart = int Function(Pointer<Uint8> table, Pointer<Uint32> size, int order, int af, int tableClass, int reserved);

const _errorInsufficientBuffer = 122;
const _tcpTableOwnerPidAll = 5;
const _tcpTableOwnerPidListener = 3;
const _udpTableOwnerPid = 1;

DynamicLibrary? _iphlpapi;

Set<int> _read(_Table t) =>
    moParsePortTable(_bytes(t, t.tcp ? _tcpTableOwnerPidAll : _udpTableOwnerPid), rowSize: t.rowSize, portOffset: t.portOffset);

Uint8List _bytes(_Table t, int cls) {
  final lib = _iphlpapi ??= DynamicLibrary.open('iphlpapi.dll');
  final fn = lib.lookupFunction<_GetTableNative, _GetTableDart>(t.tcp ? 'GetExtendedTcpTable' : 'GetExtendedUdpTable');
  final size = calloc<Uint32>();
  try {
    // 先问要多大，再取；两次之间表变大了就再来一次。
    for (var attempt = 0; attempt < 4; attempt++) {
      final r0 = fn(nullptr, size, 0, t.family, cls, 0);
      if (r0 != _errorInsufficientBuffer && r0 != 0) throw StateError('${t.name} 取大小失败 $r0');
      final want = size.value + 1024;
      final buf = calloc<Uint8>(want);
      try {
        size.value = want;
        final r = fn(buf, size, 0, t.family, cls, 0);
        if (r == _errorInsufficientBuffer) continue;
        if (r != 0) throw StateError('${t.name} 读表失败 $r');
        return Uint8List.fromList(buf.asTypedList(size.value));
      } finally {
        calloc.free(buf);
      }
    }
    throw StateError('${t.name} 表一直在变大');
  } finally {
    calloc.free(size);
  }
}
