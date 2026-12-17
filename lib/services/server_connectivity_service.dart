import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/net/mo_source_check.dart';

class ServerConnectivityService {
  static final ServerConnectivityService instance =
      ServerConnectivityService._internal();

  ServerConnectivityService._internal();

  bool? _dandanplayAvailable;
  bool? _bangumiAvailable;
  bool _isChecking = false;

  bool? get dandanplayAvailable => _dandanplayAvailable;
  bool? get bangumiAvailable => _bangumiAvailable;
  bool get isChecking => _isChecking;

  final ValueNotifier<bool?> dandanplayNotifier = ValueNotifier(null);
  final ValueNotifier<bool?> bangumiNotifier = ValueNotifier(null);
  final ValueNotifier<bool> checkingNotifier = ValueNotifier(false);

  Future<void> initialize() async {
    await checkConnectivity();
  }

  Future<void> checkConnectivity() async {
    if (_isChecking) return;
    _isChecking = true;
    checkingNotifier.value = true;
    _dandanplayAvailable = null;
    _bangumiAvailable = null;
    dandanplayNotifier.value = null;
    bangumiNotifier.value = null;

    try {
      // 摩多：底座的弹弹play 客户端没有服务器，不检测弹弹play，结果保持「未知」。
      // 摩多：Bangumi 那一半只在「联网识别」或「找番」开着时测，测的是现在的番剧资料来源，走 MoNet 和集中
      // 出口；两个都关着时不发请求，结果是「未检测」（null）。以前每次启动都请求 api.bgm.tv/v0/subjects/1。
      final results = await Future.wait<bool?>([
        Future<bool?>.value(null),
        moCheckSourceConnectivity().catchError((Object _) => false),
      ]);

      _dandanplayAvailable = results[0];
      _bangumiAvailable = results[1];
      dandanplayNotifier.value = results[0];
      bangumiNotifier.value = results[1];
    } finally {
      _isChecking = false;
      checkingNotifier.value = false;
    }
  }

}
