import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:nipaplay/moduo/moduo_services.dart';
import 'package:nipaplay/pages/account/account_page_view_model.dart';
import 'package:nipaplay/media_library/adaptive_media_library_primitives.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_button.dart';
import 'package:nipaplay/themes/nipaplay/widgets/large_screen_mode_scope.dart';
import 'package:nipaplay/themes/nipaplay/widgets/large_screen_page_scaffold.dart';
import 'package:nipaplay/utils/app_accent_color.dart';
import 'package:nipaplay/utils/globals.dart' as globals;

class DesktopAccountView extends StatelessWidget {
  const DesktopAccountView({
    super.key,
    required this.data,
    required this.userActivity,
  });

  final AccountPageViewModel data;
  final Widget userActivity;

  @override
  Widget build(BuildContext context) {
    final dividerColor =
        AccountPalette.of(context).dividerStrokeColorDefault;
    // 摩多不用弹弹play 账号（ModuoServices.dandanplayAccountAllowed）：只留 Bangumi 一栏。
    final dandanplay = ModuoServices.dandanplayAccountAllowed;
    final content = !dandanplay
        ? _MoAccountPageFrame(data: data.bangumi)
        : Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: _DesktopDandanplayAccountSection(
            data: data.dandanplay,
            userActivity: userActivity,
          ),
        ),
        Container(
          width: 1,
          margin: const EdgeInsets.symmetric(horizontal: 16),
          color: dividerColor,
        ),
        Expanded(
          child: _DesktopBangumiAccountSection(data: data.bangumi),
        ),
      ],
    );

    if (NipaplayLargeScreenModeScope.isActiveOf(context)) {
      return NipaplayLargeScreenPageScaffold(
        title: '个人中心',
        subtitle: dandanplay ? '弹弹play、Bangumi 与观看记录' : 'Bangumi',
        padding: const EdgeInsets.fromLTRB(30, 24, 30, 30),
        headerBottomSpacing: 16,
        child: content,
      );
    }

    // 输入框、图标按钮要求祖先里有 Material（原来的 fluent 页面不要求）。
    return Material(
      type: MaterialType.transparency,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: content,
      ),
    );
  }
}

class _DesktopDandanplayAccountSection extends StatelessWidget {
  const _DesktopDandanplayAccountSection({
    required this.data,
    required this.userActivity,
  });

  final DandanplayAccountViewModel data;
  final Widget userActivity;

  @override
  Widget build(BuildContext context) {
    if (!data.isLoggedIn) {
      final actions = data.actions;
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _DesktopAccountCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _DesktopSectionTitle(
                    text: DandanplayAccountViewModel.signedOutTitle,
                  ),
                  SizedBox(height: 8),
                  _DesktopSecondaryText(
                    DandanplayAccountViewModel.signedOutDescription,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _DesktopAccountCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _DesktopActionButton(action: actions[0]),
                  const SizedBox(height: 12),
                  _DesktopActionButton(action: actions[1]),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final actions = data.actions;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DesktopAccountCard(
          child: Row(
            children: [
              _DesktopAvatar(
                username: data.username,
                avatarUrl: data.avatarUrl,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _DesktopSectionTitle(text: data.username),
                    const SizedBox(height: 4),
                    const _DesktopSecondaryText('弹弹play账号'),
                  ],
                ),
              ),
              _DesktopActionButton(action: actions[0], compact: true),
              const SizedBox(width: 8),
              _DesktopActionButton(action: actions[1], compact: true),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: userActivity,
          ),
        ),
      ],
    );
  }
}

class _DesktopBangumiAccountSection extends StatelessWidget {
  const _DesktopBangumiAccountSection({required this.data});

