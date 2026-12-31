/// 授权门禁界面：包在 `MaterialApp.builder` 外层，覆盖全部页面与路由
///
/// 状态：校验中 / 输入激活码 / 已被锁定 / 无法验证（重试）/ 已停用（清数据）
/// 只有 ACTIVE 状态才渲染主界面 child；其余状态任何页面和弹框都无法操作。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/hand_drawn.dart';
import '../../app/press_feedback.dart';
import '../../infrastructure/license/license_uninstaller.dart';
import 'license_change_code_dialog.dart';
import 'license_provider.dart';

class LicenseGate extends ConsumerStatefulWidget {
  const LicenseGate({super.key, this.child});

  final Widget? child;

  @override
  ConsumerState<LicenseGate> createState() => _LicenseGateState();
}

class _LicenseGateState extends ConsumerState<LicenseGate>
    with WidgetsBindingObserver {
  bool _requestingUninstall = false;
  String? _uninstallHint;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(licenseProvider.notifier).bootstrap());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final current = ref.read(licenseProvider).status;
    if (current == LicenseGateStatus.active ||
        current == LicenseGateStatus.locked ||
        current == LicenseGateStatus.expired ||
        current == LicenseGateStatus.deleted ||
        current == LicenseGateStatus.error) {
      unawaited(ref.read(licenseProvider.notifier).recheck(silent: true));
    }
  }

  Future<void> _requestUninstall() async {
    if (_requestingUninstall) return;
    setState(() {
      _requestingUninstall = true;
      _uninstallHint = null;
    });
    final ok = await ref.read(licenseUninstallerProvider).requestUninstall();
    if (!mounted) return;
    setState(() {
      _requestingUninstall = false;
      if (!ok) _uninstallHint = '无法打开系统卸载页面，请到系统设置中卸载本应用';
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(licenseProvider);
    if (state.status == LicenseGateStatus.active) {
      return widget.child ?? const SizedBox.shrink();
    }
    final brightness = Theme.of(context).brightness;
    final gatePage = Material(
      color: HandDrawn.paperOf(brightness),
      child: PaperBackground(
        child: SizedBox.expand(
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 32,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: _LicenseCard(child: _buildContent(context, state)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // 独立 Navigator 提供 Overlay，保证输入框选择手柄与提示正常显示
    return Navigator(
      pages: [
        MaterialPage<void>(
          key: const ValueKey('license_gate_page'),
          child: gatePage,
        ),
      ],
      onDidRemovePage: (page) {},
    );
  }

  Widget _buildContent(BuildContext context, LicenseState state) {
    switch (state.status) {
      case LicenseGateStatus.checking:
        return const _CheckingView();
      case LicenseGateStatus.activate:
        return _ActivateView(
          state: state,
          onSubmit: (code) => ref.read(licenseProvider.notifier).activate(code),
        );
      case LicenseGateStatus.locked:
        return _LockedView(state: state);
      case LicenseGateStatus.expired:
        return _ExpiredView(state: state);
      case LicenseGateStatus.deleted:
        return _DeletedView(
          state: state,
          uninstallerSupported:
              ref.read(licenseUninstallerProvider).isSupported,
          requestingUninstall: _requestingUninstall,
          uninstallHint: _uninstallHint,
          onUninstall: _requestUninstall,
        );
      case LicenseGateStatus.error:
        return _ErrorView(state: state);
      case LicenseGateStatus.active:
        return const SizedBox.shrink();
    }
  }
}

Future<void> _openChangeCodeDialog(BuildContext context, WidgetRef ref) =>
    showLicenseChangeCodeDialog(context, ref);

class _LicenseCard extends StatelessWidget {
  const _LicenseCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        SketchBox(
          padding: const EdgeInsets.fromLTRB(22, 32, 22, 22),
          child: child,
        ),
        const Positioned(top: -13, left: 28, child: PushPin(size: 20)),
      ],
    );
  }
}

class _CheckingView extends StatelessWidget {
  const _CheckingView();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      key: const ValueKey('license_checking_view'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '正在验证授权…',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 20),
        const Center(
          child: SizedBox(
            width: 30,
            height: 30,
            child: CircularProgressIndicator(strokeWidth: 3),
          ),
        ),
      ],
    );
  }
}

