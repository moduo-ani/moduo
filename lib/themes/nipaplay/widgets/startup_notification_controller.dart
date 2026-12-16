import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';

class StartupNotificationController {
  static final math.Random _random = math.Random();
  static bool _hasShown = false;
  static bool _isScheduled = false;

  static const List<String> _genericMessages = [
    '欢迎回来，祝你观影愉快！',
    '嗨，准备好追番了吗？',
    '今天也要好好放松一下～',
    '摩多已就绪，开始播放吧。',
    '愿你有个愉快的观影时光。',
    '欢迎使用摩多！',
    '从一部好番开始今天吧。',
    '追番时间到～',
    '新的播放旅程开始啦！',
  ];

  static const List<String> _timeGreetingTemplates = [
    '{greet}，欢迎回来！',
    '{greet}，准备好追番了吗？',
    '{greet}，祝你观影愉快！',
    '{greet}，摩多已就绪。',
  ];

  static String _resolveGreeting(DateTime now) {
    final hour = now.hour;
    if (hour >= 5 && hour < 11) {
      return '早上好';
    }
    if (hour >= 11 && hour < 14) {
      return '中午好';
    }
    if (hour >= 14 && hour < 18) {
      return '下午好';
    }
    if (hour >= 18 && hour < 23) {
      return '晚上好';
    }
    return '夜深了';
  }

  /// 摩多：有更要紧的提示（比如启动文件找不到）时，不再弹启动问候，
  /// 免得问候把那条提示顶掉（同一时间只显示一条提示）。
  static void suppress() => _hasShown = true;

  static void schedule(
    BuildContext context, {
    Duration delay = const Duration(milliseconds: 500),
    bool Function()? isMounted,
  }) {
    if (_hasShown || _isScheduled) return;
    _isScheduled = true;
    Future.delayed(delay, () async {
      _isScheduled = false;
      if (_hasShown) return;
      if (isMounted != null && !isMounted()) return;
      await _showRandomMessage(context, isMounted: isMounted);
    });
  }

  static Future<void> _showRandomMessage(
    BuildContext context, {
    bool Function()? isMounted,
  }) async {
    if (isMounted != null && !isMounted()) return;
    final now = DateTime.now();
    final options = <_MessagePayload>[
      for (final message in _genericMessages) _MessagePayload(message),
      for (final template in _timeGreetingTemplates)
        _MessagePayload(template, usesGreeting: true),
    ];
    final payload = options[_random.nextInt(options.length)];
    final content = payload.usesGreeting
        ? payload.content.replaceFirst('{greet}', _resolveGreeting(now))
        : payload.content;
    BlurSnackBar.show(context, content);
    _hasShown = true;
  }
}

class _MessagePayload {
  final String content;
  final bool usesGreeting;

  const _MessagePayload(
    this.content, {
    this.usesGreeting = false,
  });
}
