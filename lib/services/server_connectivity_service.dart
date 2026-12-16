import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:nipaplay/services/dandanplay_http_client.dart' as http;
import 'package:nipaplay/services/dandanplay_service.dart';
import 'package:nipaplay/moduo/moduo_services.dart';
import 'package:nipaplay/moduo/net/mo_source_check.dart';
import 'package:nipaplay/utils/network_settings.dart';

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
      // 摩多：上游网关开关关闭（默认）时不检测弹弹play，结果保持「未知」。
      final dandanplayServer = await ModuoServices.isUpstreamGatewayEnabled()
          ? await DandanplayService.getApiBaseUrl()
          : null;
      // 摩多：Bangumi 那一半只在「联网识别」或「找番」开着时测，测的是现在的番剧资料来源，走 MoNet 和集中
      // 出口；两个都关着时不发请求，结果是「未检测」（null）。以前每次启动都请求 api.bgm.tv/v0/subjects/1。
      final results = await Future.wait<bool?>([
        dandanplayServer == null
            ? Future<bool?>.value(null)
            : _checkDandanplay(dandanplayServer),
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

  static String _generateSignature(
    String appId,
    int timestamp,
    String apiPath,
    String appSecret,
  ) {
    final signatureString = '$appId$timestamp$apiPath$appSecret';
    final hash = sha256.convert(utf8.encode(signatureString));
    return base64.encode(hash.bytes);
  }

  Future<bool> _checkDandanplay(String serverUrl) async {
    // Check our gateway itself without spending an upstream API request or
    // reporting a healthy server as offline just because the user logged out.
    if (NetworkSettings.isOfficialServer(serverUrl)) {
      try {
        final response = await http
            .get(Uri.parse('$serverUrl/healthz'))
            .timeout(const Duration(seconds: 8));
        return response.statusCode == 200;
      } catch (_) {
        return false;
      }
    }
    const apiPath = '/api/v2/bangumi/1';
    final uri = Uri.parse('$serverUrl$apiPath');
    try {
      final appSecret = await DandanplayService.getAppSecret();
      final timestamp =
          (DateTime.now().toUtc().millisecondsSinceEpoch / 1000).round();
      final headers = {
        'Accept': 'application/json',
        'User-Agent': DandanplayService.userAgent,
        'X-AppId': DandanplayService.appId,
        'X-Signature': _generateSignature(
          DandanplayService.appId,
          timestamp,
          apiPath,
          appSecret,
        ),
        'X-Timestamp': '$timestamp',
      };
      final response =
          await http.get(uri, headers: headers).timeout(const Duration(seconds: 8));
      return response.statusCode == 200;
    } on TimeoutException {
      return false;
    } catch (e) {
      return false;
    }
  }

}