class _ActivateView extends StatefulWidget {
  const _ActivateView({required this.state, required this.onSubmit});

  final LicenseState state;
  final Future<void> Function(String code) onSubmit;

  @override
  State<_ActivateView> createState() => _ActivateViewState();
}

class _ActivateViewState extends State<_ActivateView> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = widget.state;
    final notice = state.notice;
    return Column(
      key: const ValueKey('license_activate_view'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '激活应用',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 20),
        TextField(
          key: const ValueKey('license_code_input'),
          controller: _controller,
          enabled: !state.submitting,
          textAlign: TextAlign.center,
          textCapitalization: TextCapitalization.characters,
          autocorrect: false,
          enableSuggestions: false,
          style: const TextStyle(
            fontSize: 18,
            letterSpacing: 1.6,
            fontWeight: FontWeight.w600,
          ),
          decoration: const InputDecoration(
            hintText: 'XXXX-XXXX-XXXX',
            prefixIcon: Icon(Icons.key_outlined),
          ),
          onSubmitted: state.submitting
              ? null
              : (value) => unawaited(widget.onSubmit(value)),
        ),
        if (notice != null && notice.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            notice,
            key: const ValueKey('license_notice'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
        const SizedBox(height: 18),
        PressFeedback(
          enabled: !state.submitting,
          child: FilledButton(
            key: const ValueKey('license_activate_button'),
            onPressed: state.submitting
                ? null
                : () => unawaited(widget.onSubmit(_controller.text)),
            child: Text(state.submitting ? '激活中…' : '激活'),
          ),
        ),
      ],
    );
  }
}

class _LockedView extends ConsumerWidget {
  const _LockedView({required this.state});

  final LicenseState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final code = state.record?.code ?? '';
    return Column(
      key: const ValueKey('license_locked_view'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '应用已被锁定',
          key: const ValueKey('license_locked_title'),
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 14),
        Text(
          state.message ?? '授权已被锁定，暂时无法使用，请联系管理员',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium,
        ),
        if (code.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            '激活码：$code',
            textAlign: TextAlign.center,
            style: theme.textTheme.labelLarge,
          ),
        ],
        const SizedBox(height: 20),
        PressFeedback(
          enabled: !state.submitting,
          child: FilledButton(
            key: const ValueKey('license_recheck_button'),
            onPressed: state.submitting
                ? null
                : () => unawaited(
                      ref.read(licenseProvider.notifier).recheck(),
                    ),
            child: Text(state.submitting ? '校验中…' : '重新校验'),
          ),
        ),
        const SizedBox(height: 12),
        PressFeedback(
          child: OutlinedButton.icon(
            key: const ValueKey('license_locked_change_button'),
            onPressed: () => unawaited(_openChangeCodeDialog(context, ref)),
            icon: const Icon(Icons.autorenew),
            label: const Text('更换授权码'),
          ),
        ),
      ],
    );
  }
}

class _ErrorView extends ConsumerWidget {
  const _ErrorView({required this.state});

  final LicenseState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Column(
      key: const ValueKey('license_error_view'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '无法验证授权',
          key: const ValueKey('license_error_title'),
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 14),
        Text(
          state.message ?? '无法连接授权服务器，请检查网络后重试',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 20),
        PressFeedback(
          enabled: !state.submitting,
          child: FilledButton(
            key: const ValueKey('license_retry_button'),
            onPressed: state.submitting
                ? null
                : () => unawaited(
                      ref.read(licenseProvider.notifier).recheck(),
                    ),
            child: Text(state.submitting ? '重试中…' : '重试'),
          ),
        ),
        const SizedBox(height: 12),
        PressFeedback(
          child: OutlinedButton.icon(
            key: const ValueKey('license_error_change_button'),
            onPressed: () => unawaited(_openChangeCodeDialog(context, ref)),
            icon: const Icon(Icons.autorenew),
            label: const Text('更换授权码'),
          ),
        ),
      ],
    );
  }
}

