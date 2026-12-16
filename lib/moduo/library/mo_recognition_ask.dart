import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';

/// 识别关着时的提示（免得让人以为识别坏了）。识别默认开、不再先问，这一条留给自己关掉识别的人。
abstract final class MoRecognitionAskText {
  static const off = '识别未开启';
  static const body = '开启识别会发送番名、季和集数，不发送文件名和路径';
  static const yes = '开启';
}

/// 识别关着、又有没认出来的文件：媒体库脚上写「识别未开启」，不写未识别的个数。
bool moRecognitionOff(MoRecognitionSettings s, int unrecognized) => s.loaded && !s.enabled && unrecognized > 0;

/// 「未识别的文件」页最上面那一条：识别关着、又有没认出来的文件时一直在，只有「开启」；开了以后识别自己马上把现有的
/// 认一遍。
class MoRecognitionOffNotice extends StatefulWidget {
  const MoRecognitionOffNotice({super.key, required this.unrecognized, this.settings, this.padding = EdgeInsets.zero});

  final int unrecognized;
  final MoRecognitionSettings? settings;
  final EdgeInsets padding;

  @override
  State<MoRecognitionOffNotice> createState() => _MoRecognitionOffNoticeState();
}

class _MoRecognitionOffNoticeState extends State<MoRecognitionOffNotice> {
  MoRecognitionSettings get _s => widget.settings ?? MoRecognitionSettings.instance;

  @override
  void initState() {
    super.initState();
    if (!_s.loaded) unawaited(_s.load());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _s,
      builder: (context, _) {
        if (!moRecognitionOff(_s, widget.unrecognized)) return const SizedBox.shrink();
        final c = context.mo;
        return Padding(
          padding: widget.padding,
          child: Container(
            key: const ValueKey('mo-recognition-off'),
            padding: const EdgeInsets.fromLTRB(MoSpace.s5, MoSpace.s4, MoSpace.s4, MoSpace.s4),
            decoration: BoxDecoration(
              color: c.surfaceSunken,
              border: Border.all(color: c.borderSubtle),
              borderRadius: BorderRadius.circular(MoRadius.lg),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Text(MoRecognitionAskText.off, style: MoText.bodySm.copyWith(color: c.textPrimary)),
              const SizedBox(height: MoSpace.s2),
              Text(MoRecognitionAskText.body, style: MoText.caption.copyWith(color: c.textSecondary)),
              const SizedBox(height: MoSpace.s4),
              Align(
                alignment: Alignment.centerRight,
                child: MoButton(
                  key: const ValueKey('mo-recognition-on'),
                  label: MoRecognitionAskText.yes,
                  small: true,
                  onTap: () => unawaited(_s.setEnabled(true)),
                ),
              ),
            ]),
          ),
        );
      },
    );
  }
}
