import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/settings/adaptive_settings_scope.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';

/// 设置页里的表单件：带名字的输入框（`.field`）、令牌输入框、填一项的对话框、
/// 以及把底座的设置内容原样放进新页面的外框。

/// `.field`：上面名字（13，`text.secondary`），中间输入框，下面一句提示（12，
/// `text.tertiary`）；出错时提示换成红色的错误。
class MoField extends StatelessWidget {
  const MoField({
    super.key,
    required this.label,
    required this.child,
    this.hint,
    this.error,
  });

  final String label;
  final Widget child;
  final String? hint;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final note = error ?? hint;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: MoText.bodySm.copyWith(color: c.textSecondary)),
        const SizedBox(height: MoSpace.s3),
        child,
        if (note != null && note.isNotEmpty) ...[
          const SizedBox(height: MoSpace.s3),
          Text(
            note,
            style: MoText.caption.copyWith(
                color: error != null ? c.statusDanger : c.textTertiary),
          ),
        ],
      ],
    );
  }
}

/// 令牌 / 密码输入框：默认遮住，右边「粘贴」和显示 / 隐藏（和
/// Bangumi 令牌输入框一样）。
class MoSecretInput extends StatefulWidget {
  const MoSecretInput({
    super.key,
    required this.controller,
    this.hint,
    this.error = false,
    this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
    this.inputKey,
  });

  final TextEditingController controller;
  final String? hint;
  final bool error;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final Key? inputKey;

  @override
  State<MoSecretInput> createState() => _MoSecretInputState();
}

class _MoSecretInputState extends State<MoSecretInput> {
  bool _visible = false;

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) return;
    widget.controller.text = text;
    widget.controller.selection =
        TextSelection.collapsed(offset: text.length);
    widget.onChanged?.call(text);
  }

  @override
  Widget build(BuildContext context) {
    return MoTextInput(
      key: widget.inputKey,
      controller: widget.controller,
      hint: widget.hint,
      obscure: !_visible,
      error: widget.error,
      mono: true,
      autofocus: widget.autofocus,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          MoButton(
            label: '粘贴',
            kind: MoButtonKind.ghost,
            small: true,
            onTap: () => unawaited(_paste()),
          ),
          MoIconButton(
            icon: _visible
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
            tooltip: _visible ? '隐藏' : '显示',
            small: true,
            onTap: () => setState(() => _visible = !_visible),
          ),
        ],
      ),
    );
  }
}

/// 填一项的对话框（端口、服务器地址、User-Agent 这类）。[validate] 返回错误文字时
/// 不关、在输入框下面显示红字。返回填的值；取消返回 null。
Future<String?> moPromptText(
  BuildContext context, {
  required String title,
  required String label,
  String initialValue = '',
  String? hint,
  String? placeholder,
  String confirmLabel = '保存',
  String? Function(String value)? validate,
  bool allowEmpty = true,
}) {
  return showInViewDialog<String>(
    context: context,
    barrierColor: context.mo.scrimModal,
    builder: (context) => _MoPromptDialog(
      title: title,
      label: label,
      initialValue: initialValue,
      hint: hint,
      placeholder: placeholder,
      confirmLabel: confirmLabel,
      validate: validate,
      allowEmpty: allowEmpty,
    ),
  );
}

class _MoPromptDialog extends StatefulWidget {
  const _MoPromptDialog({
    required this.title,
    required this.label,
    required this.initialValue,
    required this.hint,
    required this.placeholder,
    required this.confirmLabel,
    required this.validate,
    required this.allowEmpty,
  });

  final String title;
  final String label;
  final String initialValue;
  final String? hint;
  final String? placeholder;
  final String confirmLabel;
  final String? Function(String value)? validate;
  final bool allowEmpty;

  @override
  State<_MoPromptDialog> createState() => _MoPromptDialogState();
}

class _MoPromptDialogState extends State<_MoPromptDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialValue);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty && !widget.allowEmpty) {
      setState(() => _error = '不能留空');
      return;
    }
    final error = widget.validate?.call(value);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return MoDialogFrame(
      width: MoSize.layout.dialogWidthSm,
      title: widget.title,
      onSubmit: _submit,
      body: MoField(
        label: widget.label,
        hint: widget.hint,
        error: _error,
        child: MoTextInput(
          key: const ValueKey('mo-prompt-input'),
          controller: _controller,
          hint: widget.placeholder,
          autofocus: true,
          error: _error != null,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _submit(),
        ),
      ),
      actions: [
        MoButton(
          label: '取消',
          kind: MoButtonKind.ghost,
          onTap: () => Navigator.of(context).pop(),
        ),
        MoButton(
          key: const ValueKey('mo-prompt-ok'),
          label: widget.confirmLabel,
          kind: MoButtonKind.primary,
          onTap: _submit,
        ),
      ],
    );
  }
}

/// 把底座的一页设置内容原样放进新设置页（稿子没画、底座的对话框是私有类、
/// 暂时不能拆成摩多的行的页面：备份和恢复、插件）。上面照样是摩多的标题和
/// 一句说明，下面是底座的内容（它自己滚动）。
class MoEmbeddedSettingsBody extends StatelessWidget {
  const MoEmbeddedSettingsBody({
    super.key,
    required this.title,
    this.lead,
    required this.child,
  });

  final String title;
  final String? lead;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    const layout = MoSize.layout;
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxWidth: layout.readingMaxWidth + moContentPaddingX(context) * 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(moContentPaddingX(context),
                  layout.contentPaddingTop, moContentPaddingX(context), MoSpace.s5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(title,
                      style: MoText.titleLg.copyWith(
                          color: c.textPrimary, fontWeight: MoFont.bold)),
                  if (lead != null) ...[
                    const SizedBox(height: MoSpace.s2),
                    Text(lead!,
                        style: MoText.bodySm.copyWith(color: c.textSecondary)),
                  ],
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(
                    horizontal: moContentPaddingX(context) - MoSpace.s5),
                child: AdaptiveSettingsScope(
                  style: AdaptiveSettingsStyle.desktopTablet,
                  child: child,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