class _ExpiredView extends ConsumerWidget {
  const _ExpiredView({required this.state});

  final LicenseState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final code = state.record?.code ?? '';
    return Column(
      key: const ValueKey('license_expired_view'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '授权已过期',
          key: const ValueKey('license_expired_title'),
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 14),
        Text(
          state.message ?? '授权已过期，请联系管理员续期',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium,
        ),
        if (code.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            '激活码：$code',
            textAlign: TextAlign.center,
            style: theme.textTheme.labelLarge,
          ),
        ],
        const SizedBox(height: 20),
        PressFeedback(
          enabled: !state.submitting,
          child: FilledButton(
            key: const ValueKey('license_expired_recheck_button'),
            onPressed: state.submitting
                ? null
                : () => unawaited(
                      ref.read(licenseProvider.notifier).recheck(),
                    ),
            child: Text(state.submitting ? '校验中…' : '重新校验'),
          ),
        ),
        const SizedBox(height: 12),
        PressFeedback(
          child: OutlinedButton.icon(
            key: const ValueKey('license_expired_change_button'),
            onPressed: () => unawaited(_openChangeCodeDialog(context, ref)),
            icon: const Icon(Icons.autorenew),
            label: const Text('更换授权码'),
          ),
        ),
      ],
    );
  }
}

class _DeletedView extends ConsumerWidget {
  const _DeletedView({
    required this.state,
    required this.uninstallerSupported,
    required this.requestingUninstall,
    required this.uninstallHint,
    required this.onUninstall,
  });

  final LicenseState state;
  final bool uninstallerSupported;
  final bool requestingUninstall;
  final String? uninstallHint;
  final VoidCallback onUninstall;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final ink = HandDrawn.inkOf(theme.brightness);
    final inkSoft = HandDrawn.inkSoftOf(theme.brightness);
    final code = state.record?.code ?? '';
    return Column(
      key: const ValueKey('license_deleted_view'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '应用已停用',
          key: const ValueKey('license_deleted_title'),
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 14),
        Text(
          state.message ?? '该授权已被拉黑，应用已停用',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium,
        ),
        if (code.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            '激活码：$code',
            textAlign: TextAlign.center,
            style: theme.textTheme.labelSmall?.copyWith(color: inkSoft),
          ),
        ],
        const SizedBox(height: 20),
        PressFeedback(
          enabled: !state.submitting,
          child: FilledButton(
            key: const ValueKey('license_deleted_recheck_button'),
            onPressed: state.submitting
                ? null
                : () => unawaited(
                      ref.read(licenseProvider.notifier).recheck(),
                    ),
            child: Text(state.submitting ? '校验中…' : '重新校验'),
          ),
        ),
        const SizedBox(height: 12),
        if (uninstallerSupported) ...[
          PressFeedback(
            enabled: !requestingUninstall,
            child: OutlinedButton.icon(
              key: const ValueKey('license_uninstall_button'),
              onPressed: requestingUninstall ? null : onUninstall,
              icon: const Icon(Icons.delete_forever_outlined),
              label: Text(requestingUninstall ? '正在打开…' : '卸载应用'),
            ),
          ),
          if (uninstallHint != null) ...[
            const SizedBox(height: 10),
            Text(
              uninstallHint!,
              key: const ValueKey('license_uninstall_hint'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ] else ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: HandDrawn.noteYellow,
              border: Border.all(color: ink, width: 1.6),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text(
              '请长按主屏幕上的「音频编辑器」图标，选择「删除 App」完成卸载。',
              key: ValueKey('license_ios_uninstall_tip'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: HandDrawn.fontFamily,
                fontSize: 13.5,
                height: 1.45,
                color: HandDrawn.noteInk,
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        PressFeedback(
          child: OutlinedButton.icon(
            key: const ValueKey('license_deleted_change_button'),
            onPressed: () => unawaited(_openChangeCodeDialog(context, ref)),
            icon: const Icon(Icons.autorenew),
            label: const Text('更换授权码'),
          ),
        ),
      ],
    );
  }
}
