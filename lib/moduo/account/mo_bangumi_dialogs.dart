import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_account.dart';
import 'package:nipaplay/moduo/settings/mo_settings_network.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/tracking/mo_bangumi_sync.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';
import 'package:url_launcher/url_launcher.dart';

/// 连接 Bangumi 相关的文字。
abstract final class MoBgmText {
  static const connect = '连接 Bangumi';
  static const step1 = '在 Bangumi 上生成一个访问令牌';
  static const step1Body = '登录 Bangumi，在「个人令牌」页新建一个。有效期最长 365 天，到期后需要更换。';
  static const openTokenPage = '打开令牌页面';
  static const tokenPageUrl = 'https://next.bgm.tv/demo/access-token';
  static const tokenPageShort = 'next.bgm.tv/demo/access-token';
  static const needProxy = '打不开时需要先设置代理';
  static const step2 = '把令牌粘贴到这里';
  static const paste = '粘贴';
  static const tokenNote = '令牌只保存在本机，不显示明文；可随时断开';
  static const validity = '有效期';
  static const validityNote = '与生成时所选一致，用于到期提醒';
  static const invalid = '令牌无效。可能没有复制完整，或已到期';
  static const unreachable = '连不上 Bangumi，没能验证令牌';
  static const failed = '没能连接，请再试一次';
  static const connected = '已连接 Bangumi';
  static const cancel = '取消';
  static String days(int d) => '$d 天';

  static const names = {1: '想看', 2: '看过', 3: '在看', 4: '搁置', 5: '抛弃', 0: '未标记'};
  static String collection(int c) => names[c] ?? '未标记';

  static const addTitle = '添加到 Bangumi';
  static const addBody = '勾选的番会按摩多里的状态加到 Bangumi 收藏';
  static String picked(int n) => '已选 $n 部';
  static String addedPartly(int ok, int failed) => '已添加 $ok 部，$failed 部没加上';
  static String addN(int n) => '添加 $n 部';
  static String added(int n) => '已添加 $n 部到 Bangumi';

  static const unmarkTitle = '改成未标记？';
  static String unmarkBody({required bool hasFiles, required int remote}) =>
      '${hasFiles ? '这部番会移到「没有标记」。' : '这部番会从媒体库移走。'}Bangumi 上的收藏无法从摩多删除，仍会是「${collection(remote)}」；要删除需到 Bangumi 网页操作。';
  static const unmarkOk = '改成未标记';
  static const openEntry = '打开 Bangumi 条目';

  static const disconnectTitle = '断开 Bangumi？';
  static const disconnectBody = '本机的记录留着，不再和 Bangumi 同步；Bangumi 上的内容不动。';
  static const disconnectOk = '断开';
  static const tokenNotDeleted = '已断开，但令牌没能从本机删除';

  static const switchTitle = '换成另一个 Bangumi 账号？';
  static String switchBody(String now, String next) => '这个令牌属于 @$next，现在连着的是 @$now。换账号后会重新从 Bangumi 读一遍；本机的记录留着。';
  static const switchOk = '换账号';
  static const declinedTag = '已忽略';
}

/// 「连接 Bangumi」对话框。个人中心、详情页、媒体库中栏脚都开这一个。成功返回 true。
Future<bool> moShowBangumiConnectDialog(BuildContext context, {MoBangumiAccount? account, MoBangumiSync? sync}) async {
  final ok = await showInViewDialog<bool>(
    context: context,
    barrierColor: context.mo.scrimModal,
    builder: (_) => _MoBangumiConnectDialog(account: account ?? MoBangumiAccount.instance),
  );
  if (ok == true) {
    if (context.mounted) BlurSnackBar.show(context, MoBgmText.connected);
    // 随后开始第一次同步（只拉不推）。
    unawaited((sync ?? MoBangumiSync.instance).syncNow());
  }
  return ok == true;
}

class _MoBangumiConnectDialog extends StatefulWidget {
  const _MoBangumiConnectDialog({required this.account});
  final MoBangumiAccount account;
  @override
  State<_MoBangumiConnectDialog> createState() => _MoBangumiConnectDialogState();
}

class _MoBangumiConnectDialogState extends State<_MoBangumiConnectDialog> {
  final _token = TextEditingController();
  bool _busy = false;
  MoConnectResult? _result;
  int _validity = 365;

