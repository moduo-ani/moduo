import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/home/mo_home_text.dart';
import 'package:nipaplay/moduo/shell/mo_open_file.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';

/// 「打开链接」对话框：560 宽，一个 40 高的输入框，
/// 下面一行说明；取消在左、播放在右。`Esc` 取消，`Enter` 播放。
/// [onPlay] 默认是 [moPlayVideoLink]，测试时可以换掉。
Future<void> moShowOpenLinkDialog(
  BuildContext context, {
  Future<bool> Function(String url)? onPlay,
}) async {
  final url = await showInViewDialog<String>(
    context: context,
    barrierColor: context.mo.scrimModal,
    builder: (context) => const MoOpenLinkDialog(),
  );
  if (url == null || !context.mounted) return;
  try {
    await (onPlay ?? moPlayVideoLink)(url);
  } catch (e) {
    debugPrint('[MoHome] 播放链接失败: $e');
    if (context.mounted) BlurSnackBar.show(context, MoHomeText.playLinkFailed(e));
  }
}

class MoOpenLinkDialog extends StatefulWidget {
  const MoOpenLinkDialog({super.key});

  @override
  State<MoOpenLinkDialog> createState() => _MoOpenLinkDialogState();
}

class _MoOpenLinkDialogState extends State<MoOpenLinkDialog> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
    unawaited(_prefillFromClipboard());
  }

  /// 剪贴板里正好是一个链接时预先填上（底座的输入链接也会读剪贴板）。
  Future<void> _prefillFromClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      if (!mounted || _controller.text.isNotEmpty) return;
      if (moParseVideoLink(text) != null) {
        _controller.text = text;
        _controller.selection =
            TextSelection(baseOffset: 0, extentOffset: text.length);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final uri = moParseVideoLink(_controller.text);
    if (uri == null) {
      setState(() => _error = true);
      _focus.requestFocus();
      return;
    }
    Navigator.of(context).pop(_controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final focused = _focus.hasFocus;
    final borderColor = _error
        ? c.statusDanger
        : focused
            ? c.accentDefault
            : c.borderDefault;
    final input = AnimatedContainer(
      duration: MoMotion.instant,
      height: MoSize.control.heightLg,
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5),
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        border: Border.all(color: borderColor, width: _error || focused ? 2 : 1),
        borderRadius: BorderRadius.circular(MoRadius.md),
      ),
      child: Row(
        children: [
          Icon(Icons.link_rounded, size: MoSize.icon.sm, color: c.textTertiary),
          const SizedBox(width: MoSpace.s4),
          Expanded(
            child: TextField(
              key: const ValueKey('mo-open-link-input'),
              controller: _controller,
              focusNode: _focus,
              autofocus: true,
              onSubmitted: (_) => _submit(),
              onChanged: (_) {
                if (_error) setState(() => _error = false);
              },
              cursorColor: c.accentDefault,
              style: MoText.bodySm.copyWith(color: c.textPrimary),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: 'https://',
                hintStyle: MoText.bodySm.copyWith(color: c.textTertiary),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
        ],
      ),
    );

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).pop(),
      },
      child: Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.all(MoSpace.s8),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: MoSize.layout.dialogWidthMd),
          child: Container(
            decoration: BoxDecoration(
              color: c.surfaceOverlay,
              border: Border.all(color: c.borderDefault),
              borderRadius: BorderRadius.circular(MoRadius.xl),
              boxShadow: context.moShadows.dialog,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                      MoSpace.s8, MoSpace.s7, MoSpace.s8, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          MoHomeText.openLink,
                          style: MoText.title.copyWith(
                            color: c.textPrimary,
                            fontWeight: MoFont.bold,
                          ),
                        ),
                      ),
                      MoIconButton(
                        icon: Icons.close_rounded,
                        tooltip: '${MoHomeText.close}  Esc',
                        small: true,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                      MoSpace.s8, MoSpace.s4, MoSpace.s8, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      input,
                      const SizedBox(height: MoSpace.s3),
                      Text(
                        _error ? MoHomeText.linkInvalid : MoHomeText.linkHint,
                        style: MoText.caption.copyWith(
                          color: _error ? c.statusDanger : c.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                      MoSpace.s8, MoSpace.s8, MoSpace.s8, MoSpace.s7),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      MoButton(
                        label: MoHomeText.cancel,
                        kind: MoButtonKind.ghost,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: MoSpace.s4),
                      MoButton(
                        key: const ValueKey('mo-open-link-play'),
                        label: MoHomeText.play,
                        kind: MoButtonKind.primary,
                        icon: Icons.play_arrow_rounded,
                        onTap: _submit,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