  final BangumiAccountViewModel data;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildStatusCard(context),
          const SizedBox(height: 16),
          if (!globals.isTelevision && ModuoServices.dandanplayAccountAllowed) ...[
            _buildDandanCard(context),
            const SizedBox(height: 16),
          ],
          _buildTokenCard(context),
          const SizedBox(height: 16),
          _buildSyncCard(),
        ],
      ),
    );
  }

  Widget _buildStatusCard(BuildContext context) {
    final accent = data.isAuthorized
        ? AccountPalette.successPrimaryColor
        : AccountPalette.of(context).textFillColorSecondary;
    return _DesktopAccountCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.cloud_upload_outlined, color: accent, size: 28),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _DesktopSectionTitle(
                        text: data.connectionTitle,
                        color: accent,
                      ),
                    ),
                    _DesktopHelpButton(onPressed: data.onOpenNipaplayHelp),
                  ],
                ),
                const SizedBox(height: 4),
                _DesktopSecondaryText(data.connectionSubtitle),
                if (data.lastSyncTime != null) ...[
                  const SizedBox(height: 8),
                  _DesktopSecondaryText(
                    '上次同步：${_formatTime(data.lastSyncTime!)}',
                    fontSize: 12,
                  ),
                ],
                if (data.isSyncing) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          data.syncStatus.isEmpty ? '同步中...' : data.syncStatus,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDandanCard(BuildContext context) {
    final expiresAt = data.dandanLinkedExpireTime;
    const warningColor = AccountPalette.warningPrimaryColor;
    return _DesktopAccountCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: _DesktopSectionTitle(
                  text: BangumiAccountViewModel.dandanTitle,
                ),
              ),
              _DesktopHelpButton(onPressed: data.onOpenDandanHelp),
            ],
          ),
          const SizedBox(height: 12),
          _DesktopSecondaryText(
            data.dandanStatusText,
            color: data.isDandanAuthorizationExpired ? warningColor : null,
          ),
          if (expiresAt != null) ...[
            const SizedBox(height: 8),
            _DesktopSecondaryText(
              '授权过期时间：${_formatTime(expiresAt)}',
              fontSize: 12,
              color: data.isDandanAuthorizationExpired ? warningColor : null,
            ),
          ],
          if (data.isDandanAuthorizationExpired) ...[
            const SizedBox(height: 6),
            const _DesktopSecondaryText(
              '授权已过期或续期失败，请重新授权。',
              fontSize: 12,
              color: warningColor,
            ),
          ],
          const SizedBox(height: 14),
          _DesktopActionButton(action: data.requestDandanAuthAction),
          const SizedBox(height: 10),
          _DesktopActionButton(action: data.manageDandanAction),
          const SizedBox(height: 10),
          _DesktopActionButton(action: data.refreshDandanAction),
          const SizedBox(height: 8),
          const _DesktopSecondaryText(
            BangumiAccountViewModel.dandanDescription,
            fontSize: 12,
          ),
        ],
      ),
    );
  }

  Widget _buildTokenCard(BuildContext context) {
    final actions = data.tokenActions;
    return _DesktopAccountCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _DesktopSectionTitle(text: BangumiAccountViewModel.tokenTitle),
          const SizedBox(height: 12),
          const _DesktopSecondaryText(
            BangumiAccountViewModel.tokenDescription,
          ),
          const SizedBox(height: 12),
          if (NipaplayLargeScreenModeScope.isActiveOf(context))
            AdaptiveMediaTextField(
              controller: data.tokenController,
              obscureText: true,
              remoteInputTitle: BangumiAccountViewModel.tokenTitle,
              remoteInputFieldId: 'bangumi_access_token',
              remoteInputRequired: true,
              cursorColor: AppAccentColors.current,
              style: TextStyle(
                color: AccountPalette.of(context)
                    .textFillColorPrimary,
                fontSize: 15,
              ),
              decoration: InputDecoration(
                hintText: BangumiAccountViewModel.tokenPlaceholder,
                hintStyle: TextStyle(
                  color: AccountPalette.of(context)
                      .textFillColorSecondary,
                ),
                filled: true,
                fillColor: AccountPalette.of(context)
                    .controlFillColorDefault,
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(
                    color: AccountPalette.of(context)
                        .controlStrokeColorDefault,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(
                    color: AppAccentColors.current,
                    width: 2,
                  ),
                ),
              ),
            )
          else
            TextField(
              controller: data.tokenController,
              obscureText: true,
              enabled: !data.isLoading,
              decoration: const InputDecoration(
                hintText: BangumiAccountViewModel.tokenPlaceholder,
                isDense: true,
              ),
            ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: _DesktopActionButton(action: actions[0])),
              const SizedBox(width: 12),
              Expanded(child: _DesktopActionButton(action: actions[1])),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: _DesktopActionButton(
              action: AccountActionViewModel(
                id: 'token-help',
                label: BangumiAccountViewModel.tokenHelpLabel,
                onPressed: data.onOpenTokenPage,
                role: AccountActionRole.plain,
              ),
              compact: true,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSyncCard() {
    final actions = data.syncActions;
    return _DesktopAccountCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _DesktopSectionTitle(
              text: BangumiAccountViewModel.actionsTitle),
          const SizedBox(height: 16),
          for (var index = 0; index < actions.length; index++) ...[
            _DesktopActionButton(action: actions[index]),
            if (index != actions.length - 1) const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }

  String _formatTime(DateTime time) =>
      DateFormat('yyyy-MM-dd HH:mm').format(time);
}

class _DesktopAccountCard extends StatelessWidget {
  const _DesktopAccountCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final resources = AccountPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: resources.cardBackgroundFillColorDefault,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: resources.cardStrokeColorDefault),
      ),
      child: child,
    );
  }
}