  @override
  void dispose() {
    // 令牌不留在内存里的控件上。
    _token.clear();
    _token.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) return;
    setState(() {
      _token.text = text;
      _result = null;
    });
  }

  Future<void> _connect() async {
    if (_busy || _token.text.trim().isEmpty) return;
    setState(() => _busy = true);
    var r = await widget.account.connect(_token.text, validityDays: _validity);
    if (!mounted) return;
    if (r == MoConnectResult.otherAccount) {
      // 另一个账号：确认了等于断开再连（同步那边清掉同步状态、重新做第一次同步）。
      final now = widget.account.user?.username ?? '';
      final next = widget.account.otherUser?.username ?? '';
      final ok = await moConfirm(context, title: MoBgmText.switchTitle, body: MoBgmText.switchBody(now, next), confirmLabel: MoBgmText.switchOk);
      if (!mounted) return;
      if (!ok) {
        setState(() => _busy = false);
        return;
      }
      r = await widget.account.connect(_token.text, validityDays: _validity, allowSwitch: true);
      if (!mounted) return;
    }
    if (r == MoConnectResult.ok) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _result = r;
    });
  }

  Widget _step(BuildContext context, int n, String title, List<Widget> body) {
    final c = context.mo;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        width: 22,
        height: 22,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: c.surfaceSunken, shape: BoxShape.circle),
        child: Text('$n', style: MoText.caption.copyWith(color: c.textSecondary)),
      ),
      const SizedBox(width: MoSpace.s5),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: MoText.body.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
          const SizedBox(height: MoSpace.s3),
          ...body,
        ]),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final error = _result != null;
    final errorText = switch (_result) {
      MoConnectResult.invalidToken => MoBgmText.invalid,
      MoConnectResult.unavailable => MoBgmText.unreachable,
      MoConnectResult.failed || MoConnectResult.otherAccount => MoBgmText.failed,
      _ => null,
    };
    return MoDialogFrame(
      width: 520,
      title: MoBgmText.connect,
      showClose: true,
      onSubmit: _connect,
      body: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        _step(context, 1, MoBgmText.step1, [
          Text(MoBgmText.step1Body, style: MoText.bodySm.copyWith(color: c.textSecondary)),
          const SizedBox(height: MoSpace.s4),
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: MoSpace.s4, runSpacing: MoSpace.s3, children: [
            MoButton(
              key: const ValueKey('mo-bgm-open-token-page'),
              label: MoBgmText.openTokenPage,
              icon: Icons.open_in_new_rounded,
              small: true,
              onTap: () => unawaited(launchUrl(Uri.parse(MoBgmText.tokenPageUrl), mode: LaunchMode.externalApplication)),
            ),
            Text(MoBgmText.tokenPageShort, style: MoText.caption.copyWith(color: c.textTertiary)),
          ]),
          const SizedBox(height: MoSpace.s3),
          Row(children: [
            Text(MoBgmText.needProxy, style: MoText.caption.copyWith(color: c.textTertiary)),
            const SizedBox(width: MoSpace.s3),
            MoNetSettingsButton(before: () => Navigator.of(context).pop(false)),
          ]),
        ]),
        const SizedBox(height: MoSpace.s8),
        _step(context, 2, MoBgmText.step2, [
          Container(
            height: 40,
            decoration: BoxDecoration(
              color: c.surfaceSunken,
              border: Border.all(color: error ? c.statusDanger : c.borderDefault),
              borderRadius: BorderRadius.circular(MoRadius.md),
            ),
            padding: const EdgeInsets.only(left: MoSpace.s5, right: MoSpace.s2),
            child: Row(children: [
              Icon(Icons.key_rounded, size: MoSize.icon.sm, color: c.textTertiary),
              const SizedBox(width: MoSpace.s4),
              Expanded(
                child: TextField(
                  key: const ValueKey('mo-bgm-token'),
                  controller: _token,
                  // 令牌按密码对待：只显示圆点，没有显示明文的键。
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  autofocus: true,
                  enableInteractiveSelection: true,
                  style: MoText.body.copyWith(color: c.textPrimary),
                  cursorColor: c.accentDefault,
                  decoration: const InputDecoration(isCollapsed: true, border: InputBorder.none),
                  onChanged: (_) => setState(() => _result = null),
                  onSubmitted: (_) => unawaited(_connect()),
                ),
              ),
              MoButton(key: const ValueKey('mo-bgm-paste'), label: MoBgmText.paste, kind: MoButtonKind.ghost, small: true, onTap: () => unawaited(_paste())),
            ]),
          ),
          const SizedBox(height: MoSpace.s3),
          if (errorText != null) ...[
            Text(errorText, key: const ValueKey('mo-bgm-error'), style: MoText.caption.copyWith(color: c.statusDanger)),
            if (_result == MoConnectResult.unavailable) ...[
              const SizedBox(height: MoSpace.s2),
              MoNetSettingsButton(before: () => Navigator.of(context).pop(false)),
            ],
          ] else
            Text(MoBgmText.tokenNote, style: MoText.caption.copyWith(color: c.textTertiary)),
          const SizedBox(height: MoSpace.s6),
          Row(children: [
            Text(MoBgmText.validity, style: MoText.bodySm.copyWith(color: c.textSecondary)),
            const SizedBox(width: MoSpace.s5),
            MoSelect<int>(
              key: const ValueKey('mo-bgm-validity'),
              value: _validity,
              semanticLabel: MoBgmText.validity,
              options: [for (final d in const [7, 14, 30, 90, 180, 365]) MoSelectOption(d, MoBgmText.days(d))],
              onChanged: _busy ? null : (v) => setState(() => _validity = v),
            ),
            const SizedBox(width: MoSpace.s5),
            Flexible(child: Text(MoBgmText.validityNote, style: MoText.caption.copyWith(color: c.textTertiary))),
          ]),
        ]),
      ]),
      actions: [
        MoButton(key: const ValueKey('mo-bgm-cancel'), label: MoBgmText.cancel, kind: MoButtonKind.ghost, onTap: () => Navigator.of(context).pop(false)),
        _busy
            ? SizedBox(
                width: 72,
                height: 32,
                child: Center(child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: c.textSecondary))),
              )
            : MoButton(
                key: const ValueKey('mo-bgm-connect'),
                label: '连接',
                kind: MoButtonKind.primary,
                onTap: _token.text.trim().isEmpty ? null : () => unawaited(_connect()),
              ),
      ],
    );
  }
}

/// 「添加到 Bangumi」（第一次同步后，本机有、Bangumi 上没有收藏的番）：勾选，确认了才推。选过「忽略」的也
/// 列着（默认不勾），可以重新勾上；这次没勾的记成忽略。
Future<void> moShowBangumiAddDialog(BuildContext context, {MoBangumiSync? sync}) async {
  final s = sync ?? MoBangumiSync.instance;
  // 改回过「未标记」的番不进列表（答复 29 第 3 条）。
  final list = await s.liveCandidates();
  if (list.isEmpty || !context.mounted) return;
  final picked = await showInViewDialog<List<int>>(
    context: context,
    barrierColor: context.mo.scrimModal,
    builder: (_) => _MoAddDialog(candidates: list),
  );
  if (picked == null || picked.isEmpty) return;
  final n = await s.addToBangumi(picked, declineRest: true);
  if (!context.mounted) return;
  final failed = picked.length - n;
  if (n > 0 || failed > 0) BlurSnackBar.show(context, failed > 0 ? MoBgmText.addedPartly(n, failed) : MoBgmText.added(n));
}

class _MoAddDialog extends StatefulWidget {
  const _MoAddDialog({required this.candidates});
  final List<MoAddCandidate> candidates;
  @override
  State<_MoAddDialog> createState() => _MoAddDialogState();
}