class _DesktopSectionTitle extends StatelessWidget {
  const _DesktopSectionTitle({required this.text, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        color: color ??
            AccountPalette.of(context).textFillColorPrimary,
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _DesktopSecondaryText extends StatelessWidget {
  const _DesktopSecondaryText(
    this.text, {
    this.fontSize = 14,
    this.color,
  });

  final String text;
  final double fontSize;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        color: color ??
            AccountPalette.of(context).textFillColorSecondary,
        fontSize: fontSize,
      ),
    );
  }
}

class _DesktopActionButton extends StatelessWidget {
  const _DesktopActionButton({
    required this.action,
    this.compact = false,
  });

  final AccountActionViewModel action;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final disabled = action.onPressed == null;
    final button = BlurButton(
      icon: _iconFor(action.id),
      text: action.label,
      flatStyle: true,
      hoverScale: 1.06,
      onTap: action.onPressed ?? () {},
    );
    return IgnorePointer(
      ignoring: disabled,
      child: Opacity(
        opacity: disabled ? 0.5 : 1,
        child:
            compact ? button : SizedBox(width: double.infinity, child: button),
      ),
    );
  }

  IconData _iconFor(String id) {
    switch (id) {
      case 'login':
        return Icons.login;
      case 'register':
        return Icons.person_add_alt;
      case 'logout':
        return Icons.logout;
      case 'delete-account':
      case 'clear-token':
        return Icons.delete_outline;
      case 'save-token':
        return Icons.save_outlined;
      case 'dandan-authorize':
      case 'dandan-manage':
      case 'token-help':
        return Icons.link;
      case 'dandan-refresh':
      case 'incremental-sync':
      case 'full-sync':
        return Icons.sync;
      case 'test-connection':
        return Icons.wifi;
      case 'clear-sync-cache':
        return Icons.clear;
      default:
        return Icons.manage_accounts_outlined;
    }
  }
}

class _DesktopHelpButton extends StatelessWidget {
  const _DesktopHelpButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '查看说明',
      child: IconButton(
        icon: const Icon(Icons.help_outline, size: 16),
        visualDensity: VisualDensity.compact,
        onPressed: onPressed,
      ),
    );
  }
}

class _DesktopAvatar extends StatelessWidget {
  const _DesktopAvatar({required this.username, required this.avatarUrl});

  final String username;
  final String? avatarUrl;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: 56,
      height: 56,
      alignment: Alignment.center,
      color: AccountPalette.of(context)
          .cardBackgroundFillColorSecondary,
      child: Text(
        username.isEmpty ? '?' : username.characters.first.toUpperCase(),
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
      ),
    );
    return ClipOval(
      child: avatarUrl == null
          ? fallback
          : Image.network(
              avatarUrl!,
              width: 56,
              height: 56,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => fallback,
            ),
    );
  }
}

/// 摩多不用弹弹play 账号时的个人中心过渡版：页头「个人中心」，内容
/// 最宽 760、靠左，和设置页内容区一样宽。卡片还是旧样子，等重做时一起换。
class _MoAccountPageFrame extends StatelessWidget {
  const _MoAccountPageFrame({required this.data});

  final BangumiAccountViewModel data;

  @override
  Widget build(BuildContext context) {
    final resources = AccountPalette.of(context);
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                '个人中心',
                key: const ValueKey('mo-account-title'),
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: resources.textFillColorPrimary,
                ),
              ),
            ),
            Expanded(child: _DesktopBangumiAccountSection(data: data)),
          ],
        ),
      ),
    );
  }
}

/// 账户页和观看记录用的几种颜色。原来取自 fluent_ui 的主题资源，名字和值照抄（深浅两套）。
class AccountPalette {
  const AccountPalette._(this._dark);

  final bool _dark;

  static AccountPalette of(BuildContext context) =>
      AccountPalette._(Theme.of(context).brightness == Brightness.dark);

  static const Color successPrimaryColor = Color(0xFF107C10);
  static const Color warningPrimaryColor = Color(0xFFD83B01);

  Color get textFillColorPrimary =>
      _dark ? const Color(0xFFFFFFFF) : const Color(0xE4000000);
  Color get textFillColorSecondary =>
      _dark ? const Color(0xC5FFFFFF) : const Color(0x9E000000);
  Color get controlFillColorDefault =>
      _dark ? const Color(0x0FFFFFFF) : const Color(0xB3FFFFFF);
  Color get controlStrokeColorDefault =>
      _dark ? const Color(0x12FFFFFF) : const Color(0x0F000000);
  Color get cardBackgroundFillColorDefault =>
      _dark ? const Color(0x0DFFFFFF) : const Color(0xB3FFFFFF);
  Color get cardBackgroundFillColorSecondary =>
      _dark ? const Color(0x08FFFFFF) : const Color(0x80F6F6F6);
  Color get cardStrokeColorDefault =>
      _dark ? const Color(0x19000000) : const Color(0x0F000000);
  Color get dividerStrokeColorDefault =>
      _dark ? const Color(0x15FFFFFF) : const Color(0x0F000000);
}