class _MoAddDialogState extends State<_MoAddDialog> {
  late final Set<int> _on = {for (final c in widget.candidates) if (!c.declined) c.subjectId};

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return MoDialogFrame(
      width: 480,
      title: MoBgmText.addTitle,
      showClose: true,
      body: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(MoBgmText.addBody, style: MoText.bodySm.copyWith(color: c.textSecondary)),
        const SizedBox(height: MoSpace.s5),
        InkWell(
          key: const ValueKey('mo-bgm-add-all'),
          onTap: () => setState(() => _on.length == widget.candidates.length ? _on.clear() : _on.addAll(widget.candidates.map((x) => x.subjectId))),
          child: SizedBox(
            height: 36,
            child: Row(children: [
              Checkbox(
                value: _on.isEmpty ? false : (_on.length == widget.candidates.length ? true : null),
                tristate: true,
                activeColor: c.accentDefault,
                onChanged: (_) => setState(() => _on.length == widget.candidates.length ? _on.clear() : _on.addAll(widget.candidates.map((x) => x.subjectId))),
              ),
              Text(MoBgmText.picked(_on.length), style: MoText.bodySm.copyWith(color: c.textSecondary)),
            ]),
          ),
        ),
        Divider(height: 1, thickness: 1, color: c.borderSubtle),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 320),
          child: ListView(shrinkWrap: true, children: [
            for (final x in widget.candidates)
              InkWell(
                key: ValueKey('mo-bgm-add-${x.subjectId}'),
                onTap: () => setState(() => _on.contains(x.subjectId) ? _on.remove(x.subjectId) : _on.add(x.subjectId)),
                child: SizedBox(
                  height: 36,
                  child: Row(children: [
                    Checkbox(
                      value: _on.contains(x.subjectId),
                      activeColor: c.accentDefault,
                      onChanged: (v) => setState(() => v == true ? _on.add(x.subjectId) : _on.remove(x.subjectId)),
                    ),
                    Expanded(child: Text(x.title.isEmpty ? '#${x.subjectId}' : x.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.body.copyWith(color: c.textPrimary))),
                    if (x.declined) ...[
                      Text(MoBgmText.declinedTag, style: MoText.caption.copyWith(color: c.textTertiary)),
                      const SizedBox(width: MoSpace.s4),
                    ],
                    Text(MoBgmText.collection(x.collection), style: MoText.caption.copyWith(color: c.textTertiary)),
                    const SizedBox(width: MoSpace.s3),
                  ]),
                ),
              ),
          ]),
        ),
      ]),
      actions: [
        MoButton(label: MoBgmText.cancel, kind: MoButtonKind.ghost, onTap: () => Navigator.of(context).pop()),
        MoButton(
          key: const ValueKey('mo-bgm-add-ok'),
          label: MoBgmText.addN(_on.length),
          kind: MoButtonKind.primary,
          onTap: _on.isEmpty ? null : () => Navigator.of(context).pop([for (final x in widget.candidates) if (_on.contains(x.subjectId)) x.subjectId]),
        ),
      ],
    );
  }
}

/// 改回「未标记」前的确认（同步到过 Bangumi 的番）。返回 true 才改。
Future<bool> moConfirmUnmark(BuildContext context, {required int subjectId, required bool hasFiles, required int remoteCollection}) async {
  final c = context.mo;
  final r = await showInViewDialog<bool>(
    context: context,
    barrierColor: c.scrimModal,
    builder: (context) => MoDialogFrame(
      width: 520,
      title: MoBgmText.unmarkTitle,
      body: Text(MoBgmText.unmarkBody(hasFiles: hasFiles, remote: remoteCollection), style: MoText.body.copyWith(color: c.textSecondary)),
      actions: [
        MoButton(
          key: const ValueKey('mo-unmark-open'),
          label: MoBgmText.openEntry,
          kind: MoButtonKind.ghost,
          onTap: () => unawaited(launchUrl(Uri.parse('https://bgm.tv/subject/$subjectId'), mode: LaunchMode.externalApplication)),
        ),
        const Spacer(),
        MoButton(label: MoBgmText.cancel, kind: MoButtonKind.ghost, onTap: () => Navigator.of(context).pop(false)),
        MoButton(key: const ValueKey('mo-unmark-ok'), label: MoBgmText.unmarkOk, kind: MoButtonKind.primary, onTap: () => Navigator.of(context).pop(true)),
      ],
    ),
  );
  return r == true;
}

/// 断开 Bangumi 的确认。凭据存储删令牌出错时其余照样清，提示令牌没删掉。
Future<void> moConfirmBangumiDisconnect(BuildContext context, {MoBangumiSync? sync}) async {
  final ok = await moConfirm(context, title: MoBgmText.disconnectTitle, body: MoBgmText.disconnectBody, confirmLabel: MoBgmText.disconnectOk);
  if (!ok) return;
  final deleted = await (sync ?? MoBangumiSync.instance).disconnect();
  if (!deleted && context.mounted) BlurSnackBar.show(context, MoBgmText.tokenNotDeleted);
}

/// 追番状态下拉的选项（12.4：想看、在看、看过、搁置、抛弃、未标记）。
const moCollectionOrder = [MoCollection.wish, MoCollection.doing, MoCollection.done, MoCollection.onHold, MoCollection.dropped, MoCollection.none];
